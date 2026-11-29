#!/bin/sh
set -eu

fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

inventory() {
    response=$(herdr plugin list --json) ||
        fail "Could not read Herdr inventory: herdr plugin list --json failed"
    printf '%s\n' "$response" | jq -cs --arg id "${1-}" '
        if length != 1 then error("expected one JSON response") else .[0] end
        | if has("error") then error(.error | tostring) else .result.plugins end
        | if type != "array" or any(.[]; (.plugin_id | type != "string" or length == 0))
          then error("expected .result.plugins to be an array of entries with a plugin_id")
          else .
          end
        | if $id == "" then . else any(.[]; .plugin_id == $id) end
    ' || fail "Invalid Herdr inventory from herdr plugin list --json"
}

if [ "$#" -eq 0 ]; then
    inventory
    exit
fi

# The caller holds the lock across the inventory recheck, install, and verification.
id=$1
source=$2
present=$(inventory "$id") || exit 1
if [ "$present" = true ]; then
    exit 0
fi
herdr plugin install "$source" --yes || fail "Could not install Herdr plugin $id from $source"
# shortcut: verify the ID after install until Herdr accepts an expected ID.
present=$(inventory "$id") || fail "Could not verify Herdr plugin $id after installing from $source"
[ "$present" = true ] || fail "Herdr plugin $id is missing after installing from $source. Check the repository's manifest ID."
