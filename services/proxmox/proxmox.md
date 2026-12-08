# Proxmox VE Homelab

Proxmox VE nodes that run my homelab services on Ubuntu VMs built from cloud-init templates.

## Contents
- [Nodes](#nodes)
- [Templates](#templates)
- [Virtual machines](#virtual-machines)
- [Install settings](#install-settings)
- [Planned work](#planned-work)

## Nodes
| Machine | CPU | RAM | Storage | IP | Proxmox VE |
|---|---|---|---|---|---|
| Dell OptiPlex USFF | Intel i3-6100T, 2 cores / 4 threads @ 3.20 GHz | 8 GB | 1 x 500 GB HDD | 10.0.0.3 | 9.2.2 |

## Templates
| Name | OS | Purpose | Docs |
|---|---|---|---|
| ubuntu-26.04-cloudinit | Ubuntu 26.04 | General-purpose minimal Ubuntu template | [Link](templates/ubuntu-26.04-cloudinit.md) |
| Ubuntu-2024-Cloudinit | Ubuntu 24.04 | Earlier template, used by Kimchi and Fish | Built from [Techno Tim's cloud-init guide](https://technotim.live/posts/cloud-init-cloud-image/) |

## Virtual machines
| Name | Template | vCPU | RAM | Storage | Role | Status | Docs |
|---|---|---|---|---|---|---|---|
| Miso | ubuntu-26.04-cloudinit | 2 | 2 GB | 20 GB | Network services | Active | [Link](virtual-machines/miso.md) |
| Kimchi | Ubuntu-2024-Cloudinit | 2 | 2 GB | 35.5 GB | Current services host | Active, rebuild planned | In progress |
| Fish | Ubuntu-2024-Cloudinit | 3 | 4 GB | 99.5 GB | None | Unused, removal planned | — |

## Install settings
Settings I changed from the defaults during install. Everything else follows the [official installation guide](https://pve.proxmox.com/pve-docs/chapter-pve-installation.html).

| Setting | Value | Why |
|---|---|---|
| Timezone | America/Detroit | Logs show my local time. |
| Email | noaddress@example.com | Proxmox does not check if the email is real, so a placeholder works. |
| Static IP | 10.0.0.3/24 | This host will later run a DHCP server to replace the router's. A static IP, also reserved in the router's DHCP, prevents an IP conflict from dropping the connection. |
| Gateway | 10.0.0.1 | My router's address. Common values are 10.0.0.1, 192.168.0.1, and 192.168.1.1. |
| DNS | 1.1.1.1 / 1.0.0.1 | A static network setup needs DNS set by hand. I will change this once Pi-hole is running on this host. |

## Planned work
- Add more Proxmox nodes.
- Remove Kimchi
- Remove Fish.
