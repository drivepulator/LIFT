#!/usr/bin/env bash
# Copies the shared family UI from LIFT (the original) into a FIGHT or FEAST checkout.
# Usage: scripts/sync-family-ui.sh ../FIGHT        (add --check to only compare)
#        scripts/sync-family-ui.sh ../feast
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
fight="${1:?path to the FIGHT or FEAST checkout}"
mode="${2:-}"
status=0
for f in FamilyUI.swift HoldCountdown.swift; do
  src="$here/Sources/App/Family/$f"
  dst="$fight/Sources/App/Family/$f"
  if [ "$mode" = "--check" ]; then
    if ! cmp -s "$src" "$dst"; then echo "out of sync: $f"; status=1; fi
  else
    mkdir -p "$(dirname "$dst")"
    cp "$src" "$dst"
    echo "copied $f"
  fi
done
exit $status
