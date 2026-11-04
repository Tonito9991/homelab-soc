# Schritt 2a – Armbian Debian 13 (current) auf dem Orange Pi 5 Plus installieren

Ziel: Der Orange Pi läuft mit **Armbian Debian 13 „Trixie“, Minimal, Kernel „current“**
von der **NVMe-SSD** – ohne SD-Karte. Das ist die Basis für den Wazuh-Server.

> ⚠️ **Die NVMe-SSD wird dabei komplett gelöscht.** Vorher alles sichern, was vom alten
> System noch gebraucht wird.

## Was du brauchst

| Was | Hinweis |
|---|---|
| microSD-Karte | mind. 16 GB, wird gelöscht. Wird nur für die Installation gebraucht |
| Kartenleser | am Mac / PC |
| LAN-Kabel | Orange Pi → Router oder WLAN-Gerät mit LAN-Port. Hauptsache im selben Netz wie die anderen Geräte |
| **Gutes Netzteil** | **5 V / 4 A (20 W) USB-C**, am besten das Original. Ein zu schwaches Netzteil führt zu Neustarts unter Last (siehe [Probleme](#probleme-und-lösungen)) |
| Kühlkörper / Lüfter | empfohlen, der Server läuft 24/7 |

## Ablauf im Überblick

```mermaid
flowchart LR
    subgraph p1["① Am Mac/PC"]
        direction TB
        a1["Image laden<br/>Debian 13 · Minimal · current"] --> a2["mit balenaEtcher<br/>auf die SD-Karte"]
    end
    subgraph p2["② Orange Pi startet von SD"]
        direction TB
        b1["SD rein, Strom an"] --> b2["SSH-Login<br/>Ersteinrichtung"] --> b3["Prüfen: lsblk, ip -br a<br/>SSD + Netzwerk da?"]
    end
    subgraph p3["③ Umzug auf die SSD"]
        direction TB
        c1["armbian-install<br/>install → nvme0n1 → mtd"] --> c2["poweroff<br/>SD-Karte raus"] --> c3["startet jetzt<br/>von der SSD"]
    end
    subgraph p4["④ Feinschliff"]
        direction TB
        d1["Updates"] --> d2["Hostname<br/>soc-orangepi"] --> d3["feste IP"]
    end
    p1 --> p2 --> p3 --> p4

    classDef step fill:#ddf4ff,stroke:#0969da,color:#0b1f33
    classDef key fill:#fff8c5,stroke:#9a6700,color:#3b2300
    class a1,a2,b1,b2,b3,c2,c3,d1,d2,d3 step
    class c1 key
```

## 1. Image wählen und auf die SD-Karte schreiben

1. <https://www.armbian.com/orange-pi-5-plus/> öffnen.
2. Image wählen:

   | Auswahl | ✅ Nehmen | ❌ Nicht nehmen |
   |---|---|---|
   | Distribution | **Debian 13 (Trixie)** | Ubuntu 26.04 (noch sehr neu) |
   | Variante | **Minimal / IOT** (ohne Desktop) | GNOME, XFCE, KDE |
   | Kernel | **current** | edge (experimentell) |

   Die Datei endet auf `.img.xz` und ist ca. 250–300 MB groß.

   **Warum ohne Desktop?** Der Server wird über SSH und Weboberflächen (Wazuh-Dashboard,
   Shuffle, optional Cockpit) vom Mac/PC aus bedient. Ein Desktop kostet RAM und vergrößert
   die Angriffsfläche.

   **Warum „current“?** Regelmäßige Sicherheitsupdates. Der „vendor“-Kernel bringt
   Grafik/NPU-Funktionen, die ein Server nicht braucht. Nur nehmen, falls mit „current“
   Netzwerk oder SSD nicht erkannt werden.

3. Mit **balenaEtcher** (<https://etcher.balena.io>) oder dem **Armbian Imager** auf die
   SD-Karte schreiben. Die `.img.xz`-Datei **nicht entpacken**.
   - Bei „Select target“ unbedingt die **SD-Karte** wählen (auf die Größe achten!).
   - Fragt Windows danach „Datenträger formatieren?“ → **Abbrechen**.

## 2. Orange Pi von der SD-Karte starten

1. Altes System sauber herunterfahren: `sudo poweroff`, warten bis die LEDs aus sind, Strom ziehen.
2. SD-Karte in den Slot auf der Unterseite stecken, LAN-Kabel bleibt dran.
3. Strom an und **2–3 Minuten warten** (beim ersten Start wird das Dateisystem vergrößert).

Das Booten von der SD-Karte löscht noch nichts auf der SSD.

## 3. Einloggen und Ersteinrichtung

IP-Adresse des Orange Pi in der Geräteliste des Routers suchen (Name `orangepi5-plus`).
Dann vom Mac (Terminal) oder Windows (PowerShell):

```bash
ssh root@<IP-des-Orange-Pi>
```

Kommt die Warnung **„REMOTE HOST IDENTIFICATION HAS CHANGED“** (weil vorher ein anderes
System unter dieser IP lief):

```bash
ssh-keygen -R <IP-des-Orange-Pi>
```

Beim ersten Login fragt Armbian:

| Abfrage | Eingabe |
|---|---|
| Passwort | `1234` (Startpasswort, wird sofort ersetzt) |
| Neues root-Passwort | starkes, eigenes Passwort |
| Shell | `bash` |
| Neuer Benutzer | eigener Name + starkes Passwort – **mit diesem Benutzer wird künftig gearbeitet** |
| Zeitzone | `Europe/Zurich` |
| Sprache | z. B. `de_CH.UTF-8` |

Prüfen, ob der Kernel alles erkennt:

```bash
lsblk -o NAME,SIZE,TYPE,MOUNTPOINT
ip -br a
```

So sah es bei uns aus (läuft noch von der SD-Karte):

```
NAME          SIZE TYPE MOUNTPOINT
mtdblock0      16M disk                ← SPI-Speicher für den Bootloader
mmcblk1     238.3G disk                ← SD-Karte
└─mmcblk1p1 235.9G part /              ← System läuft gerade von hier
nvme0n1       1.8T disk                ← NVMe-SSD erkannt
└─nvme0n1p1   1.8T part

enP3p49s0   DOWN                       ← LAN-Port 2 (kein Kabel, später Suricata)
enP4p65s0   UP    192.168.2.3/24       ← LAN-Port 1 mit IP
```

✅ `nvme0n1` und beide Netzwerk-Ports sind da → Kernel „current“ passt.

## 4. System auf die NVMe-SSD übertragen

```bash
armbian-install          # als root; als normaler Benutzer: sudo armbian-install
```

Der Installer (Armbian 26.x) fragt in dieser Reihenfolge:

| Bildschirm | Auswahl |
|---|---|
| „What would you like to do?“ | **`install`** – Install Armbian to a disk (SD / eMMC / NVMe / SATA / USB) |
| Ziel-Laufwerk | **`/dev/nvme0n1`** (1.8T). ⚠️ **Nicht** `mmcblk1` – das ist die SD-Karte |
| „Choose how /dev/nvme0n1 should boot“ | **`mtd`** – Boot from SPI/MTD flash, system on this disk |
| Dateisystem (falls gefragt) | **ext4** |
| Warnung „alle Daten werden gelöscht“ | bestätigen |

`mtd` schreibt den Bootloader in den SPI-Speicher des Boards. Damit startet der
Orange Pi künftig **ohne SD-Karte** von der SSD. (`sd` würde den Bootloader auf der
SD-Karte lassen – die Karte müsste dann für immer drinbleiben.)

**Was dabei mit den drei Speichern des Orange Pi passiert:**

```mermaid
flowchart LR
    subgraph vorher["Während der Installation"]
        direction TB
        spi1["SPI-Flash (16 MB) · mtdblock0<br/>Bootloader vom Hersteller"]
        sd1["microSD · mmcblk1<br/>✅ Armbian läuft hier"]
        nvme1["NVMe-SSD (1,8 TB) · nvme0n1<br/>altes System – wird überschrieben"]
        spi1 -- "startet" --> sd1
    end
    subgraph nachher["Nach armbian-install mit „mtd“"]
        direction TB
        spi2["SPI-Flash · mtdblock0<br/>neuer Armbian-Bootloader"]
        nvme2["NVMe-SSD · nvme0n1p1<br/>✅ Armbian läuft hier"]
        sd2["microSD<br/>nicht mehr nötig"]
        spi2 -- "startet" --> nvme2
    end
    vorher -- "armbian-install" --> nachher

    classDef run fill:#dafbe1,stroke:#1a7f37,color:#0b2e13
    classDef boot fill:#ddf4ff,stroke:#0969da,color:#0b1f33
    classDef off fill:#f6f8fa,stroke:#8c959f,color:#57606a,stroke-dasharray:4 3
    class sd1,nvme2 run
    class spi1,spi2 boot
    class nvme1,sd2 off
```

Wenn der Installer fertig ist:

```bash
poweroff
```

Strom ziehen → **SD-Karte entfernen** → Strom wieder an → 1–2 Minuten warten.

## 5. Nach dem Neustart

Wieder einloggen (vorher ggf. `ssh-keygen -R <IP>`), am besten direkt mit dem eigenen Benutzer:

```bash
ssh <benutzer>@<IP-des-Orange-Pi>
```

> **Wichtig:** Als normaler Benutzer braucht **jeder** Admin-Befehl `sudo` davor –
> auch der zweite Befehl nach `&&`. Befehle wie `reboot` oder `poweroff` werden ohne
> `sudo` gar nicht gefunden („Kommando nicht gefunden“).

```bash
# Läuft das System von der SSD? Bei "/" muss nvme0n1p1 stehen, mmcblk1 ist weg
lsblk -o NAME,SIZE,TYPE,MOUNTPOINT

# System aktualisieren (Terminal währenddessen offen lassen!)
sudo apt update && sudo apt full-upgrade -y

# Rechnernamen setzen
sudo hostnamectl set-hostname soc-orangepi

# Vor dem Neustart prüfen, dass nichts halb installiert ist (keine Ausgabe = gut)
sudo dpkg --audit

sudo reboot
```

Der neue Hostname erscheint im Prompt erst nach dem Neustart bzw. neuen Login.

## 6. Feste IP-Adresse

Damit die Agents den SOC-Server immer unter derselben Adresse finden, im Router (bzw. im
Gerät, das die IP-Adressen verteilt) für den Orange Pi eine **feste IP
(DHCP-Reservierung)** einrichten. Die Adresse notieren.

**Wichtig:** Alle Geräte, die überwacht werden sollen, müssen im **selben Netz** sein.
Vergleichen:

```bash
ip -br a                    # Orange Pi, z. B. 192.168.2.3
ipconfig getifaddr en0      # Mac (WLAN)
```

```powershell
ipconfig                    # Windows: Zeile "IPv4-Adresse"
```

Beginnen die Adressen gleich (z. B. alle `192.168.2.x`), ist alles gut.

## Probleme und Lösungen

### `sudo apt update && apt full-upgrade` → „sind Sie root?“

`sudo` gilt nur für den Befehl direkt dahinter. Richtig:

```bash
sudo apt update && sudo apt full-upgrade -y
```

### „Der dpkg-Prozess wurde unterbrochen“

Eine Installation wurde mittendrin abgebrochen (Neustart, SSH-Verbindung getrennt).
Abschließen mit:

```bash
sudo dpkg --configure -a
sudo apt full-upgrade -y
```

Meldet apt, dass eine **Sperre** von einem anderen Prozess gehalten wird, installiert das
System gerade selbst Updates im Hintergrund → ein paar Minuten warten, nicht abbrechen.

### `Couldn't find the start of the patch series` bei `apt update`

Harmlos. apt lädt danach automatisch die vollständige Paketliste.

### Orange Pi startet während des Updates von selbst neu

Ein Update löst **nie** selbst einen Neustart aus. Passiert es (z. B. beim Entpacken von
`armbian-firmware`, wenn viel auf die SSD geschrieben wird), ist fast immer die
**Stromversorgung** zu schwach: CPU + NVMe unter Last ziehen kurzzeitig viel Strom.

```mermaid
flowchart TD
    start(["Orange Pi startet von selbst neu"]) --> q1{"Passiert es bei hoher Last?<br/>Update, Start der Container"}
    q1 -- "ja" --> q2{"journalctl -b -1:<br/>Log bricht einfach ab?"}
    q1 -- "nein, auch im Leerlauf" --> hw["Hardware prüfen:<br/>Kabel, SSD, anderes Netzteil testen"]
    q2 -- "ja, kein „panic“, kein „thermal“" --> psu["⚡ Netzteil zu schwach<br/>→ 5 V / 4 A USB-C"]
    q2 -- "„thermal“ / „critical temperature“" --> heat["🌡️ Überhitzung<br/>→ Kühlkörper, Lüfter"]
    q2 -- "„kernel panic“ / Fehler" --> sw["🐞 Software<br/>→ Kernel „vendor“ testen, Meldung notieren"]

    classDef fix fill:#dafbe1,stroke:#1a7f37,color:#0b2e13
    class psu,heat,sw,hw fix
```

1. **Update nicht immer wieder starten** – sind Kernel- oder Bootloader-Pakete
   (`linux-image-…`, `linux-u-boot-…`) betroffen, kann ein Abbruch das System unstartbar machen.
2. Netzteil prüfen: mind. **5 V / 4 A**, kurzes, dickes USB-C-Kabel, kein Handy-Ladegerät.
3. Temperatur prüfen (Wert ÷ 1000 = °C) und Kühlung sicherstellen:

   ```bash
   cat /sys/class/thermal/thermal_zone*/temp
   ```

4. Ungewollte Neustarts anzeigen:

   ```bash
   journalctl --list-boots | tail -5
   sudo dmesg | grep -iE "nvme|voltage|power|thermal|error" | tail -20
   ```

5. Mit stärkerem Netzteil: `sudo dpkg --configure -a`, dann `sudo apt full-upgrade -y`.

### Unbekannte Paketquelle bei `apt update`

Auf einem Sicherheits-Server sollte jede Paketquelle bekannt sein. Prüfen, woher sie kommt:

```bash
ls -l /etc/apt/sources.list.d/
grep -rn "<name-der-quelle>" /etc/apt/
```

## Fertig, wenn …

- [ ] `lsblk` zeigt `/` auf `nvme0n1p1`, keine SD-Karte mehr nötig
- [ ] Login per SSH mit dem eigenen Benutzer funktioniert
- [ ] `sudo apt full-upgrade -y` läuft ohne Neustart und ohne Fehler durch
- [ ] `sudo dpkg --audit` gibt nichts aus
- [ ] Hostname ist `soc-orangepi`
- [ ] Orange Pi hat eine feste IP im selben Netz wie die anderen Geräte

Weiter mit Schritt 2b: SSH absichern, Docker und Systemeinstellungen für Wazuh.
