# Pi-hole

Local DNS, DNS filter, and DHCP server.

## Contents
- [What and why](#what-and-why)
- [Prerequisites](#prerequisites)
- [Decisions](#decisions)
- [Steps](#steps)
- [Verify](#verify)
- [Gotchas](#gotchas)
- [What I learned](#what-i-learned)
- [References](#references)

## What and why
Pi-hole filters domain requests. It allows normal traffic and blocks traffic to malicious sites based on the blocklists you add.

As a DHCP server, it gives every network client an IP address and sets Pi-hole as each client's DNS server. This keeps DNS requests from leaking to other servers.

## Prerequisites
- An Ubuntu host. This guide uses [Miso](../proxmox/virtual-machines/miso.md).
- [Docker Engine with the Compose plugin](https://docs.docker.com/engine/install/ubuntu/) installed on the host.
- Internet access from the host.
- A shell with `sudo` on the host.

## Decisions
| Choice | Picked | Why |
|---|---|---|
| Container or VM | Docker container | A container is easier to modify, maintain, and migrate. I can also manage it with Docker commands. |
| Image tag | `pihole/pihole:2026.11.0` | A new version can need config changes. If a pull grabs a version my configs aren't updated for, it can break everything. A pinned version only changes when I choose to update it. |
| Docker network | Default bridge | At deployment, the main focus was getting Pi-hole running. Bridge mode can't serve DHCP to the LAN, so I will switch to macvlan before I enable DHCP. |
| Ports | 53 (DNS), 67 (DHCP), 123 (NTP) | I plan to use Pi-hole as a DHCP server, so the DHCP port must be in the Docker Compose file. |
| `DNSStubListener` | `no` | Frees port 53 for Pi-hole. The host does not need the stub listener. |

## Steps

### 1. Check if the DNS port is in use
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
Here, port 53 is used by the stub listener of `systemd-resolved`, which Ubuntu runs by default. Pi-hole needs port 53, and the stub listener is not needed, so the next step disables it.

### 2. Disable the DNS stub listener
Run on the host:
```bash
sudo nano /etc/systemd/resolved.conf
```
Change `#DNSStubListener=yes` to `DNSStubListener=no`. This disables the stub listener, but `systemd-resolved` keeps running.

### 3. Point resolv.conf to the real DNS server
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

### 4. Restart systemd-resolved
Run on the host:
```bash
sudo systemctl restart systemd-resolved
```
Applies the changes from steps 2 and 3. Port 53 stays busy until this restart.

### 5. Download the Docker Compose and .env files
Run on the host, in the folder where Pi-hole will live:
```bash
wget https://raw.githubusercontent.com/valerie-vogt/Homelab-Documentation/main/services/pi-hole/docker-compose.yml https://raw.githubusercontent.com/valerie-vogt/Homelab-Documentation/main/services/pi-hole/.env.example
```
Downloads the Compose file and an example `.env` file.

### 6. Set the Pi-hole password
Run on the host:
```bash
mv ./.env.example ./.env; nano .env
```
Renames `.env.example` to `.env` and opens it. Replace `CHANGEME` with your own password. Never commit the `.env` file.

### 7. Start Pi-hole
Run on the host:
```bash
docker compose up -d
```
Starts the Pi-hole container in the background.

## Verify

### 1. Check the container
Run on the host:
```bash
docker ps
```
The `pihole` container should show a status of `Up`.

### 2. Check the DNS port
Run on the host:
```bash
sudo ss -lntup | grep ':53 '
```
Port 53 should now be held by Docker (`docker-proxy`), not `systemd-resolve`.

### 3. Check that DNS resolves
Run on another computer on the network:
```bash
dig @10.0.0.5 docker.com
```
A good answer looks like this:
```
;; ->>HEADER<<- opcode: QUERY, status: NOERROR, id: xxxxx
...
;; ANSWER SECTION:
docker.com.        xx    IN    A    x.x.x.x
...
;; SERVER: 10.0.0.5#53(10.0.0.5) (UDP)
```
Look for `status: NOERROR`, at least one `A` record in the answer section, and `SERVER` showing `10.0.0.5`. On Ubuntu, `dig` is in the `dnsutils` package.

### 4. Check the web interface
On another computer on the network, open `http://10.0.0.5/admin` in a browser.

The Pi-hole login page should load. Log in with the password from your `.env` file. The HTTPS address (`https://10.0.0.5/admin`) also works, but the browser shows a certificate warning because Pi-hole uses a self-signed certificate.

## Gotchas
**Problem:** Pi-hole can't use port 53, because the `systemd-resolved` stub listener already uses it.
**Fix:** Set `DNSStubListener=no` in `/etc/systemd/resolved.conf` (step 2).

**Problem:** After the stub listener is disabled, `/etc/resolv.conf` still points to the local stub (`127.0.0.54`).
**Fix:** Relink `/etc/resolv.conf` to `/run/systemd/resolve/resolv.conf` (step 3).

**Problem:** Port 53 is still busy after editing `resolved.conf`.
**Fix:** Restart `systemd-resolved` (step 4). The change only applies after a restart.

## What I learned
- Finding which process uses a port with `ss -lntup`.
- How the `systemd-resolved` stub listener works, and why it conflicts with a DNS server.
- How the `/etc/resolv.conf` symlink controls which DNS server the system uses.
- Deploying a service with Docker Compose and a `.env` file.
- Testing a DNS server directly with `dig @server`.
- Security relevance:
  - DNS filtering blocks known malicious domains before a connection is made.
  - Checking listening ports is how you find exposed services and reduce attack surface.
  - Keeping the password in a `.env` file, out of the repo, separates secrets from config.

## References
- [Pi-hole documentation](https://docs.pi-hole.net/)
- [Pi-hole Docker image](https://github.com/pi-hole/docker-pi-hole/)
- [Pi-hole Docker DHCP and network modes](https://docs.pi-hole.net/docker/DHCP/)
