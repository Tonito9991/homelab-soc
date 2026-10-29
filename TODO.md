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
- [ ] **Ungewollte Neustarts während Updates klären**
  - Netzteil prüfen: mind. 5 V / 4 A USB-C, Original?
  - Kühlkörper / Lüfter vorhanden?
  - Nach Abschnitt 5 (Logs dauerhaft) mit `journalctl --list-boots` beobachten
- [ ] **Feste IP** für den Orange Pi im Router bzw. WLAN-Gerät reservieren (aktuell `192.168.2.3`)
- [ ] **Netzwerk prüfen:** Sind Mac, HP und Acer im selben Netz wie der Orange Pi (`192.168.2.x`)?
  - Mac: `ipconfig getifaddr en0` · Windows: `ipconfig` · Linux: `ip -br a`
  - Welches Gerät verteilt `192.168.2.x`? (Orange Pi hängt per LAN an einem WLAN-Gerät, nicht direkt an der Sunrise-Box)
- [ ] **Cockpit** (Server-Verwaltung im Browser) – vielleicht später

## Netzwerk

- [ ] **Sunrise Fiberbox 3:** In der Weboberfläche nachsehen, ob sie Logs per Syslog an einen externen Server senden kann
- [ ] **Switch mit Port-Spiegelung** für Suricata nötig? Klären, wenn Schritt 8 (Suricata) ansteht

## Entscheidungen

- [ ] **Endkanal für Shuffle-Benachrichtigungen:** Telegram, E-Mail oder Discord?
- [ ] **HP:** Windows 10 oder 11? (wichtig für Wazuh-Agent + Sysmon)
