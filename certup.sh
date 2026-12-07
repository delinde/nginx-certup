#!/bin/bash
set -e

# ── Farben ────────────────────────────────────────────────────────────────────
G=$'\033[0;32m'   # grün  – Erfolg
Y=$'\033[1;33m'   # gelb  – Fragen / Warnungen
RO=$'\033[0;31m'  # rot   – Fehler
R=$'\033[0m'      # reset

# ── Hilfe ─────────────────────────────────────────────────────────────────────
usage() {
    cat <<USAGE
Verwendung: certup.sh [Optionen] [Domain]

Optionen:
  --static     Kein PHP-FPM (für statische Webseiten)
  --dry-run    Testmodus: zeigt an, was getan würde
  --remove     Site und Zertifikat entfernen
  --help, -h   Diese Hilfe anzeigen

Beispiele:
  certup.sh example.com
  certup.sh --static example.com
  certup.sh --remove example.com
  certup.sh --dry-run example.com
USAGE
}

# ── Root-Rechte sicherstellen ──────────────────────────────────────────────────
if [[ $EUID -ne 0 ]]; then
    exec sudo "$0" "$@"
fi

# ── Optionen einlesen ─────────────────────────────────────────────────────────
DRY_RUN=false
STATIC=false
MODE="install"
DOMAIN_ARG=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run) DRY_RUN=true;   shift ;;
        --static)  STATIC=true;    shift ;;
        --remove)  MODE="remove";  shift ;;
        --help|-h) usage; exit 0 ;;
        -*)
            echo "${RO}Unbekannte Option: $1${R}" >&2
            usage >&2
            exit 1
            ;;
        *)
            DOMAIN_ARG="${DOMAIN_ARG:-$1}"
            shift
            ;;
    esac
done

# ── Hilfsfunktionen ───────────────────────────────────────────────────────────

# Befehl ausführen oder im Testmodus nur beschreiben
run_cmd() {
    if [[ "$DRY_RUN" == true ]]; then
        echo "  [dry-run] $*"
    else
        "$@"
    fi
}

# Wahrscheinlichsten Webroot vorschlagen
detect_webroot() {
    local domain="$1"
    local candidates=(
        "/home/www/${domain}/html"
        "/var/www/${domain}/html"
        "/var/www/${domain}/public_html"
        "/var/www/${domain}/public"
        "/srv/www/${domain}/html"
    )
    for path in "${candidates[@]}"; do
        [[ -d "$path" ]] && echo "$path" && return
    done
    echo "${candidates[0]}"
}

# Höchste installierte PHP-FPM-Version ermitteln
detect_php_sock() {
    local sock
    sock=$(ls /run/php/php*-fpm.sock 2>/dev/null | sort -V | tail -1)
    if [[ -S "$sock" ]]; then
        basename "$sock"
    else
        echo "php8.3-fpm.sock"   # Fallback
    fi
}

# DNS-A-Eintrag gegen öffentliche Server-IP prüfen
check_dns() {
    local domain="$1"
    local server_ip domain_ip

    server_ip=$(curl -s --max-time 5 https://api.ipify.org 2>/dev/null \
             || curl -s --max-time 5 https://checkip.amazonaws.com 2>/dev/null \
             || echo "")
    server_ip="${server_ip//[[:space:]]/}"

    if [[ -z "$server_ip" ]]; then
        echo "${Y}Warnung: Öffentliche IP konnte nicht ermittelt werden – DNS-Prüfung übersprungen.${R}"
        return
    fi

    if command -v host &>/dev/null; then
        domain_ip=$(host -t A "$domain" 2>/dev/null \
            | awk '/has address/{print $NF}' | head -1 || true)
    elif command -v dig &>/dev/null; then
        domain_ip=$(dig +short A "$domain" 2>/dev/null \
            | grep -E '^[0-9]+\.' | head -1 || true)
    else
        echo "${Y}Warnung: Weder 'host' noch 'dig' verfügbar – DNS-Prüfung übersprungen.${R}"
        return
    fi

    if [[ -z "$domain_ip" ]]; then
        echo ""
        echo "${RO}Warnung: Für ${domain} wurde kein A-Eintrag gefunden.${R}"
        echo "${RO}         Certbot wird wahrscheinlich scheitern.${R}"
        read -e -p "${Y}Trotzdem fortfahren? [j/N]: ${R}" -i "N" DNS_CONTINUE
        [[ "$DNS_CONTINUE" =~ ^[Jj]$ ]] || exit 1
    elif [[ "$domain_ip" != "$server_ip" ]]; then
        echo ""
        echo "${RO}Warnung: ${domain} zeigt auf ${domain_ip},${R}"
        echo "${RO}         dieser Server hat IP ${server_ip}.${R}"
        echo "${RO}         Certbot wird wahrscheinlich scheitern.${R}"
        read -e -p "${Y}Trotzdem fortfahren? [j/N]: ${R}" -i "N" DNS_CONTINUE
        [[ "$DNS_CONTINUE" =~ ^[Jj]$ ]] || exit 1
    else
        echo "${G}→ DNS OK: ${domain} → ${domain_ip}${R}"
    fi
}

# Aufräumen bei Skript-Ende (normal oder Fehler)
TMP_HTTP=""
TMP_HTTPS=""
cleanup() { rm -f "$TMP_HTTP" "$TMP_HTTPS"; }
trap cleanup EXIT

# ── Banner ────────────────────────────────────────────────────────────────────
echo ""
echo "=== Dies ist certup.sh"
echo "=== Ziel: HTTPS mit dem richtigen Let's-Encrypt-Zertifikat in nginx einrichten."
[[ "$DRY_RUN" == true ]] && echo "=== ${Y}TESTMODUS – Es werden keine Änderungen vorgenommen.${R}"
echo ""

# ═══════════════════════════════════════════════════════════════════════════════
# MODUS: --remove
# ═══════════════════════════════════════════════════════════════════════════════
if [[ "$MODE" == "remove" ]]; then
    if [[ -z "$DOMAIN_ARG" ]]; then
        read -e -p "${Y}Domain, die entfernt werden soll: ${R}" DOMAIN
    else
        DOMAIN="$DOMAIN_ARG"
        echo "Domain: $DOMAIN"
    fi

    [[ -z "$DOMAIN" ]] && { echo "${RO}Fehler: Keine Domain angegeben.${R}" >&2; exit 1; }

    CONF_AVAIL="/etc/nginx/sites-available/${DOMAIN}"
    CONF_ENABLED="/etc/nginx/sites-enabled/${DOMAIN}"

    echo ""
    echo "Folgendes wird entfernt:"
    [[ -f "$CONF_AVAIL" ]]   && echo "  nginx-Konfiguration : $CONF_AVAIL"
    [[ -L "$CONF_ENABLED" ]] && echo "  nginx-Symlink       : $CONF_ENABLED"
    echo "  Let's-Encrypt-Zertifikat: $DOMAIN"
    echo ""

    read -e -p "${RO}Wirklich entfernen? [j/N]: ${R}" -i "N" REMOVE_CONFIRM
    [[ "$REMOVE_CONFIRM" =~ ^[Jj]$ ]] || { echo "Abgebrochen."; exit 0; }

    [[ -L "$CONF_ENABLED" ]] && run_cmd rm "$CONF_ENABLED"
    [[ -f "$CONF_AVAIL" ]]   && run_cmd rm "$CONF_AVAIL"

    if [[ "$DRY_RUN" == true ]]; then
        echo "  [dry-run] nginx -t && systemctl reload nginx"
    else
        nginx -t && systemctl reload nginx
    fi

    echo ""
    read -e -p "${Y}Zertifikat auch bei Let's Encrypt widerrufen und löschen? [j/N]: ${R}" -i "N" REVOKE_CONFIRM
    if [[ "$REVOKE_CONFIRM" =~ ^[Jj]$ ]]; then
        if [[ "$DRY_RUN" == true ]]; then
            echo "  [dry-run] certbot revoke --cert-name ${DOMAIN} --non-interactive"
            echo "  [dry-run] certbot delete --cert-name ${DOMAIN} --non-interactive"
        else
            certbot revoke --cert-name "$DOMAIN" --non-interactive || true
            certbot delete  --cert-name "$DOMAIN" --non-interactive || true
        fi
    fi

    echo ""
    echo "${G}→ ${DOMAIN} wurde entfernt.${R}"
    exit 0
fi

# ═══════════════════════════════════════════════════════════════════════════════
# MODUS: install (Standard)
# ═══════════════════════════════════════════════════════════════════════════════

# 1. Domain
read -e -p "${Y}Domain (z.B. example.com): ${R}" -i "$DOMAIN_ARG" DOMAIN

if [[ -z "$DOMAIN" ]]; then
    echo "${RO}Fehler: Keine Domain eingegeben.${R}" >&2
    exit 1
fi

# 2. Webroot
WEBROOT_DEFAULT=$(detect_webroot "$DOMAIN")
read -e -p "${Y}Webroot: ${R}" -i "$WEBROOT_DEFAULT" WEBROOT
WEBROOT="${WEBROOT:-$WEBROOT_DEFAULT}"

# 3. E-Mail-Adresse
echo ""
echo "Let's-Encrypt-Zertifikate laufen nach 90 Tagen ab und werden in der Regel"
echo "selbsttätig erneuert – die Angabe einer E-Mail-Adresse ist dafür nicht erforderlich."
echo "Empfohlen ist sie dennoch: Sie erhalten dann eine Erinnerung, falls die"
echo "automatische Erneuerung einmal ausbleiben sollte."
echo "(Feld einfach leer lassen = kein Problem, solange der Certbot-Dienst läuft.)"
read -e -p "${Y}E-Mail-Adresse: ${R}" -i "${CERTBOT_EMAIL:-}" EMAIL
echo ""
if [[ -n "$EMAIL" ]]; then
    EMAIL_OPT="--email $EMAIL"
    echo "${G}  → Ablauf-Erinnerungen werden gesendet an: $EMAIL${R}"
else
    EMAIL_OPT="--register-unsafely-without-email"
    echo "  → Kein E-Mail – die selbsttätige Erneuerung läuft trotzdem."
fi

# 4. PHP-FPM-Socket ermitteln (entfällt bei --static)
if [[ "$STATIC" == false ]]; then
    PHP_SOCK=$(detect_php_sock)
    if [[ -S "/run/php/${PHP_SOCK}" ]]; then
        echo ""
        echo "${G}→ PHP-FPM erkannt: ${PHP_SOCK}${R}"
    else
        echo ""
        echo "${Y}Kein laufender PHP-FPM-Socket gefunden (Fallback: ${PHP_SOCK}).${R}"
        read -e -p "${Y}PHP-FPM-Socket: ${R}" -i "$PHP_SOCK" PHP_SOCK_INPUT
        PHP_SOCK="${PHP_SOCK_INPUT:-$PHP_SOCK}"
    fi
fi

# 5. Zusammenfassung + Bestätigung
echo ""
echo "──────────────────────────────────────────────"
echo "  Domain   : $DOMAIN"
echo "  Webroot  : $WEBROOT"
echo "  E-Mail   : ${EMAIL:-keine}"
if [[ "$STATIC" == true ]]; then
    echo "  Modus    : statisch (kein PHP-FPM)"
else
    echo "  PHP-FPM  : $PHP_SOCK"
fi
[[ "$DRY_RUN" == true ]] && echo "  Testmodus: Ja (keine Änderungen)"
echo "──────────────────────────────────────────────"
echo ""
echo "Das Skript wird jetzt:"
echo "  1. Eine nginx-Konfiguration für $DOMAIN schreiben"
echo "  2. Ein Let's-Encrypt-Zertifikat beantragen"
echo "  3. nginx für HTTPS neu laden"
echo ""
read -e -p "${Y}Fortfahren? [J/n]: ${R}" -i "J" CONFIRM
if [[ ! "$CONFIRM" =~ ^[Jj]$ ]]; then
    echo "Abgebrochen."
    exit 0
fi

# Variablen
CONF_AVAIL="/etc/nginx/sites-available/${DOMAIN}"
CONF_ENABLED="/etc/nginx/sites-enabled/${DOMAIN}"
ACME_ROOT="/var/www/html"
CERT_DIR="/etc/letsencrypt/live/${DOMAIN}"

# 6. Webroot anlegen wenn nötig
if [[ ! -d "$WEBROOT" ]]; then
    echo ""
    echo "${Y}Verzeichnis $WEBROOT existiert noch nicht.${R}"
    read -e -p "${Y}Ordner jetzt anlegen (inkl. index.html)? [J/n]: ${R}" -i "J" CREATE_DIR
    if [[ "$CREATE_DIR" =~ ^[Jj]$ ]]; then
        run_cmd mkdir -p "$WEBROOT"
        if [[ "$DRY_RUN" == false ]]; then
            cat > "$WEBROOT/index.html" <<INDEXEOF
<!DOCTYPE html>
<html lang="de">
<head><meta charset="UTF-8"><title>${DOMAIN}</title></head>
<body>
<h1>${DOMAIN}</h1>
<p>Eingerichtet von certup.sh</p>
</body>
</html>
INDEXEOF
        else
            echo "  [dry-run] Schreibe ${WEBROOT}/index.html"
        fi
        echo "${G}→ $WEBROOT angelegt.${R}"
    else
        echo "${RO}Abgebrochen. Bitte legen Sie $WEBROOT zuerst an.${R}" >&2
        exit 1
    fi
fi

# 7. HTTP-only nginx-Config schreiben (für ACME-Challenge)
echo ""
echo "${G}→ Schreibe nginx-Konfiguration (HTTP) ...${R}"

TMP_HTTP=$(mktemp)
cat > "$TMP_HTTP" <<NGINX_HTTP
server {
    listen 80;
    listen [::]:80;
    server_name ${DOMAIN};

    location /.well-known/acme-challenge/ {
        root ${ACME_ROOT};
    }

    location / {
        root ${WEBROOT};
    }
}
NGINX_HTTP

if [[ "$DRY_RUN" == true ]]; then
    echo "  [dry-run] Schreibe ${CONF_AVAIL}:"
    cat "$TMP_HTTP"
else
    cp "$TMP_HTTP" "$CONF_AVAIL"
fi

# 8. Site aktivieren + nginx neu laden
if [[ "$DRY_RUN" == true ]]; then
    [[ ! -L "$CONF_ENABLED" ]] && echo "  [dry-run] ln -s $CONF_AVAIL $CONF_ENABLED"
    echo "  [dry-run] nginx -t && systemctl reload nginx"
else
    if [[ ! -L "$CONF_ENABLED" ]]; then
        ln -s "$CONF_AVAIL" "$CONF_ENABLED"
    fi
    nginx -t
    systemctl reload nginx
fi
echo "${G}→ nginx geladen (HTTP).${R}"

# 9. DNS-A-Eintrag prüfen
echo ""
check_dns "$DOMAIN"

# 10. Zertifikat holen
echo ""
echo "${G}→ Certbot beantragt das Zertifikat bei Let's Encrypt ...${R}"
echo "  (Ihr Server muss über Port 80 aus dem Internet erreichbar sein.)"
echo ""

if [[ "$DRY_RUN" == true ]]; then
    echo "  [dry-run] certbot certonly --webroot -w ${ACME_ROOT} -d ${DOMAIN} \\"
    echo "            --non-interactive --agree-tos ${EMAIL_OPT}"
else
    certbot certonly --webroot -w "$ACME_ROOT" -d "$DOMAIN" \
        --non-interactive --agree-tos $EMAIL_OPT
fi

# 11. Vollständige Config schreiben (HTTP-Redirect + HTTPS)
echo ""
echo "${G}→ Schreibe nginx-Konfiguration (HTTPS) ...${R}"

TMP_HTTPS=$(mktemp)

# Gemeinsamer Anfang: HTTP-Redirect-Block + HTTPS-Rahmen
cat > "$TMP_HTTPS" <<NGINX_BASE
# HTTP -> HTTPS Redirect
server {
    listen 80;
    listen [::]:80;
    server_name ${DOMAIN};

    location /.well-known/acme-challenge/ {
        root ${ACME_ROOT};
    }

    location / {
        return 301 https://\$host\$request_uri;
    }
}

# HTTPS
server {
    listen 443 ssl;
    listen [::]:443 ssl;
    server_name ${DOMAIN};

    ssl_certificate ${CERT_DIR}/fullchain.pem;
    ssl_certificate_key ${CERT_DIR}/privkey.pem;

    root ${WEBROOT};
NGINX_BASE

# PHP oder statisch
if [[ "$STATIC" == false ]]; then
    cat >> "$TMP_HTTPS" <<NGINX_PHP
    index index.php index.html;

    location / {
        try_files \$uri \$uri/ /index.php?\$query_string;
    }

    location ~ \.php\$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/${PHP_SOCK};
    }
}
NGINX_PHP
else
    cat >> "$TMP_HTTPS" <<NGINX_STATIC
    index index.html;

    location / {
        try_files \$uri \$uri/ =404;
    }
}
NGINX_STATIC
fi

if [[ "$DRY_RUN" == true ]]; then
    echo "  [dry-run] Schreibe ${CONF_AVAIL}:"
    cat "$TMP_HTTPS"
    echo "  [dry-run] nginx -t && systemctl reload nginx"
else
    cp "$TMP_HTTPS" "$CONF_AVAIL"
    nginx -t
    systemctl reload nginx
fi

# 12. Abschlussmeldung
echo ""
echo "${G}══════════════════════════════════════════════${R}"
if [[ "$DRY_RUN" == true ]]; then
    echo "${Y}  Testmodus abgeschlossen – keine Änderungen vorgenommen.${R}"
    echo "${Y}  Führen Sie das Skript ohne --dry-run aus, um fortzufahren.${R}"
else
    echo "${G}  Fertig!  https://${DOMAIN}  ist jetzt aktiv.${R}"
    echo ""
    echo "  Bitte testen:"
    echo "${Y}    http://${DOMAIN}${R}   → sollte auf HTTPS weiterleiten"
    echo "${Y}    https://${DOMAIN}${R}  → sollte Ihre Seite zeigen"
fi
echo "${G}══════════════════════════════════════════════${R}"
echo ""
