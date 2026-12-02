#!/usr/bin/env bash
# Creates a Forgejo repo from a template and configures it for the security pipeline.
# Usage: ./new-repo.sh [repo-name]      (reads ./.env, or the file in $ENV_FILE)
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  new-repo.sh [org=<org>] repo=<name> [owner=<user>] [gitignore=<name,name,...>]
  new-repo.sh help

Arguments (key=value, in any order):
  org=<org>          Organisation to create the repo in.   Default: ORG from .env
  repo=<name>        Name of the new repo.                 Required (or REPO in .env)
  owner=<user>       Forgejo user to add as admin collaborator.   Default: OWNER_USER from .env, else none
  gitignore=<names>  Comma-separated names; each one is a file .gitignores/<name>.gitignore
                     in the template repo, merged after base.gitignore.
                     gitignore=   (empty) means base only.  Default: GITIGNORE from .env

Everything else (Forgejo URL, tokens, template, secrets, variables, README, branch
protection, DefectDojo) is read from ./.env, or from the file named in $ENV_FILE.
Arguments override the matching .env values.

Examples:
  new-repo.sh repo=billing-api
  new-repo.sh org=platform repo=billing-api owner=alice gitignore=python,go
  ENV_FILE=~/forgejo-prod.env new-repo.sh repo=billing-api gitignore=
USAGE
}
# ---- command line (key=value) -------------------------------------------
cli_org=""; cli_repo=""; cli_owner=""; cli_gitignore=""; have_org=false; have_repo=false; have_owner=false; have_gitignore=false
for arg in "$@"; do
  case "$arg" in
    -h|--help|help) usage; exit 0 ;;
    org=*)       cli_org="${arg#org=}";             have_org=true ;;
    repo=*)      cli_repo="${arg#repo=}";           have_repo=true ;;
    owner=*)     cli_owner="${arg#owner=}";         have_owner=true ;;
    gitignore=*) cli_gitignore="${arg#gitignore=}"; have_gitignore=true ;;
    *) echo "unknown argument: $arg" >&2; echo >&2; usage >&2; exit 2 ;;
  esac
done

ENV_FILE="${ENV_FILE:-.env}"
[ -f "$ENV_FILE" ] || { echo "missing $ENV_FILE (copy env.example to .env)" >&2; exit 1; }
set -a; source "$ENV_FILE"; set +a

# command line overrides .env
if [ "$have_org" = true ];       then ORG="$cli_org"; fi
if [ "$have_repo" = true ];      then REPO="$cli_repo"; fi
if [ "$have_owner" = true ];     then OWNER_USER="$cli_owner"; fi
if [ "$have_gitignore" = true ]; then GITIGNORE="$cli_gitignore"; fi
ORG="${ORG:-}"; REPO="${REPO:-}"; OWNER_USER="${OWNER_USER:-}"
[ -n "$REPO" ] || { echo "repo=<name> is required" >&2; echo >&2; usage >&2; exit 2; }
[ -n "$ORG" ]  || { echo "org=<org> is required (or set ORG in $ENV_FILE)" >&2; echo >&2; usage >&2; exit 2; }
# these end up in URL paths, so only allow safe characters
for pair in "org:$ORG" "repo:$REPO" "owner:$OWNER_USER"; do
  [[ "${pair#*:}" =~ ^[A-Za-z0-9._-]*$ ]] || { echo "invalid ${pair%%:*}: '${pair#*:}' (allowed: letters, digits, . _ -)" >&2; exit 2; }
done
[[ "${GITIGNORE:-}" =~ ^[A-Za-z0-9._,\ -]*$ ]] || { echo "invalid gitignore: '${GITIGNORE}' (use names separated by commas)" >&2; exit 2; }

SECRETS="${SECRETS:-DD_TOKEN DT_TOKEN SONAR_TOKEN CI_PR_TOKEN}"
GITIGNORE="${GITIGNORE:-}"                                   # names, space or comma separated
GITIGNORE_REPO_DIR="${GITIGNORE_REPO_DIR:-.gitignores}"      # folder inside the template repo
README="${README:-# Welcome to the readme of this wonderful, freshly created repo.}"   # README= (empty) skips this step
VARIABLES="${VARIABLES:-DD_URL SONAR_URL DT_URL}"
PROTECT_BRANCH="${PROTECT_BRANCH:-true}"
REQUIRED_APPROVALS="${REQUIRED_APPROVALS:-0}"
CHECKS="${CHECKS:-pr-security / secrets (pull_request),pr-security / sonar (pull_request),pr-security / sbom (pull_request),pr-security / iac (pull_request)}"

# ---- validate all inputs before touching the server ----------------------
missing=0
for v in FORGEJO_URL FORGEJO_API_TOKEN ORG REPO TEMPLATE $SECRETS $VARIABLES; do
  [ -n "${!v:-}" ] || { echo "missing required value: $v" >&2; missing=1; }
done
[ "$missing" -eq 0 ] || exit 1
for n in $SECRETS $VARIABLES; do   # Forgejo/Gitea reject these prefixes
  if [[ "${n,,}" =~ ^(gitea|forgejo|github)(_|$) ]]; then
    echo "name '$n' is not allowed by Forgejo; rename it (e.g. CI_PR_TOKEN)" >&2; exit 1
  fi
done
API="${FORGEJO_URL%/}/api/v1"

# ---- API helpers ----------------------------------------------------------
# call METHOD PATH [json]  -> sets API_CODE and API_BODY, never exits on HTTP errors
call() {
  local method="$1" path="$2" body="${3:-}" out
  local args=(-sS -w '\n%{http_code}' -X "$method"
              -H "Authorization: token $FORGEJO_API_TOKEN" -H 'Content-Type: application/json')
  [ -n "$body" ] && args+=(-d @-)
  out=$(printf '%s' "$body" | curl "${args[@]}" "$API$path") \
    || { echo "cannot reach $API" >&2; exit 1; }
  API_CODE=${out##*$'\n'}; API_BODY=${out%$'\n'*}
}

# must METHOD PATH [json] -> like call, but exits on a non-2xx status
must() {
  call "$@"
  case "$API_CODE" in 2*) ;; *) echo "FAILED $1 $2 -> HTTP $API_CODE: $API_BODY" >&2; exit 1 ;; esac
}

# put_file PATH BASE64 MESSAGE : create the file, or replace it if it exists, on the default branch
put_file() {
  local path="$1" b64="$2" msg="$3" sha
  call GET "/repos/$ORG/$REPO/contents/$path"
  if [ "$API_CODE" = 200 ]; then
    sha=$(echo "$API_BODY" | jq -r .sha)
    must PUT "/repos/$ORG/$REPO/contents/$path" \
      "$(jq -n --arg c "$b64" --arg s "$sha" --arg m "$msg" '{content:$c, sha:$s, message:$m}')"
  else
    must POST "/repos/$ORG/$REPO/contents/$path" \
      "$(jq -n --arg c "$b64" --arg m "$msg" '{content:$c, message:$m}')"
  fi
}

# ---- 1. preflight ---------------------------------------------------------
call GET "/orgs/$ORG"
[ "$API_CODE" = 200 ] || { echo "organisation '$ORG' not reachable (HTTP $API_CODE): token or name wrong?" >&2; exit 1; }
call GET "/repos/$ORG/$REPO"
[ "$API_CODE" = 404 ] || { echo "repo $ORG/$REPO already exists (HTTP $API_CODE), aborting" >&2; exit 1; }

# the template must contain the selected .gitignore files (and optionally base.gitignore)
for n in ${GITIGNORE//,/ }; do
  call GET "/repos/$TEMPLATE/raw/$GITIGNORE_REPO_DIR/$n.gitignore"
  [ "$API_CODE" = 200 ] || { echo "template $TEMPLATE has no $GITIGNORE_REPO_DIR/$n.gitignore (HTTP $API_CODE)" >&2; exit 1; }
done
call GET "/repos/$TEMPLATE/raw/$GITIGNORE_REPO_DIR/base.gitignore"
if [ "$API_CODE" = 200 ]; then use_base=true; else use_base=false; fi

# ---- 2. create from template ---------------------------------------------
echo "Creating $ORG/$REPO from template $TEMPLATE"
payload=$(jq -n --arg owner "$ORG" --arg name "$REPO" --arg desc "${DESCRIPTION:-}" \
  --argjson private "${PRIVATE:-true}" \
  '{owner:$owner, name:$name, description:$desc, private:$private, git_content:true}')
must POST "/repos/$TEMPLATE/generate" "$payload"

# ---- 3. make sure Actions is enabled (non-fatal) --------------------------
call PATCH "/repos/$ORG/$REPO" '{"has_actions":true}'
[ "${API_CODE:0:1}" = 2 ] || echo "warning: could not enable Actions (HTTP $API_CODE)" >&2

# ---- 4. .gitignore: merged from the files the template brought along ----
# (commits straight to the default branch, so before branch protection)
names=()
if [ "$use_base" = true ]; then names+=(base); fi
for n in ${GITIGNORE//,/ }; do names+=("$n"); done
merged=""
for n in ${names[@]+"${names[@]}"}; do
  for _ in 1 2 3 4 5; do                          # the files may take a moment to appear
    call GET "/repos/$ORG/$REPO/raw/$GITIGNORE_REPO_DIR/$n.gitignore"
    [ "$API_CODE" = 200 ] && break
    sleep 1
  done
  [ "$API_CODE" = 200 ] || { echo "new repo has no $GITIGNORE_REPO_DIR/$n.gitignore (HTTP $API_CODE)" >&2; exit 1; }
  merged+="# ---- $n ----"$'\n'"$API_BODY"$'\n\n'
done
if [ -n "$merged" ]; then
  echo "Setting .gitignore from: ${names[*]}"
  content=$(printf '%s' "$merged" | awk '/^(#|[[:space:]]*$)/ || !seen[$0]++' | cat -s | base64 | tr -d '\n')
  put_file ".gitignore" "$content" "Set .gitignore"
else
  echo "No .gitignore files in the template, skipping"
fi

# ---- 4b. README: always written, the template's README is never kept ------
echo "Setting README.md"
want=$(printf '%s\n' "$(printf '%s' "$README")" | base64 | tr -d '\n')   # exactly one trailing newline
put_file "README.md" "$want" "Set README"
# remove every other README-like file in the root (README.rst, readme.md, Readme.TXT ...)
call GET "/repos/$ORG/$REPO/contents"
if [ "$API_CODE" = 200 ]; then
  while IFS=$'\t' read -r rpath rsha; do
    [ -n "$rpath" ] || continue
    echo "Removing template file $rpath"
    must DELETE "/repos/$ORG/$REPO/contents/$rpath" \
      "$(jq -n --arg s "$rsha" '{sha:$s, message:"Remove template README"}')"
  done < <(echo "$API_BODY" | jq -r '.[] | select(.type=="file" and .name!="README.md" and (.name | test("^readme(\\..+)?$"; "i"))) | "\(.path)\t\(.sha)"')
fi
# verify: README.md must hold exactly our text
call GET "/repos/$ORG/$REPO/contents/README.md"
got=$(echo "$API_BODY" | jq -r '.content // empty' | tr -d '\n')
[ "$got" = "$want" ] || { echo "README.md does not contain the expected text (HTTP $API_CODE)" >&2; exit 1; }

# ---- 5. admin user (optional) ---------------------------------------------
if [ -n "${OWNER_USER:-}" ]; then
  echo "Adding $OWNER_USER as admin collaborator"
  must PUT "/repos/$ORG/$REPO/collaborators/$OWNER_USER" '{"permission":"admin"}'
fi

# ---- 6. secrets -----------------------------------------------------------
for name in $SECRETS; do
  echo "Setting secret $name"
  must PUT "/repos/$ORG/$REPO/actions/secrets/$name" "$(jq -n --arg d "${!name}" '{data:$d}')"
done

# ---- 7. variables ---------------------------------------------------------
for name in $VARIABLES; do
  echo "Setting variable $name"
  body=$(jq -n --arg v "${!name}" '{value:$v}')
  call POST "/repos/$ORG/$REPO/actions/variables/$name" "$body"
  if [ "$API_CODE" = 409 ]; then must PUT "/repos/$ORG/$REPO/actions/variables/$name" "$body"
  else case "$API_CODE" in 2*) ;; *) echo "FAILED variable $name -> HTTP $API_CODE: $API_BODY" >&2; exit 1 ;; esac
  fi
done

# ---- 7b. DefectDojo organisation, asset, engagement (optional) -------------
# Needs DD_ADMIN_TOKEN: a superuser token, used ONLY here, never stored in the repo.
if [ -n "${DD_ADMIN_TOKEN:-}" ]; then
  DD_API="${DD_API_URL:-${DD_URL:?DD_URL needed}}"; DD_API="${DD_API%/}/api/v2"
  DD_ORG="${DD_ORG:-$ORG}"; DD_ENGAGEMENT="${DD_ENGAGEMENT:-forgejo-ci}"
  dd() {   # dd METHOD PATH [json] -> sets DD_CODE, DD_BODY
    local method="$1" path="$2" body="${3:-}" out
    local args=(-sS -w '\n%{http_code}' -X "$method"
                -H "Authorization: Token $DD_ADMIN_TOKEN" -H 'Content-Type: application/json')
    [ -n "$body" ] && args+=(-d @-)
    out=$(printf '%s' "$body" | curl "${args[@]}" "$DD_API$path") \
      || { echo "cannot reach DefectDojo at $DD_API" >&2; exit 1; }
    DD_CODE=${out##*$'\n'}; DD_BODY=${out%$'\n'*}
  }
  ddmust() { dd "$@"; case "$DD_CODE" in 2*) ;; *) echo "FAILED DefectDojo $1 $2 -> HTTP $DD_CODE: $DD_BODY" >&2; exit 1 ;; esac; }
  uri() { jq -rn --arg n "$1" '$n | @uri'; }

  echo "DefectDojo: organisation '$DD_ORG'"
  ddmust GET "/product_types/?name=$(uri "$DD_ORG")&limit=100"
  org_id=$(echo "$DD_BODY" | jq -r --arg n "$DD_ORG" '[.results[] | select(.name==$n)][0].id // empty')
  if [ -z "$org_id" ]; then
    ddmust POST /product_types/ "$(jq -n --arg n "$DD_ORG" '{name:$n}')"
    org_id=$(echo "$DD_BODY" | jq -r .id)
  fi

  echo "DefectDojo: asset '$REPO'"
  ddmust GET "/products/?name=$(uri "$REPO")&limit=100"
  asset_id=$(echo "$DD_BODY" | jq -r --arg n "$REPO" '[.results[] | select(.name==$n)][0].id // empty')
  if [ -z "$asset_id" ]; then
    ddmust POST /products/ "$(jq -n --arg n "$REPO" --arg d "${DESCRIPTION:-Created by new-repo.sh}" --argjson o "$org_id" \
      '{name:$n, description:$d, prod_type:$o}')"
    asset_id=$(echo "$DD_BODY" | jq -r .id)
  fi

  echo "DefectDojo: engagement '$DD_ENGAGEMENT'"
  ddmust GET "/engagements/?product=$asset_id&limit=100"
  eng_id=$(echo "$DD_BODY" | jq -r --arg n "$DD_ENGAGEMENT" '[.results[] | select(.name==$n)][0].id // empty')
  if [ -z "$eng_id" ]; then
    start=$(date +%F); end=$(date -d '+1 year' +%F 2>/dev/null || date -v+1y +%F)
    ddmust POST /engagements/ "$(jq -n --arg n "$DD_ENGAGEMENT" --argjson p "$asset_id" --arg s "$start" --arg e "$end" \
      '{name:$n, product:$p, target_start:$s, target_end:$e, engagement_type:"CI/CD", status:"In Progress"}')"
  fi

  if [ -n "${DD_CI_USER:-}" ]; then   # non-fatal: the API field may differ between versions
    echo "DefectDojo: authorizing $DD_CI_USER on the asset"
    dd GET "/users/?username=$(uri "$DD_CI_USER")"
    uid=$(echo "$DD_BODY" | jq -r --arg n "$DD_CI_USER" '[.results[]? | select(.username==$n)][0].id // empty')
    if [ -z "$uid" ]; then echo "warning: DefectDojo user '$DD_CI_USER' not found" >&2
    else
      dd GET "/products/$asset_id/"
      users=$(echo "$DD_BODY" | jq -c --argjson u "$uid" '(.authorized_users // []) + [$u] | unique')
      dd PATCH "/products/$asset_id/" "$(jq -n --argjson u "$users" '{authorized_users:$u}')"
      case "$DD_CODE" in 2*) ;; *) echo "warning: could not set authorized users (HTTP $DD_CODE: $DD_BODY). Add $DD_CI_USER by hand in the asset's Authorized Users." >&2 ;; esac
    fi
  fi
fi

# ---- 8. branch protection (last, so the steps above can still write to the branch)
if [ "$PROTECT_BRANCH" = "true" ]; then
  call GET "/repos/$ORG/$REPO"
  branch="${BRANCH:-$(echo "$API_BODY" | jq -r '.default_branch // "main"')}"
  echo "Protecting branch $branch (required checks: $CHECKS)"
  checks_json=$(jq -n --arg c "$CHECKS" '$c | split(",") | map(sub("^ +";"") | sub(" +$";""))')
  payload=$(jq -n --arg b "$branch" --argjson checks "$checks_json" --argjson appr "$REQUIRED_APPROVALS" '{
    rule_name: $b, branch_name: $b,
    enable_push: false,
    enable_status_check: true, status_check_contexts: $checks,
    required_approvals: $appr,
    block_on_rejected_reviews: true, dismiss_stale_approvals: true }')
  call POST "/repos/$ORG/$REPO/branch_protections" "$payload"
  case "$API_CODE" in
    2*) ;;
    *) first="HTTP $API_CODE: $API_BODY"       # maybe the rule exists already: try to update it
       must PATCH "/repos/$ORG/$REPO/branch_protections/$branch" "$payload" \
         || { echo "create failed ($first)" >&2; exit 1; } ;;
  esac
fi

echo "Done: ${FORGEJO_URL%/}/$ORG/$REPO"
