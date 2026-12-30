# lab_checks

Checks the lab without changing it.

| Entry point | Runs on | Use |
|---|---|---|
| `main` | Each switch | BGP EVPN sessions, and the routes of the border leaves |
| `report` | localhost | Traffic between the hosts, then the result of every check |

Variables: [`defaults/main.yml`](defaults/main.yml).
