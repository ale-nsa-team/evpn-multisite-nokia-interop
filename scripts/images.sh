# Finds, imports or builds the container images. Sourced by deploy.sh.
# shellcheck shell=bash
#
# For each vendor, in this order:
#   1. the image named in VAOS_IMAGE / SRL_IMAGE / SROS_IMAGE
#   2. what is in images/<vendor>/ (docker archive, or VM files to build)
#   3. an image that already exists in Docker
#   4. SR Linux only: the public image from ghcr.io
VRNETLAB_REPO=https://github.com/srl-labs/vrnetlab
VRNETLAB_REF=${VRNETLAB_REF:-master}
SRL_DEFAULT=ghcr.io/nokia/srlinux:26.7.2

image_exists() { docker image inspect "$1" >/dev/null 2>&1; }

# newest_image <repository>   newest local tag, or nothing
newest_image() { docker images --format '{{.Repository}}:{{.Tag}}' "$1" | grep -v ':<none>$' | sort -V | tail -1 || true; }

# newest_vaos   newest local OmniSwitch tag. The release (R01, R02) counts before
# the build number: 8.11.69.R02 is newer than 8.11.162.R01.
newest_vaos() {
  docker images --format '{{.Repository}}:{{.Tag}}' vrnetlab/ale_vaos | grep -v ':<none>$' \
    | sed -E 's/^(.*:([0-9]+\.[0-9]+)\.([0-9]+)\.(R[0-9]+))$/\2.\4.\3 \1/; t; s/^/0 /' \
    | sort -V | tail -1 | cut -d' ' -f2 || true
}

# only_one <what> <list>   prints the list if it has at most one line
only_one() {
  [ "$(echo "$2" | grep -c .)" -le 1 ] || die "several files for $1, keep only one version:"$'\n'"$2"
  echo "$2"
}

# find_one <directory> <glob>
find_one() { only_one "$2" "$(find "$1" -maxdepth 1 -type f -iname "$2" | sort)"; }

# find_archive <directory>   docker image archive (docker save), if any
find_archive() {
  only_one "docker archive" "$(find "$1" -maxdepth 1 -type f \( -iname '*.tar' -o -iname '*.tar.gz' -o -iname '*.tgz' \) \
    ! -iname '*chassis_info*' | sort)"
}

# load_archive <file>   docker load, prints the image name
load_archive() {
  local out name
  out=$(docker load -i "$1") || die "docker load failed for $1"
  name=$(echo "$out" | sed -n 's/^Loaded image: //p' | tail -1)
  [ -n "$name" ] || die "$1 holds no named image"
  echo "$name"
}

get_vrnetlab() {
  local dir=$ROOT/.build/vrnetlab
  command -v make >/dev/null || die "make is needed to build images (apt install make)"
  command -v git  >/dev/null || die "git is needed to build images"
  mkdir -p "$dir"
  git -C "$dir" init -q
  git -C "$dir" fetch -q --depth 1 "$VRNETLAB_REPO" "$VRNETLAB_REF" || die "cannot download vrnetlab"
  git -C "$dir" checkout -qf FETCH_HEAD
}

# build <vrnetlab directory> <image>
build() {
  echo "  building $2, this takes a few minutes the first time"
  if ! make -C "$ROOT/.build/vrnetlab/$1" docker-image > "$ROOT/.build/build.log" 2>&1 || ! image_exists "$2"; then
    tail -20 "$ROOT/.build/build.log" >&2
    die "image build failed, full log in .build/build.log"
  fi
}

# clean_vm_files <vrnetlab directory>   remove VM files left by a build
clean_vm_files() {
  find "$ROOT/.build/vrnetlab/$1" -maxdepth 1 -type f \
    \( -name '*.qcow2' -o -name '*-ramdisk.gz' -o -name '*-bzImage' -o -name '*-chassis_info.tar' \) -delete
}

prepare_vaos() {
  local dir=$ROOT/images/vaos ctx=$ROOT/.build/vrnetlab/ale/vaos disk ramdisk kernel chassis archive version f
  if [ -n "${VAOS_IMAGE:-}" ]; then
    image_exists "$VAOS_IMAGE" || die "VAOS_IMAGE=$VAOS_IMAGE does not exist in Docker"
    ok "OmniSwitch: $VAOS_IMAGE (from VAOS_IMAGE)"; return
  fi
  archive=$(find_archive "$dir") || exit 1
  if [ -n "$archive" ]; then
    VAOS_IMAGE=$(load_archive "$archive") || exit 1
    ok "OmniSwitch: $VAOS_IMAGE (imported)"; return
  fi
  disk=$(find_one "$dir" '*.qcow2') || exit 1
  if [ -n "$disk" ]; then
    ramdisk=$(find_one "$dir" '*ramdisk*.gz') || exit 1
    kernel=$(find_one "$dir" '*bzImage*') || exit 1
    chassis=$(find_one "$dir" '*chassis_info*.tar') || exit 1
    for f in "ramdisk:$ramdisk" "bzImage:$kernel" "chassis_info:$chassis"; do
      [ -n "${f#*:}" ] || die "images/vaos/ has a .qcow2 but no ${f%%:*} file: all four vAOS files are needed"
    done
    # vaos-8.11.162.R01.qcow2 -> 8.11.162.R01, vAOS8x_26R02.qcow2 -> 26R02, vAOS8x.qcow2 -> local
    version=$(basename "$disk" .qcow2 | sed -E 's/^(vaos-|vAOS8x[_-]?)//I')
    [ -n "$version" ] || version=local
    VAOS_IMAGE=vrnetlab/ale_vaos:$version
    if ! image_exists "$VAOS_IMAGE"; then
      get_vrnetlab
      clean_vm_files ale/vaos
      cp "$disk"    "$ctx/vaos-$version.qcow2"
      cp "$ramdisk" "$ctx/vaos-$version-ramdisk.gz"
      cp "$kernel"  "$ctx/vaos-$version-bzImage"
      cp "$chassis" "$ctx/vaos-$version-chassis_info.tar"
      build ale/vaos "$VAOS_IMAGE"
      clean_vm_files ale/vaos
    fi
    ok "OmniSwitch: $VAOS_IMAGE (from images/vaos/)"; return
  fi
  VAOS_IMAGE=$(newest_vaos)
  [ -n "$VAOS_IMAGE" ] || die "no OmniSwitch image: put the vAOS files in images/vaos/ (see README, Images)"
  ok "OmniSwitch: $VAOS_IMAGE (already in Docker)"
}

prepare_srlinux() {
  local archive
  if [ -z "${SRL_IMAGE:-}" ]; then
    archive=$(find_archive "$ROOT/images/srlinux") || exit 1
    if [ -n "$archive" ]; then SRL_IMAGE=$(load_archive "$archive") || exit 1; else SRL_IMAGE=$SRL_DEFAULT; fi
  fi
  if ! image_exists "$SRL_IMAGE"; then
    echo "  downloading $SRL_IMAGE, this can take several minutes the first time"
    docker pull "$SRL_IMAGE" || die "cannot pull $SRL_IMAGE"
  fi
  ok "SR Linux:   $SRL_IMAGE"
}

prepare_sros() {
  local dir=$ROOT/images/sros ctx=$ROOT/.build/vrnetlab/nokia/sros disk archive version
  if [ -z "${SROS_LICENSE:-}" ]; then
    [ -s "$dir/license.txt" ] || die "SR OS needs a license: put it in images/sros/license.txt"
    SROS_LICENSE=$dir/license.txt
  fi
  if [ -n "${SROS_IMAGE:-}" ]; then
    image_exists "$SROS_IMAGE" || die "SROS_IMAGE=$SROS_IMAGE does not exist in Docker"
    ok "SR OS:      $SROS_IMAGE (from SROS_IMAGE)"; return
  fi
  archive=$(find_archive "$dir") || exit 1
  if [ -n "$archive" ]; then
    SROS_IMAGE=$(load_archive "$archive") || exit 1
    ok "SR OS:      $SROS_IMAGE (imported)"; return
  fi
  disk=$(find_one "$dir" '*.qcow2') || exit 1
  if [ -n "$disk" ]; then
    version=$(basename "$disk" .qcow2 | sed -nE 's/^sros-vm-([0-9]+\.[0-9]+\.[A-Z][0-9]+(-[0-9]+)?)$/\1/p')
    [ -n "$version" ] || die "rename $(basename "$disk") to sros-vm-<version>.qcow2, for example sros-vm-22.7.R2.qcow2"
    SROS_IMAGE=vrnetlab/nokia_sros:$version
    if ! image_exists "$SROS_IMAGE"; then
      get_vrnetlab
      clean_vm_files nokia/sros
      cp "$disk" "$ctx/"
      build nokia/sros "$SROS_IMAGE"
      clean_vm_files nokia/sros
    fi
    ok "SR OS:      $SROS_IMAGE (from images/sros/)"; return
  fi
  SROS_IMAGE=$(newest_image vrnetlab/nokia_sros)
  [ -n "$SROS_IMAGE" ] || die "no SR OS image: put sros-vm-<version>.qcow2 in images/sros/ (see README, Images)"
  ok "SR OS:      $SROS_IMAGE (already in Docker)"
}
