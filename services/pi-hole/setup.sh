#!/usr/bin/env bash
# Pi-hole macvlan setup: network, host shim, Compose file, .env, start.

die() { echo "Error: $*" >&2; exit 1; }

command -v docker &>/dev/null || die "Docker is not installed."
docker info &>/dev/null || die "Cannot reach Docker. Add your user to the docker group, or run with sudo."
docker compose version &>/dev/null || die "Docker Compose plugin is missing."
command -v wget &>/dev/null || die "wget is not installed."
IP_BIN=$(command -v ip) || die "The ip command was not found."
sudo -v || die "sudo access is required."

# ---------- helpers ----------
valid_ip() {
    local o
    [[ "$1" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || return 1
    for o in ${1//./ }; do
        (( 10#$o <= 255 )) || return 1
    done
}

ip2int() {
    local a b c d
    IFS=. read -r a b c d <<< "$1"
    echo $(( (10#$a << 24) | (10#$b << 16) | (10#$c << 8) | 10#$d ))
}

int2ip() {
    echo "$(( ($1 >> 24) & 255 )).$(( ($1 >> 16) & 255 )).$(( ($1 >> 8) & 255 )).$(( $1 & 255 ))"
}

# Sets SUBNET (normalized), NET, NET_INT, BCAST_INT. Returns 1 if invalid.
parse_subnet() {
    local ip mask
    [[ "$1" =~ ^([0-9.]+)/([0-9]{1,2})$ ]] || return 1
    ip=${BASH_REMATCH[1]}
    PREFIX=$((10#${BASH_REMATCH[2]}))
    valid_ip "$ip" || return 1
    (( PREFIX >= 8 && PREFIX <= 29 )) || return 1
    mask=$(( (0xFFFFFFFF << (32 - PREFIX)) & 0xFFFFFFFF ))
    NET_INT=$(( $(ip2int "$ip") & mask ))
    BCAST_INT=$(( NET_INT | (~mask & 0xFFFFFFFF) ))
    NET=$(int2ip "$NET_INT")
    SUBNET="$NET/$PREFIX"
}

ask_subnet() {
    while true; do
        read -r -p "Enter network subnet (example 192.168.1.0/24): " SUBNET
        parse_subnet "$SUBNET" && break
        echo "Invalid subnet. Use a prefix from /8 to /29."
    done
    echo "Using subnet $SUBNET"
}

ask_iface() {
    while true; do
        read -r -p "Parent interface${DEF_IF:+ [$DEF_IF]}: " IFACE
        IFACE=${IFACE:-$DEF_IF}
        if [[ -z "$IFACE" || "$IFACE" == "lo" ]] || ! ip link show "$IFACE" &>/dev/null; then
            echo "Interface not valid."
            continue
        fi
        if [[ -d "/sys/class/net/$IFACE/wireless" ]]; then
            echo "Macvlan does not work on Wi-Fi. Use a wired interface."
            continue
        fi
        break
    done
}

# $1 prompt, $2 default (optional), $3 "nocheck" skips the ping test.
# Sets ADDR and adds it to USED.
ask_addr() {
    local in n yn
    while true; do
        read -r -p "$1${2:+ [$2]}: " in
        in=${in:-$2}
        if ! valid_ip "$in"; then
            echo "Invalid address."
            continue
        fi
        n=$(ip2int "$in")
        ADDR=$(int2ip "$n")
        if (( n <= NET_INT || n >= BCAST_INT )); then
            echo "Address is outside $SUBNET, or is its network or broadcast address."
            continue
        fi
        if [[ " ${USED[*]} " == *" $ADDR "* ]]; then
            echo "Address already chosen, or used by this host."
            continue
        fi
        if [[ "$3" != "nocheck" ]] && ping -c1 -W1 "$ADDR" &>/dev/null; then
            echo "Warning: $ADDR answers ping. Another device may use it."
            read -r -p "Use it anyway? [y/N] " yn
            [[ "$yn" =~ ^[Yy]$ ]] || continue
        fi
        USED+=("$ADDR")
        break
    done
}

host_ips() { ip -4 -o addr show dev "$IFACE" | awk '{split($4, a, "/"); print a[1]}'; }

DEF_IF=$(ip -4 route show default | awk '{print $5; exit}')
DEF_GW=$(ip -4 route show default | awk '{print $3; exit}')

# ---------- macvlan network ----------
if ! docker network inspect pihole_net &>/dev/null; then
    ask_subnet
    ask_iface
    mapfile -t USED < <(host_ips)
    ask_addr "Enter gateway address" "$DEF_GW" nocheck
    GATEWAY=$ADDR
    ask_addr "Enter Pi-hole address"
    PIHOLE_IP=$ADDR

    echo "Gateway   = $GATEWAY"
    echo "Pi-hole   = $PIHOLE_IP"
    echo "Subnet    = $SUBNET"
    echo "Interface = $IFACE"
    echo "Creating network."
    docker network create -d macvlan \
        --subnet="$SUBNET" --gateway="$GATEWAY" \
        --ip-range="$PIHOLE_IP/32" -o parent="$IFACE" pihole_net \
        || die "Network creation failed."
else
    echo "Docker network pihole_net exists. Reading its settings."
    [[ "$(docker network inspect pihole_net --format '{{.Driver}}')" == "macvlan" ]] \
        || die "pihole_net exists but is not macvlan. Remove it or rename it."

    read -r SUBNET GATEWAY RANGE <<< "$(docker network inspect pihole_net \
        --format '{{range .IPAM.Config}}{{.Subnet}} {{.Gateway}} {{.IPRange}}{{"\n"}}{{end}}' | head -n1)"
    parse_subnet "$SUBNET" || die "Cannot read the subnet from pihole_net."
    [[ "$RANGE" == */32 ]] || die "pihole_net has no single-address ip-range."
    PIHOLE_IP=${RANGE%/32}
    valid_ip "$PIHOLE_IP" || die "Cannot read the Pi-hole address from pihole_net."

    IFACE=$(docker network inspect pihole_net --format '{{index .Options "parent"}}')
    [[ -n "$IFACE" ]] || die "Cannot read the parent interface from pihole_net."

    mapfile -t USED < <(host_ips)
    USED+=("$GATEWAY" "$PIHOLE_IP")
fi

# ---------- shim service ----------
SHIM_UNIT=/etc/systemd/system/pihole-shim.service
if [[ ! -f "$SHIM_UNIT" ]]; then
    if ip link show pihole-shim &>/dev/null; then
        echo "Removing a manual shim. The service will replace it."
        sudo ip link del pihole-shim || die "Cannot remove the old shim."
    fi
    ask_addr "Enter shim address"
    SHIM_IP=$ADDR

    sudo tee "$SHIM_UNIT" >/dev/null <<EOF
[Unit]
Description=Macvlan shim for Pi-hole
After=network-online.target docker.service
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStartPre=-$IP_BIN link del pihole-shim
ExecStart=$IP_BIN link add pihole-shim link $IFACE type macvlan mode bridge
ExecStart=$IP_BIN addr add $SHIM_IP/32 dev pihole-shim
ExecStart=$IP_BIN link set pihole-shim up
ExecStart=$IP_BIN route add $PIHOLE_IP/32 dev pihole-shim
ExecStop=$IP_BIN link del pihole-shim

[Install]
WantedBy=multi-user.target
EOF

    sudo systemctl daemon-reload
    sudo systemctl enable --now pihole-shim.service
    systemctl is-active --quiet pihole-shim.service \
        || die "Shim service failed. Run: journalctl -u pihole-shim.service"
else
    echo "Shim service already present. Skipping."
fi

# ---------- compose file ----------
if [[ -f docker-compose.yml ]]; then
    echo "docker-compose.yml already exists. Keeping it."
else
    echo "Downloading docker-compose.yml."
    wget -q --show-progress -O docker-compose.yml \
        'https://raw.githubusercontent.com/valerie-vogt/Homelab-Documentation/main/services/pi-hole/docker-compose.yml' \
        || { rm -f docker-compose.yml; die "Download failed."; }
fi

# ---------- .env ----------
WRITE_ENV=yes
if [[ -f .env ]]; then
    read -r -p ".env already exists. Overwrite it? [y/N] " yn
    [[ "$yn" =~ ^[Yy]$ ]] || WRITE_ENV=no
fi

if [[ "$WRITE_ENV" == "yes" ]]; then
    while true; do
        read -r -s -p "Enter password for Pi-hole web UI: " PI_PASS; echo
        read -r -s -p "Confirm password: " PI_PASS2; echo
        if [[ -z "$PI_PASS" || "$PI_PASS" != "$PI_PASS2" ]]; then
            echo "Password is empty or does not match."
            continue
        fi
        if [[ "$PI_PASS" == *\'* ]]; then
            echo "Password cannot contain a single quote."
            continue
        fi
        break
    done
    TZ_NAME=$(timedatectl show -p Timezone --value 2>/dev/null || echo UTC)
    ( umask 077
      printf "PASSWORD='%s'\nPIHOLE_IP=%s\nTZ=%s\n" "$PI_PASS" "$PIHOLE_IP" "$TZ_NAME" > .env )
fi

docker compose config -q || die "docker-compose.yml is not valid."

# ---------- start and test ----------
echo "Starting Pi-hole."
docker compose up -d || die "docker compose up failed."

CID=$(docker compose ps -q pihole)
[[ -n "$CID" ]] || die "Cannot find the pihole container. Check the service name in docker-compose.yml."

echo "Waiting for the container to be healthy (up to 3 minutes)."
HEALTHY=no
for _ in $(seq 1 60); do
    STATE=$(docker inspect -f '{{.State.Status}}' "$CID")
    HEALTH=$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$CID")
    case "$STATE" in
        exited|dead) die "Container stopped. Run: docker compose logs pihole" ;;
    esac
    if [[ "$HEALTH" == "healthy" ]]; then
        HEALTHY=yes
        break
    fi
    if [[ "$HEALTH" == "none" ]]; then
        echo "No health check found. Falling back to a DNS test."
        break
    fi
    sleep 3
done
if [[ "$HEALTH" != "none" && "$HEALTHY" != "yes" ]]; then
    die "Container is not healthy after 3 minutes. Run: docker compose logs pihole"
fi

if ! command -v dig &>/dev/null; then
    echo "dig is not installed. Run: sudo apt install dnsutils"
    echo "Then test with: dig @$PIHOLE_IP example.com"
    exit 0
fi

echo "Testing DNS."
for _ in $(seq 1 10); do
    ANSWER=$(dig +short +time=2 +tries=1 @"$PIHOLE_IP" example.com 2>/dev/null)
    if [[ -n "$ANSWER" ]]; then
        echo "DNS works. example.com = $ANSWER"
        echo "Web UI: http://$PIHOLE_IP/admin"
        exit 0
    fi
    sleep 3
done
echo "Container is healthy, but $PIHOLE_IP gave no DNS answer."
echo "Check the shim: systemctl status pihole-shim.service"
exit 1
