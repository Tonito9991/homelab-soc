# Erkennungs-Matrix (Detection Coverage)

Welche Angriffstechniken erkennt mein SOC? Nach jeder Übung aus
[Schritt 10](../10-angriffe-simulieren.md) ausfüllen.

Legende: ✅ Alarm (Level ≥ 7) · 🟡 nur sichtbar (Ereignis/Hunting, kein Alarm) · ❌ nicht sichtbar

| # | Taktik | Technik (ID) | Gerät | Test | Erwartet | Ergebnis | Regel(n) | Lücke / Maßnahme |
|---|---|---|---|---|---|---|---|---|
| 1 | Reconnaissance | Port-Scan (T1046) | Acer ← Mac | `nmap` gegen Acer | ❌ (Suricata sieht Acer-Verkehr nicht) | | | |
| 2 | Reconnaissance | Port-Scan (T1046) | Orange Pi ← Acer | `nmap` gegen Orange Pi | ✅ Suricata | | | |
| 3 | Credential Access | Brute-Force (T1110) | Acer ← Mac | SSH-Schleife | ✅ 5712 + 651 | | | |
| 4 | Discovery | User Discovery (T1033) | Acer | Atomic T1033 #2 | 🟡 auditd | | | |
| 5 | Discovery | System Information (T1082) | Acer | Atomic T1082 #3 | 🟡 auditd | | | |
| 6 | Execution | Hacker-Werkzeug (T1059) | Acer | `nc` | ✅ 100120 | | | |
| 7 | Persistence | Cron (T1053.003) | Acer | Atomic T1053.003 #3 | ✅ FIM | | | |
| 8 | Persistence | SSH-Schlüssel (T1098.004) | Acer | `authorized_keys` | ✅ 100130 | | | |
| 9 | Persistence | Lokales Konto (T1136.001) | Acer | Atomic T1136.001 #1 | ✅ neuer Benutzer | | | |
| 10 | Discovery | whoami (T1033) | Windows | Atomic T1033 #8 | ✅ 100110 | | | |
| 11 | Persistence | Run-Key (T1547.001) | Windows | Atomic T1547.001 #1 | 🟡 Sysmon 13 | | | |
| 12 | Persistence | Autostart-Ordner (T1547.001) | Windows | Atomic T1547.001 #6 | ✅ 100140 | | | |
| 13 | Persistence | Lokales Konto (T1136.001) | Windows | Atomic T1136.001 #4 | ✅ Ereignis 4720 | | | |
| 14 | Execution | Schadsoftware-Testdatei (EICAR) | Windows | EICAR | ✅ Defender | | | |
| 15 | Command & Control | Phishing-/Malware-Domain | beliebig | DNS-Anfrage | ✅ 100302 | | | |

## Eigene Ergänzungen

| # | Taktik | Technik (ID) | Gerät | Test | Erwartet | Ergebnis | Regel(n) | Lücke / Maßnahme |
|---|---|---|---|---|---|---|---|---|
| | | | | | | | | |
