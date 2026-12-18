#!/usr/bin/env bash
# Renders runner/config.tmpl.yml + runner/.env into runner/config.yml (mode 600; contains the token).
set -euo pipefail
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/lib.sh"

ENV_FILE="${ENV_FILE:-$ROOT/runner/.env}"
[ -f "$ENV_FILE" ] || die "missing $ENV_FILE (copy runner/env.example to runner/.env)"
set -a; . "$ENV_FILE"; set +a
for v in FORGEJO_URL RUNNER_UUID RUNNER_TOKEN; do
  [ -n "${!v:-}" ] || die "$v is not set in $ENV_FILE"
done
FORGEJO_NETWORK="${FORGEJO_NETWORK:-forgejo}"
RUNNER_CAPACITY="${RUNNER_CAPACITY:-1}"
[[ "$RUNNER_CAPACITY" =~ ^[0-9]+$ ]] || die "RUNNER_CAPACITY must be a number"

labels=(); while IFS= read -r l; do labels+=("$l"); done < <("$ROOT/scripts/labels.sh")

out="$ROOT/runner/config.yml"; umask 077; : > "$out"
while IFS= read -r line; do
  if [[ "$line" =~ ^([[:space:]]*)@LABELS@$ ]]; then
    for l in "${labels[@]}"; do printf '%s- "%s"\n' "${BASH_REMATCH[1]}" "$l" >> "$out"; done
    continue
  fi
  # the quotes around the replacements stop bash 5.2 treating "&" in a value as "the matched text"
  line="${line//@URL@/"$FORGEJO_URL"}"; line="${line//@UUID@/"$RUNNER_UUID"}"
  line="${line//@TOKEN@/"$RUNNER_TOKEN"}"; line="${line//@NETWORK@/"$FORGEJO_NETWORK"}"
  line="${line//@CAPACITY@/"$RUNNER_CAPACITY"}"
  printf '%s\n' "$line" >> "$out"
done < "$ROOT/runner/config.tmpl.yml"
echo "wrote $out (${#labels[@]} image label(s))"
