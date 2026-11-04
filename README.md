# homelab-soc

Security Operations Center (SOC) für mein Homelab – zum **Schutz des Heimnetzes** und zum
**Lernen, wie SOC-Arbeit funktioniert**. Alles mit kostenloser Open-Source-Software.

## Architektur

> Die Diagramme werden auf GitHub automatisch als Grafik angezeigt (Mermaid).

### Überblick: Woher kommen die Daten – und was passiert damit?

```mermaid
flowchart TB
    subgraph Q["① Quellen – woher die Daten kommen"]
        direction LR
        hp["💻 HP · Windows<br/>Wazuh-Agent + Sysmon"]
        acer["💻 Acer · Ubuntu<br/>Wazuh-Agent + auditd"]
        net["📡 Netzwerk<br/>DNS-Anfragen aller Geräte"]
    end

    subgraph S["② Orange Pi 5 Plus – SOC-Server"]
        direction LR
        sensors["Suricata (IDS)<br/>AdGuard Home (DNS)"]
        wazuh["Wazuh-Manager<br/>~4000 Regeln + eigene"]
        db[("Wazuh-Indexer<br/>Datenbank")]
        shuffle["Shuffle<br/>SOAR"]
    end

    subgraph O["③ Ergebnis – was du davon hast"]
        direction LR
        dash["🔎 Dashboard<br/>Analyse & Threat Hunting"]
        tg["📱 Telegram<br/>wichtige Alarme"]
        ar["🛑 Active Response<br/>Angreifer sperren"]
    end

    hp --> wazuh
    acer --> wazuh
    net --> sensors --> wazuh
    wazuh --> db --> dash
    wazuh -- "Level ≥ 10" --> shuffle --> tg
    wazuh -- "Brute-Force" --> ar

    classDef src fill:#f6f8fa,stroke:#57606a,color:#1f2328
    classDef soc fill:#ddf4ff,stroke:#0969da,color:#0b1f33
    classDef out fill:#dafbe1,stroke:#1a7f37,color:#0b2e13
    class hp,acer,net src
    class sensors,wazuh,db,shuffle soc
    class dash,tg,ar out
```

| Ebene | Was passiert |
|---|---|
| **① Quellen** | Agents auf den Geräten schicken ihre Logs, der Orange Pi sieht zusätzlich die DNS-Anfragen im Netz |
| **② SOC-Server** | Wazuh prüft alles mit Regeln, speichert Alarme in der Datenbank, Shuffle leitet wichtige weiter |
| **③ Ergebnis** | Du analysierst im Dashboard, wirst bei Wichtigem per Telegram gewarnt, Brute-Force wird automatisch gesperrt |

### Netzwerk: Wie hängen die Geräte zusammen?

```mermaid
flowchart TB
    internet(("🌐 Internet"))
    router["📶 Router / WLAN<br/>Sunrise Fiberbox 3"]
    hp["💻 HP<br/>Windows"]
    acer["💻 Acer<br/>Ubuntu"]
    mac["🖥️ Mac<br/>Admin"]
    opi["🛡️ Orange Pi 5 Plus<br/>SOC-Server · 192.168.2.3"]

    internet --- router
    router -- "WLAN" --- hp
    router -- "WLAN" --- acer
    router -- "WLAN" --- mac
    router -- "LAN-Kabel" --- opi

    hp -. "DNS + Logs" .-> opi
    acer -. "DNS + Logs" .-> opi
    mac -. "DNS · Browser · SSH" .-> opi

    classDef soc fill:#ddf4ff,stroke:#0969da,color:#0b1f33
    classDef dev fill:#f6f8fa,stroke:#57606a,color:#1f2328
    class opi soc
    class hp,acer,mac,router dev
```

Die Geräte hängen per WLAN direkt am Router – ihr Internetverkehr läuft **nicht** über den
Orange Pi. Sichtbar wird er trotzdem: über die **Agents** (was auf den Geräten passiert) und
über **DNS** (welche Domains sie anfragen), weil der Orange Pi ihr DNS-Server ist
([Schritt 8](docs/08-suricata-dns.md)).

### Vom Ereignis zum Alarm

```mermaid
flowchart LR
    ev["⚡ Ereignis<br/>z. B. 10× falsches<br/>SSH-Passwort"] --> ag["Agent<br/>liest das Log"]
    ag --> dec["Manager<br/>Decoder zerlegt<br/>die Logzeile"]
    dec --> rule{"Passt eine<br/>Regel?"}
    rule -- "nein" --> ign["nur gespeichert<br/>bzw. ignoriert"]
    rule -- "ja" --> alarm["🚨 Alarm<br/>Level + MITRE-Technik"]
    alarm --> db[("Indexer")] --> dash["🔎 Dashboard<br/>Analyse & Threat Hunting"]
    alarm -- "Level ≥ 10" --> sh["Shuffle"] --> tg["📱 Telegram"]
    alarm -- "Brute-Force" --> ar["🛑 Active Response<br/>IP 10 Min. sperren"]

    classDef hot fill:#ffebe9,stroke:#cf222e,color:#3d0a0e
    classDef act fill:#dafbe1,stroke:#1a7f37,color:#0b2e13
    class alarm hot
    class tg,ar,dash act
```

### Container auf dem Orange Pi

```mermaid
flowchart LR
    subgraph W["wazuh/"]
        direction TB
        mgr["Manager<br/>1514 · 1515 · 514/udp · 55000"]
        idx[("Indexer<br/>nur intern")]
        dsh["Dashboard<br/>443"]
        mgr --> idx
        dsh --> idx
    end
    subgraph SH["shuffle/"]
        direction TB
        fe["Frontend<br/>3001 · 3443"]
        be["Backend<br/>5001 · Webhook"]
        orb["Orborus<br/>startet Workflows"]
        os[("OpenSearch<br/>nur intern")]
        fe --> be --> os
        be --> orb
    end
    subgraph SU["suricata/"]
        sur["Suricata<br/>liest LAN-Karte mit"]
    end
    subgraph AD["adguard/"]
        adg["AdGuard Home<br/>53 · 8080"]
    end
    agent["Wazuh-Agent<br/>auf dem Orange Pi"]

    sur -- "eve.json" --> agent
    adg -- "querylog.json" --> agent
    agent -- "1514" --> mgr
    mgr -- "Webhook" --> be

    classDef box fill:#ddf4ff,stroke:#0969da,color:#0b1f33
    class mgr,idx,dsh,fe,be,orb,os,sur,adg,agent box
```

Jeder Ordner im Repo ist ein eigenes Docker-Compose-Projekt. Zahlen = veröffentlichte Ports;
„nur intern“ = von außen nicht erreichbar. Details zu allen Ports: [Schritt 9.4](docs/09-absichern-backup.md#5-was-ist-von-außen-erreichbar).

## Geräte

| Gerät | Hardware | Betriebssystem | Rolle |
|---|---|---|---|
| Orange Pi 5 Plus | RK3588 (ARM64), 16 GB RAM, NVMe-SSD, 2× 2,5 GbE | Armbian (Debian 13 „Trixie“) | SOC-Server |
| HP Notebook | x86, 32 GB RAM | Windows | Überwachtes Gerät, Arbeitsplatz, Übungs-VMs |
| Mac | – | macOS | Admin-Arbeitsplatz: Dashboard im Browser, SSH, Repo |
| Acer Aspire E15 | i7-5500U, 8 GB RAM | Ubuntu 24.04 | Überwachtes Gerät, Übungsziel |
| Sunrise Fiberbox 3 | – | – | Router/WLAN |

## Entscheidungen

| Thema | Entscheidung | Begründung |
|---|---|---|
| SIEM/XDR | Wazuh 4.14.8 (Docker, single-node) | ARM64-Images vorhanden, gute Endpoint-Überwachung, viele Anleitungen |
| Netzwerk-IDS | Suricata 8.0 (jasonish/suricata) auf der LAN-Karte des Orange Pi | ARM64-Image vorhanden, Wazuh hat fertige Regeln dafür; ohne Port-Spiegelung sieht es den Verkehr von/zum Orange Pi |
| DNS-Filter | AdGuard Home | blockiert Werbung/Phishing für alle Geräte, Querylog als JSON → Wazuh sieht jede DNS-Anfrage |
| SOAR / Benachrichtigung | Shuffle → Telegram | Alarme anreichern und weiterleiten, ARM64-Images vorhanden (ohne `shuffle-security`, nur x86) |
| Betriebssystem SOC-Server | Armbian Debian 13 Minimal, Kernel „current“ | stabil, schlank, offiziell von Docker unterstützt |
| Security Onion | nicht jetzt | läuft nicht auf ARM; ggf. später auf dem HP in einer VM |

## Plan

Offene Punkte, die auf später verschoben sind: [TODO.md](TODO.md)

```mermaid
flowchart LR
    subgraph f["Fundament"]
        direction TB
        s1["1 · Hardware & Stack"]:::done --> s2a["2a · Armbian"]:::done --> s2b["2b · Host absichern"]:::wip
    end
    subgraph k["SOC-Kern"]
        direction TB
        s3["3 · Wazuh"]:::wip --> s4["4 · Agents"]:::prep --> s5["5 · Erkennung"]:::prep
    end
    subgraph r["Reagieren"]
        direction TB
        s6["6 · Shuffle → Telegram"]:::prep --> s7["7 · Active Response"]:::prep
    end
    subgraph a["Ausbauen & Betreiben"]
        direction TB
        s8["8 · Suricata & DNS"]:::prep --> s9["9 · Backups & Absichern"]:::prep
    end
    subgraph u["Üben"]
        direction TB
        s10["10 · Angriffe simulieren"]:::prep
    end
    f --> k --> r --> a --> u

    classDef done fill:#dafbe1,stroke:#1a7f37,color:#0b2e13
    classDef wip fill:#fff8c5,stroke:#9a6700,color:#3b2300
    classDef prep fill:#ddf4ff,stroke:#0969da,color:#0b1f33
```

🟩 erledigt · 🟨 in Arbeit · 🟦 vorbereitet

| Schritt | Inhalt | Doku | Status |
|---|---|---|---|
| 1 | Hardware und Stack festlegen | dieses README | ✅ |
| 2a | Armbian Debian 13 (current) auf dem Orange Pi installieren | [docs/01-orangepi-armbian.md](docs/01-orangepi-armbian.md) | ✅ |
| 2b | Host absichern: SSH-Schlüssel, Firewall, Updates, Logs, Docker | [docs/02-host-vorbereitung.md](docs/02-host-vorbereitung.md) | ⏳ |
| 3 | Wazuh starten: Zertifikate, Passwörter, Dashboard | [docs/03-wazuh.md](docs/03-wazuh.md) | ⏳ |
| 4 | Agents: Orange Pi, Acer, HP (+ Sysmon), Router | [docs/04-agents.md](docs/04-agents.md) | 📝 vorbereitet |
| 5 | Erkennung + MITRE, Schwachstellen-Scan, Dateiüberwachung, CIS-Härtung, eigene Regeln | [docs/05-erkennung.md](docs/05-erkennung.md) | 📝 vorbereitet |
| 6 | Shuffle: Alarme anreichern und per Telegram benachrichtigen | [docs/06-shuffle.md](docs/06-shuffle.md) | 📝 vorbereitet |
| 7 | Active Response: Angreifer-IPs automatisch sperren | [docs/07-active-response.md](docs/07-active-response.md) | 📝 vorbereitet |
| 8 | Suricata und DNS-Filter (AdGuard Home) | [docs/08-suricata-dns.md](docs/08-suricata-dns.md) | 📝 vorbereitet |
| 9 | Absichern, Backups, Speicherdauer, Update-Routine | [docs/09-absichern-backup.md](docs/09-absichern-backup.md) | 📝 vorbereitet |
| 10 | Angriffe simulieren (Atomic Red Team), untersuchen, Incident-Bericht, Erkennungslücken schließen | [docs/10-angriffe-simulieren.md](docs/10-angriffe-simulieren.md) | 📝 vorbereitet |

Legende: ✅ erledigt · ⏳ in Arbeit · 📝 Anleitung und Konfiguration vorbereitet, noch nicht auf dem Orange Pi getestet

### Reihenfolge, sobald das neue Netzteil da ist

1. Notlösung aus [TODO.md](TODO.md) nicht mehr nötig – Orange Pi mit 5 V / 4 A starten
2. `cd ~/homelab-soc && git pull`
3. Wazuh: `cd wazuh && ./scripts/apply-config.sh` → Dashboard prüfen ([Schritt 3](docs/03-wazuh.md))
4. Dann die Schritte 4 → 10 der Reihe nach

## Repo-Struktur

```
docs/                Anleitungen (Schritt 2a–10), Vorlagen, Incident-Berichte
wazuh/               SIEM/XDR: docker-compose, Konfiguration, eigene Regeln, Agent-Gruppen, Scripts
shuffle/             SOAR: docker-compose, Setup-Script
suricata/            Netzwerk-IDS: docker-compose, Wartungs-Timer
adguard/             DNS-Filter: docker-compose
scripts/backup.sh    Backup des SOC-Servers
TODO.md              offene Punkte
```

Geheimnisse (Passwörter, Zertifikate, Webhook-URLs) stehen nur in den `.env`-Dateien auf
dem Orange Pi und sind per `.gitignore` vom Repo ausgeschlossen.

