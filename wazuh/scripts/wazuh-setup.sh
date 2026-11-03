#!/usr/bin/env bash
# Erster Start von Wazuh (single-node) auf dem SOC-Server.
#
#   1. prüft .env (Passwörter gesetzt und gültig)
#   2. erzeugt die TLS-Zertifikate (einmalig)
#   3. erzeugt internal_users.yml mit Passwort-Hashes für admin und kibanaserver
#   4. startet die Container
#
# Aufruf aus dem Ordner wazuh/:   ./scripts/wazuh-setup.sh
set -euo pipefail

cd "$(dirname "$0")/.."

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m OK\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31mFEHLER:\033[0m %s\n' "$*" >&2; exit 1; }

# --- 1. .env prüfen -----------------------------------------------------------
info "Prüfe .env"
[[ -f .env ]] || fail ".env fehlt. Zuerst: cp .env.example .env && nano .env"
chmod 600 .env
set -a
# shellcheck disable=SC1091
source ./.env
set +a

for var in WAZUH_VERSION INDEXER_HEAP INDEXER_PASSWORD DASHBOARD_PASSWORD API_PASSWORD; do
  [[ -n "${!var:-}" ]] || fail "$var ist in .env nicht gesetzt."
done

check_password() {
  local name=$1 pw=$2
  [[ $pw != Bitte-Aendern* ]]                 || fail "$name: Beispiel-Passwort aus .env.example ändern."
  (( ${#pw} >= 12 && ${#pw} <= 64 ))          || fail "$name: muss 12 bis 64 Zeichen lang sein."
  [[ $pw =~ ^[A-Za-z0-9.*+_!@%=-]+$ ]]        || fail "$name: nur Buchstaben, Ziffern und . * + _ ! @ % = - erlaubt."
  [[ $pw =~ [A-Z] ]]                          || fail "$name: braucht mindestens einen Großbuchstaben."
  [[ $pw =~ [a-z] ]]                          || fail "$name: braucht mindestens einen Kleinbuchstaben."
  [[ $pw =~ [0-9] ]]                          || fail "$name: braucht mindestens eine Ziffer."
  [[ $pw =~ [.*+_!@%=-] ]]                    || fail "$name: braucht mindestens ein Sonderzeichen."
}
check_password INDEXER_PASSWORD   "$INDEXER_PASSWORD"
check_password DASHBOARD_PASSWORD "$DASHBOARD_PASSWORD"
check_password API_PASSWORD       "$API_PASSWORD"
[[ $INDEXER_PASSWORD != "$DASHBOARD_PASSWORD" && $INDEXER_PASSWORD != "$API_PASSWORD" \
   && $DASHBOARD_PASSWORD != "$API_PASSWORD" ]] || fail "Bitte drei unterschiedliche Passwörter verwenden."
ok "Passwörter gültig"

[[ $(cat /proc/sys/vm/max_map_count) -ge 262144 ]] \
  || fail "vm.max_map_count ist zu klein (siehe docs/02-host-vorbereitung.md, Abschnitt 7)."

# --- 2. Zertifikate -----------------------------------------------------------
# Der Generator setzt den Zertifikats-Ordner auf "nur root" (chmod 500) –
# deshalb wird mit sudo geprüft (fragt ggf. nach dem Passwort).
CERT_DIR=config/wazuh_indexer_ssl_certs
CERT_FILES=(root-ca.pem root-ca-manager.pem admin.pem admin-key.pem
            wazuh.indexer.pem wazuh.indexer-key.pem wazuh.manager.pem wazuh.manager-key.pem
            wazuh.dashboard.pem wazuh.dashboard-key.pem)
certs_complete() {
  local f
  for f in "${CERT_FILES[@]}"; do
    sudo test -f "$CERT_DIR/$f" || return 1
  done
}

if certs_complete; then
  ok "Zertifikate vorhanden – werden nicht neu erzeugt"
else
  info "Erzeuge Zertifikate"
  docker compose -f generate-indexer-certs.yml run --rm generator
  certs_complete || fail "Zertifikate unvollständig. Prüfen mit: sudo ls -l $CERT_DIR"
  ok "Zertifikate erzeugt in $CERT_DIR/"
fi

# --- 3. internal_users.yml ----------------------------------------------------
if docker volume inspect wazuh_wazuh-indexer-data >/dev/null 2>&1; then
  info "Hinweis: Die Datenbank wurde schon einmal gestartet."
  echo "     Geänderte Passwörter in internal_users.yml werden dann NICHT automatisch übernommen"
  echo "     (dafür braucht es securityadmin – siehe docs/03-wazuh.md)."
fi

info "Erzeuge Passwort-Hashes (lädt beim ersten Mal das Indexer-Image, kann dauern)"
make_hash() {
  docker run --rm -e JAVA_HOME=/usr/share/wazuh-indexer/jdk \
    "wazuh/wazuh-indexer:${WAZUH_VERSION}" \
    bash /usr/share/wazuh-indexer/plugins/opensearch-security/tools/hash.sh -p "$1" 2>/dev/null \
    | grep -E '^\$2[aby]\$' | tail -n1
}
admin_hash=$(make_hash "$INDEXER_PASSWORD")
kibana_hash=$(make_hash "$DASHBOARD_PASSWORD")
[[ -n $admin_hash && -n $kibana_hash ]] || fail "Hash-Erzeugung fehlgeschlagen."

sed -e "s|__ADMIN_HASH__|${admin_hash}|" \
    -e "s|__KIBANASERVER_HASH__|${kibana_hash}|" \
    config/wazuh_indexer/internal_users.yml.template > config/wazuh_indexer/internal_users.yml
chmod 644 config/wazuh_indexer/internal_users.yml
ok "config/wazuh_indexer/internal_users.yml erzeugt"

# --- 4. Starten ---------------------------------------------------------------
info "Erzeuge Manager-Konfiguration"
./scripts/render-config.sh

info "Starte Wazuh"
docker compose up -d

ip=$(hostname -I | awk '{print $1}')
cat <<EOF

$(ok "Wazuh startet.")
    Der erste Start dauert einige Minuten (Datenbank wird eingerichtet).
    Status:     docker compose ps
    Logs:       docker compose logs -f wazuh.dashboard

    Dashboard:  https://${ip}
    Benutzer:   admin
    Passwort:   INDEXER_PASSWORD aus .env

    Der Browser warnt vor dem Zertifikat (selbst erstellt) – das ist normal.
EOF
