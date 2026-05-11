#!/usr/bin/env bash
# macswap (macOS) — troca o MAC da Wi-Fi para reiniciar portal cativo.
# Plug-and-play: usa só ferramentas nativas do macOS (ifconfig, networksetup, airport).
# Uso: ./macswap-macos.sh [-i en0] [-m AA:BB:CC:DD:EE:FF] [--show] [--restore]

set -euo pipefail

STATE_HOME="${HOME}"
[[ -n "${SUDO_USER:-}" ]] && STATE_HOME=$(dscl . -read "/Users/$SUDO_USER" NFSHomeDirectory 2>/dev/null | awk '{print $2}' || echo "/Users/$SUDO_USER")
STATE_FILE="${STATE_HOME}/.macswap_original"

IFACE=""
TARGET_MAC=""
SHOW=0
RESTORE=0

usage() { sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//'; exit 0; }

while [[ $# -gt 0 ]]; do
    case "$1" in
        -i|--iface)   IFACE="$2"; shift 2 ;;
        -m|--mac)     TARGET_MAC="$2"; shift 2 ;;
        --show)       SHOW=1; shift ;;
        --restore)    RESTORE=1; shift ;;
        -h|--help)    usage ;;
        *) echo "[!] argumento desconhecido: $1" >&2; exit 2 ;;
    esac
done

if [[ $EUID -ne 0 ]]; then
    echo "[i] solicitando privilégios de root via sudo..."
    exec sudo -E bash "$0" "$@"
fi

detect_iface() {
    networksetup -listallhardwareports | awk '
        /^Hardware Port:[[:space:]]*Wi-?Fi/ { found=1; next }
        found && /^Device:/ { print $2; exit }'
}

random_mac() {
    printf '%02x:%02x:%02x:%02x:%02x:%02x\n' \
        $(( ( ($RANDOM & 0xFC) | 0x02 ) & 0xFF )) \
        $(( $RANDOM & 0xFF )) \
        $(( $RANDOM & 0xFF )) \
        $(( $RANDOM & 0xFF )) \
        $(( $RANDOM & 0xFF )) \
        $(( $RANDOM & 0xFF )) \
    | tr '[:lower:]' '[:upper:]'
}

get_mac() {
    ifconfig "$1" 2>/dev/null | awk '/[[:space:]]ether[[:space:]]/ { print toupper($2); exit }'
}

normalize_mac() {
    local clean
    clean=$(echo "$1" | tr -d ':-' | tr '[:lower:]' '[:upper:]')
    [[ ${#clean} -ne 12 ]] && return 1
    echo "$clean" | sed 's/\(..\)/\1:/g; s/:$//'
}

upper() { echo "$1" | tr '[:lower:]' '[:upper:]'; }

if [[ -z "$IFACE" ]]; then
    IFACE=$(detect_iface)
fi
if [[ -z "$IFACE" ]]; then
    echo "[!] interface Wi-Fi não encontrada. Use -i en0." >&2; exit 1
fi

CURRENT=$(get_mac "$IFACE")
[[ -z "$CURRENT" ]] && { echo "[!] não consegui ler o MAC de $IFACE" >&2; exit 1; }
echo "[i] interface: $IFACE"
echo "[i] MAC atual: $CURRENT"
[[ "$SHOW" == "1" ]] && exit 0

if [[ "$RESTORE" == "1" ]]; then
    [[ -f "$STATE_FILE" ]] || { echo "[!] não há MAC salvo." >&2; exit 1; }
    TARGET_MAC=$(grep "^$IFACE=" "$STATE_FILE" | tail -1 | cut -d= -f2)
    [[ -z "$TARGET_MAC" ]] && { echo "[!] $IFACE não salvo." >&2; exit 1; }
elif [[ -n "$TARGET_MAC" ]]; then
    TARGET_MAC=$(normalize_mac "$TARGET_MAC") || { echo "[!] MAC inválido." >&2; exit 1; }
else
    TARGET_MAC=$(random_mac)
fi

touch "$STATE_FILE"
if ! grep -q "^$IFACE=" "$STATE_FILE"; then
    echo "$IFACE=$CURRENT" >> "$STATE_FILE"
fi

if [[ "$(upper "$TARGET_MAC")" == "$(upper "$CURRENT")" ]]; then
    echo "[i] MAC alvo igual ao atual — nada a fazer."; exit 0
fi

echo "[+] aplicando: $TARGET_MAC"

# disassociate antes (best-effort; 'airport' removido no macOS 14.4+)
AIRPORT="/System/Library/PrivateFrameworks/Apple80211.framework/Versions/Current/Resources/airport"
[[ -x "$AIRPORT" ]] && "$AIRPORT" "$IFACE" -z 2>/dev/null || true

# captura SSID antes de derrubar (best-effort)
# - networksetup -getairportnetwork: removido no macOS 15 Sequoia
# - fallback: ipconfig getsummary (requer root; já temos via sudo)
SSID=""
SSID=$(networksetup -getairportnetwork "$IFACE" 2>/dev/null \
        | sed -E 's/^Current Wi-Fi Network: //') || true
if [[ -z "$SSID" || "$SSID" == "You are not associated"* ]]; then
    SSID=$(ipconfig getsummary "$IFACE" 2>/dev/null \
            | awk -F ' : ' '/ SSID / { print $2; exit }') || SSID=""
fi

ifconfig "$IFACE" ether "$TARGET_MAC"

networksetup -setairportpower "$IFACE" off >/dev/null 2>&1 || true
sleep 1
networksetup -setairportpower "$IFACE" on  >/dev/null 2>&1 || true
sleep 3

# tenta re-associar; em macOS 15+ o setairportnetwork some, então
# confiamos no auto-rejoin do CoreWLAN para a última rede salva.
if [[ -n "$SSID" && "$SSID" != "You are not associated"* ]]; then
    networksetup -setairportnetwork "$IFACE" "$SSID" >/dev/null 2>&1 || true
fi

sleep 1
NEW=$(get_mac "$IFACE")
echo "[=] MAC agora: $NEW"
if [[ "$(upper "$NEW")" != "$(upper "$TARGET_MAC")" ]]; then
    echo "[!] driver/SO rejeitou — em Macs com Apple Silicon (M1+) o" >&2
    echo "    Wi-Fi pode bloquear troca de MAC no firmware. Tente outro" >&2
    echo "    valor; se persistir, não há solução em user-space." >&2
    exit 1
fi
echo "[OK] reconecte ao Wi-Fi e refaça o portal."
