#!/usr/bin/env bash
# =============================================================================
#  enoiko-installer – Copyright (c) 2026 roswitina
#  Lizenz / License: MIT (vollständiger Text am Ende dieses Kopfes / full text below)
#
#  KEINE GEWÄHRLEISTUNG: Die Nutzung erfolgt auf eigene Gefahr. Es wird keinerlei
#  Gewährleistung oder Haftung übernommen, insbesondere nicht für Datenverlust,
#  Ausfälle oder Schäden an Systemen. Vor dem Einsatz Backups anlegen.
#  NO WARRANTY: Use at your own risk. No warranty or liability of any kind is
#  provided, in particular not for data loss, downtime or damage to systems.
#  Make backups before use.
#
#  Dieses Script ist kein offizieller Bestandteil des Enoiko-Projekts.
#  This script is not an official part of the Enoiko project.
# =============================================================================
#
#  Enoiko Installer / Updater / Uninstaller
#  https://github.com/Enoiko/enoiko
#
#  Installiert das fertige Release-Binary von GitHub auf Linux
#  (LXC, VM, Bare-Metal). Unterstützt systemd, OpenRC und "kein Init".
#
#  Ein-Zeilen-Installation (Menü):
#    bash <(curl -fsSL https://raw.githubusercontent.com/roswitina/enoiko-installer/main/enoiko-installer.sh)
#
#  Aufruf:
#    sudo ./enoiko-installer.sh install   [--version vX.Y.Z] [--unattended] [--answers datei]
#    sudo ./enoiko-installer.sh update    [--version vX.Y.Z]
#    sudo ./enoiko-installer.sh reconfigure
#    sudo ./enoiko-installer.sh backup    [--with-data]
#    sudo ./enoiko-installer.sh restore   [<backup-datei>]
#    sudo ./enoiko-installer.sh status
#    sudo ./enoiko-installer.sh proxy | collabora | backup-schedule | notify | update-check
#    sudo ./enoiko-installer.sh uninstall
#    sudo ./enoiko-installer.sh           (ohne Befehl: interaktives Menü)
#    sudo ./enoiko-installer.sh --help    (alle Befehle)
#
#  Sprache / Language:  --lang de|en   oder   ENOIKO_LANG=de|en
#
#  Layout:
#    /etc/enoiko/.env              Konfiguration (wird vom Server gelesen)
#    /etc/enoiko/install.conf      Installer-Status (Version, DB, Pfade)
#    /etc/enoiko/start.sh          Startscript (start|stop|restart|status|logs)
#    /etc/enoiko/backups/          Backups (Config + DB, optional Daten)
#    /opt/enoiko/<version>/        Release-Dateien, /opt/enoiko/current -> aktiv
#    /usr/local/bin/enoiko         Symlink auf das aktive Binary
#    /var/lib/enoiko/              Daten (storage, themes, tmp)
#    /var/log/enoiko/              Logs (ohne systemd, sowie cron-Aufgaben)
#    /usr/local/sbin/enoiko-installer   Kopie dieses Scripts (für Zeitpläne und Menü)
#
# -----------------------------------------------------------------------------
#  MIT License
#
#  Copyright (c) 2026 roswitina
#
#  Permission is hereby granted, free of charge, to any person obtaining a copy
#  of this software and associated documentation files (the "Software"), to deal
#  in the Software without restriction, including without limitation the rights
#  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
#  copies of the Software, and to permit persons to whom the Software is
#  furnished to do so, subject to the following conditions:
#
#  The above copyright notice and this permission notice shall be included in all
#  copies or substantial portions of the Software.
#
#  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
#  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
#  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
#  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
#  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
#  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
#  SOFTWARE.
# =============================================================================
set -Eeuo pipefail

# -----------------------------------------------------------------------------
# Konstanten
# -----------------------------------------------------------------------------
SCRIPT_VERSION="1.2.2"
GH_REPO="Enoiko/enoiko"
GH_API="https://api.github.com/repos/${GH_REPO}"
GH_DL="https://github.com/${GH_REPO}/releases/download"

CONF_DIR="/etc/enoiko"
ENV_FILE="${CONF_DIR}/.env"
STATE_FILE="${CONF_DIR}/install.conf"
BACKUP_DIR="${CONF_DIR}/backups"
START_SCRIPT="${CONF_DIR}/start.sh"
OPT_DIR="/opt/enoiko"
BIN_LINK="/usr/local/bin/enoiko"
DEFAULT_DATA_DIR="/var/lib/enoiko"
LOG_DIR="/var/log/enoiko"
RUN_DIR="/run/enoiko"
SVC_USER="enoiko"
SVC_NAME="enoiko"
SYSTEMD_UNIT="/etc/systemd/system/${SVC_NAME}.service"
OPENRC_INIT="/etc/init.d/${SVC_NAME}"
BACKUP_KEEP="${BACKUP_KEEP:-10}"   # Anzahl Backups, die behalten werden
SELF_INSTALL="/usr/local/sbin/enoiko-installer"
# Herkunft des Installers für Ein-Zeilen-Installation und self-update (anpassbar)
SELF_URL="${ENOIKO_INSTALLER_URL:-https://raw.githubusercontent.com/roswitina/enoiko-installer/main/enoiko-installer.sh}"
NOTIFY_CONF="${CONF_DIR}/notify.conf"
UPDATE_CONF="${CONF_DIR}/update.conf"
BACKUP_CONF="${CONF_DIR}/backup.conf"
COLLABORA_CONF="${CONF_DIR}/collabora.conf"

# Laufzeit-Status (werden durch install.conf überschrieben)
PROXY_TYPE="none"; PROXY_DOMAIN=""; OFFICE_DOMAIN=""; COLLABORA="no"
UNATTENDED="no"; SCHEDULED="no"; ANSWERS_FILE=""; IN_MENU="no"; VIRT=""

# -----------------------------------------------------------------------------
# Ausgabe-Helfer
# -----------------------------------------------------------------------------
if [[ -t 1 ]]; then
  C_R=$'\e[31m'; C_G=$'\e[32m'; C_Y=$'\e[33m'; C_B=$'\e[34m'; C_BOLD=$'\e[1m'; C_0=$'\e[0m'
else
  C_R=""; C_G=""; C_Y=""; C_B=""; C_BOLD=""; C_0=""
fi
info()  { printf '%s[i]%s %s\n' "$C_B" "$C_0" "$*"; }
ok()    { printf '%s[✓]%s %s\n' "$C_G" "$C_0" "$*"; }
warn()  { printf '%s[!]%s %s\n' "$C_Y" "$C_0" "$*" >&2; }
die()   { printf '%s[✗]%s %s\n' "$C_R" "$C_0" "$*" >&2; exit 1; }
head1() { printf '\n%s== %s ==%s\n' "$C_BOLD" "$*" "$C_0"; }

# -----------------------------------------------------------------------------
# Sprache / Language
#   Reihenfolge: --lang  >  ENOIKO_LANG  >  gespeichert (install.conf)  >  Abfrage  >  $LANG
# -----------------------------------------------------------------------------
LANG_FORCED=""
UI_LANG=""
# t "Deutsch" "English"
t() { if [[ "$UI_LANG" == "en" ]]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }
lang_from_locale() { case "${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}" in de*|*_AT*|*_DE*|*_CH*) echo de ;; *) echo en ;; esac; }
normalize_lang() { case "${1,,}" in de|deu|german|deutsch) echo de ;; en|eng|english|englisch) echo en ;; *) echo "" ;; esac; }

# shellcheck disable=SC2016
ERR_HANDLER='die "$(t "Abbruch in Zeile" "Aborted at line") $LINENO ($(t Befehl command): $BASH_COMMAND)"'
# shellcheck disable=SC2064
trap "$ERR_HANDLER" ERR

TMP_DIR=""
cleanup() {
  if [[ -n "$TMP_DIR" && -d "$TMP_DIR" ]]; then rm -rf "$TMP_DIR"; fi
  if [[ "${LOCK_HELD:-no}" == "yes" && "$(cat "${LOCK_FILE:-/nonexistent}" 2>/dev/null || true)" == "$$" ]]; then rm -f "$LOCK_FILE"; fi
}
trap cleanup EXIT

# Eingaben auch bei "curl ... | bash" vom Terminal lesen
if [[ -r /dev/tty ]] && { : </dev/tty; } 2>/dev/null; then IN=/dev/tty; else IN=/dev/stdin; fi

# ask VAR "Frage" "Default"
ask() {
  local __var="$1" __q="$2" __def="${3:-}" __ans
  if [[ "$UNATTENDED" == "yes" ]]; then
    printf '%s: %s\n' "$__q" "${__def:--}"; printf -v "$__var" '%s' "$__def"; return 0
  fi
  if [[ -n "$__def" ]]; then printf '%s [%s]: ' "$__q" "$__def"; else printf '%s: ' "$__q"; fi
  IFS= read -r __ans <"$IN" || true
  [[ -z "$__ans" ]] && __ans="$__def"
  [[ "$__ans" == "-" ]] && __ans=""     # "-" = Wert leeren
  printf -v "$__var" '%s' "$__ans"
}
# ask_secret VAR "Frage" "Default (wird nicht angezeigt)"
ask_secret() {
  local __var="$1" __q="$2" __def="${3:-}" __ans
  if [[ "$UNATTENDED" == "yes" ]]; then
    printf '%s: %s\n' "$__q" "$([[ -n "$__def" ]] && echo '********' || echo '-')"; printf -v "$__var" '%s' "$__def"; return 0
  fi
  if [[ -n "$__def" ]]; then printf '%s [%s]: ' "$__q" "$(t "Enter = generiert/beibehalten" "Enter = generated/keep")"; else printf '%s: ' "$__q"; fi
  IFS= read -rs __ans <"$IN" || true; echo
  [[ -z "$__ans" ]] && __ans="$__def"
  [[ "$__ans" == "-" ]] && __ans=""
  printf -v "$__var" '%s' "$__ans"
}
# confirm "Frage" [y|n]  -> 0 = ja
confirm() {
  local q="$1" def="${2:-n}" ans hint
  if [[ "$UNATTENDED" == "yes" ]]; then
    printf '%s %s\n' "$q" "$([[ "$def" == y ]] && t "→ ja" "→ yes" || t "→ nein" "→ no")"
    [[ "$def" == "y" ]]; return
  fi
  if [[ "$UI_LANG" == "en" ]]; then hint="[y/N]"; [[ "$def" == "y" ]] && hint="[Y/n]"
  else hint="[j/N]"; [[ "$def" == "y" ]] && hint="[J/n]"; fi
  printf '%s %s: ' "$q" "$hint"
  IFS= read -r ans <"$IN" || true
  ans="${ans:-$def}"
  [[ "$ans" =~ ^([jJyY]|ja|Ja|yes|Yes)$ ]]
}

# Sprache interaktiv wählen (nur wenn nicht schon festgelegt)
choose_language() {
  [[ -n "$UI_LANG" ]] && return 0
  if [[ "$UNATTENDED" == "yes" ]]; then UI_LANG="$(lang_from_locale)"; return 0; fi
  local def; def="$(lang_from_locale)"
  local defn=1; [[ "$def" == "en" ]] && defn=2
  printf '\n%sSprache / Language%s\n' "$C_BOLD" "$C_0"
  echo "  1) Deutsch"
  echo "  2) English"
  local a; printf '%s [%s]: ' "Auswahl / Choice" "$defn"
  IFS= read -r a <"$IN" || true
  case "${a:-$defn}" in 2|en|EN|e) UI_LANG=en ;; *) UI_LANG=de ;; esac
}

rand_hex() { od -An -tx1 -N"${1:-24}" /dev/urandom | tr -d ' \n'; }

# -----------------------------------------------------------------------------
# System-Erkennung
# -----------------------------------------------------------------------------
require_root() { [[ $EUID -eq 0 ]] || die "$(t "Bitte als root ausführen (z. B. mit sudo)." "Please run as root (e.g. with sudo).")"; }

detect_pkg_mgr() {
  if   command -v apt-get >/dev/null 2>&1; then PKG=apt
  elif command -v dnf     >/dev/null 2>&1; then PKG=dnf
  elif command -v yum     >/dev/null 2>&1; then PKG=yum
  elif command -v apk     >/dev/null 2>&1; then PKG=apk
  elif command -v pacman  >/dev/null 2>&1; then PKG=pacman
  elif command -v zypper  >/dev/null 2>&1; then PKG=zypper
  else PKG=none; fi
}

pkg_install() {
  [[ $# -eq 0 ]] && return 0
  info "$(t "Installiere Pakete" "Installing packages"): $*"
  case "$PKG" in
    apt)    DEBIAN_FRONTEND=noninteractive apt-get update -qq
            DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$@" ;;
    dnf)    dnf install -y -q "$@" ;;
    yum)    yum install -y -q "$@" ;;
    apk)    apk add --no-cache -q "$@" ;;
    pacman) pacman -Sy --noconfirm --needed "$@" ;;
    zypper) zypper -n -q install "$@" ;;
    *)      die "$(t "Kein unterstützter Paketmanager gefunden. Bitte manuell installieren" "No supported package manager found. Please install manually"): $*" ;;
  esac
}

detect_init() {
  if [[ -d /run/systemd/system ]] && command -v systemctl >/dev/null 2>&1; then INIT=systemd
  elif command -v rc-service >/dev/null 2>&1 && command -v openrc-run >/dev/null 2>&1; then INIT=openrc
  else INIT=none; fi
}

detect_arch() {
  case "$(uname -m)" in
    x86_64|amd64)  TRIPLE="x86_64-unknown-linux-musl" ;;
    aarch64|arm64) TRIPLE="aarch64-unknown-linux-musl" ;;
    armv6l|armv7l|armhf|armel|arm)
       die "$(t "32-Bit-ARM-System erkannt ($(uname -m)). Enoiko gibt es nur für 64 Bit – bitte ein 64-Bit-Image verwenden (DietPi: ARMv8-Image, Raspberry Pi OS: 64-bit)." \
                "32-bit ARM system detected ($(uname -m)). Enoiko is only available for 64-bit – please use a 64-bit image (DietPi: ARMv8 image, Raspberry Pi OS: 64-bit).")" ;;
    i?86) die "$(t "32-Bit-x86-System erkannt. Enoiko gibt es nur für 64 Bit (x86_64)." "32-bit x86 system detected. Enoiko is only available for 64-bit (x86_64).")" ;;
    *) die "$(t "Architektur nicht unterstützt (nur x86_64 / aarch64)" "Architecture not supported (x86_64 / aarch64 only)"): $(uname -m)" ;;
  esac
}

detect_virt() {
  VIRT="$(t unbekannt unknown)"
  if command -v systemd-detect-virt >/dev/null 2>&1; then VIRT="$(systemd-detect-virt 2>/dev/null || echo none)"
  elif grep -qa 'container=lxc' /proc/1/environ 2>/dev/null; then VIRT="lxc"
  elif [[ -f /.dockerenv ]]; then VIRT="docker"; fi
  if [[ "$VIRT" == "none" ]]; then VIRT="$(t "nativ/bare-metal" "native/bare-metal")"; fi
}

is_dietpi() { [[ -f /boot/dietpi/.version || -d /boot/dietpi ]]; }
DIETPI_USERDATA="/mnt/dietpi_userdata"

# Warnung bei wenig Arbeitsspeicher (Richtwerte aus der Enoiko-Anleitung)
check_memory() {
  local kb mb
  kb="$(awk '/^MemTotal:/{print $2}' /proc/meminfo 2>/dev/null || echo 0)"
  mb=$(( kb / 1024 ))
  if (( mb > 0 && mb < 900 )); then
    warn "$(t "Nur ${mb} MB Arbeitsspeicher – unter 1 GB wird Enoiko nicht empfohlen." "Only ${mb} MB of RAM – below 1 GB Enoiko is not recommended.")"
  elif (( mb > 0 && mb < 1800 )); then
    warn "$(t "${mb} MB Arbeitsspeicher – reicht für wenige Benutzer; Gesichtserkennung und Collabora besser nicht aktivieren." \
              "${mb} MB of RAM – enough for a few users; better not enable face recognition or Collabora.")"
  fi
}

# Freien Platz im Datenverzeichnis prüfen
check_disk() {
  local dir="$1" probe avail
  probe="$dir"; while [[ ! -d "$probe" && "$probe" != "/" ]]; do probe="$(dirname "$probe")"; done
  avail="$(df -Pm "$probe" 2>/dev/null | awk 'NR==2{print $4}')"
  if [[ "$avail" =~ ^[0-9]+$ ]] && (( avail < 2048 )); then
    warn "$(t "Nur ${avail} MB frei unter ${probe} – für Benutzerdaten ist das sehr wenig." "Only ${avail} MB free under ${probe} – that is very little for user data.")"
  fi
}

ensure_base_tools() {
  local need=()
  command -v curl      >/dev/null 2>&1 || need+=(curl)
  command -v tar       >/dev/null 2>&1 || need+=(tar)
  command -v gzip      >/dev/null 2>&1 || need+=(gzip)
  command -v sha256sum >/dev/null 2>&1 || need+=(coreutils)
  [[ -e /etc/ssl/certs/ca-certificates.crt || -e /etc/pki/tls/certs/ca-bundle.crt ]] || need+=(ca-certificates)
  [[ -d /usr/share/zoneinfo ]] || need+=(tzdata)
  pkg_install "${need[@]}"
}

# -----------------------------------------------------------------------------
# Status-Datei
# -----------------------------------------------------------------------------
load_state() {
  [[ -f "$STATE_FILE" ]] || return 1
  # shellcheck disable=SC1090
  source "$STATE_FILE"
  if [[ -n "$LANG_FORCED" ]]; then UI_LANG="$LANG_FORCED"; fi
  return 0
}
save_state() {
  umask 077
  cat >"$STATE_FILE" <<EOF
# Managed by enoiko-installer.sh – do not edit / nicht manuell ändern
INSTALLED_VERSION="${INSTALLED_VERSION}"
DATA_DIR="${DATA_DIR}"
DB_MODE="${DB_MODE}"
DB_HOST="${DB_HOST}"
DB_PORT="${DB_PORT}"
DB_NAME="${DB_NAME}"
DB_USER="${DB_USER}"
INIT="${INIT}"
TRIPLE="${TRIPLE}"
UI_LANG="${UI_LANG}"
PROXY_TYPE="${PROXY_TYPE:-none}"
PROXY_DOMAIN="${PROXY_DOMAIN:-}"
COLLABORA="${COLLABORA:-no}"
OFFICE_DOMAIN="${OFFICE_DOMAIN:-}"
INSTALLED_AT="${INSTALLED_AT:-$(date -Is)}"
UPDATED_AT="$(date -Is)"
EOF
  chmod 600 "$STATE_FILE"
}
is_installed() { [[ -f "$STATE_FILE" && -x "$BIN_LINK" ]]; }

# -----------------------------------------------------------------------------
# .env bearbeiten
# -----------------------------------------------------------------------------
# Wert für .env quoten (dotenvy: '...' = wörtlich)
env_quote() {
  local v="$1"
  if [[ "$v" =~ ^[A-Za-z0-9_./:@,+=%-]*$ ]]; then printf '%s' "$v"
  elif [[ "$v" != *"'"* ]]; then printf "'%s'" "$v"
  else v="${v//\\/\\\\}"; v="${v//\"/\\\"}"; v="${v//\$/\\\$}"; printf '"%s"' "$v"; fi
}

# set_env KEY VALUE  -> ersetzt aktive Zeile, sonst erste auskommentierte, sonst anhängen
set_env() {
  local key="$1" val
  val="$(env_quote "$2")"
  KEY="$key" VAL="$val" awk '
    BEGIN { k=ENVIRON["KEY"]; v=ENVIRON["VAL"]; done=0 }
    { lines[NR]=$0 }
    END {
      act=0; com=0
      for (i=1;i<=NR;i++) {
        if (!act && lines[i] ~ "^[[:space:]]*" k "=") act=i
        if (!com && lines[i] ~ "^[[:space:]]*#[[:space:]]*" k "=") com=i
      }
      t = act ? act : com
      for (i=1;i<=NR;i++) print (i==t ? k "=" v : lines[i])
      if (!t) print k "=" v
    }' "$ENV_FILE" >"${ENV_FILE}.tmp"
  cat "${ENV_FILE}.tmp" >"$ENV_FILE" && rm -f "${ENV_FILE}.tmp"
}
# unset_env KEY -> aktive Zeile auskommentieren
unset_env() {
  local key="$1"
  KEY="$key" awk '{ if ($0 ~ "^[[:space:]]*" ENVIRON["KEY"] "=") print "#" $0; else print }' \
    "$ENV_FILE" >"${ENV_FILE}.tmp"
  cat "${ENV_FILE}.tmp" >"$ENV_FILE" && rm -f "${ENV_FILE}.tmp"
}
# get_env KEY -> aktueller (ungequoteter) Wert
get_env() {
  [[ -f "$ENV_FILE" ]] || return 0
  local line
  line="$(grep -E "^[[:space:]]*$1=" "$ENV_FILE" | tail -n1 || true)"
  line="${line#*=}"
  line="${line#\'}"; line="${line%\'}"; line="${line#\"}"; line="${line%\"}"
  printf '%s' "$line"
}

# -----------------------------------------------------------------------------
# GitHub-Release
# -----------------------------------------------------------------------------
parse_tag() { sed -nE 's/.*"tag_name"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' | sed -n 1p; }

# Neueste Version: erst GitHub-API, bei Fehler/Rate-Limit über die Weiterleitung von /releases/latest
latest_tag() {
  local json="" url tag=""
  json="$(curl -fsSL --max-time 15 -H 'Accept: application/vnd.github+json' "${GH_API}/releases/latest" 2>/dev/null || true)"
  tag="$(parse_tag <<<"$json")"
  if [[ -z "$tag" ]]; then
    url="$(curl -fsSL --max-time 15 -o /dev/null -w '%{url_effective}' "https://github.com/${GH_REPO}/releases/latest" 2>/dev/null || true)"
    [[ "$url" == */releases/tag/* ]] && tag="${url##*/}"
  fi
  printf '%s' "$tag"
}

resolve_version() {
  if [[ -n "${WANT_VERSION:-}" ]]; then
    TAG="$WANT_VERSION"; [[ "$TAG" == v* ]] || TAG="v$TAG"
  else
    info "$(t "Ermittle neuestes Release von GitHub ..." "Looking up latest release on GitHub ...")"
    TAG="$(latest_tag)"
    [[ -n "$TAG" ]] || die "$(t "Konnte die neueste Version nicht ermitteln." "Could not determine the latest version.")"
  fi
  VERSION="${TAG#v}"
  ASSET="enoiko-${VERSION}-${TRIPLE}.tar.gz"
}

download_release() {
  TMP_DIR="$(mktemp -d)"
  info "$(t Lade Downloading) ${ASSET} (${TAG}) ..."
  curl -fL --progress-bar -o "${TMP_DIR}/${ASSET}" "${GH_DL}/${TAG}/${ASSET}" \
    || die "$(t "Download fehlgeschlagen" "Download failed"): ${GH_DL}/${TAG}/${ASSET}"
  curl -fsSL -o "${TMP_DIR}/SHA256SUMS" "${GH_DL}/${TAG}/SHA256SUMS" \
    || die "$(t "SHA256SUMS konnte nicht geladen werden." "Could not download SHA256SUMS.")"
  ( cd "$TMP_DIR" && grep " ${ASSET}\$" SHA256SUMS | sha256sum -c --status - ) \
    || die "$(t "Prüfsumme stimmt nicht – Download beschädigt oder manipuliert." "Checksum mismatch – download corrupted or tampered with.")"
  ok "$(t "Prüfsumme verifiziert." "Checksum verified.")"
  tar -xzf "${TMP_DIR}/${ASSET}" -C "$TMP_DIR"
  SRC_DIR="${TMP_DIR}/enoiko-${VERSION}-${TRIPLE}"
  [[ -x "${SRC_DIR}/enoiko" ]] || die "$(t "Binary im Archiv nicht gefunden." "Binary not found in archive.")"
}

install_release_files() {
  local dest="${OPT_DIR}/${VERSION}"
  mkdir -p "$OPT_DIR"
  rm -rf "$dest"
  cp -a "$SRC_DIR" "$dest"
  chown -R root:root "$dest"
  chmod 0755 "$dest/enoiko"
  ln -sfn "$dest" "${OPT_DIR}/current"
  ln -sfn "${OPT_DIR}/current/enoiko" "$BIN_LINK"
  # Themes nur kopieren, wenn noch nicht vorhanden (eigene Anpassungen bleiben erhalten)
  mkdir -p "${DATA_DIR}/themes"
  if [[ -d "$dest/resources/themes" ]]; then
    local t
    for t in "$dest"/resources/themes/*; do
      [[ -e "${DATA_DIR}/themes/$(basename "$t")" ]] || cp -a "$t" "${DATA_DIR}/themes/"
    done
  fi
  # Nur die letzten 2 Versionen behalten (für Rollback)
  local old
  # shellcheck disable=SC2012
  for old in $(ls -1dt "${OPT_DIR}"/[0-9]* 2>/dev/null | tail -n +3); do rm -rf "$old"; done
  ok "$(t "Enoiko ${VERSION} nach ${dest} installiert." "Enoiko ${VERSION} installed to ${dest}.")"
}

# -----------------------------------------------------------------------------
# Benutzer & Verzeichnisse
# -----------------------------------------------------------------------------
create_user_and_dirs() {
  if ! id "$SVC_USER" >/dev/null 2>&1; then
    if command -v useradd >/dev/null 2>&1; then
      useradd --system --home-dir "$DATA_DIR" --no-create-home --shell /usr/sbin/nologin "$SVC_USER" 2>/dev/null \
        || useradd -r -d "$DATA_DIR" -M -s /sbin/nologin "$SVC_USER"
    else  # BusyBox/Alpine
      addgroup -S "$SVC_USER" 2>/dev/null || true
      adduser -S -D -H -h "$DATA_DIR" -s /sbin/nologin -G "$SVC_USER" "$SVC_USER"
    fi
    ok "$(t "Systembenutzer '${SVC_USER}' angelegt." "System user '${SVC_USER}' created.")"
  fi
  mkdir -p "$CONF_DIR" "$BACKUP_DIR" "${DATA_DIR}/storage" "${DATA_DIR}/tmp" "${DATA_DIR}/themes" "$LOG_DIR"
  chown root:"$SVC_USER" "$CONF_DIR"; chmod 0750 "$CONF_DIR"
  chown root:root "$BACKUP_DIR";      chmod 0700 "$BACKUP_DIR"
  chown -R "$SVC_USER:$SVC_USER" "$DATA_DIR" "$LOG_DIR"
  chmod 0750 "$DATA_DIR"
}

# -----------------------------------------------------------------------------
# PostgreSQL
# -----------------------------------------------------------------------------
as_postgres() { ( cd / && su -s /bin/sh postgres -c "$*" ); }
psql_su()     { as_postgres "PGOPTIONS='-c client_min_messages=warning' psql -v ON_ERROR_STOP=1 -qAt $*"; }

pg_service_start() {
  case "$INIT" in
    systemd) systemctl enable --now postgresql >/dev/null 2>&1 \
               || systemctl enable --now "postgresql@$(ls /etc/postgresql 2>/dev/null | sort -V | tail -n1)-main" >/dev/null 2>&1 || true ;;
    openrc)  rc-update add postgresql default >/dev/null 2>&1 || true; rc-service postgresql start >/dev/null 2>&1 || true ;;
    none)    if command -v pg_ctlcluster >/dev/null 2>&1; then
               local v; v="$(ls /etc/postgresql | sort -V | tail -n1)"; pg_ctlcluster "$v" main start || true
             fi ;;
  esac
}

install_local_postgres() {
  if command -v psql >/dev/null 2>&1 && id postgres >/dev/null 2>&1; then
    info "$(t "PostgreSQL ist bereits installiert." "PostgreSQL is already installed.")"
  else
    case "$PKG" in
      apt)    pkg_install postgresql postgresql-contrib ;;
      dnf|yum) pkg_install postgresql-server postgresql-contrib
               [[ -f /var/lib/pgsql/data/PG_VERSION ]] || postgresql-setup --initdb ;;
      apk)    pkg_install postgresql postgresql-contrib
              ls /var/lib/postgresql/*/data/PG_VERSION >/dev/null 2>&1 || rc-service postgresql setup >/dev/null 2>&1 || true ;;
      pacman) pkg_install postgresql
              [[ -f /var/lib/postgres/data/PG_VERSION ]] || as_postgres "initdb -D /var/lib/postgres/data" ;;
      zypper) pkg_install postgresql-server postgresql-contrib ;;
      *) die "$(t "PostgreSQL kann hier nicht automatisch installiert werden." "PostgreSQL cannot be installed automatically on this system.")" ;;
    esac
  fi
  pg_service_start
  local i
  for i in $(seq 1 20); do psql_su "-c 'select 1'" >/dev/null 2>&1 && break; sleep 1; done
  psql_su "-c 'select 1'" >/dev/null 2>&1 || die "$(t "PostgreSQL läuft nicht. Bitte prüfen und erneut starten." "PostgreSQL is not running. Please check and run again.")"
  local ver; ver="$(psql_su "-c 'show server_version_num'")"
  (( ver >= 130000 )) || die "$(t "PostgreSQL ${ver} ist zu alt – mindestens Version 13 nötig." "PostgreSQL ${ver} is too old – version 13 or newer required.")"
  ok "$(t "PostgreSQL läuft" "PostgreSQL is running") ($(psql_su "-c 'show server_version'"))."
}

setup_local_db() {
  [[ "$DB_NAME" =~ ^[A-Za-z_][A-Za-z0-9_]*$ && "$DB_USER" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] \
    || die "$(t "DB-Name und -Benutzer dürfen nur Buchstaben, Ziffern und _ enthalten." "DB name and user may only contain letters, digits and _.")"
  info "$(t "Lege Datenbank '${DB_NAME}' und Rolle '${DB_USER}' an ..." "Creating database '${DB_NAME}' and role '${DB_USER}' ...")"
  DB_PORT="$(psql_su "-c 'show port'")"
  local pw_sql="${DB_PASS//\'/\'\'}"
  # SQL über stdin – so kann das Passwort beliebige Zeichen enthalten
  as_postgres "psql -v ON_ERROR_STOP=1 -qAt" >/dev/null <<SQL
DO \$\$BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = '${DB_USER}') THEN
    ALTER ROLE "${DB_USER}" WITH LOGIN PASSWORD '${pw_sql}';
  ELSE
    CREATE ROLE "${DB_USER}" WITH LOGIN PASSWORD '${pw_sql}';
  END IF;
END\$\$;
SQL
  if [[ "$(psql_su "-c \"select 1 from pg_database where datname='${DB_NAME}'\"")" != "1" ]]; then
    psql_su "-c 'create database \"${DB_NAME}\" owner \"${DB_USER}\" encoding '\\''UTF8'\\'' template template0'"
  fi
  psql_su "-d '${DB_NAME}' -c 'create extension if not exists pg_trgm' -c 'create extension if not exists ltree'"

  # Passwort-Login über localhost erlauben (RHEL & Co. nutzen sonst "ident")
  local hba; hba="$(psql_su "-c 'show hba_file'")"
  if [[ -f "$hba" ]] && ! grep -q "# enoiko-installer" "$hba"; then
    local tmp; tmp="$(mktemp)"
    {
      echo "# enoiko-installer BEGIN"
      echo "host    ${DB_NAME}    ${DB_USER}    127.0.0.1/32    md5"
      echo "host    ${DB_NAME}    ${DB_USER}    ::1/128         md5"
      echo "# enoiko-installer END"
      cat "$hba"
    } >"$tmp"
    cat "$tmp" >"$hba"; rm -f "$tmp"
    psql_su "-c 'select pg_reload_conf()'" >/dev/null
  fi
  ok "$(t "Datenbank bereit (Extensions pg_trgm, ltree aktiv)." "Database ready (extensions pg_trgm, ltree enabled).")"
}

test_db_connection() {
  command -v psql >/dev/null 2>&1 || { warn "$(t "psql nicht vorhanden – Verbindungstest übersprungen." "psql not available – connection test skipped.")"; return 0; }
  if PGPASSWORD="$DB_PASS" PGCONNECT_TIMEOUT=5 psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" -qAtc 'select 1' >/dev/null 2>&1; then
    ok "$(t "Datenbankverbindung erfolgreich getestet." "Database connection tested successfully.")"
  else
    warn "$(t "Verbindung fehlgeschlagen" "Connection failed"): ${DB_USER}@${DB_HOST}:${DB_PORT}/${DB_NAME}"
    [[ "$DB_MODE" == "external" ]] && warn "$(t "Bitte sicherstellen, dass pg_trgm und ltree in der DB verfügbar sind." "Make sure pg_trgm and ltree are available in the database.")"
    confirm "$(t "Trotzdem fortfahren?" "Continue anyway?")" n || die "$(t Abgebrochen. Aborted.)"
  fi
}

urlencode() {
  local s="$1" out="" c i
  for (( i=0; i<${#s}; i++ )); do
    c="${s:i:1}"
    case "$c" in [A-Za-z0-9._~-]) out+="$c" ;; *) out+="$(printf '%%%02X' "'$c")" ;; esac
  done
  printf '%s' "$out"
}

# -----------------------------------------------------------------------------
# Interaktive Konfiguration (.env)
# -----------------------------------------------------------------------------
configure_interactive() {
  local first_run="$1"   # yes|no
  # Vorgabewerte: aktuelle .env  >  ENOIKO_*-Variable/Antwortdatei  >  Standard

  head1 "Server"
  local cur_port cur_host cur_url
  cur_port="$(get_env OXICLOUD_SERVER_PORT)"; cur_host="$(get_env OXICLOUD_SERVER_HOST)"; cur_url="$(get_env OXICLOUD_BASE_URL)"
  local ip; ip="$(primary_ip)"
  ask C_PORT "Port" "${cur_port:-$(envd ENOIKO_PORT 8086)}"
  [[ "$C_PORT" =~ ^[0-9]+$ ]] && (( C_PORT > 0 && C_PORT < 65536 )) || die "$(t "Ungültiger Port" "Invalid port"): $C_PORT"
  echo "  $(t "Bind-Adresse: 0.0.0.0 = von außen erreichbar, 127.0.0.1 = nur lokal (hinter Reverse-Proxy)" \
               "Bind address: 0.0.0.0 = reachable from outside, 127.0.0.1 = local only (behind a reverse proxy)")"
  ask C_HOST "$(t Bind-Adresse "Bind address")" "${cur_host:-$(envd ENOIKO_HOST 0.0.0.0)}"
  echo "  $(t "Öffentliche URL, unter der Enoiko aufgerufen wird (wichtig für Login & Freigabelinks)." \
               "Public URL used to reach Enoiko (important for login & share links).")"
  echo "  $(t "Mit Reverse-Proxy wird sie später automatisch auf https://<domain> gesetzt." \
               "With a reverse proxy it is set to https://<domain> automatically later.")"
  ask C_URL "$(t "Öffentliche Base-URL" "Public base URL")" "${cur_url:-$(envd ENOIKO_BASE_URL "http://${ip}:${C_PORT}")}"
  C_URL="${C_URL%/}"

  head1 "$(t Speicher Storage)"
  if [[ "$first_run" == "yes" ]]; then
    ask DATA_DIR "$(t Datenverzeichnis "Data directory")" "$(envd ENOIKO_DATA_DIR "${DATA_DIR:-$DEFAULT_DATA_DIR}")"
    [[ "$DATA_DIR" == /* ]] || die "$(t "Datenverzeichnis muss ein absoluter Pfad sein." "Data directory must be an absolute path.")"
  fi
  local cur_quota qdef; cur_quota="$(get_env OXICLOUD_DEFAULT_USER_QUOTA_BYTES)"
  if [[ -n "$cur_quota" ]]; then qdef=$(( cur_quota / 1073741824 )); else qdef="$(envd ENOIKO_QUOTA_GB 0)"; fi
  ask C_QUOTA_GB "$(t "Standard-Kontingent pro Benutzer in GB (0 = Standard 10 GB)" "Default quota per user in GB (0 = default 10 GB)")" "$qdef"

  head1 "$(t "Datenbank (PostgreSQL)" "Database (PostgreSQL)")"
  if [[ "$first_run" == "yes" ]]; then
    echo "  1) $(t "Lokales PostgreSQL auf diesem System installieren/verwenden (empfohlen)" "Install/use local PostgreSQL on this system (recommended)")"
    echo "  2) $(t "Externe PostgreSQL-Datenbank (13+, mit pg_trgm und ltree)" "External PostgreSQL database (13+, with pg_trgm and ltree)")"
    local mode; ask mode "$(t Auswahl Choice)" "$([[ "$(envd ENOIKO_DB_MODE local)" == "external" ]] && echo 2 || echo 1)"
    if [[ "$mode" == "2" ]]; then
      DB_MODE="external"
      ask DB_HOST "DB-Host" "$(envd ENOIKO_DB_HOST "")"
      [[ -n "$DB_HOST" ]] || die "$(t "DB-Host darf nicht leer sein." "DB host must not be empty.")"
      ask DB_PORT "DB-Port" "$(envd ENOIKO_DB_PORT 5432)"
      ask DB_NAME "$(t DB-Name "DB name")" "$(envd ENOIKO_DB_NAME enoiko)"
      ask DB_USER "$(t DB-Benutzer "DB user")" "$(envd ENOIKO_DB_USER enoiko)"
      ask_secret DB_PASS "$(t DB-Passwort "DB password")" "$(envd ENOIKO_DB_PASS "")"
      [[ -n "$DB_PASS" ]] || die "$(t "Passwort darf nicht leer sein." "Password must not be empty.")"
    else
      DB_MODE="local"; DB_HOST="127.0.0.1"; DB_PORT="5432"
      ask DB_NAME "$(t DB-Name "DB name")" "$(envd ENOIKO_DB_NAME enoiko)"
      ask DB_USER "$(t DB-Benutzer "DB user")" "$(envd ENOIKO_DB_USER enoiko)"
      local gen; gen="$(rand_hex 24)"
      ask_secret DB_PASS "$(t DB-Passwort "DB password")" "$(envd ENOIKO_DB_PASS "$gen")"
    fi
  else
    if confirm "$(t "Datenbank-Zugangsdaten ändern?" "Change database credentials?")" n; then
      ask DB_HOST "DB-Host" "$DB_HOST"; ask DB_PORT "DB-Port" "$DB_PORT"
      ask DB_NAME "$(t DB-Name "DB name")" "$DB_NAME"; ask DB_USER "$(t DB-Benutzer "DB user")" "$DB_USER"
      ask_secret DB_PASS "$(t DB-Passwort "DB password")" ""
      [[ -n "$DB_PASS" ]] || die "$(t "Passwort darf nicht leer sein." "Password must not be empty.")"
      if [[ "$DB_MODE" == "local" ]]; then CHANGE_LOCAL_DB=yes; fi
    fi
  fi

  head1 "$(t "E-Mail (SMTP, optional – für Magic-Links & Benachrichtigungen)" "E-mail (SMTP, optional – for magic links & notifications)")"
  local smtp_def=n; [[ -n "$(get_env OXICLOUD_SMTP_HOST)$(envd ENOIKO_SMTP_HOST "")" ]] && smtp_def=y
  if confirm "$(t "SMTP jetzt konfigurieren?" "Configure SMTP now?")" "$smtp_def"; then
    C_SMTP=yes
    ask C_SMTP_HOST "SMTP-Host" "$(envval OXICLOUD_SMTP_HOST ENOIKO_SMTP_HOST "")"
    ask C_SMTP_PORT "SMTP-Port" "$(envval OXICLOUD_SMTP_PORT ENOIKO_SMTP_PORT 587)"
    ask C_SMTP_TLS  "$(t Verschlüsselung Encryption) (starttls/tls/none)" "$(envval OXICLOUD_SMTP_TLS ENOIKO_SMTP_TLS starttls)"
    ask C_SMTP_USER "$(t SMTP-Benutzer "SMTP user")" "$(envval OXICLOUD_SMTP_USER ENOIKO_SMTP_USER "")"
    ask_secret C_SMTP_PASS "$(t SMTP-Passwort "SMTP password")" "$(envval OXICLOUD_SMTP_PASS ENOIKO_SMTP_PASS "")"
    ask C_SMTP_FROM "$(t "Absender (z. B." "Sender (e.g.") Enoiko <noreply@example.com>)" "$(envval OXICLOUD_SMTP_FROM ENOIKO_SMTP_FROM "")"
  else C_SMTP=no; fi

  head1 "Single Sign-On (OIDC, optional)"
  echo "  $(t "Hinweis: OIDC kann auch später im Admin-Panel eingerichtet werden." "Note: OIDC can also be set up later in the admin panel.")"
  echo "  $(t "Wird es hier gesetzt, ist es im Admin-Panel gesperrt." "If set here, it is locked in the admin panel.")"
  local oidc_def=n; [[ "$(get_env OXICLOUD_OIDC_ENABLED)" == "true" || -n "$(envd ENOIKO_OIDC_ISSUER "")" ]] && oidc_def=y
  if confirm "$(t "OIDC jetzt in der .env konfigurieren?" "Configure OIDC in .env now?")" "$oidc_def"; then
    C_OIDC=yes
    ask C_OIDC_ISSUER "Issuer-URL" "$(envval OXICLOUD_OIDC_ISSUER_URL ENOIKO_OIDC_ISSUER "")"
    ask C_OIDC_ID     "Client-ID" "$(envval OXICLOUD_OIDC_CLIENT_ID ENOIKO_OIDC_CLIENT_ID "")"
    ask_secret C_OIDC_SECRET "Client-Secret" "$(envval OXICLOUD_OIDC_CLIENT_SECRET ENOIKO_OIDC_CLIENT_SECRET "")"
    ask C_OIDC_NAME   "$(t "Anzeigename des Login-Buttons" "Login button label")" "$(envval OXICLOUD_OIDC_PROVIDER_NAME ENOIKO_OIDC_PROVIDER_NAME SSO)"
  else C_OIDC=no; fi

  head1 "$(t "Office-Bearbeitung" "Office editing") (WOPI, optional)"
  if [[ "${COLLABORA:-no}" == "yes" ]]; then
    info "$(t "WOPI wird vom eingebauten Collabora verwaltet (Befehl: collabora)." "WOPI is managed by the built-in Collabora (command: collabora).")"
    C_WOPI=keep
  else
    echo "  $(t "Für einen eigenen Collabora-Server auf diesem System später den Befehl 'collabora' verwenden." \
                 "To run a Collabora server on this system, use the 'collabora' command later.")"
    local wopi_def=n; [[ "$(get_env OXICLOUD_WOPI_ENABLED)" == "true" || -n "$(envd ENOIKO_WOPI_URL "")" ]] && wopi_def=y
    if confirm "$(t "Vorhandenen WOPI-Server (Collabora/OnlyOffice) anbinden?" "Connect an existing WOPI server (Collabora/OnlyOffice)?")" "$wopi_def"; then
      C_WOPI=yes
      ask C_WOPI_URL "Discovery-URL ($(t "z. B." "e.g.") https://collabora.example.com/hosting/discovery)" "$(envval OXICLOUD_WOPI_DISCOVERY_URL ENOIKO_WOPI_URL "")"
    else C_WOPI=no; fi
  fi

  head1 "$(t Video-Vorschaubilder "Video thumbnails")"
  if confirm "$(t "ffmpeg für Video-Thumbnails installieren?" "Install ffmpeg for video thumbnails?")" "$(yn "$(envd ENOIKO_FFMPEG yes)")"; then C_FFMPEG=yes; else C_FFMPEG=no; fi
}

write_env() {
  local first_run="$1"
  if [[ "$first_run" == "yes" || ! -f "$ENV_FILE" ]]; then
    cp "${OPT_DIR}/current/example.env" "$ENV_FILE"
  fi
  chown root:"$SVC_USER" "$ENV_FILE"; chmod 0640 "$ENV_FILE"

  set_env OXICLOUD_STORAGE_PATH "${DATA_DIR}/storage"
  set_env OXICLOUD_TEMP_DIR     "${DATA_DIR}/tmp"
  set_env OXICLOUD_THEMES_PATH  "${DATA_DIR}/themes"
  unset_env OXICLOUD_STATIC_PATH            # Frontend ist im Binary eingebaut
  set_env OXICLOUD_SERVER_PORT  "$C_PORT"
  set_env OXICLOUD_SERVER_HOST  "$C_HOST"
  set_env OXICLOUD_BASE_URL     "$C_URL"

  if [[ "${C_QUOTA_GB:-0}" =~ ^[0-9]+$ ]] && (( C_QUOTA_GB > 0 )); then
    set_env OXICLOUD_DEFAULT_USER_QUOTA_BYTES $(( C_QUOTA_GB * 1073741824 ))
  fi

  if [[ -n "${DB_PASS:-}" ]]; then
    set_env OXICLOUD_DB_CONNECTION_STRING \
      "postgres://$(urlencode "$DB_USER"):$(urlencode "$DB_PASS")@${DB_HOST}:${DB_PORT}/$(urlencode "$DB_NAME")"
  fi
  unset_env DATABASE_URL                    # veraltet, nur für Source-Builds

  if [[ "$C_SMTP" == "yes" ]]; then
    set_env OXICLOUD_SMTP_HOST "$C_SMTP_HOST"; set_env OXICLOUD_SMTP_PORT "$C_SMTP_PORT"
    set_env OXICLOUD_SMTP_TLS  "$C_SMTP_TLS";  set_env OXICLOUD_SMTP_USER "$C_SMTP_USER"
    set_env OXICLOUD_SMTP_PASS "$C_SMTP_PASS"; set_env OXICLOUD_SMTP_FROM "$C_SMTP_FROM"
  fi

  if [[ "$C_OIDC" == "yes" ]]; then
    set_env OXICLOUD_OIDC_ENABLED       true
    set_env OXICLOUD_OIDC_ISSUER_URL    "$C_OIDC_ISSUER"
    set_env OXICLOUD_OIDC_CLIENT_ID     "$C_OIDC_ID"
    set_env OXICLOUD_OIDC_CLIENT_SECRET "$C_OIDC_SECRET"
    set_env OXICLOUD_OIDC_REDIRECT_URI  "${C_URL}/api/auth/oidc/callback"
    set_env OXICLOUD_OIDC_FRONTEND_URL  "$C_URL"
    set_env OXICLOUD_OIDC_PROVIDER_NAME "$C_OIDC_NAME"
  fi

  if [[ "$C_WOPI" == "yes" ]]; then
    set_env OXICLOUD_WOPI_ENABLED true
    set_env OXICLOUD_WOPI_DISCOVERY_URL "$C_WOPI_URL"
    set_env OXICLOUD_WOPI_PUBLIC_BASE_URL "$C_URL"
    [[ -n "$(get_env OXICLOUD_WOPI_SECRET)" ]] || set_env OXICLOUD_WOPI_SECRET "$(rand_hex 32)"
  elif [[ "$C_WOPI" == "no" ]]; then
    set_env OXICLOUD_WOPI_ENABLED false
  fi

  if [[ "$C_FFMPEG" == "yes" ]]; then
    command -v ffmpeg >/dev/null 2>&1 || pkg_install ffmpeg || warn "$(t "ffmpeg konnte nicht installiert werden." "ffmpeg could not be installed.")"
  fi
  if command -v ffmpeg >/dev/null 2>&1; then
    set_env OXICLOUD_FFMPEG_PATH "$(command -v ffmpeg)"
  else
    set_env OXICLOUD_ENABLE_VIDEO_THUMBNAILS false
  fi
  ok "$(t "Konfiguration geschrieben" "Configuration written"): ${ENV_FILE}"
}

# -----------------------------------------------------------------------------
# Startscript & Dienst
# -----------------------------------------------------------------------------
write_start_script() {
  cat >"$START_SCRIPT" <<EOF
#!/bin/sh
# Enoiko start script – generated by enoiko-installer.sh ${SCRIPT_VERSION}
# Usage: $START_SCRIPT {start|stop|restart|status|logs|run}
BIN="${BIN_LINK}"
ENV_FILE="${ENV_FILE}"
RUN_USER="${SVC_USER}"
INIT="${INIT}"
SVC="${SVC_NAME}"
PIDFILE="${RUN_DIR}/enoiko.pid"
LOGFILE="${LOG_DIR}/enoiko.log"
WORKDIR="${DATA_DIR}"
M_ALREADY="$(t "Enoiko läuft bereits" "Enoiko is already running")"
M_STARTED="$(t "Enoiko gestartet" "Enoiko started")"
M_FAILED="$(t "Start fehlgeschlagen, siehe" "Start failed, see")"
M_STOPPED="$(t "Enoiko gestoppt." "Enoiko stopped.")"
M_RUNNING="$(t "Enoiko läuft" "Enoiko is running")"
M_NOTRUN="$(t "Enoiko läuft nicht." "Enoiko is not running.")"
M_USAGE="$(t Verwendung Usage)"
EOF
  cat >>"$START_SCRIPT" <<'EOF'

run_as_user() {
  if [ "$(id -u)" -ne 0 ]; then exec "$@"; fi
  if command -v setpriv >/dev/null 2>&1; then
    exec setpriv --reuid="$RUN_USER" --regid="$RUN_USER" --init-groups "$@"
  elif command -v su-exec >/dev/null 2>&1; then
    exec su-exec "$RUN_USER" "$@"
  else
    exec su -s /bin/sh "$RUN_USER" -c "exec $*"
  fi
}

is_running() { [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; }

case "${1:-}" in
  run)    # Vordergrund (für Debugging oder eigene Supervisoren)
          cd "$WORKDIR" && run_as_user "$BIN" --config "$ENV_FILE" ;;
  start)
    case "$INIT" in
      systemd) systemctl start "$SVC" ;;
      openrc)  rc-service "$SVC" start ;;
      *) if is_running; then echo "$M_ALREADY (PID $(cat "$PIDFILE"))."; exit 0; fi
         mkdir -p "$(dirname "$PIDFILE")"; chown "$RUN_USER" "$(dirname "$PIDFILE")"
         cd "$WORKDIR" || exit 1
         nohup "$0" run >>"$LOGFILE" 2>&1 &
         echo $! >"$PIDFILE"; sleep 2
         if is_running; then echo "$M_STARTED (PID $(cat "$PIDFILE"))."
         else echo "$M_FAILED $LOGFILE"; exit 1; fi ;;
    esac ;;
  stop)
    case "$INIT" in
      systemd) systemctl stop "$SVC" ;;
      openrc)  rc-service "$SVC" stop ;;
      *) if is_running; then kill "$(cat "$PIDFILE")"; i=0
           while is_running && [ $i -lt 20 ]; do sleep 1; i=$((i+1)); done
           is_running && kill -9 "$(cat "$PIDFILE")"
         fi; rm -f "$PIDFILE"; echo "$M_STOPPED" ;;
    esac ;;
  restart) "$0" stop; "$0" start ;;
  status)
    case "$INIT" in
      systemd) systemctl status "$SVC" --no-pager ;;
      openrc)  rc-service "$SVC" status ;;
      *) if is_running; then echo "$M_RUNNING (PID $(cat "$PIDFILE"))."; else echo "$M_NOTRUN"; exit 3; fi ;;
    esac ;;
  logs)
    case "$INIT" in
      systemd) journalctl -u "$SVC" -f ;;
      *) tail -n 200 -f "$LOGFILE" ;;
    esac ;;
  *) echo "$M_USAGE: $0 {start|stop|restart|status|logs|run}"; exit 1 ;;
esac
EOF
  chmod 0750 "$START_SCRIPT"; chown root:root "$START_SCRIPT"
  ok "$(t "Startscript erstellt" "Start script created"): ${START_SCRIPT}"
}

write_service() {
  case "$INIT" in
    systemd)
      local after="network-online.target"
      [[ "$DB_MODE" == "local" ]] && after+=" postgresql.service"
      cat >"$SYSTEMD_UNIT" <<EOF
[Unit]
Description=Enoiko self-hosted cloud storage
Documentation=https://github.com/${GH_REPO}
After=${after}
Wants=network-online.target
# Erst starten, wenn das Datenverzeichnis eingehängt ist (z. B. externe Festplatte)
RequiresMountsFor=${DATA_DIR}

[Service]
Type=simple
User=${SVC_USER}
Group=${SVC_USER}
WorkingDirectory=${DATA_DIR}
ExecStart=${BIN_LINK} --config ${ENV_FILE}
Restart=on-failure
RestartSec=5
LimitNOFILE=65536

NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true
ReadWritePaths=${DATA_DIR}

[Install]
WantedBy=multi-user.target
EOF
      systemctl daemon-reload
      systemctl enable "$SVC_NAME" >/dev/null 2>&1
      ok "$(t "systemd-Dienst eingerichtet" "systemd service set up"): ${SYSTEMD_UNIT}" ;;
    openrc)
      local dep=""; [[ "$DB_MODE" == "local" ]] && dep="need postgresql"
      cat >"$OPENRC_INIT" <<EOF
#!/sbin/openrc-run
name="enoiko"
description="Enoiko self-hosted cloud storage"
command="${BIN_LINK}"
command_args="--config ${ENV_FILE}"
command_user="${SVC_USER}:${SVC_USER}"
command_background=true
directory="${DATA_DIR}"
pidfile="${RUN_DIR}/enoiko.pid"
output_log="${LOG_DIR}/enoiko.log"
error_log="${LOG_DIR}/enoiko.log"

depend() {
  need net
  ${dep}
}

start_pre() {
  checkpath -d -o ${SVC_USER}:${SVC_USER} ${RUN_DIR}
}
EOF
      chmod 0755 "$OPENRC_INIT"
      rc-update add "$SVC_NAME" default >/dev/null 2>&1
      ok "$(t "OpenRC-Dienst eingerichtet" "OpenRC service set up"): ${OPENRC_INIT}" ;;
    none)
      warn "$(t "Kein Init-System erkannt – Enoiko startet NICHT automatisch beim Booten." "No init system detected – Enoiko will NOT start automatically at boot.")"
      warn "$(t "Manuell starten mit" "Start manually with"): ${START_SCRIPT} start  ($(t "oder per @reboot-Cronjob" "or via an @reboot cron job"))" ;;
  esac
}

svc() { "$START_SCRIPT" "$1"; }

wait_healthy() {
  local port host url i
  port="$(get_env OXICLOUD_SERVER_PORT)"; port="${port:-8086}"
  host="$(get_env OXICLOUD_SERVER_HOST)"
  case "$host" in ""|0.0.0.0|::|"[::]") host="127.0.0.1" ;; *:*) host="[${host#[}"; host="${host%]}]" ;; esac
  url="http://${host}:${port}/"
  for i in $(seq 1 30); do
    curl -fs --noproxy '*' -o /dev/null --max-time 2 "$url" && { ok "$(t "Enoiko antwortet auf Port" "Enoiko is responding on port") ${port}."; return 0; }
    sleep 2
  done
  warn "$(t "Enoiko antwortet (noch) nicht. Logs prüfen" "Enoiko is not responding (yet). Check logs"): ${START_SCRIPT} logs"
  return 1
}

# -----------------------------------------------------------------------------
# Backup / Restore
# -----------------------------------------------------------------------------
db_dump() {  # $1 = Zieldatei
  local out="$1"
  if [[ "$DB_MODE" == "local" ]] && id postgres >/dev/null 2>&1; then
    as_postgres "pg_dump -Fc '${DB_NAME}'" >"$out"
  elif command -v pg_dump >/dev/null 2>&1; then
    pg_dump -Fc "$(get_env OXICLOUD_DB_CONNECTION_STRING)" >"$out"
  else
    warn "$(t "pg_dump nicht verfügbar – Datenbank wird NICHT gesichert." "pg_dump not available – database will NOT be backed up.")"; return 1
  fi
}

do_backup() {
  local with_data="${1:-no}" ts name work
  load_state || die "$(t "Enoiko ist nicht installiert." "Enoiko is not installed.")"
  ts="$(date +%Y%m%d-%H%M%S)"
  name="enoiko-backup-${ts}-v${INSTALLED_VERSION}"
  work="$(mktemp -d)"; mkdir -p "${work}/${name}"
  info "$(t "Erstelle Backup" "Creating backup") ${name} ..."
  cp -a "$ENV_FILE" "${work}/${name}/env"
  cp -a "$STATE_FILE" "${work}/${name}/install.conf"
  db_dump "${work}/${name}/database.dump" && ok "$(t "Datenbank gesichert." "Database backed up.")" || rm -f "${work}/${name}/database.dump"
  if [[ "$with_data" == "yes" ]]; then
    info "$(t "Sichere Daten aus ${DATA_DIR} (kann dauern) ..." "Backing up data from ${DATA_DIR} (may take a while) ...")"
    tar -C "$DATA_DIR" -czf "${work}/${name}/data.tar.gz" --exclude=./tmp .
  fi
  umask 077
  tar -C "$work" -czf "${BACKUP_DIR}/${name}.tar.gz" "$name"
  rm -rf "$work"
  printf '%s\n' "${BACKUP_DIR}/${name}.tar.gz" >"${BACKUP_DIR}/.last"
  ok "$(t "Backup gespeichert" "Backup saved"): ${BACKUP_DIR}/${name}.tar.gz ($(du -h "${BACKUP_DIR}/${name}.tar.gz" | cut -f1))"
  # Rotation
  local old
  # shellcheck disable=SC2012
  for old in $(ls -1t "${BACKUP_DIR}"/enoiko-backup-*.tar.gz 2>/dev/null | tail -n +$((BACKUP_KEEP + 1))); do
    rm -f "$old"; info "$(t "Altes Backup entfernt" "Removed old backup"): $(basename "$old")"
  done
}

do_restore() {
  local file="${1:-}" work dir
  load_state || die "$(t "Enoiko ist nicht installiert." "Enoiko is not installed.")"
  if [[ -z "$file" ]]; then
    mapfile -t list < <(ls -1t "${BACKUP_DIR}"/enoiko-backup-*.tar.gz 2>/dev/null || true)
    (( ${#list[@]} )) || die "$(t "Keine Backups gefunden in" "No backups found in") ${BACKUP_DIR}"
    head1 "$(t "Verfügbare Backups" "Available backups")"
    local i; for i in "${!list[@]}"; do printf '  %2d) %s\n' $((i+1)) "$(basename "${list[$i]}")"; done
    local sel; ask sel "$(t Nummer Number)" "1"
    file="${list[$((sel-1))]:-}"; [[ -n "$file" ]] || die "$(t "Ungültige Auswahl." "Invalid choice.")"
  fi
  [[ -f "$file" ]] || die "$(t "Datei nicht gefunden" "File not found"): $file"
  warn "$(t "Die aktuelle Konfiguration und Datenbank werden mit dem Backup überschrieben!" "The current configuration and database will be overwritten by the backup!")"
  confirm "$(t "Wiederherstellung starten aus" "Start restore from") $(basename "$file")?" n || die "$(t Abgebrochen. Aborted.)"
  do_backup no   # Sicherheitsbackup vom Ist-Stand
  work="$(mktemp -d)"; tar -xzf "$file" -C "$work"; dir="$(find "$work" -mindepth 1 -maxdepth 1 -type d | head -n1)"
  svc stop || true
  cp -a "${dir}/env" "$ENV_FILE"; chown root:"$SVC_USER" "$ENV_FILE"; chmod 0640 "$ENV_FILE"
  if [[ -f "${dir}/database.dump" ]]; then
    info "$(t "Stelle Datenbank wieder her ..." "Restoring database ...")"
    if [[ "$DB_MODE" == "local" ]]; then
      # DB frisch anlegen, Extensions als Superuser, Rest als App-Rolle einspielen
      local dump_tmp list_tmp
      dump_tmp="$(mktemp)"; list_tmp="$(mktemp)"
      cp "${dir}/database.dump" "$dump_tmp"; chmod 644 "$dump_tmp"
      psql_su "-c 'drop database if exists \"${DB_NAME}\"'"
      psql_su "-c 'create database \"${DB_NAME}\" owner \"${DB_USER}\" encoding '\\''UTF8'\\'' template template0'"
      as_postgres "pg_restore -l '$dump_tmp'" >"$list_tmp"
      local ext
      for ext in pg_trgm ltree $(sed -nE 's/.* EXTENSION - ([A-Za-z0-9_]+).*/\1/p' "$list_tmp"); do
        psql_su "-d '${DB_NAME}' -c 'create extension if not exists \"${ext}\"'"
      done
      sed -i -E '/ (EXTENSION|COMMENT - EXTENSION) /d' "$list_tmp"
      chmod 644 "$list_tmp"
      as_postgres "pg_restore --no-owner --no-acl --role='${DB_USER}' -L '$list_tmp' -d '${DB_NAME}' '$dump_tmp'" \
        || warn "$(t "pg_restore meldete Warnungen." "pg_restore reported warnings.")"
      rm -f "$dump_tmp" "$list_tmp"
    else
      pg_restore --clean --if-exists --no-owner -d "$(get_env OXICLOUD_DB_CONNECTION_STRING)" "${dir}/database.dump" || warn "$(t "pg_restore meldete Warnungen." "pg_restore reported warnings.")"
    fi
  fi
  if [[ -f "${dir}/data.tar.gz" ]] && confirm "$(t "Backup enthält Daten – auch ${DATA_DIR} wiederherstellen?" "Backup contains data – restore ${DATA_DIR} as well?")" y; then
    tar -C "$DATA_DIR" -xzf "${dir}/data.tar.gz"; chown -R "$SVC_USER:$SVC_USER" "$DATA_DIR"
  fi
  rm -rf "$work"
  svc start; wait_healthy || true
  ok "$(t "Wiederherstellung abgeschlossen." "Restore completed.")"
}

# =============================================================================
# Hilfsfunktionen für v1.2: Antwortdatei, Werte, Dienste
# =============================================================================

# ENOIKO_*-Zeilen sicher aus einer Antwortdatei lesen (wird NICHT als Code ausgeführt)
load_answers() {
  local f="$1" line key val
  [[ -r "$f" ]] || die "$(t "Antwortdatei nicht lesbar" "Answer file not readable"): $f"
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%$'\r'}"
    [[ "$line" =~ ^[[:space:]]*(export[[:space:]]+)?(ENOIKO_[A-Z0-9_]+)=(.*)$ ]] || continue
    key="${BASH_REMATCH[2]}"; val="${BASH_REMATCH[3]}"
    if   [[ "$val" =~ ^\"(.*)\"[[:space:]]*(#.*)?$ ]]; then val="${BASH_REMATCH[1]}"
    elif [[ "$val" =~ ^\'(.*)\'[[:space:]]*(#.*)?$ ]]; then val="${BASH_REMATCH[1]}"
    else val="${val%%[[:space:]]#*}"; val="${val%"${val##*[![:space:]]}"}"; fi
    # Bereits gesetzte Umgebungsvariablen haben Vorrang vor der Datei
    if [[ -z "${!key+x}" ]]; then printf -v "$key" '%s' "$val"; export "${key?}"; fi
  done <"$f"
}

# run_isolated FUNKTION [ARGS]: führt eine Funktion in einer Subshell mit aktivem
# "Abbruch bei Fehler" aus. Ergebnis steht in RUN_RC (Rückgabe immer 0).
# Hintergrund: in "if …", "! …" oder "… || …" ignoriert Bash set -e auch in Subshells.
RUN_RC=0
# shellcheck disable=SC2064
run_isolated() {
  trap - ERR; set +e
  ( trap "$ERR_HANDLER" ERR; set -e; "$@" )
  RUN_RC=$?
  set -e; trap "$ERR_HANDLER" ERR
  return 0
}

# envd VAR FALLBACK  -> Wert der Variable, sonst Fallback
envd() { local v="${!1:-}"; printf '%s' "${v:-$2}"; }
# envval ENVKEY ENOIKOVAR FALLBACK -> Wert aus .env, sonst ENOIKO_*-Variable, sonst Fallback
envval() { local v; v="$(get_env "$1")"; [[ -n "$v" ]] || v="$(envd "$2" "$3")"; printf '%s' "$v"; }
# yn WERT -> y|n
yn() { case "${1,,}" in y|yes|j|ja|true|1|on) echo y ;; *) echo n ;; esac; }

primary_ip() {
  local ip
  ip="$( (hostname -I 2>/dev/null || true) | awk '{print $1}')"
  if [[ -z "$ip" ]] && command -v ip >/dev/null 2>&1; then
    ip="$( (ip -4 route get 1.1.1.1 2>/dev/null || true) | sed -nE 's/.* src ([0-9.]+).*/\1/p')"
  fi
  printf '%s' "${ip:-localhost}"
}

valid_time() { [[ "$1" =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]]; }
valid_domain() { [[ "$1" =~ ^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$ ]]; }

port_in_use() {
  local p="$1"
  local l; l="$( { ss -ltnH 2>/dev/null || netstat -ltn 2>/dev/null || true; } | awk '{print $4}')"
  grep -qE "[:.]${p}\$" <<<"$l"
}

# Dienst aktivieren und (neu) starten
svc_up() {
  local name="$1"
  case "$INIT" in
    systemd) systemctl enable "$name" >/dev/null 2>&1 || true; systemctl restart "$name" ;;
    openrc)  rc-update add "$name" default >/dev/null 2>&1 || true; rc-service "$name" restart ;;
    *)       return 1 ;;
  esac
}
svc_reload() {
  local name="$1"
  case "$INIT" in
    systemd) systemctl reload "$name" 2>/dev/null || systemctl restart "$name" ;;
    openrc)  rc-service "$name" reload 2>/dev/null || rc-service "$name" restart ;;
    *)       return 1 ;;
  esac
}

# Konfigurationsdatei mit KEY=wert (sicher gequotet) schreiben
write_kv() {
  local file="$1"; shift
  umask 077
  { echo "# Managed by enoiko-installer – $(date -Is)"
    local k; for k in "$@"; do printf '%s=%q\n' "$k" "${!k:-}"; done
  } >"$file"
  chmod 600 "$file"
}
load_kv() { [[ -r "$1" ]] || return 0; # shellcheck disable=SC1090
  source "$1"; }

# Script selbst nach /usr/local/sbin installieren (für Zeitpläne, Menü, self-update)
install_self() {
  local src="${BASH_SOURCE[0]:-$0}" tmp
  mkdir -p "$(dirname "$SELF_INSTALL")"
  tmp="$(mktemp "$(dirname "$SELF_INSTALL")/.enoiko-installer.XXXXXX")"
  if [[ -f "$src" && -r "$src" ]]; then
    if [[ "$(readlink -f "$src")" == "$(readlink -f "$SELF_INSTALL" 2>/dev/null || true)" ]]; then rm -f "$tmp"; return 0; fi
    cp "$src" "$tmp"
  else
    # z. B. "bash <(curl …)" oder "curl … | bash": Datei ist nicht greifbar → herunterladen
    if ! curl -fsSL --max-time 30 "$SELF_URL" -o "$tmp" 2>/dev/null || ! bash -n "$tmp" 2>/dev/null; then
      rm -f "$tmp"
      warn "$(t "Installer konnte nicht lokal abgelegt werden (Download von SELF_URL fehlgeschlagen)." "Could not store the installer locally (download from SELF_URL failed).")"
      warn "$(t "Zeitpläne benötigen" "Schedules require") ${SELF_INSTALL}."
      return 1
    fi
  fi
  chmod 0750 "$tmp"; mv -f "$tmp" "$SELF_INSTALL"   # rename = atomar, auch während das Script läuft
  ok "$(t "Installer abgelegt" "Installer stored"): ${SELF_INSTALL}"
}

# =============================================================================
# Zeitpläne: systemd-Timer, sonst cron (cron.d oder BusyBox-crontab)
# =============================================================================
cron_flavor() {
  if [[ "$INIT" == "systemd" ]]; then echo systemd; return 0; fi
  if [[ -d /etc/cron.d ]] && { command -v cron >/dev/null 2>&1 || command -v crond >/dev/null 2>&1; }; then echo crond; return 0; fi
  if [[ -d /etc/crontabs ]] && command -v crond >/dev/null 2>&1; then echo busybox; return 0; fi
  echo none
}

ensure_cron() {
  local f; f="$(cron_flavor)"
  if [[ "$f" == "none" ]]; then
    info "$(t "Kein cron gefunden – wird installiert." "No cron found – installing.")"
    case "$PKG" in
      apt) pkg_install cron ;; dnf|yum|zypper) pkg_install cronie ;; pacman) pkg_install cronie ;;
      apk) mkdir -p /etc/crontabs; touch /etc/crontabs/root ;;  # BusyBox-crond ist Teil von Alpine
      *) ;;
    esac
    f="$(cron_flavor)"
  fi
  case "$f" in
    crond|busybox)
      case "$INIT" in
        openrc) rc-update add crond default >/dev/null 2>&1 || rc-update add cron default >/dev/null 2>&1 || true
                rc-service crond start >/dev/null 2>&1 || rc-service cron start >/dev/null 2>&1 || true ;;
        none)   pgrep -x cron >/dev/null 2>&1 || pgrep -x crond >/dev/null 2>&1 \
                  || { command -v cron >/dev/null 2>&1 && cron; } || { command -v crond >/dev/null 2>&1 && crond; } || true
                warn "$(t "Ohne Init-System muss cron nach einem Neustart manuell gestartet werden." "Without an init system cron must be started manually after a reboot.")" ;;
      esac ;;
  esac
  [[ "$f" != "none" ]]
}

# schedule_job NAME HH:MM "BEFEHL" [Zufallsverzögerung in Minuten]
schedule_job() {
  local name="$1" time="$2" cmd="$3" delay="${4:-0}" hh mm
  hh="${time%%:*}"; mm="${time##*:}"
  unschedule_job "$name"
  case "$(cron_flavor)" in
    systemd)
      cat >"/etc/systemd/system/enoiko-${name}.service" <<EOF
[Unit]
Description=Enoiko ${name}
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=${cmd}
EOF
      cat >"/etc/systemd/system/enoiko-${name}.timer" <<EOF
[Unit]
Description=Enoiko ${name} (${time})

[Timer]
OnCalendar=*-*-* ${hh}:${mm}:00
Persistent=true
RandomizedDelaySec=$(( delay * 60 ))

[Install]
WantedBy=timers.target
EOF
      systemctl daemon-reload
      systemctl enable --now "enoiko-${name}.timer" >/dev/null 2>&1 ;;
    *)
      ensure_cron || { warn "$(t "Kein Zeitplaner verfügbar – Zeitplan nicht eingerichtet." "No scheduler available – schedule not set up.")"; return 1; }
      local line="$((10#$mm)) $((10#$hh)) * * *"
      if [[ "$(cron_flavor)" == "crond" ]]; then
        printf 'SHELL=/bin/sh\nPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin\n%s root %s >>%s/%s.log 2>&1\n' \
          "$line" "$cmd" "$LOG_DIR" "$name" >"/etc/cron.d/enoiko-${name}"
        chmod 0644 "/etc/cron.d/enoiko-${name}"
      else
        printf '%s %s >>%s/%s.log 2>&1 # enoiko-%s\n' "$line" "$cmd" "$LOG_DIR" "$name" "$name" >>/etc/crontabs/root
      fi
      mkdir -p "$LOG_DIR" ;;
  esac
  ok "$(t "Zeitplan eingerichtet" "Schedule set up"): ${name} $(t "täglich um" "daily at") ${time}"
}

unschedule_job() {
  local name="$1"
  if [[ -f "/etc/systemd/system/enoiko-${name}.timer" ]]; then
    systemctl disable --now "enoiko-${name}.timer" >/dev/null 2>&1 || true
    rm -f "/etc/systemd/system/enoiko-${name}.timer" "/etc/systemd/system/enoiko-${name}.service"
    systemctl daemon-reload 2>/dev/null || true
  fi
  rm -f "/etc/cron.d/enoiko-${name}"
  if [[ -f /etc/crontabs/root ]]; then sed -i "/# enoiko-${name}\$/d" /etc/crontabs/root; fi
  return 0
}

job_status() {
  local name="$1" t=""
  if [[ -f "/etc/systemd/system/enoiko-${name}.timer" ]]; then
    t="$(sed -nE 's/^OnCalendar=\*-\*-\* ([0-9]+:[0-9]+):00/\1/p' "/etc/systemd/system/enoiko-${name}.timer")"
  elif [[ -f "/etc/cron.d/enoiko-${name}" ]]; then
    t="$(awk '/ root /{printf "%02d:%02d", $2, $1; exit}' "/etc/cron.d/enoiko-${name}")"
  elif [[ -f /etc/crontabs/root ]] && grep -q "# enoiko-${name}\$" /etc/crontabs/root; then
    t="$(awk -v n="# enoiko-${name}" 'index($0,n){printf "%02d:%02d", $2, $1; exit}' /etc/crontabs/root)"
  fi
  if [[ -n "$t" ]]; then echo "$(t "täglich" "daily") $t"; else t "aus" "off"; fi
}

# =============================================================================
# Benachrichtigungen (E-Mail über Enoiko-SMTP, ntfy, Telegram)
# =============================================================================
load_notify() {
  NOTIFY_EMAIL_TO=""; NOTIFY_NTFY_SERVER=""; NOTIFY_NTFY_TOPIC=""; NOTIFY_NTFY_TOKEN=""
  NOTIFY_TG_TOKEN=""; NOTIFY_TG_CHAT=""
  load_kv "$NOTIFY_CONF"
}
save_notify() { write_kv "$NOTIFY_CONF" NOTIFY_EMAIL_TO NOTIFY_NTFY_SERVER NOTIFY_NTFY_TOPIC NOTIFY_NTFY_TOKEN NOTIFY_TG_TOKEN NOTIFY_TG_CHAT; }
notify_channels() {
  local c=()
  [[ -n "${NOTIFY_EMAIL_TO:-}" ]] && c+=("E-Mail")
  [[ -n "${NOTIFY_NTFY_TOPIC:-}" ]] && c+=("ntfy")
  [[ -n "${NOTIFY_TG_TOKEN:-}" && -n "${NOTIFY_TG_CHAT:-}" ]] && c+=("Telegram")
  if (( ${#c[@]} )); then local IFS=,; echo "${c[*]}"; else echo ""; fi
}

json_escape() {
  local s="$1"
  s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\n'/\\n}"; s="${s//$'\r'/}"; s="${s//$'\t'/\\t}"
  printf '%s' "$s"
}

send_email() {
  local subj="$1" body="$2" host port tls user pass from addr url mail netrc r rc=0
  host="$(get_env OXICLOUD_SMTP_HOST)"; [[ -n "$host" ]] || return 1
  port="$(get_env OXICLOUD_SMTP_PORT)"; port="${port:-587}"
  tls="$(get_env OXICLOUD_SMTP_TLS)"; tls="${tls:-starttls}"
  user="$(get_env OXICLOUD_SMTP_USER)"; pass="$(get_env OXICLOUD_SMTP_PASS)"
  from="$(get_env OXICLOUD_SMTP_FROM)"; from="${from:-$user}"
  addr="$from"; [[ "$from" =~ \<([^\>]+)\> ]] && addr="${BASH_REMATCH[1]}"
  local extra=()
  case "${tls,,}" in
    tls|ssl|smtps|implicit) url="smtps://${host}:${port}" ;;
    none|plain|off|false)   url="smtp://${host}:${port}" ;;
    *)                      url="smtp://${host}:${port}"; extra=(--ssl-reqd) ;;
  esac
  mail="$(mktemp)"
  {
    printf 'From: %s\r\nTo: %s\r\n' "$from" "$NOTIFY_EMAIL_TO"
    printf 'Subject: =?UTF-8?B?%s?=\r\n' "$(printf '%s' "$subj" | base64 | tr -d '\n')"
    printf 'Date: %s\r\nMIME-Version: 1.0\r\n' "$(LC_ALL=C date -R)"
    printf 'Content-Type: text/plain; charset=UTF-8\r\nContent-Transfer-Encoding: 8bit\r\n\r\n'
    printf '%s\r\n' "${body//$'\n'/$'\r\n'}"
  } >"$mail"
  local rcpts=() list=()
  IFS=, read -ra list <<<"$NOTIFY_EMAIL_TO"
  for r in "${list[@]}"; do r="${r// /}"; [[ -n "$r" ]] && rcpts+=(--mail-rcpt "$r"); done
  local auth=()
  if [[ -n "$user" ]]; then
    netrc="$(mktemp)"; chmod 600 "$netrc"
    printf 'machine %s\nlogin %s\npassword %s\n' "$host" "$user" "$pass" >"$netrc"
    auth=(--netrc-file "$netrc")
  fi
  curl -sS --max-time 30 --url "$url" "${extra[@]}" --mail-from "$addr" "${rcpts[@]}" "${auth[@]}" -T "$mail" >/dev/null || rc=$?
  rm -f "$mail" "${netrc:-}"
  return "$rc"
}

send_ntfy() {
  local title="$1" msg="$2" server="${NOTIFY_NTFY_SERVER:-https://ntfy.sh}" data
  data="{\"topic\":\"$(json_escape "$NOTIFY_NTFY_TOPIC")\",\"title\":\"$(json_escape "$title")\",\"message\":\"$(json_escape "$msg")\",\"tags\":[\"cloud\"]}"
  if [[ -n "${NOTIFY_NTFY_TOKEN:-}" ]]; then
    curl -fsS --max-time 20 -K - -H 'Content-Type: application/json' -d "$data" "${server%/}/" >/dev/null \
      <<<"header = \"Authorization: Bearer ${NOTIFY_NTFY_TOKEN}\""
  else
    curl -fsS --max-time 20 -H 'Content-Type: application/json' -d "$data" "${server%/}/" >/dev/null
  fi
}

send_telegram() {
  local title="$1" msg="$2"
  # Token nur über stdin an curl (nicht in der Prozessliste sichtbar)
  curl -fsS --max-time 20 -K - --data-urlencode "chat_id=${NOTIFY_TG_CHAT}" \
    --data-urlencode "text=${title}"$'\n\n'"${msg}" >/dev/null \
    <<<"url = \"https://api.telegram.org/bot${NOTIFY_TG_TOKEN}/sendMessage\""
}

# send_notify TITEL TEXT -> 0, wenn mindestens ein Kanal erfolgreich war
send_notify() {
  local host title msg="$2" any=1
  host="$(hostname 2>/dev/null || echo enoiko)"; title="[${host}] $1"
  load_notify
  if [[ -n "$NOTIFY_EMAIL_TO" ]]; then
    if send_email "$title" "$msg"; then any=0; else warn "$(t "E-Mail-Benachrichtigung fehlgeschlagen." "E-mail notification failed.")"; fi
  fi
  if [[ -n "$NOTIFY_NTFY_TOPIC" ]]; then
    if send_ntfy "$title" "$msg"; then any=0; else warn "$(t "ntfy-Benachrichtigung fehlgeschlagen." "ntfy notification failed.")"; fi
  fi
  if [[ -n "$NOTIFY_TG_TOKEN" && -n "$NOTIFY_TG_CHAT" ]]; then
    if send_telegram "$title" "$msg"; then any=0; else warn "$(t "Telegram-Benachrichtigung fehlgeschlagen." "Telegram notification failed.")"; fi
  fi
  return "$any"
}

notify_setup() {
  require_root; load_state || die "$(t "Enoiko ist nicht installiert." "Enoiko is not installed.")"
  load_notify
  head1 "$(t Benachrichtigungen Notifications)"
  echo "  $(t "Für Update-Hinweise und fehlgeschlagene Backups. Leer lassen = Kanal aus, '-' = Wert löschen." \
               "For update notices and failed backups. Leave empty = channel off, '-' = clear value.")"
  if [[ -n "$(get_env OXICLOUD_SMTP_HOST)" ]]; then
    ask NOTIFY_EMAIL_TO "$(t "E-Mail-Empfänger (kommagetrennt)" "E-mail recipients (comma-separated)")" "$(envd ENOIKO_NOTIFY_EMAIL "$NOTIFY_EMAIL_TO")"
  else
    info "$(t "E-Mail nicht verfügbar: SMTP ist in Enoiko nicht eingerichtet (Befehl reconfigure)." "E-mail unavailable: SMTP is not configured in Enoiko (command reconfigure).")"
    NOTIFY_EMAIL_TO=""
  fi
  ask NOTIFY_NTFY_TOPIC "$(t "ntfy-Topic (z. B. mein-enoiko-xyz)" "ntfy topic (e.g. my-enoiko-xyz)")" "$(envd ENOIKO_NTFY_TOPIC "$NOTIFY_NTFY_TOPIC")"
  if [[ -n "$NOTIFY_NTFY_TOPIC" ]]; then
    ask NOTIFY_NTFY_SERVER "$(t "ntfy-Server" "ntfy server")" "$(envd ENOIKO_NTFY_SERVER "${NOTIFY_NTFY_SERVER:-https://ntfy.sh}")"
    ask_secret NOTIFY_NTFY_TOKEN "$(t "ntfy-Zugangstoken (optional)" "ntfy access token (optional)")" "$(envd ENOIKO_NTFY_TOKEN "$NOTIFY_NTFY_TOKEN")"
  else NOTIFY_NTFY_SERVER=""; NOTIFY_NTFY_TOKEN=""; fi
  ask_secret NOTIFY_TG_TOKEN "$(t "Telegram-Bot-Token (optional)" "Telegram bot token (optional)")" "$(envd ENOIKO_TELEGRAM_TOKEN "$NOTIFY_TG_TOKEN")"
  if [[ -n "$NOTIFY_TG_TOKEN" ]]; then
    ask NOTIFY_TG_CHAT "$(t "Telegram-Chat-ID" "Telegram chat ID")" "$(envd ENOIKO_TELEGRAM_CHAT "$NOTIFY_TG_CHAT")"
  else NOTIFY_TG_CHAT=""; fi
  save_notify
  local ch; ch="$(notify_channels)"
  if [[ -z "$ch" ]]; then info "$(t "Keine Benachrichtigungen aktiv." "No notifications active.")"; return 0; fi
  ok "$(t "Aktive Kanäle" "Active channels"): $ch"
  if confirm "$(t "Testnachricht senden?" "Send a test message?")" "$([[ "$UNATTENDED" == yes ]] && echo n || echo y)"; then
    notify_test
  fi
}

notify_test() {
  load_notify
  [[ -n "$(notify_channels)" ]] || die "$(t "Keine Benachrichtigungskanäle eingerichtet (Befehl: notify)." "No notification channels configured (command: notify).")"
  if send_notify "$(t "Enoiko: Testnachricht" "Enoiko: test message")" \
       "$(t "Benachrichtigungen vom Enoiko-Installer funktionieren." "Notifications from the Enoiko installer are working.")"; then
    ok "$(t "Testnachricht gesendet." "Test message sent.")"
  else
    warn "$(t "Keine Testnachricht konnte zugestellt werden." "No test message could be delivered.")"; exit 1
  fi
}

# =============================================================================
# Update-Prüfung
# =============================================================================
load_update_conf() { UPDATE_TIME=""; AUTO_UPDATE="no"; LAST_NOTIFIED=""; load_kv "$UPDATE_CONF"; }
save_update_conf() { write_kv "$UPDATE_CONF" UPDATE_TIME AUTO_UPDATE LAST_NOTIFIED; }
version_gt() { [[ "$1" != "$2" && "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n1)" == "$1" ]]; }

update_check_setup() {
  require_root; load_state || die "$(t "Enoiko ist nicht installiert." "Enoiko is not installed.")"
  load_update_conf; load_notify
  head1 "$(t "Automatische Update-Prüfung" "Automatic update check")"
  if [[ -n "$UPDATE_TIME" && "$UNATTENDED" != "yes" ]]; then
    echo "  $(t "Aktuell" "Currently"): $(job_status update-check), $(t "Auto-Update" "auto update"): ${AUTO_UPDATE}"
    if confirm "$(t "Update-Prüfung deaktivieren?" "Disable the update check?")" n; then
      unschedule_job update-check; UPDATE_TIME=""; save_update_conf; ok "$(t "Deaktiviert." "Disabled.")"; return 0
    fi
  fi
  local tm; ask tm "$(t "Uhrzeit der täglichen Prüfung (HH:MM)" "Time of the daily check (HH:MM)")" "$(envd ENOIKO_UPDATE_TIME "${UPDATE_TIME:-05:17}")"
  valid_time "$tm" || die "$(t "Ungültige Uhrzeit" "Invalid time"): $tm"
  echo "  $(t "Auto-Update: neue Versionen werden nach einem Backup automatisch installiert." \
               "Auto update: new versions are installed automatically after a backup.")"
  echo "  $(t "Ohne Auto-Update gibt es nur eine Benachrichtigung." "Without auto update you only get a notification.")"
  if confirm "$(t "Auto-Update aktivieren?" "Enable auto update?")" "$(yn "$(envd ENOIKO_AUTO_UPDATE "$AUTO_UPDATE")")"; then AUTO_UPDATE=yes; else AUTO_UPDATE=no; fi
  UPDATE_TIME="$tm"; save_update_conf
  schedule_job update-check "$tm" "${SELF_INSTALL} check-update --scheduled" 30
  if [[ -z "$(notify_channels)" ]]; then
    warn "$(t "Es ist kein Benachrichtigungskanal eingerichtet – neue Versionen siehst du dann nur unter 'status'." \
              "No notification channel configured – new versions only show up under 'status'.")"
    if [[ "$UNATTENDED" != "yes" ]] && confirm "$(t "Benachrichtigungen jetzt einrichten?" "Set up notifications now?")" y; then notify_setup; fi
  fi
}

cmd_check_update() {
  require_root; load_state || die "$(t "Enoiko ist nicht installiert." "Enoiko is not installed.")"
  load_update_conf
  local latest lv; latest="$(latest_tag)"
  [[ -n "$latest" ]] || { warn "$(t "Neueste Version nicht ermittelbar." "Could not determine latest version.")"; exit 1; }
  lv="${latest#v}"
  if ! version_gt "$lv" "$INSTALLED_VERSION"; then ok "$(t "Enoiko ist aktuell" "Enoiko is up to date") (${INSTALLED_VERSION})."; return 0; fi
  info "$(t "Neue Version verfügbar" "New version available"): ${lv} ($(t installiert installed): ${INSTALLED_VERSION})"
  if [[ "$AUTO_UPDATE" == "yes" && "$SCHEDULED" == "yes" ]]; then
    local prev="$INSTALLED_VERSION"
    UNATTENDED=yes; WANT_VERSION=""
    run_isolated cmd_update
    if (( RUN_RC == 0 )); then
      send_notify "$(t "Enoiko aktualisiert" "Enoiko updated")" \
        "$(t "Enoiko wurde automatisch von ${prev} auf ${lv} aktualisiert." "Enoiko was updated automatically from ${prev} to ${lv}.")" || true
    else
      send_notify "$(t "Enoiko-Update fehlgeschlagen" "Enoiko update failed")" \
        "$(t "Das automatische Update auf ${lv} ist fehlgeschlagen. Bitte die Logs prüfen; ein Backup von vor dem Update liegt in ${BACKUP_DIR}." \
             "The automatic update to ${lv} failed. Please check the logs; a backup from before the update is in ${BACKUP_DIR}.")" || true
      exit 1
    fi
    return 0
  fi
  if [[ "$LAST_NOTIFIED" != "$lv" ]] && [[ -n "$(load_notify; notify_channels)" ]]; then
    if send_notify "$(t "Enoiko-Update verfügbar" "Enoiko update available")" \
         "$(t "Version ${lv} ist verfügbar (installiert: ${INSTALLED_VERSION}). Aktualisieren mit: enoiko-installer update" \
              "Version ${lv} is available (installed: ${INSTALLED_VERSION}). Update with: enoiko-installer update")"; then
      LAST_NOTIFIED="$lv"; save_update_conf
    fi
  fi
}

# =============================================================================
# Automatische Backups (Zeitplan + externes Ziel)
# =============================================================================
load_backup_conf() {
  BACKUP_TIME=""; BACKUP_WITH_DATA="no"; BACKUP_TARGET_TYPE="local"; BACKUP_TARGET=""
  BACKUP_REMOTE_KEEP="14"; BACKUP_LOCAL_KEEP="${BACKUP_KEEP}"
  load_kv "$BACKUP_CONF"
}
save_backup_conf() { write_kv "$BACKUP_CONF" BACKUP_TIME BACKUP_WITH_DATA BACKUP_TARGET_TYPE BACKUP_TARGET BACKUP_REMOTE_KEEP BACKUP_LOCAL_KEEP; }

backup_schedule_setup() {
  require_root; load_state || die "$(t "Enoiko ist nicht installiert." "Enoiko is not installed.")"
  detect_pkg_mgr; load_backup_conf
  head1 "$(t "Automatische Backups" "Automatic backups")"
  if [[ -n "$BACKUP_TIME" && "$UNATTENDED" != "yes" ]]; then
    echo "  $(t "Aktuell" "Currently"): $(job_status backup), $(t "Ziel" "target"): ${BACKUP_TARGET_TYPE} ${BACKUP_TARGET}"
    if confirm "$(t "Automatische Backups deaktivieren?" "Disable automatic backups?")" n; then
      unschedule_job backup; BACKUP_TIME=""; save_backup_conf; ok "$(t "Deaktiviert." "Disabled.")"; return 0
    fi
  fi
  local tm; ask tm "$(t "Uhrzeit des täglichen Backups (HH:MM)" "Time of the daily backup (HH:MM)")" "$(envd ENOIKO_BACKUP_TIME "${BACKUP_TIME:-02:43}")"
  valid_time "$tm" || die "$(t "Ungültige Uhrzeit" "Invalid time"): $tm"
  echo "  $(t "Mit Daten = auch alle Dateien aus" "With data = also all files from") ${DATA_DIR} ($(t "kann groß werden" "can get large"))"
  if confirm "$(t "Benutzerdaten mitsichern?" "Include user data?")" "$(yn "$(envd ENOIKO_BACKUP_WITH_DATA "$BACKUP_WITH_DATA")")"; then BACKUP_WITH_DATA=yes; else BACKUP_WITH_DATA=no; fi
  ask BACKUP_LOCAL_KEEP "$(t "Anzahl lokal aufbewahrter Backups" "Number of backups kept locally")" "$(envd ENOIKO_BACKUP_KEEP "$BACKUP_LOCAL_KEEP")"
  [[ "$BACKUP_LOCAL_KEEP" =~ ^[1-9][0-9]*$ ]] || die "$(t "Ungültige Anzahl" "Invalid number")"

  echo
  echo "  $(t "Zusätzliches Ziel (Kopie außerhalb dieses Systems)" "Additional target (copy outside this system)"):"
  echo "  1) $(t "keines – nur lokal in" "none – local only in") ${BACKUP_DIR}"
  echo "  2) $(t "Verzeichnis, z. B. gemountetes NAS (NFS/SMB)" "Directory, e.g. a mounted NAS (NFS/SMB)")"
  echo "  3) $(t "rclone-Ziel (S3, SFTP, WebDAV, SMB, Nextcloud, …)" "rclone target (S3, SFTP, WebDAV, SMB, Nextcloud, …)")"
  local tdef=1 et; et="$(envd ENOIKO_BACKUP_TARGET "$BACKUP_TARGET")"
  if [[ "$et" == /* ]]; then tdef=2; elif [[ "$et" == *:* ]]; then tdef=3; fi
  local ch; ask ch "$(t Auswahl Choice)" "$tdef"
  case "$ch" in
    2)
      BACKUP_TARGET_TYPE=dir
      ask BACKUP_TARGET "$(t "Zielverzeichnis" "Target directory")" "$([[ "$et" == /* ]] && echo "$et")"
      [[ "$BACKUP_TARGET" == /* ]] || die "$(t "Bitte einen absoluten Pfad angeben." "Please give an absolute path.")"
      mkdir -p "$BACKUP_TARGET"
      if command -v mountpoint >/dev/null 2>&1 && ! mountpoint -q "$BACKUP_TARGET" && ! mountpoint -q "$(dirname "$BACKUP_TARGET")"; then
        warn "$(t "Das Verzeichnis liegt nicht auf einem eigenen Mount – ist das NAS eingehängt?" "The directory is not on its own mount – is the NAS mounted?")"
      fi
      touch "${BACKUP_TARGET}/.enoiko-write-test" && rm -f "${BACKUP_TARGET}/.enoiko-write-test" \
        || die "$(t "Zielverzeichnis ist nicht beschreibbar." "Target directory is not writable.")" ;;
    3)
      BACKUP_TARGET_TYPE=rclone
      command -v rclone >/dev/null 2>&1 || pkg_install rclone || die "$(t "rclone konnte nicht installiert werden." "rclone could not be installed.")"
      local remotes; remotes="$(rclone listremotes 2>/dev/null || true)"
      if [[ -z "$remotes" ]]; then
        [[ "$UNATTENDED" == "yes" ]] && die "$(t "Kein rclone-Remote eingerichtet (vorher: rclone config)." "No rclone remote configured (first run: rclone config).")"
        info "$(t "Noch kein rclone-Ziel eingerichtet. Der rclone-Assistent startet jetzt." "No rclone target configured yet. Starting the rclone wizard now.")"
        rclone config <"$IN"
        remotes="$(rclone listremotes 2>/dev/null || true)"
        [[ -n "$remotes" ]] || die "$(t "Kein rclone-Remote vorhanden." "No rclone remote available.")"
      fi
      echo "  $(t "Vorhandene Remotes" "Available remotes"): $(echo "$remotes" | tr '\n' ' ')"
      ask BACKUP_TARGET "$(t "Ziel als remote:pfad (z. B. nas:enoiko-backups)" "Target as remote:path (e.g. nas:enoiko-backups)")" \
        "$([[ "$et" == *:* && "$et" != /* ]] && echo "$et")"
      [[ "$BACKUP_TARGET" == *:* ]] || die "$(t "Format remote:pfad erwartet." "Expected format remote:path.")"
      rclone mkdir "$BACKUP_TARGET" >/dev/null 2>&1 || true
      rclone lsf "$BACKUP_TARGET" >/dev/null 2>&1 || die "$(t "rclone-Ziel nicht erreichbar" "rclone target not reachable"): $BACKUP_TARGET"
      ok "$(t "rclone-Ziel erreichbar." "rclone target reachable.")" ;;
    *) BACKUP_TARGET_TYPE=local; BACKUP_TARGET="" ;;
  esac
  if [[ "$BACKUP_TARGET_TYPE" != "local" ]]; then
    ask BACKUP_REMOTE_KEEP "$(t "Anzahl Backups am Ziel" "Number of backups at the target")" "$(envd ENOIKO_BACKUP_REMOTE_KEEP "$BACKUP_REMOTE_KEEP")"
    [[ "$BACKUP_REMOTE_KEEP" =~ ^[1-9][0-9]*$ ]] || die "$(t "Ungültige Anzahl" "Invalid number")"
  fi
  BACKUP_TIME="$tm"; save_backup_conf
  schedule_job backup "$tm" "${SELF_INSTALL} backup --scheduled"
  [[ -n "$(load_notify; notify_channels)" ]] || info "$(t "Tipp: Mit 'notify' wirst du über fehlgeschlagene Backups informiert." "Tip: with 'notify' you are informed about failed backups.")"
  if [[ "$UNATTENDED" != "yes" ]] && confirm "$(t "Jetzt ein Test-Backup mit Kopie zum Ziel ausführen?" "Run a test backup incl. copy to the target now?")" n; then
    cmd_backup_scheduled
  fi
}

offsite_copy() {
  local file="$1" base f old
  base="$(basename "$file")"
  case "$BACKUP_TARGET_TYPE" in
    dir)
      mkdir -p "$BACKUP_TARGET"
      cp "$file" "${BACKUP_TARGET}/${base}.part" && mv -f "${BACKUP_TARGET}/${base}.part" "${BACKUP_TARGET}/${base}"
      # shellcheck disable=SC2012
      for old in $(ls -1t "${BACKUP_TARGET}"/enoiko-backup-*.tar.gz 2>/dev/null | tail -n +$((BACKUP_REMOTE_KEEP + 1))); do rm -f "$old"; done ;;
    rclone)
      rclone copy "$file" "$BACKUP_TARGET"
      local sep="/"; [[ "$BACKUP_TARGET" == *: ]] && sep=""
      while IFS= read -r f; do
        [[ -n "$f" ]] && rclone deletefile "${BACKUP_TARGET}${sep}${f}"
      done < <(rclone lsf --files-only "$BACKUP_TARGET" | grep -E '^enoiko-backup-.*\.tar\.gz$' | sort -r | tail -n +$((BACKUP_REMOTE_KEEP + 1)))
      ;;
    *) return 0 ;;
  esac
  ok "$(t "Kopie am Ziel abgelegt" "Copy stored at target"): ${BACKUP_TARGET}"
}

cmd_backup_scheduled() {
  require_root; load_state || die "$(t "Enoiko ist nicht installiert." "Enoiko is not installed.")"
  load_backup_conf
  BACKUP_KEEP="${BACKUP_LOCAL_KEEP:-$BACKUP_KEEP}"
  info "$(date -Is) – $(t "Geplantes Backup startet" "Scheduled backup starting")"
  run_isolated do_backup "$BACKUP_WITH_DATA"
  if (( RUN_RC != 0 )); then
    send_notify "$(t "Enoiko-Backup fehlgeschlagen" "Enoiko backup failed")" \
      "$(t "Das geplante Backup ist fehlgeschlagen. Log: ${LOG_DIR}/backup.log bzw. journalctl -u enoiko-backup" \
           "The scheduled backup failed. Log: ${LOG_DIR}/backup.log or journalctl -u enoiko-backup")" || true
    exit 1
  fi
  local file; file="$(cat "${BACKUP_DIR}/.last" 2>/dev/null || true)"
  if [[ -n "$file" && "$BACKUP_TARGET_TYPE" != "local" ]]; then
    run_isolated offsite_copy "$file"
    if (( RUN_RC != 0 )); then
      send_notify "$(t "Enoiko-Backup: Kopie fehlgeschlagen" "Enoiko backup: copy failed")" \
        "$(t "Das Backup wurde lokal erstellt (${file}), aber die Kopie nach ${BACKUP_TARGET} ist fehlgeschlagen." \
             "The backup was created locally (${file}), but copying it to ${BACKUP_TARGET} failed.")" || true
      exit 1
    fi
  fi
  ok "$(date -Is) – $(t "Geplantes Backup abgeschlossen" "Scheduled backup finished")"
}

# =============================================================================
# Reverse-Proxy: Caddy, nginx + Let's Encrypt, externer Proxy
# =============================================================================
CADDY_SITE="/etc/caddy/enoiko.caddy"
CADDY_MAIN="/etc/caddy/Caddyfile"

nginx_conf_file() {
  if [[ -d /etc/nginx/http.d ]]; then echo /etc/nginx/http.d/enoiko.conf; else echo /etc/nginx/conf.d/enoiko.conf; fi
}
enoiko_port() { local p; p="$(get_env OXICLOUD_SERVER_PORT)"; echo "${p:-8086}"; }

write_caddy_site() {
  mkdir -p /etc/caddy
  {
    echo "# Managed by enoiko-installer – changes are overwritten"
    echo "${PROXY_DOMAIN} {"
    echo "    reverse_proxy 127.0.0.1:$(enoiko_port)"
    echo "}"
    if [[ "${COLLABORA:-no}" == "yes" && -n "${OFFICE_DOMAIN:-}" ]]; then
      echo
      echo "${OFFICE_DOMAIN} {"
      echo "    reverse_proxy 127.0.0.1:9980"
      echo "}"
    fi
  } >"$CADDY_SITE"
}

caddy_apply() {
  local email="${1:-}"
  write_caddy_site
  if [[ ! -s "$CADDY_MAIN" ]] || grep -q '/usr/share/caddy' "$CADDY_MAIN"; then
    [[ -s "$CADDY_MAIN" ]] && cp -a "$CADDY_MAIN" "${CADDY_MAIN}.orig-enoiko"
    {
      echo "# Managed by enoiko-installer (original: ${CADDY_MAIN}.orig-enoiko)"
      if [[ -n "$email" ]]; then printf '{\n    email %s\n}\n\n' "$email"; fi
      echo "import ${CADDY_SITE}"
    } >"$CADDY_MAIN"
  elif ! grep -qF "import ${CADDY_SITE}" "$CADDY_MAIN"; then
    printf '\nimport %s\n' "$CADDY_SITE" >>"$CADDY_MAIN"
  fi
  caddy validate --config "$CADDY_MAIN" --adapter caddyfile >/dev/null 2>&1 \
    || { caddy validate --config "$CADDY_MAIN" --adapter caddyfile || true; die "$(t "Caddy-Konfiguration ungültig." "Caddy configuration invalid.")"; }
  if ! svc_reload caddy 2>/dev/null && ! svc_up caddy 2>/dev/null; then
    caddy reload --config "$CADDY_MAIN" --adapter caddyfile >/dev/null 2>&1 \
      || caddy start --config "$CADDY_MAIN" --adapter caddyfile >/dev/null 2>&1 \
      || warn "$(t "Caddy konnte nicht gestartet werden." "Caddy could not be started.")"
    [[ "$INIT" == "none" ]] && warn "$(t "Ohne Init-System startet Caddy nach einem Neustart nicht automatisch." "Without an init system Caddy does not start automatically after a reboot.")"
  fi
  ok "$(t "Caddy eingerichtet (HTTPS-Zertifikate holt Caddy selbst)." "Caddy set up (Caddy obtains HTTPS certificates itself).")"
}

caddy_remove_site() {
  rm -f "$CADDY_SITE"
  if [[ -f "$CADDY_MAIN" ]]; then
    if grep -q '^# Managed by enoiko-installer' "$CADDY_MAIN" && [[ -f "${CADDY_MAIN}.orig-enoiko" ]]; then
      mv -f "${CADDY_MAIN}.orig-enoiko" "$CADDY_MAIN"
    else
      sed -i "\#^import ${CADDY_SITE}\$#d" "$CADDY_MAIN"
    fi
    svc_reload caddy 2>/dev/null || caddy reload --config "$CADDY_MAIN" --adapter caddyfile >/dev/null 2>&1 || true
  fi
}

nginx_site_block() {  # DOMAIN UPSTREAM
  cat <<EOF

server {
    listen 80;
$(has_ipv6 && echo "    listen [::]:80;")
    server_name $1;

    client_max_body_size 0;
    proxy_request_buffering off;
    proxy_buffering off;

    location / {
        proxy_pass http://$2;
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header X-Forwarded-Host \$host;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection \$enoiko_conn_upgrade;
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
    }
}
EOF
}

has_ipv6() { [[ -s /proc/net/if_inet6 ]]; }

nginx_apply() {
  local email="$1" f d; f="$(nginx_conf_file)"
  mkdir -p "$(dirname "$f")"
  # Ohne IPv6 scheitert die Debian-Standardseite (listen [::]:80) – sie zeigt nur die Willkommensseite
  if ! has_ipv6 && [[ -L /etc/nginx/sites-enabled/default ]] && grep -q '\[::\]:80' /etc/nginx/sites-available/default 2>/dev/null; then
    rm -f /etc/nginx/sites-enabled/default
    info "$(t "Kein IPv6: nginx-Standardseite deaktiviert." "No IPv6: nginx default site disabled.")"
  fi
  {
    echo "# Managed by enoiko-installer – changes are overwritten"
    echo 'map $http_upgrade $enoiko_conn_upgrade { default upgrade; "" close; }'
    nginx_site_block "$PROXY_DOMAIN" "127.0.0.1:$(enoiko_port)"
    if [[ "${COLLABORA:-no}" == "yes" && -n "${OFFICE_DOMAIN:-}" ]]; then nginx_site_block "$OFFICE_DOMAIN" "127.0.0.1:9980"; fi
  } >"$f"
  nginx -t >/dev/null 2>&1 || { nginx -t || true; die "$(t "nginx-Konfiguration ungültig." "nginx configuration invalid.")"; }
  if ! svc_up nginx 2>/dev/null; then nginx -s reload 2>/dev/null || nginx || warn "$(t "nginx konnte nicht gestartet werden." "nginx could not be started.")"; fi
  # Zertifikate (bestehende werden wieder eingebunden, solange sie gültig sind)
  local doms=("$PROXY_DOMAIN"); [[ "${COLLABORA:-no}" == "yes" && -n "${OFFICE_DOMAIN:-}" ]] && doms+=("$OFFICE_DOMAIN")
  for d in "${doms[@]}"; do
    if certbot --nginx -d "$d" -m "$email" --agree-tos --non-interactive --redirect --keep-until-expiring >/dev/null 2>&1; then
      ok "$(t "Zertifikat aktiv für" "Certificate active for") $d"
    else
      warn "$(t "Zertifikat für $d konnte nicht ausgestellt werden (DNS und Ports 80/443 prüfen). Details: /var/log/letsencrypt/letsencrypt.log" \
                "Certificate for $d could not be issued (check DNS and ports 80/443). Details: /var/log/letsencrypt/letsencrypt.log")"
    fi
  done
  # Erneuerung: Distro-Timer verwenden, sonst eigenen Zeitplan anlegen
  local units=""; [[ "$INIT" == "systemd" ]] && units="$(systemctl list-unit-files 2>/dev/null || true)"
  if ! grep -q '^certbot.*\.timer' <<<"$units" \
     && ! [[ -f /etc/cron.d/certbot ]]; then
    schedule_job certbot-renew "03:31" "certbot renew --quiet --deploy-hook \"nginx -s reload\"" 30 || true
  fi
}

nginx_remove_site() {
  rm -f "$(nginx_conf_file)"
  { svc_reload nginx 2>/dev/null || nginx -s reload 2>/dev/null; } || true
  unschedule_job certbot-renew
}

proxy_stop_server() {
  local name="$1"
  case "$INIT" in
    systemd) systemctl disable --now "$name" >/dev/null 2>&1 || true ;;
    openrc)  rc-service "$name" stop >/dev/null 2>&1 || true; rc-update del "$name" default >/dev/null 2>&1 || true ;;
    *)       if [[ "$name" == "caddy" ]]; then caddy stop >/dev/null 2>&1 || true; else nginx -s quit >/dev/null 2>&1 || true; fi
             sleep 1; pkill -x "$name" 2>/dev/null || true ;;
  esac
  sleep 1
  ok "$(t "Webserver gestoppt" "Web server stopped"): $name"
}

proxy_install_pkgs() {
  case "$1" in
    caddy) command -v caddy >/dev/null 2>&1 || pkg_install caddy \
             || die "$(t "Caddy ist in den Paketquellen nicht verfügbar – bitte Option nginx wählen." "Caddy is not available in the package sources – please choose nginx.")" ;;
    nginx)
      local need=(); command -v nginx >/dev/null 2>&1 || need+=(nginx)
      local plugins=""; command -v certbot >/dev/null 2>&1 && plugins="$(certbot plugins 2>/dev/null || true)"
      if ! grep -q nginx <<<"$plugins"; then
        case "$PKG" in
          apt|dnf|yum|zypper) need+=(certbot python3-certbot-nginx) ;;
          apk|pacman)         need+=(certbot certbot-nginx) ;;
          *)                  need+=(certbot) ;;
        esac
      fi
      pkg_install "${need[@]}" ;;
  esac
}

proxy_setup() {
  require_root; load_state || die "$(t "Enoiko ist nicht installiert." "Enoiko is not installed.")"
  detect_pkg_mgr; detect_init
  head1 "$(t "Reverse-Proxy mit HTTPS" "Reverse proxy with HTTPS")"
  [[ "$PROXY_TYPE" != "none" ]] && echo "  $(t "Aktuell" "Currently"): ${PROXY_TYPE} – ${PROXY_DOMAIN}"
  echo "  1) $(t "Caddy – automatisches HTTPS (empfohlen)" "Caddy – automatic HTTPS (recommended)")"
  echo "  2) nginx + Let's Encrypt (certbot)"
  echo "  3) $(t "Externer Proxy auf einem anderen Rechner (z. B. Nginx Proxy Manager, Traefik)" "External proxy on another machine (e.g. Nginx Proxy Manager, Traefik)")"
  [[ "$PROXY_TYPE" != "none" ]] && echo "  4) $(t "Proxy-Konfiguration entfernen" "Remove proxy configuration")"
  local def=1
  case "$(envd ENOIKO_PROXY "$PROXY_TYPE")" in caddy) def=1 ;; nginx) def=2 ;; external) def=3 ;; esac
  local ch; ask ch "$(t Auswahl Choice)" "$def"
  local new
  case "$ch" in
    1) new=caddy ;; 2) new=nginx ;; 3) new=external ;;
    4) [[ "$PROXY_TYPE" != "none" ]] && { proxy_remove; return 0; }; die "$(t "Ungültige Auswahl." "Invalid choice.")" ;;
    *) die "$(t "Ungültige Auswahl." "Invalid choice.")" ;;
  esac

  local dom; ask dom "$(t "Domain für Enoiko (z. B. cloud.example.com)" "Domain for Enoiko (e.g. cloud.example.com)")" "$(envd ENOIKO_DOMAIN "$PROXY_DOMAIN")"
  dom="${dom,,}"; dom="${dom#https://}"; dom="${dom#http://}"; dom="${dom%%/*}"
  valid_domain "$dom" || die "$(t "Ungültige Domain" "Invalid domain"): $dom"

  # Wechsel des Proxy-Typs: alte Seite entfernen und alten Webserver auf Wunsch stoppen
  if [[ ( "$PROXY_TYPE" == "caddy" || "$PROXY_TYPE" == "nginx" ) && "$new" != "$PROXY_TYPE" ]]; then
    if [[ "$PROXY_TYPE" == "caddy" ]]; then caddy_remove_site; else nginx_remove_site; fi
    if [[ "$new" != "external" ]] && confirm "$(t "Bisherigen Webserver ${PROXY_TYPE} stoppen und deaktivieren (Ports 80/443 werden für ${new} gebraucht)?" \
                                                 "Stop and disable the previous web server ${PROXY_TYPE} (ports 80/443 are needed for ${new})?")" y; then
      proxy_stop_server "$PROXY_TYPE"
    fi
  fi

  local email="" pip=""
  if [[ "$new" != "external" ]]; then
    getent hosts "$dom" >/dev/null 2>&1 \
      || warn "$(t "Die Domain löst (noch) nicht auf. Das Zertifikat klappt erst, wenn DNS auf diesen Server zeigt und die Ports 80/443 aus dem Internet erreichbar sind." \
                    "The domain does not resolve (yet). The certificate only works once DNS points to this server and ports 80/443 are reachable from the internet.")"
    local p; for p in 80 443; do
      if port_in_use "$p" && ! pgrep -x "$new" >/dev/null 2>&1; then
        warn "$(t "Port $p ist bereits belegt (anderer Webserver?)." "Port $p is already in use (another web server?).")"
        confirm "$(t "Trotzdem fortfahren?" "Continue anyway?")" n || die "$(t Abgebrochen. Aborted.)"
      fi
    done
    if [[ "$new" == "nginx" ]]; then
      ask email "$(t "E-Mail für Let's Encrypt (Ablaufwarnungen)" "E-mail for Let's Encrypt (expiry notices)")" "$(envd ENOIKO_ACME_EMAIL "")"
      [[ "$email" == *@* ]] || die "$(t "Für Let's Encrypt ist eine E-Mail-Adresse nötig." "Let's Encrypt requires an e-mail address.")"
    else
      ask email "$(t "E-Mail für Let's Encrypt (optional)" "E-mail for Let's Encrypt (optional)")" "$(envd ENOIKO_ACME_EMAIL "")"
    fi
  else
    ask pip "$(t "IP-Adresse des Proxy-Rechners" "IP address of the proxy machine")" "$(envd ENOIKO_PROXY_IP "")"
    [[ "$pip" =~ ^[0-9a-fA-F:.]+(/[0-9]+)?$ ]] || die "$(t "Ungültige IP-Adresse" "Invalid IP address"): $pip"
  fi

  PROXY_TYPE="$new"; PROXY_DOMAIN="$dom"; save_state

  case "$new" in
    caddy) proxy_install_pkgs caddy; caddy_apply "$email" ;;
    nginx) proxy_install_pkgs nginx; nginx_apply "$email" ;;
  esac

  # Enoiko auf den Proxy einstellen
  set_env OXICLOUD_BASE_URL "https://${dom}"
  unset_env OXICLOUD_COOKIE_SECURE
  if [[ "$new" == "external" ]]; then
    local cidr="$pip"; [[ "$cidr" == */* ]] || { [[ "$cidr" == *:* ]] && cidr+="/128" || cidr+="/32"; }
    set_env OXICLOUD_TRUST_PROXY_CIDR "$cidr"
    set_env OXICLOUD_SERVER_HOST "0.0.0.0"
  else
    set_env OXICLOUD_TRUST_PROXY_CIDR "127.0.0.0/8,::1/128"
    set_env OXICLOUD_SERVER_HOST "127.0.0.1"
  fi
  if [[ "$(get_env OXICLOUD_OIDC_ENABLED)" == "true" ]]; then
    set_env OXICLOUD_OIDC_REDIRECT_URI "https://${dom}/api/auth/oidc/callback"
    set_env OXICLOUD_OIDC_FRONTEND_URL "https://${dom}"
    warn "$(t "OIDC: die neue Callback-URL https://${dom}/api/auth/oidc/callback beim Identitätsanbieter eintragen." \
              "OIDC: register the new callback URL https://${dom}/api/auth/oidc/callback with your identity provider.")"
  fi
  [[ "$(get_env OXICLOUD_WOPI_ENABLED)" == "true" ]] && set_env OXICLOUD_WOPI_PUBLIC_BASE_URL "https://${dom}"
  svc restart; wait_healthy || true

  if [[ "$new" == "external" ]]; then
    echo
    info "$(t "Auf dem externen Proxy einrichten" "Configure on the external proxy"):"
    echo "    https://${dom}  →  http://$(primary_ip):$(enoiko_port)"
    echo "    $(t "WebSockets aktivieren, Upload-Größe unbegrenzt, Header X-Forwarded-Proto/-Host weitergeben." \
                "Enable WebSockets, unlimited upload size, pass X-Forwarded-Proto/-Host headers.")"
  elif curl -fsS --noproxy '*' --max-time 15 -o /dev/null --resolve "${dom}:443:127.0.0.1" "https://${dom}/" 2>/dev/null; then
    ok "$(t "HTTPS funktioniert – Enoiko ist erreichbar unter" "HTTPS works – Enoiko is reachable at") https://${dom}"
  else
    warn "$(t "HTTPS antwortet noch nicht. Sobald DNS und Ports stimmen, erneut 'proxy' ausführen (nginx) bzw. Caddy versucht es selbst weiter." \
              "HTTPS is not responding yet. Once DNS and ports are correct, run 'proxy' again (nginx); Caddy keeps retrying by itself.")"
    info "$(t "Enoiko ist dann erreichbar unter" "Enoiko will then be reachable at") https://${dom}"
  fi
}

proxy_remove() {
  case "$PROXY_TYPE" in caddy) caddy_remove_site ;; nginx) nginx_remove_site ;; esac
  set_env OXICLOUD_BASE_URL "http://$(primary_ip):$(enoiko_port)"
  set_env OXICLOUD_SERVER_HOST "0.0.0.0"
  unset_env OXICLOUD_TRUST_PROXY_CIDR
  [[ "$(get_env OXICLOUD_WOPI_ENABLED)" == "true" ]] && set_env OXICLOUD_WOPI_PUBLIC_BASE_URL "$(get_env OXICLOUD_BASE_URL)"
  PROXY_TYPE=none; PROXY_DOMAIN=""; save_state
  svc restart; wait_healthy || true
  ok "$(t "Proxy-Konfiguration entfernt. Installierte Pakete und Zertifikate bleiben erhalten." "Proxy configuration removed. Installed packages and certificates are kept.")"
  if [[ "${COLLABORA:-no}" == "yes" ]]; then warn "$(t "Collabora braucht HTTPS – bitte 'collabora remove' ausführen oder den Proxy neu einrichten." "Collabora needs HTTPS – run 'collabora remove' or set up the proxy again.")"; fi
}

# Nach Änderungen an Collabora die Proxy-Seiten neu schreiben
proxy_refresh() {
  case "$PROXY_TYPE" in
    caddy) caddy_apply "" ;;
    nginx)
      local email; email="$( (certbot show_account 2>/dev/null || true) | sed -nE 's/.*Email contact: *([^ ,]+).*/\1/p')"
      [[ -n "$email" ]] || ask email "$(t "E-Mail für Let's Encrypt" "E-mail for Let's Encrypt")" "$(envd ENOIKO_ACME_EMAIL "")"
      nginx_apply "$email" ;;
  esac
}

# =============================================================================
# Collabora Online (Docker) für die Office-Bearbeitung
# =============================================================================
COLLABORA_IMAGE="collabora/code:latest"
COLLABORA_NAME="enoiko-collabora"

ensure_docker() {
  if ! command -v docker >/dev/null 2>&1; then
    case "$PKG" in
      apt) pkg_install docker.io ;;
      dnf|yum) pkg_install docker 2>/dev/null || pkg_install moby-engine ;;
      *) pkg_install docker ;;
    esac
  fi
  if ! docker info >/dev/null 2>&1; then
    svc_up docker 2>/dev/null || { [[ "$INIT" == "none" ]] && (dockerd >/var/log/dockerd.log 2>&1 &); sleep 5; } || true
    local i; for i in $(seq 1 15); do docker info >/dev/null 2>&1 && break; sleep 1; done
  fi
  docker info >/dev/null 2>&1 || {
    [[ "${VIRT:-}" == "lxc" ]] && warn "$(t "Im LXC-Container braucht Docker die Optionen 'nesting=1' und 'keyctl=1' (Proxmox: Container → Optionen → Features)." \
                                         "In an LXC container Docker needs 'nesting=1' and 'keyctl=1' (Proxmox: container → Options → Features).")"
    die "$(t "Docker läuft nicht." "Docker is not running.")"
  }
}

collabora_run_container() {
  load_kv "$COLLABORA_CONF"
  local listen=loopback; [[ "$PROXY_TYPE" == "external" ]] && listen=any
  docker rm -f "$COLLABORA_NAME" >/dev/null 2>&1 || true
  docker run -d --name "$COLLABORA_NAME" --network host --restart unless-stopped --cap-add MKNOD \
    -e "aliasgroup1=http://127.0.0.1:$(enoiko_port)" \
    -e "extra_params=--o:ssl.enable=false --o:ssl.termination=true --o:net.listen=${listen} --o:server_name=${OFFICE_DOMAIN} --o:net.frame_ancestors=https://${PROXY_DOMAIN}" \
    -e "username=admin" -e "password=${COLLABORA_ADMIN_PASS}" \
    -e "dictionaries=de_DE de_AT de_CH en_GB en_US" \
    "$COLLABORA_IMAGE" >/dev/null
}

collabora_wait() {
  local i
  for i in $(seq 1 60); do
    curl -fs --noproxy '*' --max-time 3 -o /dev/null "http://127.0.0.1:9980/hosting/discovery" && { ok "$(t "Collabora antwortet." "Collabora is responding.")"; return 0; }
    sleep 3
  done
  warn "$(t "Collabora antwortet (noch) nicht. Log: docker logs ${COLLABORA_NAME}" "Collabora is not responding (yet). Log: docker logs ${COLLABORA_NAME}")"
  return 1
}

collabora_setup() {
  require_root; load_state || die "$(t "Enoiko ist nicht installiert." "Enoiko is not installed.")"
  detect_pkg_mgr; detect_init; detect_virt
  head1 "Collabora Online ($(t "Office-Bearbeitung" "office editing"))"
  [[ "$PROXY_TYPE" != "none" ]] || die "$(t "Collabora braucht HTTPS über einen Reverse-Proxy. Bitte zuerst den Befehl 'proxy' ausführen." \
                                          "Collabora needs HTTPS through a reverse proxy. Please run the 'proxy' command first.")"
  if [[ "$COLLABORA" == "yes" && "$UNATTENDED" != "yes" ]]; then
    echo "  $(t "Collabora läuft bereits unter" "Collabora is already running at") https://${OFFICE_DOMAIN}"
    echo "  1) $(t "Auf neueste Version aktualisieren" "Update to the latest version")"
    echo "  2) $(t "Office-Domain ändern" "Change office domain")"
    echo "  3) $(t "Collabora entfernen" "Remove Collabora")"
    local c; ask c "$(t Auswahl Choice)" "1"
    case "$c" in 1) collabora_update; return 0 ;; 3) collabora_remove; return 0 ;; 2) ;; *) return 0 ;; esac
  fi
  local base="$PROXY_DOMAIN"; [[ "$base" == *.*.* ]] && base="${base#*.}"
  local od; ask od "$(t "Domain für Collabora (eigene Subdomain, DNS muss auf diesen Server zeigen)" "Domain for Collabora (own subdomain, DNS must point to this server)")" \
    "$(envd ENOIKO_OFFICE_DOMAIN "${OFFICE_DOMAIN:-office.${base}}")"
  od="${od,,}"; valid_domain "$od" || die "$(t "Ungültige Domain" "Invalid domain"): $od"
  [[ "$od" != "$PROXY_DOMAIN" ]] || die "$(t "Collabora braucht eine eigene Domain." "Collabora needs its own domain.")"
  [[ "${VIRT:-}" == "lxc" ]] && info "$(t "LXC erkannt: Docker braucht im Container 'nesting=1' und 'keyctl=1'." "LXC detected: Docker needs 'nesting=1' and 'keyctl=1' in the container.")"

  ensure_docker
  OFFICE_DOMAIN="$od"
  COLLABORA_ADMIN_PASS="$( (load_kv "$COLLABORA_CONF"; printf '%s' "${COLLABORA_ADMIN_PASS:-}") )"
  [[ -n "$COLLABORA_ADMIN_PASS" ]] || COLLABORA_ADMIN_PASS="$(rand_hex 12)"
  write_kv "$COLLABORA_CONF" OFFICE_DOMAIN COLLABORA_ADMIN_PASS
  info "$(t "Lade Collabora-Image (ca. 1 GB, kann dauern) ..." "Pulling Collabora image (approx. 1 GB, may take a while) ...")"
  docker pull "$COLLABORA_IMAGE" >/dev/null
  collabora_run_container
  COLLABORA=yes; save_state
  collabora_wait || true

  if [[ "$PROXY_TYPE" == "external" ]]; then
    info "$(t "Auf dem externen Proxy zusätzlich einrichten" "Additionally configure on the external proxy"):"
    echo "    https://${OFFICE_DOMAIN}  →  http://$(primary_ip):9980  ($(t "WebSockets aktivieren" "enable WebSockets"))"
  else
    proxy_refresh
  fi

  set_env OXICLOUD_WOPI_ENABLED true
  set_env OXICLOUD_WOPI_DISCOVERY_URL "http://127.0.0.1:9980/hosting/discovery"
  set_env OXICLOUD_WOPI_PUBLIC_BASE_URL "https://${PROXY_DOMAIN}"
  set_env OXICLOUD_WOPI_BASE_URL "http://127.0.0.1:$(enoiko_port)"
  [[ -n "$(get_env OXICLOUD_WOPI_SECRET)" ]] || set_env OXICLOUD_WOPI_SECRET "$(rand_hex 32)"
  svc restart; wait_healthy || true
  ok "$(t "Collabora eingerichtet" "Collabora set up"): https://${OFFICE_DOMAIN}"
  echo "  $(t "Admin-Konsole" "Admin console"): https://${OFFICE_DOMAIN}/browser/dist/admin/admin.html"
  echo "  $(t "Benutzer: admin – Passwort steht in" "User: admin – password is stored in") ${COLLABORA_CONF}"
}

collabora_update() {
  require_root; load_state || die "$(t "Enoiko ist nicht installiert." "Enoiko is not installed.")"
  [[ "$COLLABORA" == "yes" ]] || die "$(t "Collabora ist nicht eingerichtet." "Collabora is not set up.")"
  detect_pkg_mgr; detect_init; ensure_docker
  info "$(t "Lade neueste Collabora-Version ..." "Pulling latest Collabora version ...")"
  docker pull "$COLLABORA_IMAGE" >/dev/null
  collabora_run_container
  collabora_wait || true
  docker image prune -f >/dev/null 2>&1 || true
  ok "$(t "Collabora aktualisiert." "Collabora updated.")"
}

collabora_remove() {
  require_root; load_state || die "$(t "Enoiko ist nicht installiert." "Enoiko is not installed.")"
  detect_init
  docker rm -f "$COLLABORA_NAME" >/dev/null 2>&1 || true
  if [[ "$UNATTENDED" != "yes" ]] && confirm "$(t "Collabora-Image ebenfalls löschen (spart ca. 1 GB)?" "Also delete the Collabora image (saves approx. 1 GB)?")" y; then
    docker rmi "$COLLABORA_IMAGE" >/dev/null 2>&1 || true
  fi
  COLLABORA=no; OFFICE_DOMAIN=""; save_state
  rm -f "$COLLABORA_CONF"
  if [[ "$PROXY_TYPE" == "caddy" || "$PROXY_TYPE" == "nginx" ]]; then proxy_refresh || true; fi
  set_env OXICLOUD_WOPI_ENABLED false
  unset_env OXICLOUD_WOPI_DISCOVERY_URL; unset_env OXICLOUD_WOPI_BASE_URL; unset_env OXICLOUD_WOPI_PUBLIC_BASE_URL
  svc restart; wait_healthy || true
  ok "$(t "Collabora entfernt." "Collabora removed.")"
}

# =============================================================================
# Installer selbst aktualisieren
# =============================================================================
cmd_self_update() {
  require_root
  local tmp nv
  tmp="$(mktemp)"
  info "$(t "Lade Installer von" "Downloading installer from") ${SELF_URL} ..."
  curl -fsSL --max-time 30 "$SELF_URL" -o "$tmp" || { rm -f "$tmp"; die "$(t "Download fehlgeschlagen." "Download failed.")"; }
  bash -n "$tmp" || { rm -f "$tmp"; die "$(t "Heruntergeladenes Script ist fehlerhaft." "Downloaded script is broken.")"; }
  nv="$(sed -nE 's/^SCRIPT_VERSION="([^"]+)".*/\1/p' "$tmp" | sed -n 1p)"
  [[ -n "$nv" ]] || { rm -f "$tmp"; die "$(t "Keine Versionsangabe im Script gefunden." "No version found in script.")"; }
  if ! version_gt "$nv" "$SCRIPT_VERSION" && [[ "${FORCE:-no}" != "yes" ]]; then
    rm -f "$tmp"; ok "$(t "Installer ist aktuell" "Installer is up to date") (${SCRIPT_VERSION})."; return 0
  fi
  mkdir -p "$(dirname "$SELF_INSTALL")"
  local dst; dst="$(mktemp "$(dirname "$SELF_INSTALL")/.enoiko-installer.XXXXXX")"
  cp "$tmp" "$dst"; rm -f "$tmp"; chmod 0750 "$dst"; mv -f "$dst" "$SELF_INSTALL"
  ok "$(t "Installer aktualisiert" "Installer updated"): ${SCRIPT_VERSION} → ${nv} (${SELF_INSTALL})"
}

# Vorlage für eine Antwortdatei ausgeben
cmd_example_answers() {
  cat <<'EOF'
# Antwortdatei / answer file für: enoiko-installer install --unattended --answers <datei>
# Nicht gesetzte Werte = Standard. Umgebungsvariablen haben Vorrang vor dieser Datei.
# Unset values = default. Environment variables take precedence over this file.

ENOIKO_LANG=de                    # de | en
#ENOIKO_VERSION=v0.11.0           # leer = neueste / empty = latest

# --- Server ---
ENOIKO_PORT=8086
ENOIKO_HOST=0.0.0.0
#ENOIKO_BASE_URL=http://192.168.1.10:8086   # bei Proxy automatisch https://<domain>
ENOIKO_DATA_DIR=/var/lib/enoiko
ENOIKO_QUOTA_GB=0                 # 0 = Standard (10 GB)
ENOIKO_FFMPEG=yes

# --- Datenbank / database ---
ENOIKO_DB_MODE=local              # local | external
ENOIKO_DB_NAME=enoiko
ENOIKO_DB_USER=enoiko
#ENOIKO_DB_PASS=                  # leer = zufällig (local) / empty = random (local)
#ENOIKO_DB_HOST=db.example.lan    # nur external
#ENOIKO_DB_PORT=5432

# --- SMTP (optional) ---
#ENOIKO_SMTP_HOST=smtp.example.com
#ENOIKO_SMTP_PORT=587
#ENOIKO_SMTP_TLS=starttls         # starttls | tls | none
#ENOIKO_SMTP_USER=enoiko@example.com
#ENOIKO_SMTP_PASS=
#ENOIKO_SMTP_FROM="Enoiko <noreply@example.com>"

# --- OIDC (optional) ---
#ENOIKO_OIDC_ISSUER=https://auth.example.com/application/o/enoiko/
#ENOIKO_OIDC_CLIENT_ID=
#ENOIKO_OIDC_CLIENT_SECRET=
#ENOIKO_OIDC_PROVIDER_NAME=SSO

# --- Vorhandener WOPI-Server (optional, nicht zusammen mit ENOIKO_COLLABORA) ---
#ENOIKO_WOPI_URL=https://collabora.example.com/hosting/discovery

# --- Reverse-Proxy (optional) ---
#ENOIKO_PROXY=caddy               # none | caddy | nginx | external
#ENOIKO_DOMAIN=cloud.example.com
#ENOIKO_ACME_EMAIL=admin@example.com   # Pflicht bei nginx
#ENOIKO_PROXY_IP=192.168.1.2      # nur external

# --- Collabora (optional, braucht Proxy + Docker) ---
#ENOIKO_COLLABORA=yes
#ENOIKO_OFFICE_DOMAIN=office.example.com

# --- Automatische Backups (optional) ---
#ENOIKO_BACKUP_TIME=02:43
#ENOIKO_BACKUP_WITH_DATA=no
#ENOIKO_BACKUP_KEEP=10
#ENOIKO_BACKUP_TARGET=/mnt/nas/enoiko      # Verzeichnis oder rclone-Ziel (remote:pfad)
#ENOIKO_BACKUP_REMOTE_KEEP=14

# --- Benachrichtigungen (optional) ---
#ENOIKO_NOTIFY_EMAIL=admin@example.com     # nutzt die SMTP-Daten von oben
#ENOIKO_NTFY_TOPIC=mein-enoiko-xyz
#ENOIKO_NTFY_SERVER=https://ntfy.sh
#ENOIKO_NTFY_TOKEN=
#ENOIKO_TELEGRAM_TOKEN=
#ENOIKO_TELEGRAM_CHAT=

# --- Update-Prüfung (optional) ---
#ENOIKO_UPDATE_CHECK=yes
#ENOIKO_UPDATE_TIME=05:17
#ENOIKO_AUTO_UPDATE=no
EOF
}

# Gewährleistungsausschluss (Kurzform, wird bei Installation und im Menü angezeigt)
show_disclaimer() {
  printf '%s%s%s\n' "$C_Y" "$(t "Hinweis: MIT-Lizenz – Nutzung auf eigene Gefahr, keinerlei Gewährleistung oder Haftung. Vorher Backups anlegen." \
                                  "Note: MIT license – use at your own risk, no warranty or liability of any kind. Make backups first.")" "$C_0"
}

# Lizenz ausgeben (aus dem eigenen Script-Kopf)
cmd_license() {
  local src="${BASH_SOURCE[0]:-$0}"
  [[ -r "$src" ]] || src="$SELF_INSTALL"
  if [[ -r "$src" ]]; then
    sed -n '/^#  MIT License/,/^#  SOFTWARE\.$/p' "$src" | sed -e 's/^#  //' -e 's/^#$//'
  else
    echo "MIT License – Copyright (c) 2026 roswitina"
  fi
  echo
  t "Zusätzlich gilt: Nutzung auf eigene Gefahr. Es wird keinerlei Gewährleistung oder Haftung übernommen." \
    "In addition: use at your own risk. No warranty or liability of any kind is provided."
  echo
}

# Optionale Einrichtung nach der Installation
post_install_extras() {
  local step
  run_step() {
    step="$1"; run_isolated "$step"
    (( RUN_RC == 0 )) || warn "$(t "Schritt fehlgeschlagen" "Step failed"): $step – $(t "später erneut über das Menü möglich." "can be retried later from the menu.")"
    load_state || true
  }
  head1 "$(t "Weitere Einrichtung (optional)" "Additional setup (optional)")"
  if [[ "$UNATTENDED" == "yes" ]]; then
    [[ "$(envd ENOIKO_PROXY none)" != "none" ]] && run_step proxy_setup
    [[ -n "$(envd ENOIKO_NOTIFY_EMAIL "")$(envd ENOIKO_NTFY_TOPIC "")$(envd ENOIKO_TELEGRAM_TOKEN "")" ]] && run_step notify_setup
    [[ -n "$(envd ENOIKO_BACKUP_TIME "")" ]] && run_step backup_schedule_setup
    [[ "$(yn "$(envd ENOIKO_UPDATE_CHECK no)")" == "y" ]] && run_step update_check_setup
    if [[ "$(yn "$(envd ENOIKO_COLLABORA no)")" == "y" ]]; then run_step collabora_setup; fi
  else
    confirm "$(t "Reverse-Proxy mit HTTPS einrichten (eigene Domain nötig)?" "Set up a reverse proxy with HTTPS (own domain required)?")" n && run_step proxy_setup
    confirm "$(t "Benachrichtigungen einrichten (E-Mail, ntfy, Telegram)?" "Set up notifications (e-mail, ntfy, Telegram)?")" n && run_step notify_setup
    confirm "$(t "Tägliche automatische Backups einrichten?" "Set up daily automatic backups?")" y && run_step backup_schedule_setup
    confirm "$(t "Tägliche Update-Prüfung einrichten?" "Set up a daily update check?")" y && run_step update_check_setup
    if [[ "$PROXY_TYPE" != "none" ]] && confirm "$(t "Collabora für die Office-Bearbeitung einrichten (Docker)?" "Set up Collabora for office editing (Docker)?")" n; then
      run_step collabora_setup
    fi
  fi
  return 0
}

# -----------------------------------------------------------------------------
# Befehle
# -----------------------------------------------------------------------------
cmd_install() {
  require_root
  if is_installed; then
    load_state
    warn "$(t "Enoiko ${INSTALLED_VERSION} ist bereits installiert." "Enoiko ${INSTALLED_VERSION} is already installed.")"
    echo "  $(t "Menü:                   " "Menu:                   ") enoiko-installer"
    echo "  $(t "Für ein Update:         " "To update:              ") enoiko-installer update"
    echo "  $(t "Für neue Einstellungen: " "To change settings:     ") enoiko-installer reconfigure"
    return 0
  fi
  choose_language
  detect_pkg_mgr; detect_init; detect_arch; detect_virt
  [[ "${IN_MENU:-no}" == "yes" ]] || { head1 "Enoiko Installer ${SCRIPT_VERSION}"; show_disclaimer; }
  info "System: $(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-Linux}") | $(t Umgebung Environment): ${VIRT} | Init: ${INIT} | Arch: ${TRIPLE%%-*}"
  check_memory
  if is_dietpi; then
    info "$(t "DietPi erkannt." "DietPi detected.")"
  fi
  if [[ "$VIRT" == "lxc" && "$INIT" == "systemd" ]]; then
    info "$(t "LXC erkannt: falls der Dienst wegen Sandbox-Optionen nicht startet, im Proxmox-Container 'nesting=1' aktivieren." \
              "LXC detected: if the service fails to start due to sandbox options, enable 'nesting=1' on the Proxmox container.")"
  fi
  ensure_base_tools
  resolve_version
  info "$(t "Zu installierende Version" "Version to install"): ${TAG}"
  [[ "$UNATTENDED" == "yes" ]] && info "$(t "Unbeaufsichtigte Installation – es wird nichts gefragt." "Unattended installation – no questions are asked.")"

  DATA_DIR="$DEFAULT_DATA_DIR"
  # DietPi: Benutzerdaten gehören nach /mnt/dietpi_userdata (oft externe Festplatte statt SD-Karte)
  if is_dietpi && [[ -d "$DIETPI_USERDATA" ]]; then
    DATA_DIR="${DIETPI_USERDATA}/enoiko"
    info "$(t "Vorschlag für das Datenverzeichnis: ${DATA_DIR} (DietPi-Benutzerdaten)" "Suggested data directory: ${DATA_DIR} (DietPi user data)")"
  fi
  configure_interactive yes
  check_disk "$DATA_DIR"

  head1 "Installation"
  create_user_and_dirs
  if [[ "$DB_MODE" == "local" ]]; then
    install_local_postgres
    setup_local_db
  else
    command -v psql >/dev/null 2>&1 || pkg_install postgresql-client 2>/dev/null || pkg_install postgresql 2>/dev/null || true
  fi
  test_db_connection

  download_release
  install_release_files
  write_env yes
  INSTALLED_VERSION="$VERSION"; INSTALLED_AT="$(date -Is)"
  save_state
  write_start_script
  write_service
  install_self || true
  svc start
  wait_healthy || true
  run_isolated do_backup no

  post_install_extras
  load_state || true

  head1 "$(t Fertig Done)"
  ok "$(t "Enoiko ${VERSION} ist installiert." "Enoiko ${VERSION} is installed.")"
  echo
  echo "  $(t "Aufruf im Browser:  " "Open in browser:    ") $(get_env OXICLOUD_BASE_URL)"
  echo "                       → $(t "Beim ersten Aufruf das Admin-Konto anlegen." "Create the admin account on first visit.")"
  echo "  $(t "Konfiguration:      " "Configuration:      ") ${ENV_FILE}"
  echo "  $(t "Startscript:        " "Start script:       ") ${START_SCRIPT} {start|stop|restart|status|logs}"
  echo "  Backups:             ${BACKUP_DIR}"
  echo "  $(t "Daten:              " "Data:               ") ${DATA_DIR}"
  echo "  $(t "Verwaltung (Menü):  " "Management (menu):  ") enoiko-installer"
  if [[ "$DB_MODE" == "local" ]]; then
    echo "  $(t "DB-Passwort:        " "DB password:        ") $(t "steht in" "stored in") ${ENV_FILE} (OXICLOUD_DB_CONNECTION_STRING)"
  fi
  echo
}

cmd_update() {
  require_root
  is_installed || die "$(t "Enoiko ist nicht installiert. Zuerst:" "Enoiko is not installed. First run:") $0 install"
  load_state; detect_pkg_mgr; detect_init; detect_arch
  ensure_base_tools
  resolve_version
  if [[ "$VERSION" == "$INSTALLED_VERSION" && -z "${WANT_VERSION:-}" ]]; then
    ok "$(t "Enoiko ist aktuell" "Enoiko is up to date") (${INSTALLED_VERSION})."; return 0
  fi
  info "Update: ${INSTALLED_VERSION} → ${VERSION}"
  confirm "$(t "Update durchführen?" "Run the update?")" y || die "$(t Abgebrochen. Aborted.)"
  do_backup no
  download_release
  local prev="$INSTALLED_VERSION"
  svc stop || true
  install_release_files
  INSTALLED_VERSION="$VERSION"; save_state
  write_start_script; write_service
  svc start
  if ! wait_healthy; then
    warn "$(t "Neue Version startet nicht sauber." "New version does not start cleanly.")"
    if [[ -d "${OPT_DIR}/${prev}" ]] && confirm "$(t "Auf ${prev} zurückwechseln? (DB-Migrationen werden NICHT zurückgerollt)" "Switch back to ${prev}? (DB migrations are NOT rolled back)")" "$([[ "$UNATTENDED" == yes ]] && echo y || echo n)"; then
      svc stop || true
      ln -sfn "${OPT_DIR}/${prev}" "${OPT_DIR}/current"
      INSTALLED_VERSION="$prev"; save_state; svc start
      warn "$(t "Binary zurückgesetzt. Bei DB-Problemen:" "Binary rolled back. For DB problems:") $0 restore ($(t "Backup von vor dem Update" "backup taken before the update"))"
    fi
    exit 1
  fi
  ok "$(t "Update auf ${VERSION} abgeschlossen. Neue Variablen ggf. in" "Update to ${VERSION} completed. Check for new variables in") ${OPT_DIR}/current/example.env"
}

cmd_reconfigure() {
  require_root
  is_installed || die "$(t "Enoiko ist nicht installiert." "Enoiko is not installed.")"
  load_state; detect_pkg_mgr; detect_init
  DB_PASS=""; CHANGE_LOCAL_DB=no
  cp -a "$ENV_FILE" "${BACKUP_DIR}/env-$(date +%Y%m%d-%H%M%S).bak"
  configure_interactive no
  if [[ "$CHANGE_LOCAL_DB" == "yes" ]]; then setup_local_db; fi
  if [[ -n "$DB_PASS" ]]; then test_db_connection; fi
  write_env no
  save_state
  svc restart; wait_healthy || true
}

cmd_status() {
  load_state || die "$(t "Enoiko ist nicht installiert." "Enoiko is not installed.")"
  head1 "Enoiko Status"
  echo "  $(t "Installiert:  " "Installed:    ") ${INSTALLED_VERSION} (${TRIPLE})"
  echo "  Binary:        $("$BIN_LINK" --version 2>/dev/null | head -n1)"
  echo "  Init:          ${INIT}$(is_dietpi && echo " (DietPi)")"
  echo "  $(t "Datenbank:    " "Database:     ") ${DB_MODE} – ${DB_USER}@${DB_HOST}:${DB_PORT}/${DB_NAME}"
  echo "  $(t "Daten:        " "Data:         ") ${DATA_DIR} ($(du -sh "$DATA_DIR" 2>/dev/null | cut -f1))"
  echo "  URL:           $(get_env OXICLOUD_BASE_URL)"
  echo "  Backups:       $(find "$BACKUP_DIR" -maxdepth 1 -name 'enoiko-backup-*.tar.gz' 2>/dev/null | wc -l) in ${BACKUP_DIR}"
  echo "  $(t "Sprache:      " "Language:     ") ${UI_LANG}"
  echo "  Proxy:         ${PROXY_TYPE}${PROXY_DOMAIN:+ – https://${PROXY_DOMAIN}}"
  echo "  Collabora:     ${COLLABORA}${OFFICE_DOMAIN:+ – https://${OFFICE_DOMAIN}}"
  load_backup_conf; load_update_conf; load_notify
  echo "  $(t "Auto-Backup:  " "Auto backup:  ") $(job_status backup)${BACKUP_TIME:+, $(t Ziel target): ${BACKUP_TARGET_TYPE}${BACKUP_TARGET:+ ${BACKUP_TARGET}}, $(t "mit Daten" "with data"): ${BACKUP_WITH_DATA}}"
  echo "  $(t "Update-Check: " "Update check: ") $(job_status update-check)${UPDATE_TIME:+, auto-update: ${AUTO_UPDATE}}"
  local ch; ch="$(notify_channels)"
  echo "  $(t "Meldungen:    " "Notifications:") ${ch:-$(t aus off)}"
  local latest; latest="$(latest_tag 2>/dev/null || true)"
  if [[ -n "$latest" ]]; then
    echo "  $(t "Neuestes Release:" "Latest release:  ") ${latest}$([[ "${latest#v}" != "$INSTALLED_VERSION" ]] && echo "  → $(t "Update verfügbar" "update available")")"
  fi
  echo
  "$START_SCRIPT" status || true
}

cmd_uninstall() {
  require_root
  load_state || { [[ -x "$BIN_LINK" || -d "$OPT_DIR" ]] || die "$(t "Enoiko ist nicht installiert." "Enoiko is not installed.")"; }
  detect_init
  DATA_DIR="${DATA_DIR:-$DEFAULT_DATA_DIR}"
  head1 "$(t "Enoiko deinstallieren" "Uninstall Enoiko")"
  confirm "$(t "Enoiko wirklich deinstallieren?" "Really uninstall Enoiko?")" n || die "$(t Abgebrochen. Aborted.)"

  if [[ -f "$STATE_FILE" ]] && confirm "$(t "Vorher ein letztes Backup (Config + DB) anlegen?" "Create a final backup (config + DB) first?")" y; then
    run_isolated do_backup no
    (( RUN_RC == 0 )) || warn "$(t "Backup fehlgeschlagen." "Backup failed.")"
  fi

  unschedule_job backup; unschedule_job update-check
  if [[ "${COLLABORA:-no}" == "yes" ]] && confirm "$(t "Collabora-Container und -Image entfernen?" "Remove the Collabora container and image?")" y; then
    docker rm -f "$COLLABORA_NAME" >/dev/null 2>&1 || true; docker rmi "$COLLABORA_IMAGE" >/dev/null 2>&1 || true
    ok "$(t "Collabora entfernt." "Collabora removed.")"
  fi
  if [[ "${PROXY_TYPE:-none}" == "caddy" || "${PROXY_TYPE:-none}" == "nginx" ]] \
     && confirm "$(t "Proxy-Konfiguration für Enoiko entfernen (Webserver-Paket bleibt)?" "Remove the Enoiko proxy configuration (web server package stays)?")" y; then
    if [[ "$PROXY_TYPE" == "caddy" ]]; then caddy_remove_site; else nginx_remove_site; fi
    ok "$(t "Proxy-Konfiguration entfernt." "Proxy configuration removed.")"
  fi

  info "$(t "Stoppe Dienst ..." "Stopping service ...")"
  if [[ -x "$START_SCRIPT" ]]; then "$START_SCRIPT" stop >/dev/null 2>&1 || true; fi
  case "$INIT" in
    systemd) systemctl disable --now "$SVC_NAME" >/dev/null 2>&1 || true
             rm -f "$SYSTEMD_UNIT"; systemctl daemon-reload ;;
    openrc)  rc-service "$SVC_NAME" stop >/dev/null 2>&1 || true
             rc-update del "$SVC_NAME" default >/dev/null 2>&1 || true; rm -f "$OPENRC_INIT" ;;
  esac
  pkill -u "$SVC_USER" -f "$BIN_LINK" 2>/dev/null || true

  rm -f "$BIN_LINK" "$SELF_INSTALL"; rm -rf "$OPT_DIR" "$RUN_DIR"
  ok "$(t "Programmdateien und Dienst entfernt." "Program files and service removed.")"

  local del_data=no
  if [[ -d "$DATA_DIR" ]] && confirm "$(t "Alle Benutzerdaten in ${DATA_DIR} LÖSCHEN? (unwiderruflich)" "DELETE all user data in ${DATA_DIR}? (irreversible)")" n; then
    rm -rf "$DATA_DIR"; del_data=yes; ok "$(t "Daten gelöscht." "Data deleted.")"
  else
    info "$(t "Daten bleiben erhalten" "Data is kept"): ${DATA_DIR}"
  fi

  if [[ "${DB_MODE:-}" == "local" ]] && id postgres >/dev/null 2>&1 \
     && confirm "$(t "Datenbank '${DB_NAME}' und Rolle '${DB_USER}' LÖSCHEN? (unwiderruflich)" "DELETE database '${DB_NAME}' and role '${DB_USER}'? (irreversible)")" n; then
    psql_su "-c \"drop database if exists \\\"${DB_NAME}\\\"\"" || warn "$(t "DB konnte nicht gelöscht werden." "Could not drop database.")"
    psql_su "-c \"drop role if exists \\\"${DB_USER}\\\"\"" || warn "$(t "Rolle konnte nicht gelöscht werden." "Could not drop role.")"
    local hba; hba="$(psql_su "-c 'show hba_file'" 2>/dev/null || true)"
    if [[ -f "$hba" ]]; then
      sed -i '/# enoiko-installer BEGIN/,/# enoiko-installer END/d' "$hba"
      psql_su "-c 'select pg_reload_conf()'" >/dev/null 2>&1 || true
    fi
    ok "$(t "Datenbank entfernt. (PostgreSQL selbst bleibt installiert.)" "Database removed. (PostgreSQL itself stays installed.)")"
  fi

  echo
  echo "  $(t "Was soll mit ${CONF_DIR} passieren?" "What should happen to ${CONF_DIR}?")"
  echo "  1) $(t "Alles behalten (Config + Backups)" "Keep everything (config + backups)")"
  echo "  2) $(t "Nur Backups behalten, Config löschen" "Keep backups only, delete config")"
  echo "  3) $(t "Komplett löschen" "Delete completely")"
  local c; ask c "$(t Auswahl Choice)" "2"
  case "$c" in
    3) rm -rf "$CONF_DIR"; ok "$(t "${CONF_DIR} gelöscht." "${CONF_DIR} deleted.")" ;;
    2) find "$CONF_DIR" -mindepth 1 -maxdepth 1 ! -name backups -exec rm -rf {} +
       ok "$(t "Config gelöscht, Backups liegen in" "Config deleted, backups kept in") ${BACKUP_DIR}" ;;
    *) info "$(t "${CONF_DIR} bleibt erhalten." "${CONF_DIR} is kept.")" ;;
  esac

  if [[ "$del_data" == "yes" ]] && id "$SVC_USER" >/dev/null 2>&1; then
    userdel "$SVC_USER" 2>/dev/null || deluser "$SVC_USER" 2>/dev/null || true
    ok "$(t "Systembenutzer '${SVC_USER}' entfernt." "System user '${SVC_USER}' removed.")"
    if [[ -d "$CONF_DIR" ]]; then chown root:root "$CONF_DIR"; fi
  fi
  if [[ -d "$LOG_DIR" ]]; then rm -rf "$LOG_DIR"; fi
  ok "$(t "Enoiko wurde deinstalliert." "Enoiko has been uninstalled.")"
}

# Sprache einer bestehenden Installation ändern
cmd_language() {
  require_root
  load_state || die "$(t "Enoiko ist nicht installiert." "Enoiko is not installed.")"
  if [[ -z "$LANG_FORCED" ]]; then UI_LANG=""; choose_language; fi
  save_state
  write_start_script
  ok "$(t "Sprache gespeichert: Deutsch" "Language saved: English")"
}

# Interaktives Hauptmenü (Aufruf ohne Befehl)
menu_run() {  # Befehl im Menü ausführen; Fehler beenden nur diesen Befehl, nicht das Menü
  run_isolated "$@"
  (( RUN_RC == 0 )) || warn "$(t "Aktion nicht erfolgreich abgeschlossen." "Action did not complete successfully.")"
  load_state >/dev/null 2>&1 || true
  if [[ "$UNATTENDED" != "yes" ]]; then printf '\n%s' "$(t "Weiter mit Enter …" "Press Enter to continue …")"; IFS= read -r _ <"$IN" || true; fi
}

cmd_menu() {
  load_state >/dev/null 2>&1 || true
  choose_language
  IN_MENU=yes
  echo; show_disclaimer
  while true; do
    head1 "Enoiko Installer ${SCRIPT_VERSION}"
    if is_installed; then
      echo "  $(t "Installiert" "Installed"): Enoiko ${INSTALLED_VERSION}  |  $(get_env OXICLOUD_BASE_URL)"
      echo
      echo "   1) Update"
      echo "   2) $(t "Einstellungen ändern (reconfigure)" "Change settings (reconfigure)")"
      echo "   3) Backup ($(t "Config + DB" "config + DB"))"
      echo "   4) Backup ($(t "inkl. Daten" "incl. data"))"
      echo "   5) $(t "Backup wiederherstellen" "Restore backup")"
      echo "   6) Status"
      echo "   7) $(t "Reverse-Proxy / HTTPS" "Reverse proxy / HTTPS")  [$([[ "$PROXY_TYPE" == none ]] && t aus off || echo "$PROXY_TYPE")]"
      echo "   8) $(t "Collabora (Office-Bearbeitung)" "Collabora (office editing)")  [$([[ "$COLLABORA" == yes ]] && t an on || t aus off)]"
      echo "   9) $(t "Automatische Backups" "Automatic backups")  [$(job_status backup)]"
      echo "  10) $(t "Benachrichtigungen" "Notifications")  [$(load_notify; c="$(notify_channels)"; echo "${c:-$(t aus off)}")]"
      echo "  11) $(t "Update-Prüfung" "Update check")  [$(job_status update-check)]"
      echo "  12) $(t "Installer aktualisieren" "Update installer")"
      echo "  13) $(t "Sprache ändern" "Change language")"
      echo "  14) $(t "Deinstallieren" "Uninstall")"
      echo "   0) $(t "Beenden" "Exit")"
      local c; ask c "$(t Auswahl Choice)" "0"
      case "$c" in
        1)  menu_run cmd_update ;;
        2)  menu_run cmd_reconfigure ;;
        3)  menu_run do_backup no ;;
        4)  menu_run do_backup yes ;;
        5)  menu_run do_restore "" ;;
        6)  menu_run cmd_status ;;
        7)  menu_run proxy_setup ;;
        8)  menu_run collabora_setup ;;
        9)  menu_run backup_schedule_setup ;;
        10) menu_run notify_setup ;;
        11) menu_run update_check_setup ;;
        12) menu_run cmd_self_update ;;
        13) menu_run cmd_language ;;
        14) run_isolated cmd_uninstall; return 0 ;;
        *)  return 0 ;;
      esac
    else
      echo "  1) $(t "Enoiko installieren" "Install Enoiko")"
      echo "  0) $(t "Beenden" "Exit")"
      local c; ask c "$(t Auswahl Choice)" "1"
      case "$c" in
        1) cmd_install; return 0 ;;
        *) return 0 ;;
      esac
    fi
  done
}

usage() {
  if [[ "$UI_LANG" == "en" ]]; then
  cat <<EOF
Enoiko Installer ${SCRIPT_VERSION}

Usage: $(basename "$0") [command] [options]

Commands:
  (none)                    Interactive menu
  install                   First installation
  update                    Update Enoiko to the latest release (with backup)
  reconfigure               Ask for settings again and update .env
  backup [--with-data]      Backup to ${BACKUP_DIR}
  restore [file]            Restore a backup
  status                    Show status
  proxy                     Set up / change / remove reverse proxy with HTTPS
  collabora [setup|update|remove]  Collabora Online for office editing (Docker)
  backup-schedule           Set up automatic daily backups (incl. NAS / rclone)
  notify [test]             Set up notifications (e-mail, ntfy, Telegram)
  update-check              Set up daily update check / auto update
  check-update              Check for a new Enoiko version now
  self-update [--force]     Update this installer from ${SELF_URL}
  example-answers           Print an answer-file template for unattended installs
  language                  Change installer language
  uninstall                 Remove Enoiko
  license                   Show license (MIT) and disclaimer

Options:
  --unattended, -y          No questions: use defaults / ENOIKO_* values
  --answers FILE            Answer file with ENOIKO_* values (implies --unattended)
  --lang de|en              Installer language (also: ENOIKO_LANG)
  --version vX.Y.Z          Specific Enoiko version (install/update)

Examples:
  sudo $(basename "$0")                                         # menu
  sudo $(basename "$0") example-answers > answers.env
  sudo $(basename "$0") install --answers answers.env           # unattended

MIT license – use at your own risk, no warranty or liability of any kind.
EOF
  else
  cat <<EOF
Enoiko Installer ${SCRIPT_VERSION}

Verwendung: $(basename "$0") [befehl] [optionen]

Befehle:
  (keiner)                  Interaktives Menü
  install                   Erstinstallation
  update                    Enoiko auf neuestes Release aktualisieren (mit Backup)
  reconfigure               Einstellungen erneut abfragen und .env anpassen
  backup [--with-data]      Backup nach ${BACKUP_DIR}
  restore [datei]           Backup wiederherstellen
  status                    Status anzeigen
  proxy                     Reverse-Proxy mit HTTPS einrichten / ändern / entfernen
  collabora [setup|update|remove]  Collabora Online für Office-Bearbeitung (Docker)
  backup-schedule           Tägliche automatische Backups (auch NAS / rclone)
  notify [test]             Benachrichtigungen einrichten (E-Mail, ntfy, Telegram)
  update-check              Tägliche Update-Prüfung / Auto-Update einrichten
  check-update              Jetzt nach neuer Enoiko-Version suchen
  self-update [--force]     Diesen Installer aktualisieren von ${SELF_URL}
  example-answers           Vorlage einer Antwortdatei für unbeaufsichtigte Installation
  language                  Sprache des Installers ändern
  uninstall                 Enoiko entfernen
  license                   Lizenz (MIT) und Gewährleistungsausschluss anzeigen

Optionen:
  --unattended, -y          Keine Rückfragen: Standardwerte / ENOIKO_*-Werte nutzen
  --answers DATEI           Antwortdatei mit ENOIKO_*-Werten (schaltet --unattended ein)
  --lang de|en              Sprache des Installers (auch: ENOIKO_LANG)
  --version vX.Y.Z          Bestimmte Enoiko-Version (install/update)

Beispiele:
  sudo $(basename "$0")                                         # Menü
  sudo $(basename "$0") example-answers > antworten.env
  sudo $(basename "$0") install --answers antworten.env         # unbeaufsichtigt

MIT-Lizenz – Nutzung auf eigene Gefahr, keinerlei Gewährleistung oder Haftung.
EOF
  fi
}

# Nur eine Instanz gleichzeitig (z. B. Backup-Zeitplan während eines Updates)
# PID-Datei statt flock: ein offener Lock-Deskriptor würde an gestartete Dienste
# (Enoiko, Caddy, cron …) vererbt und die Sperre dauerhaft blockieren.
LOCK_FILE="/run/enoiko-installer.pid"
LOCK_HELD="no"
acquire_lock() {
  mkdir -p "$(dirname "$LOCK_FILE")" 2>/dev/null || true
  local op=""
  [[ -f "$LOCK_FILE" ]] && op="$(cat "$LOCK_FILE" 2>/dev/null || true)"
  if [[ "$op" =~ ^[0-9]+$ && "$op" != "$$" ]] && kill -0 "$op" 2>/dev/null \
     && grep -qaE 'enoiko-installer|/dev/fd/' "/proc/${op}/cmdline" 2>/dev/null; then
    die "$(t "Der Installer läuft bereits (PID ${op}, z. B. ein geplantes Backup). Bitte später erneut versuchen." \
             "The installer is already running (PID ${op}, e.g. a scheduled backup). Please try again later.")"
  fi
  echo "$$" >"$LOCK_FILE"; LOCK_HELD="yes"
}

# -----------------------------------------------------------------------------
# Main
# -----------------------------------------------------------------------------
main() {
  local cmd="" with_data=no arg2="" show_help=no
  WANT_VERSION=""; FORCE=no
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --version)        WANT_VERSION="${2:-}"; shift 2 ;;
      --version=*)      WANT_VERSION="${1#*=}"; shift ;;
      --lang)           LANG_FORCED="$(normalize_lang "${2:-}")"; [[ -n "$LANG_FORCED" ]] || die "--lang de|en"; shift 2 ;;
      --lang=*)         LANG_FORCED="$(normalize_lang "${1#*=}")"; [[ -n "$LANG_FORCED" ]] || die "--lang de|en"; shift ;;
      --answers)        ANSWERS_FILE="${2:-}"; UNATTENDED=yes; shift 2 ;;
      --answers=*)      ANSWERS_FILE="${1#*=}"; UNATTENDED=yes; shift ;;
      --unattended|-y|--yes) UNATTENDED=yes; shift ;;
      --scheduled)      SCHEDULED=yes; UNATTENDED=yes; shift ;;
      --with-data)      with_data=yes; shift ;;
      --force)          FORCE=yes; shift ;;
      -h|--help|help)   show_help=yes; shift ;;
      -*)               die "Unknown option / Unbekannte Option: $1" ;;
      *)                if [[ -z "$cmd" ]]; then cmd="$1"; else arg2="$1"; fi; shift ;;
    esac
  done
  [[ -n "$ANSWERS_FILE" ]] && load_answers "$ANSWERS_FILE"
  [[ -z "$WANT_VERSION" && -n "${ENOIKO_VERSION:-}" ]] && WANT_VERSION="$ENOIKO_VERSION"
  [[ -z "$LANG_FORCED" && -n "${ENOIKO_LANG:-}" ]] && LANG_FORCED="$(normalize_lang "$ENOIKO_LANG")"
  UI_LANG="$LANG_FORCED"
  if [[ -z "$UI_LANG" && -r "$STATE_FILE" ]]; then
    UI_LANG="$(sed -nE 's/^UI_LANG="?([a-z]+)"?$/\1/p' "$STATE_FILE" | sed -n 1p)"
  fi
  if [[ -z "$UI_LANG" && ( -n "$cmd" || "$UNATTENDED" == "yes" ) && "$cmd" != "install" ]]; then UI_LANG="$(lang_from_locale)"; fi
  if [[ "$show_help" == "yes" ]]; then UI_LANG="${UI_LANG:-$(lang_from_locale)}"; usage; exit 0; fi
  # Lokale Backup-Aufbewahrung aus dem Backup-Zeitplan übernehmen
  if [[ -r "$BACKUP_CONF" ]]; then BACKUP_KEEP="$( (load_kv "$BACKUP_CONF"; echo "${BACKUP_LOCAL_KEEP:-$BACKUP_KEEP}") )"; fi

  case "$cmd" in
    ""|install|update|reconfigure|backup|restore|uninstall|check-update|proxy|collabora|backup-schedule|update-check) acquire_lock ;;
  esac

  case "$cmd" in
    "")              cmd_menu ;;
    install)         cmd_install ;;
    update)          cmd_update ;;
    reconfigure)     cmd_reconfigure ;;
    backup)          require_root; detect_init
                     if [[ "$SCHEDULED" == "yes" ]]; then cmd_backup_scheduled; else do_backup "$with_data"; fi ;;
    restore)         require_root; detect_init; do_restore "$arg2" ;;
    status)          cmd_status ;;
    proxy)           proxy_setup ;;
    collabora)       case "${arg2:-setup}" in
                       setup) collabora_setup ;; update) collabora_update ;; remove) collabora_remove ;;
                       *) usage; exit 1 ;;
                     esac ;;
    backup-schedule) backup_schedule_setup ;;
    notify)          case "${arg2:-setup}" in test) require_root; notify_test ;; *) notify_setup ;; esac ;;
    update-check)    update_check_setup ;;
    check-update)    cmd_check_update ;;
    self-update)     cmd_self_update ;;
    example-answers) cmd_example_answers ;;
    license)         UI_LANG="${UI_LANG:-$(lang_from_locale)}"; cmd_license ;;
    language)        cmd_language ;;
    uninstall)       cmd_uninstall ;;
    *)               UI_LANG="${UI_LANG:-$(lang_from_locale)}"; usage; exit 1 ;;
  esac
}
main "$@"
