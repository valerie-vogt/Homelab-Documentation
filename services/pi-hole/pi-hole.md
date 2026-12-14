# Pi-hole

Local DNS, DNS filter, and optional DHCP server.

## Contents
- [What and why](#what-and-why)
- [Prerequisites](#prerequisites)
- [Decisions](#decisions)
- [Bridge or macvlan](#bridge-or-macvlan)
- [Steps](#steps)
- [Verify](#verify)
- [Gotchas](#gotchas)
- [What I learned](#what-i-learned)
- [References](#references)

## What and why
Pi-hole filters domain requests. It allows normal traffic and blocks traffic to malicious sites based on the blocklists you add.

As a DHCP server, it gives every network client an IP address and sets Pi-hole as each client's DNS server. This keeps DNS requests from leaking to other servers.

You can run Pi-hole as a DNS filter only, or as a DNS filter and DHCP server. This guide covers both. They use the same Docker Compose file. A `sed` command switches between modes.

For macvlan mode, a script can do the setup for you. See [Option C](#option-c-script-macvlan).

## Prerequisites
- An Ubuntu host. This guide uses [Miso](../proxmox/virtual-machines/miso.md).
- [Docker Engine with the Compose plugin](https://docs.docker.com/engine/install/ubuntu/) installed on the host.
- Your user is in the `docker` group, or you use `sudo`.
- `wget` and `dnsutils` (for `dig`) installed on the host.
- Internet access from the host.
- A shell with `sudo` on the host.
- For macvlan only:
  - A wired network interface. Macvlan does not work on Wi-Fi.
  - Your LAN subnet and gateway.
  - The name of the host's network interface (`ip -br link`).
  - Two unused IP addresses (one for Pi-hole, one for the shim).

## Decisions
| Choice              | Picked                                               | Why                                                                                                                                                                                 |
| ------------------- | ---------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Container or VM     | Docker container                                     | A container is easier to modify, maintain, and migrate. I can also manage it with Docker commands.                                                                                  |
| Image tag           | `pihole/pihole:2026.11.0`                            | A new version can need config changes. If a pull grabs a version my configs aren't updated for, it can break everything. A pinned version only changes when I choose to update it.  |
| Docker network      | Macvlan by default. Bridge is commented out.         | Bridge is simple, but DHCP broadcasts can't cross it. Macvlan gives Pi-hole its own MAC address and IP on the LAN. See [Bridge or macvlan](#bridge-or-macvlan).                     |
| Compose file        | One `docker-compose.yml`                             | One file is easier to maintain. The bridge settings stay in the file as comments. A `sed` command switches modes.                                                                   |
| Setup method        | Script for macvlan. Manual steps for bridge.         | The script does steps 1, 2, and B2 to B5 in one run. It checks input, waits for the container to be healthy, and stops on errors. The manual steps stay for learning and for bridge mode. |
| IP plan (macvlan)   | Host `10.0.0.5`, Pi-hole `10.0.0.6`, shim `10.0.0.7` | Each one needs its own address. The Pi-hole address is fixed so clients can always find it.                                                                                         |
| Host shim (macvlan) | `pihole-shim` interface on the host                  | The host can't talk to its own macvlan containers. The shim gives the host a path to Pi-hole.                                                                                       |
| Shim persistence    | systemd service                                      | Commands run with `ip` are lost at reboot. A service recreates the shim at every boot.                                                                                              |
| Ports               | Macvlan: none. Bridge: 53 (DNS), 80, 443, 123 (NTP). | In macvlan mode, the container has its own IP, so it needs no port mappings. In bridge mode, Docker forwards these ports from the host.                                             |
| DNS listening mode  | Default in macvlan. `ALL` in bridge.                 | In bridge mode, Pi-hole sees requests as coming from Docker's network, not the LAN. The default mode can reject them. In macvlan mode, Pi-hole is on the LAN, so the default works. |
| `DNSStubListener`   | `no` (bridge only)                                   | Frees port 53 on the host for Docker. Macvlan does not use the host's port 53.                                                                                                      |

## Bridge or macvlan
Docker's default bridge network works for DNS. It does not work for DHCP.

- In bridge mode, the container sits on a private Docker network. Docker uses NAT to connect it to the LAN.
- DHCP clients send broadcasts to find a server. Broadcasts do not cross the NAT boundary, so Pi-hole never sees them.
- Port mappings forward only traffic sent to the host's IP. They can't fix this.

Macvlan fixes this. It gives the container its own MAC address and IP on the LAN. The network sees Pi-hole as a separate device, so broadcasts reach it.

Macvlan has one limit. The host can't talk to its own macvlan containers. The Linux kernel blocks this traffic. To fix it, add a second macvlan interface on the host (the shim) and route Pi-hole's address through it. A systemd service creates the shim at boot, because manual `ip` commands do not survive a reboot.

If you keep DHCP on your router and only want DNS filtering, use bridge. If you want Pi-hole to serve DHCP, use macvlan.

| Setting | Macvlan (default) | Bridge (commented out) |
|---|---|---|
| Ports | None | 53, 80, 443, 123 |
| Network | `pihole_net` (created by hand or by the script) | Docker default |
| Fixed IP | `10.0.0.6` | None. Pi-hole uses the host's IP. |
| DNS listening mode | Default | `ALL` |
| DHCP server | Yes | No |

In this guide, `<pihole-ip>` means `10.0.0.6` in macvlan mode and `10.0.0.5` in bridge mode.

## Steps

### Common setup
Do these two steps for both modes. Skip them if you use [Option C](#option-c-script-macvlan). The script does them for you.

#### 1. Download the Docker Compose and .env files
Run on the host, in the folder where Pi-hole will live:
```bash
wget https://raw.githubusercontent.com/valerie-vogt/Homelab-Documentation/main/services/pi-hole/docker-compose.yml https://raw.githubusercontent.com/valerie-vogt/Homelab-Documentation/main/services/pi-hole/.env.example
```
Downloads the Compose file and an example `.env` file. The Compose file starts in macvlan mode.

If `docker-compose.yml` already exists, `wget` saves the new file as `docker-compose.yml.1`, and Compose keeps using the old file. Delete the old file first, or add `-O docker-compose.yml`.

#### 2. Set the Pi-hole password
Run on the host:
```bash
mv ./.env.example ./.env; nano .env
```
Renames `.env.example` to `.env` and opens it. Replace `changeme` with your own password. If the password has `$`, `#`, or spaces, wrap it in single quotes. Never commit the `.env` file.

### Option A: Bridge (DNS filter only)
Pi-hole is not the DHCP server in this mode. Your router keeps DHCP.

#### A1. Check if the DNS port is in use
Run on the host:
```bash
sudo ss -lntup | grep ':53 '
```
Example output:
```
udp   UNCONN 0      0       127.0.0.54:53     0.0.0.0:*    users:(("systemd-resolve",pid=12221,fd=19))
udp   UNCONN 0      0    127.0.0.53%lo:53     0.0.0.0:*    users:(("systemd-resolve",pid=12221,fd=17))
tcp   LISTEN 0      4096 127.0.0.53%lo:53     0.0.0.0:*    users:(("systemd-resolve",pid=12221,fd=18))
tcp   LISTEN 0      4096    127.0.0.54:53     0.0.0.0:*    users:(("systemd-resolve",pid=12221,fd=20))
```
Here, port 53 is used by the stub listener of `systemd-resolved`, which Ubuntu runs by default. In bridge mode, Docker forwards the host's port 53 to Pi-hole. The stub listener is not needed, so the next step disables it.

#### A2. Disable the DNS stub listener
Run on the host:
```bash
sudo nano /etc/systemd/resolved.conf
```
Change `#DNSStubListener=yes` to `DNSStubListener=no`. This disables the stub listener, but `systemd-resolved` keeps running.

#### A3. Point resolv.conf to the real DNS server
Run on the host:
```bash
cat /etc/resolv.conf
```
Expected output: `nameserver 1.1.1.1` (the nameserver set in Miso's cloud-init config)
Actual output: `nameserver 127.0.0.54`

The file still points to the local stub. To fix this, relink `/etc/resolv.conf` to `/run/systemd/resolve/resolv.conf`:
```bash
sudo ln -sf /run/systemd/resolve/resolv.conf /etc/resolv.conf
```
`-s` makes a symbolic link, and `-f` replaces the existing link.

#### A4. Restart systemd-resolved
Run on the host:
```bash
sudo systemctl restart systemd-resolved
```
Applies the changes from steps A2 and A3. Port 53 stays busy until this restart.

#### A5. Switch the Compose file to bridge mode
Run on the host, in the Pi-hole folder:
```bash
sed -i.bak \
  -e '/^ *# MACVLAN-START$/,/^ *# MACVLAN-END$/{/-START\|-END/!s/^\([^#]\)/#\1/}' \
  -e '/^ *# BRIDGE-START$/,/^ *# BRIDGE-END$/{/-START\|-END/!s/^#//}' \
  docker-compose.yml
```
The Compose file has `MACVLAN` and `BRIDGE` marker comments. The first `-e` comments out the macvlan lines. The second `-e` uncomments the bridge lines. `-i.bak` saves a copy of the old file as `docker-compose.yml.bak`. Do not commit the `.bak` file.

Check the file:
```bash
docker compose config -q
```
No output means the file is valid.

#### A6. Start Pi-hole
Run on the host:
```bash
docker compose up -d
```
Starts the Pi-hole container in the background. Go to [Verify](#verify).

### Option B: Macvlan (DNS filter and DHCP server)
The Compose file already uses macvlan. You do not need to edit it, unless you ran Option A first.

#### B1. Switch back from bridge
Skip this step if you did not run Option A. Run on the host:
```bash
docker compose down
sed -i.bak \
  -e '/^ *# BRIDGE-START$/,/^ *# BRIDGE-END$/{/-START\|-END/!s/^\([^#]\)/#\1/}' \
  -e '/^ *# MACVLAN-START$/,/^ *# MACVLAN-END$/{/-START\|-END/!s/^#//}' \
  docker-compose.yml
docker compose config -q
```
The `sed` command reverses step A5. Your `etc-pihole` folder and `.env` stay.

#### B2. Create the macvlan network
Run on the host:
```bash
docker network create -d macvlan \
  --subnet=10.0.0.0/24 \
  --gateway=10.0.0.1 \
  --ip-range=10.0.0.6/32 \
  -o parent=eth0 \
  pihole_net
```
- `--subnet` and `--gateway` must match your LAN. If your LAN is different, also change the IP address in `docker-compose.yml`.
- `--ip-range` limits Docker to one address, `10.0.0.6`. This is the Pi-hole address.
- `-o parent=eth0` is the host's network interface. If your interface has another name, find it with `ip -br link`.

The Compose file uses this network with `external: true`.

#### B3. Create the shim
Run on the host:
```bash
sudo ip link add pihole-shim link eth0 type macvlan mode bridge
sudo ip addr add 10.0.0.7/32 dev pihole-shim
sudo ip link set pihole-shim up
sudo ip route add 10.0.0.6/32 dev pihole-shim
```
- Line 1 creates the shim on the same parent interface as the Docker network.
- Line 2 gives the shim its own address, `10.0.0.7`.
- Line 3 turns the shim on.
- Line 4 sends traffic for Pi-hole (`10.0.0.6`) through the shim.

These commands work now, but they are lost at reboot. The next step makes them permanent.

#### B4. Make the shim survive reboots
Run on the host:
```bash
which ip
sudo nano /etc/systemd/system/pihole-shim.service
```
If `which ip` shows a path other than `/usr/sbin/ip`, use your path below. Paste this:
```ini
[Unit]
Description=Macvlan shim for Pi-hole
After=network-online.target docker.service
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStartPre=-/usr/sbin/ip link del pihole-shim
ExecStart=/usr/sbin/ip link add pihole-shim link eth0 type macvlan mode bridge
ExecStart=/usr/sbin/ip addr add 10.0.0.7/32 dev pihole-shim
ExecStart=/usr/sbin/ip link set pihole-shim up
ExecStart=/usr/sbin/ip route add 10.0.0.6/32 dev pihole-shim
ExecStop=/usr/sbin/ip link del pihole-shim

[Install]
WantedBy=multi-user.target
```
`Type=oneshot` runs the commands once. `RemainAfterExit=yes` keeps the service marked active after they finish. The `-` in `ExecStartPre=-` tells systemd to ignore a failure. This line deletes any old shim, such as the one from step B3, so the service never fails with "File exists".

Then enable the service:
```bash
sudo systemctl daemon-reload
sudo systemctl enable --now pihole-shim.service
```

#### B5. Start Pi-hole
Run on the host:
```bash
docker compose up -d
```
Starts the Pi-hole container in the background. Pi-hole needs up to a minute to start. Wait until `docker ps` shows `(healthy)` before you test.

#### B6. Enable DHCP
1. Turn off DHCP on your router. If two DHCP servers run, clients get conflicting leases. My DHCP server runs on Kimchi, on another Pi-hole instance. I turn it off before I enable DHCP here. I remove Kimchi after the switch.
2. Open `http://10.0.0.6/admin` and log in.
3. Go to **Settings > DHCP**.
4. Set the IP range and gateway. Enable the DHCP server.

Keep the host, Pi-hole, and shim addresses outside the DHCP range.

##### My Settings

| Setting     | Value         |
| ----------- | ------------- |
| Range Start | 10.0.0.100    |
| Range End   | 10.0.0.250    |
| Router      | 10.0.0.1      |
| Netmask     | 255.255.255.0 |

### Option C: Script (macvlan)
The script runs steps 1, 2, and B2 to B5. You still do B6 (DHCP) by hand.

Run on the host, in the folder where Pi-hole will live:
```bash
wget -O setup.sh https://raw.githubusercontent.com/valerie-vogt/Homelab-Documentation/main/services/pi-hole/setup.sh
bash setup.sh
```
The script asks for the subnet, interface, gateway, Pi-hole address, shim address, and web password. Then it:
1. Creates the `pihole_net` network.
2. Creates and starts the shim service.
3. Downloads the Compose file and writes `.env`.
4. Starts Pi-hole.
5. Waits for the container to be healthy (up to 3 minutes).
6. Tests DNS with `dig`.

The script checks that:
- Docker, the Compose plugin, and `wget` are present.
- Each address is inside the subnet. It is not the network address, the broadcast address, a host address, or a duplicate.
- The interface is not Wi-Fi.
- An existing `pihole_net` is macvlan with a single-address range.

If `pihole_net` or the shim service already exists, the script reuses it. If `docker-compose.yml` or `.env` exists, the script keeps it or asks first.

After it finishes, go to [Step B6](#b6-enable-dhcp).

## Verify

### Both modes

#### 1. Check the container
Run on the host:
```bash
docker ps
```
The `pihole` container should show `Up` and `(healthy)`. If it shows `(health: starting)`, wait and run the command again.

#### 2. Check that DNS resolves
Run on another computer on the network:
```bash
dig @<pihole-ip> docker.com
```
A good answer looks like this:
```
;; ->>HEADER<<- opcode: QUERY, status: NOERROR, id: xxxxx
...
;; ANSWER SECTION:
docker.com.        xx    IN    A    x.x.x.x
...
;; SERVER: <pihole-ip>#53(<pihole-ip>) (UDP)
```
Look for `status: NOERROR`, at least one `A` record in the answer section, and `SERVER` showing the Pi-hole address. On Ubuntu, `dig` is in the `dnsutils` package.

#### 3. Check the web interface
On another computer on the network, open `http://<pihole-ip>/admin` in a browser.

The Pi-hole login page should load. Log in with the password from your `.env` file. The HTTPS address (`https://<pihole-ip>/admin`) also works, but the browser shows a certificate warning because Pi-hole uses a self-signed certificate.

### Bridge only

#### 4. Check the DNS port
Run on the host:
```bash
sudo ss -lntup | grep ':53 '
```
Port 53 should now be held by Docker (`docker-proxy`), not `systemd-resolve`.

### Macvlan only

#### 4. Check the shim
Run on the host:
```bash
systemctl status pihole-shim.service
ip route | grep 10.0.0.6
```
The service should show `active (exited)`. The route should point to `pihole-shim`.

#### 5. Check that the host reaches Pi-hole
Run on the host:
```bash
ping -c 3 10.0.0.6
```
If the shim works, you get replies. Without the shim, the ping fails.

#### 6. Check DHCP
Renew the lease on another computer. Its DNS server should be `10.0.0.6`. The lease also shows in the Pi-hole web interface.

## Gotchas
**Problem:** `docker compose up -d` says the network `pihole_net` is declared as external, but could not be found.
**Fix:** The Compose file starts in macvlan mode. Create the network (step B2 or the script), or switch the file to bridge mode (step A5).

**Problem:** In bridge mode, Pi-hole can't use port 53, because the `systemd-resolved` stub listener already uses it.
**Fix:** Set `DNSStubListener=no` in `/etc/systemd/resolved.conf` (step A2).

**Problem:** After the stub listener is disabled, `/etc/resolv.conf` still points to the local stub (`127.0.0.54`).
**Fix:** Relink `/etc/resolv.conf` to `/run/systemd/resolve/resolv.conf` (step A3).

**Problem:** Port 53 is still busy after editing `resolved.conf`.
**Fix:** Restart `systemd-resolved` (step A4). The change only applies after a restart.

**Problem:** In bridge mode, clients get no DHCP lease from Pi-hole.
**Fix:** DHCP broadcasts do not cross Docker's NAT. Switch to macvlan (Option B or C).

**Problem:** In macvlan mode, the host can't ping or reach Pi-hole at `10.0.0.6`, but other computers can.
**Fix:** Macvlan blocks traffic between the host and its containers. Create the shim and the route (steps B3 and B4).

**Problem:** The shim disappears after a reboot.
**Fix:** Commands run with `ip` are not saved. Use the systemd service (step B4).

**Problem:** The shim service fails with "File exists."
**Fix:** An old shim exists. The `ExecStartPre=-` line in the unit file removes it. If the error stays, delete the shim with `sudo ip link del pihole-shim` and restart the service.

**Problem:** In macvlan mode, clients get no DHCP lease.
**Fix:** If the router's DHCP is still on, turn it off. Then check that the container has `NET_ADMIN`.

**Possible Problem:** In macvlan mode, the host reaches `10.0.0.6`, but other computers can't, or the reverse.
**Fix:** Check the Proxmox firewall settings on Miso's network device. MAC filtering can drop the macvlan MAC address.

**Problem:** Macvlan gets no traffic, or the script rejects the interface.
**Fix:** Macvlan does not work on Wi-Fi. Use the wired interface.

**Problem:** `dig` fails right after `docker compose up -d`.
**Fix:** Pi-hole needs time to start. Wait until `docker ps` shows `(healthy)`, then test. The script does this for you.

**Problem:** `docker ps` shows `(healthy)`, but `dig` still fails from the host.
**Fix:** DNS works inside the container, so check the network path. Check the shim (`systemctl status pihole-shim.service`) and the route (`ip route | grep <pihole-ip>`).

**Problem:** `wget` saves `docker-compose.yml.1`, and `docker compose up` uses old settings.
**Fix:** Use `wget -O docker-compose.yml`. The script does this.

**Problem:** A password with `$`, `#`, or spaces breaks `.env`.
**Fix:** Wrap the value in single quotes. A single quote inside the password is not allowed.

**Problem:** The `sed` switch changes nothing, or `docker compose config -q` shows an error.
**Fix:** The marker lines in `docker-compose.yml` were moved or renamed. Restore the file from `docker-compose.yml.bak`, or download it again (step 1).

## What I learned
- Finding which process uses a port with `ss -lntup`.
- How the `systemd-resolved` stub listener works, and why it conflicts with a DNS server.
- How the `/etc/resolv.conf` symlink controls which DNS server the system uses.
- Deploying a service with Docker Compose and a `.env` file.
- Testing a DNS server directly with `dig @server`.
- Why bridge mode can't serve DHCP: broadcasts do not cross NAT.
- How macvlan gives a container its own MAC address and IP on the LAN.
- Why the host can't reach its own macvlan containers, and how a shim fixes it.
- Writing a `oneshot` systemd service to make network setup persistent.
- Using `ExecStartPre=-` to make a systemd unit safe to run again.
- Using `sed` with marker comments to switch a config file between two modes.
- Waiting for a container with its Docker health status (`docker inspect`), not with a fixed delay.
- Computing a network address and broadcast address with bash bit math.
- Why bash reads `08` as octal, and how `10#` fixes it.
- Checking user input for range and duplicates, not only format.
- Security relevance:
  - DNS filtering blocks known malicious domains before a connection is made.
  - Checking listening ports is how you find exposed services and reduce attack surface.
  - Keeping the password in a `.env` file, out of the repo, separates secrets from config.
  - `umask 077` stops a secrets file from being world-readable, even for a moment.
  - A separate IP lets you write firewall rules for Pi-hole alone.

## References
- [Pi-hole documentation](https://docs.pi-hole.net/)
- [Pi-hole Docker image](https://github.com/pi-hole/docker-pi-hole/)
- [Pi-hole Docker DHCP and network modes](https://docs.pi-hole.net/docker/DHCP/)
- [Docker macvlan network driver](https://docs.docker.com/engine/network/drivers/macvlan/)
