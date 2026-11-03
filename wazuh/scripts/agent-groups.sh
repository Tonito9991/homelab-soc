#!/usr/bin/env bash
# Legt die Agent-Gruppen (linux, windows) im Wazuh-Manager an und lädt deren
# zentrale Konfiguration aus agent-groups/<gruppe>/agent.conf hoch.
#
# Aufruf aus dem Ordner wazuh/ (Wazuh muss laufen):   ./scripts/agent-groups.sh
# Kann beliebig oft ausgeführt werden – z. B. nach jeder Änderung an einer agent.conf.
set -euo pipefail

cd "$(dirname "$0")/.."

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m OK\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31mFEHLER:\033[0m %s\n' "$*" >&2; exit 1; }

mgr() { docker compose exec -T wazuh.manager "$@"; }

mgr true 2>/dev/null || fail "Der Container wazuh.manager läuft nicht (docker compose ps)."

for dir in agent-groups/*/; do
  group=$(basename "$dir")
  conf="$dir/agent.conf"
  [[ -f $conf ]] || continue

  # Anlegen schlägt fehl, wenn die Gruppe schon existiert – danach zählt nur, dass sie da ist.
  if mgr /var/ossec/bin/agent_groups -a -g "$group" -q >/dev/null 2>&1; then
    ok "Gruppe '$group' angelegt"
  fi
  mgr test -d "/var/ossec/etc/shared/${group}" || fail "Gruppe '$group' konnte nicht angelegt werden."

  info "Lade $conf hoch"
  docker compose cp "$conf" "wazuh.manager:/var/ossec/etc/shared/${group}/agent.conf"
  mgr chown wazuh:wazuh "/var/ossec/etc/shared/${group}/agent.conf"
  mgr chmod 660 "/var/ossec/etc/shared/${group}/agent.conf"
  mgr /var/ossec/bin/verify-agent-conf -f "/var/ossec/etc/shared/${group}/agent.conf" \
    || fail "agent.conf der Gruppe '$group' enthält einen Fehler."
  ok "Gruppe '$group' aktuell – Agents übernehmen die Änderung innerhalb weniger Minuten"
done

info "Gruppen im Manager:"
mgr /var/ossec/bin/agent_groups -l
