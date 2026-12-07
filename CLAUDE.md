# nginx-certup – Merkzettel

## Projekt
- Repo: `/home/oppe/Vorhaben/nginx-certup`
- Haupt-Skript: `certup.sh` (war früher `zert.sh`)
- Zweck: HTTPS-Einrichtung auf Debian/Ubuntu mit nginx + Certbot in einem Durchgang

## Skript-Ablauf (aktuell)
1. Optionen parsen (`--static`, `--dry-run`, `--remove`, `--help`)
2. Domain, Webroot, E-Mail, PHP-FPM-Socket abfragen
3. Zusammenfassung + Bestätigung
4. Webroot anlegen falls nötig (inkl. Starter-index.html)
5. HTTP-only nginx-Konfiguration → ACME-Challenge
6. DNS-A-Eintrag gegen öffentliche Server-IP prüfen
7. `certbot certonly --webroot` → Zertifikat holen
8. nginx-Konfiguration überschreiben: HTTP→HTTPS-Redirect + SSL
9. nginx neu laden

## Implementierte Features
- `--static`: PHP-Block weglassen, `try_files … =404`
- `--dry-run`: alle Schritte beschreiben ohne Dateien anzufassen
- `--remove`: nginx-Config + Symlink entfernen, Zertifikat optional widerrufen
- `--help`: Kurzübersicht mit Beispielen
- PHP-FPM-Auto-Detect: höchste installierte Version via `/run/php/php*-fpm.sock`
- DNS-Check: `host`/`dig` + `api.ipify.org`, Warnung mit J/N-Rückfrage
- Webroot-Erstellung: anbieten statt abbrechen

## Offene TODOs
- SAN-Zertifikate für mehrere Domains (`-d d1 -d d2`)
- `/etc/certup.conf` für CERTBOT_EMAIL
