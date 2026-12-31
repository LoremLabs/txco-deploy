#!/usr/bin/env bash
# Install one txco release and check the archive before unpacking it.
set -euo pipefail

version="${TXCO_VERSION:?}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9.]+)?$ ]] ||
  { echo "::error::txco-version must look like 0.2.87, not '$version'"; exit 1; }
[ "${RUNNER_OS:-}" = "Linux" ] ||
  { echo "::error::this action runs on Linux runners; this one is ${RUNNER_OS:-unknown}"; exit 1; }
case "${RUNNER_ARCH:-}" in
  X64) arch=amd64 ;;
  ARM64) arch=arm64 ;;
  *) echo "::error::no txco release for runner architecture '${RUNNER_ARCH:-}'"; exit 1 ;;
esac

base="https://github.com/LoremLabs/thanks-computer/releases/download/v$version"
file="txco_${version}_linux_${arch}.tar.gz"
dir="$RUNNER_TEMP/txco-bin"
mkdir -p "$dir"
cd "$dir"

curl -fsSL --retry 3 -o "$file" "$base/$file"
if [ -n "${TXCO_SHA256:-}" ]; then
  want="$TXCO_SHA256"
else
  curl -fsSL --retry 3 -o checksums.txt "$base/checksums.txt"
  want="$(awk -v f="$file" '$2 == f { print $1 }' checksums.txt)"
fi
[ -n "$want" ] || { echo "::error::no checksum for $file in the release"; exit 1; }
got="$(sha256sum "$file" | awk '{ print $1 }')"
[ "$got" = "$want" ] ||
  { echo "::error::$file has SHA-256 $got, expected $want"; exit 1; }

tar -xzf "$file" txco
rm -f "$file" checksums.txt
echo "$dir" >> "$GITHUB_PATH"
"$dir/txco" version
