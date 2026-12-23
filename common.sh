# shellcheck shell=bash
# shared by build.sh and patch.sh
IMAGE="${IMAGE:-ghcr.io/pme123/orchescala-base-image}"

fail() { echo "ERROR: $1" >&2; exit 1; }

changelog_version() {
  local version
  version=$(sed -n 's/^## \([0-9]*\.[0-9]*\.[0-9]*\) .*/\1/p' CHANGELOG.md | head -n 1)
  [ -n "$version" ] || fail "no version found in CHANGELOG.md"
  echo "$version"
}

# $1: version - prints `released`, `free`, or the answer of the registry if that does not tell
registry_state() {
  local answer
  if answer=$(docker manifest inspect "$IMAGE:$1" 2>&1); then
    echo released
  elif [[ "$answer" == *"manifest unknown"* || "$answer" == *"no such manifest"* ]]; then
    echo free
  else
    echo "$answer"
  fi
}
