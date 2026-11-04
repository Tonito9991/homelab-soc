# Schritt 2b – Orange Pi für Wazuh vorbereiten

Ziel: Der Orange Pi ist **abgesichert** und **bereit für Docker und Wazuh**.

Alle Befehle laufen auf dem Orange Pi als eigener Benutzer (hier `sonny`) mit `sudo`,
außer dort, wo **„auf dem Mac“** steht.

| # | Was | Warum |
|---|---|---|
| 0 | Paketquellen prüfen | Auf einem Sicherheits-Server muss klar sein, woher Software kommt |
| 1 | SSH mit Schlüssel statt Passwort | Passwort-Raten (Brute-Force) wird unmöglich |
| 2 | Firewall | Nur benötigte Ports sind offen |
| 3 | Automatische Sicherheitsupdates | Patches werden selbstständig eingespielt |
| 4 | Zeitsynchronisation | Ein SIEM braucht exakte Zeitstempel |
| 5 | Logs dauerhaft speichern | Armbian hält `/var/log` sonst nur im RAM |
| 6 | Docker | Wazuh und Shuffle laufen in Containern |
| 7 | Kernel-Einstellung für Wazuh | Der Wazuh-Indexer startet sonst nicht |

### Wie die Schutzschichten zusammenwirken

Ein Angreifer muss **jede** Schicht überwinden, bevor er an die SOC-Dienste kommt.
Schicht ① ist der Router (Schritt 9.4), die Schichten ②–④ richtest du hier ein.

```mermaid
flowchart TB
    angreifer(["Verbindung von außen"])
    router["① Router<br/>keine Portweiterleitung, UPnP aus"]
    ufw["② Firewall ufw<br/>nur benötigte Ports offen"]
    ssh["③ SSH<br/>nur mit Schlüssel, kein root"]
    sys["④ System<br/>Sicherheitsupdates · exakte Zeit · dauerhafte Logs"]
    apps["⑤ Docker → Wazuh, Shuffle, Suricata, AdGuard"]

    angreifer --> router --> ufw --> ssh --> sys --> apps

    classDef layer fill:#ddf4ff,stroke:#0969da,color:#0b1f33
    classDef core fill:#dafbe1,stroke:#1a7f37,color:#0b2e13
    class router,ufw,ssh,sys layer
    class apps core
```

> 💡 Nach jedem Abschnitt gibt es eine **Prüfung**. Erst weitermachen, wenn sie passt.

---

## 0. Paketquellen prüfen

```bash
ls -l /etc/apt/sources.list.d/
grep -rhv "^#" /etc/apt/sources.list /etc/apt/sources.list.d/ 2>/dev/null | grep -E "http|URIs"
```

Erwartet sind nur Quellen von `debian.org` und `armbian.com`. Jede andere Quelle zuerst
klären, bevor weitere Software installiert wird.

---

## 1. SSH mit Schlüssel statt Passwort

Ein SSH-Schlüssel besteht aus zwei Teilen:

- **privater Schlüssel** – bleibt auf dem Mac, niemals weitergeben
- **öffentlicher Schlüssel** (`.pub`) – kommt auf den Orange Pi

Beim Login beweist der Mac mit dem privaten Schlüssel, dass er der Richtige ist.
Ein Passwort wird nicht mehr übertragen und kann nicht erraten werden.

```mermaid
sequenceDiagram
    participant M as 🖥️ Mac
    participant O as 🛡️ Orange Pi
    Note over M: ssh-keygen erzeugt ein Paar:<br/>privater Schlüssel (bleibt hier)<br/>öffentlicher Schlüssel (.pub)
    M->>O: ssh-copy-id: öffentlichen Schlüssel ablegen<br/>(einmalig mit Passwort)
    Note over O: ~/.ssh/authorized_keys
    Note over M,O: Bei jedem Login danach:
    M->>O: „Ich bin sonny“
    O->>M: „Beweise es: unterschreibe diese Daten“
    M->>O: Unterschrift mit dem privaten Schlüssel
    Note over O: prüft die Unterschrift<br/>mit dem öffentlichen Schlüssel
    O-->>M: ✅ eingeloggt – kein Passwort übertragen
```

### 1.1 Schlüssel erstellen (auf dem Mac)

```bash
ssh-keygen -t ed25519 -C "sonny@mac"
```

- Speicherort: **Enter** (Standard `~/.ssh/id_ed25519`)
- Passphrase: ein Passwort, das den Schlüssel auf dem Mac schützt (empfohlen)

Damit die Passphrase nicht bei jedem Login gefragt wird, im macOS-Schlüsselbund speichern:

```bash
ssh-add --apple-use-keychain ~/.ssh/id_ed25519
```

### 1.2 Öffentlichen Schlüssel auf den Orange Pi kopieren (auf dem Mac)

```bash
ssh-copy-id -i ~/.ssh/id_ed25519.pub sonny@<IP-des-Orange-Pi>
```

Das fragt **ein letztes Mal** nach dem Passwort von `sonny`.

Falls `ssh-copy-id` nicht gefunden wird:

```bash
cat ~/.ssh/id_ed25519.pub | ssh sonny@<IP-des-Orange-Pi> \
  "mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"
```

### 1.3 Testen (auf dem Mac)

```bash
ssh sonny@<IP-des-Orange-Pi>
```

✅ **Prüfung:** Login klappt **ohne** Passwort von `sonny` (höchstens die Passphrase des Schlüssels).
**Erst wenn das funktioniert, weiter mit 1.4** – sonst sperrst du dich aus.

### 1.4 Passwort-Login und root-Login abschalten (auf dem Orange Pi)

```bash
sudo tee /etc/ssh/sshd_config.d/00-hardening.conf > /dev/null <<'EOF'
# Nur Login per Schlüssel, kein root-Login
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
AllowUsers sonny
EOF

# Konfiguration auf Fehler prüfen (keine Ausgabe = gut)
sudo sshd -t
```

Nur wenn `sshd -t` keinen Fehler zeigt:

```bash
sudo systemctl restart ssh
```

> ⚠️ **Das aktuelle Terminal offen lassen!** Erst in einem **neuen** Mac-Terminal testen.
> Klappt der Login dort nicht, kann im alten Terminal alles rückgängig gemacht werden:
> `sudo rm /etc/ssh/sshd_config.d/00-hardening.conf && sudo systemctl restart ssh`

✅ **Prüfung** (neues Mac-Terminal):

```bash
ssh sonny@<IP-des-Orange-Pi>                                 # muss funktionieren
ssh -o PubkeyAuthentication=no sonny@<IP-des-Orange-Pi>      # muss abgelehnt werden
ssh root@<IP-des-Orange-Pi>                                  # muss abgelehnt werden
```

Und auf dem Orange Pi:

```bash
sudo sshd -T | grep -E "^(permitrootlogin|passwordauthentication)"
# permitrootlogin no
# passwordauthentication no
```

> 🔑 **Den privaten Schlüssel sichern** (`~/.ssh/id_ed25519` auf dem Mac), z. B. im
> Passwort-Manager. Geht er verloren, ist ein Login nur noch mit Monitor + Tastatur am
> Orange Pi möglich.

---

## 2. Firewall (ufw)

**ufw** („uncomplicated firewall“) ist eine einfache Oberfläche für die Linux-Firewall.
Grundregel: **alles Eingehende blockieren, nur Benötigtes erlauben.**

```bash
sudo apt install -y ufw

sudo ufw default deny incoming
sudo ufw default allow outgoing

# SSH erlauben (mit Bremse gegen viele Verbindungsversuche) – VOR dem Aktivieren!
sudo ufw limit 22/tcp comment 'SSH'

# Wazuh (wird in Schritt 3 gebraucht)
sudo ufw allow 443/tcp   comment 'Wazuh Dashboard'
sudo ufw allow 1514/tcp  comment 'Wazuh Agents (Daten)'
sudo ufw allow 1515/tcp  comment 'Wazuh Agents (Anmeldung)'
sudo ufw allow 514/udp   comment 'Syslog'
sudo ufw allow 55000/tcp comment 'Wazuh API'

sudo ufw enable
```

Die Frage „Command may disrupt existing ssh connections“ mit `y` bestätigen
(SSH ist ja erlaubt).

✅ **Prüfung:**

```bash
sudo ufw status verbose
```

Danach in einem neuen Mac-Terminal prüfen, dass der SSH-Login weiter klappt.

> ℹ️ **Wissenswert:** Ports, die Docker-Container veröffentlichen, umgehen ufw.
> Deshalb legen wir in Schritt 3 genau fest, welche Container-Ports nach außen gehen
> (z. B. wird die Wazuh-Datenbank auf Port 9200 **nicht** veröffentlicht).

```mermaid
flowchart LR
    req(["Verbindung aus dem Heimnetz"]) --> ziel{"Wohin?"}
    ziel -- "Dienst direkt auf dem Orange Pi<br/>z. B. SSH :22" --> ufw["ufw prüft die Regeln"]
    ufw -- "erlaubt" --> sshd["✅ sshd"]
    ufw -- "nicht erlaubt" --> drop["⛔ blockiert"]
    ziel -- "veröffentlichter Docker-Port<br/>z. B. Dashboard :443" --> nat["Docker-Weiterleitung<br/>⚠️ läuft an ufw vorbei"]
    nat --> cont["Container"]

    classDef ok fill:#dafbe1,stroke:#1a7f37,color:#0b2e13
    classDef bad fill:#ffebe9,stroke:#cf222e,color:#3d0a0e
    classDef warn fill:#fff8c5,stroke:#9a6700,color:#3b2300
    class sshd,cont ok
    class drop bad
    class nat warn
```

Für Docker-Dienste gilt deshalb: Nicht benötigte Ports gar nicht erst in der
`docker-compose.yml` veröffentlichen – eine ufw-Regel würde sie nicht schützen.

---

## 3. Automatische Sicherheitsupdates

```bash
sudo apt install -y unattended-upgrades apt-listchanges
sudo dpkg-reconfigure -plow unattended-upgrades     # Frage mit "Ja" beantworten
```

Standardmäßig werden nur **Sicherheitsupdates** automatisch installiert, und der Server
startet **nicht** von selbst neu.

✅ **Prüfung:**

```bash
systemctl is-enabled unattended-upgrades       # enabled
sudo unattended-upgrade --dry-run --debug 2>&1 | grep -i "allowed origins"
```

---

## 4. Zeitsynchronisation

```bash
timedatectl
```

✅ **Prüfung:**

- `Time zone: Europe/Zurich`
- `System clock synchronized: yes`
- `NTP service: active`

Falls die Zeitzone nicht stimmt: `sudo timedatectl set-timezone Europe/Zurich`

Falls nicht synchronisiert:

```bash
sudo apt install -y systemd-timesyncd
sudo timedatectl set-ntp true
```

---

## 5. Logs dauerhaft speichern

Armbian legt `/var/log` in den RAM („ramlog“), um SD-Karten zu schonen. Bei jedem
Neustart sind die Logs weg – auf einem SOC-Server wollen wir sie behalten.

```mermaid
flowchart LR
    subgraph v["Vorher – Armbian-Standard"]
        direction TB
        v1["/var/log"] --> v2["RAM · zram · 50 MB"] --> v3["❌ nach jedem Neustart weg"]
    end
    subgraph n["Nachher – Abschnitt 5"]
        direction TB
        n1["/var/log + Journal"] --> n2["NVMe-SSD · Journal max. 1 GB"] --> n3["✅ bleibt erhalten<br/>ungewollte Neustarts sichtbar"]
    end
    v -- "ramlog aus" --> n

    classDef bad fill:#ffebe9,stroke:#cf222e,color:#3d0a0e
    classDef ok fill:#dafbe1,stroke:#1a7f37,color:#0b2e13
    class v3 bad
    class n3 ok
```

```bash
# Armbian-ramlog abschalten (falls vorhanden)
[ -f /etc/default/armbian-ramlog ] && sudo sed -i 's/^ENABLED=.*/ENABLED=false/' /etc/default/armbian-ramlog

# systemd-Journal dauerhaft speichern, maximal 1 GB
sudo mkdir -p /etc/systemd/journald.conf.d
sudo tee /etc/systemd/journald.conf.d/10-persistent.conf > /dev/null <<'EOF'
[Journal]
Storage=persistent
SystemMaxUse=1G
EOF

sudo reboot
```

✅ **Prüfung** (nach dem Neustart):

```bash
findmnt /var/log                     # keine Ausgabe = /var/log liegt auf der SSD
journalctl --list-boots | tail -3    # nach weiteren Neustarts erscheinen hier mehrere Einträge
```

Ab jetzt sieht man mit `journalctl --list-boots` auch **ungewollte Neustarts**.

---

## 6. Docker installieren

Docker wird aus der **offiziellen Docker-Paketquelle** installiert (aktueller als die
Debian-Version).

```bash
# Schlüssel der Docker-Paketquelle
sudo apt install -y ca-certificates curl
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc

# Paketquelle eintragen
sudo tee /etc/apt/sources.list.d/docker.sources > /dev/null <<EOF
Types: deb
URIs: https://download.docker.com/linux/debian
Suites: $(. /etc/os-release && echo "$VERSION_CODENAME")
Components: stable
Signed-By: /etc/apt/keyrings/docker.asc
EOF

# Docker installieren
sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
```

Container-Logs begrenzen, damit sie die SSD nicht volllaufen lassen:

```bash
sudo tee /etc/docker/daemon.json > /dev/null <<'EOF'
{
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" }
}
EOF
sudo systemctl restart docker
```

Optional: `docker` ohne `sudo` benutzen. ⚠️ Mitglieder der Gruppe `docker` haben
praktisch root-Rechte – auf diesem Server ist das okay, weil nur du ihn verwaltest.

```bash
sudo usermod -aG docker sonny
# danach aus- und wieder einloggen
```

✅ **Prüfung:**

```bash
docker --version
docker compose version
docker run --rm hello-world      # zeigt "Hello from Docker!"
```

---

## 7. Kernel-Einstellung für Wazuh

Der Wazuh-Indexer (basiert auf OpenSearch) braucht mehr „Memory Maps“ als Linux
standardmäßig erlaubt.

```bash
echo "vm.max_map_count=262144" | sudo tee /etc/sysctl.d/99-wazuh.conf
sudo sysctl --system
```

✅ **Prüfung:**

```bash
cat /proc/sys/vm/max_map_count    # 262144  (sysctl selbst liegt in /usr/sbin und braucht als normaler Benutzer sudo)
```

---

## Fertig, wenn …

- [ ] Nur bekannte Paketquellen (Debian, Armbian, Docker)
- [ ] SSH-Login vom Mac nur noch per Schlüssel, root-Login und Passwort-Login abgelehnt
- [ ] `sudo ufw status` zeigt aktiv mit den Ports 22, 443, 1514, 1515, 514/udp, 55000
- [ ] `unattended-upgrades` ist aktiv
- [ ] `timedatectl` zeigt synchronisierte Zeit, Zeitzone Europe/Zurich
- [ ] `findmnt /var/log` gibt nichts aus (Logs auf der SSD)
- [ ] `docker run --rm hello-world` funktioniert
- [ ] `cat /proc/sys/vm/max_map_count` zeigt 262144

Weiter mit Schritt 3: Wazuh starten.
