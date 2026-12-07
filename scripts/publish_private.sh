#!/usr/bin/env bash
# Publish lane output to a release asset on the PRIVATE repo.
#
# Why not an artifact on this repo: this repo is public, and artifacts on a public repo are downloadable by
# anyone with a GitHub account - the same as publishing them. Packet traces (opcodes and hex bodies), the
# server's own log and screenshots of the world are all server-side material, so they go where the bins go:
# a release on blacklotusdev8/blacklotus_conquer, readable only with PRIVATE_REPO_TOKEN.
#
# usage: publish_private.sh <tag> <asset-name> <path...>
#   GH_TOKEN must be set (PRIVATE_REPO_TOKEN).
#   Exits 1 when none of the paths exist, so a lane that produced nothing says so instead of uploading an
#   empty tarball.
set -uo pipefail

TAG=${1:?tag}
NAME=${2:?asset name}
shift 2

API=https://api.github.com/repos/blacklotusdev8/blacklotus_conquer
OUT=/tmp/publish-$NAME

have=()
for p in "$@"; do
  if [ -e "$p" ]; then have+=("$p"); fi
done
if [ ${#have[@]} -eq 0 ]; then
  echo "publish_private: nothing to publish, none of these exist: $*"
  exit 1
fi

tar czf "$OUT" "${have[@]}" || { echo "publish_private: tar failed"; exit 1; }
echo "publish_private: $(stat -c%s "$OUT") bytes from ${have[*]}"

RID=$(curl -s -H "Authorization: Bearer $GH_TOKEN" "$API/releases/tags/$TAG" | jq -r '.id // empty')
if [ -z "$RID" ]; then
  echo "publish_private: no release $TAG yet, creating it on the private repo"
  RID=$(curl -s -X POST -H "Authorization: Bearer $GH_TOKEN" -H "Accept: application/vnd.github+json" \
    -d "{\"tag_name\":\"$TAG\",\"name\":\"$TAG\",\"body\":\"Private lane output (traces, server logs, world screenshots). Kept off the public runner repo on purpose: artifacts there are downloadable by any GitHub account.\"}" \
    "$API/releases" | jq -r '.id // empty')
fi
[ -n "$RID" ] || { echo "publish_private: could not find or create release $TAG"; exit 1; }
echo "publish_private: release $TAG id $RID"

resp=$(curl -s -X POST -H "Authorization: Bearer $GH_TOKEN" -H "Content-Type: application/gzip" \
  --data-binary "@$OUT" \
  "https://uploads.github.com/repos/blacklotusdev8/blacklotus_conquer/releases/$RID/assets?name=$NAME")
echo "$resp" | jq -r '"publish_private: asset \(.name // .message) id=\(.id // "-") size=\(.size // "-")"'
echo "$resp" | jq -e '.id' >/dev/null || exit 1
