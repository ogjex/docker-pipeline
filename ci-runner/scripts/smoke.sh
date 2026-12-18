#!/usr/bin/env bash
# Usage: smoke.sh [name|all]    Runs every command in tests/<name>.cmds inside the image.
set -euo pipefail
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/lib.sh"

failed=0
while IFS= read -r name; do
  ref="$(image_ref "$name")"; file="$ROOT/tests/$name.cmds"
  [ -f "$file" ] || die "missing $file"
  echo "==> testing $ref"
  while IFS= read -r cmd; do
    case "$cmd" in ''|'#'*) continue ;; esac
    if docker run --rm --entrypoint sh "$ref" -c "$cmd" >/dev/null 2>&1; then
      echo "  ok    $cmd"
    else
      echo "  FAIL  $cmd"; failed=1
    fi
  done < "$file"
done < <(select_images "${1:-all}")
exit "$failed"
