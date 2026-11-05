# Schritt 4 – Agents anbinden

Ziel: Die Geräte schicken ihre Logs an Wazuh. Danach siehst du im Dashboard, was auf
Orange Pi, Acer und HP passiert – und Wazuh erkennt darin verdächtige Aktivitäten.

> **Voraussetzung:** Wazuh läuft ([Schritt 3](03-wazuh.md)), das Dashboard ist erreichbar.

## Was ist ein Agent?

Ein **Agent** ist ein kleines Programm auf jedem überwachten Gerät. Er

- liest Logs (Anmeldungen, Systemmeldungen, Windows-Ereignisse …),
- prüft wichtige Dateien auf Änderungen,
- inventarisiert installierte Software (für den Schwachstellen-Scan),
- schickt alles **verschlüsselt** an den Manager auf dem Orange Pi,
- kann Befehle des Managers ausführen (z. B. eine Angreifer-IP sperren – Schritt 7).

```
  Acer (Linux)  ── Agent ──┐
  HP (Windows)  ── Agent ──┼──► 1514/tcp ──► Wazuh-Manager (Orange Pi) ──► Alarme im Dashboard
  Orange Pi     ── Agent ──┘    (1515/tcp nur bei der ersten Anmeldung)
  Router        ── Syslog ─────► 514/udp  (optional, ohne Agent)
```

| Gerät | Agent-Name | Gruppe | Besonderheit |
|---|---|---|---|
| Orange Pi | `soc-orangepi` | `linux` | Manager läuft auf demselben Gerät → Adresse `127.0.0.1` |
| Acer | `acer-lab` | `linux` | Übungsziel für Angriffs-Simulationen |
| HP | `hp-win` | `windows` | zusätzlich **Sysmon** für detaillierte Windows-Telemetrie |
| Router | – | – | optional per Syslog, falls die Fiberbox das kann |

### Gruppen = zentrale Konfiguration

Agents werden in **Gruppen** eingeteilt. Jede Gruppe hat eine `agent.conf`, die der
Manager automatisch an alle Agents der Gruppe verteilt. So wird die Konfiguration an
**einer** Stelle gepflegt – hier im Repo:

```
wazuh/agent-groups/
├── linux/agent.conf      auth.log, syslog, ufw.log, dpkg.log
└── windows/agent.conf    Sysmon, PowerShell, Microsoft Defender
```

### Was bei der Anmeldung passiert

```mermaid
sequenceDiagram
    autonumber
    participant A as 💻 Agent (z. B. acer-lab)
    participant M as 🛡️ Manager (Orange Pi)

    Note over A,M: Einmalig – Anmeldung über Port 1515
    A->>M: Anmeldung: Name + Gruppe (+ Anmelde-Passwort, Schritt 9)
    Note right of M: prüft: Gruppe vorhanden? Name frei?<br/>✅ trägt den Agent in client.keys ein<br/>❌ sonst „Invalid group“ bzw. „Name vergeben“
    M-->>A: persönlicher Schlüssel

    Note over A,M: Dauerhaft – Port 1514, verschlüsselt mit diesem Schlüssel
    A->>M: Logs, Ereignisse, Software-Inventar
    M->>A: Gruppen-Konfiguration (agent.conf) – nach jeder Änderung
    M->>A: Befehle, z. B. „IP sperren“ (Active Response, Schritt 7)
```

Daraus folgt:

- **Gruppen zuerst anlegen** ([4.1](#41-gruppen-im-manager-anlegen-orange-pi)) – sonst lehnt der Manager die Anmeldung mit „Invalid group“ ab.
- **Port 1515** wird nur bei der ersten Anmeldung gebraucht, danach läuft alles über **1514**.
- Die Registrierung aller Agents steht in **`client.keys`** im Manager. Deshalb gehört sie ins
  Backup ([Schritt 9](09-absichern-backup.md)) – ohne sie müssten sich alle Agents neu anmelden.
- Änderungen an einer Gruppen-`agent.conf` kommen **automatisch** bei allen Agents der Gruppe an.

> **Versionen:** Agent und Manager müssen zusammenpassen. Der Agent darf **nicht neuer**
> sein als der Manager (4.14.8). Deshalb wird überall genau `4.14.8` installiert und
> gegen automatische Upgrades gesperrt.

---

## 4.0 Netzwerk prüfen (wichtig!)

Jedes Gerät muss den Orange Pi auf den Ports **1514** und **1515** erreichen.
Die IP des Orange Pi ist hier `192.168.2.3` – bei Bedarf anpassen.

**Linux (Acer):**

```bash
nc -zv 192.168.2.3 1514
nc -zv 192.168.2.3 1515
```

**Windows (HP, PowerShell):**

```powershell
Test-NetConnection 192.168.2.3 -Port 1514
Test-NetConnection 192.168.2.3 -Port 1515
```

✅ Erwartet: `succeeded` bzw. `TcpTestSucceeded : True`.

❌ Schlägt das fehl, liegen die Geräte vermutlich in **verschiedenen Netzen**
(z. B. HP im WLAN der Sunrise-Box `192.168.1.x`, Orange Pi hinter einem anderen Gerät
`192.168.2.x`). Dann zuerst das Netzwerk klären (siehe [TODO.md](../TODO.md)).

---

## 4.1 Gruppen im Manager anlegen (Orange Pi)

Die Gruppen müssen existieren, **bevor** sich Agents damit anmelden.

```bash
cd ~/homelab-soc
git pull
cd wazuh
./scripts/agent-groups.sh
```

✅ **Prüfung:** Am Ende listet das Script die Gruppen `default`, `linux` und `windows`.

Nach jeder Änderung an einer `agent.conf` im Repo: `git pull` und das Script erneut ausführen.

---

## 4.2 Linux-Agent installieren (Orange Pi und Acer)

Die Befehle sind auf beiden Geräten gleich – nur `WAZUH_MANAGER` und `WAZUH_AGENT_NAME` unterscheiden sich:

| Gerät | `WAZUH_MANAGER` | `WAZUH_AGENT_NAME` |
|---|---|---|
| Orange Pi | `127.0.0.1` | `soc-orangepi` |
| Acer | `192.168.2.3` | `acer-lab` |

### 1. Wazuh-Paketquelle einrichten

```bash
sudo apt install -y curl gnupg
curl -fsSL https://packages.wazuh.com/key/GPG-KEY-WAZUH \
  | sudo gpg --dearmor -o /usr/share/keyrings/wazuh.gpg
echo "deb [signed-by=/usr/share/keyrings/wazuh.gpg] https://packages.wazuh.com/4.x/apt/ stable main" \
  | sudo tee /etc/apt/sources.list.d/wazuh.list
sudo apt update
```

### 2. Agent installieren und anmelden

Beispiel **Acer** (für den Orange Pi die Werte aus der Tabelle oben einsetzen):

```bash
sudo WAZUH_MANAGER="192.168.2.3" \
     WAZUH_AGENT_NAME="acer-lab" \
     WAZUH_AGENT_GROUP="linux" \
     apt install -y wazuh-agent=4.14.8-1

# Ist in Schritt 9 ein Anmelde-Passwort aktiviert (ENROLLMENT_PASSWORD), oben zusätzlich
#   WAZUH_REGISTRATION_PASSWORD="<passwort>" \
# vor "apt install" angeben.

# Version festhalten, damit apt den Agent nicht ungewollt aktualisiert
sudo apt-mark hold wazuh-agent

sudo systemctl daemon-reload
sudo systemctl enable --now wazuh-agent
```

### 3. Prüfen

```bash
sudo systemctl status wazuh-agent --no-pager     # active (running)
sudo grep -iE "connected|error" /var/ossec/logs/ossec.log | tail -5
```

✅ Erwartet: `Connected to the server ([192.168.2.3]:1514/tcp)`.

> Wazuh liest u. a. `/var/log/auth.log`. Fehlt diese Datei (`ls /var/log/auth.log`),
> fehlt rsyslog: `sudo apt install -y rsyslog`.

---

## 4.3 Windows-Agent und Sysmon installieren (HP)

### Was ist Sysmon?

**Sysmon** (System Monitor) ist ein kostenloses Microsoft-Tool. Windows protokolliert von
Haus aus nur wenig darüber, *was* auf dem PC passiert. Sysmon schreibt für jedes
wichtige Ereignis einen Eintrag, z. B.:

| Sysmon-Ereignis | Beispiel | Warum wertvoll |
|---|---|---|
| 1 – Prozess gestartet | `powershell.exe -enc …` mit vollständiger Befehlszeile | Angreifer führen fast immer Befehle aus |
| 3 – Netzwerkverbindung | `rundll32.exe` verbindet sich mit einer IP im Ausland | Schadsoftware „telefoniert nach Hause“ |
| 11 – Datei erstellt | neue `.exe` im Autostart-Ordner | Persistenz |
| 13 – Registry geändert | Run-Key gesetzt | Persistenz |
| 22 – DNS-Anfrage | Prozess fragt verdächtige Domain an | Command & Control |

Welche Ereignisse Sysmon aufzeichnet, steuert eine **Konfigurationsdatei**. Wir nehmen
die verbreitete Basis-Konfiguration von
[SwiftOnSecurity](https://github.com/SwiftOnSecurity/sysmon-config) – sie filtert
normales Rauschen heraus.

### 1. Sysmon installieren

**PowerShell als Administrator** öffnen (Startmenü → „PowerShell“ → Rechtsklick →
„Als Administrator ausführen“):

```powershell
$dir = "C:\Tools\Sysmon"
New-Item -ItemType Directory -Force -Path $dir | Out-Null

Invoke-WebRequest https://download.sysinternals.com/files/Sysmon.zip -OutFile "$dir\Sysmon.zip"
Expand-Archive "$dir\Sysmon.zip" -DestinationPath $dir -Force

Invoke-WebRequest https://raw.githubusercontent.com/SwiftOnSecurity/sysmon-config/master/sysmonconfig-export.xml `
  -OutFile "$dir\sysmonconfig.xml"

& "$dir\Sysmon64.exe" -accepteula -i "$dir\sysmonconfig.xml"
```

✅ **Prüfung:**

```powershell
Get-Service Sysmon64                                                   # Status: Running
Get-WinEvent -LogName "Microsoft-Windows-Sysmon/Operational" -MaxEvents 3
```

> Sysmon kann auch **vor** Wazuh installiert werden – es schreibt dann schon Ereignisse,
> die der Agent später einsammelt.

### 2. Wazuh-Agent installieren

Ebenfalls in der **Administrator-PowerShell**:

```powershell
Invoke-WebRequest https://packages.wazuh.com/4.x/windows/wazuh-agent-4.14.8-1.msi `
  -OutFile "$env:TEMP\wazuh-agent.msi"

Start-Process msiexec.exe -Wait -ArgumentList @(
  "/i", "$env:TEMP\wazuh-agent.msi", "/q",
  "WAZUH_MANAGER=192.168.2.3",
  "WAZUH_AGENT_NAME=hp-win",
  "WAZUH_AGENT_GROUP=windows"
  # Mit Anmelde-Passwort aus Schritt 9 zusätzlich:  "WAZUH_REGISTRATION_PASSWORD=<passwort>"
)

NET START WazuhSvc
```

✅ **Prüfung:**

```powershell
Get-Service WazuhSvc                                                         # Running
Select-String -Path "C:\Program Files (x86)\ossec-agent\ossec.log" -Pattern "Connected" | Select-Object -Last 1
```

---

## 4.4 Im Dashboard prüfen

Dashboard öffnen (`https://192.168.2.3`) → Menü **☰ → Agents management → Summary**.

✅ Erwartet: drei Agents mit Status **active**:

| Name | Gruppe | Betriebssystem |
|---|---|---|
| soc-orangepi | linux | Debian 13 |
| acer-lab | linux | Ubuntu 24.04 |
| hp-win | windows | Windows |

Ein Klick auf einen Agent zeigt Details: installierte Software, offene Ports, laufende
Prozesse, Konfigurationsprüfung (SCA) usw.

---

## 4.5 Erster Test: Siehst du einen „Angriff“?

Jetzt erzeugen wir harmlose Ereignisse und suchen sie im Dashboard unter
**☰ → Threat intelligence → Threat Hunting → Events**.

### Test 1 – SSH-Login mit falschem Benutzer (Acer)

Vom Mac aus dreimal einen nicht existierenden Benutzer probieren (Passwort-Abfrage
einfach mit Enter abbrechen):

```bash
ssh gibtsnicht@<IP-des-Acer>
```

Im Dashboard suchen: `agent.name:acer-lab and rule.id:5710`

✅ Erwartet: Alarm **„sshd: Attempt to login using a non-existent user“** mit der IP des Macs.

### Test 2 – Falsches Windows-Passwort (HP)

Windows sperren (`Win + L`) und einmal ein falsches Passwort eingeben, dann normal anmelden.

Im Dashboard suchen: `agent.name:hp-win and data.win.system.eventID:4625`

✅ Erwartet: Alarm zu einer fehlgeschlagenen Anmeldung (Windows-Ereignis 4625).

### Test 3 – Prozessstart über Sysmon (HP)

In einer normalen PowerShell:

```powershell
whoami /all
```

Im Dashboard suchen: `agent.name:hp-win and rule.groups:sysmon`

✅ Erwartet: Sysmon-Ereignisse; in den Details steht unter `data.win.eventdata.commandLine`
die ausgeführte Befehlszeile.

> 💡 **Das ist SOC-Arbeit:** Ein Alarm erscheint → du prüfst *wer* (Benutzer, IP),
> *was* (Befehl, Prozess), *wann* und *wo* (Agent) – und entscheidest, ob es harmlos oder
> ein Vorfall ist. Genau das üben wir in Schritt 10 mit simulierten Angriffen.

---

## 4.6 Router per Syslog (optional)

Nur, wenn die Sunrise Fiberbox (oder das Gerät, an dem der Orange Pi hängt) Logs an
einen **Syslog-Server** senden kann – in der Weboberfläche nach „Syslog“ oder
„Remote Logging“ suchen.

1. Im Router als Syslog-Server `192.168.2.3`, Port `514`, Protokoll `UDP` eintragen.
2. In `wazuh/config/wazuh_cluster/wazuh_manager.conf` den Block
   `<connection>syslog</connection>` einkommentieren und bei `allowed-ips` die IP des
   Routers eintragen.
3. Einspielen:

   ```bash
   cd ~/homelab-soc/wazuh
   ./scripts/apply-config.sh
   ```

Hinweis: Hängt der Orange Pi hinter einem zweiten Router (eigenes Netz `192.168.2.x`),
kommen Syslog-Nachrichten der Sunrise-Box eventuell gar nicht an. Dann diesen Teil
überspringen – die wichtigeren Netzwerkdaten liefern später Suricata und der DNS-Filter.

---

## Fertig, wenn …

- [ ] `./scripts/agent-groups.sh` zeigt die Gruppen `linux` und `windows`
- [ ] Im Dashboard sind `soc-orangepi`, `acer-lab` und `hp-win` **active**
- [ ] Sysmon läuft auf dem HP (`Get-Service Sysmon64`)
- [ ] Test 1 (SSH, falscher Benutzer) erscheint als Alarm
- [ ] Test 2 oder 3 (Windows) erscheint im Dashboard

Weiter mit Schritt 5: Erkennung + MITRE ATT&CK, Schwachstellen-Scan, Dateiüberwachung, CIS-Härtung.

---

## Probleme und Lösungen

### `apt update` meldet einen Fehler zur Wazuh-Quelle (Signatur, SHA1, „not signed“)

Neuere Debian-Versionen sind strenger bei Signaturen. Dann den Agent direkt als Paket
installieren (Architektur: Orange Pi `arm64`, Acer `amd64`):

```bash
sudo rm /etc/apt/sources.list.d/wazuh.list && sudo apt update
ARCH=$(dpkg --print-architecture)
curl -fLO "https://packages.wazuh.com/4.x/apt/pool/main/w/wazuh-agent/wazuh-agent_4.14.8-1_${ARCH}.deb"
sudo WAZUH_MANAGER="192.168.2.3" WAZUH_AGENT_NAME="acer-lab" WAZUH_AGENT_GROUP="linux" \
  dpkg -i "wazuh-agent_4.14.8-1_${ARCH}.deb"
sudo systemctl daemon-reload && sudo systemctl enable --now wazuh-agent
```

### Agent meldet „Invalid group“

Die Gruppe existiert im Manager noch nicht → [4.1](#41-gruppen-im-manager-anlegen-orange-pi)
ausführen, danach den Agent neu starten (`sudo systemctl restart wazuh-agent` bzw.
`Restart-Service WazuhSvc`).

### Agent bleibt „disconnected“ / „never connected“

1. Netzwerk prüfen ([4.0](#40-netzwerk-prüfen-wichtig)).
2. Agent-Log ansehen:
   - Linux: `sudo tail -30 /var/ossec/logs/ossec.log`
   - Windows: `Get-Content "C:\Program Files (x86)\ossec-agent\ossec.log" -Tail 30`
3. Manager-Log ansehen (Orange Pi): `docker compose logs wazuh.manager | tail -50`

### Agent-Name schon vergeben (z. B. nach Neuinstallation eines Geräts)

Alten Agent im Dashboard unter **Agents management → Summary** entfernen
(Agent auswählen → „Delete“) und den neuen Agent erneut starten.

### Agent wieder entfernen

- Linux: `sudo apt-mark unhold wazuh-agent && sudo apt purge -y wazuh-agent`
- Windows: Einstellungen → Apps → „Wazuh Agent“ deinstallieren
- Danach den Agent im Dashboard löschen.
