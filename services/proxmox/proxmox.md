a breif summary of my proxmox nodes.

## Table of Contents
- [Hardware](#Hardware)
- [Templates](#Templates)
- [Virtual Machines](#Virtual-Machines)
- [Installation](#Install)

## Hardware
| Part | Spec |
|---|---|
| Machine | Dell optiplex usff |
| CPU | i3-6100t, 2 cores / 4 threads @ 3.20GHz |
| Ram | 8GB |
| Storage | 1 X 500 GB HDD|  


## Templates 
| Name | OS | Purpose | install |
|---|---|---|---|
| ubuntu-26.04-cloudinit | Ubuntu 24.04 | general purpose minimal Ubuntu template | [link](templates/ubuntu-26.04-cloudinit.md) |


## Virtual Machines
| Name | OS/Template | vCPU | Ram | Storage | Documentation | Description |
|---|---|---|---|---|---|---|
| Miso | ubuntu-26.04-cloudinit | 2 | 2 GB | 20.00 GB | [Link](virtual-machines/miso.md) | runs network services |
| Kimchi | Ubuntu-2024-Cloudinit | 2 | 2 GB | 35.50 GB | services file not added| current VM running all my services, to be rebuild at a later date|
| Fish | Ubuntu-2024-Cloudinit | 3 | 4 GB | 99.50 GB | None | Unused VM to be removed|



## Install

Version: Tested on Version 9.2.2 other versions may differ
Official guide: [Link](https://pve.proxmox.com/pve-docs/chapter-pve-installation.html)

### Settings I changed from the defaults

| Setting | Value | Why |
|---|---|---|
| Timezone | America/Detroit | for logs in my current timezone |
| Email | noaddress@example.com | proxmox does not check for a valid email i set a fake email as it does not need a valid one|
| Static IP | 10.0.0.3/24 | i planned to run a DHCP server on this machine to replace the routers, assigning a static one now and reserving in my routers DHCP prevents losing connection due to an already reserved ip |
| Gateway | 10.0.0.1 | address for my router, common values are 10.0.0.1, 192.168.0.1, and 192.168.1.1 |
| DNS | 1.1.1.1 / 1.0.0.1 | because network was set up as static, i need to set a dns as well, this machine will later host Pi-hole and the settings can be changed then |
