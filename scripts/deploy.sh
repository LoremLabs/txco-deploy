#!/usr/bin/env bash
# txco apply, and what it did as step outputs.
set -euo pipefail

target="${TARGET:-}"
[ -n "$target" ] || target="${CHASSIS:?}"
out="$RUNNER_TEMP/txco-deploy-result.json"
err="$RUNNER_TEMP/txco-deploy-stderr.txt"

set +e
txco apply --target "$target" --profile ci --tenant "${TENANT:?}" --yes --json > "$out" 2> >(tee "$err" >&2)
code=$?
set -e
wait || true

# One stack prints an object, several an array. A txco that printed nothing
# (it stopped before any stack) leaves an empty list.
result="$(jq -c 'if type == "array" then . else [.] end' "$out" 2>/dev/null || true)"
[ -n "$result" ] || result='[]'
names() { jq -r "[.[] | select($1) | .stack] | join(\" \")" <<< "$result"; }
deployed="$(names '.activated == true')"
unchanged="$(names '.unchanged == true')"
refused="$(names '.refused == true')"
failed="$(names '.failed == true')"
url="$(jq -r '[.[] | select(.activated == true and (.url // "") != "") | .url] | first // ""' <<< "$result")"

{
  echo "result=$result"
  echo "deployed=$deployed"
  echo "unchanged=$unchanged"
  echo "refused=$refused"
  echo "url=$url"
} >> "$GITHUB_OUTPUT"

{
  echo "### txco deploy to \`$TENANT\`"
  echo
  echo "| Stack | Outcome | Version |"
  echo "|---|---|---|"
  jq -r '.[] | "| `\(.stack)` | \(if .activated then "deployed" elif .unchanged then "unchanged" elif .refused then "refused (\(.reason // "moved"))" elif .failed then "failed" else "not deployed" end) | \(if (.version // 0) > 0 then "v\(.version)" else "" end) |"' <<< "$result"
} >> "$GITHUB_STEP_SUMMARY"

if [ "$code" -ne 0 ]; then
  # An older txco says a refusal only in words.
  if [ -n "$refused" ] || grep -q "refused" "$err"; then
    echo "::error::refused: the active version on the chassis is not the one this deploy started from. Nothing was replaced. Run the newest commit's workflow again."
  else
    echo "::error::txco apply failed${failed:+ for: $failed}. The versions that were live are still live."
  fi
  exit "$code"
fi
