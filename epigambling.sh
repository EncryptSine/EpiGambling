#!/usr/bin/env bash
#
# EpiGambling kiosk launcher.
#
# Usage:
#   ./epigambling.sh start   # start the Python bridge and open the game fullscreen
#   ./epigambling.sh reset   # stop + start (also resets the hack counter)
#   ./epigambling.sh stop    # stop everything

# Exit on unset variables and failed pipes; we handle command errors ourselves.
set -uo pipefail

# Always run from the repo directory, so relative paths work
# no matter where the script is called from.
cd "$(dirname "$0")" || exit 1

do_start() {
    echo "[start] check if already running"
    echo "[start] check that the ESP32 is plugged in"
    echo "[start] start the Python bridge in the background"
    echo "[start] wait for the WebSocket server on port 8765"
    echo "[start] open the game fullscreen in Firefox"
}

do_stop() {
    echo "[stop] stop the Python bridge"
    echo "[stop] close the kiosk Firefox window"
}

usage() {
    echo "Usage: ./epigambling.sh start | reset | stop"
}

case "${1:-}" in
    start) do_start ;;
    stop)  do_stop ;;
    reset) do_stop; do_start ;;
    *)     usage; exit 1 ;;
esac
