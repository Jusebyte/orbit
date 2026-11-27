#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
THEME_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
PYTHON_BIN="$(command -v python3 || true)"
if [[ -z "$PYTHON_BIN" ]]; then
    echo "Python 3 was not found. Install python3, then run this installer again." >&2
    exit 1
fi
if ! command -v ffmpeg >/dev/null 2>&1; then
    echo "Warning: ffmpeg was not found. Steam trailers supplied only as HLS/DASH manifests will not play until ffmpeg is installed." >&2
    echo "Install ffmpeg with your distribution's package manager, then rerun this installer (or restart the service)." >&2
fi
if ! command -v systemctl >/dev/null 2>&1 || ! systemctl --user --version >/dev/null 2>&1; then
    echo "A working systemd user session is required for automatic startup." >&2
    echo "You can still run: python3 \"$SCRIPT_DIR/orbit_aw_bridge.py\"" >&2
    exit 1
fi

INSTALL_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/orbit-aw-bridge"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
UNIT_FILE="$UNIT_DIR/orbit-aw-bridge.service"
BRIDGE_CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/orbit-aw-bridge"
BRIDGE_CONFIG="$BRIDGE_CONFIG_DIR/config.json"
CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
mkdir -p "$INSTALL_DIR" "$UNIT_DIR" "$BRIDGE_CONFIG_DIR"
if [[ ! -e "$BRIDGE_CONFIG" ]]; then
    printf '{\n}\n' > "$BRIDGE_CONFIG"
    chmod 0600 "$BRIDGE_CONFIG"
fi
install -m 0755 "$SCRIPT_DIR/orbit_aw_bridge.py" "$INSTALL_DIR/orbit_aw_bridge.py"

# Quote arguments using systemd's command-line escaping rules, including paths
# whose home directory contains spaces or quote characters.
systemd_quote() {
    local value="$1"
    value="${value//\\/\\\\}"
    value="${value//\"/\\\"}"
    printf '"%s"' "$value"
}

{
    cat <<UNIT
[Unit]
Description=Orbit Achievement Watcher Next bridge
After=default.target

[Service]
Type=simple
ExecStart=$(systemd_quote "$PYTHON_BIN") $(systemd_quote "$INSTALL_DIR/orbit_aw_bridge.py") --config-file $(systemd_quote "$BRIDGE_CONFIG")
Restart=always
RestartSec=3
Environment=PYTHONUNBUFFERED=1
Environment=$(systemd_quote "XDG_CACHE_HOME=$CACHE_HOME")
Environment=$(systemd_quote "XDG_DATA_HOME=$DATA_HOME")
Environment=$(systemd_quote "XDG_STATE_HOME=$STATE_HOME")
NoNewPrivileges=true
PrivateTmp=true

[Install]
WantedBy=default.target
UNIT
} > "$UNIT_FILE"
chmod 0644 "$UNIT_FILE"

systemctl --user daemon-reload
systemctl --user enable orbit-aw-bridge.service
# Restart an existing service so the newly copied helper (including the Steam
# Store metadata proxy) is loaded immediately; start it on first installation.
systemctl --user restart orbit-aw-bridge.service 2>/dev/null || systemctl --user start orbit-aw-bridge.service

echo "Orbit local helper installed and enabled for automatic startup."
echo "Service: systemctl --user status orbit-aw-bridge.service"
echo "Logs:    $STATE_HOME/orbit/logs/orbit.log"
echo "Tail:    bash \"$SCRIPT_DIR/orbit-logs.sh\" --follow"
echo "Health:  http://127.0.0.1:8765/health"
echo "The service reads this exact config path, even when XDG_CONFIG_HOME is customized."
echo "The helper provides the AW Next achievements bridge, Steam catalog proxy, and adaptive Steam trailer remux/cache."
echo "AW Next can start later; the helper reconnects automatically."
