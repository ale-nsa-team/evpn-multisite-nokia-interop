# wan_router

Configures a WAN core router that only routes IP: interfaces, OSPF for the underlay, and a second routing instance for the campus. The same variables work for both systems.

| `wan_router_provider` | Collection | What is removed |
|---|---|---|
| `srlinux` | `nokia.srlinux` | What is no longer in the variables, inside the interfaces and network instances of the role |
| `sros` | `nokia.sros` | Nothing: the role adds and modifies |

Variables: [`defaults/main.yml`](defaults/main.yml).
