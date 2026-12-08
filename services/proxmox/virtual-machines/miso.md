# Miso: network services VM (VM 101)

Virtual machine that runs network-related services.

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
Miso hosts the core network services for the homelab.

| Service | Documentation | Description |
|---|---|---|
| Pi-hole | [Link](../../pi-hole/pi-hole.md) | Local DNS, DNS filtering, DHCP server |
| Tailscale | TBA | Secure connection to the homelab via a WireGuard mesh network |

## Prerequisites
- The [Ubuntu 26.04 cloud-init template](../templates/ubuntu-26.04-cloudinit.md) (VM 9001).
- A root shell on the Proxmox node.
- A free static IP outside the router's DHCP range, and the gateway address.
- The SSH private key that matches the public key in the template.

## Decisions
| Choice | Picked | Why |
|---|---|---|
| Full or linked clone | Full | A linked clone still reads unchanged data from the template's disk, so it depends on the template. A full clone is independent, which is more reliable. |
| Disk size | 20 GB | About 5 GB is for Ubuntu. The planned services are lightweight, and the extra space lets log files grow. |
| CPU / RAM | 2 cores / 2 GB | The VM's scope is small, so it needs few resources. |
| IP | Static, 10.0.0.5/24 | On this network, .2–.99 are reserved for static infrastructure, and .5 was the next free address. |
| Start at host boot | Yes | This VM runs the network's DNS and DHCP servers, so it must come back up after a power outage. |

## Steps

### 1. Clone the template
```bash
qm clone 9001 101 --description 'Network Services. Pi-hole, Tailscale, NPM' --full 1 --name miso
```
Clones template 9001 as VM 101 with a description and a name. `--full 1` makes a full clone instead of a linked clone.

### 2. Resize the disk
```bash
qm resize 101 scsi0 20G
```
Resizes the disk to 20 GB. Cloud-init grows the filesystem to fill the disk on first boot.

### 3. Set the CPU
```bash
qm set 101 --cores 2
```
Sets the vCPU count to 2. RAM stays at the template's 2 GB.

### 4. Set the network (static IP, gateway, DNS)
```bash
qm set 101 --ipconfig0 gw=10.0.0.1,ip=10.0.0.5/24 --nameserver 1.1.1.1
```
Assigns a static IP, gateway, and DNS server. This VM will host the network's DHCP and DNS servers, so it needs a temporary nameserver until those are running.

### 5. Start at boot
```bash
qm set 101 --onboot 1
```
Flags the VM to start when the host boots.

### 6. Start the VM
```bash
qm start 101
```
Starts VM 101.

## Verify

### 1. Confirm the config
Run on the Proxmox host:
```bash
qm config 101 | grep -E 'scsi0|cores|ipconfig|nameserver|onboot'
```
Expected output:
```
boot: order=scsi0
cores: 2
ipconfig0: gw=10.0.0.1,ip=10.0.0.5/24
nameserver: 1.1.1.1
onboot: 1
scsi0: local-lvm:vm-101-disk-0,size=20G
```

### 2. Confirm the network and disk size
From a computer that has the matching SSH key:
```bash
ssh admin@10.0.0.5 'df -h /; ip -4 a'
```
Or run this on the VM itself:
```bash
df -h /; ip -4 a
```
The `/` filesystem should show close to 20G, and one interface should show `inet 10.0.0.5/24`.

## Gotchas
**Problem:** `ipconfig0` does not accept values separated by spaces.
**Fix:** Separate the values with commas, as in `gw=10.0.0.1,ip=10.0.0.5/24`.

**Problem:** In the Proxmox docs, `autostart` and `onboot` look similar.
**Fix:** Use `onboot`, which starts the VM when the host boots. `autostart` is for restarting after a crash, and Proxmox currently ignores it.

## What I learned
- Cloning a template with `qm clone`, and the difference between full and linked clones.
- Resizing a VM disk with `qm resize` before first boot.
- Setting a static IP, gateway, and DNS through cloud-init with `--ipconfig0` and `--nameserver`.
- Planning a reserved IP range for static infrastructure.
- Starting a VM at host boot with `onboot`, and how it differs from `autostart`.
- Filtering command output with `grep -E`, and running remote commands over SSH.
- Security relevance:
  - Availability is part of the CIA triad. DNS and DHCP failures take down the whole network, so `onboot` and a full clone both protect availability.
  - A reserved static range prevents IP conflicts on critical services.

## References
- [Proxmox VE: QEMU/KVM Virtual Machines](https://pve.proxmox.com/wiki/Qemu/KVM_Virtual_Machines) (clones, start at boot)
- [Proxmox VE: Cloud-Init Support](https://pve.proxmox.com/wiki/Cloud-Init_Support) (`ipconfig0`, `nameserver`)
