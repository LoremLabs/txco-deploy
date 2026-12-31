#!/usr/bin/env bash
# The deploy is done when the site answers, not when the chassis says so: a
# node can take some seconds to pick a new version up.
set -euo pipefail

url="${URL:-}"
[ -n "$url" ] || url="${REPORTED:-}"
echo "url=$url" >> "$GITHUB_OUTPUT"
if [ -z "$url" ]; then
  echo "no address to check: give the action a url, or use a txco that reports one"
  exit 0
fi

for attempt in 1 2 3 4 5 6 7 8 9 10 11 12; do
  status="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 20 "$url" || true)"
  case "$status" in
    2??|3??) echo "$url answered $status"; exit 0 ;;
  esac
  echo "attempt $attempt: $url answered ${status:-nothing}"
  sleep 5
done
echo "::error::$url did not answer after the deploy"
exit 1
