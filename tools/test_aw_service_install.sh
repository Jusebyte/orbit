#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/home"
cat > "$TMP/bin/systemctl" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$TEST_SYSTEMCTL_LOG"
if [[ "${1:-}" == "--user" && "${2:-}" == "--version" ]]; then
    echo "systemd mock 255"
    exit 0
fi
exit 0
MOCK
chmod +x "$TMP/bin/systemctl"

export HOME="$TMP/home"
export XDG_CONFIG_HOME="$TMP/config dir"
export XDG_DATA_HOME="$TMP/state dir"
export XDG_CACHE_HOME="$TMP/cache dir"
export XDG_STATE_HOME="$TMP/state logs dir"
export TEST_SYSTEMCTL_LOG="$TMP/systemctl.log"
export PATH="$TMP/bin:/usr/bin:/bin"

bash "$ROOT/tools/install-orbit-aw-bridge.sh" > "$TMP/install.out"
UNIT="$XDG_CONFIG_HOME/systemd/user/orbit-aw-bridge.service"
COPIED="$XDG_DATA_HOME/orbit-aw-bridge/orbit_aw_bridge.py"
test -s "$UNIT"
test -s "$COPIED"
grep -q '^Restart=always$' "$UNIT"
grep -q '^RestartSec=3$' "$UNIT"
grep -q '^NoNewPrivileges=true$' "$UNIT"
grep -Fq "XDG_CACHE_HOME=$XDG_CACHE_HOME" "$UNIT"
grep -Fq "XDG_DATA_HOME=$XDG_DATA_HOME" "$UNIT"
grep -Fq "XDG_STATE_HOME=$XDG_STATE_HOME" "$UNIT"
test -s "$XDG_CONFIG_HOME/orbit-aw-bridge/config.json"
grep -q '^{' "$XDG_CONFIG_HOME/orbit-aw-bridge/config.json"
grep -Fq -- '--config-file' "$UNIT"
test -x "$ROOT/tools/orbit-logs.sh"
grep -Fq "orbit/logs/orbit.log" "$ROOT/tools/install-orbit-aw-bridge.sh"
grep -Fq "$XDG_CONFIG_HOME/orbit-aw-bridge/config.json" "$UNIT"
grep -Fq "\"$XDG_CONFIG_HOME/orbit-aw-bridge/config.json\"" "$UNIT"
# Re-running the installer preserves the user config file.
printf '{\n  "custom": "preserved"\n}\n' > "$XDG_CONFIG_HOME/orbit-aw-bridge/config.json"
bash "$ROOT/tools/install-orbit-aw-bridge.sh" > "$TMP/reinstall.out"
grep -Fq '"custom": "preserved"' "$XDG_CONFIG_HOME/orbit-aw-bridge/config.json"
grep -q 'orbit-aw-bridge.service' "$TEST_SYSTEMCTL_LOG"
grep -q 'enable orbit-aw-bridge.service' "$TEST_SYSTEMCTL_LOG"
grep -q 'restart orbit-aw-bridge.service' "$TEST_SYSTEMCTL_LOG"
# The path with a space must be quoted as one systemd ExecStart argument.
grep -Fq "\"$COPIED\"" "$UNIT"

bash "$ROOT/tools/uninstall-orbit-aw-bridge.sh" > "$TMP/uninstall.out"
test ! -e "$UNIT"
test ! -e "$COPIED"
grep -q 'disable --now orbit-aw-bridge.service' "$TEST_SYSTEMCTL_LOG"

echo 'AW Next systemd installer tests: PASS (install/reinstall, explicit XDG config/data/cache paths, user config preservation, path quoting, enable/start, copied helper and uninstall using mocked systemctl)'
