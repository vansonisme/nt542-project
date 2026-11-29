#!/bin/bash
# CIS 5.15 Ensure the IP Addresses for Listening for Requests Are Specified (Automated) - Remediation
# Usage: bash remediate_5.15.sh [IP_ADDRESS]
set -euo pipefail

get_value() {
  shopt -s nullglob
  local files=(/etc/httpd/conf/httpd.conf /etc/httpd/conf.d/*.conf)
  local lines
  lines=$(grep -hiE '^[[:space:]]*Listen[[:space:]]' "${files[@]}" 2>/dev/null || true)

  if [ -z "$lines" ]; then
    echo "missing"
    return
  fi

  while read -r _ address _; do
    if [[ "$address" != *:* || "$address" == 0.0.0.0:* || "$address" == \*:* || "$address" == \[::\]:* || "$address" == \[::ffff:0.0.0.0\]:* ]]; then
      echo "unrestricted"
      return
    fi
  done <<< "$lines"

  echo "restricted"
}

fail() {
  printf '[FAIL] %s (Current: %s | Expected: %s)\n' "$1" "$2" "$3"
  exit 1
}

RESULT=$(get_value)

if [ "$RESULT" = "restricted" ]; then
  echo "[PASS] Listen directive IP binding already compliant (Current: $RESULT | Expected: restricted)"
  exit 0
else
  BIND_IP=${1:-$(ip -o -4 addr show scope global | awk 'NR == 1 {sub(/\/.*/, "", $4); print $4}')} ||
    fail "Could not read local IPv4 addresses" unavailable "local IPv4"

  # Validate the IP exists on the host
  if [[ -z "$BIND_IP" ]] || ! ip -o -4 addr show | grep -F " $BIND_IP/" >/dev/null; then
    fail "IP ${BIND_IP:-unavailable} not found on host" "$RESULT" restricted
  fi

  shopt -s nullglob
  main_config=/etc/httpd/conf/httpd.conf
  files=("$main_config" /etc/httpd/conf.d/*.conf)
  pattern='(^[[:blank:]]*Listen[[:blank:]]+)(0\.0\.0\.0:|\*:|\[::\]:|\[::ffff:0\.0\.0\.0\]:)?([0-9]+)([[:space:]]|$)'

  if [ "$RESULT" = "missing" ]; then
    files=("$main_config")
  fi

  backup_dir=$(mktemp -d) || fail "Could not create temporary backups" "$RESULT" restricted
  changed_files=()
  restart_attempted=0
  cleanup() {
    local status=$? index
    if (( status != 0 )); then
      for index in "${!changed_files[@]}"; do
        cp -p "$backup_dir/$index" "${changed_files[index]}" || return
      done
      if (( restart_attempted )); then
        systemctl restart httpd >&2 || true
      fi
    fi
    rm -rf -- "$backup_dir"
  }
  trap cleanup EXIT

  for file in "${files[@]}"; do
    if [ "$RESULT" != "missing" ] && ! grep -Eiq "$pattern" "$file"; then
      continue
    fi

    if [ ! -e "$file.cis.bak" ]; then
      cp -p "$file" "$file.cis.bak" || fail "Could not back up $file" "$RESULT" restricted
    fi
    cp -p "$file" "$backup_dir/${#changed_files[@]}" || fail "Could not snapshot $file" "$RESULT" restricted
    changed_files+=("$file")

    if [ "$RESULT" = "missing" ]; then
      printf '\nListen %s:80\n' "$BIND_IP" >> "$file" || fail "Could not update $file" "$RESULT" restricted
    else
      # Replace just the bind address and preserve the port and the rest of the directive.
      sed -Ei --follow-symlinks "s/$pattern/\1${BIND_IP}:\3\4/I" "$file" ||
        fail "Could not update $file" "$RESULT" restricted
    fi
  done

  if ! httpd -t >/dev/null 2>&1; then
    fail "Apache configuration syntax check failed" invalid valid
  fi
  restart_attempted=1
  if ! systemctl restart httpd >/dev/null 2>&1; then
    fail "Failed to restart httpd service" restart_failed running
  fi

  RESULT=$(get_value)
  if [ "$RESULT" = "restricted" ]; then
    echo "[REMEDIATED] Listen directive IP binding (Current: $RESULT | Expected: restricted)"
    exit 0
  else
    echo "[FAIL] Listen directive IP binding (Current: $RESULT | Expected: restricted)"
    exit 1
  fi
fi
