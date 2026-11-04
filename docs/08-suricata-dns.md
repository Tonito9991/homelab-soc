# Schritt 8 – Netzwerk sichtbar machen: Suricata und DNS-Filter

Ziel: Dein SOC sieht nicht nur, was **auf** den Geräten passiert, sondern auch, was **im
Netzwerk** passiert – mit einem Netzwerk-IDS (**Suricata**) und einem DNS-Filter
(**AdGuard Home**), der nebenbei Werbung und gefährliche Domains für alle Geräte blockiert.

> **Voraussetzung:** Wazuh läuft, der Orange Pi ist als Agent verbunden
> ([Schritt 4](04-agents.md)), eigene Regeln sind eingespielt ([Schritt 5](05-erkennung.md)).

## Was sieht der Orange Pi – ohne Switch mit Port-Spiegelung?

Ein Netzwerk-IDS kann nur Verkehr analysieren, der an seiner Netzwerkkarte vorbeikommt.
Deine Geräte hängen per WLAN direkt am Router – ihr Verkehr ins Internet läuft also
**nicht** über den Orange Pi.

```
                 Internet
                    │
            ┌───────┴────────┐
            │ Router / WLAN  │
            └──┬─────┬─────┬─┘
     WLAN      │     │     │  LAN
   ┌───────────┘     │     └──────────────┐
   ▼                 ▼                    ▼
  HP               Acer             Orange Pi (SOC)
   │                 │               ├─ Suricata: sieht Verkehr VON/ZUM Orange Pi
   │   DNS-Anfrage   │               └─ AdGuard Home (DNS): sieht JEDE DNS-Anfrage
   └────────────────►┴──────────────►     aller Geräte, die ihn als DNS-Server nutzen
```

Der Trick: **DNS**. Bevor ein Gerät irgendeine Verbindung aufbaut (Webseite, App,
Schadsoftware zum Steuerserver), fragt es per DNS nach der Adresse. Ist der Orange Pi
der **DNS-Server**, sieht er diese Anfragen von allen Geräten – und Suricata sieht sie auch,
weil sie an den Orange Pi gehen.

| Werkzeug | Sieht | Erkennt / bewirkt |
|---|---|---|
| **Suricata** | Verkehr von und zum Orange Pi (inkl. DNS-Anfragen aller Geräte, Port-Scans gegen den Orange Pi, Zugriffe auf Dashboard/SSH) | Angriffe nach ~50 000 Regeln (ET Open), Protokoll-Metadaten |
| **AdGuard Home** | Jede DNS-Anfrage aller Geräte, die ihn nutzen | Blockiert Werbung, Tracker, Phishing/Malware-Domains · Wazuh sieht, **welches Gerät welche Domain** anfragt |

> 💡 **Ausblick:** Mit einem günstigen Switch mit Port-Spiegelung (ca. 30–50 CHF) könnte
> Suricata über den **zweiten LAN-Port** des Orange Pi den gesamten Verkehr eines Geräts
> oder Netzes mitlesen. Die Konfiguration hier lässt sich dann einfach erweitern
> (`SURICATA_INTERFACE`).

### Neue Dateien

```
suricata/
├── docker-compose.yml               Suricata (Host-Netzwerk, passiv)
├── .env.example                     Version + Netzwerkkarte
└── systemd/suricata-maintenance.*   täglich: Regeln aktualisieren + Logs rotieren
adguard/
├── docker-compose.yml               AdGuard Home (DNS auf Port 53, Oberfläche auf 8080)
└── .env.example                     Version
wazuh/agent-groups/soc-server/agent.conf   Orange Pi liest eve.json + querylog.json
wazuh/config/rules/local_rules.xml         + Regeln 100200–100302
```

### RAM

| | RAM ca. |
|---|---|
| Wazuh + Shuffle (Schritte 3–6) | 9–10 GB |
| Suricata mit ET-Open-Regeln | 0,5–1 GB |
| AdGuard Home | 0,1 GB |
| **Summe** | **ca. 11–12 GB von 15 GB** |

---

## 8.1 Suricata installieren

```bash
cd ~/homelab-soc && git pull
cd suricata
cp .env.example .env
ip -br a                     # Name der Netzwerkkarte mit der IP des Orange Pi (z. B. enP4p65s0)
nano .env                    # SURICATA_INTERFACE prüfen/anpassen
docker compose up -d
docker compose logs -f       # beenden mit Ctrl+C
```

Beim ersten Start legt das Image eine Standard-Konfiguration an. Noch hat Suricata
**keine Regeln** – die Meldung `No rule files match the pattern` ist deshalb normal.

### Regeln laden (ET Open)

**ET Open** (Emerging Threats Open) ist ein kostenloser, täglich aktualisierter Regelsatz
mit Zehntausenden Erkennungsregeln (Schadsoftware, Exploits, Scans, verdächtige DNS …).

```bash
docker exec --user suricata suricata suricata-update -f
```

`suricata-update` lädt die Regeln und lässt Suricata sie danach automatisch neu laden.

✅ **Prüfung:**

```bash
sudo tail -5 /var/log/suricata/suricata.log    # "... rules successfully loaded"
sudo tail -3 /var/log/suricata/eve.json        # JSON-Zeilen (flow, dns, stats ...)
```

### Tägliche Wartung einrichten

Damit Regeln aktuell bleiben und die Logs die SSD nicht füllen:

```bash
sudo cp ~/homelab-soc/suricata/systemd/suricata-maintenance.* /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now suricata-maintenance.timer
systemctl list-timers suricata-maintenance.timer      # nächster Lauf: täglich ~04:30
```

---

## 8.2 AdGuard Home installieren

### Port 53 frei?

DNS benutzt Port 53. Auf manchen Systemen belegt ihn schon ein lokaler Dienst:

```bash
sudo ss -lntup | grep ':53 '
```

- **Keine Ausgabe** → frei, weiter.
- **`systemd-resolved`** → dessen lokalen DNS-Zwischenspeicher abschalten:

  ```bash
  sudo mkdir -p /etc/systemd/resolved.conf.d
  printf '[Resolve]\nDNSStubListener=no\n' | sudo tee /etc/systemd/resolved.conf.d/adguardhome.conf
  sudo ln -sf /run/systemd/resolve/resolv.conf /etc/resolv.conf
  sudo systemctl restart systemd-resolved
  ```

### Starten

```bash
cd ~/homelab-soc/adguard
cp .env.example .env
sudo mkdir -p /srv/adguardhome/work /srv/adguardhome/conf
docker compose up -d
```

Firewall-Regeln zur Dokumentation ergänzen (Docker-Ports umgehen ufw zwar, so ist aber
festgehalten, was offen sein soll):

```bash
sudo ufw allow 53 comment 'DNS (AdGuard Home)'
sudo ufw allow 8080/tcp comment 'AdGuard Home Oberfläche'
```

### Einrichtungs-Assistent

Am Mac im Browser: **`http://192.168.2.3:3000`**

| Seite | Einstellung |
|---|---|
| Admin-Weboberfläche | Netzwerkschnittstelle **Alle**, Port **80** (wird außen zu 8080) |
| DNS-Server | Netzwerkschnittstelle **Alle**, Port **53** |
| Benutzer | Benutzername + **starkes Passwort** (Passwort-Manager) |

Danach ist AdGuard Home unter **`http://192.168.2.3:8080`** erreichbar
(Port 3000 wird nicht mehr gebraucht.)

Den Einrichtungs-Port danach schließen – **nicht** mit ufw (Docker-Ports umgehen ufw),
sondern in `adguard/docker-compose.yml` die Zeile `- "3000:3000/tcp"` mit `#` auskommentieren:

```bash
cd ~/homelab-soc/adguard
sed -i 's|^\(\s*\)- "3000:3000/tcp"|\1# - "3000:3000/tcp"|' docker-compose.yml
docker compose up -d
```

(Diese Änderung gilt nur lokal auf dem Orange Pi. Bei `git pull` meldet Git dann eine lokale
Änderung – mit `git checkout adguard/docker-compose.yml` zurücksetzen, pullen, erneut auskommentieren.)

### Empfohlene Einstellungen

In der Oberfläche:

1. **Einstellungen → DNS-Einstellungen → Upstream-DNS-Server:** verschlüsselte Server
   eintragen, z. B.

   ```
   https://dns.quad9.net/dns-query
   https://dns.cloudflare.com/dns-query
   ```

   → DNS-Anfragen ins Internet laufen verschlüsselt (Quad9 blockiert zusätzlich
   bekannte Schad-Domains). „Parallele Anfragen“ aktivieren, „Testen“, „Speichern“.

2. **Einstellungen → Allgemeine Einstellungen:**
   - ✅ **„Browsing-Sicherheit“** (blockiert bekannte Phishing-/Malware-Domains → Regel 100302)
   - Abfrageprotokoll: aktiviert, Aufbewahrung z. B. **7 Tage**

3. **Filter → DNS-Sperrlisten → Sperrliste hinzufügen → Aus der Liste wählen:** neben der
   Standardliste z. B. **„Malicious URL Blocklist (URLHaus)“** und **„Phishing URL
   Blocklist (PhishTank and OpenPhish)“**.

### Querylog schneller schreiben

AdGuard sammelt Anfragen im Speicher und schreibt sie erst gesammelt (standardmäßig je
1000 Stück) in `querylog.json`. Damit Wazuh sie zeitnah sieht, den Puffer verkleinern:

```bash
cd ~/homelab-soc/adguard
docker compose stop
sudo sed -i 's/^\(\s*size_memory:\).*/\1 5/' /srv/adguardhome/conf/AdGuardHome.yaml
sudo grep -n "size_memory" /srv/adguardhome/conf/AdGuardHome.yaml   # size_memory: 5
docker compose start
```

---

## 8.3 Geräte auf den neuen DNS-Server umstellen

Damit AdGuard die Anfragen sieht, müssen die Geräte den Orange Pi als **DNS-Server** benutzen.

**Zuerst einzelne Geräte** (sicherer – fällt der Orange Pi aus, betrifft es nur diese):

| Gerät | Wo |
|---|---|
| **Mac** | Systemeinstellungen → Netzwerk → WLAN → Details → DNS → `+` `192.168.2.3`, andere Einträge entfernen |
| **HP (Windows)** | Einstellungen → Netzwerk & Internet → WLAN → Hardwareeigenschaften → DNS-Serverzuweisung → Bearbeiten → Manuell → IPv4 an → `192.168.2.3` |
| **Acer (Ubuntu)** | Einstellungen → WLAN/Netzwerk → Zahnrad → IPv4 → DNS „Automatisch“ aus → `192.168.2.3` |

**Später für alle Geräte** (Handys, Smart-TV …): Im Router, der die Adressen `192.168.2.x`
verteilt, bei den DHCP-Einstellungen `192.168.2.3` als DNS-Server eintragen. Erst machen,
wenn der Orange Pi mit dem neuen Netzteil stabil läuft – sonst ist bei einem Absturz für
alle Geräte „das Internet weg“.

✅ **Prüfung** (auf dem umgestellten Gerät):

```bash
nslookup doubleclick.net        # Antwort 0.0.0.0 = blockiert ✅
nslookup wikipedia.org          # normale Adresse ✅
```

In AdGuard unter **Abfrageprotokoll** erscheinen die Anfragen mit der IP des Geräts.

> **Anfragen tauchen nicht auf?**
> - Browser mit eigenem „sicheren DNS“ (DNS over HTTPS) umgehen AdGuard: in Chrome/Edge
>   *Einstellungen → Datenschutz → Sicheres DNS* bzw. in Firefox *DNS über HTTPS* ausschalten.
> - Liefert der Router per **IPv6** einen eigenen DNS-Server, nutzen Geräte evtl. diesen.
>   Dann am Gerät IPv6-DNS ebenfalls manuell setzen oder IPv6 dort auf „nur lokal“ stellen.

---

## 8.4 Wazuh anbinden

Der Orange Pi kommt in die zusätzliche Agent-Gruppe **`soc-server`**. Deren `agent.conf`
lässt den Agent `eve.json` (Suricata) und `querylog.json` (AdGuard) lesen.

```bash
cd ~/homelab-soc/wazuh
./scripts/apply-config.sh        # neue Regeln 100200–100302 einspielen
./scripts/agent-groups.sh        # Gruppe soc-server anlegen + Konfiguration hochladen

# ID des Agents "soc-orangepi" herausfinden (z. B. 001)
docker compose exec wazuh.manager /var/ossec/bin/manage_agents -l

# Orange Pi ZUSÄTZLICH in die Gruppe soc-server aufnehmen (ID einsetzen)
docker compose exec wazuh.manager /var/ossec/bin/agent_groups -a -i 001 -g soc-server -q
```

Der Agent übernimmt die neue Konfiguration innerhalb weniger Minuten (startet dabei kurz neu).

✅ **Prüfung** (auf dem Orange Pi):

```bash
sudo grep -E "eve.json|querylog.json" /var/ossec/etc/shared/agent.conf
sudo grep -iE "eve.json|querylog" /var/ossec/logs/ossec.log | tail -3   # "Analyzing file ..."
```

### Neue Regeln

| ID | Level | Bedeutung |
|---|---|---|
| 100200 | 10 | Suricata-Alarm mit **hoher** Schwere (1) → geht auch an Telegram |
| 100201 | 7 | Suricata-Alarm mit **mittlerer** Schwere (2) |
| 100300 | 0 | jede DNS-Anfrage (Grundlage, wird nicht als Alarm gespeichert) |
| 100301 | 3 | Domain von AdGuard blockiert (Werbung, Tracker …) – sichtbar im Dashboard |
| 100302 | 10 | Phishing-/Malware-Domain blockiert (Browsing-Sicherheit) → Telegram |

---

## 8.5 Testen

### Test 1 – Suricata erkennt einen „Angriff“

Auf dem Orange Pi:

```bash
curl -s http://testmynids.org/uid/index.html
```

Die Seite liefert absichtlich Text, der wie die Ausgabe des Befehls `id` aussieht – so, als
hätte ein Angreifer auf einem Server Befehle ausgeführt. Ein Klassiker zum Testen von IDS.

```bash
sudo grep -i "id check" /var/log/suricata/fast.log | tail -1
```

✅ Suricata: `GPL ATTACK_RESPONSE id check returned root` · im Dashboard:
`rule.groups:suricata` → Regel 86601 bzw. **100201** (mittel, Level 7).

### Test 2 – Port-Scan gegen den Orange Pi

Vom Acer (falls `nmap` installiert ist: `sudo apt install -y nmap`):

```bash
sudo nmap -sS 192.168.2.3
```

✅ Im Dashboard Suricata-Alarme zu Scans (z. B. „ET SCAN …“), Quelle = IP des Acer.
(Auf dem Acer löst `nmap` zusätzlich Regel 100120 aus, falls auditd aus Schritt 5.6 läuft.)

### Test 3 – DNS-Sicht im Dashboard

Auf einem umgestellten Gerät ein paar Webseiten öffnen, dann im Dashboard unter
**Threat Hunting → Events** suchen:

```
rule.groups:adguard and rule.id:100301
```

✅ Blockierte Domains mit Gerät (`data.IP`) und Domain (`data.QH`).

> 💡 **Übung „Threat Hunting“:** Erstelle im Dashboard eine Visualisierung
> „Top 10 blockierte Domains pro Gerät“. Welches Gerät fragt nachts noch Domains an?
> Welche Domains kennst du nicht? Genau so suchen SOC-Analysten nach Auffälligkeiten,
> für die es (noch) keine Regel gibt.

---

## Fertig, wenn …

- [ ] Suricata läuft, ET-Open-Regeln geladen, Wartungs-Timer aktiv
- [ ] AdGuard Home läuft, eigener Login, verschlüsselte Upstream-Server, Browsing-Sicherheit an
- [ ] Mindestens Mac, HP und Acer benutzen `192.168.2.3` als DNS
- [ ] Orange Pi ist in den Gruppen `linux` **und** `soc-server`
- [ ] Test 1 (testmynids) erscheint im Dashboard
- [ ] Blockierte Domains (100301) erscheinen im Dashboard mit Gerät und Domain

Weiter mit Schritt 9: Absichern, Backups, Speicherdauer.

---

## Probleme und Lösungen

### Suricata startet nicht / „interface not found“

`SURICATA_INTERFACE` in `suricata/.env` stimmt nicht – mit `ip -br a` den Namen der Karte
mit der IP des Orange Pi nehmen, dann `docker compose up -d`.

### Suricata braucht viel CPU/RAM

Für ein Heimnetz reicht der Standard. Wird es knapp: in `docker compose logs suricata`
nach Warnungen sehen; mit `docker stats --no-stream` prüfen. Regelkategorien lassen sich
mit einer `disable.conf` für `suricata-update` abschalten (Suricata-Doku).

### AdGuard: „bind: address already in use“ für Port 53

Siehe [Port 53 frei?](#port-53-frei). Danach `docker compose up -d`.

### Kein Internet mehr auf einem umgestellten Gerät

AdGuard läuft nicht oder ist nicht erreichbar. Sofort-Hilfe: DNS am Gerät wieder auf
„Automatisch“ stellen. Dann auf dem Orange Pi `docker compose ps` im Ordner `adguard/`.

### Keine AdGuard-Ereignisse in Wazuh

1. Existiert die Datei? `sudo ls -l /srv/adguardhome/work/data/querylog.json`
2. Puffer verkleinert (`size_memory: 5`)? Sonst kommen Einträge erst nach 1000 Anfragen.
3. Ist der Orange Pi in der Gruppe `soc-server`? (8.4)
4. Im **Ruleset test** eine Zeile aus `querylog.json` testen – greift Regel 100300?
   Wenn nicht, die Feldnamen der Zeile mit den Regeln in `local_rules.xml` vergleichen.

### Regel 100302 (gefährliche Domain) löst nie aus

Das ist zunächst gut 🙂. Zum Prüfen der Regel: im AdGuard-Abfrageprotokoll einen
Eintrag mit Grund „Browsing-Sicherheit“ suchen und dessen Zeile aus `querylog.json` im
Ruleset test prüfen. Weicht `Result.Reason` ab, die Zahl in Regel 100302 anpassen.
