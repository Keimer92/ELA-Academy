# Changelog

All notable releases of ELA Academy.

The section heading must match the version name in `pubspec.yaml`
(`version: 1.2.3` → section `1.2.3`). The version and tags are always
`X.Y.Z` (`vX.Y.Z`); the Android `versionCode`/build number is derived at
build time (Compass Go and the CI workflow use `major*10000+minor*100+patch`).

The release tooling collects the bullet points from the section of
the version being published and puts them into `latest.json`, so the user sees
exactly this in the update dialog.

## [1.5.12] - 2026-12-29

### ✨ Added
- Show a limited-access badge for staff users in the members area.

### 🐛 Fixed
- Show the switch-account password field by default in the router.
- Postpone the startup update prompt for the current app session.

### 📦 Build
- Add the build number to the app version in pubspec.

### 💅 Style
- Add a glow effect to the shell user pill in the router.

## [1.5.11] - 2026-12-29

### ✨ Added
- Download Android updates in the background with notifications

### ♻️ Changed
- Replace boxed icons with direct AppIcon widgets

### 📦 Build
- Exclude non-arm64 JNI libraries for arm64-only Android builds

### 🤖 CI
- Use Java 21 for Android release builds to satisfy AGP 9.3 lint requirements

### 🔧 Maintenance
- Replace branding icons and avatar assets and harden Android build configuration
- Add Kotlin compiler session marker and remove tracked session file
- Update 48 repository files including router and UI components
- Update app router and D1 sync service
- Add build number to the app version in pubspec

## [1.5.10] - 2026-12-29

### ✨ Added
- Download Android updates in the background with notifications

### ♻️ Changed
- Replace boxed icons with direct AppIcon widgets

### 📦 Build
- Exclude non-arm64 JNI libraries for arm64-only Android builds

### 🤖 CI
- Use Java 21 for Android release builds to satisfy AGP 9.3 lint requirements

### 🔧 Maintenance
- Replace branding icons and avatar assets and harden Android build configuration
- Add Kotlin compiler session marker and remove tracked session file
- Update 48 repository files including router and UI components
- Update app router and D1 sync service
- Add build number to the app version in pubspec

## [1.5.9] - 2026-12-28

### ✨ Added
- Add in-app selfie camera and grouped avatar picker

### 🐛 Fixed
- Retry Linux release builds on failure in CI

### 🔧 Maintenance
- Refresh generated project files
- Add build number to the app version in pubspec

## [1.5.8] - 2026-12-28

### ✨ Added
- Add in-app selfie camera and grouped avatar picker

### 🐛 Fixed
- Retry Linux release builds on failure in CI

### 🔧 Maintenance
- Refresh generated project files
- Add build number to the app version in pubspec

## [1.5.7] - 2026-12-26

### 🐛 Fixed
- Guard sync state updates after the notifier has been disposed

### 📦 Build
- Add a build number to the app version in pubspec

## [1.5.6] - 2026-12-26

### ✨ Added
- Show the current user in the navigation rail and drawer footer

### 🔧 Maintenance
- Update `pubspec.yaml`

## [1.5.5] - 2026-12-26

### 🐛 Fixed
- Handle the Android APK install permission flow in the updater
- Resolve the release keystore path for CI signing

### 📝 Documentation
- Document Android release signing and updater rules

### 📦 Build
- Add release signing config and Android build number

## [1.5.4] - 2026-12-26

### ✨ Added
- Add Sentry crash and error reporting service
- Show password change confirmation dialog
- Add selectable sidebar active styles with sliding indicator
- Add configurable sidebar background effects

### 🐛 Fixed
- Avoid zone mismatch when initializing Sentry
- Replace sentry_flutter with pure Dart Sentry SDK
- Open AppDropdownField menu from anywhere on the field

### ♻️ Changed
- Rename Personas wording to Miembros

### ✅ Tests
- Add startup integration test and Windows tests in CI

### 🤖 CI
- Preserve pubspec version in manual CI trigger

### 🔧 Maintenance
- Update repository documentation, database, and launcher icon assets
- Update database sync schemas, D1 sync service, and WhatsApp engine logger
- Update app router, app version, update dialog, update service, and Android main activity
- Update info, students, home, and payments pages
- Update payment reminder service, database provider, and WhatsApp provider
- Update pubspec.yaml

## [1.5.3] - 2026-12-24

### ♻️ Changed
- Source app updates from the GitHub releases API

### 📦 Build
- Add build number suffix to the app version in `pubspec`

### 🔧 Maintenance
- Update the `compass-release.yml` GitHub workflow

## [1.5.2] - 2026-12-24

### ✨ Added
- Start the application window maximized on Linux

### 🐛 Fixed
- Align earnings tiles and expand the earnings table width
- Attribute earnings to the payment date year and month
- Bucket monthly income by payment registration date
- Rename the pending tab label to Retrasados

### 📝 Documentation
- Align teacher terminology in docs and import
- Point Compass Go paths to /mnt/coding

### 📦 Build
- Generate update manifest and point releases to GitHub

### 🤖 CI
- Build Linux deb/rpm packages and Windows installer

### 🔧 Maintenance
- Update 19 repository files including release workflow, update service, and info page
- Update 10 library files including database, router, auth service, and WhatsApp provider
- Update payments page implementation
- Add .directory folder icon metadata

## [1.5.1] - 2026-12-24

### ✨ Added
- Start the application window maximized on Linux

### 🐛 Fixed
- Align earnings tiles and expand the earnings table width
- Attribute earnings to the payment date year and month
- Bucket monthly income by payment registration date
- Rename the pending tab label to Retrasados

### 📝 Documentation
- Align teacher terminology in docs and import
- Point Compass Go paths to /mnt/coding

### 📦 Build
- Generate update manifest and point releases to GitHub

### 🤖 CI
- Build Linux deb/rpm packages and Windows installer

### 🔧 Maintenance
- Update 19 repository files including release workflow, update service, and info page
- Update 10 library files including database, router, auth service, and WhatsApp provider
- Update payments page implementation
- Add .directory folder icon metadata

## [1.5.0] - 2026-12-22

### ✨ Added
- Add receipt history storage and reset router on app switch

### 🐛 Fixed
- Render receipt branding and profile emojis consistently
- Darken light palette and tint surfaces with accent color

### 🔧 Maintenance
- Ignore local secrets and credential files
- Refresh app launcher icon with white background

## [1.4.0] - 2026-12-21

### ✨ Added
- Added custom receipt logo support and simplified settings navigation.
- Compacted home quick actions and attendance chips on mobile.
- Added payment exemption removal and detailed sync history.

### 🐛 Fixed
- Applied release signing configuration to Android release builds.

### ♻️ Changed
- Compacted mobile toolbars into single-row layouts.
- Added `AppDropdownField` for horizontal mobile filter rows.

## [1.3.0] - 2026-12-20

### ✨ Added
- Show the connected WhatsApp profile in the topbar button
- Send image receipts and enable Android WhatsApp handoff, with auto-send and notifications after payment creation
- Persist the billing year and skip non-billable year-end entries
- Add a student search dashboard and profile dialog to the home page

### 🐛 Fixed
- Show course modality in course names and fit dropdown labels
- Show only Saturdays in the attendance date picker
- Share Android receipt images while keeping sync deletions
- Make student form dropdowns fill the available width
- Keep the teacher selectable when changing course
- Refresh session state when user data changes
- Skip stale SQLite SHM files during database migration

### ♻️ Changed
- Standardize dialogs on modern modal cards

## [1.2.5] - 2026-12-16

### 🔧 Maintenance
- Update AGENTS.md
- Update `lib/database/database.dart`
- Update repository files: `Contraseñas Teachers.txt`, `Plantilla/Planillas Alder 2026.xlsx`, and the `Plantillas/` directory

## [1.2.4] - 2026-12-16

### 🐛 Corregido
- Coordinado el flujo de cierre de sesión de WhatsApp con el motor y el reintento de autenticación

## [1.2.3] - 2026-12-15

### ✨ Añadido
- Soporte de compilación multi-plataforma en release_linux.sh
- Etiqueta de versión en el shell de la app y pie del drawer actualizado
- Integración con WPS Office para exportación de certificados en Android
- Selección de estudiante válida a través de cambios de filtro en pagos
- Captura de selfie con cámara para avatares
- Diálogo de pago rápido al tocar un mes en pagos
- Filtro de fecha de inscripción y límites de año de cobro en pagos
- Filtro de exclusión de meses para selección de pagos
- Alternativa ilimitada de prepago y manejo de recibos como imagen
- Configuración de overrides de precio y meses excluidos de cobro
- Filtro de profesor por defecto para profesores admin
- Mapas de desglose de sync por tabla de servicio
- Eliminación de seed admin automático y flujo de prompt de admin inicial
- Almacenamiento de flag welcome_seen en la base de datos con manejo de admin default

### 🐛 Corregido
- Filtro de profesor en asistencia y comprobación de valor seguro

### ♻️ Cambiado
- Migración del diálogo de edición de usuario a patrón de card moderna
- Cambio a marcas de tiempo UTC con migration para sync
- Modernización del header del historial de sincronización
- Reescritor del selector de tema con UI de card moderna
- Rediseño del picker de avatares y eliminación de filtro de modalidad
- Sustitución de showMenu por showGeneralDialog para animaciones
- Reescritura del formulario de pagos con soporte de descuentos y modo oscuro
- Simplificación de la edición de calificaciones al quitar botones +/-
- Habilitación de la edición inline de calificaciones con TextField
- Uso de la clave de nombre de usuario primero para almacenamiento de avatares
- Parámetro opcional de nombre de usuario en updateTeacher
- Migración de imports de flutter/material a material_ui
- Eliminación del archivo .salive del compilador Dart
- Eliminación de la configuración del plugin Kotlin
- Visualización de nombres de usuario para nombres de display
- Uso de avatarKey para display de avatares y addition de loginName a AuthUser
- Remoción de _enginePath y simplificación de init de host path
- Eliminación del botón de resync y animación de la WhatsApp top bar

### 📦 Compilación
- Habilitación de Kotlin integrado y nuevo DSL para AGP 9
- Eliminación del artifact de compilación salive generado
- Actualización de versiones del Android Gradle plugin y plugin Kotlin

### 🔧 Mantenimiento
- Actualización de flags builtInKotlin y newDsl desde Flutter migrator, artefacto kotlin-compiler y exclusión del gitignore
- Actualización del lock file de dependencias
- Commits automáticos de 2026-12-08 23:03 y 2026-12-08 23:01

### 📝 Documentación
- Habilitación de generación multi-plataforma y aware de plataforma para certificados
- Traducción de CHANGELOG.md a inglés
- Reflexión del motor nativo de Compass (sidecar sin Node) en WhatsApp

### 💅 Estilo
- Actualización del tamaño de fuente y color del template de recibos
- Actualización del fondo del icono de la app a color oscuro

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
