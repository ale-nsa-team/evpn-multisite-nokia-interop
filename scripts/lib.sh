# Shared settings and functions, sourced by the other scripts.
# shellcheck shell=bash disable=SC2034
LAB=evpn-multisite
VAOS_NODES="dc1-spine1 dc1-spine2 dc1-leaf1 dc1-leaf2 dc1-bl1 dc1-bl2 dc1-server
            dc2-spine1 dc2-spine2 dc2-leaf1 dc2-leaf2 dc2-bl1 dc2-bl2"
WAN_NODES="wan1 wan2 wan3"
HOST_NODES="dc1-h1 dc1-h2 dc1-h3 dc1-h4 dc2-h1 dc2-h2 dc2-h3 dc2-h4 dc2-vmhost campus"

if [ -t 1 ]; then G=$'\e[32m' R=$'\e[31m' Y=$'\e[33m' B=$'\e[1m' N=$'\e[0m'; else G='' R='' Y='' B='' N=''; fi
step() { echo; echo "${B}==> $*${N}"; }
ok()   { echo "  ${G}ok${N}    $*"; }
warn() { echo "  ${Y}warn${N}  $*" >&2; }
fail() { echo "  ${R}fail${N}  $*" >&2; }
die()  { fail "$*"; exit 1; }

node() { echo "clab-$LAB-$1"; }

# announce_hosts   each host sends a gratuitous ARP, as a server does when its
# port comes up. The hosts start before the switches, so they do it again here.
announce_hosts() {
  local n
  for n in $HOST_NODES; do
    docker exec "$(node "$n")" sh -c '
      ip -4 -o addr show up scope global | grep -v " eth0 " | while read -r _ dev _ ip _; do
        arping -q -U -c 2 -I "$dev" "${ip%/*}"
      done' >/dev/null 2>&1 &
  done
  wait
}

# containerlab needs root, or membership of the clab_admins group
clab() {
  if [ "$(id -u)" = 0 ] || id -nG | grep -qw clab_admins; then
    containerlab "$@"
  else
    sudo env VAOS_IMAGE="${VAOS_IMAGE:-}" SRL_IMAGE="${SRL_IMAGE:-}" SROS_IMAGE="${SROS_IMAGE:-}" \
      SROS_LICENSE="${SROS_LICENSE:-}" HOST_IMAGE="${HOST_IMAGE:-}" containerlab "$@"
  fi
}

# prepare_ansible   Ansible in .venv and its collections in collections/, once
prepare_ansible() {
  local stamp python
  stamp=$(cat "$ROOT/requirements.txt" "$ROOT/requirements.yml" | sha256sum | cut -c1-16)
  if [ "$(cat "$ROOT/.venv/lab-stamp" 2>/dev/null)" != "$stamp" ]; then
    for python in python3 python3.14 python3.13 python3.12; do
      if "$python" -c 'import sys, ensurepip; sys.exit(sys.version_info < (3, 12))' 2>/dev/null; then break; fi
      python=
    done
    [ -n "$python" ] || die "Python 3.12 or later with venv is needed (Ubuntu: sudo apt install python3-venv)"
    "$python" -m venv "$ROOT/.venv"
    "$ROOT/.venv/bin/pip" install -q --disable-pip-version-check -r "$ROOT/requirements.txt" || die "cannot install Ansible"
    "$ROOT/.venv/bin/ansible-galaxy" collection install -r "$ROOT/requirements.yml" -p "$ROOT/collections" --no-deps --force >/dev/null ||
      die "cannot install the Ansible collections"
    echo "$stamp" > "$ROOT/.venv/lab-stamp"
  fi
  ok "$("$ROOT/.venv/bin/ansible" --version 2>/dev/null | head -1)"
}
