# Shared helpers; source this, don't run it.
ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd -P)"

die() { echo "error: $*" >&2; exit 1; }

# names of all images (folders in images/ that contain a Dockerfile)
image_names() {
  local d
  for d in "$ROOT"/images/*/; do
    [ -f "$d/Dockerfile" ] && basename "$d"
  done
}

image_exists() { [ -f "$ROOT/images/$1/Dockerfile" ]; }

# ci-<name>:<version>
image_ref() {
  image_exists "$1" || die "unknown image '$1' (have: $(image_names | tr '\n' ' '))"
  local v; v="$(tr -d '[:space:]' < "$ROOT/images/$1/VERSION")"
  [ -n "$v" ] || die "images/$1/VERSION is empty"
  echo "ci-$1:$v"
}

# resolve "all" or a name into a list of names, one per line
select_images() {
  if [ "${1:-all}" = all ]; then image_names; else image_exists "$1" || die "unknown image '$1'"; echo "$1"; fi
}
