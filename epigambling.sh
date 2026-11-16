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

PYTHON=".venv/bin/python"
BRIDGE="usb-control.py"
PID_FILE="bridge.pid"
LOG_DIR="logs"
LOG_FILE="$LOG_DIR/bridge.log"
WS_PORT=8765
START_TIMEOUT=10  # seconds to wait for the WebSocket server

# Returns 0 if the bridge recorded in $PID_FILE is really running.
# Checks the command line too: after a reboot, the old PID may have been
# reused by an unrelated process.
is_running() {
    [[ -f "$PID_FILE" ]] || return 1
    local pid
    pid="$(cat "$PID_FILE")"
    [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null \
        && ps -p "$pid" -o args= | grep -q "$BRIDGE"
}

start_bridge() {
    mkdir -p "$LOG_DIR"
    # setsid + nohup detach the bridge from this terminal, so closing the
    # terminal window does not kill it. (setsid does not exist on macOS.)
    # -u: unbuffered output, so the log file is written in real time.
    if command -v setsid >/dev/null; then
        setsid nohup "$PYTHON" -u "$BRIDGE" >>"$LOG_FILE" 2>&1 &
    else
        nohup "$PYTHON" -u "$BRIDGE" >>"$LOG_FILE" 2>&1 &
    fi
    echo $! >"$PID_FILE"
    # Remove it from this shell's job table: no "Terminated" noise if we kill it.
    disown
}

# Returns 0 if something accepts TCP connections on $WS_PORT.
# Uses bash's built-in /dev/tcp, so no extra tool (nc, ss...) is needed.
port_open() {
    (exec 3<>"/dev/tcp/127.0.0.1/$WS_PORT") 2>/dev/null
}

show_log_tail() {
    echo "   Dernières lignes de $LOG_FILE :"
    tail -n 15 "$LOG_FILE" | sed 's/^/   | /'
}

# Waits until the bridge listens on $WS_PORT.
# Fails early if the bridge process dies (Python error, port already used...).
wait_for_bridge() {
    local waited=0
    while (( waited < START_TIMEOUT * 2 )); do
        if ! is_running; then
            echo "Le pont Python s'est arrêté au démarrage."
            show_log_tail
            rm -f "$PID_FILE"
            return 1
        fi
        if port_open; then
            return 0
        fi
        sleep 0.5
        (( waited++ ))
    done
    echo "Le pont Python ne répond pas sur le port $WS_PORT après ${START_TIMEOUT}s, arrêt."
    show_log_tail
    kill "$(cat "$PID_FILE")" 2>/dev/null
    rm -f "$PID_FILE"
    return 1
}

# Prints the serial port of the ESP32, using pyserial from the venv
# (same library as the bridge, works on Linux and macOS).
# Exit codes: 0 = found, 1 = not plugged in, 2 = pyserial not installed.
find_esp32() {
    "$PYTHON" - <<'EOF'
import sys
try:
    import serial.tools.list_ports
except ImportError:
    sys.exit(2)

# USB IDs (VID, PID) of the usual USB-serial chips on ESP32 boards
ESP32_USB_IDS = {
    (0x10C4, 0xEA60),  # Silicon Labs CP210x
    (0x1A86, 0x7523),  # WCH CH340
    (0x1A86, 0x55D4),  # WCH CH9102
    (0x303A, 0x1001),  # ESP32-S3/C3 native USB
}
for port in serial.tools.list_ports.comports():
    if (port.vid, port.pid) in ESP32_USB_IDS:
        print(port.device)
        sys.exit(0)
sys.exit(1)
EOF
}

check_esp32() {
    local port status
    port="$(find_esp32)"
    status=$?
    case $status in
        0) ;;
        1)
            echo "ESP32 non détecté."
            echo "   Vérifie que le câble USB de l'ESP32 est bien branché au NUC, puis relance."
            return 1 ;;
        2)
            echo "Le module pyserial est introuvable dans $PYTHON."
            echo "   Lance d'abord l'installation (voir README.md)."
            return 1 ;;
        *)
            echo "Erreur inattendue pendant la recherche de l'ESP32 (code $status)."
            return 1 ;;
    esac

    # Plugged in but not accessible: the user is probably not in the
    # "dialout" group yet (or did not log out / back in after adding it).
    if [[ ! -r "$port" || ! -w "$port" ]]; then
        echo "ESP32 détecté sur $port, mais pas les droits d'accès."
        echo "   Lance : sudo usermod -aG dialout \$USER"
        echo "   puis déconnecte-toi et reconnecte-toi (ou redémarre le NUC)."
        return 1
    fi

    echo "ESP32 détecté sur $port."
}

do_start() {
    if is_running; then
        echo "EpiGambling est déjà en marche (PID $(cat "$PID_FILE"))."
        return 0
    fi
    if [[ -f "$PID_FILE" ]]; then
        echo "Ancien fichier $PID_FILE trouvé (processus arrêté), nettoyage."
        rm -f "$PID_FILE"
    fi

    if [[ ! -x "$PYTHON" ]]; then
        echo "Environnement Python introuvable ($PYTHON)."
        echo "   Lance d'abord l'installation (voir README.md)."
        return 1
    fi

    check_esp32 || return 1

    start_bridge
    echo "Pont Python lancé (PID $(cat "$PID_FILE"), logs : $LOG_FILE)."

    wait_for_bridge || return 1
    echo "Serveur WebSocket prêt sur le port $WS_PORT."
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
