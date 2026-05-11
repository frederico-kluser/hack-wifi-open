#!/usr/bin/env bash
# macswap (Linux) — troca o MAC da Wi-Fi para reiniciar portal cativo.
# Plug-and-play: usa só ferramentas que toda distro já traz (ip, nmcli opcional).
# Uso: ./macswap-linux.sh [-i wlan0] [-m AA:BB:CC:DD:EE:FF] [--show] [--restore]

set -euo pipefail

# ---------- estado ----------
STATE_HOME="${HOME}"
[[ -n "${SUDO_USER:-}" ]] && STATE_HOME=$(getent passwd "$SUDO_USER" | cut -d: -f6)
STATE_FILE="${STATE_HOME}/.macswap_original"

IFACE=""
TARGET_MAC=""
SHOW=0
RESTORE=0

usage() {
    sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
}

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

# ---------- self-elevate ----------
if [[ $EUID -ne 0 ]]; then
    echo "[i] solicitando privilégios de root via sudo..."
    exec sudo -E bash "$0" "$@"
fi

# ---------- checagem mínima de dependências ----------
need() { command -v "$1" >/dev/null 2>&1; }
if ! need ip; then
    echo "[!] comando 'ip' (iproute2) não encontrado. Instalando..."
    if   need apt-get; then apt-get update -qq && apt-get install -y -qq iproute2
    elif need dnf;     then dnf install -y -q iproute
    elif need yum;     then yum install -y -q iproute
    elif need pacman;  then pacman -Sy --noconfirm iproute2
    elif need zypper;  then zypper -n install iproute2
    elif need apk;     then apk add --no-cache iproute2
    else echo "[!] instale 'iproute2' manualmente." >&2; exit 1
    fi
fi

# ---------- helpers ----------
detect_iface() {
    local n
    for d in /sys/class/net/*; do
        n=$(basename "$d")
        [[ "$n" == "lo" ]] && continue
        if [[ -d "$d/wireless" ]] || [[ "$n" == wl* ]] || [[ "$n" == wlp* ]]; then
            echo "$n"; return 0
        fi
    done
    return 1
}

random_mac() {
    # locally-administered + unicast: 1º octeto com bit 1 = 1 e bit 0 = 0
    printf '%02X:%02X:%02X:%02X:%02X:%02X\n' \
        $(( ( ($RANDOM & 0xFC) | 0x02 ) & 0xFF )) \
        $(( $RANDOM & 0xFF )) \
        $(( $RANDOM & 0xFF )) \
        $(( $RANDOM & 0xFF )) \
        $(( $RANDOM & 0xFF )) \
        $(( $RANDOM & 0xFF ))
}

get_mac() {
    cat "/sys/class/net/$1/address" | tr '[:lower:]' '[:upper:]'
}

normalize_mac() {
    local clean upper
    clean=$(echo "$1" | tr -d ':-' | tr '[:lower:]' '[:upper:]')
    if [[ ${#clean} -ne 12 ]]; then return 1; fi
    upper=$(echo "$clean" | sed 's/\(..\)/\1:/g; s/:$//')
    echo "$upper"
}

# ---------- detecta interface ----------
if [[ -z "$IFACE" ]]; then
    IFACE=$(detect_iface) || { echo "[!] nenhuma Wi-Fi detectada. Use -i nome." >&2; exit 1; }
fi
if [[ ! -d "/sys/class/net/$IFACE" ]]; then
    echo "[!] interface inexistente: $IFACE" >&2; exit 1
fi

CURRENT=$(get_mac "$IFACE")
echo "[i] interface: $IFACE"
echo "[i] MAC atual: $CURRENT"
[[ "$SHOW" == "1" ]] && exit 0

# ---------- decide MAC alvo ----------
if [[ "$RESTORE" == "1" ]]; then
    [[ -f "$STATE_FILE" ]] || { echo "[!] não há MAC original salvo." >&2; exit 1; }
    TARGET_MAC=$(grep "^$IFACE=" "$STATE_FILE" | tail -1 | cut -d= -f2)
    [[ -z "$TARGET_MAC" ]] && { echo "[!] $IFACE não está no estado salvo." >&2; exit 1; }
elif [[ -n "$TARGET_MAC" ]]; then
    TARGET_MAC=$(normalize_mac "$TARGET_MAC") || { echo "[!] MAC inválido." >&2; exit 1; }
else
    TARGET_MAC=$(random_mac)
fi

# ---------- salva original ----------
mkdir -p "$(dirname "$STATE_FILE")"
touch "$STATE_FILE"
if ! grep -q "^$IFACE=" "$STATE_FILE"; then
    echo "$IFACE=$CURRENT" >> "$STATE_FILE"
fi

if [[ "${TARGET_MAC^^}" == "${CURRENT^^}" ]]; then
    echo "[i] MAC alvo igual ao atual — nada a fazer."
    exit 0
fi

# ---------- aplica ----------
echo "[+] aplicando: $TARGET_MAC"
ip link set dev "$IFACE" down
ip link set dev "$IFACE" address "$TARGET_MAC"
ip link set dev "$IFACE" up

if need nmcli; then
    nmcli device disconnect "$IFACE" >/dev/null 2>&1 || true
    sleep 1
    nmcli device connect "$IFACE" >/dev/null 2>&1 || true
fi

sleep 2
NEW=$(get_mac "$IFACE")
echo "[=] MAC agora: $NEW"
if [[ "${NEW^^}" != "${TARGET_MAC^^}" ]]; then
    echo "[!] driver rejeitou o MAC pedido. Tente outro valor." >&2
    exit 1
fi
echo "[OK] reconecte ao Wi-Fi e refaça o portal."
