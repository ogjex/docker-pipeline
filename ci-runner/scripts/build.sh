#!/usr/bin/env bash
# Usage: build.sh [name|all]     Builds images/<name> as ci-<name>:<VERSION>
# Env:   PLATFORM=linux/arm64    optional, passed to docker build --platform
set -euo pipefail
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/lib.sh"

args=()
while IFS= read -r line; do
  line="${line%%#*}"; line="${line//[[:space:]]/}"
  [ -n "$line" ] && args+=(--build-arg "$line")
done < "$ROOT/versions.env"
[ -z "${PLATFORM:-}" ] || args+=(--platform "$PLATFORM")

while IFS= read -r name; do
  ref="$(image_ref "$name")"
  echo "==> building $ref"
  DOCKER_BUILDKIT=1 docker build "${args[@]}" -t "$ref" "$ROOT/images/$name"
done < <(select_images "${1:-all}")
