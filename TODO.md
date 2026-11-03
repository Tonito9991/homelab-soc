# TODO

Offene Punkte, die wir bewusst auf später verschoben haben.

## Orange Pi (SOC-Server)

- [ ] **SSH-Login per Schlüssel einrichten** ([Schritt 2b, Abschnitt 1](docs/02-host-vorbereitung.md#1-ssh-mit-schlüssel-statt-passwort))
  - Stand: Nach `exit` und neuem Login wurde wieder das Passwort von `sonny` verlangt → Schlüssel-Login funktioniert noch nicht.
  - Prüfen (auf dem Mac):
    ```bash
    ls -l ~/.ssh/                          # gibt es id_ed25519 und id_ed25519.pub?
    ssh -v sonny@<IP> 2>&1 | grep -iE "offering|accepted|denied|identity"
    ```
  - Prüfen (auf dem Orange Pi):
    ```bash
    ls -la ~/.ssh/                         # authorized_keys vorhanden? Ordner 700, Datei 600
    cat ~/.ssh/authorized_keys             # enthält eine Zeile "ssh-ed25519 ... sonny@mac"?
    ```
  - Danach erst Abschnitt 1.4: Passwort-Login und root-Login abschalten.
- [ ] **Privaten SSH-Schlüssel sichern** (`~/.ssh/id_ed25519` auf dem Mac, z. B. im Passwort-Manager)
- [ ] **Netzteil ersetzen – Ursache der ungewollten Neustarts** ⚠️ wichtig
  - Diagnose: Neustarts bei Volllast (Update, Start der Wazuh-Container). Log bricht abrupt ab,
    kein Kernel-Panic, keine Überhitzung (≈54 °C) → Spannungseinbruch.
  - Aktuell: Raspberry-Pi-4-Netzteil = 5,1 V / 3 A (15 W) → **zu schwach** für Orange Pi 5 Plus + NVMe.
  - Lösung: offizielles Orange-Pi-Netzteil **USB-C 5 V / 4 A** (oder gleichwertig).
  - Notlösung bis dahin (gilt bis zum nächsten Neustart):
    ```bash
    for p in /sys/devices/system/cpu/cpufreq/policy*; do echo 1416000 | sudo tee $p/scaling_max_freq; done
    ```
  - Danach mit `journalctl --list-boots` prüfen, dass keine ungewollten Neustarts mehr auftreten.
- [ ] **Feste IP** für den Orange Pi im Router bzw. WLAN-Gerät reservieren (aktuell `192.168.2.3`)
- [ ] **Netzwerk prüfen:** Sind Mac, HP und Acer im selben Netz wie der Orange Pi (`192.168.2.x`)?
  - Mac: `ipconfig getifaddr en0` · Windows: `ipconfig` · Linux: `ip -br a`
  - Welches Gerät verteilt `192.168.2.x`? (Orange Pi hängt per LAN an einem WLAN-Gerät, nicht direkt an der Sunrise-Box)
- [ ] **Cockpit** (Server-Verwaltung im Browser) – vielleicht später

## Netzwerk

- [ ] **Sunrise Fiberbox 3:** In der Weboberfläche nachsehen, ob sie Logs per Syslog an einen externen Server senden kann
- [x] **Switch mit Port-Spiegelung:** keiner vorhanden → Suricata überwacht die LAN-Karte des Orange Pi, AdGuard Home liefert die DNS-Sicht aufs ganze Netz (Schritt 8). Später optional nachrüsten (zweiter LAN-Port).
- [ ] **Router-DHCP auf AdGuard umstellen** (alle Geräte nutzen `192.168.2.3` als DNS) – erst wenn der Orange Pi mit neuem Netzteil stabil läuft

## Für Schritt 9 (Absichern) – vorbereitet in [docs/09-absichern-backup.md](docs/09-absichern-backup.md)

- [ ] **Agent-Anmeldung mit Passwort:** `ENROLLMENT_PASSWORD` in `wazuh/.env` setzen,
  `./scripts/apply-config.sh` (Abschnitt 9.4.2)
- [ ] **Cluster-Key ersetzen:** passiert automatisch beim nächsten `apply-config.sh` (9.4.3)
- [ ] **Speicherdauer:** `./scripts/retention-policy.sh` ausführen (9.1)
- [ ] **Backups:** `sudo ./scripts/backup.sh --install-timer`, erstes Backup auf den Mac (9.2)
- [ ] **AdGuard-Einrichtungsport 3000** nach der Einrichtung auskommentieren (Schritt 8.2)
- [ ] **Router prüfen:** keine Portweiterleitung auf den Orange Pi, UPnP aus (9.4.5)

## Entscheidungen

- [x] **Endkanal für Shuffle-Benachrichtigungen:** Telegram (Standard in Schritt 6). E-Mail oder Discord wären nur eine andere Aktion am Ende des Workflows.
- [ ] **HP:** Windows 10 oder 11? (wichtig für Wazuh-Agent + Sysmon)
