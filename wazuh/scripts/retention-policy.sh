#!/usr/bin/env bash
# Legt in der Wazuh-Datenbank (Indexer) eine Aufbewahrungsrichtlinie an:
# Tages-Indizes mit Alarmen und Statistiken werden nach RETENTION_DAYS (aus .env, Standard 90)
# automatisch gelöscht. Die Schwachstellen-Übersicht (wazuh-states-*) bleibt unberührt.
#
# Aufruf aus dem Ordner wazuh/ (Wazuh muss laufen):   ./scripts/retention-policy.sh
# Kann beliebig oft ausgeführt werden, z. B. nach Änderung von RETENTION_DAYS.
set -euo pipefail

cd "$(dirname "$0")/.."

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m OK\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31mFEHLER:\033[0m %s\n' "$*" >&2; exit 1; }

[[ -f .env ]] || fail ".env fehlt."
set -a
# shellcheck disable=SC1091
source ./.env
set +a

days=${RETENTION_DAYS:-90}
[[ $days =~ ^[0-9]+$ && $days -ge 7 ]] || fail "RETENTION_DAYS muss eine Zahl ab 7 sein."

POLICY=homelab-retention
PATTERNS='"wazuh-alerts-*", "wazuh-archives-*", "wazuh-monitoring-*", "wazuh-statistics-*"'

# Ruft die Indexer-API im Container auf (Passwort nur als Umgebungsvariable, nicht in der Prozessliste)
api() {
  docker compose exec -T -e PW="$INDEXER_PASSWORD" wazuh.indexer \
    bash -c 'curl -sk -u "admin:$PW" -H "Content-Type: application/json" "$@"' _ "$@"
}

api -o /dev/null -w '%{http_code}' https://localhost:9200 | grep -q 200 \
  || fail "Indexer nicht erreichbar (läuft Wazuh? stimmt INDEXER_PASSWORD?)."

policy_json=$(cat <<EOF
{
  "policy": {
    "description": "Homelab: Wazuh-Tagesindizes nach ${days} Tagen löschen",
    "default_state": "hot",
    "states": [
      {
        "name": "hot",
        "actions": [],
        "transitions": [ { "state_name": "delete", "conditions": { "min_index_age": "${days}d" } } ]
      },
      {
        "name": "delete",
        "actions": [ { "delete": {} } ],
        "transitions": []
      }
    ],
    "ism_template": [ { "index_patterns": [ ${PATTERNS} ], "priority": 100 } ]
  }
}
EOF
)

# --- 1. Richtlinie anlegen oder aktualisieren -------------------------------------------
existing=$(api "https://localhost:9200/_plugins/_ism/policies/${POLICY}")
if [[ $existing == *'"_seq_no"'* ]]; then
  seq=$(grep -o '"_seq_no":[0-9]*' <<<"$existing" | head -1 | cut -d: -f2)
  term=$(grep -o '"_primary_term":[0-9]*' <<<"$existing" | head -1 | cut -d: -f2)
  info "Aktualisiere Richtlinie '${POLICY}' (${days} Tage)"
  result=$(api -X PUT "https://localhost:9200/_plugins/_ism/policies/${POLICY}?if_seq_no=${seq}&if_primary_term=${term}" -d @- <<<"$policy_json")
else
  info "Lege Richtlinie '${POLICY}' an (${days} Tage)"
  result=$(api -X PUT "https://localhost:9200/_plugins/_ism/policies/${POLICY}" -d @- <<<"$policy_json")
fi
[[ $result == *'"_id"'* ]] || fail "Richtlinie nicht gespeichert: $result"
ok "Richtlinie gespeichert – gilt automatisch für alle NEUEN Tagesindizes"

# --- 2. Auf bereits vorhandene Indizes anwenden -----------------------------------------
target='wazuh-alerts-*,wazuh-archives-*,wazuh-monitoring-*,wazuh-statistics-*'
info "Wende Richtlinie auf vorhandene Indizes an"
added=$(api -X POST "https://localhost:9200/_plugins/_ism/add/${target}" -d "{\"policy_id\": \"${POLICY}\"}")
changed=$(api -X POST "https://localhost:9200/_plugins/_ism/change_policy/${target}" -d "{\"policy_id\": \"${POLICY}\"}")
echo "    neu verwaltet:  $(grep -o '"updated_indices":[0-9]*' <<<"$added" | cut -d: -f2 || echo 0)"
echo "    aktualisiert:   $(grep -o '"updated_indices":[0-9]*' <<<"$changed" | cut -d: -f2 || echo 0)"

info "Wazuh-Indizes (Größe, Anzahl Dokumente):"
api "https://localhost:9200/_cat/indices/wazuh-*?v&s=index&h=index,docs.count,store.size"
