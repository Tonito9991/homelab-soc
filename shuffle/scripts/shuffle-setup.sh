#!/usr/bin/env bash
# Erster Start von Shuffle auf dem SOC-Server.
#
#   1. prüft .env (Datenbank-Passwort gesetzt und stark genug)
#   2. erzeugt den Verschlüsselungsschlüssel, falls leer
#   3. legt die Ordner für Apps und Dateien an
#   4. startet die Container
#
# Aufruf aus dem Ordner shuffle/:   ./scripts/shuffle-setup.sh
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

pw=${SHUFFLE_OPENSEARCH_PASSWORD:-}
[[ $pw != Bitte-Aendern* ]]            || fail "SHUFFLE_OPENSEARCH_PASSWORD: Beispiel-Passwort ändern."
(( ${#pw} >= 12 && ${#pw} <= 64 ))     || fail "SHUFFLE_OPENSEARCH_PASSWORD: 12 bis 64 Zeichen."
[[ $pw =~ ^[A-Za-z0-9.*+_!@%=-]+$ ]]   || fail "SHUFFLE_OPENSEARCH_PASSWORD: nur Buchstaben, Ziffern und . * + _ ! @ % = -"
[[ $pw =~ [A-Z] && $pw =~ [a-z] && $pw =~ [0-9] && $pw =~ [.*+_!@%=-] ]] \
  || fail "SHUFFLE_OPENSEARCH_PASSWORD: braucht Groß-, Kleinbuchstaben, Ziffer und Sonderzeichen."
ok "Datenbank-Passwort gültig"

[[ $(cat /proc/sys/vm/max_map_count) -ge 262144 ]] \
  || fail "vm.max_map_count ist zu klein (siehe docs/02-host-vorbereitung.md, Abschnitt 7)."

# --- 2. Verschlüsselungsschlüssel ---------------------------------------------
if [[ -z ${SHUFFLE_ENCRYPTION_MODIFIER:-} ]]; then
  key=$(head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n')
  sed -i "s|^SHUFFLE_ENCRYPTION_MODIFIER=.*|SHUFFLE_ENCRYPTION_MODIFIER=${key}|" .env
  ok "SHUFFLE_ENCRYPTION_MODIFIER erzeugt und in .env gespeichert – bitte sicher aufbewahren"
else
  ok "SHUFFLE_ENCRYPTION_MODIFIER vorhanden"
fi

# --- 3. Ordner ----------------------------------------------------------------
mkdir -p shuffle-apps shuffle-files
ok "Ordner shuffle-apps/ und shuffle-files/ bereit"

# --- 4. Starten ---------------------------------------------------------------
info "Starte Shuffle (lädt beim ersten Mal mehrere GB Images)"
docker compose up -d

ip=$(hostname -I | awk '{print $1}')
cat <<EOF

$(ok "Shuffle startet.")
    Der erste Start dauert einige Minuten (Datenbank, App-Download).
    Status:     docker compose ps
    Logs:       docker compose logs -f backend

    Oberfläche: http://${ip}:3001   (oder https://${ip}:3443)
    Beim ersten Aufruf legst du dein Admin-Konto an – es gibt KEIN Standard-Passwort.
EOF
