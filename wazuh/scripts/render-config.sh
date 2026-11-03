#!/usr/bin/env bash
# Erzeugt config/wazuh_cluster/wazuh_manager.local.conf (wird in den Manager eingebunden)
# aus der Vorlage config/wazuh_cluster/wazuh_manager.conf plus geheimen Werten aus .env:
#
#   SHUFFLE_HOOK_URL     → Integration Wazuh → Shuffle (Schritt 6), nur wenn gesetzt
#   SHUFFLE_ALERT_LEVEL  → ab welchem Level Alarme an Shuffle gehen (Standard 10)
#   AR_WHITELIST         → IPs/Netze, die Active Response nie sperrt (Schritt 7)
#
# Wird von wazuh-setup.sh und apply-config.sh aufgerufen.
set -euo pipefail

cd "$(dirname "$0")/.."

[[ -f .env ]] || { echo "FEHLER: .env fehlt." >&2; exit 1; }
set -a
# shellcheck disable=SC1091
source ./.env
set +a

src=config/wazuh_cluster/wazuh_manager.conf
dst=config/wazuh_cluster/wazuh_manager.local.conf

if [[ -d $dst ]]; then
  echo "FEHLER: $dst ist ein Ordner (Docker hat ihn angelegt, weil die Datei fehlte)." >&2
  echo "        Beheben: docker compose down && sudo rmdir $dst && ./scripts/apply-config.sh" >&2
  exit 1
fi

{
  echo "<!-- AUTOMATISCH ERZEUGT von scripts/render-config.sh – nicht bearbeiten, Änderungen in wazuh_manager.conf -->"
  cat "$src"

  if [[ -n ${AR_WHITELIST:-} ]]; then
    echo ""
    echo "<!-- Schritt 7: diese IPs werden von Active Response nie gesperrt (AR_WHITELIST) -->"
    echo "<ossec_config>"
    echo "  <global>"
    for ip in $AR_WHITELIST; do
      [[ $ip =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}(/[0-9]{1,2})?$ ]] \
        || { echo "FEHLER: AR_WHITELIST enthält keine gültige IP/CIDR: $ip" >&2; exit 1; }
      echo "    <white_list>${ip}</white_list>"
    done
    echo "  </global>"
    echo "</ossec_config>"
  fi

  if [[ -n ${SHUFFLE_HOOK_URL:-} ]]; then
    [[ $SHUFFLE_HOOK_URL =~ ^https?://[A-Za-z0-9._:/-]+$ ]] \
      || { echo "FEHLER: SHUFFLE_HOOK_URL sieht nicht wie eine Webhook-URL aus." >&2; exit 1; }
    level=${SHUFFLE_ALERT_LEVEL:-10}
    [[ $level =~ ^[0-9]+$ ]] || { echo "FEHLER: SHUFFLE_ALERT_LEVEL muss eine Zahl sein." >&2; exit 1; }
    cat <<EOF

<!-- Schritt 6: Alarme ab Level ${level} an Shuffle senden -->
<ossec_config>
  <integration>
    <name>shuffle</name>
    <hook_url>${SHUFFLE_HOOK_URL}</hook_url>
    <level>${level}</level>
    <alert_format>json</alert_format>
  </integration>
</ossec_config>
EOF
  fi
} > "$dst.tmp"

# In die bestehende Datei schreiben (gleiche Inode), damit die Einbindung in Docker
# auch bei laufendem Container auf die neue Version zeigt.
cat "$dst.tmp" > "$dst"
rm -f "$dst.tmp"

if [[ -n ${SHUFFLE_HOOK_URL:-} ]]; then
  echo " OK $dst erzeugt (mit Shuffle-Integration ab Level ${SHUFFLE_ALERT_LEVEL:-10})"
else
  echo " OK $dst erzeugt (ohne Shuffle-Integration)"
fi
