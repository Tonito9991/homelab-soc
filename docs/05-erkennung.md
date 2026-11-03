# Schritt 5 – Erkennung, MITRE ATT&CK, Schwachstellen, Dateiüberwachung, Härtung

Ziel: Du verstehst, **wie Wazuh Angriffe erkennt**, kannst die wichtigsten Module im
Dashboard lesen und bewerten – und schreibst deine **ersten eigenen Erkennungsregeln**.

> **Voraussetzung:** Agents sind verbunden ([Schritt 4](04-agents.md)).

| Abschnitt | Frage, die es beantwortet |
|---|---|
| 5.1 Regeln, Level, Alarme | Wie wird aus einer Logzeile ein Alarm? |
| 5.2 MITRE ATT&CK | Welche Angriffstechnik steckt hinter einem Alarm? |
| 5.3 Dateiüberwachung (FIM) | Hat jemand wichtige Dateien verändert? |
| 5.4 Schwachstellen-Scan | Welche installierte Software hat bekannte Sicherheitslücken? |
| 5.5 Konfigurationsprüfung (SCA/CIS) | Wie gut sind meine Geräte gehärtet? |
| 5.6 Befehle überwachen (auditd) | Wer hat unter Linux welches Programm ausgeführt? |
| 5.7 Eigene Regeln | Wie erkenne ich, was mir wichtig ist – und wie bekämpfe ich Fehlalarme? |

---

## Konfiguration in diesem Schritt einspielen

Alles, was dieser Schritt ändert, liegt bereits im Repo:

| Datei | Inhalt |
|---|---|
| `wazuh/agent-groups/linux/agent.conf` | + Dateiüberwachung in Echtzeit, + auditd-Log |
| `wazuh/agent-groups/windows/agent.conf` | + Dateiüberwachung der Autostart-Ordner |
| `wazuh/config/rules/local_rules.xml` | eigene Regeln 100100–100140 |
| `wazuh/config/lists/suspicious-programs` | Liste verdächtiger Programme für auditd |
| `wazuh/config/wazuh_cluster/wazuh_manager.conf` | Liste registriert |
| `wazuh/docker-compose.yml` | Regeln und Liste werden in den Manager eingebunden |

Auf dem Orange Pi:

```bash
cd ~/homelab-soc && git pull
cd wazuh
./scripts/apply-config.sh          # Manager-Konfiguration, Regeln und Listen einspielen
./scripts/agent-groups.sh           # verteilt die neuen agent.conf an die Agents
```

✅ **Prüfung:**

```bash
docker compose exec wazuh.manager grep -c "<rule id" /var/ossec/etc/rules/local_rules.xml   # mindestens 5 (kommt mit späteren Schritten dazu)
docker compose logs wazuh.manager | grep -iE "error|critical" | tail -5                      # nichts Neues
```

---

## 5.1 Wie aus einer Logzeile ein Alarm wird

```
Logzeile ──► Decoder ──────────────► Regeln ──────────────────► Alarm (wenn Level ≥ 3)
"Failed     zerlegt in Felder:        prüfen die Felder,          landet im Dashboard
 password   program=sshd,             z. B. Regel 5716             mit Level, MITRE-ID,
 for sonny  srcip=192.168.2.20,       "sshd: authentication        Agent, Zeitpunkt …
 from …"    dstuser=sonny             failed", Level 5
```

- **Decoder** verstehen das Format einer Logzeile und ziehen Felder heraus.
- **Regeln** prüfen diese Felder. Wazuh bringt rund **4000 Regeln** mit.
- Regeln bauen aufeinander auf: Eine Regel „5 fehlgeschlagene Logins in 2 Minuten“ setzt
  auf der Regel „ein fehlgeschlagener Login“ auf.

### Level – wie wichtig ist ein Alarm?

| Level | Bedeutung | Beispiel |
|---|---|---|
| 0 | ignorieren | bewusst stummgeschaltete Ereignisse |
| 2–4 | Information / geringe Bedeutung | erfolgreicher Login, Dienst gestartet |
| 5–7 | auffällig, prüfen | fehlgeschlagener Login, neuer Benutzer |
| 8–11 | wichtig | Brute-Force, Änderung an Systemdateien |
| 12–15 | **kritisch** | bekannte Schadsoftware, Rootkit, Angriff erfolgreich |

Gespeichert werden Ereignisse ab **Level 3**. In Schritt 6 (Shuffle) werden nur Alarme ab
Level ~10 aufs Handy geschickt.

### Übung: Regeln live testen (Ruleset test)

Dashboard → **☰ → Server management → Ruleset test**. Diese Zeile einfügen:

```
Nov  3 20:15:01 acer-lab sshd[1234]: Failed password for invalid user admin from 203.0.113.7 port 51234 ssh2
```

Das Ergebnis zeigt alle drei Phasen: wie die Zeile zerlegt wird (Felder), welche Regel
greift (ID, Level, Beschreibung) und welche MITRE-Technik zugeordnet ist.

Dasselbe geht auch auf dem Orange Pi im Terminal:

```bash
docker compose exec wazuh.manager /var/ossec/bin/wazuh-logtest
```

(Zeile einfügen, Enter; beenden mit `Ctrl + C`.)

---

## 5.2 MITRE ATT&CK

**MITRE ATT&CK** ist ein weltweit genutzter Katalog von Angriffstechniken – die
„gemeinsame Sprache“ von SOC-Teams. Er ist in **Taktiken** (das *Ziel* des Angreifers)
und **Techniken** (das *Wie*) gegliedert:

| Taktik (Ziel) | Beispiel-Technik | ID |
|---|---|---|
| Initial Access – reinkommen | Gültige Zugangsdaten verwenden | T1078 |
| Execution – Code ausführen | Befehlszeile / PowerShell | T1059 |
| Persistence – drinbleiben | Autostart-Eintrag, SSH-Schlüssel | T1547, T1098 |
| Privilege Escalation – mehr Rechte | sudo-Missbrauch | T1548 |
| Credential Access – Passwörter stehlen | Brute-Force | T1110 |
| Discovery – sich umsehen | `whoami`, Netzwerk scannen | T1033, T1046 |
| Command and Control – fernsteuern | Verbindung zu Angreifer-Server | T1071 |

Viele Wazuh-Regeln sind bereits einer Technik zugeordnet.

**Im Dashboard:** **☰ → Threat intelligence → MITRE ATT&CK**

- **Dashboard-Ansicht:** Welche Taktiken und Techniken kamen wie oft vor?
- **Framework-Ansicht:** Die ATT&CK-Matrix – Techniken mit Treffern sind hervorgehoben.
  Ein Klick zeigt die zugehörigen Alarme und eine Beschreibung der Technik.

> 💡 **SOC-Denkweise:** Ein einzelner Alarm sagt wenig. Siehst du aber auf einem Gerät
> nacheinander *Credential Access* (Brute-Force) → *Initial Access* (Login erfolgreich) →
> *Discovery* (`whoami`) → *Persistence* (neuer SSH-Schlüssel), ist das ein Einbruch,
> der Schritt für Schritt abläuft („Kill Chain“).

---

## 5.3 Dateiüberwachung (FIM – File Integrity Monitoring)

FIM merkt sich für überwachte Dateien eine Prüfsumme und meldet, wenn eine Datei
**angelegt, verändert oder gelöscht** wird. Angreifer verändern fast immer etwas:
Konfigurationen, Autostart-Einträge, SSH-Schlüssel.

| Was | Standard (Agent) | Ergänzt in diesem Repo |
|---|---|---|
| Linux `/etc`, `/bin`, `/sbin`, `/usr/bin` … | alle 12 Stunden | – |
| `/etc/ssh`, `/etc/cron.d`, `/etc/systemd/system` | – | **sofort (realtime)** |
| `sshd_config`, `/etc/sudoers.d` | – | sofort **+ zeigt die Änderung** (report_changes) |
| `authorized_keys` in `/home` und `/root` | – | sofort + eigene Regel **100130** (Level 10) |
| Windows Registry-Autostarts (Run-Keys) | ja | – |
| Windows Autostart-Ordner | – | sofort + eigene Regel **100140** (Level 10) |

**Im Dashboard:** **☰ → Endpoint security → File Integrity Monitoring**

### Übung FIM (Acer)

```bash
# 1. Datei anlegen → Alarm "File added to the system"
echo "# Test" | sudo tee /etc/ssh/sshd_config.d/99-test.conf

# 2. Ändern → Alarm "Integrity checksum changed" – mit der Änderung im Alarm (report_changes)
echo "# geaendert" | sudo tee -a /etc/ssh/sshd_config.d/99-test.conf

# 3. Aufräumen → Alarm "File deleted"
sudo rm /etc/ssh/sshd_config.d/99-test.conf
```

Im Dashboard unter **Events** nach `agent.name:acer-lab and rule.groups:syscheck` filtern.
Im Alarm steht unter `syscheck.diff`, welche Zeile hinzugekommen ist.

### Übung Persistenz (Acer) – Regel 100130

```bash
echo "ssh-ed25519 AAAATEST test@angreifer" >> ~/.ssh/authorized_keys
```

✅ Erwartet: Alarm **100130 „SSH-Schlüsseldatei verändert“** (Level 10, MITRE T1098.004).
Danach die Testzeile wieder entfernen:

```bash
sed -i '/test@angreifer/d' ~/.ssh/authorized_keys
```

### Übung Persistenz (HP) – Regel 100140

Explorer → Adresszeile `shell:startup` → Enter. Dort eine leere Textdatei `test.txt`
anlegen, kurz warten, wieder löschen.

✅ Erwartet: Alarm **100140 „Datei im Autostart-Ordner“**.

---

## 5.4 Schwachstellen-Scan (Vulnerability Detection)

Jeder Agent meldet, welche Software in welcher Version installiert ist. Der Manager
gleicht das mit einer Datenbank bekannter Sicherheitslücken (**CVEs**) ab, die er
stündlich aus dem Internet aktualisiert. Das ist im Manager bereits eingeschaltet.

**Im Dashboard:** **☰ → Threat intelligence → Vulnerability Detection**

| Begriff | Bedeutung |
|---|---|
| **CVE** | eindeutige Nummer einer Sicherheitslücke, z. B. `CVE-2024-6387` |
| **CVSS / Severity** | Schweregrad: Low, Medium, **High**, **Critical** |
| **Package** | betroffenes Programm + installierte Version |
| **Fixed in / Remediation** | ab welcher Version die Lücke geschlossen ist |

> Der erste Scan nach dem Anbinden eines Agents kann **bis zu einer Stunde** dauern.

### Übung: Schwachstellen bewerten und beheben

1. Filter auf **Critical** und **High** setzen. Pro Gerät notieren: Wie viele? Welche Programme?
2. **Priorisieren** wie im SOC – zuerst Lücken, die
   - kritisch sind **und** für die es ein Update gibt,
   - in Programmen stecken, die vom Netzwerk aus erreichbar sind (z. B. `openssh-server`),
   - den Browser oder das Betriebssystem betreffen.
3. **Beheben:**
   - Linux: `sudo apt update && sudo apt full-upgrade -y`
   - Windows: Einstellungen → Windows Update, Programme selbst aktualisieren
4. **Nachweisen:** Beim nächsten Scan verschwinden behobene Lücken aus der Liste.
   Was bleibt, hat oft (noch) kein Update – das ist ein „akzeptiertes Risiko“.

---

## 5.5 Konfigurationsprüfung (SCA – Security Configuration Assessment)

SCA prüft jedes Gerät regelmäßig gegen eine **Sicherheits-Checkliste** – meist den
**CIS Benchmark** für das jeweilige Betriebssystem (z. B. „CIS Ubuntu 24.04“,
„CIS Microsoft Windows 11“). Ergebnis: ein **Score in Prozent** und eine Liste von
bestandenen / nicht bestandenen Prüfungen, jeweils mit Begründung und Anleitung zur Behebung.

**Im Dashboard:** **☰ → Endpoint security → Configuration Assessment** → Agent wählen

> Für sehr neue Systeme (z. B. Debian 13 auf dem Orange Pi) gibt es eventuell noch keine
> passende CIS-Richtlinie – dann zeigt SCA dort nur wenige oder keine Prüfungen.

### Übung: Den Acer härten

1. Score des Acer notieren.
2. Drei **nicht bestandene** Prüfungen auswählen, die du verstehst – z. B. zu SSH
   (`PermitRootLogin`, `MaxAuthTries`), Passwort-Regeln oder unnötigen Diensten.
3. „Rationale“ (warum?) und „Remediation“ (wie beheben?) lesen und umsetzen.
4. Neuen Scan auslösen: `sudo systemctl restart wazuh-agent` (sonst alle 12 Stunden).
5. Score vergleichen.

> ⚠️ **Nicht blind alles umsetzen.** CIS-Benchmarks sind für Server in Firmen gedacht.
> Manche Empfehlungen (z. B. Firewall-Regeln, Partitionierung, deaktivierte USB-Geräte)
> können einen Desktop oder dein Homelab lahmlegen. Immer zuerst verstehen, dann ändern –
> und notieren, was du geändert hast.

---

## 5.6 Befehle überwachen mit auditd (Linux)

Linux protokolliert normalerweise **nicht**, welche Programme ausgeführt werden.
**auditd** (Linux Audit Daemon) kann das. Wazuh wertet das Audit-Log aus und – mit
unserer eigenen Regel **100120** – alarmiert, wenn ein Programm aus der Liste
`config/lists/suspicious-programs` gestartet wird (z. B. `nc`, `nmap`, `socat`).

### auditd einrichten (Acer, optional auch Orange Pi)

```bash
sudo apt install -y auditd

# Jede Programmausführung durch echte Benutzer (auid >= 1000) mit dem Schlüssel "audit-wazuh-c" protokollieren
echo "-a exit,always -F arch=b64 -S execve -F auid>=1000 -F auid!=-1 -k audit-wazuh-c" \
  | sudo tee /etc/audit/rules.d/wazuh.rules
sudo augenrules --load

sudo auditctl -l      # zeigt die Regel
```

Der Schlüssel `audit-wazuh-c` ist Wazuh bereits bekannt (Liste `audit-keys`) – die
Ereignisse werden als „Audit: Command“ (Regel 80792) erkannt.

> Auf dem Orange Pi erzeugen auch Docker-Container viele Programmstarts. Dort auditd
> erst einschalten, wenn alles andere stabil läuft.

### Übung (Acer)

```bash
nc -zv 192.168.2.3 1514
```

✅ Erwartet: Alarm **100120 „Linux: verdächtiges Programm ausgeführt: nc“** (Level 12).

> 💡 Genau so arbeiten echte SOCs: `nc` ist an sich harmlos – ein Admin benutzt es zum
> Testen (wie wir in Schritt 4). Für einen Angreifer ist es aber ein Werkzeug, um eine
> Hintertür zu öffnen. Der Analyst prüft: *Wer* hat es ausgeführt, *wann*, *mit welchen
> Parametern*, und passte das zu einer geplanten Tätigkeit?

---

## 5.7 Eigene Regeln

Eigene Regeln stehen in **`wazuh/config/rules/local_rules.xml`** im Repo. Sie werden beim
Start des Managers eingespielt. **Nicht** im Dashboard-Editor ändern – das würde beim
nächsten Neustart überschrieben.

### Die mitgelieferten Regeln

| ID | Level | Erkennt | MITRE |
|---|---|---|---|
| 100100 | 10 | Erfolgreicher SSH-Login von außerhalb des Heimnetzes (`192.168.0.0/16`) | T1078 |
| 100110 | 6 | `whoami.exe` unter Windows (Sysmon) | T1033 |
| 100120 | 12 | Verdächtiges Programm unter Linux (auditd + Liste) | T1059 |
| 100130 | 10 | `authorized_keys` verändert | T1098.004 |
| 100140 | 10 | Datei im Windows-Autostart-Ordner | T1547.001 |

### Aufbau einer Regel

```xml
<rule id="100110" level="6">                         <!-- eigene ID ab 100000, Wichtigkeit -->
  <if_group>sysmon_event1</if_group>                  <!-- baut auf: Sysmon "Prozess gestartet" -->
  <field name="win.eventdata.image" type="pcre2">(?i)\\whoami\.exe$</field>   <!-- Bedingung -->
  <description>Windows: whoami ausgeführt von $(win.eventdata.user)</description>
  <mitre><id>T1033</id></mitre>                       <!-- Angriffstechnik -->
</rule>
```

- `if_sid` / `if_group`: Die Regel prüft nur Ereignisse, auf die schon eine andere Regel
  (ID) bzw. Regelgruppe gepasst hat.
- `field`: Bedingung auf ein Feld des Decoders (die Feldnamen siehst du im Ruleset test
  oder in den Details eines Alarms im Dashboard).
- `$(feld)` in der Beschreibung wird durch den Wert aus dem Ereignis ersetzt.

### Arbeitsablauf für neue Regeln

1. Im Dashboard ein passendes Ereignis suchen und seine **Felder** ansehen.
2. Regel in `local_rules.xml` schreiben (am Mac im Repo oder direkt auf dem Orange Pi).
3. Im **Ruleset test** mit einer echten Logzeile prüfen, dass die Regel greift.
4. Committen, auf dem Orange Pi `git pull` und `./scripts/apply-config.sh`.
5. Im Dashboard prüfen, dass der Alarm erscheint.

### Übung: Einen Fehlalarm stummschalten (Tuning)

Auf dem Orange Pi hat die Firewall interne Docker-Rundrufe geblockt
(siehe `journalctl`, Zeilen mit `[UFW BLOCK] … DPT=5355`). Das ist harmlos
(LLMNR – Namensauflösung im lokalen Netz), kann aber viele Alarme erzeugen.

1. Im Dashboard nach `agent.name:soc-orangepi and data.dstport:5355` suchen.
   Gibt es Treffer: **Regel-ID** (`rule.id`) notieren.
2. In `local_rules.xml` eine Regel mit **Level 0** ergänzen (ersetze `XXXX` durch die notierte ID):

   ```xml
   <rule id="100150" level="0">
     <if_sid>XXXX</if_sid>
     <dstport>5355</dstport>
     <description>UFW: LLMNR-Rundrufe (Port 5355) ignorieren – harmlos</description>
   </rule>
   ```

3. Mit dem Ruleset test prüfen (eine `[UFW BLOCK]`-Zeile aus `journalctl` einfügen), dann
   einspielen.

> 💡 **Tuning** ist ein großer Teil echter SOC-Arbeit: Zu viele Fehlalarme führen dazu,
> dass echte Alarme übersehen werden („Alert Fatigue“). Jede stummgeschaltete Regel
> sollte aber begründet und dokumentiert sein – deshalb steht sie im Repo.

---

## Fertig, wenn …

- [ ] Konfiguration eingespielt, `local_rules.xml` hat 5 Regeln im Manager
- [ ] Ruleset test mit der SSH-Beispielzeile ausprobiert
- [ ] MITRE-ATT&CK-Ansicht zeigt Techniken mit Treffern
- [ ] FIM-Übung: Datei anlegen/ändern/löschen erscheint, inkl. `syscheck.diff`
- [ ] Regel 100130 (authorized_keys) hat ausgelöst
- [ ] Schwachstellen für Acer und HP angesehen, mindestens ein Update eingespielt
- [ ] SCA-Score des Acer notiert, drei Prüfungen behoben, Score verglichen
- [ ] (optional) auditd auf dem Acer, Regel 100120 hat bei `nc` ausgelöst

Weiter mit Schritt 6: Shuffle – Alarme anreichern und aufs Handy schicken.

---

## Probleme und Lösungen

### Manager startet nach dem Einspielen eigener Regeln nicht

Meist ein Tippfehler in `local_rules.xml`:

```bash
docker compose logs wazuh.manager | grep -iE "error|critical" | tail -20
```

Die Meldung nennt Datei und Regel-ID. Fehler im Repo korrigieren, `git pull`,
`./scripts/apply-config.sh`.

### Eigene Regel greift nicht

- Im **Ruleset test** prüfen: Greift die Basisregel (`if_sid` / `if_group`) überhaupt?
- Stimmt der **Feldname**? In den Details eines passenden Alarms nachsehen
  (z. B. heißt das Feld `data.win.eventdata.image` im Dashboard, in der Regel aber
  `win.eventdata.image` – ohne `data.`).
- Wurde der Manager nach dem `git pull` neu gestartet?

### FIM meldet nichts

- Hat der Agent die neue Gruppen-Konfiguration? Auf dem Agent:
  `sudo cat /var/ossec/etc/shared/agent.conf` (Linux) – muss die `<syscheck>`-Einträge enthalten.
- Agent neu starten: `sudo systemctl restart wazuh-agent` bzw. `Restart-Service WazuhSvc`.

### Windows-Autostart-Ordner wird nicht überwacht (Regel 100140 löst nicht aus)

Die Konfiguration nutzt den Platzhalter `C:\Users\*\…`. Meldet das Agent-Log
(`C:\Program Files (x86)\ossec-agent\ossec.log`) dazu eine Warnung, in
`wazuh/agent-groups/windows/agent.conf` den Platzhalter durch den echten Benutzernamen
ersetzen, z. B. `C:\Users\sonny\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup`,
und `./scripts/agent-groups.sh` erneut ausführen.

### Schwachstellen-Liste bleibt leer

- Erster Scan dauert bis zu einer Stunde.
- Der Manager braucht Internetzugang, um die CVE-Datenbank zu laden:
  `docker compose logs wazuh.manager | grep -i vulnerab | tail`
