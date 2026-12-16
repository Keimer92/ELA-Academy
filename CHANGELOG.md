# Changelog

All notable releases of ELA Academy.

The section heading must match the version name in `pubspec.yaml`
(`version: 1.2.3+45` → section `1.2.3`); the number after `+` is the Android
`versionCode` and must increase on every release.

The `tool/release.ps1` script collects the bullet points from the section of
the version being published and puts them into `latest.json`, so the user sees
exactly this in the update dialog.

## [1.2.2] - 2026-12-15

### ✨ Añadido

- **shell** · add multi-platform build support to release_linux.sh (`8f3a369`)

### 📝 Documentación

- **certificate** · enable multi-platform generation and platform-aware (`766e7c6`)

## [1.0.1] - 2026-11-30

### Added

- Update check on startup (every 6 hours) and from Settings → System → Updates.
- Update dialog with release notes, download progress and SHA-256 verification.
- Windows: downloads the installer and runs it silently with Inno Setup.
- Android: downloads the APK and opens the system installer.

### Fixed

- User avatars now appear in the login selector.

## [1.0.0] - 2026-11-30

### Added

- Student, teacher, level and course management.
- Payments, monthly fees, fines, expenses and profits.
- Saturday attendance with printable report.
- Grades by level and certificate generation.
- WhatsApp receipts and Cloudflare D1 synchronization.
- Manual backups and table import.
