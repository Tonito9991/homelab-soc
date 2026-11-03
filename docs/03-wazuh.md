# Schritt 3 – Wazuh starten

Ziel: Wazuh (Manager, Indexer, Dashboard) läuft auf dem Orange Pi, das Dashboard ist vom
Mac aus im Browser erreichbar – mit **eigenen Passwörtern** statt der Standard-Passwörter.

## Wie Wazuh aufgebaut ist

```
                          Orange Pi (Docker)
        ┌──────────────────────────────────────────────────────┐
Agents ─┼─► 1514/1515 ─► wazuh.manager   analysiert Logs mit     │
Router ─┼─► 514/udp   ─►                 Regeln → erzeugt Alarme │
        │                      │ (Filebeat, verschlüsselt)        │
        │                      ▼                                  │
        │                wazuh.indexer   Datenbank: speichert     │
        │                (nur intern)    Alarme + Ereignisse      │
        │                      ▲                                  │
Browser ┼─► 443 ─────────► wazuh.dashboard   Weboberfläche        │
        └──────────────────────────────────────────────────────┘
```

| Container | Aufgabe | Port nach außen |
|---|---|---|
| `wazuh.manager` | Herzstück: empfängt Daten der Agents, wendet ~4000 Erkennungsregeln an, erzeugt Alarme, steuert Active Response | 1514, 1515, 514/udp, 55000 |
| `wazuh.indexer` | Datenbank (OpenSearch) für alle Alarme und Ereignisse | **keiner** – nur intern erreichbar |
| `wazuh.dashboard` | Weboberfläche zum Suchen, Analysieren, Verwalten | 443 |

Die drei Container sprechen **verschlüsselt (TLS)** miteinander. Dafür werden beim ersten
Start eigene Zertifikate erzeugt.

## Die drei Passwörter

| Variable in `.env` | Benutzer | Wofür |
|---|---|---|
| `INDEXER_PASSWORD` | `admin` | **Dein Login im Dashboard** + Manager schreibt damit in die Datenbank |
| `DASHBOARD_PASSWORD` | `kibanaserver` | Dashboard liest damit aus der Datenbank (intern) |
| `API_PASSWORD` | `wazuh-wui` | Dashboard steuert damit den Manager (intern) |

Die Original-Konfiguration von Wazuh enthält **öffentlich bekannte Standard-Passwörter**
und Demo-Benutzer. In diesem Repo sind sie entfernt; das Setup-Script startet nur mit
eigenen, gültigen Passwörtern.

**Regeln:** 12–64 Zeichen, je mindestens ein Groß-/Kleinbuchstabe, eine Ziffer und ein
Sonderzeichen aus `. * + _ ! @ % = -`. Keine Leerzeichen, Anführungszeichen, `$ & | \ #`.
Drei **verschiedene** Passwörter. Am besten im Passwort-Manager erzeugen und speichern.

## Was im Repo liegt

```
wazuh/
├── docker-compose.yml                  die drei Container
├── generate-indexer-certs.yml          erzeugt die TLS-Zertifikate
├── .env.example                        Vorlage für Version, RAM und Passwörter
├── scripts/wazuh-setup.sh              erster Start (prüft, erzeugt, startet)
├── scripts/apply-config.sh             Änderungen aus Repo / .env einspielen
├── scripts/render-config.sh            setzt die Manager-Konfiguration zusammen (wird automatisch aufgerufen)
└── config/
    ├── certs.yml                       welche Zertifikate erzeugt werden
    ├── wazuh_cluster/wazuh_manager.conf          Manager-Konfiguration (ossec.conf)
    ├── wazuh_indexer/wazuh.indexer.yml           Datenbank-Konfiguration
    ├── wazuh_indexer/internal_users.yml.template Datenbank-Benutzer (ohne Hashes)
    └── wazuh_dashboard/opensearch_dashboards.yml Dashboard-Konfiguration
```

Nicht im Repo (stehen in `.gitignore`, weil geheim): `.env`, die Zertifikate und die
erzeugte `internal_users.yml`.

---

## 3.1 Repo auf den Orange Pi holen

```bash
sudo apt install -y git
cd ~
git clone https://github.com/tonito9991/homelab-soc.git
cd homelab-soc
git checkout claude/awesome-goldberg-j77gnl
```

> Ist das Repo **privat**, fragt `git` nach Benutzername und Passwort. Als Passwort
> funktioniert dann nur ein **GitHub-Token** (GitHub → Settings → Developer settings →
> Personal access tokens → Fine-grained, nur Lesezugriff auf dieses Repo).

Später holst du Änderungen mit:

```bash
cd ~/homelab-soc && git pull
```

## 3.2 Passwörter festlegen

```bash
cd ~/homelab-soc/wazuh
cp .env.example .env
nano .env
```

Die drei Zeilen `…_PASSWORD=Bitte-Aendern-…` durch eigene Passwörter ersetzen.
Speichern mit `Strg+O`, `Enter`, beenden mit `Strg+X`.

## 3.3 Setup-Script starten

```bash
./scripts/wazuh-setup.sh
```

Das Script

1. prüft die Passwörter in `.env` (und bricht mit einer klaren Meldung ab, wenn etwas nicht passt),
2. erzeugt die TLS-Zertifikate in `config/wazuh_indexer_ssl_certs/`,
3. erzeugt `config/wazuh_indexer/internal_users.yml` mit den verschlüsselten Passwörtern (Hashes),
4. erzeugt die Manager-Konfiguration (`wazuh_manager.local.conf`) und startet die Container.

Beim ersten Mal werden die Images heruntergeladen (ca. 2–3 GB) – das dauert je nach
Internetverbindung einige Minuten.

## 3.4 Warten und prüfen

```bash
docker compose ps
```

Alle drei Container sollten `Up` / `running` sein. Der **erste Start dauert 2–5 Minuten**,
weil die Datenbank eingerichtet wird.

Logs beobachten (beenden mit `Strg+C`):

```bash
docker compose logs -f wazuh.dashboard
docker compose logs -f wazuh.indexer
docker compose logs -f wazuh.manager
```

RAM-Verbrauch ansehen:

```bash
docker stats --no-stream
```

## 3.5 Dashboard öffnen

Auf dem Mac im Browser: **`https://<IP-des-Orange-Pi>`** (z. B. `https://192.168.2.3`)

- Die Warnung „Verbindung nicht privat / Zertifikat ungültig“ ist normal – das Zertifikat
  ist selbst erstellt. „Erweitert“ → „Trotzdem fortfahren“.
- Login: Benutzer **`admin`**, Passwort = **`INDEXER_PASSWORD`** aus `.env`.
- Meldet das Dashboard „Wazuh dashboard server is not ready yet“: 1–2 Minuten warten, neu laden.

## Fertig, wenn …

- [ ] `docker compose ps` zeigt drei laufende Container
- [ ] Dashboard ist unter `https://<IP>` erreichbar
- [ ] Login mit `admin` + eigenem Passwort klappt
- [ ] Login mit dem alten Standard-Passwort `SecretPassword` klappt **nicht**
- [ ] Im Dashboard unter „Server management → Status“ läuft der Manager

Weiter mit Schritt 4: Agents anbinden (Orange Pi selbst, Acer, HP, Router).

---

## Probleme und Lösungen

### Indexer startet nicht / startet ständig neu

```bash
docker compose logs wazuh.indexer | tail -50
```

- `max virtual memory areas vm.max_map_count [65530] is too low` →
  [Schritt 2b, Abschnitt 7](02-host-vorbereitung.md#7-kernel-einstellung-für-wazuh) nachholen.
- `OutOfMemoryError` → in `.env` `INDEXER_HEAP` prüfen (2g), `./scripts/apply-config.sh`.

### Dashboard: „Invalid username or password“ oder „not ready“

- Erster Start: einige Minuten warten.
- Benutzer ist `admin`, Passwort ist `INDEXER_PASSWORD` (nicht `API_PASSWORD`).

### Dashboard zeigt „API connection error“

Verbindung Dashboard → Manager klappt nicht. Meist läuft der Manager noch nicht fertig an:

```bash
docker compose logs wazuh.manager | tail -50
```

### Hash-Erzeugung im Setup-Script schlägt fehl

```bash
source .env
docker run --rm -e JAVA_HOME=/usr/share/wazuh-indexer/jdk wazuh/wazuh-indexer:$WAZUH_VERSION \
  bash /usr/share/wazuh-indexer/plugins/opensearch-security/tools/hash.sh -p 'Test-Passwort-1'
```

Ausgabe an mich schicken.

### Alles zurücksetzen (⚠️ löscht alle Wazuh-Daten)

Nur in der Einrichtungsphase sinnvoll, z. B. wenn der erste Start schiefging:

```bash
docker compose down -v
sudo rm -rf config/wazuh_indexer_ssl_certs config/wazuh_indexer/internal_users.yml
./scripts/wazuh-setup.sh
```

---

## Passwörter später ändern

Nach dem ersten Start liegen die Passwörter in der Datenbank. Eine Änderung in `.env`
allein reicht dann nicht:

1. Neue Passwörter in `.env` eintragen.
2. Neue `internal_users.yml` erzeugen und in die Datenbank laden:

   ```bash
   ./scripts/wazuh-setup.sh    # erzeugt internal_users.yml neu und startet die Container neu
   docker compose exec wazuh.indexer bash -c '
     export JAVA_HOME=/usr/share/wazuh-indexer/jdk
     C=/usr/share/wazuh-indexer/config
     bash /usr/share/wazuh-indexer/plugins/opensearch-security/tools/securityadmin.sh \
       -f $C/opensearch-security/internal_users.yml -t internalusers \
       -icl -nhnv -cacert $C/certs/root-ca.pem -cert $C/certs/admin.pem -key $C/certs/admin-key.pem'
   docker compose up -d --force-recreate
   ```

3. Wurde `API_PASSWORD` geändert: Die Dashboard-Einstellung liegt im Volume
   `wazuh_wazuh-dashboard-config` und muss einmal neu erzeugt werden:

   ```bash
   docker compose down
   docker volume rm wazuh_wazuh-dashboard-config
   docker compose up -d
   ```

## Nützliche Befehle

| Befehl (im Ordner `wazuh/`) | Wirkung |
|---|---|
| `docker compose ps` | Status der Container |
| `docker compose logs -f <container>` | Logs live ansehen |
| `docker compose restart` | alle Container neu starten |
| `docker compose down` | stoppen (Daten bleiben erhalten) |
| `docker compose up -d` | starten |
| `./scripts/apply-config.sh` | Änderungen aus dem Repo (nach `git pull`) oder aus `.env` einspielen |
| `docker stats --no-stream` | CPU/RAM pro Container |
