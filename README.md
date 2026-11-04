# homelab-soc

Security Operations Center (SOC) für mein Homelab – zum **Schutz des Heimnetzes** und zum
**Lernen, wie SOC-Arbeit funktioniert**. Alles mit kostenloser Open-Source-Software.

## Architektur

```
                 ┌──────────────────────────────────────┐
                 │  Orange Pi 5 Plus – SOC-Server (24/7) │
                 │  Wazuh (SIEM/XDR) · Shuffle (SOAR)    │
                 │  Suricata (IDS) · AdGuard Home (DNS)  │
                 └──────▲──────────────▲──────────▲─────┘
                        │ Logs/Alarme  │          │ Syslog (falls möglich)
        ┌───────────────┴──────┐  ┌────┴─────────────┐  ┌──┴────────────────┐
        │ HP (Windows)         │  │ Acer (Linux)     │  │ Sunrise Fiberbox 3│
        │ Wazuh-Agent + Sysmon │  │ Wazuh-Agent      │  │ Router/WLAN       │
        │ Analysten-Arbeitsplatz│ │ Übungsziel       │  │                   │
        └──────────────────────┘  └──────────────────┘  └───────────────────┘
```

## Geräte

| Gerät | Hardware | Betriebssystem | Rolle |
|---|---|---|---|
| Orange Pi 5 Plus | RK3588 (ARM64), 16 GB RAM, NVMe-SSD, 2× 2,5 GbE | Armbian (Debian 13 „Trixie“) | SOC-Server |
| HP Notebook | x86, 32 GB RAM | Windows | Überwachtes Gerät, Arbeitsplatz, Übungs-VMs |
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

