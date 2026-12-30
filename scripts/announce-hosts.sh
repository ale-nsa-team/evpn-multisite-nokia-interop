#!/usr/bin/env bash
# Each host sends a gratuitous ARP, as a server does when its port comes up.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/lib.sh
. "$ROOT/scripts/lib.sh"
announce_hosts
