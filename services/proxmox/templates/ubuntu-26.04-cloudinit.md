# Ubuntu 26.04 cloud-init template (VM 9001)

VM template to quickly clone and spin up pre-configured Ubuntu 26.04 virtual machines.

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
A Proxmox VM template built from the official Ubuntu 26.04 cloud image. Cloud-init applies the username, SSH key, and package upgrade on each clone's first boot, so new VMs come up pre-configured without a manual install.

## Prerequisites
- A Proxmox VE node with `local-lvm` storage and the `vmbr0` network bridge.
- A root shell on the Proxmox node.
- Internet access from the node to download the image.
- An ed25519 SSH key pair on your personal computer.

## Decisions
| Choice | Picked | Why |
|---|---|---|
| Ubuntu version | 26.04 | Latest LTS version, picked for stability and the most up-to-date packages. |
| Image type | Release, server | Release instead of daily for stability. Server image because there is no need for a desktop environment. |

## Steps

### 1. Download and verify the image
```bash
wget https://cloud-images.ubuntu.com/releases/resolute/release/ubuntu-26.04-server-cloudimg-amd64.img https://cloud-images.ubuntu.com/releases/resolute/release/SHA256SUMS
```
Downloads both the image and the SHA256 checksums.

```bash
sha256sum --ignore-missing -c SHA256SUMS
```
Validates the image against the hash listed in `SHA256SUMS`.

### 2. Create the VM
Next, create the VM the template will be made from.
```bash
qm create 9001 --memory 2048 --net0 virtio,bridge=vmbr0 --scsihw virtio-scsi-pci
```
Creates a VM with ID 9001, a network interface, and a storage controller.

### 3. Import the disk
```bash
qm set 9001 --scsi0 local-lvm:0,import-from=$(pwd)/ubuntu-26.04-server-cloudimg-amd64.img
```
Imports the cloud image as SCSI disk 0 (`scsi0`). `import-from` needs an absolute path, so `$(pwd)` fills in the current directory.

### 4. Add the cloud-init drive
```bash
qm set 9001 --ide2 local-lvm:cloudinit
```
Adds the cloud-init drive as a CD-ROM. It stores settings like the username and SSH keys.

### 5. Set the boot order
```bash
qm set 9001 --boot order=scsi0
```
Boots from the imported disk only, so the BIOS does not have to search for a bootable device.

### 6. Serial console and display
```bash
qm set 9001 --serial0 socket --vga serial0
```
Adds a serial console and uses it as the display.

### 7. Convert to template
```bash
qm template 9001
```
Converts the VM to a template.

### 8. Set user, SSH key, and upgrades
```bash
qm set 9001 --ciuser admin --ciupgrade 1
```
Sets the username and enables a package upgrade on each clone's first boot.

To set my SSH public key, I first copied it to the Proxmox host. Run this on my personal computer:
```bash
cat ~/.ssh/id_ed25519.pub | ssh user@0.0.0.0 'umask 0077; touch ~/template-sshkeys; cat >> ~/template-sshkeys'
```
Reads my public key and pipes it over SSH. On the Proxmox host, `umask 0077` makes new files owner-only, `touch` creates `~/template-sshkeys`, and `cat >>` appends my key to it.

Then run this on the Proxmox host:
```bash
qm set 9001 --sshkeys ~/template-sshkeys
```
Adds my public SSH key to the template.

## Verify
Run on the Proxmox host:
```bash
qm config 9001
```

Expected output. Check for `template: 1`, `boot: order=scsi0`, `ciuser: admin`, and the `sshkeys` line.
```
boot: order=scsi0
ciupgrade: 1
ciuser: admin
ide2: local-lvm:vm-9001-cloudinit,media=cdrom
memory: 2048
meta: creation-qemu=11.0.0,ctime=xxxxxxxxx
net0: virtio=A1:A1:A1:A1:A1:A1,bridge=vmbr0
scsi0: local-lvm:base-9001-disk-0,size=3584M
scsihw: virtio-scsi-pci
serial0: socket
smbios1: uuid=xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
sshkeys: ssh-ed25519%20AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl%20user%40example.com%0A
template: 1
vga: serial0
vmgenid: xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
```

## Gotchas
**Problem:** During setup, I forgot to set the boot order before creating the template.
**Fix:** A template's config can still be edited after conversion with the same `qm set` command.

## What I learned
- Building and configuring VMs from the CLI with `qm create`, `qm set`, `qm template`, and `qm config`.
- How cloud-init uses a CD-ROM drive to pass the username, SSH keys, and settings to a VM on first boot.
- Verifying a download against published hashes with `sha256sum -c`.
- Setting default file permissions with `umask`, and piping data over SSH to a remote command.
- Security relevance:
  - Hash verification confirms the image was not corrupted or changed before I built on it.
  - SSH key login avoids passwords, which Proxmox would otherwise store in the cloud-init data.
  - `umask 0077` applies least privilege, so only my user can read the key file.
  - `ciupgrade` patches each clone on first boot, so new VMs do not start with outdated packages.

## References
- [Proxmox VE Cloud-Init Support](https://pve.proxmox.com/wiki/Cloud-Init_Support)
- [Ubuntu 26.04 cloud images](https://cloud-images.ubuntu.com/releases/resolute/release/)
