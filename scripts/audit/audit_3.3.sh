#!/bin/bash
# CIS 3.3 Ensure the Apache User Account Is Locked (Automated)

get_status() {
  local output
  output="$(LC_ALL=C passwd -S apache 2>/dev/null)" || return 1
  awk 'NR == 1 && $1 == "apache" && NF >= 2 {print $2; found = 1}
       END {if (!found) exit 1}' <<< "$output"
}

if ! grep -q "^apache:" /etc/passwd; then
  echo "[FAIL] User apache not found in /etc/passwd (Current: missing | Expected: valid user)"
  exit 1
fi

if ! TARGET_STATUS="$(get_status)"; then
  echo "[FAIL] Failed to read Apache password status (Current: unknown | Expected: LK or L)"
  exit 1
fi

if [ "$TARGET_STATUS" = "LK" ] || [ "$TARGET_STATUS" = "L" ]; then
  echo "[PASS] Apache password is locked (Current: $TARGET_STATUS | Expected: LK or L)"
  exit 0
else
  echo "[FAIL] Apache password is not locked (Current: $TARGET_STATUS | Expected: LK or L)"
  exit 1
fi
