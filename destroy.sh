#!/usr/bin/env bash
# Stops the lab and deletes its files. Images are kept.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$ROOT"
# shellcheck source=scripts/lib.sh
. scripts/lib.sh
clab destroy --name "$LAB" --cleanup
