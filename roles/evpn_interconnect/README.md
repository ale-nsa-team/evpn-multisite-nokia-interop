# evpn_interconnect

Connects EVPN sites through their border leaves. The BGP sessions between the sites are enabled only once each border leaf knows its own subnets. This way each site uses its own leaves for the stretched subnets.

| Entry point | Use |
|---|---|
| `main` | Waits for the local routes, enables the sessions, waits for the routes of the other site |
| `check` | Sets `evpn_interconnect_local_ok` and `evpn_interconnect_remote_ok`, changes nothing |
| `restart` | Restarts BGP with the interconnect down. Run `main` after it |

Variables: [`defaults/main.yml`](defaults/main.yml).
