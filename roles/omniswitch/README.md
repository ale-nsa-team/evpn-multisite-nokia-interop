# omniswitch

Configures an OmniSwitch from variables, with the modules of `ale.aos8`. The variables are the full target configuration: what you add is created, what you change is modified, what you delete is removed from the switch.

## How it works

1. `prune.yml` removes what is on the switch and no longer in the variables, in the reverse order of the creation. For example, the access points of a service are removed before the service.
2. The other files create and modify, each module with `state: replaced`.
3. The configuration is saved once, and only after a change.

The management interface, VLAN 1 and the VLANs of the routed ports are never removed. A port that is not in `omniswitch_interfaces` goes back to its default settings: a disabled port is enabled again.

## Variables

All are in [`defaults/main.yml`](defaults/main.yml), with their format in [`meta/argument_specs.yml`](meta/argument_specs.yml). The role checks them before it starts.

| Variable | Default | Use |
|---|---|---|
| `omniswitch_state` | `present` | `absent` removes the configuration |
| `omniswitch_prune` | `true` | `false` never removes anything |
| `omniswitch_save` | `true` | Save to flash after a change |
| `omniswitch_bgp_held_neighbors` | `[]` | BGP neighbors that another role enables |

## Tags

One tag runs one part, on a switch that already has the parts before it: `omniswitch_prune`, `omniswitch_system`, `omniswitch_switching`, `omniswitch_routing`, `omniswitch_bgp_evpn`, `omniswitch_services`, `omniswitch_route_policy`.

## Example

```yaml
- name: Configure the switches
  hosts: switches
  gather_facts: false
  roles:
    - role: omniswitch
```
