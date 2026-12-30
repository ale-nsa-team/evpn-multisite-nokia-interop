#!/usr/bin/env bash
# Deploys the full EVPN multi-site lab: images, topology, configuration with Ansible, checks.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$ROOT"
# shellcheck source=scripts/lib.sh
. scripts/lib.sh
# shellcheck source=scripts/images.sh
. scripts/images.sh

usage() {
  cat <<EOF
Usage: ./deploy.sh [options]
  --wan srlinux   WAN routers run Nokia SR Linux: public image, no license (default)
  --wan sros      WAN routers run Nokia SR OS (vSIM): needs an image and a license
  --images-only   prepare the container images and stop
  -h, --help      this help
EOF
}

WAN=srlinux IMAGES_ONLY=false
while [ $# -gt 0 ]; do
  case $1 in
    --wan) [ $# -ge 2 ] || { usage; exit 1; }; WAN=$2; shift ;;
    --images-only) IMAGES_ONLY=true ;;
    -h|--help) usage; exit 0 ;;
    *) usage; exit 1 ;;
  esac
  shift
done
case $WAN in
  srlinux) TOPO=evpn-multisite.clab.yml ;;
  sros)    TOPO=evpn-multisite-sros.clab.yml ;;
  *) usage; exit 1 ;;
esac

step "Checking the host"
[ "$(uname -sm)" = "Linux x86_64" ] || die "an x86_64 Linux host is needed"
docker info >/dev/null 2>&1 || die "Docker is not running, or this user cannot use it (sudo usermod -aG docker \$USER)"
if ! $IMAGES_ONLY; then
  command -v containerlab >/dev/null || die "containerlab is missing: https://containerlab.dev/install/"
  # first release with the ale_vaos kind
  CLAB_VERSION=$(containerlab version 2>/dev/null | sed -nE 's/^ *version: *v?([0-9.]+).*/\1/p' | head -1)
  [ "$(printf '0.83.0\n%s\n' "${CLAB_VERSION:-0}" | sort -V | head -1)" = 0.83.0 ] ||
    die "containerlab 0.83.0 or later is needed, found ${CLAB_VERSION:-unknown} (sudo containerlab version upgrade)"
  [ -e /dev/kvm ] || die "/dev/kvm is missing: turn on (nested) virtualization for this host"
  MEM=$(awk '/MemAvailable/ {print int($2/1048576)}' /proc/meminfo)
  NEED=26
  [ "$WAN" = srlinux ] || NEED=32
  [ "$MEM" -ge "$NEED" ] || warn "$MEM GB of RAM available, the lab needs about $NEED GB"
  [ "$(nproc)" -ge 8 ] || warn "$(nproc) CPUs: at least 8 are needed"
  if docker ps -a --format '{{.Names}}' | grep "^clab-$LAB-" >/dev/null; then
    die "the lab is already deployed: run ./destroy.sh first"
  fi
fi
ok "host ready"

step "Preparing the images"
mkdir -p .build
prepare_vaos
"prepare_$WAN"
HOST_IMAGE=${HOST_IMAGE:-ghcr.io/srl-labs/network-multitool}
export VAOS_IMAGE SRL_IMAGE=${SRL_IMAGE:-} SROS_IMAGE=${SROS_IMAGE:-} SROS_LICENSE=${SROS_LICENSE:-} HOST_IMAGE
if $IMAGES_ONLY; then exit 0; fi

step "Preparing Ansible"
prepare_ansible

step "Starting the lab"
clab deploy -t "$TOPO"

step "Waiting for the switches to boot"
START=$SECONDS
PENDING=$VAOS_NODES
# SR OS is a virtual machine too
[ "$WAN" = srlinux ] || PENDING="$PENDING $WAN_NODES"
while :; do
  NEXT=
  for n in $PENDING; do
    if [ "$(docker inspect -f '{{.State.Health.Status}}' "$(node "$n")" 2>/dev/null)" = healthy ]; then
      case $n in wan*) ok "$n"; continue ;; esac
      LOG=$(docker logs "$(node "$n")" 2>&1 | grep -aoE 'startup config (pushed|line rejected): .*' || true)
      case $LOG in
        *", 0 rejected"*) ok "$n" ;;
        '') die "$n is up but has no SSH access, see: docker logs $(node "$n"). Run ./destroy.sh and ./deploy.sh again" ;;
        *) warn "$n: some commands were rejected"; echo "$LOG" >&2 ;;
      esac
    else
      NEXT="$NEXT $n"
    fi
  done
  PENDING=$NEXT
  [ -n "$PENDING" ] || break
  [ $((SECONDS - START)) -lt "${BOOT_TIMEOUT:-2400}" ] || die "still not ready:$PENDING (docker logs -f clab-$LAB-<node>)"
  sleep 10
done

step "Configuring the lab with Ansible"
play() { "$ROOT/.venv/bin/ansible-playbook" "playbooks/$1.yml" "${@:2}"; }
printf -- '---\nwan_router_provider: %s\n' "$WAN" > inventory/group_vars/wan/provider.yml
play site || die "the configuration is not complete. Correct the cause, then: .venv/bin/ansible-playbook playbooks/site.yml"

step "Checking the lab"
# right after the start, a new flow between the sites can need more time
if ! play check-lab -e "lab_checks_ping_time=${PING_TIME:-90}"; then
  warn "some checks are not OK yet: wait a minute and run .venv/bin/ansible-playbook playbooks/check-lab.yml again"
  exit 1
fi

cat <<EOF

${B}The lab is ready.${N}
  Switch:    ssh admin@clab-$LAB-dc1-leaf1        (password Switch@123)
  Host:      docker exec -it clab-$LAB-dc1-h1 ping 10.100.130.201
  Checks:    .venv/bin/ansible-playbook playbooks/check-lab.yml
  VM move:   .venv/bin/ansible-playbook playbooks/move-vm.yml
  Stop:      ./destroy.sh
EOF
