#!/usr/bin/env bash
# Erzeugt aus der Vorlage config/wazuh_cluster/wazuh_manager.conf plus geheimen Werten
# aus .env die Dateien, die in den Manager eingebunden werden:
#
#   config/wazuh_cluster/wazuh_manager.local.conf   (→ ossec.conf)
#   config/wazuh_cluster/authd.pass                 (→ Passwort für die Agent-Anmeldung)
#
# Werte aus .env:
#   SHUFFLE_HOOK_URL      → Integration Wazuh → Shuffle (Schritt 6), nur wenn gesetzt
#   SHUFFLE_ALERT_LEVEL   → ab welchem Level Alarme an Shuffle gehen (Standard 10)
#   AR_WHITELIST          → IPs/Netze, die Active Response nie sperrt (Schritt 7)
#   ENROLLMENT_PASSWORD   → neue Agents brauchen dieses Passwort (Schritt 9), nur wenn gesetzt
#   WAZUH_CLUSTER_KEY     → ersetzt den öffentlich bekannten Beispiel-Schlüssel (Schritt 9);
#                           wird automatisch erzeugt und in .env gespeichert, wenn leer
#
# Wird von wazuh-setup.sh und apply-config.sh aufgerufen.
set -euo pipefail

cd "$(dirname "$0")/.."

fail() { echo "FEHLER: $*" >&2; exit 1; }

[[ -f .env ]] || fail ".env fehlt."
set -a
# shellcheck disable=SC1091
source ./.env
set +a

src=config/wazuh_cluster/wazuh_manager.conf
dst=config/wazuh_cluster/wazuh_manager.local.conf
pass_file=config/wazuh_cluster/authd.pass

for f in "$dst" "$pass_file"; do
  if [[ -d $f ]]; then
    echo "FEHLER: $f ist ein Ordner (Docker hat ihn angelegt, weil die Datei fehlte)." >&2
    echo "        Beheben: docker compose down && sudo rmdir $f && ./scripts/apply-config.sh" >&2
    exit 1
  fi
done

# --- Cluster-Schlüssel (Cluster ist deaktiviert, der Beispielwert soll trotzdem weg) --------
if [[ -z ${WAZUH_CLUSTER_KEY:-} ]]; then
  WAZUH_CLUSTER_KEY=$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')
  if grep -q '^WAZUH_CLUSTER_KEY=' .env; then
    sed -i "s|^WAZUH_CLUSTER_KEY=.*|WAZUH_CLUSTER_KEY=${WAZUH_CLUSTER_KEY}|" .env
  else
    printf '\nWAZUH_CLUSTER_KEY=%s\n' "$WAZUH_CLUSTER_KEY" >> .env
  fi
  echo " OK WAZUH_CLUSTER_KEY erzeugt und in .env gespeichert"
fi
[[ $WAZUH_CLUSTER_KEY =~ ^[0-9a-f]{32}$ ]] || fail "WAZUH_CLUSTER_KEY muss aus 32 Zeichen 0-9/a-f bestehen."

# --- Passwort für die Agent-Anmeldung ----------------------------------------------------
use_password=no
if [[ -n ${ENROLLMENT_PASSWORD:-} ]]; then
  (( ${#ENROLLMENT_PASSWORD} >= 12 )) || fail "ENROLLMENT_PASSWORD: mindestens 12 Zeichen."
  [[ $ENROLLMENT_PASSWORD =~ ^[A-Za-z0-9.*+_!@%=-]+$ ]] \
    || fail "ENROLLMENT_PASSWORD: nur Buchstaben, Ziffern und . * + _ ! @ % = -"
  use_password=yes
fi
printf '%s' "${ENROLLMENT_PASSWORD:-}" > "$pass_file"
chmod 600 "$pass_file"

# --- ossec.conf zusammensetzen -------------------------------------------------------------
{
  echo "<!-- AUTOMATISCH ERZEUGT von scripts/render-config.sh – nicht bearbeiten, Änderungen in wazuh_manager.conf -->"
  sed -e "s|<key>aa093264ef885029653eea20dfcf51ae</key>|<key>${WAZUH_CLUSTER_KEY}</key>|" \
      -e "s|<use_password>no</use_password>|<use_password>${use_password}</use_password>|" \
      "$src"

  if [[ -n ${AR_WHITELIST:-} ]]; then
    echo ""
    echo "<!-- Schritt 7: diese IPs werden von Active Response nie gesperrt (AR_WHITELIST) -->"
    echo "<ossec_config>"
    echo "  <global>"
    for ip in $AR_WHITELIST; do
      [[ $ip =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}(/[0-9]{1,2})?$ ]] \
        || fail "AR_WHITELIST enthält keine gültige IP/CIDR: $ip"
      echo "    <white_list>${ip}</white_list>"
    done
    echo "  </global>"
    echo "</ossec_config>"
  fi

  if [[ -n ${SHUFFLE_HOOK_URL:-} ]]; then
    [[ $SHUFFLE_HOOK_URL =~ ^https?://[A-Za-z0-9._:/-]+$ ]] \
      || fail "SHUFFLE_HOOK_URL sieht nicht wie eine Webhook-URL aus."
    level=${SHUFFLE_ALERT_LEVEL:-10}
    [[ $level =~ ^[0-9]+$ ]] || fail "SHUFFLE_ALERT_LEVEL muss eine Zahl sein."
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

grep -q "<key>${WAZUH_CLUSTER_KEY}</key>" "$dst.tmp" \
  || { rm -f "$dst.tmp"; fail "Cluster-Schlüssel in der Vorlage nicht gefunden (wurde wazuh_manager.conf geändert?)."; }

# In die bestehende Datei schreiben (gleiche Inode), damit die Einbindung in Docker
# auch bei laufendem Container auf die neue Version zeigt.
cat "$dst.tmp" > "$dst"
rm -f "$dst.tmp"

echo " OK $dst erzeugt"
echo "    Shuffle-Integration: $([[ -n ${SHUFFLE_HOOK_URL:-} ]] && echo "ab Level ${SHUFFLE_ALERT_LEVEL:-10}" || echo aus)"
echo "    AR-Whitelist:        ${AR_WHITELIST:-(keine zusätzlichen IPs)}"
echo "    Agent-Anmeldung:     $([[ $use_password == yes ]] && echo "mit Passwort" || echo "ohne Passwort")"
