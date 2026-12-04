#!/usr/bin/env bash
# Double-click launcher for SmartRail.app.
# Finder's PATH does not include Homebrew, so Java and Maven are found by location.
# The first click creates a local .env password file, development certificates, and
# compiles the project. Passwords are never written into the repository.
set -euo pipefail
shopt -s nullglob

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:${PATH:-}"

RESOURCES="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$RESOURCES/../../.." && pwd)"
cd "$ROOT"
mkdir -p "$ROOT/logs"
LOG="$ROOT/logs/control-center.log"

alert() {
  local message="${1//\"/}"
  osascript -e "display alert \"SmartRail\" message \"$message\"" >/dev/null 2>&1 || true
}

notify() {
  local message="${1//\"/}"
  osascript -e "display notification \"$message\" with title \"SmartRail\"" >/dev/null 2>&1 || true
}

fail() {
  echo "ERROR: $1" >>"$LOG"
  alert "$1"
  exit 1
}

java_major() {
  local ver
  ver="$("$1" -version 2>&1 | head -1 || true)"
  if [[ "$ver" =~ version\ \"1\.([0-9]+) ]]; then
    echo "${BASH_REMATCH[1]}"
  elif [[ "$ver" =~ version\ \"([0-9]+) ]]; then
    echo "${BASH_REMATCH[1]}"
  fi
}

find_java() {
  local c major home jdk
  local candidates=()
  if [ -n "${JAVA_HOME:-}" ] && [ -x "${JAVA_HOME}/bin/java" ]; then
    candidates+=("${JAVA_HOME}/bin/java")
  fi
  if [ -x /usr/libexec/java_home ]; then
    home="$(/usr/libexec/java_home -v 21 2>/dev/null || true)"
    if [ -n "$home" ] && [ -x "$home/bin/java" ]; then
      candidates+=("$home/bin/java")
    fi
  fi
  for c in \
    "$HOME/.sdkman/candidates/java/current/bin/java" \
    /opt/homebrew/opt/openjdk@21/bin/java \
    /opt/homebrew/opt/openjdk/bin/java \
    /usr/local/opt/openjdk@21/bin/java \
    /usr/local/opt/openjdk/bin/java \
    /usr/bin/java
  do
    if [ -x "$c" ]; then
      candidates+=("$c")
    fi
  done
  for jdk in /Library/Java/JavaVirtualMachines/*/Contents/Home/bin/java; do
    if [ -x "$jdk" ]; then
      candidates+=("$jdk")
    fi
  done
  if command -v java >/dev/null 2>&1; then
    candidates+=("$(command -v java)")
  fi
  for c in "${candidates[@]+"${candidates[@]}"}"; do
    major="$(java_major "$c")"
    if [ -n "$major" ] && [ "$major" -ge 21 ]; then
      echo "$c"
      return 0
    fi
  done
  return 1
}

load_env() {
  local line
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    case "$line" in
      ''|\#*) continue ;;
      *=*) export "$line" ;;
    esac
  done < "$ROOT/.env"
}

ensure_env() {
  local pass
  if [ -f "$ROOT/.env" ]; then
    load_env
    if [ -z "${SMARTRAIL_KEYSTORE_PASSWORD:-}" ] || [ -z "${SMARTRAIL_TRUSTSTORE_PASSWORD:-}" ]; then
      fail "Set SMARTRAIL_KEYSTORE_PASSWORD and SMARTRAIL_TRUSTSTORE_PASSWORD in .env."
    fi
    return 0
  fi
  if [ -f certs/server-keystore.p12 ] || [ -f certs/client-truststore.p12 ]; then
    fail "Certificates already exist, but .env is missing. Restore that file, or delete the certs folder and double-click SmartRail again."
  fi
  if ! pass="$(openssl rand -hex 16 2>/dev/null)"; then
    pass="$(python3 -c 'import secrets; print(secrets.token_hex(16))')"
  fi
  umask 077
  printf 'SMARTRAIL_KEYSTORE_PASSWORD=%s\nSMARTRAIL_TRUSTSTORE_PASSWORD=%s\n' "$pass" "$pass" > "$ROOT/.env"
  unset pass
  load_env
}

ensure_certs() {
  local hosts=() host
  if [ -f certs/server-keystore.p12 ] && [ -f certs/client-truststore.p12 ] && [ -f certs/untrusted-keystore.p12 ]; then
    return 0
  fi
  if [ ! -x "$(dirname "$JAVA")/keytool" ]; then
    fail "keytool was not found next to Java. Install a JDK 21, then double-click SmartRail again."
  fi
  export PATH="$(dirname "$JAVA"):${PATH}"
  hosts=(localhost)
  while IFS= read -r host; do
    case "$host" in
      ''|127.*|169.254.*) ;;
      *) hosts+=("$host") ;;
    esac
  done < <(ifconfig 2>/dev/null | awk '/inet / { print $2 }' | awk '!seen[$0]++')
  notify "Creating development certificates."
  if ! scripts/generate-dev-certs.sh "${hosts[@]}" >>"$LOG" 2>&1; then
    fail "Could not create certificates. Details are in logs/control-center.log."
  fi
}

find_maven() {
  local c
  if command -v mvn >/dev/null 2>&1; then
    command -v mvn
    return 0
  fi
  for c in \
    "${MAVEN_HOME:-}/bin/mvn" \
    "$HOME/.sdkman/candidates/maven/current/bin/mvn" \
    /opt/homebrew/bin/mvn \
    /usr/local/bin/mvn
  do
    if [ -x "$c" ]; then
      echo "$c"
      return 0
    fi
  done
  return 1
}

ensure_build() {
  local mvn
  if [ -f target/classes/com/smartrail/app/ControlCenterApp.class ] && [ -d target/dependency ]; then
    return 0
  fi
  if ! mvn="$(find_maven)"; then
    fail "Maven was not found. Install JDK 21 and Maven 3.9, then double-click SmartRail again. The first launch compiles the project."
  fi
  notify "Compiling SmartRail. The first launch can take a few minutes and needs the internet."
  if ! "$mvn" -q -DskipTests compile dependency:copy-dependencies -DincludeScope=runtime -DoutputDirectory=target/dependency >>"$LOG" 2>&1; then
    fail "The build failed. Details are in logs/control-center.log."
  fi
}

JAVA="$(find_java || true)"
if [ -z "$JAVA" ]; then
  fail "Java 21 was not found. Install a JDK 21, then double-click SmartRail again."
fi

existing="$(ps ax -o pid=,command= | awk '/com.smartrail.app.ControlCenterApp/ && !/awk/ { print $1; exit }' || true)"
if [ -n "$existing" ]; then
  osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $existing) to true" >/dev/null 2>&1 || true
  exit 0
fi

ensure_env
ensure_certs

port="$(awk -F= '/^nio\.tcp\.port=/ { gsub(/[[:space:]\r]/, "", $2); print $2; exit }' config/smartrail.properties)"
port="${port:-5000}"
args=("-Xdock:name=SmartRail")
if [ -f "${RESOURCES}/AppIcon.icns" ]; then
  args+=("-Xdock:icon=${RESOURCES}/AppIcon.icns")
fi
if lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1; then
  free=""
  candidate=$((port + 1))
  while [ "$candidate" -le $((port + 40)) ]; do
    if ! lsof -nP -iTCP:"$candidate" -sTCP:LISTEN >/dev/null 2>&1; then
      free="$candidate"
      break
    fi
    candidate=$((candidate + 1))
  done
  if [ -z "$free" ]; then
    fail "Port ${port} is in use and no nearby free port was found."
  fi
  args+=("-Dnio.tcp.port=${free}")
  notify "Port ${port} is in use. Opening on port ${free}."
else
  notify "Opening the Control Center."
fi

echo "----- $(date '+%Y-%m-%d %H:%M:%S') -----" >>"$LOG"
ensure_build

"$JAVA" ${args[@]+"${args[@]}"} -cp "target/classes:target/dependency/*" com.smartrail.app.ControlCenterApp >>"$LOG" 2>&1
status=$?
if [ "$status" -ne 0 ]; then
  fail "SmartRail stopped (status ${status}). Details are in logs/control-center.log."
fi
exit 0
