# Incident-Bericht: <kurzer Titel, z. B. „SSH-Brute-Force auf acer-lab“>

> Kopieren nach `docs/incidents/JJJJ-MM-TT-<titel>.md` und ausfüllen.
> Bei Übungen „Übung“ in den Titel schreiben.

| Feld | Inhalt |
|---|---|
| **Datum / Zeit (Beginn)** | |
| **Erkannt durch** | Regel-ID + Beschreibung, z. B. `5712 sshd: brute force …` |
| **Betroffene Geräte** | Agent-Namen, IPs |
| **Schweregrad** | Niedrig / Mittel / Hoch / Kritisch |
| **Status** | Offen / In Bearbeitung / Abgeschlossen |
| **Bewertung** | Echter Vorfall / Fehlalarm (False Positive) / Übung |

## 1. Zusammenfassung

2–3 Sätze: Was ist passiert, was war die Auswirkung, was wurde getan?

## 2. Zeitlinie

| Zeit | Quelle (Agent / Regel / Log) | Ereignis |
|---|---|---|
| | | |
| | | |

## 3. Analyse

- **Wer?** (Benutzer, Quell-IP, Gerät)
- **Was?** (Befehle, Prozesse, Dateien, Verbindungen)
- **Wie?** (Ablauf, MITRE-ATT&CK-Techniken)

| Taktik | Technik (ID) | Beleg im SOC |
|---|---|---|
| | | |

## 4. Reaktion

| Phase | Maßnahme | Zeit |
|---|---|---|
| Eindämmung (Containment) | z. B. IP gesperrt (Active Response 651) | |
| Beseitigung (Eradication) | z. B. Benutzer gelöscht, Cron-Job entfernt | |
| Wiederherstellung (Recovery) | z. B. Dienst geprüft, Passwort geändert | |

## 5. Erkenntnisse (Lessons learned)

- Was hat gut funktioniert?
- Was wurde **nicht** erkannt (Erkennungslücke)?
- Welche Regel / Einstellung wird angepasst? (Commit verlinken)
