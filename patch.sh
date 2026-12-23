#!/bin/bash
# Security patch of the released image, every night (.github/workflows/nightly.yml):
# if a CRITICAL or HIGH finding of the released version has a fix, it releases the next patch version
# with the newest Red Hat updates. If they do not remove all such findings, it fails and releases nothing.
#
#   ./patch.sh [--dry-run]     --dry-run: pushes nothing
set -euo pipefail
cd "$(dirname "$0")"
source ./common.sh

BRANCH="${BRANCH:-main}"
DRY_RUN=false
case "${1:-}" in
  "")        ;;
  --dry-run) DRY_RUN=true ;;
  *)         fail "usage: ./patch.sh [--dry-run]" ;;
esac

current=$(changelog_version)
state=$(registry_state "$current")
[ "$state" = released ] || fail "$current is the newest version in CHANGELOG.md, but not in the registry: $state"

mkdir -p target
report="target/released-$current.json"
trivy image --quiet --image-src remote --severity CRITICAL,HIGH --format json --output "$report" "$IMAGE:$current"
trivy convert --quiet --format table "$report"

fixable='[.Results[]?.Vulnerabilities[]? | select(.FixedVersion // "" != "")]'
count=$(jq "$fixable | length" "$report")
echo "Released version $current: $count CRITICAL or HIGH finding(s) with a fix"
[ "$count" -gt 0 ] || exit 0

next="${current%.*}.$((${current##*.} + 1))"
state=$(registry_state "$next")
[ "$state" = free ] || fail "$next cannot be released: $state"

fixes=$(jq -r "$fixable"' | group_by(.PkgName)[] | "  - `\(.[0].PkgName)`: \(map(.VulnerabilityID) | unique | join(", "))"' "$report")
cp CHANGELOG.md target/CHANGELOG.before.md
{
  sed '/^## /,$d' target/CHANGELOG.before.md
  printf '## %s (%s)\n### Security\n- Newest Red Hat updates (automatic patch). Fixed since %s:\n%s\n\n' \
    "$next" "$(date +%F)" "$current" "$fixes"
  sed -n '/^## /,$p' target/CHANGELOG.before.md
} > CHANGELOG.md
git --no-pager diff -- CHANGELOG.md

NO_CACHE=true ./build.sh build
./build.sh test
./build.sh scan || fail "the Red Hat updates do not remove all findings - update the Red Hat image, see the README"

if [ "$DRY_RUN" = true ]; then
  cp target/CHANGELOG.before.md CHANGELOG.md
  echo "Dry run: $next is fine, nothing pushed"
  exit 0
fi

# Git first: an image without a changelog entry would block the next patch. If only the push of the
# image fails, start the workflow `Release`.
git add CHANGELOG.md
git commit --quiet -m "Release $next: security patch"
git tag -a -m "Release $next" "v$next"
git push --atomic origin "HEAD:refs/heads/$BRANCH" "refs/tags/v$next"
./build.sh push
echo "Released $IMAGE:$next"
