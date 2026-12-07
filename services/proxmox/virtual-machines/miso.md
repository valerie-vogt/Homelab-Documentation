# VM miso: network services (VM 101)
Virtual machine to run various network related services.

## Table of Contents
- [Services running](#Services-Running)
- [Decisions made](#Decisions)
- [Installation](#Install)
    - [Verify Installation](#Verify)
    - [Gotchas](#Gotchas)

## Services Running
| service | documentation | Description |
|---|---|---
| Pi-Hole| [Link](../../pi-hole/pi-hole.md) | local DNS, DNS filtering, DHCP server|
| tailscale | TBA | Secure connection to homelab via Wireguard mesh network|

## Decisions
| Choice | Picked | Why |
|---|---|---|
| Full or linked clone | full | linked clones reference the template and reflect changes to the template this is not desirable for reliability |
| Disk size | 20 GB | 5gb for ubuntu, services i plan to run are lightweight and allows for log files to grow |
| CPU / RAM | 2 cores / 2 GB | scope of vm is small few resources are needed |
| IP | static, 10.0.0.5/24 | .2-99 are reserved for static infrastructure, for my network .5 is next available  |
| Start at host boot | yes | in a power outage the dns and dhcp server running on this server will require full uptime |

## Install
for this machine im cloning from my [ubuntu-26.04-server-cloudimg](../templates/ubuntu-26.04-cloudinit.md) template.
### 1. Clone the template
```
qm clone 9001 101 --description 'Network Services. Pi-hole, Tailscale, NPM' --full 1 --name miso
```
Desc: clones 9001 template assigns an id, a description, a name, and specifies a full unlinked clone.
### 2. Resize the disk
```
qm resize 101 scsi0 20G
```
Desc: resizes disk to 20G.
### 3. Set CPU
```
qm set 101 --cores 2
```
Desc: set vCPU count to 2
### 4. Set the network (static IP, gateway, DNS)
```
qm set 101 --ipconfig0 gw=10.0.0.1,ip=10.0.0.5/24 --nameserver 1.1.1.1
```
Desc: assigns a static ip address and dns, this vm will host my new dhcp server and dns so it needs a temp name server.
### 5. Start at boot
```
qm set 101 --onboot 1
```
Desc: flags VM to start on host boot
### 6. Start the VM
```
qm start 101
```
Desc: starts vm 101
## Verify
### 1. confirm config

```
qm config 101 | grep -E 'scsi0|cores|ipconfig|nameserver|onboot'
```
output:
```
boot: order=scsi0
cores: 2
ipconfig0: gw=10.0.0.1,ip=10.0.0.5/24
nameserver: 1.1.1.1
onboot: 1
scsi0: local-lvm:vm-101-disk-0,size=20G
```

### 2. confirm vm network and disk size
on personal computer:
```
ssh admin@10.0.0.5 'df -h /; ip -4 a'
```
on vm:
```
df -h; ip -4 a
```

## Gotchas
- ipconfig0 needs commas, not spaces
- autostart vs onboot: in proxmox documentation autostart and onboot look similar onboot starts vm on host boot, autostart auto restarts on crash though it is ignored.
