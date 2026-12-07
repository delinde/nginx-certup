# nginx-certup

A single Bash script (`certup.sh`) that sets up a fully working HTTPS site on
Debian/Ubuntu in one go:

- writes an nginx virtual-host configuration
- obtains a Let's Encrypt certificate via Certbot
- rewrites the configuration for HTTPS with an HTTP → HTTPS redirect
- reloads nginx

Tested on Debian 12 / Ubuntu 24.04 with nginx and Certbot.

---

## Prerequisites

| Package | Purpose |
|---|---|
| `nginx` | Web server |
| `certbot` | Let's Encrypt client |
| `php<version>-fpm` | PHP processor — only needed for PHP sites |

Your domain must already point to the server's IP address (DNS A record).
The script checks this automatically before calling Certbot and warns you if
something looks wrong.

---

## Installation

```bash
sudo curl -o /usr/local/bin/certup.sh \
  https://raw.githubusercontent.com/delinde/nginx-certup/main/certup.sh
sudo chmod +x /usr/local/bin/certup.sh
```

---

## Usage

```
certup.sh [options] [domain]
```

| Option | Description |
|---|---|
| `--static` | Skip the PHP-FPM block (for static sites) |
| `--dry-run` | Show what would be done without touching any files |
| `--remove` | Remove the site and optionally revoke the certificate |
| `--help` | Show usage information |

### Interactive install

```bash
certup.sh example.com
```

The script asks:

```
Domain (e.g. example.com): example.com
Webroot [/home/www/example.com/html]:
Email address:
```

- **Domain** – pre-filled from the command-line argument.
- **Webroot** – press Enter to accept the suggested path, or type a different
  one. If the directory does not exist the script offers to create it
  (including a minimal `index.html`).
- **Email** – recommended for Let's Encrypt renewal reminders; can be left
  empty.

PHP-FPM socket detection is automatic: the script picks the highest installed
version. If none is running you are asked to confirm or correct the value.

### Static site (no PHP)

```bash
certup.sh --static example.com
```

The generated nginx config omits the `location ~ .php$` block and uses a
plain `try_files … =404` fallback.

### Dry run (preview mode)

```bash
certup.sh --dry-run example.com
```

Shows every action that would be taken — config file contents included —
without writing a single file or running Certbot.

### Remove a site

```bash
certup.sh --remove example.com
```

Removes the nginx config and symlink, reloads nginx, and optionally revokes
the Let's Encrypt certificate.

### Two domains, one content folder

```
certup.sh example.com
  Webroot: /home/www/example.com/html   ↵

certup.sh alias.example.com
  Webroot: /home/www/example.com/html   ← type this, then ↵
```

### Email address as environment variable

```bash
export CERTBOT_EMAIL=you@example.com
certup.sh example.com
```

---

## What the script does, step by step

1. Parses options (`--static`, `--dry-run`, `--remove`).
2. Asks for domain, webroot, email, and PHP-FPM socket.
3. Shows a summary and asks for confirmation.
4. Creates the webroot directory (with a starter `index.html`) if needed.
5. Writes a minimal HTTP-only nginx config for the ACME challenge.
6. Enables the site and reloads nginx.
7. Checks that the domain's A record points to this server's IP.
8. Runs `certbot certonly --webroot` to obtain the certificate.
9. Overwrites the nginx config with the full HTTPS version
   (HTTP → HTTPS redirect + SSL block, with or without PHP-FPM).
10. Reloads nginx again.

The script is safe to run a second time on the same domain: the symlink in
`sites-enabled` is only created once, and Certbot skips renewal when the
certificate is still valid.

---

## File locations created

| File | Description |
|---|---|
| `/etc/nginx/sites-available/<domain>` | nginx virtual-host config |
| `/etc/nginx/sites-enabled/<domain>` | symlink to the above |
| `/etc/letsencrypt/live/<domain>/` | certificate files |

---

## Contributing

Bug reports, pull requests, and suggestions are welcome — see [TODO.md](TODO.md).
