# Changelog

Todas las versiones notables de ELA Academy. La sección coincide con el nombre
de versión de `pubspec.yaml` (`version: 1.2.3+45` → sección `1.2.3`); el número
después del `+` es el `versionCode` de Android y debe subir en cada release.

El script `tool/release.ps1` toma las viñetas de la sección de la versión que se
publica y las pone en `latest.json`, así que el usuario ve exactamente esto en
el diálogo de actualización.

## [Unreleased]

### Añadido
- Comprobación de actualizaciones al arrancar (cada 6 horas) y desde Configuración → General.
- Diálogo de actualización con notas de la versión, progreso de descarga y verificación SHA-256.
- Windows: descarga del instalador y ejecución silenciosa con Inno Setup.
- Android: descarga del APK y apertura del instalador del sistema.
- Script de publicación `tool/release.ps1` (instalador + APK + manifiesto) que
  despliega todo en Cloudflare con un solo comando.

### Corregido
- Los avatares de los usuarios aparecen en el selector de login.

## [1.0.0] - 2026-11-30

### Añadido
- Gestión de estudiantes, profesores, niveles y cursos.
- Pagos, mensualidades, multas, gastos y ganancias.
- Asistencia por sábados con reporte imprimible.
- Notas por nivel y generación de certificados.
- Recibos por WhatsApp y sincronización con Cloudflare D1.
- Respaldos manuales e importación de tablas.
