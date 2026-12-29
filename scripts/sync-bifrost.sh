#!/usr/bin/env bash
# Bump flake.nix to the latest maximhq/bifrost transports/vX.Y.Z tag and recompute npmDepsHash/vendorHash.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
repo=https://github.com/maximhq/bifrost
tag=$(git ls-remote --tags --refs "$repo" 'transports/v*' | awk '{sub("refs/tags/","",$2);print $2}' | grep -E '^transports/v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n1)
new=${tag#transports/v}
cur=$(grep -oE 'version = "[0-9.]+"' flake.nix | head -n1 | sed -E 's/.*"(.*)"/\1/')
[ "$new" != "$cur" ] || { echo "bifrost $cur up to date"; exit 0; }
rev=$(git ls-remote "$repo" "refs/tags/$tag^{}" | awk '{print $1}')
[ -n "$rev" ] || rev=$(git ls-remote "$repo" "refs/tags/$tag" | awk '{print $1}')
sed -i -E "s|bifrost/[0-9a-f]{40}\"|bifrost/$rev\"|; s|revision = \"[0-9a-f]{40}\"|revision = \"$rev\"|; s|version = \"$cur\"|version = \"$new\"|; s|Bifrost $cur|Bifrost $new|" flake.nix
sed -i "s|$cur|$new|g" README.md tests/smoke.sh
nix flake update bifrost-src
req_go=$(curl -fsSL "https://raw.githubusercontent.com/maximhq/bifrost/$rev/transports/go.mod" | awk '/^go [0-9]+\.[0-9]+/{print $2; exit}')
cur_go=$(grep -oE 'goVersion = "[0-9.]+"' flake.nix | head -n1 | sed -E 's/.*"(.*)"/\1/')
if [ -n "$req_go" ] && [ "$req_go" != "$cur_go" ]; then
  go_hash=$(nix store prefetch-file --json "https://go.dev/dl/go${req_go}.src.tar.gz" | sed -n 's/.*"hash": *"\([^"]*\)".*/\1/p')
  [ -n "$go_hash" ] || { echo "failed to prefetch go${req_go}.src.tar.gz" >&2; exit 1; }
  sed -i -E "s|goVersion = \"$cur_go\"|goVersion = \"$req_go\"|; s|requires $cur_go|requires $req_go|g; s|hash = \"sha256-[^\"]+\";|hash = \"$go_hash\";|" flake.nix
fi
for attr in npmDepsHash:ui vendorHash:bifrost; do
  key=${attr%%:*}; pkg=${attr##*:}
  sed -i -E "s|$key = \"[^\"]*\"|$key = \"sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\"|" flake.nix
  build_log=$(nix build ".#$pkg" --no-link 2>&1 || true)
  got=$(printf '%s\n' "$build_log" | awk '/got:/{print $2}' | head -n1 || true)
  [ -n "$got" ] || { printf '%s\n' "$build_log" | tail -n 40 >&2; echo "no $key hash for $pkg" >&2; exit 1; }
  sed -i -E "s|$key = \"[^\"]*\"|$key = \"$got\"|" flake.nix
done
echo "bifrost $cur -> $new"
