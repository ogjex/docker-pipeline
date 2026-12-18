#!/usr/bin/env bash
# Prints one runner label per image: <name>:docker://ci-<name>:<version>
set -euo pipefail
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/lib.sh"
while IFS= read -r name; do echo "$name:docker://$(image_ref "$name")"; done < <(image_names)
