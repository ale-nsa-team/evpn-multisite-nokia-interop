# OmniSwitch EVPN multi-site interop with Nokia SR Linux and SR OS

A lab with two data centres, each with its own OmniSwitch EVPN-VXLAN fabric, connected through a WAN core of Nokia routers, SR Linux or SR OS. The WAN core only routes IP: EVPN runs between the OmniSwitch border leaves. Servers keep the same subnet and the same gateway in both sites. The full lab starts with one command: [containerlab](https://containerlab.dev) starts the devices and [Ansible](https://docs.ansible.com) configures them.

![Topology](docs/topology.svg)

| | |
|---|---|
| **Fabrics** | 13 Alcatel-Lucent Enterprise OmniSwitch (vAOS): 2 spines, 2 leaves and 2 border leaves per site, plus a multi-homed server |
| **WAN core** | 3 Nokia routers: SR Linux (default) or SR OS |
| **Hosts** | 10 Linux containers |

Tested versions:

| Component | Version |
|---|---|
| OmniSwitch AOS (vAOS) | 8.11.69.R02 |
| Nokia SR Linux | 26.7.2 |
| Nokia SR OS | 22.7.R2 |
| containerlab | 0.83.0 |
| Ansible collections | `ale.aos8` 1.2.0, `nokia.srlinux` 1.1.1, `nokia.sros` 2.2.1 |

What it shows:

- EVPN multi-site through border leaf gateways (RFC 9014)
- Distributed anycast gateway, the same IP and MAC in both sites
- Stretched subnets, a Layer 2 only service, and subnets local to one site
- All-active EVPN multi-homing
- Campus access through a separate VRF, with allowlists both ways
- A VM move from DC1 to DC2

## Quick start

You need an x86_64 Linux host with:

- KVM (nested virtualization if the host is a VM)
- 12 CPUs and 40 GB of RAM recommended, 8 CPUs and 32 GB at least
- [Docker](https://docs.docker.com/engine/install/), `git` and `make`
- Python 3.12 or later with `venv` (Ubuntu: `sudo apt install python3-venv`)
- [containerlab](https://containerlab.dev/install/) 0.83.0 or later

```bash
git clone https://github.com/ale-nsa-team/evpn-multisite-nokia-interop.git && cd evpn-multisite-nokia-interop
# copy the OmniSwitch files into images/vaos/, see below
./deploy.sh
```

The deployment takes about 10 minutes, plus the time to prepare the images the first time.

`deploy.sh` prepares the images, installs Ansible in `.venv`, starts the lab, configures it with `playbooks/site.yml` and tests it with `playbooks/check-lab.yml`. Stop the lab with `./destroy.sh`.

## Images

Vendor images and licenses are not in this repository. `deploy.sh` looks for each image in this order:

1. **In `images/`:** it imports or builds what it finds there, once.
2. **In Docker:** if you already have the image, there is nothing to do.

| Folder | What to put in it | Needed |
|---|---|---|
| `images/vaos/` | The four vAOS files, **or** a `docker save` archive of a ready image | Yes, unless the image is already in Docker |
| `images/srlinux/` | A `docker save` archive | No, the public image is downloaded |
| `images/sros/` | `sros-vm-<version>.qcow2` **or** a `docker save` archive, and `license.txt` | Only with `--wan sros` |

The four vAOS files can keep their original names, or use the vrnetlab names:

| Original name | vrnetlab name |
|---|---|
| `vAOS8x.qcow2` | `vaos-8.11.69.R02.qcow2` |
| `vAOS8x_ramdisk.gz` | `vaos-8.11.69.R02-ramdisk.gz` |
| `vAOS8x_bzImage` | `vaos-8.11.69.R02-bzImage` |
| `cmm_chassis_info_vAOS8x.tar` | `vaos-8.11.69.R02-chassis_info.tar` |

To get vAOS, contact your ALE representative or ask on the [Spacewalkers community](https://www.spacewalkers.com/). Use AOS 8.11R2 or later. Images are built with [vrnetlab](https://github.com/srl-labs/vrnetlab).

To force an image: `VAOS_IMAGE=vrnetlab/ale_vaos:8.11.69.R02 ./deploy.sh` (also `SRL_IMAGE`, `SROS_IMAGE`). To prepare images only: `./deploy.sh --images-only`.

## Access

| Node | Command | Login |
|---|---|---|
| OmniSwitch | `ssh admin@clab-evpn-multisite-dc1-leaf1` | `Switch@123` |
| SR Linux | `ssh admin@clab-evpn-multisite-wan1` | `NokiaSrl1!` |
| SR OS | `ssh -o HostKeyAlgorithms=+ssh-rsa admin@clab-evpn-multisite-wan1` | `admin` |
| Host | `docker exec -it clab-evpn-multisite-dc1-h1 bash` | |

| Host | VLAN | Address | Connected to |
|---|---|---|---|
| dc1-h1 | 130 | 10.100.130.101 | dc1-leaf1 |
| dc1-h2 | 120 | 10.100.120.102 | dc1-leaf2 |
| dc1-h3 | 110 | 192.168.110.103 | dc1-leaf1 |
| dc1-h4 | 140 | 10.100.140.104 | dc1-leaf2 |
| dc1-server | 110, 120, 130 | .250 in each subnet | dc1-leaf1 and dc1-leaf2 |
| dc2-h1 | 130 | 10.100.130.201 | dc2-leaf1 |
| dc2-h2 | 120 | 10.100.120.202 | dc2-leaf2 |
| dc2-h3 | 110 | 192.168.110.203 | dc2-leaf1 |
| dc2-h4 | 150 | 10.100.150.204 | dc2-leaf2 |
| campus | | 172.16.250.10 | wan3 |

These passwords are public: run the lab on a private network.

The gateway is `.254` in every 10.100.x.0/24 subnet. VLAN 110 has no gateway.

## Things to try

To type less, and to run all the tests at once:

```bash
H="docker exec -it clab-evpn-multisite"
source .venv/bin/activate
ansible-playbook playbooks/check-lab.yml
```

A new flow between the sites can need 15 to 20 s before the first reply: the data plane is simulated in software, so it does not converge as fast as on real hardware. The pings below run for 40 s for that reason.

### 1. One gateway, two sites

```bash
$H-dc1-h1 ping -c 3 10.100.130.254
$H-dc2-h1 ping -c 3 10.100.130.254
$H-dc1-h1 ip neigh show 10.100.130.254
$H-dc2-h1 ip neigh show 10.100.130.254
```

Each site answers locally, with the same MAC `00:00:5e:00:01:01`. On a leaf, `vrf SERVERS show ip interface` marks anycast gateways with flag `A`.

### 2. A subnet stretched between the sites

```bash
$H-dc1-h1 ping -c 40 10.100.130.201
```

TTL 64: the packet was bridged from end to end. On `dc1-leaf1`:

```
show mac-learning evpn-vxlan
debug evpn show bgp route-type rt2
```

The MAC of dc2-h1 (`00:c1:ab:00:02:01`) is behind the DC1 border leaves (10.0.1.5 and 10.0.1.6). A leaf never sees the switches of the other site.

### 3. Routing between the sites

```bash
$H-dc1-h4 ping -c 40 10.100.150.204
$H-dc1-h4 traceroute -n 10.100.150.204
```

VLAN 140 exists in DC1 only and VLAN 150 in DC2 only, so traffic is routed on the L3 VNI 300. On `dc1-leaf2`, `vrf SERVERS show ip routes` shows 10.100.150.0/24 through both border leaves (10.99.0.5 and 10.99.0.6).

### 4. Multi-homed server

```bash
$H-dc2-h1 ping -c 40 10.100.130.250
```

`dc1-server` has one LACP bundle to two leaves. On `dc1-leaf1` and `dc1-leaf2`:

```
show linkagg port
show service evpn ethernet-segment
debug evpn show bgp route-type rt4
```

### 5. Multi-site gateways

On `dc1-bl1`:

```
show ip bgp neighbors
show service site-info
show service evpn
```

Look for the two sites, 1:1 and 2:2, their interconnect ESI, and the transit services that AOS created for each stretched VNI.

### 6. Campus access

```bash
$H-campus traceroute -n 10.100.140.104
```

The campus enters through DC1, which advertises the subnets with a better metric (10, against 100 for DC2). On `dc1-bl1`:

```
vrf NORTH show ip routes
vrf SERVERS show ip routes
```

Only 172.16.0.0/12 is allowed from the campus into the fabric, and the `DC-SUBNETS` list allows only the four server subnets towards the campus. VRF NORTH itself also holds host routes (/32) learned from the fabric.

### 7. Move a VM to the other site

Keep a ping running from another host, then move 10.100.130.101 from `dc1-h1` to `dc2-vmhost`:

```bash
$H-campus ping 10.100.130.101        # in another terminal
ansible-playbook playbooks/move-vm.yml
```

The VM keeps its IP, MAC and gateway. On `dc2-leaf1`, `debug evpn show bgp route-type rt2` shows its MAC as a local route with a higher sequence number. The tests of `check-lab.yml` expect the VM in DC1. To start again with it there, run `./destroy.sh` and `./deploy.sh`.

## Design

| Layer | DC1 | DC2 |
|---|---|---|
| Underlay | OSPF area 0.0.0.1, totally stub | OSPF area 0.0.0.2, totally stub |
| Loopbacks | 10.0.1.1 to .6 | 10.0.2.1 to .6 |
| EVPN | iBGP, AS 65100, spines as route reflectors | iBGP, AS 65100, spines as route reflectors |
| Border leaf AS | 65101, 65102 | 65201, 65202 |
| Site ID | 1.1 | 2.2 |

| VLAN = VNI | Subnet | Sites |
|---|---|---|
| 110 | 192.168.110.0/24, Layer 2 only | Both |
| 120 | 10.100.120.0/24 | Both |
| 130 | 10.100.130.0/24 | Both |
| 140 | 10.100.140.0/24 | DC1 |
| 150 | 10.100.150.0/24 | DC2 |
| 300 | 10.99.0.0/24, L3 VNI | Both |

- **Port plan:** leaves and border leaves use 1/1/5 and 1/1/6 towards the spines. All links use ports 1/1/1 to 1/1/10.
- **WAN links:** each carries VLAN 25xx for the underlay (10.10.0.0/26) and VLAN 26xx for the campus (10.20.0.0/26, VRF NORTH).
- **Interconnect:** each site converges on its own first, then the role `evpn_interconnect` enables the BGP sessions between the sites. After a restart of BGP or of a border leaf, `playbooks/restart-interconnect.yml` brings the sessions up again in the same order.
- **VLAN 110:** it is Layer 2 only, without a gateway. The leaves flood ARP on this service (`proxy-arp arp-suppression disable`), so that the hosts find each other.
- **Switch MACs:** the topology file gives port 1/1/1 of every switch its own MAC address. AOS uses it as the base for the switch MAC, the router MAC and the Ethernet segment IDs. If you add a switch, do the same.
- **MTU:** links use a 1500-byte IP MTU, so hosts are set to 1400 to leave room for VXLAN. In production, raise the MTU in the network instead.

## Automation

The inventory is the full description of the lab. The roles make the devices match it: what you add is created, what you change is modified, what you delete is removed.

| Playbook | Use |
|---|---|
| `playbooks/site.yml` | Configure everything. A second run changes nothing |
| `playbooks/configure-wan.yml`, `configure-switches.yml`, `connect-sites.yml` | One part of `site.yml` |
| `playbooks/check-lab.yml` | Check the sessions, the routes and the traffic |
| `playbooks/restart-interconnect.yml` | Bring the sessions between the sites up again, in order |
| `playbooks/move-vm.yml` | Move the VM to DC2 |

| Role | Use |
|---|---|
| [`omniswitch`](roles/omniswitch/README.md) | Everything on an OmniSwitch, with `ale.aos8` |
| [`evpn_interconnect`](roles/evpn_interconnect/README.md) | The sessions between the sites |
| [`wan_router`](roles/wan_router/README.md) | The WAN routers, SR Linux or SR OS |
| [`lab_checks`](roles/lab_checks/README.md) | The tests |

```
inventory/
  hosts.yml                        devices and groups
  group_vars/leaves/               shared by the four leaves
  group_vars/dc1_leaves/           shared by the leaves of DC1
  host_vars/dc1-leaf1/             only this switch: routing.yml, services.yml...
```

### Change something

To rename a service, edit its `description` in `inventory/group_vars/dc1_leaves/services.yml`, then look before you apply:

```bash
ansible-playbook playbooks/configure-switches.yml --limit dc1_leaves --check
ansible-playbook playbooks/configure-switches.yml --limit dc1_leaves
```

### Remove something

To remove VLAN 140, delete its entries:

- the service in `inventory/group_vars/dc1_leaves/services.yml`
- its access point in `inventory/host_vars/dc1-leaf2/services.yml`
- the interface `IRB-140` in `routing.yml` of both leaves
- the prefix `10.100.140.0/24` in `inventory/group_vars/border_leaves/route_policy.yml`

Then run it on the leaves and the border leaves, because the prefix is on the border leaves of both sites. The role removes everything in the right order:

```bash
ansible-playbook playbooks/configure-switches.yml --limit dc1_leaves,border_leaves
```

To remove the whole configuration of one switch:

```bash
ansible-playbook playbooks/configure-switches.yml --limit dc2-leaf2 -e omniswitch_state=absent
```

Run it without `-e omniswitch_state=absent` to configure the switch again. For a border leaf, run `playbooks/restart-interconnect.yml` after it.

## Resources

| CPUs | Deployment, checks included |
|---|---|
| 32 | 10 min 23 s |
| 12 | 10 min 45 s |
| 8 | 11 min 7 s |

The host uses about 27 GB of RAM with SR Linux and 28 GB with SR OS. The deployment takes the same time with both.

## Troubleshooting

| Problem | What to do |
|---|---|
| A switch stays in `starting` | `docker logs -f clab-evpn-multisite-<node>`. Allow 5 to 10 minutes, more on a busy host. |
| Ansible stops on a command | The message shows the command and the answer. Correct the inventory, then run `ansible-playbook playbooks/site.yml` again: only what is missing is sent. |
| The first ping between sites fails | Let it run for 20 to 30 s. The data plane of the virtual switches is simulated in software, so they learn addresses and converge more slowly than real hardware. |
| A host does not answer yet | Run `playbooks/check-lab.yml`: it lets every host announce itself. |
| BGP or a border leaf was restarted, or a border leaf was configured again | `ansible-playbook playbooks/restart-interconnect.yml`, then `check-lab.yml`. |
| Serial console of a switch | `telnet clab-evpn-multisite-<node> 5000` |

vAOS and the Nokia simulators are made for functional tests. Use real hardware for performance or failover timing.

## License

[MIT](LICENSE). It covers the files of this repository, not the vendor images and licenses, which you must get from each vendor.
