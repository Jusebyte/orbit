#!/usr/bin/env bash
set -euo pipefail

UNIT_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/orbit-aw-bridge.service"
INSTALL_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/orbit-aw-bridge"

if command -v systemctl >/dev/null 2>&1 && systemctl --user --version >/dev/null 2>&1; then
    systemctl --user disable --now orbit-aw-bridge.service 2>/dev/null || true
    systemctl --user daemon-reload || true
fi
rm -f "$UNIT_FILE"
rmdir "$(dirname -- "$UNIT_FILE")" 2>/dev/null || true
rm -f "$INSTALL_DIR/orbit_aw_bridge.py"
rmdir "$INSTALL_DIR" 2>/dev/null || true

echo "Orbit AW Next automatic bridge startup has been removed."
