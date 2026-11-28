#!/usr/bin/env bash
# Integration test of the module against a real Scaleway account (terraform-testing).
#
#   MODE=owner    tests/integration/run.sh   owner keys (SCW_ACCESS_KEY, SCW_SECRET_KEY)
#   MODE=least    tests/integration/run.sh   least-privilege keys; prints SKIPPED when
#                                            SCW_ACCESS_KEY_LEAST / SCW_SECRET_KEY_LEAST are unset
#   MODE=complete tests/integration/run.sh   examples/complete (same assertions, own name)
#
# Environment:
#   SCW_ACCESS_KEY, SCW_SECRET_KEY, SCW_DEFAULT_PROJECT_ID   credentials and default project
#   SCW_DEFAULT_ORGANIZATION_ID                              organization (budgets are organization-wide)
#   BUDGET_PREEXISTING_OK=1   acknowledge that the organization already has budgets: they are
#                             never touched, and the run FAILS if they differ after the destroy
#   WITH_BUDGET=0             project only: Scaleway allows ONE budget per organization (the API answers
#                             "Budget limit of 1 per organization reached"), so an organization that
#                             already has one cannot run the budget path; the budgets are still
#                             snapshotted and must be unchanged after the run
#   RUN_SUFFIX   optional, default the epoch (the CI workflow passes the run ID)
#
# Budgets, alerts and notifications have no name or tag: the run snapshots the budgets of the
# organization, identifies its own by id (from the state), and checks that the organization is back
# to the snapshot after the destroy (a failure, not a listing). The project is the only named
# object. The budget is disabled and every recipient is harmless (example.com, a webhook host
# without DNS record). A random token inside the webhook URL proves it reaches no output or log.
# Everything is destroyed on exit, also on failure or interruption. The leftover check only
# lists, never deletes. No credential is ever printed or passed as an argument.
set -euo pipefail
set +x

mode=${MODE:?set MODE to owner, least or complete}
case $mode in
  owner | complete) ;;
  least)
    if [ -z "${SCW_ACCESS_KEY_LEAST:-}" ] || [ -z "${SCW_SECRET_KEY_LEAST:-}" ]; then
      echo "integration[least]: SKIPPED, SCW_ACCESS_KEY_LEAST / SCW_SECRET_KEY_LEAST are not set (TESTING.md)"
      exit 0
    fi
    export SCW_ACCESS_KEY=$SCW_ACCESS_KEY_LEAST SCW_SECRET_KEY=$SCW_SECRET_KEY_LEAST
    ;;
  *)
    echo "integration[$mode]: FAIL: MODE must be owner, least or complete" >&2
    exit 1
    ;;
esac
: "${SCW_ACCESS_KEY:?set SCW_ACCESS_KEY (see TESTING.md)}" "${SCW_SECRET_KEY:?set SCW_SECRET_KEY}" "${SCW_DEFAULT_PROJECT_ID:?set SCW_DEFAULT_PROJECT_ID}"
org=${SCW_DEFAULT_ORGANIZATION_ID:?set SCW_DEFAULT_ORGANIZATION_ID (the provider reads budget alerts back through it)}
export SCW_DEFAULT_REGION=fr-par
with_budget=${WITH_BUDGET:-1}

suffix=$(printf '%s' "${RUN_SUFFIX:-${CI_PIPELINE_ID:-$(date +%s)}}" | tr -c 'a-zA-Z0-9-' '-')
suffix="${suffix%-}-$mode"
prefix=tfmod-project-it-
name=$prefix$suffix

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
work=$(mktemp -d)
chmod 700 "$work"
state=$work/terraform.tfstate
export TF_IN_AUTOMATION=1 TF_INPUT=0 TF_DATA_DIR=$work/.terraform

case $mode in
  complete)
    # A copy with a local backend, so the example directory stays clean.
    dir=$work/complete
    cp -r "$root/examples/complete" "$dir"
    sed -i "s#source = \"../../\"#source = \"$root\"#" "$dir/main.tf"
    printf 'terraform {\n  backend "local" {}\n}\n' >"$dir/backend.tf"
    ;;
  *) dir=$root/tests/integration ;;
esac

# Random token embedded in the webhook URL (never in argv: environment and files only).
token=$(head -c 64 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 32)
webhook_url=https://hooks.tfmod-it.leminnov.net/$token
export TF_VAR_webhook_token=$token TF_VAR_webhook_url=$webhook_url
[ "$with_budget" != 0 ] || export TF_VAR_with_budget=false
if [ "$mode" = complete ]; then export TF_VAR_name=$name; else export TF_VAR_suffix=$suffix; fi
printf '%s' "$webhook_url" >"$work/webhook.url"

log() { echo "integration[$mode]: $*"; }
fail() {
  echo "integration[$mode]: FAIL: $*" >&2
  exit 1
}
tf() { tofu -chdir="$dir" "$@"; }

# Normalised view of a budget list (no timestamps): the pre-existing budgets of the
# organization must be identical before and after. Prints a hash and the ids only.
cat >"$work/norm.py" <<'PY'
import hashlib, json, sys

budgets = json.load(open(sys.argv[1])) or []
skip = set(sys.argv[3:])
norm = []
for b in sorted(budgets, key=lambda b: b["id"]):
    if b["id"] in skip:
        continue
    alerts = []
    for a in sorted(b.get("alerts") or [], key=lambda a: a["id"]):
        notifs = sorted(
            (n["id"], n["type"], sorted(n.get("recipients") or []))
            for n in a.get("notifications") or []
        )
        alerts.append((a["id"], a["threshold"], notifs))
    limit = (b.get("consumption_limit") or {}).get("units")
    norm.append((b["id"], b["organization_id"], b["enabled"], limit, alerts))
digest = hashlib.sha256(json.dumps(norm, sort_keys=True).encode()).hexdigest()
if sys.argv[2] == "hash":
    print(digest)
else:
    print(" ".join(x[0] for x in norm))
PY
py() { python3 -I "$@"; }

list_budgets() { # $1 output file
  scw billing budget list organization-id="$org" -o json >"$1" 2>/dev/null || fail "listing failed: scw billing budget list"
}

# Ids created by this run, read from the state (also after a failed apply).
created_ids() {
  [ -f "$state" ] || return 0
  py -c '
import json, sys
st = json.load(open(sys.argv[1]))
for r in st.get("resources", []):
    if r["type"] in ("scaleway_account_project", "scaleway_billing_budget", "scaleway_billing_budget_alert", "scaleway_billing_budget_alert_notification") and r.get("mode") == "managed":
        for i in r["instances"]:
            print(r["type"], i["attributes"]["id"])' "$state" 2>/dev/null || true
}

# Prints what exists from this run (lists only, never deletes).
list_leftovers() {
  echo "integration[$mode]: leftovers of this run ($name):" >&2
  scw account project list name="$name" organization-id="$org" -o json 2>/dev/null | py -c '
import json, sys
try:
    items = json.load(sys.stdin) or []
except ValueError:
    items = []
for i in items:
    print("  project %s (%s)" % (i["id"], i["name"]))' >&2 || echo "  listing failed: projects" >&2
  if list_budgets "$work/budgets.leftover" 2>/dev/null; then
    for id in $(py "$work/norm.py" "$work/budgets.leftover" ids); do
      case " $(cat "$work/preexisting.ids" 2>/dev/null) " in *" $id "*) ;; *) echo "  budget $id (not in the snapshot)" >&2 ;; esac
    done
  else
    echo "  listing failed: budgets" >&2
  fi
  created_ids | sed 's/^/  in state: /' >&2 || true
}

destroyed=false
cleanup() {
  local rc=$?
  trap - EXIT INT TERM
  if ! $destroyed && [ -f "$state" ]; then
    log "destroying"
    if ! tf destroy -auto-approve -no-color >"$work/destroy.txt" 2>&1; then
      tail -20 "$work/destroy.txt" | grep -vF -f <(printf '%s' "$token") >&2 || true
      # Keep the state: it lists what is left, and a later destroy can use it.
      echo "integration[$mode]: destroy failed; state kept in $work (TF_DATA_DIR=$work/.terraform): rerun the destroy from it, or delete the project named $name and the budget ids above by hand" >&2
      list_leftovers
      # Delete everything but the state (and the config copy of MODE=complete): plan files,
      # outputs and the webhook URL must not survive a failed run.
      find "$work" -mindepth 1 -maxdepth 1 ! -name 'terraform.tfstate' ! -name '.terraform' ! -name 'complete' -exec rm -rf {} + 2>/dev/null || true
      exit 1
    fi
  fi
  rm -rf "$work"
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

contains_secret() { grep -aqF -f <(printf '%s' "$token") "$1"; }
assert_absent() { # $1 label, then files
  local label=$1 f
  shift
  for f in "$@"; do
    if contains_secret "$f"; then fail "the webhook token appears in $label"; fi
  done
}

# Positive control: the search must be able to fail.
printf 'noise %s noise' "$token" >"$work/selftest.txt"
contains_secret "$work/selftest.txt" || fail "self-test: the token search does not detect a planted token"
rm -f "$work/selftest.txt"
log "self-test: the token search detects a planted token"

# ---- P3: pristine-state preflight (the organization budgets are shared) ----
list_budgets "$work/budgets.before"
py "$work/norm.py" "$work/budgets.before" ids >"$work/preexisting.ids"
before_hash=$(py "$work/norm.py" "$work/budgets.before" hash)
n_before=$(wc -w <"$work/preexisting.ids")
if [ "$with_budget" != 0 ] && [ "$n_before" -gt 0 ] && [ "${BUDGET_PREEXISTING_OK:-}" != 1 ]; then
  fail "the organization already has $n_before budget(s): they are never touched, set BUDGET_PREEXISTING_OK=1 to run next to them"
fi
log "preflight: $n_before pre-existing budget(s) snapshotted ($before_hash); they must be identical after the destroy"
left=$(scw account project list name="$name" organization-id="$org" -o json | py -c 'import json,sys; print(len(json.load(sys.stdin) or []))') || fail "listing failed: projects"
[ "$left" -eq 0 ] || fail "a project named $name already exists"

tf init -no-color -backend-config="path=$state" >/dev/null

# ---- B1: a project organization different from the provider one is refused at plan time ----
if [ "$mode" != complete ] && [ "$with_budget" != 0 ]; then
  rc=0
  TF_VAR_organization_id=00000000-0000-4000-8000-000000000000 tf plan -no-color >"$work/neg.txt" 2>&1 || rc=$?
  [ "$rc" -ne 0 ] || fail "a plan with another organization_id was accepted"
  if ! { grep -q "Resource precondition failed" "$work/neg.txt" && grep -q "resource \"scaleway_billing_budget\" \"this\"" "$work/neg.txt"; }; then
    grep -vF -f <(printf '%s' "$token") "$work/neg.txt" | head -20 >&2 || true
    fail "the organization guard did not fire (exit $rc)"
  fi
  log "negative: another organization_id is refused at plan time"
fi

[ -f "$work/neg.txt" ] || : >"$work/neg.txt"
tf plan -no-color -out="$work/plan.bin" >"$work/plan.txt"
log "planned"

# Re-check the shared state right before the apply.
list_budgets "$work/budgets.recheck"
[ "$(py "$work/norm.py" "$work/budgets.recheck" hash)" = "$before_hash" ] || fail "the organization budgets changed since the preflight: aborting before any create"

start=$(date +%s)
tf apply -no-color -auto-approve "$work/plan.bin" >"$work/apply.txt" 2>&1 || {
  tail -20 "$work/apply.txt" | grep -vF -f <(printf '%s' "$token") >&2
  fail "apply"
}
log "applied in $(($(date +%s) - start))s"
created_ids >"$work/created.ids"

project_id=$(tf output -raw project_id)
tf output -no-color -json >"$work/outputs.json"
budget_id=""
if [ "$with_budget" != 0 ]; then
  budget_id=$(tf output -raw budget_id)
  case " $(cat "$work/preexisting.ids") " in *" $budget_id "*) fail "the created budget id is a pre-existing one" ;; esac
  log "created: project $project_id, budget $budget_id (identified by id, not by name)"
else
  py -c 'import json,sys; o=json.load(open(sys.argv[1])); assert o.get("budget_id") is None and o["budget_alert_ids"]["value"] == {}' "$work/outputs.json" || fail "budget outputs without a budget"
log "created: project $project_id, no budget (WITH_BUDGET=0)"
fi

# ---- Server-side assertions ----
scw account project get project-id="$project_id" -o json >"$work/project.json"
py -c '
import json, sys
p = json.load(open(sys.argv[1]))
assert p["name"] == sys.argv[2], "name"
assert p["organization_id"] == sys.argv[3], "organization"
assert p["description"], "description"' "$work/project.json" "$name" "$org" || fail "project assertions"

if [ -n "$budget_id" ]; then
scw billing budget get budget-id="$budget_id" -o json >"$work/budget.json"
py -c '
import json, sys
b = json.load(open(sys.argv[1]))
url = open(sys.argv[3]).read()
assert b["organization_id"] == sys.argv[2], "organization"
assert b["consumption_limit"]["units"] == 1, "limit"
assert b["enabled"] is False, "enabled"
alerts = {a["threshold"]: a for a in b["alerts"]}
assert sorted(alerts) == [80, 100], "thresholds %s" % sorted(alerts)
n80 = alerts[80]["notifications"]
n100 = alerts[100]["notifications"]
assert [(n["type"], n["recipients"]) for n in n80] == [("email", ["finops@example.com"])], "alert 80 notification"
assert [(n["type"], n["recipients"]) for n in n100] == [("webhook", [url])], "alert 100 notification (webhook URL read back unchanged)"' \
    "$work/budget.json" "$org" "$work/webhook.url" || fail "budget assertions"
  log "server: project, disabled budget (limit 1), alerts 80 and 100, email and webhook notifications read back unchanged"
fi

# The organization holds the snapshot plus exactly this budget; the pre-existing ones are untouched.
list_budgets "$work/budgets.during"
[ "$(py "$work/norm.py" "$work/budgets.during" hash ${budget_id:+"$budget_id"})" = "$before_hash" ] || fail "a pre-existing budget changed during the run"
log "the pre-existing budgets are unchanged during the run"

# ---- Webhook token: allowed in state and plan, nowhere else ----
cp "$state" "$work/state.pulled"
if [ -n "$budget_id" ]; then
  contains_secret "$work/state.pulled" || fail "search control: the webhook token is not in the state (provider changed?)"
fi
tf show -no-color -json "$work/plan.bin" >"$work/plan.json"
py -c '
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    for n in z.namelist():
        sys.stdout.buffer.write(z.read(n))' "$work/plan.bin" >"$work/plan.unzipped"
tf show -no-color >"$work/state.txt"
assert_absent "an output" "$work/outputs.json"
assert_absent "the plan output" "$work/plan.txt" "$work/neg.txt"
assert_absent "the apply output" "$work/apply.txt"
assert_absent "the state as shown" "$work/state.txt"
if [ -n "$budget_id" ]; then
  log "the webhook token is in the state and the plan (documented) and in no output, plan text, apply log or state view"
else
  log "no budget: no webhook in this run"
fi

# ---- Second plan ----
rc=0
tf plan -no-color -detailed-exitcode >"$work/plan2.txt" 2>&1 || rc=$?
if [ "$rc" -ne 0 ]; then
  sed -n '/will be\|must be\|forces replacement/,+12p' "$work/plan2.txt" | grep -vF -f <(printf '%s' "$token") >&2 || true
  fail "second plan is not empty (exit $rc)"
fi
log "second plan empty (exit 0)"

# ---- Destroy, then the shared state must be back to the snapshot ----
tf destroy -auto-approve -no-color >"$work/destroy.txt" 2>&1 || {
  tail -20 "$work/destroy.txt" | grep -vF -f <(printf '%s' "$token") >&2 || true
  fail "destroy"
}
destroyed=true
assert_absent "the destroy output" "$work/destroy.txt"
log "destroyed"

left=$(scw account project list name="$name" organization-id="$org" -o json | py -c 'import json,sys; print(len(json.load(sys.stdin) or []))') || fail "listing failed: projects"
if [ "$left" -ne 0 ]; then
  list_leftovers
  fail "the project $name is still there after destroy"
fi
if scw account project get project-id="$project_id" -o json >/dev/null 2>&1; then
  fail "the project $project_id still exists after destroy"
fi
list_budgets "$work/budgets.after"
if [ -n "$budget_id" ] && scw billing budget get budget-id="$budget_id" -o json >/dev/null 2>&1; then
  list_leftovers
  fail "budget $budget_id still exists after destroy"
fi
if [ "$(py "$work/norm.py" "$work/budgets.after" hash)" != "$before_hash" ]; then
  list_leftovers
  fail "the organization budgets differ from the snapshot after destroy"
fi
log "the project is gone and the organization budgets are identical to the snapshot"
log "PASS"
