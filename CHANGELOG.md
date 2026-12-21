# Changelog

Alle wesentlichen Änderungen am Enoiko-Installer. Versionen folgen [Semantic Versioning](https://semver.org/lang/de/).
All notable changes to the Enoiko installer. Versions follow [Semantic Versioning](https://semver.org/).

## [1.2.2] – 2026-12-21

### Neu / Added
- DietPi wird erkannt; als Datenverzeichnis wird `/mnt/dietpi_userdata/enoiko` vorgeschlagen.
  DietPi is detected; `/mnt/dietpi_userdata/enoiko` is suggested as data directory.
- systemd-Dienst startet erst, wenn das Datenverzeichnis eingehängt ist (`RequiresMountsFor`) – wichtig bei externen Festplatten und NAS-Mounts.
  systemd service only starts once the data directory is mounted (`RequiresMountsFor`) – important for external drives and NAS mounts.
- Warnung bei wenig Arbeitsspeicher (< 1 GB / < 2 GB) und wenig freiem Platz im Datenverzeichnis (< 2 GB).
  Warning for low RAM (< 1 GB / < 2 GB) and low free space in the data directory (< 2 GB).
- Status zeigt „(DietPi)“ an. / Status shows "(DietPi)".

### Geändert / Changed
- Verständliche Meldung auf 32-Bit-Systemen (ARMv6/ARMv7/x86): Hinweis auf 64-Bit-Image.
  Clear message on 32-bit systems (ARMv6/ARMv7/x86): points to a 64-bit image.

## [1.2.1] – 2026-12-21

### Neu / Added
- MIT-Lizenz und Gewährleistungsausschluss im Script-Kopf, beim Start und in `--help`.
  MIT license and disclaimer in the script header, at start-up and in `--help`.
- Befehl `license` zeigt Lizenztext und Gewährleistungsausschluss.
  `license` command shows license text and disclaimer.
- Hinweis, dass der Installer kein offizieller Teil des Enoiko-Projekts ist.
  Notice that the installer is not an official part of the Enoiko project.

## [1.2.0] – 2026-12-21

Nicht als Release veröffentlicht; enthalten in 1.2.1.
Not published as a release; included in 1.2.1.

### Neu / Added
- **Automatische Backups** (`backup-schedule`): täglicher Zeitplan, optional mit Benutzerdaten, Kopie auf ein Verzeichnis (NAS) oder rclone-Ziel (S3, SFTP, WebDAV, SMB …), getrennte Aufbewahrung lokal/Ziel.
  **Automatic backups**: daily schedule, optionally with user data, copy to a directory (NAS) or rclone target, separate retention local/target.
- **Benachrichtigungen** (`notify`): E-Mail über die SMTP-Daten von Enoiko, ntfy, Telegram; Meldung bei fehlgeschlagenen Backups.
  **Notifications**: e-mail via Enoiko's SMTP, ntfy, Telegram; alert on failed backups.
- **Update-Prüfung** (`update-check`, `check-update`): täglich, Benachrichtigung einmal pro neuer Version, optional Auto-Update mit Backup und automatischem Rollback.
  **Update check**: daily, one notification per new version, optional auto update with backup and automatic rollback.
- **Reverse-Proxy mit HTTPS** (`proxy`): Caddy, nginx + Let's Encrypt oder externer Proxy; setzt Base-URL, `OXICLOUD_TRUST_PROXY_CIDR` und OIDC-Adressen; Wechsel zwischen Proxy-Typen.
  **Reverse proxy with HTTPS**: Caddy, nginx + Let's Encrypt or external proxy; sets base URL, trusted proxy CIDR and OIDC URLs; switching between proxy types.
- **Collabora Online** (`collabora setup|update|remove`) per Docker mit eigener Subdomain, automatisch an Enoiko (WOPI) angebunden.
  **Collabora Online** via Docker with its own subdomain, wired up to Enoiko (WOPI) automatically.
- **Unbeaufsichtigte Installation**: `--unattended`, `--answers datei`, `ENOIKO_*`-Variablen, Vorlage über `example-answers`. Die Antwortdatei wird nur gelesen, nie ausgeführt.
  **Unattended installation**: `--unattended`, `--answers file`, `ENOIKO_*` variables, template via `example-answers`. The answer file is parsed, never executed.
- **Ein-Zeilen-Installation** und `self-update`; das Script legt sich als `/usr/local/sbin/enoiko-installer` ab.
  **One-line install** and `self-update`; the script installs itself as `/usr/local/sbin/enoiko-installer`.
- Menü um Proxy, Collabora, Backups, Benachrichtigungen, Update-Prüfung und Installer-Update erweitert.
  Menu extended with proxy, Collabora, backups, notifications, update check and installer update.
- Schutz gegen gleichzeitige Ausführung (z. B. geplantes Backup während eines Updates).
  Protection against concurrent runs (e.g. scheduled backup during an update).

### Behoben / Fixed
- Fehler in Menü-Aktionen wurden nicht erkannt und konnten als Erfolg durchgehen (seit 1.1.0).
  Errors in menu actions were not detected and could pass as success (since 1.1.0).
- nginx startete auf Systemen ohne IPv6 nicht.
  nginx did not start on systems without IPv6.
- Wiederherstellung: Datenbank wird frisch angelegt, alle Erweiterungen aus dem Dump werden übernommen.
  Restore: database is recreated, all extensions from the dump are restored.

## [1.1.0] – 2026-12-21

### Neu / Added
- Zweisprachig: Deutsch und Englisch; Auswahl beim Start, gespeichert für spätere Aufrufe; `--lang`, `ENOIKO_LANG`, Befehl `language`.
  Bilingual: German and English; chosen at start-up, saved for later runs; `--lang`, `ENOIKO_LANG`, `language` command.
- Interaktives Menü beim Aufruf ohne Befehl.
  Interactive menu when run without a command.

## [1.0.0] – 2026-12-21

### Neu / Added
- Installation des offiziellen Enoiko-Release-Binaries von GitHub mit SHA256-Prüfung (x86_64, aarch64).
  Installation of the official Enoiko release binary from GitHub with SHA256 check (x86_64, aarch64).
- PostgreSQL lokal (inkl. Datenbank, Rolle, Erweiterungen) oder extern.
  PostgreSQL local (incl. database, role, extensions) or external.
- Abfrage der `.env`-Einstellungen bei der Erstinstallation (Server, Speicher, Datenbank, SMTP, OIDC, WOPI, ffmpeg).
  Prompts for `.env` settings on first install (server, storage, database, SMTP, OIDC, WOPI, ffmpeg).
- `/etc/enoiko` mit Konfiguration, Backups und Startscript; Dienst für systemd, OpenRC oder ohne Init-System.
  `/etc/enoiko` with configuration, backups and start script; service for systemd, OpenRC or no init system.
- Befehle `install`, `update` (mit Backup und Rollback), `reconfigure`, `backup`, `restore`, `status`, `uninstall`.
  Commands `install`, `update` (with backup and rollback), `reconfigure`, `backup`, `restore`, `status`, `uninstall`.

[1.2.2]: https://github.com/roswitina/enoiko-installer/releases/tag/v1.2.2
[1.2.1]: https://github.com/roswitina/enoiko-installer/releases/tag/v1.2.1
