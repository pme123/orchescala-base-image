#!/bin/bash
# Builds, tests, scans and pushes the image. The version is the newest entry in CHANGELOG.md.
#
#   ./build.sh build | test | scan | push
#
#   test, scan   use the image of the last build
#   push         refuses a version that is already in the registry
#
# NO_CACHE=true       build with the newest Red Hat updates instead of those of an older build
# FIRST_RELEASE=true  push although the registry does not know the package yet
set -euo pipefail
cd "$(dirname "$0")"
source ./common.sh

build() {
  docker build --platform linux/amd64 --no-cache="${NO_CACHE:-false}" --build-arg VERSION="$VERSION" -t "$IMAGE:$VERSION" .
}

smoke_test() {
  docker run --rm -i --platform linux/amd64 --user 1000650000:0 --entrypoint bash "$IMAGE:$VERSION" -s \
    < test/smoke-test.sh || fail "the smoke test failed"
}

scan() {
  mkdir -p target
  trivy image --quiet --image-src docker --format cyclonedx --output "target/sbom-$VERSION.cdx.json" "$IMAGE:$VERSION"
  trivy image --quiet --image-src docker --severity CRITICAL,HIGH "$IMAGE:$VERSION"
  trivy image --quiet --image-src docker --severity CRITICAL,HIGH --ignore-unfixed --exit-code 1 "$IMAGE:$VERSION" > /dev/null \
    || fail "there are CRITICAL or HIGH findings with a fix - see above"
}

push() {
  local digest
  case "$(registry_state "$VERSION")" in
    released) fail "$IMAGE:$VERSION is already released - add a new version to CHANGELOG.md" ;;
    free)     ;;
    *)        [ "${FIRST_RELEASE:-false}" = true ] || fail "cannot check the registry: $(registry_state "$VERSION")" ;;
  esac
  docker push "$IMAGE:$VERSION"
  digest=$(docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' "$IMAGE:$VERSION" \
    | sed -n "s|^$IMAGE@||p" | head -n 1)
  [ -n "$digest" ] || fail "no digest for the pushed $IMAGE:$VERSION"
  echo "Pushed $IMAGE:$VERSION@$digest"
  # the workflow signs exactly this image
  [ -z "${GITHUB_OUTPUT:-}" ] || echo "digest=$digest" >> "$GITHUB_OUTPUT"
}

VERSION=$(changelog_version)
case "${1:-}" in
  build) build ;;
  test)  smoke_test ;;
  scan)  scan ;;
  push)  push ;;
  *)     fail "usage: ./build.sh build | test | scan | push" ;;
esac
