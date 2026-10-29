# Schritt 2a – Armbian auf dem Orange Pi 5 Plus installieren

Ziel: Der Orange Pi läuft mit **Armbian (Debian 13 „Trixie“, Minimal/CLI)** von der
**NVMe-SSD**. Das ist die Basis für den Wazuh-Server.

> ⚠️ **Die NVMe-SSD wird dabei komplett gelöscht.** Sichere vorher alles, was du vom
> aktuellen Orange-Pi-Ubuntu behalten willst.

## Was du brauchst

- eine **microSD-Karte** (mind. 16 GB, wird gelöscht) + Kartenleser am HP
- ein **LAN-Kabel** vom Orange Pi zur Sunrise-Box
- optional: Monitor (HDMI) + Tastatur – sonst geht alles auch per SSH vom HP aus

## Ablauf im Überblick

```
HP: Image auf SD-Karte  →  Orange Pi von SD starten  →  Ersteinrichtung
    →  System mit armbian-install auf NVMe übertragen  →  SD raus, neu starten  →  Updates
```

## 1. Image herunterladen und auf die SD-Karte schreiben (am HP)

1. Seite <https://www.armbian.com/orange-pi-5-plus/> öffnen.
2. Image wählen: **Debian 13 (Trixie) – Minimal / IOT**, Kernel **„current“**
   (Datei endet auf `.img.xz`, ca. 250–300 MB).
   - Falls später Netzwerk oder SSD nicht funktionieren: dieselbe Variante mit Kernel **„vendor“** nehmen.
   - Nicht nehmen: Desktop-Varianten (GNOME/XFCE/KDE), Kernel „edge“, Ubuntu 26.04 (noch zu neu).
3. Auf die SD-Karte schreiben, entweder mit dem **Armbian Imager** (von armbian.com) oder mit
   **balenaEtcher** (kann `.img.xz` direkt schreiben, nicht entpacken).
   Bei der Zielauswahl unbedingt die **SD-Karte** wählen, nicht die Festplatte des HP.
   Meldet Windows danach „Datenträger formatieren?“ → **Abbrechen**.

## 2. Orange Pi von der SD-Karte starten

1. Orange Pi ausschalten (Strom ab).
2. SD-Karte einstecken, LAN-Kabel an einen der beiden 2,5-Gbit-Ports.
3. Strom an. Normalerweise startet er jetzt von der SD-Karte.
   - Startet stattdessen das alte Orange-Pi-Ubuntu, liegt das an der Startreihenfolge des
     Bootloaders – dann melden, wir lösen das gemeinsam.

## 3. Ersteinrichtung

**Mit Monitor + Tastatur:** Login direkt am Bildschirm.

**Ohne Monitor (per SSH vom HP):**

1. In der Sunrise-Box (meist <http://192.168.1.1>) unter den verbundenen Geräten die
   IP-Adresse des Orange Pi suchen (Name z. B. `orangepi5-plus`).
2. Am HP in PowerShell:

   ```powershell
   ssh root@<IP-des-Orange-Pi>
   ```

Beim ersten Login:

| Abfrage | Eingabe |
|---|---|
| Passwort | `1234` (Armbian-Startpasswort, wird sofort ersetzt) |
| Neues root-Passwort | starkes, eigenes Passwort |
| Shell | `bash` |
| Neuer Benutzer | z. B. `soc` mit eigenem starkem Passwort – **mit diesem Benutzer arbeiten wir künftig** |
| Zeitzone / Sprache | `Europe/Zurich`, Sprache nach Wunsch |

Danach kurz prüfen, ob alles erkannt wird:

```bash
lsblk -o NAME,SIZE,TYPE,MOUNTPOINT   # nvme0n1 muss auftauchen
ip -br a                             # Netzwerk-Ports und IP-Adresse
```

## 4. System auf die NVMe-SSD übertragen

```bash
sudo armbian-install
```

Im Menü die Option **„Boot from MTD/SPI – system on SATA, USB or NVMe“** wählen, dann als
Ziel die NVMe (`/dev/nvme0n1…`) auswählen und das Formatieren bestätigen (Dateisystem `ext4`).

Das Programm schreibt den Bootloader in den kleinen SPI-Speicher des Boards und das
System auf die SSD. Das dauert ein paar Minuten.

Wenn es fertig ist:

```bash
sudo poweroff
```

Strom ab, **SD-Karte entfernen**, Strom wieder an.

## 5. Nach dem Neustart

```bash
# Läuft das System von der SSD? Bei "/" muss nvme0n1p… stehen
lsblk -o NAME,SIZE,TYPE,MOUNTPOINT

# System aktualisieren
sudo apt update && sudo apt full-upgrade -y

# Rechnernamen setzen
sudo hostnamectl set-hostname soc-orangepi

sudo reboot
```

## 6. Feste IP-Adresse in der Sunrise-Box

Damit die Agents den SOC-Server immer unter derselben Adresse finden, in der Sunrise-Box
für den Orange Pi eine **feste IP (DHCP-Reservierung)** einrichten. Die Adresse notieren –
sie wird in den nächsten Schritten gebraucht.

## Fertig, wenn …

- [ ] `lsblk` zeigt `/` auf `nvme0n1p…`
- [ ] Login per SSH mit dem eigenen Benutzer funktioniert
- [ ] `sudo apt update` läuft ohne Fehler
- [ ] Orange Pi hat eine feste IP in der Sunrise-Box

Weiter mit Schritt 2b: Docker und Systemeinstellungen für Wazuh.
