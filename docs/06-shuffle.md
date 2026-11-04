# Schritt 6 – Shuffle: Alarme anreichern und aufs Handy schicken

Ziel: Wichtige Wazuh-Alarme (ab Level 10) landen automatisch als **Telegram-Nachricht**
auf deinem Handy – optional angereichert mit einer Bewertung der Angreifer-IP.

> **Voraussetzung:** Wazuh läuft, Agents sind verbunden ([Schritt 4](04-agents.md)),
> die eigenen Regeln aus [Schritt 5](05-erkennung.md) sind eingespielt.

## Was ist SOAR – und was macht Shuffle?

**SOAR** = *Security Orchestration, Automation and Response*. In Firmen-SOCs kommen
täglich Hunderte Alarme an. SOAR-Werkzeuge erledigen die Routinearbeit automatisch:

- Alarm **anreichern** (Ist diese IP bekannt bösartig? Wem gehört das Gerät?)
- **benachrichtigen** (Chat, E-Mail, Ticket)
- **reagieren** (IP sperren, Benutzer deaktivieren, Gerät isolieren)

**Shuffle** ist ein kostenloses Open-Source-SOAR. Abläufe werden als **Workflow** im
Browser zusammengeklickt: Auslöser → Aktionen → Bedingungen.

```
 Wazuh-Manager                     Shuffle (Orange Pi, Docker)                  Handy
 ┌──────────────┐  HTTP POST  ┌──────────────────────────────────────────┐
 │ Alarm ≥ L10  │ ──────────► │ Webhook ─► (AbuseIPDB: IP prüfen) ─► HTTP │ ──► Telegram
 │ Integration  │   (JSON)    │ Trigger      optional, 6.5          POST │
 │ "shuffle"    │             └──────────────────────────────────────────┘
 └──────────────┘
```

| Shuffle-Container | Aufgabe |
|---|---|
| `shuffle-frontend` | Weboberfläche – `http://<IP>:3001` |
| `shuffle-backend` | API und Webhooks – Port `5001` (hierhin schickt Wazuh) |
| `shuffle-orborus` | startet Workflows: jede Aktion läuft kurz in einem eigenen Container |
| `shuffle-opensearch` | Datenbank für Workflows und Ausführungen (nur intern) |

### Passt das auf den Orange Pi?

| | RAM ca. |
|---|---|
| Wazuh (Indexer 2 GB Heap, Manager, Dashboard) | 6–7 GB |
| Shuffle (Datenbank 1 GB Heap, Backend, Frontend, Orborus) | 2–3 GB |
| kurzzeitig: App-Container während eines Workflows | 0,2–0,5 GB |
| Betriebssystem | 1 GB |
| **Summe** | **ca. 10–11 GB von 15 GB** |

Mit `docker stats --no-stream` lässt sich das jederzeit prüfen.

> ⚡ **Neues Netzteil zuerst!** Shuffle erhöht die Last weiter. Ohne das 5 V / 4 A-Netzteil
> (siehe [TODO.md](../TODO.md)) wird der Orange Pi beim Start sehr wahrscheinlich neu starten.

---

## 6.1 Telegram-Bot anlegen (am Handy)

1. In Telegram den offiziellen Kontakt **@BotFather** öffnen (blauer Haken).
2. `/newbot` senden.
3. Einen Namen vergeben, z. B. `Homelab SOC`.
4. Einen Benutzernamen vergeben, der auf `bot` endet, z. B. `homelab_soc_sonny_bot`.
5. BotFather antwortet mit einem **Token** wie `123456789:AA…`.
   → Im **Passwort-Manager** speichern. Wer das Token hat, kann im Namen des Bots schreiben.
6. Den neuen Bot in Telegram öffnen und **`/start`** senden (sonst darf er dir nicht schreiben).

**Chat-ID herausfinden** – im Browser am Mac (Token einsetzen):

```
https://api.telegram.org/bot<TOKEN>/getUpdates
```

In der Antwort steht `"chat":{"id":123456789, …}` → diese Zahl ist deine **Chat-ID**.
(Ist die Antwort leer: dem Bot noch einmal eine Nachricht schicken und neu laden.)

**Test** (Token und Chat-ID einsetzen, im Mac-Terminal):

```bash
curl -s "https://api.telegram.org/bot<TOKEN>/sendMessage" -d chat_id=<CHAT_ID> -d text="Test vom SOC"
```

✅ Die Nachricht „Test vom SOC“ kommt auf dem Handy an.

> 🔒 **Datenschutz:** Telegram sieht den Inhalt der Alarm-Nachrichten (Gerätenamen,
> Regeltexte, IPs). Deshalb schicken wir nur eine kurze Zusammenfassung – die Details
> bleiben im Wazuh-Dashboard.

---

## 6.2 Shuffle installieren (Orange Pi)

```bash
cd ~/homelab-soc && git pull
cd shuffle
cp .env.example .env
nano .env
```

In `.env` nur **`SHUFFLE_OPENSEARCH_PASSWORD`** ändern – ein **neues** starkes Passwort
(nicht dasselbe wie bei Wazuh), gleiche Regeln wie in Schritt 3. Speichern
(`Ctrl+O`, `Enter`, `Ctrl+X`).

```bash
./scripts/shuffle-setup.sh
```

Das Script prüft das Passwort, erzeugt den **Verschlüsselungsschlüssel**
(`SHUFFLE_ENCRYPTION_MODIFIER` – damit verschlüsselt Shuffle gespeicherte API-Keys) und
startet die Container. Beim ersten Mal werden mehrere GB geladen.

> 🔑 Den erzeugten `SHUFFLE_ENCRYPTION_MODIFIER` aus `.env` zusätzlich im
> Passwort-Manager sichern. Geht er verloren, müssen alle Zugangsdaten in Shuffle neu
> eingegeben werden.

✅ **Prüfung** (nach 2–3 Minuten):

```bash
docker compose ps                 # 4 Container "running"
docker stats --no-stream          # RAM-Verbrauch
```

### Admin-Konto anlegen – sofort!

Im Browser am Mac: **`http://192.168.2.3:3001`**

Shuffle hat **kein Standard-Passwort**: Wer die Seite zuerst öffnet, legt das Admin-Konto
an. Deshalb direkt nach dem Start selbst anmelden:

- Benutzername und ein **starkes Passwort** (Passwort-Manager) eintragen → registrieren
- mit denselben Daten anmelden

> Die Ports 3001, 3443 und 5001 sind im Heimnetz erreichbar (Docker-Ports umgehen ufw).
> Aus dem Internet sind sie nicht erreichbar, solange der Router keine Portweiterleitung hat.

---

## 6.3 Workflow „Wazuh → Telegram“ bauen

> Die Oberfläche von Shuffle ändert sich zwischen Versionen. Bezeichnungen können leicht
> abweichen – das Prinzip bleibt gleich.

### 1. Workflow anlegen

**Workflows** → **Create Workflow** → Name `Wazuh Alarme`, speichern.

### 2. Auslöser: Webhook

1. Links unter **Triggers** den **Webhook** auf die Arbeitsfläche ziehen.
2. Anklicken → Name `wazuh` → auf **Start** klicken (ein Webhook nimmt erst nach „Start“ Daten an!).
3. Die angezeigte **Webhook-URL** kopieren, z. B.
   `https://…/api/v1/hooks/webhook_1a2b3c…`
4. Den vorderen Teil durch die Adresse des Backends ersetzen. Daraus wird:

   ```
   http://192.168.2.3:5001/api/v1/hooks/webhook_1a2b3c…
   ```

   → im Passwort-Manager notieren. **Wer diese URL kennt, kann den Workflow auslösen.**

### 3. Aktion: Nachricht an Telegram

1. Links unter **Apps** nach **`Http`** suchen und auf die Arbeitsfläche ziehen.
2. Eine Verbindung vom Webhook zur Http-App ziehen (Pfeil).
3. Http-App anklicken und einstellen:

   | Feld | Wert |
   |---|---|
   | Action | **POST** |
   | URL | `https://api.telegram.org/bot<TOKEN>/sendMessage` |
   | Headers | `Content-Type=application/json` |
   | Body | siehe unten |

   **Body** (`<CHAT_ID>` ersetzen):

   ```json
   {"chat_id": "<CHAT_ID>", "text": "🚨 Wazuh-Alarm (Level $exec.all_fields.rule.level)\n$exec.title\nGerät: $exec.all_fields.agent.name\nRegel: $exec.rule_id\nZeit: $exec.timestamp"}
   ```

4. **Speichern** (Diskette-Symbol oder `Ctrl+S`).

### Woher kommen `$exec.…`?

`$exec` ist das, was der Webhook empfangen hat. Wazuh schickt jeden Alarm so:

```json
{
  "severity": 3,
  "pretext": "WAZUH Alert",
  "title": "SSH-Schlüsseldatei verändert: /home/sonny/.ssh/authorized_keys …",
  "text": "…ursprüngliche Logzeile…",
  "rule_id": "100130",
  "timestamp": "2026-11-03T20:15:01.123+0100",
  "id": "1762197301.12345",
  "all_fields": { "rule": { "level": 10, "mitre": … }, "agent": { "name": "acer-lab" }, "data": { "srcip": … } }
}
```

Unter `all_fields` steckt der komplette Wazuh-Alarm. In Shuffle hilft beim Einfügen von
Variablen die **Variablen-Auswahl** neben jedem Eingabefeld (Symbol `$` bzw. `+`).

### 4. Testen ohne Wazuh

Auf dem Orange Pi (Webhook-URL einsetzen):

```bash
curl -s -X POST -H "Content-Type: application/json" \
  -d '{"title":"Testalarm aus dem Terminal","rule_id":"100130","timestamp":"jetzt","all_fields":{"rule":{"level":10},"agent":{"name":"test"}}}' \
  "http://192.168.2.3:5001/api/v1/hooks/webhook_…"
```

✅ Auf dem Handy erscheint der Testalarm. In Shuffle zeigt **Explore runs** (bzw. das
Uhr-Symbol im Workflow) jede Ausführung mit Ein- und Ausgaben – ideal zur Fehlersuche.

---

## 6.4 Wazuh mit Shuffle verbinden

Wazuh hat eine fertige **Shuffle-Integration**: Der Manager schickt jeden Alarm ab einem
bestimmten Level an die Webhook-URL. Die URL kommt in die geheime `wazuh/.env`
(nicht ins Repo):

```bash
cd ~/homelab-soc/wazuh
nano .env
```

Am Ende ergänzen bzw. ausfüllen:

```
SHUFFLE_HOOK_URL=http://192.168.2.3:5001/api/v1/hooks/webhook_…
SHUFFLE_ALERT_LEVEL=10
```

Einspielen:

```bash
./scripts/apply-config.sh
```

`apply-config.sh` baut aus der Repo-Vorlage `wazuh_manager.conf` und der `.env` die
Datei `wazuh_manager.local.conf` (mit dem `<integration>`-Block) und startet den
Manager neu.

✅ **Prüfung:**

```bash
docker compose exec wazuh.manager grep -A5 "<integration>" /var/ossec/etc/ossec.conf
docker compose exec wazuh.manager /var/ossec/bin/wazuh-control status | grep integratord   # is running
```

### Echter Test

Am Acer (wie in Schritt 5.3) einen Test-SSH-Schlüssel eintragen – das löst Regel
**100130 (Level 10)** aus:

```bash
echo "ssh-ed25519 AAAATEST test@angreifer" >> ~/.ssh/authorized_keys
sed -i '/test@angreifer/d' ~/.ssh/authorized_keys
```

✅ Nach wenigen Sekunden kommt auf dem Handy:
„🚨 Wazuh-Alarm (Level 10) – SSH-Schlüsseldatei verändert … – Gerät: acer-lab“.

### Welches Level?

| `SHUFFLE_ALERT_LEVEL` | Folge |
|---|---|
| 12 | nur Kritisches – wenige Nachrichten, evtl. wird etwas Wichtiges verpasst |
| **10** | **guter Start**: Brute-Force, Persistenz, eigene Regeln |
| 7 | viele Nachrichten (jeder fehlgeschlagene Login …) – schnell „Alarm-Müdigkeit“ |

Nach einer Woche ansehen: Welche Nachrichten waren nützlich, welche nicht? Unnötige
Alarme per Tuning-Regel (Schritt 5.7) leiser machen statt das Level zu senken.

> ℹ️ Wazuh schickt bestimmte Docker-Alarme bewusst **nicht** an Shuffle: Shuffle startet
> für jede Aktion Container – das würde sonst eine Endlosschleife aus Alarmen erzeugen.

---

## 6.5 Anreichern: Ist die IP bekannt bösartig? (optional)

Echte SOC-Workflows **reichern** Alarme an, bevor ein Mensch sie ansieht. Beispiel: Bei
einem SSH-Brute-Force-Alarm prüft Shuffle die Angreifer-IP bei **AbuseIPDB** (kostenlose
Datenbank gemeldeter IPs, 1000 Abfragen pro Tag).

1. Konto auf <https://www.abuseipdb.com> anlegen → **API** → Key erstellen.
2. In Shuffle unter **Apps** nach **AbuseIPDB** suchen → aktivieren → beim ersten
   Verwenden den API-Key als Authentifizierung hinterlegen (wird verschlüsselt gespeichert).
3. Im Workflow die AbuseIPDB-App **zwischen** Webhook und Http-App setzen.
   Aktion „IP prüfen“ (z. B. *check ip*), Feld IP-Adresse: `$exec.all_fields.data.srcip`.
4. **Bedingung** auf den Pfeil Webhook → AbuseIPDB setzen (Pfeil anklicken):
   nur ausführen, wenn `$exec.all_fields.data.srcip` **nicht leer** ist und **nicht**
   mit `192.168.` beginnt (private IPs kennt AbuseIPDB nicht).
5. In der Telegram-Nachricht ergänzen (Variable über die Variablen-Auswahl einfügen):

   ```
   \nIP: $exec.all_fields.data.srcip – gemeldet: <AbuseIPDB-Ergebnis, z. B. abuseConfidenceScore> %
   ```

Testen lässt sich das mit dem `curl` aus 6.3 und einer bekannten öffentlichen IP im Feld
`all_fields.data.srcip`.

> 💡 **Weiterdenken:** Mit demselben Prinzip lassen sich Datei-Hashes bei VirusTotal
> prüfen, Fälle in einem Ticket-System anlegen oder – in Schritt 7 – Gegenmaßnahmen
> auslösen. Andere Kanäle (E-Mail, Discord) sind nur eine andere Aktion am Ende des Workflows.

---

## Fertig, wenn …

- [ ] Telegram-Bot sendet die Testnachricht
- [ ] Shuffle läuft (`docker compose ps` im Ordner `shuffle/`), Admin-Konto angelegt
- [ ] Workflow „Wazuh Alarme“: `curl`-Test kommt auf dem Handy an
- [ ] `SHUFFLE_HOOK_URL` in `wazuh/.env`, `apply-config.sh` ausgeführt, `integratord` läuft
- [ ] Regel 100130 am Acer ausgelöst → Nachricht auf dem Handy
- [ ] (optional) AbuseIPDB-Anreicherung eingebaut

Weiter mit Schritt 7: Active Response – Angreifer-IPs automatisch sperren.

---

## Probleme und Lösungen

### Shuffle-Oberfläche lädt nicht / Container starten neu

```bash
cd ~/homelab-soc/shuffle
docker compose ps
docker compose logs backend | tail -30
docker compose logs opensearch | tail -30
```

- OpenSearch meldet ein **zu schwaches Passwort** → stärkeres `SHUFFLE_OPENSEARCH_PASSWORD`
  setzen. Da die Datenbank beim ersten Start mit dem alten Passwort angelegt wurde:
  `docker compose down -v` (⚠️ löscht Shuffle-Daten – in der Einrichtungsphase egal),
  dann `./scripts/shuffle-setup.sh`.
- Erster Start: einige Minuten warten, das Backend wartet auf die Datenbank.

### In Shuffle fehlen Apps (z. B. „Http“)

Shuffle lädt die Apps beim ersten Start aus dem Internet. Unter **Apps** oben
„Reload“/„Download from GitHub“ wählen oder `docker compose restart backend`.

### Workflow wird nicht ausgeführt

- Ist der Webhook **gestartet** (Start-Knopf im Trigger)?
- Stimmt die URL (Port **5001**, Adresse des Orange Pi)?
- `curl` aus 6.3 ausprobieren und unter **Explore runs** nachsehen.

### Telegram meldet einen Fehler (in den Ausgaben der Http-App)

- `400 Bad Request: chat not found` → Chat-ID falsch oder dem Bot nie `/start` geschickt.
- `400 … can't parse JSON` → Body ist kein gültiges JSON (Anführungszeichen prüfen).
- `401 Unauthorized` → Token falsch.

### Wazuh schickt nichts an Shuffle

```bash
cd ~/homelab-soc/wazuh
docker compose exec wazuh.manager grep -i integrat /var/ossec/logs/ossec.log | tail
```

- Kein `<integration>`-Block in der ossec.conf → `SHUFFLE_HOOK_URL` in `.env` gesetzt?
  `./scripts/apply-config.sh` ausgeführt?
- Alarm-Level unter `SHUFFLE_ALERT_LEVEL`?
- Vom Manager aus erreichbar?
  `docker compose exec wazuh.manager curl -s -o /dev/null -w "%{http_code}\n" http://192.168.2.3:5001/`
  – eine dreistellige Zahl (z. B. 200 oder 404) heißt „erreichbar“, `000` heißt „nicht erreichbar“.

### Orange Pi wird langsam / RAM knapp

`docker stats --no-stream` – liegt der Gesamtverbrauch über ~13 GB, in
`shuffle/.env` `SHUFFLE_OPENSEARCH_HEAP=768m` bzw. in `wazuh/.env` `INDEXER_HEAP=1536m`
setzen und neu starten.
