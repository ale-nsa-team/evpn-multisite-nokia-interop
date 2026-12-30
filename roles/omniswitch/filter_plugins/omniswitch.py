"""Filters of the omniswitch role."""


def _key(item, keys):
    key = {name: item[name] for name in keys if item.get(name) is not None}
    if key.get("vrf") == "default":
        del key["vrf"]
    return key


def omniswitch_stale(current, wanted, keys):
    """The entries of the switch that are not wanted, reduced to their keys.

    The result is the config of a resource module with state deleted.
    """
    wanted = [_key(item, keys) for item in wanted or []]
    return [key for key in (_key(item, keys) for item in current or []) if key not in wanted]


def omniswitch_bgp_unchanged_sessions(config, current, held):
    """The BGP configuration, without a change in what is enabled.

    BGP itself and the neighbors in held keep the administrative state of the switch,
    disable when they are new. They are enabled later, by another task.
    """
    states = {item["neighbor_address"]: item.get("admin_state") for item in (current or {}).get("neighbors") or []}
    neighbors = []
    for item in config.get("neighbors") or []:
        if item["neighbor_address"] in held:
            item = dict(item, admin_state=states.get(item["neighbor_address"]) or "disable")
        neighbors.append(item)
    state = (current or {}).get("admin_state") or "disable"
    return dict(config, neighbors=neighbors, admin_state=state)


def omniswitch_ospf_complete(config, interfaces):
    """The complete OSPF configuration, to remove what is not in it.

    The interfaces of each area are inside the area, and a VRF without a redistribution
    has an empty list: aos8_ospfv2 keeps what a task leaves out.
    """

    def areas(entry, vrf):
        result = []
        for area in entry.get("areas") or []:
            members = [
                {"interface": item["name"], "admin_state": item.get("admin_state", "disable")}
                for item in interfaces
                if (item.get("vrf") or "default") == vrf and item["area_id"] == area["area_id"]
            ]
            result.append(dict(area, interfaces=members) if members else dict(area))
        return result

    def complete(entry, vrf):
        return dict({"redistribute": []}, **dict(entry, areas=areas(entry, vrf)))

    result = complete(config, "default")
    if config.get("vrfs"):
        result["vrfs"] = [complete(entry, entry["vrf"]) for entry in config["vrfs"]]
    return result


def omniswitch_static_routes_stale(current, wanted):
    """The next hops of the switch that are not wanted, as config of aos8_static_routes."""

    def hops(config):
        return [
            (entry.get("vrf") or "default", route["dest"], hop.get("forward_router_address"), hop.get("interface"))
            for entry in config or []
            for route in entry.get("routes") or []
            for hop in route.get("next_hops") or []
        ]

    wanted = hops(wanted)
    result = []
    for vrf, dest, address, interface in hops(current):
        if (vrf, dest, address, interface) not in wanted:
            hop = {"forward_router_address": address} if address else {"interface": interface}
            result.append({"vrf": vrf, "routes": [{"dest": dest, "next_hops": [hop]}]})
    return result


class FilterModule:
    """Declares the filters."""

    def filters(self):
        return {
            "omniswitch_stale": omniswitch_stale,
            "omniswitch_bgp_unchanged_sessions": omniswitch_bgp_unchanged_sessions,
            "omniswitch_static_routes_stale": omniswitch_static_routes_stale,
            "omniswitch_ospf_complete": omniswitch_ospf_complete,
        }
