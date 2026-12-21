# enoiko-installer

Installer, updater and manager for [Enoiko](https://github.com/Enoiko/enoiko) – the self-hosted cloud for files, calendars and contacts – on Linux (LXC, VM, bare metal). Uses the official release binaries from GitHub. German and English.

Installer, Updater und Verwaltung für [Enoiko](https://github.com/Enoiko/enoiko) auf Linux (LXC, VM, Bare-Metal). Nutzt die offiziellen Release-Binaries von GitHub. Deutsch und Englisch.

## Installation (one line / eine Zeile)

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/roswitina/enoiko-installer/main/enoiko-installer.sh)
```

Run as root. Without a command the script opens a menu; the first question is the language.
Als root ausführen. Ohne Befehl öffnet sich ein Menü; zuerst wird die Sprache abgefragt.

Prefer to read the script first? / Lieber vorher ansehen?

```bash
curl -fsSL https://raw.githubusercontent.com/roswitina/enoiko-installer/main/enoiko-installer.sh -o enoiko-installer.sh
less enoiko-installer.sh
sudo bash enoiko-installer.sh
```

After installation the script is available as `enoiko-installer` (menu) for updates and management.
Nach der Installation ist das Script als `enoiko-installer` (Menü) für Updates und Verwaltung verfügbar.

## Features

| | |
|---|---|
| **Install** | Release binary with SHA256 check, system user, PostgreSQL (local or external), `.env` via questions |
| **Service** | systemd, OpenRC or plain start script (`/etc/enoiko/start.sh`) |
| **Backups** | Config + database, optional data; daily schedule; copy to a NAS directory or any rclone target (S3, SFTP, WebDAV, SMB, …) |
| **Updates** | Update with backup and rollback; daily update check with notification or automatic update |
| **Notifications** | E-mail (via Enoiko's SMTP), ntfy, Telegram |
| **HTTPS** | Caddy (automatic HTTPS), nginx + Let's Encrypt, or an external proxy (Nginx Proxy Manager, Traefik, …) |
| **Office** | Collabora Online via Docker, wired up to Enoiko (WOPI) |
| **Unattended** | Answer file for Proxmox templates, Ansible, etc. |
| **Uninstall** | Asks separately about data, database, proxy, Collabora and backups |

## Commands / Befehle

```
enoiko-installer                     # menu / Menü
enoiko-installer install             # first installation
enoiko-installer update              # update Enoiko (with backup)
enoiko-installer reconfigure         # change settings
enoiko-installer backup [--with-data]
enoiko-installer restore [file]
enoiko-installer status
enoiko-installer proxy               # HTTPS reverse proxy
enoiko-installer collabora [setup|update|remove]
enoiko-installer backup-schedule     # daily backups, NAS / rclone
enoiko-installer notify [test]       # e-mail, ntfy, Telegram
enoiko-installer update-check        # daily update check / auto update
enoiko-installer self-update         # update this installer
enoiko-installer uninstall
enoiko-installer --help
```

## Unattended installation / Unbeaufsichtigte Installation

```bash
sudo bash enoiko-installer.sh example-answers > answers.env
nano answers.env
sudo bash enoiko-installer.sh install --answers answers.env
```

All values can also be passed as environment variables (`ENOIKO_PORT=8086 …`); they take precedence over the file. The answer file is parsed, never executed.
Alle Werte gehen auch als Umgebungsvariablen; sie haben Vorrang vor der Datei. Die Antwortdatei wird nur gelesen, nie ausgeführt.

## Requirements / Voraussetzungen

- Linux x86_64 or aarch64, root access
- apt, dnf/yum, apk, pacman or zypper
- For HTTPS: a domain pointing to the server, ports 80/443 reachable
- For Collabora: Docker; in Proxmox LXC enable `nesting=1` and `keyctl=1`

## Files / Dateien

| Path | Content |
|---|---|
| `/etc/enoiko/.env` | Enoiko configuration |
| `/etc/enoiko/backups/` | Backups |
| `/etc/enoiko/*.conf` | Installer settings (backup, notify, update, collabora) |
| `/opt/enoiko/<version>/` | Release files (last two versions kept) |
| `/var/lib/enoiko/` | Data |
| `/usr/local/sbin/enoiko-installer` | Installed copy of this script |

## Note on file names

Releases of this installer are versioned (`enoiko-installer-v1.2.1.sh`, …). In this repository the current version is always stored as `enoiko-installer.sh`, so the one-line install and `self-update` keep working.

## License / Lizenz

MIT – see [LICENSE](LICENSE). / MIT – siehe [LICENSE](LICENSE).

## Disclaimer / Gewährleistungsausschluss

**EN:** This software is provided "as is", without warranty of any kind. Use at your own risk. No liability is accepted for data loss, downtime or damage to systems. Make backups before use. This installer is not an official part of the Enoiko project.

**DE:** Diese Software wird ohne jede Gewährleistung bereitgestellt. Die Nutzung erfolgt auf eigene Gefahr. Es wird keinerlei Haftung für Datenverlust, Ausfälle oder Schäden an Systemen übernommen. Vor dem Einsatz Backups anlegen. Dieser Installer ist kein offizieller Bestandteil des Enoiko-Projekts.
