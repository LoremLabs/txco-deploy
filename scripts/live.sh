#!/usr/bin/env bash
# The deploy is done when the site answers with the new version, not when the
# chassis says it is active: the nodes that serve pick a version up some
# seconds after it is activated, and until then they answer with the old one.
set -euo pipefail

url="${URL:-}"
[ -n "$url" ] || url="${REPORTED:-}"
echo "url=$url" >> "$GITHUB_OUTPUT"
if [ -z "$url" ]; then
  echo "no address to check: give the action a url, or use a txco that reports one"
  exit 0
fi

want=""
if [ -n "${URL_FILE:-}" ]; then
  [ -f "$URL_FILE" ] || { echo "::error::url-file $URL_FILE is not a file in the workspace"; exit 1; }
  want="$(sha256sum "$URL_FILE" | awk '{ print $1 }')"
fi

with=""
[ -z "$want" ] || with=" with $URL_FILE of this build"
body="$RUNNER_TEMP/txco-deploy-live"
seen=0
for attempt in $(seq 1 30); do
  status="$(curl -sS -o "$body" -w '%{http_code}' --max-time 20 "$url" || true)"
  ok=no
  case "$status" in
    2??|3??)
      if [ -z "$want" ] || [ "$(sha256sum "$body" | awk '{ print $1 }')" = "$want" ]; then ok=yes; fi
      ;;
  esac
  if [ "$ok" = yes ]; then
    seen=$((seen + 1))
    # More than one node serves. Three answers in a row, not one.
    if [ "$seen" -ge 3 ] || [ -z "$want" ]; then
      echo "$url answered $status$with, after $attempt tries"
      exit 0
    fi
    sleep 1
    continue
  fi
  seen=0
  if [ -n "$want" ] && [ "${status:0:1}" = 2 ]; then
    echo "try $attempt: $url answered $status, still with an older version"
  else
    echo "try $attempt: $url answered ${status:-nothing}"
  fi
  sleep 3
done
if [ -n "$want" ]; then
  echo "::error::$url never answered with $URL_FILE of this build. The new version is active on the chassis; the site is not serving it."
else
  echo "::error::$url did not answer after the deploy"
fi
exit 1
