# Schritt 9 – Absichern, Backups, Speicherdauer

Ziel: Dein SOC läuft **dauerhaft und zuverlässig**: Die SSD läuft nicht voll, ein Defekt
kostet dich nicht die ganze Einrichtung, und der SOC-Server ist selbst gut geschützt.

> Ein SOC, das selbst unsicher ist oder still ausfällt, ist schlimmer als keins – man
> verlässt sich darauf. Deshalb ist dieser Schritt genauso wichtig wie die Erkennung.

| Abschnitt | Frage |
|---|---|
| 9.1 Speicherdauer | Wie lange werden Daten aufbewahrt – und läuft die SSD nie voll? |
| 9.2 Backups | Was muss gesichert werden, und wie geht das automatisch? |
| 9.3 Wiederherstellen | Wie komme ich nach einem Defekt wieder zum laufenden SOC? |
| 9.4 Absichern | Wo ist der SOC-Server selbst noch angreifbar? |
| 9.5 Update-Routine | Wie halte ich alles aktuell, ohne etwas kaputt zu machen? |
| 9.6 Das SOC überwacht sich selbst | Woran merke ich, dass etwas nicht stimmt? |

---

## 9.1 Speicherdauer

### Was wächst – und was ist schon begrenzt

| Daten | Wo | Begrenzung | Eingerichtet in |
|---|---|---|---|
| **Wazuh-Alarme** (pro Tag ein Index) | Wazuh-Datenbank | **90 Tage** (einstellbar) | **dieser Schritt** |
| Wazuh-Statistiken / Monitoring | Wazuh-Datenbank | 90 Tage | **dieser Schritt** |
| Suricata-Logs | `/var/log/suricata` | 3 Tage | Schritt 8 (Timer) |
| AdGuard-Abfrageprotokoll | `/srv/adguardhome/work` | 7 Tage | Schritt 8 (Oberfläche) |
| System-Journal | `/var/log/journal` | 1 GB | Schritt 2b |
| Container-Logs | Docker | 30 MB pro Container | Schritt 2b |
| Backups | `/srv/backup/soc` | die letzten 7 | dieser Schritt |

### Wazuh-Alarme automatisch löschen

Wazuh legt jeden Tag einen neuen Index an (z. B. `wazuh-alerts-4.x-2026.11.03`).
Ohne Regel wachsen diese für immer. Eine **ISM-Richtlinie** (Index State Management)
löscht Tagesindizes automatisch, sobald sie älter als `RETENTION_DAYS` sind.

Auf dem Orange Pi:

```bash
cd ~/homelab-soc && git pull
cd wazuh
grep RETENTION_DAYS .env || echo "RETENTION_DAYS=90" >> .env
./scripts/retention-policy.sh
```

Das Script legt die Richtlinie `homelab-retention` an, wendet sie auf vorhandene Indizes
an und zeigt am Ende alle Wazuh-Indizes mit ihrer Größe.

✅ **Prüfung im Dashboard:** **☰ → Indexer management → Index Management**
→ *State management policies* → `homelab-retention`, und unter *Policy managed indices*
stehen die `wazuh-alerts-…`-Indizes.

**Wie viel Platz brauchen 90 Tage?** In einem Heimnetz typischerweise einige 10 MB bis
wenige 100 MB pro Tag – also deutlich unter 100 GB. Bei deiner 1,8-TB-SSD könntest du
`RETENTION_DAYS` auch auf 180 oder 365 setzen. Die Größe pro Tag zeigt die Ausgabe des
Scripts; nach einer Woche abschätzen und ggf. anpassen (danach Script erneut ausführen).

> 💡 **Warum überhaupt aufbewahren?** Wird ein Einbruch erst Wochen später entdeckt
> (in Firmen im Schnitt nach Monaten!), braucht man die alten Daten, um nachzuvollziehen,
> wann und wie es begann.

---

## 9.2 Backups

### Was wird gesichert – und was nicht?

| Gesichert | Warum |
|---|---|
| `.env`-Dateien (Wazuh, Shuffle, Suricata, AdGuard) | alle Passwörter, Schlüssel, Webhook-URL |
| Wazuh-Zertifikate | sonst müssen Dashboard/Indexer neu verbunden werden |
| Wazuh-Manager-Daten (`client.keys`, Gruppen, API-Benutzer …) | sonst müssen **alle Agents neu angemeldet** werden |
| AdGuard-Einstellungen (`AdGuardHome.yaml`) | Filterlisten, Upstream-DNS, Admin-Konto |
| optional: Shuffle-Datenbank | Workflows, gespeicherte API-Keys |
| **Nicht** nötig: alles im Git-Repo | liegt auf GitHub |
| **Nicht** gesichert: alte Alarme, Suricata-/DNS-Logs | groß; nach einem Totalausfall beginnt die Historie neu |

### Backup erstellen

```bash
cd ~/homelab-soc
sudo ./scripts/backup.sh
```

Das Archiv liegt unter `/srv/backup/soc/soc-backup-<datum>.tar.gz` und ist nur für root
lesbar – es enthält Passwörter und private Schlüssel.

Mit Shuffle-Datenbank (Shuffle ist dafür ca. 1 Minute gestoppt):

```bash
sudo ./scripts/backup.sh --with-shuffle
```

Zusätzlich lohnt sich nach jeder Workflow-Änderung in Shuffle: Workflow öffnen →
**Export** → JSON-Datei sicher ablegen (enthält Telegram-Token → **nicht** ins Repo).

### Automatisch jeden Tag

```bash
sudo ./scripts/backup.sh --install-timer
```

→ täglich um 03:15, die letzten 7 Backups bleiben erhalten.

### Außer Haus lagern (wichtig!)

Ein Backup auf derselben SSD hilft nicht, wenn die SSD kaputtgeht. Deshalb regelmäßig
(z. B. wöchentlich) eine Kopie auf den Mac holen:

Auf dem Orange Pi (neuestes Backup für deinen Benutzer kopieren):

```bash
latest=$(sudo ls -1t /srv/backup/soc/ | head -1)
sudo cp "/srv/backup/soc/$latest" ~/ && sudo chown "$USER" ~/"$latest"
```

Auf dem Mac:

```bash
mkdir -p ~/SOC-Backups
scp sonny@192.168.2.3:'~/soc-backup-*.tar.gz' ~/SOC-Backups/
```

Danach auf dem Orange Pi die Kopie wieder löschen: `rm ~/soc-backup-*.tar.gz`

> 🔒 Das Archiv enthält alle Geheimnisse deines SOC. Auf dem Mac nur auf der
> verschlüsselten Festplatte (FileVault) lagern und **nicht** unverschlüsselt in eine Cloud
> (iCloud, Google Drive …) synchronisieren.

---

## 9.3 Wiederherstellen

> „Ein Backup, das nie getestet wurde, ist kein Backup.“ – Mindestens einmal prüfen,
> dass das Archiv lesbar ist und die erwarteten Dateien enthält:
>
> ```bash
> sudo tar -tzf /srv/backup/soc/$(sudo ls -1t /srv/backup/soc/ | head -1)
> ```

### Nach einem Totalausfall (z. B. neue SSD)

1. Orange Pi neu aufsetzen: [Schritt 2a](01-orangepi-armbian.md) und [2b](02-host-vorbereitung.md).
2. Repo klonen: `git clone … ~/homelab-soc` und Branch auschecken (siehe [Schritt 3](03-wazuh.md)).
3. Backup auf den Orange Pi kopieren und auspacken:

   ```bash
   mkdir -p ~/restore && cd ~/restore
   sudo tar -xzf ~/soc-backup-<datum>.tar.gz
   ```

4. Dateien zurück ins Repo bzw. nach `/srv`:

   ```bash
   sudo cp -a ~/restore/files/wazuh ~/restore/files/shuffle ~/restore/files/suricata ~/restore/files/adguard ~/homelab-soc/ 2>/dev/null
   sudo mkdir -p /srv/adguardhome && sudo cp -a ~/restore/files/srv/adguardhome/conf /srv/adguardhome/
   sudo chown "$USER" ~/homelab-soc/*/.env
   ```

5. Wazuh-Volumes anlegen (ohne zu starten) und Daten zurückspielen:

   ```bash
   cd ~/homelab-soc/wazuh
   ./scripts/render-config.sh
   docker compose create
   for f in ~/restore/volumes/wazuh_*.tar.gz; do
     vol=$(basename "$f" .tar.gz)
     mp=$(docker volume inspect -f '{{.Mountpoint}}' "$vol")
     sudo tar -xzf "$f" -C "$mp"
   done
   ./scripts/apply-config.sh
   ```

6. Shuffle, Suricata, AdGuard wie in Schritt 6 und 8 starten (bei Shuffle vorher ggf. das
   Volume `shuffle_shuffle-database` genauso zurückspielen).

Die Agents verbinden sich danach von selbst wieder – ihre Registrierung (`client.keys`)
ist im Backup enthalten.

---

## 9.4 Absichern

### 1. SSH nur noch mit Schlüssel

Offen aus Schritt 2b (siehe [TODO.md](../TODO.md)): [Abschnitt 1](02-host-vorbereitung.md#1-ssh-mit-schlüssel-statt-passwort)
abschließen – Schlüssel-Login testen, **dann** Passwort- und root-Login abschalten.

### 2. Agent-Anmeldung mit Passwort

Bisher kann sich **jedes** Gerät im Heimnetz als Agent anmelden (Port 1515). Ein
Angreifer im WLAN könnte so falsche Daten einschleusen. Mit einem Anmelde-Passwort geht
das nur noch, wenn man es kennt.

```bash
cd ~/homelab-soc/wazuh
nano .env                       # ENROLLMENT_PASSWORD=<neues starkes Passwort>
./scripts/apply-config.sh
```

`render-config.sh` setzt dann `<use_password>yes</use_password>` und legt das Passwort
als `authd.pass` in den Manager.

- **Bereits verbundene Agents sind nicht betroffen.**
- **Neue Agents** brauchen ab jetzt zusätzlich `WAZUH_REGISTRATION_PASSWORD` (siehe
  Hinweise in [Schritt 4](04-agents.md)).

✅ **Prüfung:**

```bash
docker compose exec wazuh.manager grep use_password /var/ossec/etc/ossec.conf   # yes
```

### 3. Cluster-Schlüssel

Die Original-Konfiguration enthält einen öffentlich bekannten Beispiel-Schlüssel. Der
Cluster ist bei uns zwar abgeschaltet, sauber ist es trotzdem, ihn zu ersetzen: Das
passiert **automatisch** beim nächsten `./scripts/apply-config.sh` (neuer Wert
`WAZUH_CLUSTER_KEY` in `.env`).

### 4. Alle Zugangsdaten an einem Ort

| Zugang | Wo gespeichert |
|---|---|
| Wazuh-Dashboard `admin` (`INDEXER_PASSWORD`) | `wazuh/.env` + Passwort-Manager |
| `DASHBOARD_PASSWORD`, `API_PASSWORD` | `wazuh/.env` |
| Agent-Anmeldung `ENROLLMENT_PASSWORD` | `wazuh/.env` + Passwort-Manager |
| Shuffle-Admin-Konto | Passwort-Manager |
| Shuffle-Datenbank, `SHUFFLE_ENCRYPTION_MODIFIER` | `shuffle/.env` + Passwort-Manager |
| Shuffle-Webhook-URL | `wazuh/.env` |
| AdGuard-Admin-Konto | Passwort-Manager |
| Telegram-Bot-Token, Chat-ID | Passwort-Manager, im Shuffle-Workflow |
| AbuseIPDB-API-Key | Passwort-Manager, in Shuffle (verschlüsselt) |
| GitHub-Lese-Token | Passwort-Manager, `~/.git-credentials` auf dem Orange Pi |
| SSH-Schlüssel (privat) | Mac `~/.ssh/id_ed25519` + Passwort-Manager |
| `sudo`-Passwort von `sonny` | Passwort-Manager |

Standard-Zugänge sind abgeschaltet bzw. entfernt: Demo-Benutzer der Wazuh-Datenbank
(Schritt 3), die Standard-API-Benutzer `wazuh`/`wazuh-wui` bekommen beim Start ein
zufälliges bzw. dein Passwort, Shuffle und AdGuard haben keine Standard-Passwörter.

### 5. Was ist von außen erreichbar?

Auf dem Orange Pi:

```bash
sudo ss -lntup | grep -vE "127\.0\.0\.|::1" | awk '{print $1, $5, $7}' | sort -u
```

| Port | Dienst | Nötig? |
|---|---|---|
| 22/tcp | SSH | ja (Verwaltung) |
| 443/tcp | Wazuh-Dashboard | ja |
| 1514, 1515/tcp | Wazuh-Agents | ja |
| 514/udp | Syslog | nur wenn der Router Syslog sendet |
| 55000/tcp | Wazuh-API | nur für Verwaltung über die API (z. B. später aus Shuffle) |
| 3001, 3443, 5001/tcp | Shuffle | ja (5001 für den Webhook von Wazuh) |
| 53 tcp/udp | AdGuard DNS | ja |
| 8080/tcp | AdGuard-Oberfläche | ja |
| 3000/tcp | AdGuard-Einrichtung | **nein** → auskommentieren (Schritt 8.2) |

> ⚠️ **Docker und ufw:** Ports, die Docker-Container veröffentlichen, umgehen die
> ufw-Firewall. Nicht benötigte Container-Ports deshalb in der jeweiligen
> `docker-compose.yml` entfernen statt sie in ufw zu sperren.

**Im Router** (Sunrise-Box bzw. das Gerät, das `192.168.2.x` verteilt) prüfen:

- **keine Portweiterleitung** auf den Orange Pi
- **UPnP aus** (sonst können Geräte selbst Ports nach außen öffnen)

Dann ist keiner dieser Dienste aus dem Internet erreichbar.

---

## 9.5 Update-Routine

**Automatisch:** Sicherheitsupdates des Betriebssystems (Schritt 2b, `unattended-upgrades`).

**Einmal im Monat** (vorher Backup!):

```bash
# 0. Backup
cd ~/homelab-soc && sudo ./scripts/backup.sh --with-shuffle

# 1. Betriebssystem komplett + Neustart (Kernel)
sudo apt update && sudo apt full-upgrade -y
sudo reboot

# 2. Repo aktualisieren und einspielen
cd ~/homelab-soc && git pull
cd wazuh && ./scripts/apply-config.sh && ./scripts/agent-groups.sh

# 3. Container-Images mit "latest"/"8.0" aktualisieren
cd ~/homelab-soc/shuffle  && docker compose pull && docker compose up -d
cd ~/homelab-soc/suricata && docker compose pull && docker compose up -d

# 4. Alte, nicht mehr benutzte Images löschen
docker image prune -f
```

**Versionen mit fester Nummer** (bewusst aktualisieren, vorher Versionshinweise lesen):

| Komponente | Wo | Hinweis |
|---|---|---|
| Wazuh | `WAZUH_VERSION` in `wazuh/.env` | **Erst Manager, dann Agents.** Agents dürfen nie neuer sein als der Manager (`apt-mark unhold wazuh-agent`, aktualisieren, wieder `hold`). Nur innerhalb von 4.x – ein Wechsel auf 5.x hat einen anderen Aufbau und braucht eine eigene Anleitung. |
| AdGuard Home | `ADGUARD_VERSION` in `adguard/.env` | neue Version eintragen, `docker compose up -d` |

---

## 9.6 Das SOC überwacht sich selbst

| Was | Wie du es merkst |
|---|---|
| **SSD über 90 % voll** | eigene Regel **100400** (Level 10) → Telegram, höchstens alle 6 Stunden |
| SSD 100 % voll | Wazuh-Regel 531 |
| Agent offline | Dashboard → Agents management: Status **disconnected** |
| Container abgestürzt | `docker compose ps` in `wazuh/`, `shuffle/`, `suricata/`, `adguard/` |
| Ungewollte Neustarts | `journalctl --list-boots` (seit Schritt 2b dauerhaft gespeichert) |
| Backup läuft | `systemctl list-timers soc-backup.timer`, `sudo ls -lt /srv/backup/soc` |

Die Regel 100400 ist in `local_rules.xml` und wird mit `./scripts/apply-config.sh` aktiv.

> 💡 **Kurzer Wochen-Check (5 Minuten):** Dashboard öffnen – alle Agents aktiv? Neue
> kritische Schwachstellen? Auffällige Alarme? Ein Blick in `TODO.md`. Diese Routine ist
> im Kleinen das, was ein SOC-Team in seiner täglichen „Shift“ macht.

---

## Fertig, wenn …

- [ ] `retention-policy.sh` ausgeführt, Richtlinie im Dashboard sichtbar
- [ ] `sudo ./scripts/backup.sh` erstellt ein Archiv, Inhalt mit `tar -tzf` geprüft
- [ ] Backup-Timer eingerichtet (`--install-timer`)
- [ ] Mindestens ein Backup verschlüsselt auf dem Mac
- [ ] SSH nur noch mit Schlüssel (TODO aus Schritt 2b)
- [ ] `ENROLLMENT_PASSWORD` gesetzt, `use_password` = yes
- [ ] Port 3000 (AdGuard-Einrichtung) geschlossen, im Router keine Portweiterleitung, UPnP aus
- [ ] Update-Routine als monatliche Erinnerung im Kalender

Weiter mit Schritt 10: Angriffe simulieren und im SOC nachverfolgen.

---

## Probleme und Lösungen

### `retention-policy.sh`: „Indexer nicht erreichbar“

- Läuft Wazuh? `docker compose ps`
- Stimmt `INDEXER_PASSWORD` in `.env` mit dem Dashboard-Passwort von `admin` überein?

### `retention-policy.sh`: „Richtlinie nicht gespeichert“

Die Fehlermeldung des Indexers steht dahinter. Häufig: Richtlinie wurde zwischenzeitlich
im Dashboard geändert → Script einfach erneut ausführen.

### Backup: `cp: cannot stat` / Volumes fehlen

Die Volumes heißen nach dem Projektnamen (`wazuh_…`, `shuffle_…`). Wurde Wazuh nie
gestartet, gibt es sie noch nicht – dann werden sie übersprungen.

### Neue Agents lassen sich nicht mehr anmelden

Seit dem Anmelde-Passwort brauchen sie `WAZUH_REGISTRATION_PASSWORD`. Im Agent-Log steht
dann „Invalid password“. Agent mit Passwort neu installieren oder auf dem Agent in
`/var/ossec/etc/authd.pass` (Linux) bzw. `C:\Program Files (x86)\ossec-agent\authd.pass`
(Windows) eintragen und den Agent neu starten.
