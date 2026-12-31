#!/usr/bin/env bash
# Everything that can be wrong with the workspace, found before a byte is sent.
# Neither check uses the key.
set -euo pipefail

if [ "${LINT:-true}" = "true" ]; then
  echo "::group::txco lint"
  txco lint .
  echo "::endgroup::"
fi

for build in ${WEB_CHECK:-}; do
  echo "::group::txco web check $build"
  txco web check "$build"
  echo "::endgroup::"
done
