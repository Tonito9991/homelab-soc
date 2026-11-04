# Schritt 10 – Angriffe simulieren und im SOC nachverfolgen

Ziel: Du stellst **harmlose, kontrollierte Angriffe** nach, findest sie im SOC, untersuchst
sie wie ein SOC-Analyst und dokumentierst sie. Dabei entdeckst du auch, was dein SOC
**nicht** sieht – und schließt diese Lücken mit eigenen Regeln.

> **Voraussetzung:** Schritte 3–8 laufen. Schritt 6 (Telegram) und 7 (Active Response)
> machen die Übungen spannender, sind aber nicht zwingend.

## Was du hier lernst

| SOC-Fähigkeit | Übung |
|---|---|
| **Angriffstechniken verstehen** (MITRE ATT&CK) | 10.2–10.4: jede Übung gehört zu einer Technik |
| **Triage** – echt oder Fehlalarm? | 10.5 |
| **Untersuchen** (Investigation, Threat Hunting) | 10.5, 10.6 |
| **Reagieren** (Containment) | 10.6 |
| **Dokumentieren** (Incident-Bericht) | 10.6 |
| **Erkennungslücken schließen** (Detection Engineering) | 10.7 |

Dieses Vorgehen – angreifen, prüfen ob das SOC es sieht, Erkennung verbessern – heißt
**Purple Teaming** (rot = Angriff, blau = Verteidigung, zusammen = lila).

---

## 10.0 Spielregeln – bitte zuerst lesen

1. **Nur eigene Geräte.** Angriffe auf fremde Geräte oder Netze sind strafbar – auch „nur
   zum Testen“. Hier: Acer, die Windows-Testmaschine, der Orange Pi.
2. **Nur die beschriebenen Tests.** Atomic Red Team enthält auch Tests, die echte
   Angriffswerkzeuge herunterladen oder Sicherheitsfunktionen abschalten. Diese **nicht**
   auf deinen Alltagsgeräten ausführen.
3. **Immer aufräumen.** Zu jedem Test gibt es einen Aufräum-Befehl (`-Cleanup`).
4. **Vorher Backup** (`sudo ./scripts/backup.sh`) und Zeitpunkt notieren – das erleichtert
   die Suche im Dashboard.
5. **Active Response ist scharf:** Der Brute-Force-Test sperrt die angreifende IP für
   10 Minuten auf dem Zielgerät (Schritt 7).

### Die Übungsumgebung

| Rolle | Gerät | Hinweis |
|---|---|---|
| Linux-Ziel | **Acer** (`acer-lab`) | dafür vorgesehen |
| Windows-Ziel | **Windows-VM auf dem HP** (empfohlen) **oder** der HP selbst mit Handbefehlen (10.3, Variante B) | siehe unten |
| „Angreifer“ von außen | **Mac** (oder eine Kali-Linux-VM auf dem HP) | für Scan und Brute-Force |
| SOC | Orange Pi | Dashboard am Mac im Browser |

#### Warum für Windows eine VM?

Atomic Red Team bringt Testdateien mit, die Microsoft Defender (zu Recht) als gefährlich
einstuft. Damit die Tests laufen, muss man im Testsystem eine **Defender-Ausnahme** setzen –
das gehört **nicht** auf deinen Alltags-Laptop. Eine VM kann man außerdem nach den
Übungen einfach zurücksetzen.

**Windows-Test-VM einrichten (einmalig, auf dem HP):**

1. **VirtualBox** (kostenlos, virtualbox.org) installieren.
2. **Windows 11 Enterprise Evaluation** (90 Tage kostenlos) im *Microsoft Evaluation Center*
   als ISO herunterladen.
3. Neue VM: 4 CPU-Kerne, 8 GB RAM, 64 GB Festplatte, Netzwerk **„Netzwerkbrücke“**
   (damit die VM eine eigene IP im Heimnetz bekommt und Wazuh erreicht).
4. Windows installieren, dann **Sysmon** und **Wazuh-Agent** genau wie in
   [Schritt 4.3](04-agents.md#43-windows-agent-und-sysmon-installieren-hp) – Agent-Name `win-lab`.
5. In VirtualBox einen **Sicherungspunkt (Snapshot)** „sauber“ anlegen. Nach den Übungen
   kehrst du dorthin zurück.

---

## 10.1 Atomic Red Team installieren

**Atomic Red Team** (von Red Canary, Open Source) ist eine Sammlung kleiner, genau
beschriebener Tests – je einer pro MITRE-Technik. Jeder Test führt **das typische
Verhalten** eines Angreifers aus, ohne echten Schaden anzurichten, und kann wieder
aufgeräumt werden. Gesteuert wird das mit dem PowerShell-Modul **Invoke-AtomicRedTeam**.

### Acer (Linux)

```bash
sudo snap install powershell --classic
sudo pwsh
```

In der PowerShell (`PS /root>`):

```powershell
IEX (IWR 'https://raw.githubusercontent.com/redcanaryco/invoke-atomicredteam/master/install-atomicredteam.ps1' -UseBasicParsing)
Install-AtomicRedTeam -getAtomics
Import-Module ~/AtomicRedTeam/invoke-atomicredteam/Invoke-AtomicRedTeam.psd1 -Force
```

### Windows-VM (`win-lab`)

**PowerShell als Administrator**:

```powershell
# NUR in der Test-VM: Defender-Ausnahme für den Atomic-Ordner
New-Item -ItemType Directory -Force C:\AtomicRedTeam | Out-Null
Add-MpPreference -ExclusionPath C:\AtomicRedTeam

Set-ExecutionPolicy Bypass -Scope Process -Force
IEX (IWR 'https://raw.githubusercontent.com/redcanaryco/invoke-atomicredteam/master/install-atomicredteam.ps1' -UseBasicParsing)
Install-AtomicRedTeam -getAtomics
Import-Module C:\AtomicRedTeam\invoke-atomicredteam\Invoke-AtomicRedTeam.psd1 -Force
```

### So benutzt du einen Test

```powershell
Invoke-AtomicTest T1033 -ShowDetailsBrief              # welche Tests gibt es? (Nummern prüfen!)
Invoke-AtomicTest T1033 -TestNumbers 2 -ShowDetails    # was macht Test 2 genau?
Invoke-AtomicTest T1033 -TestNumbers 2 -CheckPrereqs   # Voraussetzungen erfüllt?
Invoke-AtomicTest T1033 -TestNumbers 2                 # ausführen
Invoke-AtomicTest T1033 -TestNumbers 2 -Cleanup        # aufräumen
```

> Die Testnummern können sich in neuen Versionen von Atomic Red Team verschieben. Vor dem
> Ausführen immer mit `-ShowDetailsBrief` prüfen, dass Nummer und Name übereinstimmen.

---

## 10.2 Linux-Übungen (Acer)

Vorher am Acer: auditd aus [Schritt 5.6](05-erkennung.md#56-befehle-überwachen-mit-auditd-linux)
eingerichtet? Sonst sind die Discovery-Tests im SOC unsichtbar.

| # | Technik | Ausführen (in `sudo pwsh`) | Im Dashboard suchen | Erwartet |
|---|---|---|---|---|
| L1 | **T1033** User Discovery | `Invoke-AtomicTest T1033 -TestNumbers 2` | `agent.name:acer-lab and rule.id:80792` | 🟡 Befehle sichtbar (`whoami`, `who` …), **kein** Alarm |
| L2 | **T1082** System Information | `Invoke-AtomicTest T1082 -TestNumbers 3` | wie L1 | 🟡 `uname`, `cat /etc/os-release` … |
| L3 | **T1053.003** Cron-Job | `Invoke-AtomicTest T1053.003 -TestNumbers 3` | `agent.name:acer-lab and rule.groups:syscheck` | ✅ Datei `/etc/cron.d/persistevil` hinzugefügt (FIM, sofort) |
| L4 | **T1136.001** Lokales Konto | `Invoke-AtomicTest T1136.001 -TestNumbers 1` | `agent.name:acer-lab and rule.groups:adduser` | ✅ „New user added to the system“ (`evil_user`) |
| L5 | **T1098.004** SSH-Schlüssel | (Bash) siehe [Schritt 5.3](05-erkennung.md#übung-persistenz-acer--regel-100130) | `rule.id:100130` | ✅ Level 10 → Telegram |
| L6 | **T1059** Hacker-Werkzeug | (Bash) `nc -zv 192.168.2.3 22` | `rule.id:100120` | ✅ Level 12 → Telegram |

**Aufräumen** (wichtig!):

```powershell
Invoke-AtomicTest T1053.003 -TestNumbers 3 -Cleanup
Invoke-AtomicTest T1136.001 -TestNumbers 1 -Cleanup
```

> 💡 **Beobachtung:** L1 und L2 erzeugen **keinen** Alarm – Erkundungsbefehle sind auch für
> Admins alltäglich. Ein einzelnes `whoami` ist harmlos; **zehn Erkundungsbefehle in einer
> Minute** sind es eher nicht. Genau diese Lücke schließt du in 10.7.

---

## 10.3 Windows-Übungen

### Variante A: Windows-VM mit Atomic Red Team (empfohlen)

PowerShell **als Administrator** in `win-lab`, Modul importiert (10.1):

| # | Technik | Ausführen | Im Dashboard suchen | Erwartet |
|---|---|---|---|---|
| W1 | **T1033** whoami | `Invoke-AtomicTest T1033 -TestNumbers 8` | `agent.name:win-lab and rule.id:100110` | ✅ eigene Regel 100110 |
| W2 | **T1547.001** Run-Key | `Invoke-AtomicTest T1547.001 -TestNumbers 1` | `agent.name:win-lab and data.win.system.eventID:13` | 🟡 Sysmon-Ereignis 13 (Registry geändert) |
| W3 | **T1547.001** Autostart-Ordner | `Invoke-AtomicTest T1547.001 -TestNumbers 6` | `rule.id:100140` | ✅ eigene Regel 100140 (Level 10) |
| W4 | **T1136.001** Lokales Konto | `Invoke-AtomicTest T1136.001 -TestNumbers 4` | `agent.name:win-lab and data.win.system.eventID:4720` | ✅ Konto erstellt (Windows-Ereignis 4720) |

**Aufräumen:**

```powershell
Invoke-AtomicTest T1547.001 -TestNumbers 1 -Cleanup
Invoke-AtomicTest T1547.001 -TestNumbers 6 -Cleanup
Invoke-AtomicTest T1136.001 -TestNumbers 4 -Cleanup
```

Danach in VirtualBox zum Snapshot „sauber“ zurückkehren.

### Variante B: Direkt auf dem HP – nur diese Handbefehle

Ohne Atomic Red Team und **ohne** Defender-Ausnahme. Jede Zeile ist harmlos und wird
direkt wieder aufgeräumt. PowerShell **als Administrator**:

```powershell
# W1 – Erkundung (T1033)
whoami /all

# W2 – Run-Key (T1547.001): Notepad würde bei jedem Start geöffnet
reg add "HKLM\Software\Microsoft\Windows\CurrentVersion\Run" /v SOC-Test /t REG_SZ /d "C:\Windows\System32\notepad.exe" /f
reg delete "HKLM\Software\Microsoft\Windows\CurrentVersion\Run" /v SOC-Test /f

# W3 – Autostart-Ordner (T1547.001)
Set-Content "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup\soc-test.txt" "Test"
Start-Sleep 30
Remove-Item "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup\soc-test.txt"

# W4 – Lokales Konto (T1136.001)
net user soc-test "Test-Passwort-2026!" /add
net user soc-test /delete
```

### W5 – Schadsoftware-Testdatei (EICAR), VM oder HP

Die **EICAR-Testdatei** ist ein weltweiter Standard: eine harmlose Textzeile, die jeder
Virenscanner absichtlich als „Virus“ meldet – ideal, um die Kette
*Defender erkennt → Wazuh meldet* zu prüfen.

```powershell
Set-Content -Path "$env:TEMP\eicar.txt" -Value 'X5O!P%@AP[4\PZX54(P^)7CC)7}$EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*'
```

Defender schlägt sofort Alarm und entfernt die Datei.
Im Dashboard: `data.win.system.eventID:1116` (Defender hat Schadsoftware erkannt).

---

## 10.4 Netzwerk-Übungen

| # | Technik | Ausführen | Erwartet | Was du lernst |
|---|---|---|---|---|
| N1 | **T1046** Port-Scan auf den **Acer** | Mac: `nmap 192.168.2.<acer>` | ❌ **nichts** | Suricata sieht nur Verkehr von/zum Orange Pi – eine echte **Sichtbarkeitslücke** |
| N2 | **T1046** Port-Scan auf den **Orange Pi** | Acer: `sudo nmap -sS 192.168.2.3` | ✅ Suricata „ET SCAN …“ + auf dem Acer 100120 (nmap) | gleiche Technik, andere Sichtbarkeit |
| N3 | **T1110** SSH-Brute-Force | Mac → Acer, Schleife aus [Schritt 7.2](07-active-response.md#72-test-brute-force-vom-mac-auf-den-acer) | ✅ 5712 → 651 → Telegram | Erkennung + automatische Reaktion |
| N4 | DNS zu blockierter Domain | umgestelltes Gerät: `nslookup doubleclick.net` | 🟡 100301 | DNS-Sicht aufs ganze Netz |

`nmap` auf dem Mac: `brew install nmap` (Homebrew) – oder die Kali-VM benutzen.

> 💡 **N1 vs. N2** ist eine der wichtigsten Lektionen: Ein SOC erkennt nur, was es
> **sehen** kann. In der Erkennungs-Matrix (unten) ist N1 deshalb ❌ – mögliche
> Maßnahmen: Switch mit Port-Spiegelung, oder Suricata/Firewall-Logs auf dem Acer.

---

## 10.5 So arbeitet ein SOC-Analyst einen Alarm ab

Für **jeden** Alarm dieselben vier Fragen – das ist **Triage**:

1. **Was genau ist passiert?** Regel-Beschreibung, Level, MITRE-Technik lesen.
2. **Wer und wo?** Agent, Benutzer (`data.dstuser`, `data.win.eventdata.user`,
   `data.audit.auid`), Quell-IP (`data.srcip`).
3. **Was passierte davor und danach?** Im Dashboard den Zeitraum ±10 Minuten um den Alarm
   wählen und nur nach dem Agent filtern (`agent.name:acer-lab`) – so entsteht die Zeitlinie.
4. **Erwartet oder nicht?** Passt es zu einer geplanten Tätigkeit (Update, du selbst)?
   → **Fehlalarm / erwartet** (ggf. Tuning, Schritt 5.7) · sonst → **Vorfall** → 10.6.

**Nützliche Suchen** (Threat Hunting → Events):

| Frage | Suche |
|---|---|
| Alles Wichtige der letzten 24 h | `rule.level >= 7` |
| Alles von einer IP | `data.srcip:192.168.2.20` |
| Alle Persistenz-Techniken | `rule.mitre.tactic:Persistence` |
| Alle ausgeführten Befehle eines Benutzers (Linux) | `rule.id:80792 and data.audit.auid:1000` |
| Alle Prozessstarts (Windows) | `rule.groups:sysmon_event1` |

---

## 10.6 Abschlussübung: Ein kompletter „Einbruch“

Jetzt spielst du einen ganzen Angriff nach – wie ein Angreifer, der Zugang zum Acer
erlangt hat. Danach rekonstruierst du ihn **nur mit dem SOC** und schreibst einen Bericht.

**Teil 1 – Angreifen** (Zeit notieren!). Am Acer, im Terminal:

```bash
whoami; id; uname -a; cat /etc/os-release; ip a; ss -tulpn     # 1. Erkundung
nc -zv 192.168.2.3 22                                          # 2. Werkzeug
echo "ssh-ed25519 AAAATEST test@angreifer" >> ~/.ssh/authorized_keys   # 3. Hintertür
echo '*/5 * * * * root echo hallo > /tmp/atomic.log' | sudo tee /etc/cron.d/persistevil  # 4. Persistenz
sudo useradd -M -r -s /bin/bash evil_user                      # 5. eigenes Konto
```

Dann vom Mac aus die Brute-Force-Schleife aus Schritt 7.2 (6. „Angreifer kommt zurück“).

**Teil 2 – Untersuchen.** Ohne auf die Liste oben zu schauen:

- Welche Alarme kamen (Telegram + Dashboard)? In welcher Reihenfolge?
- Rekonstruiere die Zeitlinie für `acer-lab` aus dem Dashboard.
- Welche MITRE-Taktiken siehst du? (MITRE-ATT&CK-Ansicht)
- Welche Schritte waren **unsichtbar** oder nur über Threat Hunting zu finden?

**Teil 3 – Reagieren** (aufräumen = „Eradication“):

```bash
sed -i '/test@angreifer/d' ~/.ssh/authorized_keys
sudo rm -f /etc/cron.d/persistevil /tmp/atomic.log
sudo userdel evil_user
```

**Teil 4 – Dokumentieren:** Vorlage [vorlagen/incident-bericht.md](vorlagen/incident-bericht.md)
kopieren nach `docs/incidents/<datum>-uebung-einbruch-acer.md` und ausfüllen. Ergebnisse
in die [Erkennungs-Matrix](vorlagen/erkennungs-matrix.md) eintragen.

> 💡 Dieser Bericht ist ein sehr gutes Stück für dein **Portfolio** (z. B. GitHub oder
> Bewerbungen im Security-Bereich): Er zeigt, dass du ein SOC aufbauen, betreiben und
> einen Vorfall nachvollziehbar aufarbeiten kannst.

---

## 10.7 Erkennungslücke schließen: Erkundung in Serie

**Problem aus 10.2:** Einzelne Erkundungsbefehle lösen keinen Alarm aus. Ein Angreifer
führt aber typischerweise **viele davon kurz hintereinander** aus.

**Aufgabe:** Schreibe zwei Regeln in `wazuh/config/rules/local_rules.xml`:

1. eine Regel (Level 3), die einzelne Erkundungsbefehle aus dem auditd-Log markiert
   (`whoami`, `id`, `uname`, `hostname`, `ip`, `ifconfig`, `ss`, `netstat`, `ps`),
2. eine Regel (Level 10), die auslöst, wenn **derselbe Benutzer** mindestens **5** davon
   innerhalb von **60 Sekunden** ausführt.

Tipps: `if_sid 80792`, Feld `audit.command`, die Attribute `frequency` und `timeframe`,
`<if_matched_sid>` und `<same_field>`. Testen mit der Erkundungszeile aus 10.6.

<details>
<summary>Lösungsvorschlag (erst selbst probieren!)</summary>

```xml
<group name="local,homelab,">

  <rule id="100500" level="3">
    <if_sid>80792</if_sid>
    <field name="audit.command" type="pcre2">^(whoami|id|uname|hostname|ip|ifconfig|ss|netstat|ps)$</field>
    <description>Linux: Erkundungsbefehl $(audit.command) (Benutzer-ID $(audit.auid))</description>
    <mitre><id>T1082</id></mitre>
  </rule>

  <rule id="100501" level="10" frequency="5" timeframe="60">
    <if_matched_sid>100500</if_matched_sid>
    <same_field>audit.auid</same_field>
    <description>Linux: viele Erkundungsbefehle in kurzer Zeit (Benutzer-ID $(audit.auid)) – möglicher Angreifer</description>
    <mitre><id>T1082</id><id>T1033</id></mitre>
  </rule>

</group>
```

Einspielen: committen, auf dem Orange Pi `git pull` und `./scripts/apply-config.sh`.
Danach die Erkundungszeile aus 10.6 erneut ausführen → Alarm 100501 → Telegram.

Bedenke: Auch du als Admin tippst manchmal schnell `ip a; ps; ss`. Ist die Regel zu
empfindlich, `frequency` erhöhen – das ist Tuning (Schritt 5.7).

</details>

---

## Fertig, wenn …

- [ ] Atomic Red Team auf dem Acer (und ggf. der Windows-VM) installiert
- [ ] Linux-Übungen L1–L6 ausgeführt, aufgeräumt, im Dashboard gefunden
- [ ] Windows-Übungen W1–W5 (Variante A oder B) ausgeführt und gefunden
- [ ] Netzwerk-Übungen N1–N4, inkl. der Erkenntnis aus N1
- [ ] Abschlussübung 10.6 mit Incident-Bericht in `docs/incidents/`
- [ ] Erkennungs-Matrix ausgefüllt
- [ ] Mindestens eine Erkennungslücke mit einer eigenen Regel geschlossen (10.7)

🎉 **Damit ist dein Homelab-SOC komplett** – vom Aufbau über Erkennung und Reaktion bis
zur Analyse.

---

## Wie geht es weiter?

| Richtung | Ideen |
|---|---|
| **Mehr Sichtbarkeit** | Switch mit Port-Spiegelung für Suricata · Router-DNS auf AdGuard · weitere Geräte als Agent |
| **Mehr Erkennung** | Sigma-Regeln (herstellerneutrales Regelformat) nach Wazuh übertragen · Regeln für eigene Dienste |
| **Fallbearbeitung** | Shuffle-Workflow, der für jeden Level-10-Alarm einen Fall anlegt (z. B. in einem Ticket-System) |
| **Monitoring** | Uptime Kuma oder Zabbix (wie besprochen) – „läuft alles?“ zusätzlich zu „werde ich angegriffen?“ |
| **Anderes SOC kennenlernen** | Security Onion in einer VM auf dem HP und mit Wazuh vergleichen |
| **Üben mit fremden Daten** | Blue-Team-Plattformen und CTFs (z. B. TryHackMe-SOC-Pfad, LetsDefend, Blue Team Labs Online, CyberDefenders) |
| **Zertifizierungen** (falls beruflich interessant) | z. B. Blue Team Level 1 (BTL1), CompTIA CySA+ |

---

## Probleme und Lösungen

### `Install-AtomicRedTeam` schlägt fehl

- Internetverbindung? `IWR https://raw.githubusercontent.com -UseBasicParsing`
- Windows: wurde die Datei von Defender blockiert? Ausnahme nur in der **VM** setzen (10.1).

### `Invoke-AtomicTest`: „Prerequisites not met“

`-GetPrereqs` lädt fehlende Voraussetzungen – vorher mit `-ShowDetails` prüfen, **was**
geladen wird. Im Zweifel den Test überspringen.

### Ein Test erscheint nicht im Dashboard

1. Zeitraum im Dashboard richtig gewählt (oben rechts)?
2. Agent aktiv? (Agents management)
3. Welche Datenquelle braucht der Test? auditd (Linux-Befehle), Sysmon (Windows-Prozesse),
   FIM (Dateien) – läuft sie auf dem Gerät?
4. Ist es vielleicht nur ein Ereignis (Level < 3) und kein Alarm? Dann ist es eine
   **Erkennungslücke** → Matrix + 10.7.

### Nach den Übungen „klemmt“ etwas auf dem Acer

Aufräumbefehle aus 10.2 / 10.6 erneut ausführen; prüfen mit
`ls /etc/cron.d/`, `getent passwd evil_user`, `cat ~/.ssh/authorized_keys`.
