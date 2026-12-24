#!/bin/bash
# Starts the app: entrypoint.sh <command> [arguments]
#
# Java trusts the public CAs of the image. This adds, if they are there:
#   - the service CA of OpenShift
#   - EXTRA_CA_CERTS, STS_TRUSTSTORE: a file with certificates (PEM or DER), a directory with such files,
#     or a tar archive (also gzip) of one
# They go into a copy of the trust store in the temp directory, so nothing in the image has to be writable.
#
# Further settings for Java:
#   - STS_SERVICE_KEYSTORE, STS_SERVICE_KEYSTORE_PASSWORD: files with the key store of the app and its password
#   - STS_MAX_RAM_PERCENTAGE: heap limit
set -euo pipefail

SERVICE_CA="${SERVICE_CA:-/var/run/secrets/kubernetes.io/serviceaccount/service-ca.crt}"

log()  { echo "entrypoint: $1" >&2; }
fail() { log "$1"; exit 1; }

[ $# -gt 0 ] || fail "no command to start"

work=
store=
work_dir() { [ -n "$work" ] || work=$(mktemp -d); }

# $1: file, $2: directory for its certificates - one file for each, as keytool takes only the first one
split_certificates() {
  local pem="$1"
  if ! grep -aq -e '-----BEGIN CERTIFICATE-----' "$pem"; then
    pem="$work/der.pem" # DER?
    keytool -printcert -rfc -file "$1" > "$pem" 2> /dev/null || return 0
  fi
  awk -v dir="$2" '
    /-----BEGIN CERTIFICATE-----/ { out = sprintf("%s/%03d.pem", dir, ++n) }
    out                           { print > out }
    /-----END CERTIFICATE-----/   { close(out); out = "" }
  ' "$pem"
}

# $1: name for the messages, $2: file, directory or tar archive
trust() {
  local name="$1" path="$2" file pem id answer count=0
  [ -r "$path" ] || fail "$name: $path does not exist or is not readable"
  work_dir
  if [ -z "$store" ]; then
    store="$work/cacerts"
    mkdir "$work/trusted"
    cat "$JAVA_HOME/lib/security/cacerts" > "$store"
  fi
  if [ -f "$path" ] && tar -tf "$path" > /dev/null 2>&1; then
    rm -rf "$work/archive"
    mkdir "$work/archive"
    tar -xf "$path" -C "$work/archive" --no-same-owner --no-same-permissions || fail "$name: cannot extract $path"
    path="$work/archive"
  fi
  # -L: the files of a mounted ConfigMap or Secret are links - what is found twice, is added once
  while IFS= read -r -d '' file; do
    rm -rf "$work/new"
    mkdir "$work/new"
    split_certificates "$file" "$work/new"
    for pem in "$work/new"/*.pem; do
      [ -f "$pem" ] || { log "$name: no certificate in $file - ignored"; continue; }
      id=$(sha256sum < "$pem")
      id="${id%% *}"
      if [ ! -e "$work/trusted/$id" ]; then
        answer=$(keytool -importcert -noprompt -keystore "$store" -storepass changeit \
          -alias "extra-ca-$id" -file "$pem" 2>&1) || { log "$name: cannot add a certificate of $file - ignored: $answer"; continue; }
        : > "$work/trusted/$id"
      fi
      count=$((count + 1))
    done
  done < <(find -L "$path" -type f -print0)
  [ "$count" -gt 0 ] || fail "$name: no certificate in $2"
}

[ ! -r "$SERVICE_CA" ] || trust "service CA" "$SERVICE_CA"
[ -z "${EXTRA_CA_CERTS:-}" ] || trust EXTRA_CA_CERTS "$EXTRA_CA_CERTS"
[ -z "${STS_TRUSTSTORE:-}" ] || trust STS_TRUSTSTORE "$STS_TRUSTSTORE"
if [ -n "$store" ]; then
  trusted=("$work/trusted"/*)
  rm -rf "$work/new" "$work/archive" "$work/trusted" "$work/der.pem"
  export JDK_JAVA_OPTIONS="${JDK_JAVA_OPTIONS:-} -Djavax.net.ssl.trustStore=$store"
  log "${#trusted[@]} extra CA certificate(s) trusted"
fi

if [ -n "${STS_SERVICE_KEYSTORE:-}" ]; then
  if [ -r "$STS_SERVICE_KEYSTORE" ] && [ -r "${STS_SERVICE_KEYSTORE_PASSWORD:-}" ]; then
    # in a file: Java prints JDK_JAVA_OPTIONS at the start, the password must not be in there
    work_dir
    password=$(sed 's/[\\"]/\\&/g' "$STS_SERVICE_KEYSTORE_PASSWORD")
    (umask 077 && printf '"-Djavax.net.ssl.keyStore=%s"\n"-Djavax.net.ssl.keyStorePassword=%s"\n' \
      "$STS_SERVICE_KEYSTORE" "$password" > "$work/keystore.args")
    unset password
    export JDK_JAVA_OPTIONS="${JDK_JAVA_OPTIONS:-} @$work/keystore.args"
    log "key store $STS_SERVICE_KEYSTORE is used"
  else
    log "STS_SERVICE_KEYSTORE: the key store or its password file is not readable - ignored"
  fi
fi

if [ -n "${STS_MAX_RAM_PERCENTAGE:-}" ]; then
  export JDK_JAVA_OPTIONS="${JDK_JAVA_OPTIONS:-} -XX:MaxRAMPercentage=$STS_MAX_RAM_PERCENTAGE"
fi

exec "$@"
