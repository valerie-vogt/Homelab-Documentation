# Ubuntu 26.04 cloud-init template (VM 9001)

## What and why
VM template to quickly clone and spin up pre-configured ubuntu 26.04 virtual machines

## Decisions
| Choice | Picked | Why |
|---|---|---|
| Ubuntu version | 26.04 | latest LTS version picked for stability and most up-to-date packages |
| Image type | release, server | in favor of daily to ensure stability, server image as there is no need for a desktop environment  |

## Steps
Each step: a heading, the command, one line on what it does.

### 1. Download and verify the image
```
wget https://cloud-images.ubuntu.com/releases/resolute/release/ubuntu-26.04-server-cloudimg-amd64.img https://cloud-images.ubuntu.com/releases/resolute/release/SHA256SUMS
```

Desc: Downloads both the image and the SHA checksums

```
sha256sum --ignore-missing -c SHA256SUMS
```

Desc: Validates the file against hash listed in SHA256SUMS



### 2. Create the VM
next we need to create a vm the template will be made from.
```
qm create 9001 --memory 2048 --net0 virtio,bridge=vmbr0 --scsihw virtio-scsi-pci
```
Desc: creates a vm with the id of 9001 configured network interface and storage controller

### 3. Import the disk
```
qm set 9001 --scsi0 local-lvm:0,import-from=/root/ubuntu-26.04-server-cloudimg-amd64.img
```
Desc: imports the cloudimg as storage interface (scsi) 0
### 4. Add the cloud-init drive
```
qm set 9001 --ide2 local-lvm:cloudinit
```
Desc: adding cloud-init drive to store configurations as a cd-rom for username, ssh-keys, ect.
### 5. Set Boot order
```
qm set 9001 --boot order=scsi0
```
Desc: prevents bios from having to search for a bootable device

### 6. Serial console and display
```
qm set 9001 --serial0 socket --vga serial0
```
Desc: assigns a serial console and sets it to use vga
### 7. Convert to template
```
qm template 9001
```
Desc: converts VM to template
### 8. Set user, SSH key, and upgrades
```
qm set 9001 --ciuser admin --ciupgrade 1
```
Desc: sets username and enabled upgrading packages on cloned vm startup

to set my ssh public key i opted to first import it to proxmox
```
cat ~/.ssh/id_ed25519.pub | ssh user@0.0.0.0 'umask 0077; touch ~/template-sshkeys; cat >> ~/template-sshkeys'
```
Desc: ran on personal computer, reads my public and pipes to ssh command, set all newly created files permission to owner only, creates template-sshkeys file, and appends my public key to the file.

```
qm set 9001 --sshkeys ~/template-sshkeys
```
Desc: ran on proxmox  adds my public ssh key to the template.
## Verify
```
qm config 9001
```

expected output:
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
sshkeys: ssh-ed25519%AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl%user@example.com$0A
template: 1
vga: serial0
vmgenid: xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
```

## Gotchas
During set up i forgot to set boot order before creating the template, template config can still be edited after converting to template using the same ```qm set ``` command.
