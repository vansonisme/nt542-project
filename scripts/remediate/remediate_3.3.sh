#!/bin/bash
# CIS 3.3 Ensure the Apache User Account Is Locked (Automated) - Remediation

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
  echo "[PASS] Apache password is already locked (Current: $TARGET_STATUS | Expected: LK or L)"
  exit 0
fi

if ! passwd -l apache >/dev/null 2>&1; then
  echo "[FAIL] Failed to lock Apache password (Current: $TARGET_STATUS | Expected: LK or L)"
  exit 1
fi

if ! NEW_STATUS="$(get_status)"; then
  echo "[FAIL] Failed to verify Apache password status (Current: unknown | Expected: LK or L)"
  exit 1
fi

if [ "$NEW_STATUS" = "LK" ] || [ "$NEW_STATUS" = "L" ]; then
  echo "[REMEDIATED] Locked Apache password from $TARGET_STATUS to $NEW_STATUS (Current: $NEW_STATUS | Expected: LK or L)"
  exit 0
else
  echo "[FAIL] Apache password is still unlocked (Current: $NEW_STATUS | Expected: LK or L)"
  exit 1
fi
