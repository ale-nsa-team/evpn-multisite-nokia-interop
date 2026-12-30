#!/bin/sh
# Runs inside a host container.
# Usage: host-net.sh <vlan|untagged> <address/len> <gateway|none> <mac>
VLAN=$1 ADDR=$2 GW=$3 MAC=$4

ip link set eth1 down
ip link set eth1 address "$MAC"
ip link set eth1 up
# let the virtual switches see complete checksums
ethtool -K eth1 tx off >/dev/null 2>&1

DEV=eth1
if [ "$VLAN" != untagged ]; then
  DEV=eth1.$VLAN
  ip link show "$DEV" >/dev/null 2>&1 || ip link add link eth1 name "$DEV" type vlan id "$VLAN"
fi
# room for the 50-byte VXLAN header on 1500-byte links
ip link set "$DEV" mtu 1400 up
ip addr replace "$ADDR" dev "$DEV"
[ "$GW" = none ] || ip route replace default via "$GW" dev "$DEV"
exit 0
