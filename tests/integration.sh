#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
mise_bin=$(command -v mise)
git_bin=$(command -v git)
test_path="$(dirname -- "$(command -v bash)"):$(dirname -- "$(command -v jq)"):$(dirname -- "$(command -v flock)"):/usr/bin:/bin"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/mise-herdr-plugins.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT

home="$tmp/home with space"
mkdir -p "$home" "$tmp/bin" "$tmp/project" "$tmp/upstream" "$tmp/runtime"
install -m 755 "$root/tests/fixtures/herdr" "$tmp/bin/herdr"

# Clone a throwaway copy in an isolated mise profile.
cp -r "$root"/{metadata.lua,mise.plugin.toml,hooks,lib} "$tmp/upstream"
upstream_git() {
    env -i HOME="$home" PATH=/usr/bin:/bin GIT_CONFIG_NOSYSTEM=1 "$git_bin" -C "$tmp/upstream" "$@"
}
upstream_git init -q
upstream_git add .
upstream_git -c user.name=Test -c user.email=test@example.org commit -qm 'Test plugin'

cd "$tmp/project"
run_mise() {
    env -i HOME="$home" PATH="$tmp/bin:$test_path" XDG_RUNTIME_DIR="$tmp/runtime" \
        GIT_CONFIG_NOSYSTEM=1 \
        MISE_CONFIG_DIR="$tmp/config" MISE_SYSTEM_CONFIG_DIR="$tmp/system" \
        MISE_GLOBAL_CONFIG_FILE="$tmp/global.toml" MISE_DATA_DIR="$tmp/data" \
        MISE_CACHE_DIR="$tmp/cache" MISE_STATE_DIR="$tmp/state" MISE_ENV_CACHE=0 \
        MISE_TRUSTED_CONFIG_PATHS="$tmp/project" "$mise_bin" "$@"
}

contains() {
    if ! grep -Fq -- "$2" <<<"$1"; then
        printf 'Expected output to contain %s:\n%s\n' "$2" "$1" >&2
        exit 1
    fi
}

fails_with() {
    local expected=$1 output
    shift
    if output=$(run_mise "$@" 2>&1); then
        printf 'Expected mise %s to fail:\n%s\n' "$*" "$output" >&2
        exit 1
    fi
    contains "$output" "$expected"
}

printf '[bootstrap.plugins]\nherdr = "file://%s"\n' "$tmp/upstream" > mise.toml
run_mise bootstrap plugins apply --yes
run_mise bootstrap packages status

inventory="$home/inventory.json"
printf '{"result":{"plugins":[]}}\n' > "$inventory"
bar=herdr:herdr-bar=jeffarese/herdr-bar

cat >> mise.toml <<'TOML'

[bootstrap.packages]
"herdr:herdr-bar=jeffarese/herdr-bar" = "latest"
"herdr:ray.plugin-manager=speardragon/herdr-plugin-manager" = "latest"
"herdr:herdr-automatic-rename=qu8n/herdr-automatic-rename" = "latest"
TOML
contains "$(run_mise bootstrap packages status)" missing
cat > "$inventory" <<'JSON'
{"result":{"plugins":[
  {"plugin_id":"ray.plugin-manager","version":"1.2.3","enabled":false,"source":{"kind":"github","owner":"someone-else"}},
  {"plugin_id":"herdr-automatic-rename","version":"4.5.6","enabled":true,"source":{"kind":"local"}}
]}}
JSON
cp "$inventory" "$tmp/before"
status=$(run_mise bootstrap packages status)
contains "$status" "1.2.3"
contains "$status" "4.5.6"
contains "$status" missing

preview=$(run_mise bootstrap packages apply --manager herdr --dry-run 2>&1)
contains "$preview" "would install Herdr plugin herdr-bar from jeffarese/herdr-bar"
[[ ! -e "$home/installs" ]]
cmp "$inventory" "$tmp/before"

touch "$home/list-error"
fails_with "fixture could not read inventory" bootstrap packages status
fails_with "Could not read Herdr inventory" bootstrap packages apply --yes "$bar"
rm -- "$home/list-error"
touch "$home/recheck-error"
fails_with "Could not read Herdr inventory" bootstrap packages apply --yes "$bar"
rm -- "$home/recheck-error"
for invalid in '' '{bad' '{"error":{"message":"bad inventory"}}' \
    '{"result":{"plugins":{}}}' '{"result":{"plugins":[{"id":"herdr-bar"}]}}'; do
    printf '%s\n' "$invalid" > "$inventory"
    fails_with "Invalid Herdr inventory" bootstrap packages apply --yes "$bar"
done
[[ ! -e "$home/installs" ]]
cp "$tmp/before" "$inventory"

fails_with "Invalid Herdr package" bootstrap packages apply --yes \
    "$bar" 'herdr:bad=--yes/owner'
fails_with "Invalid Herdr package" bootstrap packages apply --yes 'herdr:bad=owner/repo/../escape'
fails_with "Invalid Herdr package" bootstrap packages apply --yes 'herdr:bad=owner/repo#ref'
fails_with "More than one source declared" bootstrap packages apply --yes "$bar" 'herdr:herdr-bar=owner/repo'
[[ ! -e "$home/installs" ]]

run_mise bootstrap packages apply --yes --manager herdr
[[ $(cat "$home/installs") == jeffarese/herdr-bar ]]
jq -e --slurpfile before "$tmp/before" '
    .result.plugins[:2] == $before[0].result.plugins
    and .result.plugins[2].plugin_id == "herdr-bar"
' "$inventory" >/dev/null

# A later user change to enablement must survive the next bootstrap.
jq '(.result.plugins[] | select(.plugin_id == "herdr-bar")).enabled = false' "$inventory" > "$tmp/disabled"
cp "$tmp/disabled" "$inventory"
run_mise bootstrap packages apply --yes --manager herdr
fails_with "Herdr package upgrades are unsupported" bootstrap packages upgrade --yes --manager herdr
cp mise.toml "$tmp/unpinned.toml"
sed '/^"herdr:ray\.plugin-manager=/s/"latest"/"9.0.0"/' "$tmp/unpinned.toml" > mise.toml
contains "$(run_mise bootstrap packages apply --yes --manager herdr 2>&1)" "cannot install pinned version"
cp "$tmp/unpinned.toml" mise.toml
[[ $(cat "$home/installs") == jeffarese/herdr-bar ]]
cmp "$inventory" "$tmp/disabled"

fails_with "fixture install failed" bootstrap packages apply --yes 'herdr:example.broken=owner/broken'
fails_with "Herdr plugin example.wrong is missing after installing from owner/wrong" \
    bootstrap packages apply --yes 'herdr:example.wrong=owner/wrong'

# Hold the first install until the second run reads the same missing ID.
nested='herdr:example:nested=owner/repo/plugins/with space'
touch "$home/concurrent-test"
run_mise bootstrap packages apply --yes "$nested" > "$tmp/first.log" 2>&1 &
first=$!
for ((attempt = 0; attempt < 200; attempt++)); do
    [[ ! -f "$home/install-waiting" ]] || break
    sleep 0.05
done
second_status=0
first_status=0
run_mise bootstrap packages apply --yes "$nested" > "$tmp/second.log" 2>&1 || second_status=$?
wait "$first" || first_status=$?
if ((first_status || second_status)); then
    cat "$tmp/first.log" "$tmp/second.log" >&2
    exit 1
fi
[[ $(grep -Fxc 'owner/repo/plugins/with space' "$home/installs") == 1 ]]
printf 'Herdr package plugin integration tests passed.\n'
