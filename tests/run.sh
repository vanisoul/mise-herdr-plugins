#!/usr/bin/env bash
# Isolated end-to-end tests: a throwaway mise home and a fake `herdr` on PATH.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/bin" "$TMP/proj" "$TMP/cfg"
ln -s "$ROOT/tests/fake-herdr" "$TMP/bin/herdr"

export MISE_DATA_DIR="$TMP/data" MISE_STATE_DIR="$TMP/state" MISE_CACHE_DIR="$TMP/cache"
export MISE_CONFIG_DIR="$TMP/cfg" MISE_GLOBAL_CONFIG_FILE="$TMP/cfg/config.toml"
export MISE_SYSTEM_CONFIG_DIR="$TMP/system" MISE_ENV_CACHE=0
export MISE_TRUSTED_CONFIG_PATHS="$TMP/proj" MISE_YES=1
unset MISE_SAFE MISE_DISABLE_BACKENDS MISE_ENV
export FAKE_HERDR_STATE="$TMP/state.json" FAKE_HERDR_LOG="$TMP/herdr.log"
export PATH="$TMP/bin:$PATH"
unset FAKE_HERDR_FAIL

PASS=0
FAIL=0

ok() { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }

check() {
  local name="$1"
  shift
  if "$@"; then ok "$name"; else fail "$name"; fi
}

log_has() { grep -qxF -- "$1" "$FAKE_HERDR_LOG"; }
log_lacks_mutation() { ! grep -qvE '^plugin list --json$' "$FAKE_HERDR_LOG"; }
reset_log() { : >"$FAKE_HERDR_LOG"; }
registry_ids() { python3 -c 'import json,sys; print(" ".join(sorted(p["id"] for p in json.load(open(sys.argv[1])))))' "$FAKE_HERDR_STATE"; }
registry_field() {
  python3 -c 'import json,sys; print([p for p in json.load(open(sys.argv[1])) if p["id"]==sys.argv[2]][0][sys.argv[3]])' \
    "$FAKE_HERDR_STATE" "$1" "$2"
}

mise plugins link herdr "$ROOT" >/dev/null 2>&1
cd "$TMP/proj"

# Empty config: no herdr calls at all.
: >"$FAKE_HERDR_LOG"
mise bootstrap packages status >/dev/null 2>&1 || true
check "empty config leaves herdr untouched" log_lacks_mutation

# A plugin that is already installed outside mise.
cat >"$FAKE_HERDR_STATE" <<'JSON'
[{"id": "pre.existing", "owner": "pre", "repo": "existing", "subdir": null,
  "ref": null, "version": "0.1.0", "commit": "abc"}]
JSON

cat >mise.toml <<'TOML'
[bootstrap.packages]
"herdr:pre/existing" = "latest"
"herdr:Owner/plugin-c" = "latest"
"herdr:owner/mono/plugins/x" = "v1.2.0"
TOML

reset_log
status_out="$(mise bootstrap packages status 2>&1)"
check "status is read-only" log_lacks_mutation
check "status reports missing packages" grep -q 'Owner/plugin-c.*missing' <<<"$status_out"
check "status reports existing package" grep -q 'pre/existing.*installed' <<<"$status_out"

reset_log
mise bootstrap packages apply --dry-run >/dev/null 2>&1
check "apply --dry-run changes nothing" log_lacks_mutation

reset_log
mise bootstrap packages apply >/dev/null 2>&1
check "apply installs latest package" log_has "plugin install --yes Owner/plugin-c"
check "apply installs pinned subdir package" log_has "plugin install --yes --ref v1.2.0 owner/mono/plugins/x"
check "apply skips already-installed package" bash -c "! grep -q 'install.*pre/existing' '$FAKE_HERDR_LOG'"

reset_log
mise bootstrap packages apply >/dev/null 2>&1
check "second apply is a no-op" log_lacks_mutation

# Changing a pin reinstalls at the new ref.
sed -i.bak 's/"v1.2.0"/"v1.3.0"/' mise.toml
reset_log
mise bootstrap packages apply >/dev/null 2>&1
check "changed pin reinstalls at new ref" log_has "plugin install --yes --ref v1.3.0 owner/mono/plugins/x"
check "registry records new ref" test "$(registry_field owner.plugins-x ref)" = "v1.3.0"

# Upgrade touches only unpinned packages in the batch.
reset_log
mise bootstrap packages upgrade --dry-run >/dev/null 2>&1
check "upgrade --dry-run changes nothing" log_lacks_mutation

reset_log
mise bootstrap packages upgrade herdr:Owner/plugin-c >/dev/null 2>&1
check "upgrade subset updates only that plugin" log_has "plugin update --yes owner.plugin-c"
check "upgrade subset leaves others alone" bash -c "! grep -q 'pre.existing' '$FAKE_HERDR_LOG'"

reset_log
mise bootstrap packages upgrade herdr:owner/mono/plugins/x >/dev/null 2>&1
check "upgrade named pinned plugin updates in place" log_has "plugin update --yes owner.plugins-x"
check "upgrade named pinned plugin keeps its ref" test "$(registry_field owner.plugins-x ref)" = "v1.3.0"

reset_log
mise bootstrap packages upgrade >/dev/null 2>&1
check "upgrade updates pinned plugin at its recorded ref" log_has "plugin update --yes owner.plugins-x"
check "upgrade never reinstalls a matching pin" bash -c "! grep -q 'install' '$FAKE_HERDR_LOG'"

# Upgrade moves a pinned entry to its pin when the installed ref differs.
python3 - "$FAKE_HERDR_STATE" <<'PY'
import json, sys
path = sys.argv[1]
plugins = json.load(open(path))
for p in plugins:
    if p["id"] == "owner.plugins-x":
        p["ref"] = "v1.0.0"
json.dump(plugins, open(path, "w"))
PY
reset_log
mise bootstrap packages upgrade >/dev/null 2>&1
check "upgrade reinstalls a mismatched pin at the pin" log_has "plugin install --yes --ref v1.3.0 owner/mono/plugins/x"

# A failing action surfaces as an error.
cat >mise.toml <<'TOML'
[bootstrap.packages]
"herdr:pre/existing" = "latest"
"herdr:Owner/plugin-c" = "latest"
"herdr:owner/mono/plugins/x" = "v1.3.0"
"herdr:broken/plugin" = "latest"
TOML
export FAKE_HERDR_FAIL=install
if mise bootstrap packages apply >/dev/null 2>&1; then
  fail "failing install exits non-zero"
else
  ok "failing install exits non-zero"
fi
unset FAKE_HERDR_FAIL

# An invalid name must not hide the status of the other packages, and the
# valid packages in the same batch still install.
cat >mise.toml <<'TOML'
[bootstrap.packages]
"herdr:not-a-source" = "latest"
"herdr:batch/one" = "latest"
"herdr:batch/two" = "latest"
TOML
status_out="$(mise bootstrap packages status 2>&1 || true)"
check "invalid name keeps other statuses" grep -q 'batch/one.*missing' <<<"$status_out"
if mise bootstrap packages apply >/dev/null 2>&1; then
  fail "invalid name fails apply"
else
  ok "invalid name fails apply"
fi
check "valid packages in a failing batch still install" test -n "$(registry_field batch.one id)"
check "later valid package in a failing batch still installs" test -n "$(registry_field batch.two id)"

# A subset named on the command line touches only that package.
cat >mise.toml <<'TOML'
[bootstrap.packages]
"herdr:subset/a" = "latest"
"herdr:subset/b" = "latest"
TOML
reset_log
mise bootstrap packages apply herdr:subset/a >/dev/null 2>&1
check "apply subset installs only the named package" log_has "plugin install --yes subset/a"
check "apply subset leaves others alone" bash -c "! grep -q 'subset/b' '$FAKE_HERDR_LOG'"

# Prune removes only what mise installed and is no longer declared.
cat >mise.toml <<'TOML'
[bootstrap.packages]
"herdr:owner/mono/plugins/x" = "v1.3.0"
TOML
reset_log
mise bootstrap packages prune --manager herdr --dry-run >/dev/null 2>&1
check "prune --dry-run changes nothing" log_lacks_mutation

reset_log
mise bootstrap packages prune --manager herdr >/dev/null 2>&1
check "prune uninstalls mise-installed plugin" log_has "plugin uninstall owner.plugin-c"
check "prune keeps pre-existing plugin" bash -c "! grep -q 'uninstall pre.existing' '$FAKE_HERDR_LOG'"
check "prune keeps declared plugin" bash -c "! grep -q 'uninstall owner.plugins-x' '$FAKE_HERDR_LOG'"
check "registry after prune" bash -c "! grep -q '\"owner.plugin-c\"' '$FAKE_HERDR_STATE' && grep -q '\"pre.existing\"' '$FAKE_HERDR_STATE'"

# Source spellings that name the same GitHub plugin, a subdirectory whose
# case differs, and a locally linked plugin with the same id.
cat >"$FAKE_HERDR_STATE" <<'JSON'
[{"id": "norm.repo", "owner": "Norm", "repo": "Repo", "subdir": null,
  "ref": null, "version": "2.0.0", "commit": "n1"},
 {"id": "mono.plugins-y", "owner": "mono", "repo": "repo", "subdir": "plugins/y",
  "ref": null, "version": "1.0.0", "commit": "m1"},
 {"id": "linked.tool", "local": true, "version": "0.0.1"}]
JSON
cat >mise.toml <<'TOML'
[bootstrap.packages]
"herdr:norm/repo.git" = "latest"
"herdr:/NORM/REPO/" = "latest"
"herdr:mono/repo/plugins/y/" = "latest"
"herdr:mono/repo/Plugins/Y" = "latest"
"herdr:linked/tool" = "latest"
"herdr:github:norm/repo" = "latest"
TOML
status_out="$(mise bootstrap packages status 2>&1 || true)"
check "name with .git suffix matches" grep -qE 'norm/repo\.git +2\.0\.0 +installed' <<<"$status_out"
check "name with slashes and other case matches" grep -qE '/NORM/REPO/ +2\.0\.0 +installed' <<<"$status_out"
check "name with github: prefix matches" grep -qE 'github:norm/repo +2\.0\.0 +installed' <<<"$status_out"
check "subdir with trailing slash matches" grep -qE 'mono/repo/plugins/y/ +1\.0\.0 +installed' <<<"$status_out"
check "subdir case is significant" grep -qE 'mono/repo/Plugins/Y +missing' <<<"$status_out"
check "locally linked plugin is not a GitHub install" grep -qE 'linked/tool +missing' <<<"$status_out"

reset_log
if mise bootstrap packages apply herdr:linked/tool >/dev/null 2>&1; then
  fail "install over a linked plugin fails"
else
  ok "install over a linked plugin fails"
fi
check "linked plugin is left in place" grep -q '"linked.tool"' "$FAKE_HERDR_STATE"

# Two spellings of one source with different pins are a config error in
# either order, and nothing is installed.
for order in "v1 v2" "v2 v1"; do
  set -- $order
  printf '[bootstrap.packages]\n"herdr:Dup/Repo" = "%s"\n"herdr:dup/repo" = "%s"\n' "$1" "$2" >mise.toml
  reset_log
  if mise bootstrap packages apply >/dev/null 2>&1; then
    fail "conflicting spellings fail apply ($order)"
  else
    ok "conflicting spellings fail apply ($order)"
  fi
  check "conflicting spellings install nothing ($order)" log_lacks_mutation
done
printf '[bootstrap.packages]\n"herdr:Dup/Repo" = "v1"\n"herdr:dup/repo" = "v1"\n' >mise.toml
check "same pin under two spellings is allowed" mise bootstrap packages status
reset_log
mise bootstrap packages apply >/dev/null 2>&1
check "two spellings of one source install once" test "$(grep -c '^plugin install' "$FAKE_HERDR_LOG")" = 1
status_out="$(mise bootstrap packages status 2>&1)"
check "both spellings report installed" test "$(grep -c 'installed' <<<"$status_out")" = 2

# Plugin ids are opaque manifest ids, not derived from the source.
cat >"$FAKE_HERDR_STATE" <<'JSON'
[{"id": "custom-id", "owner": "opaque", "repo": "source", "subdir": null,
  "ref": "v1", "version": "1.0.0", "commit": "c1"}]
JSON
printf '[bootstrap.packages]\n"herdr:opaque/source" = "v1"\n' >mise.toml
reset_log
mise bootstrap packages upgrade >/dev/null 2>&1
check "upgrade uses the registered opaque id" log_has "plugin update --yes custom-id"
printf '[bootstrap.packages]\n"herdr:opaque/source" = "v2"\n' >mise.toml
mise bootstrap packages apply >/dev/null 2>&1
check "reinstall keeps one registry entry per source" test "$(registry_ids)" = "custom-id"
check "reinstall moves the opaque-id plugin to the new pin" test "$(registry_field custom-id ref)" = "v2"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
