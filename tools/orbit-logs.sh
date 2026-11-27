#!/usr/bin/env bash
set -euo pipefail

STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
LOG_FILE="$STATE_HOME/orbit/logs/orbit.log"

case "${1:---tail}" in
  --path|-p)
    printf '%s\n' "$LOG_FILE"
    ;;
  --follow|-f)
    if [[ ! -f "$LOG_FILE" ]]; then
      echo "Orbit log not found yet: $LOG_FILE" >&2
      echo "Open Pegasus and visit Suggestions or Discover once, then retry." >&2
      exit 1
    fi
    tail -n 250 -F "$LOG_FILE"
    ;;
  --tail|-t)
    if [[ ! -f "$LOG_FILE" ]]; then
      echo "Orbit log not found yet: $LOG_FILE" >&2
      echo "Open Pegasus and visit Suggestions or Discover once, then retry." >&2
      exit 1
    fi
    tail -n 250 "$LOG_FILE"
    ;;
  --help|-h)
    echo "Usage: $0 [--path|--tail|--follow]"
    echo "Active log: $LOG_FILE"
    ;;
  *)
    echo "Unknown option: $1 (use --help)" >&2
    exit 2
    ;;
esac
