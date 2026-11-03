#!/usr/bin/env bash
# Spielt Änderungen aus dem Repo (und aus .env) in das laufende Wazuh ein:
#
#   1. erzeugt die Manager-Konfiguration neu (render-config.sh)
#   2. docker compose up -d   (übernimmt Änderungen an docker-compose.yml)
#   3. startet den Manager neu (lädt ossec.conf, eigene Regeln und Listen neu)
#
# Typischer Ablauf nach einer Änderung im Repo:
#   cd ~/homelab-soc && git pull && cd wazuh && ./scripts/apply-config.sh
#
# Die Agent-Gruppen (agent-groups/) werden separat mit ./scripts/agent-groups.sh verteilt.
set -euo pipefail

cd "$(dirname "$0")/.."

./scripts/render-config.sh

was_running=$(docker compose ps --status running -q wazuh.manager 2>/dev/null || true)

docker compose up -d

if [[ -n $was_running ]]; then
  docker compose restart wazuh.manager
fi

printf '\033[1;32m OK\033[0m Konfiguration eingespielt. Der Manager braucht ca. 1 Minute bis er wieder bereit ist.\n'
echo "    Fehler prüfen: docker compose logs wazuh.manager | grep -iE 'error|critical' | tail"
