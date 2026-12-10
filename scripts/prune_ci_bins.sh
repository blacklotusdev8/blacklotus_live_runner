#!/bin/sh
# One retention policy for the ci-bins release, in one place.
#
# Why: build.yml pruned to 8 when asked and bins.yml pruned to 10 on every publish. Two pruners with two numbers is how
# an asset a lane still needs disappears - whichever fires first decides, and neither of them knows about the other.
# This is the only pruner, the number is the argument, and both workflows call it.
#
#   sh scripts/prune_ci_bins.sh          # keep the ten newest (the default)
#   sh scripts/prune_ci_bins.sh 3        # keep three
#
# Env: GH_TOKEN (a token that can read and delete this repo's release assets). Optional RID to skip the tag lookup.
#
# Two rules, both learned the hard way:
#   - only names this project publishes are eligible: bins-<40 hex>.tgz. Anything else in the release is not ours to
#     delete, and a name filter is cheaper than a promise.
#   - every deletion prints its name and size. A delete that reports nothing is how an asset a lane still needs
#     vanishes without a trace, and the lane then waits out its full build window for a build nobody started.
set -u
KEEP=${1:-10}
case "$KEEP" in ''|*[!0-9]*) echo "prune: keep count '$KEEP' is not a number - not pruning" >&2; exit 1;; esac

API=https://api.github.com/repos/blacklotusdev8/blacklotus_conquer
RID=${RID:-$(curl -s -H "Authorization: Bearer $GH_TOKEN" "$API/releases/tags/ci-bins" | jq -r '.id // empty')}
# RID is spliced into a URL: a substitution that returns prose or an error body must fail here, not as a 404 later.
case "$RID" in
  ''|*[!0-9]*) echo "prune: ci-bins lookup returned '$RID', not a numeric release id - not pruning" >&2; exit 1;;
esac

curl -s -H "Authorization: Bearer $GH_TOKEN" "$API/releases/$RID/assets?per_page=100" \
  | jq -r --argjson k "$KEEP" '[.[]? | select(.name | test("^bins-[0-9a-f]{40}\\.tgz$"))] | sort_by(.created_at) | reverse | .[$k:] | .[] | "\(.id) \(.name) \(.size)"' \
  > /tmp/prune-ci-bins.txt

deleted=0
while read -r id name size; do
  [ -z "$id" ] && continue
  case "$id" in
    ''|*[!0-9]*) echo "prune: skipping '$name', '$id' is not a numeric asset id"; continue;;
  esac
  curl -s -o /dev/null -X DELETE -H "Authorization: Bearer $GH_TOKEN" "$API/releases/assets/$id"
  echo "pruned $name ($size bytes)"
  deleted=$((deleted + 1))
done < /tmp/prune-ci-bins.txt

echo "prune: kept the $KEEP newest bins-<sha>.tgz asset(s), deleted $deleted"
