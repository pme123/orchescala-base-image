#!/bin/bash
# Runs INSIDE the image, started by `./build.sh test` as OpenShift does it: random user id, group root.
work=$(mktemp -d)
failed=0
server=
trap '[ -z "$server" ] || kill "$server"; rm -rf "$work"' EXIT

check() {
  local name="$1" out
  shift
  if out=$("$@" 2>&1); then
    echo "ok      $name"
  else
    echo "FAILED  $name"
    tail -n 5 <<< "$out" | sed 's/^/        /'
    failed=1
  fi
}

start=/opt/sbin/entrypoint.sh
flag() { java "${@:2}" -XX:+PrintFlagsFinal -version 2> /dev/null | grep -w MaxRAMPercentage | grep -qw "$1"; }

not_root()       { [ "$(id -u)" != 0 ] && [ "$(id -g)" = 0 ]; }
java_21()        { java -version 2>&1 | grep -q 'openjdk version "21\.'; }
heap_default()   { flag 70.000000; }
heap_override()  { flag 50.000000 -XX:MaxRAMPercentage=50; }
time_zone()      { [[ "$(date +%Z)" =~ ^CES?T$ ]]; }
starts()         { [ "$("$start" printf '%s|' 'a b' c)" = "a b|c|" ]; }
exit_code()      { "$start" bash -c 'exit 7'; [ $? -eq 7 ]; }
no_command()     { ! "$start"; }

no_setuid()      { local found; found=$(find / -xdev -type f -perm /6000 2> /dev/null); [ -z "$found" ] || { echo "$found"; return 1; }; }

# what Java and the system trust for TLS: without eMudhra, but with the other public CAs
no_emudhra() {
  local java system
  java=$(keytool -list -v -cacerts -storepass changeit 2> /dev/null)
  system=$(trust list --filter=ca-anchors --purpose=server-auth)
  ! grep -iE 'emudhra|emsign' <<< "$java$system" || return 1
  [ "$(grep -c '^Alias name:' <<< "$java")" -gt 50 ] || { echo "the public CAs of Java are missing"; return 1; }
  [ "$(grep -c 'label:' <<< "$system")" -gt 50 ] || { echo "the public CAs of the system are missing"; return 1; }
}

certificate() { # $1: name - prints a new certificate as PEM
  keytool -genkeypair -keystore "$work/$1.p12" -storepass changeit -alias ca -keyalg EC -dname "CN=$1" 2> /dev/null
  keytool -exportcert -rfc -keystore "$work/$1.p12" -storepass changeit -alias ca 2> /dev/null
}

# the trust store a started java uses: has the certificates $1.. and still the public ones
trusts() {
  local store list name
  store=$("$start" java -XshowSettings:properties -version 2>&1 | sed -n 's/.*javax.net.ssl.trustStore = //p')
  [ -n "$store" ] || { echo "no trust store set"; return 1; }
  list=$(keytool -list -v -keystore "$store" -storepass changeit)
  for name in "$@"; do
    grep -q "Owner: CN=$name\$" <<< "$list" || { echo "$name is missing"; return 1; }
  done
  [ "$(grep -c '^Alias name:' <<< "$list")" -gt 50 ] || { echo "the public CAs are missing"; return 1; }
}
ca_file()     { EXTRA_CA_CERTS="$work/certs/bundle.crt" trusts one two; }
ca_dir()      { EXTRA_CA_CERTS="$work/certs" trusts one two three; }
ca_service()  { SERVICE_CA="$work/certs/three.crt" trusts three; }
ca_missing()  { ! EXTRA_CA_CERTS=/nowhere "$start" true; }
ca_broken()   { echo nonsense > "$work/broken.crt"; ! EXTRA_CA_CERTS="$work/broken.crt" "$start" true; }

# the HEALTHCHECK against a small server in place of a worker app
health_check() {
  mkdir -p "$work/www/docs"
  java -m jdk.httpserver -b 127.0.0.1 -p "$WORKER_APP_PORT" -d "$work/www" > "$work/server.txt" 2>&1 &
  server=$!
  for _ in $(seq 30); do
    curl -fsSL -o /dev/null "http://localhost:$WORKER_APP_PORT/docs" && return 0
    sleep 1
  done
  cat "$work/server.txt"
  return 1
}

mkdir "$work/certs"
{ certificate one; certificate two; } > "$work/certs/bundle.crt"
certificate three > "$work/certs/three.crt"

check "no root, group root"                          not_root
check "Java 21"                                      java_21
check "heap limit 70 %"                              heap_default
check "heap limit can be overridden by the app"      heap_override
check "time zone Europe/Zurich"                      time_zone
check "no setuid or setgid program"                  no_setuid
check "eMudhra is not trusted"                       no_emudhra
check "entrypoint passes the arguments on"           starts
check "entrypoint passes the exit code on"           exit_code
check "entrypoint refuses to start nothing"          no_command
check "EXTRA_CA_CERTS: a file with two certificates" ca_file
check "EXTRA_CA_CERTS: a directory"                  ca_dir
check "service CA of OpenShift"                      ca_service
check "EXTRA_CA_CERTS: a wrong path fails"           ca_missing
check "EXTRA_CA_CERTS: a broken file fails"          ca_broken
health_check > "$work/health.txt" 2>&1
check "health check on port $WORKER_APP_PORT"        [ $? -eq 0 ]
exit "$failed"
