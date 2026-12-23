#!/bin/bash
# Starts the app: entrypoint.sh <command> [arguments]
#
# Java trusts the public CAs of the image. This adds, if they are there:
#   - the service CA of OpenShift
#   - EXTRA_CA_CERTS: a PEM file, or a directory with PEM files
# They go into a copy of the trust store in the temp directory, so nothing in the image has to be writable.
set -euo pipefail

SERVICE_CA="${SERVICE_CA:-/var/run/secrets/kubernetes.io/serviceaccount/service-ca.crt}"

fail() { echo "entrypoint: $1" >&2; exit 1; }

[ $# -gt 0 ] || fail "no command to start"

files=()
[ ! -r "$SERVICE_CA" ] || files+=("$SERVICE_CA")
if [ -n "${EXTRA_CA_CERTS:-}" ]; then
  if [ -d "$EXTRA_CA_CERTS" ]; then
    for file in "$EXTRA_CA_CERTS"/*; do
      [ ! -f "$file" ] || files+=("$file")
    done
  elif [ -f "$EXTRA_CA_CERTS" ]; then
    files+=("$EXTRA_CA_CERTS")
  else
    fail "EXTRA_CA_CERTS: $EXTRA_CA_CERTS does not exist"
  fi
fi

if [ ${#files[@]} -gt 0 ]; then
  dir=$(mktemp -d)
  store="$dir/cacerts"
  cat "$JAVA_HOME/lib/security/cacerts" > "$store"
  count=0
  for file in "${files[@]}"; do
    # keytool takes only the first certificate of a file - so one file for each
    rm -f "$dir"/*.pem
    awk -v dir="$dir" '
      /-----BEGIN CERTIFICATE-----/ { out = sprintf("%s/%03d.pem", dir, ++n) }
      out                           { print > out }
      /-----END CERTIFICATE-----/   { close(out); out = "" }
    ' "$file"
    for pem in "$dir"/*.pem; do
      [ -f "$pem" ] || fail "no PEM certificate in $file"
      count=$((count + 1))
      answer=$(keytool -importcert -noprompt -keystore "$store" -storepass changeit \
        -alias "extra-ca-$count" -file "$pem" 2>&1) || fail "cannot add a certificate of $file: $answer"
    done
  done
  rm -f "$dir"/*.pem
  export JDK_JAVA_OPTIONS="${JDK_JAVA_OPTIONS:-} -Djavax.net.ssl.trustStore=$store"
  echo "entrypoint: $count extra CA certificate(s) trusted" >&2
fi

exec "$@"
