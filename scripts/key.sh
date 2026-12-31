#!/usr/bin/env bash
# Put the CI actor's key where txco looks, for the deploy step alone. The
# "forget the key" step removes it, whatever happens in between.
set -euo pipefail

[ -n "${TXCO_CI_KEY:-}" ] && [ -n "${TXCO_CI_META:-}" ] ||
  { echo "::error::give the action the inputs key and meta, from two secrets"; exit 1; }

home="$RUNNER_TEMP/txco-deploy"
keys="$home/keys"
umask 077
mkdir -p "$keys"
printf '%s\n' "$TXCO_CI_KEY" > "$keys/ci.ed25519"
# The meta names the key file where it was enrolled. Here it is this one.
printf '%s' "$TXCO_CI_META" |
  jq --arg p "$keys/ci.ed25519" '.key_path = $p | .key_source = "file"' > "$keys/ci.ed25519.meta.json"
jq -e '.actor_id and .key_id' "$keys/ci.ed25519.meta.json" > /dev/null ||
  { echo "::error::the meta input is not a txco key's .meta.json"; exit 1; }
