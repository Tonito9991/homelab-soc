# Schritt 7 – Active Response: Angreifer-IPs automatisch sperren

Ziel: Versucht jemand, sich per SSH auf einem deiner Linux-Geräte durchzuraten
(Brute-Force), sperrt Wazuh die Angreifer-IP **automatisch** für 10 Minuten in der
Firewall dieses Geräts – und du bekommst eine Telegram-Nachricht.

> **Voraussetzung:** Agents verbunden ([Schritt 4](04-agents.md)), idealerweise Shuffle
> eingerichtet ([Schritt 6](06-shuffle.md)), damit du die Sperre auch mitbekommst.

## Von „erkennen“ zu „reagieren“

Bis jetzt hat dein SOC nur **erkannt**. Active Response ist der Schritt zum **Reagieren** –
das „R“ in **XDR** (Extended Detection and **Response**).

```
 Angreifer ──► 10× falscher SSH-Login ──► Acer (Agent)
                                             │ Logs
                                             ▼
                                   Wazuh-Manager: Regel 5763 "Brute-Force" (Level 10)
                                             │
                     ┌───────────────────────┴───────────────────────┐
                     ▼                                               ▼
   Befehl an den Acer-Agent: "firewall-drop <IP>"       Alarm an Shuffle → Telegram 📱
                     │
                     ▼
   Acer: iptables blockiert die IP für 600 s, danach automatisch wieder frei
```

Die Sperre passiert **auf dem angegriffenen Gerät** selbst. Der Orange Pi muss dafür
nicht im Datenweg liegen – deshalb funktioniert das auch, obwohl deine Geräte per WLAN
direkt am Router hängen.

### Was eingestellt ist

| Auslöser (Regel) | Bedeutung | Reaktion |
|---|---|---|
| **5712** | viele Login-Versuche mit nicht existierenden Benutzern | IP 10 Min. sperren |
| **5720** | viele fehlgeschlagene Anmeldungen | IP 10 Min. sperren |
| **5763** | viele falsche Passwörter (SSH) | IP 10 Min. sperren |

Konfiguration: Block `<active-response>` in `wazuh/config/wazuh_cluster/wazuh_manager.conf`.
Der Sperr-Befehl `firewall-drop` ist ein Script, das jeder Linux-Agent mitbringt.

### Warum nur 10 Minuten?

Automatische Reaktionen können **auch dich treffen**: ein vertipptes Passwort zu oft, ein
falsch konfiguriertes Script – und plötzlich ist dein eigener Mac gesperrt. Mit einer
Zeitbegrenzung ist ein Fehlgriff nach 10 Minuten von selbst behoben. Für einen
automatisierten Angriff (Bot) sind 10 Minuten Pause trotzdem ein großes Hindernis.

### Die Ausnahmeliste (Whitelist)

Manche IPs dürfen **nie** gesperrt werden – sonst sperrt sich das SOC selbst aus:

- der **Orange Pi** (SOC-Server)
- der **Router / das Gateway** (sonst ist ggf. das ganze Internet weg)

Diese IPs stehen in `wazuh/.env` (`AR_WHITELIST`). **Nicht** eintragen: den Mac/PC,
von dem aus du testest – sonst funktioniert der Test nicht.

> 💡 **SOC-Abwägung:** Je mehr automatisch gesperrt wird, desto schneller die Reaktion –
> aber desto größer der Schaden bei Fehlalarmen. Firmen automatisieren deshalb nur bei
> **eindeutigen** Mustern (wie Brute-Force) und lassen bei allem anderen einen Menschen
> entscheiden.

---

## 7.1 Einspielen

Auf dem Orange Pi:

```bash
cd ~/homelab-soc && git pull
cd wazuh
nano .env
```

Am Ende ergänzen (Gateway-IP mit `ip route | grep default` auf dem Orange Pi prüfen):

```
AR_WHITELIST="192.168.2.3 192.168.2.1"
```

```bash
./scripts/apply-config.sh
```

✅ **Prüfung:**

```bash
docker compose exec wazuh.manager grep -A6 "<active-response>" /var/ossec/etc/ossec.conf
docker compose exec wazuh.manager grep "<white_list>" /var/ossec/etc/ossec.conf
```

Erwartet: der Block mit `firewall-drop` und `5712,5720,5763` sowie die Whitelist mit
`127.0.0.1`, Orange Pi und Router.

**Auf dem Acer** sicherstellen, dass `iptables` vorhanden ist (benutzt `firewall-drop`):

```bash
which iptables || sudo apt install -y iptables
```

---

## 7.2 Test: Brute-Force vom Mac auf den Acer

> ⚠️ Der Mac wird danach **10 Minuten lang** keine Verbindung zum Acer haben – das ist
> der Sinn des Tests. Andere Geräte (Orange Pi, Internet) sind nicht betroffen.

Im Mac-Terminal (`<ACER-IP>` einsetzen) – 12 Verbindungen mit erfundenen Benutzernamen.
`BatchMode` sorgt dafür, dass nicht nach Passwörtern gefragt wird:

```bash
for i in $(seq 1 12); do
  ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=no "test$i@<ACER-IP>"
done
```

Jede Verbindung wird abgelehnt (`Permission denied`). Nach ca. 8 Versuchen werden die
nächsten nur noch mit `Connection timed out` beantwortet → **die IP des Macs ist gesperrt**.

### Was du jetzt prüfen kannst

**Im Dashboard** (**☰ → Threat intelligence → Threat Hunting → Events**), Filter
`agent.name:acer-lab`:

| Regel | Bedeutung |
|---|---|
| 5710 (mehrmals) | „Attempt to login using a non-existent user“ – die einzelnen Versuche |
| **5712** | „brute force … non existent user“ – das **Muster** wurde erkannt (Level 10) |
| **651** | „Host Blocked by firewall-drop Active Response“ – die **Reaktion** |
| 652 | „Host Unblocked …“ – nach 10 Minuten |

**Auf dem Handy:** Telegram-Nachricht zu Regel 5712 (Level 10, über Shuffle).

**Auf dem Acer** (lokal am Acer, nicht per SSH vom Mac – der ist ja gesperrt):

```bash
sudo iptables -S INPUT | grep DROP                 # -A INPUT -s <MAC-IP>/32 -j DROP
sudo tail -5 /var/ossec/logs/active-responses.log  # was firewall-drop gemacht hat
```

Nach 10 Minuten ist der Eintrag verschwunden und SSH vom Mac aus funktioniert wieder.

> 💡 **Das ist der komplette SOC-Kreislauf in klein:** Angriff → Erkennung (Regel 5712) →
> automatische Reaktion (Sperre) → Benachrichtigung (Telegram) → Nachweis im Dashboard
> (Regel 651/652). Schreib dir für jeden Test kurz auf: Wann? Was ist passiert? Was hat
> das SOC gemacht? So entsteht dein erstes „Incident-Protokoll“.

### Sperre vorzeitig aufheben

Am Acer:

```bash
sudo iptables -D INPUT -s <MAC-IP> -j DROP
sudo iptables -D FORWARD -s <MAC-IP> -j DROP 2>/dev/null || true
```

---

## 7.3 Und Windows?

Für Windows bringt Wazuh den Befehl `netsh` mit (Windows-Firewall-Regel). Sinnvoll ist
das bei Angriffen **über das Netzwerk** (z. B. viele fehlgeschlagene RDP- oder
Freigabe-Anmeldungen). Dein HP mit Windows bietet solche Dienste normalerweise nicht an –
fehlgeschlagene Anmeldungen am Sperrbildschirm haben keine Angreifer-IP. Deshalb ist für
Windows vorerst nichts eingestellt.

Für die Zukunft (z. B. eine Windows-VM mit RDP auf dem HP): einen weiteren
`<active-response>`-Block mit `<command>netsh</command>` und der Regel-ID für
„mehrere fehlgeschlagene Windows-Anmeldungen“ (im Dashboard nachschlagen) ergänzen.

---

## 7.4 Ideen zum Weiterbauen

| Idee | Wie |
|---|---|
| **Wiederholungstäter länger sperren** | Agent-Option `repeated_offenders` (z. B. 30, 60, 120 Minuten beim 2., 3., 4. Mal) |
| **Bekannt bösartige IPs sofort sperren** | Wazuh-Liste `malicious-ioc/malicious-ip` mit eigener Regel + Active Response |
| **Sperre per Knopfdruck** | Shuffle-Workflow, der bei einem Alarm in Telegram fragt „sperren?“ und dann die Wazuh-API aufruft |
| **Benutzerkonto sperren** | Befehl `disable-account` (vorhanden) – nur mit großer Vorsicht |

---

## Fertig, wenn …

- [ ] `AR_WHITELIST` in `wazuh/.env` gesetzt (Orange Pi + Router), `apply-config.sh` ausgeführt
- [ ] `<active-response>` und Whitelist stehen in der ossec.conf des Managers
- [ ] Brute-Force-Test vom Mac: SSH zum Acer wird nach ~8 Versuchen blockiert
- [ ] Im Dashboard: 5712 → 651 → (nach 10 Min.) 652
- [ ] Telegram-Nachricht zu 5712 erhalten
- [ ] Kurzes Incident-Protokoll zum Test geschrieben

Weiter mit Schritt 8: Suricata und DNS-Filter – das Netzwerk sichtbar machen.

---

## Probleme und Lösungen

### Es wird nichts gesperrt

1. Kam Regel **5712** (bzw. 5720/5763) überhaupt? Wenn nicht: mehr Versuche in kürzerer Zeit
   (das Muster verlangt ~8 Versuche innerhalb von 2 Minuten).
2. Steht die IP des Testgeräts in der **Whitelist**? Dann wird bewusst nicht gesperrt.
3. Hat der Agent den Befehl bekommen? Am Acer: `sudo tail /var/ossec/logs/active-responses.log`
4. Fehlt `iptables` am Acer? `sudo apt install -y iptables`

### Ich habe mich selbst ausgesperrt

- 10 Minuten warten – die Sperre hebt sich selbst auf.
- Oder direkt am gesperrten Gerät (Tastatur/Bildschirm) die Sperre löschen (siehe 7.2).
- Danach die eigene IP prüfen: Sollte sie dauerhaft geschützt sein, in `AR_WHITELIST` aufnehmen
  (dann aber für Tests ein anderes Gerät als „Angreifer“ nehmen).

### Sperre auf dem Orange Pi wirkt nicht auf Docker-Dienste

`firewall-drop` sperrt in den Ketten `INPUT` **und** `FORWARD` – damit sind auch die von
Docker veröffentlichten Ports (Dashboard 443, Shuffle 3001 …) für die gesperrte IP
blockiert. Prüfen: `sudo iptables -S FORWARD | grep DROP`.
