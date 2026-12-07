# nginx-certup

Ein einziges Bash-Skript (`certup.sh`), das auf Debian/Ubuntu in einem Durchgang
eine vollständig funktionierende HTTPS-Website einrichtet:

- schreibt eine nginx-Virtual-Host-Konfiguration
- holt ein Let's-Encrypt-Zertifikat via Certbot
- schreibt die Konfiguration für HTTPS mit HTTP → HTTPS-Weiterleitung um
- lädt nginx neu

Getestet auf Debian 12 / Ubuntu 24.04 mit nginx und Certbot.

---

## Voraussetzungen

| Paket | Zweck |
|---|---|
| `nginx` | Webserver |
| `certbot` | Let's-Encrypt-Client |
| `php<version>-fpm` | PHP-Prozessor – nur für PHP-Seiten erforderlich |

Die Domain muss bereits auf die IP-Adresse des Servers zeigen (DNS-A-Eintrag).
Das Skript prüft dies automatisch vor dem Certbot-Aufruf und warnt, wenn etwas
nicht stimmt.

---

## Installation

```bash
sudo curl -o /usr/local/bin/certup.sh \
  https://raw.githubusercontent.com/delinde/nginx-certup/main/certup.sh
sudo chmod +x /usr/local/bin/certup.sh
```

---

## Verwendung

```
certup.sh [Optionen] [Domain]
```

| Option | Beschreibung |
|---|---|
| `--static` | PHP-FPM-Block weglassen (für statische Webseiten) |
| `--dry-run` | Testmodus: anzeigen, was getan würde, ohne Dateien anzufassen |
| `--remove` | Site entfernen und Zertifikat optional widerrufen |
| `--help` | Hilfetext anzeigen |

### Interaktive Installation

```bash
certup.sh example.com
```

Das Skript stellt folgende Fragen:

```
Domain (z.B. example.com): example.com
Webroot [/home/www/example.com/html]:
E-Mail-Adresse:
```

- **Domain** – wird aus dem Kommandozeilenargument vorausgefüllt.
- **Webroot** – Enter drücken, um den vorgeschlagenen Pfad zu übernehmen,
  oder einen anderen eingeben. Falls das Verzeichnis noch nicht existiert,
  bietet das Skript an, es anzulegen (inkl. einer minimalen `index.html`).
- **E-Mail** – empfohlen für Ablauf-Erinnerungen von Let's Encrypt; kann
  leer gelassen werden.

Den PHP-FPM-Socket erkennt das Skript automatisch (höchste installierte
Version). Falls kein laufender Socket gefunden wird, wird nachgefragt.

### Statische Website (kein PHP)

```bash
certup.sh --static example.com
```

Die erzeugte nginx-Konfiguration enthält keinen `location ~ .php$`-Block
und verwendet `try_files … =404` als Fallback.

### Testmodus

```bash
certup.sh --dry-run example.com
```

Zeigt jeden Schritt inklusive der Dateiinhalte an, ohne eine einzige Datei
zu schreiben oder Certbot aufzurufen.

### Site entfernen

```bash
certup.sh --remove example.com
```

Entfernt nginx-Konfiguration und Symlink, lädt nginx neu und widerruft
auf Wunsch das Let's-Encrypt-Zertifikat.

### Zwei Domains, ein Inhaltsordner

```
certup.sh example.com
  Webroot: /home/www/example.com/html   ↵

certup.sh alias.example.com
  Webroot: /home/www/example.com/html   ← hier eintragen, dann ↵
```

### E-Mail-Adresse als Umgebungsvariable

```bash
export CERTBOT_EMAIL=ich@example.com
certup.sh example.com
```

---

## Was das Skript tut – Schritt für Schritt

1. Liest Optionen ein (`--static`, `--dry-run`, `--remove`).
2. Fragt Domain, Webroot, E-Mail und PHP-FPM-Socket ab.
3. Zeigt eine Zusammenfassung und fragt nach Bestätigung.
4. Legt das Webroot-Verzeichnis an (mit Starter-`index.html`), falls nötig.
5. Schreibt eine minimale HTTP-only nginx-Konfiguration für die ACME-Challenge.
6. Aktiviert die Site und lädt nginx neu.
7. Prüft, ob der DNS-A-Eintrag der Domain auf diesen Server zeigt.
8. Führt `certbot certonly --webroot` aus, um das Zertifikat zu holen.
9. Überschreibt die nginx-Konfiguration mit der vollständigen HTTPS-Version
   (HTTP → HTTPS-Weiterleitung + SSL-Block, mit oder ohne PHP-FPM).
10. Lädt nginx erneut.

Das Skript kann problemlos ein zweites Mal für dieselbe Domain aufgerufen werden:
Der Symlink in `sites-enabled` wird nur einmal angelegt, und Certbot überspringt
die Erneuerung, wenn das Zertifikat noch gültig ist.

---

## Angelegte Dateien

| Datei | Beschreibung |
|---|---|
| `/etc/nginx/sites-available/<domain>` | nginx-Virtual-Host-Konfiguration |
| `/etc/nginx/sites-enabled/<domain>` | Symlink auf die obige Datei |
| `/etc/letsencrypt/live/<domain>/` | Zertifikatsdateien |

---

## Mitmachen

Fehlerberichte, Pull Requests und Vorschläge sind willkommen – siehe [TODO.md](TODO.md).
