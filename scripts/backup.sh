#!/usr/bin/env bash
# Backup des SOC-Servers: alles, was NICHT im Git-Repo steht und für eine Wiederherstellung
# gebraucht wird – Geheimnisse, Zertifikate, Agent-Registrierungen, AdGuard-Einstellungen.
#
#   sudo ./scripts/backup.sh                  Backup jetzt erstellen
#   sudo ./scripts/backup.sh --with-shuffle   zusätzlich die Shuffle-Datenbank (Workflows);
#                                             Shuffle ist dafür ca. 1 Minute gestoppt
#   sudo ./scripts/backup.sh --install-timer  tägliches Backup um 03:15 einrichten
#
# Ziel: /srv/backup/soc/soc-backup-<datum>.tar.gz (nur für root lesbar), die letzten 7 bleiben.
# Das Archiv enthält Passwörter und private Schlüssel → nur verschlüsselt außer Haus lagern.
set -euo pipefail

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m OK\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31mFEHLER:\033[0m %s\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || fail "Bitte mit sudo ausführen."

repo=$(cd "$(dirname "$0")/.." && pwd)
dest=${BACKUP_DIR:-/srv/backup/soc}
keep=${BACKUP_KEEP:-7}

# --- Timer einrichten ---------------------------------------------------------------------
if [[ ${1:-} == --install-timer ]]; then
  cat > /etc/systemd/system/soc-backup.service <<EOF
[Unit]
Description=Backup des Homelab-SOC
Requires=docker.service
After=docker.service

[Service]
Type=oneshot
ExecStart=${repo}/scripts/backup.sh
EOF
  cat > /etc/systemd/system/soc-backup.timer <<'EOF'
[Unit]
Description=Tägliches Backup des Homelab-SOC

[Timer]
OnCalendar=*-*-* 03:15:00
Persistent=true

[Install]
WantedBy=timers.target
EOF
  systemctl daemon-reload
  systemctl enable --now soc-backup.timer
  ok "Timer eingerichtet:"
  systemctl list-timers soc-backup.timer --no-pager
  exit 0
fi

with_shuffle=no
[[ ${1:-} == --with-shuffle ]] && with_shuffle=yes

stamp=$(date +%F_%H%M)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/files" "$work/volumes" "$dest"
chmod 700 "$dest"

# --- 1. Dateien, die nicht im Repo stehen -------------------------------------------------
info "Sichere Konfiguration und Geheimnisse"
for f in wazuh/.env shuffle/.env suricata/.env adguard/.env \
         wazuh/config/wazuh_indexer_ssl_certs \
         wazuh/config/wazuh_indexer/internal_users.yml; do
  if [[ -e $repo/$f ]]; then
    (cd "$repo" && cp -a --parents "$f" "$work/files/")
    echo "    $f"
  fi
done
if [[ -d /srv/adguardhome/conf ]]; then
  mkdir -p "$work/files/srv/adguardhome"
  cp -a /srv/adguardhome/conf "$work/files/srv/adguardhome/"
  echo "    /srv/adguardhome/conf"
fi

# --- 2. Docker-Volumes des Wazuh-Managers -------------------------------------------------
# wazuh_etc enthält u. a. client.keys (Registrierung aller Agents) und die Gruppen-Konfiguration.
info "Sichere Wazuh-Manager-Daten"
for vol in wazuh_wazuh_etc wazuh_wazuh_api_configuration wazuh_wazuh_var_multigroups \
           wazuh_wazuh_integrations wazuh_wazuh_active_response; do
  if mp=$(docker volume inspect -f '{{.Mountpoint}}' "$vol" 2>/dev/null); then
    tar -C "$mp" -czf "$work/volumes/${vol}.tar.gz" .
    echo "    $vol"
  fi
done

# --- 3. Shuffle-Datenbank (optional) ------------------------------------------------------
if [[ $with_shuffle == yes ]]; then
  info "Sichere Shuffle-Datenbank (Shuffle wird kurz gestoppt)"
  if mp=$(docker volume inspect -f '{{.Mountpoint}}' shuffle_shuffle-database 2>/dev/null); then
    (cd "$repo/shuffle" && docker compose stop backend opensearch >/dev/null)
    tar -C "$mp" -czf "$work/volumes/shuffle_shuffle-database.tar.gz" . || true
    (cd "$repo/shuffle" && docker compose start opensearch backend >/dev/null)
    echo "    shuffle_shuffle-database"
  else
    echo "    (Shuffle-Datenbank nicht gefunden – übersprungen)"
  fi
fi

# --- 4. Archiv schreiben und alte Backups löschen -----------------------------------------
cat > "$work/INFO.txt" <<EOF
Homelab-SOC Backup
Erstellt:  $(date -Is)
Rechner:   $(hostname)
Repo:      ${repo} @ $(git -C "$repo" rev-parse --short HEAD 2>/dev/null || echo unbekannt)
Shuffle:   ${with_shuffle}
Wiederherstellen: siehe docs/09-absichern-backup.md
EOF

archive="$dest/soc-backup-${stamp}.tar.gz"
tar -C "$work" -czf "$archive" .
chmod 600 "$archive"
ok "Backup erstellt: $archive ($(du -h "$archive" | cut -f1))"

mapfile -t old < <(ls -1t "$dest"/soc-backup-*.tar.gz 2>/dev/null | tail -n +$((keep + 1)))
if (( ${#old[@]} > 0 )); then
  rm -f -- "${old[@]}"
  ok "${#old[@]} alte(s) Backup(s) gelöscht – behalten werden die letzten ${keep}"
fi
