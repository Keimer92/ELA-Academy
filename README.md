<div align="center">

<img src="assets/icons/favicon.png" alt="ELA Academy" width="140" />

# ELA Academy

**Gestión escolar sin fricción, en escritorio y en el bolsillo.**

Estudiantes · Docentes · Niveles · Pagos · Asistencia · Calificaciones · Recibos

[![Flutter](https://img.shields.io/badge/Flutter-3.38-02569B?logo=flutter&logoColor=white)](https://flutter.dev/)
[![Dart](https://img.shields.io/badge/Dart-3.10-0175C2?logo=dart&logoColor=white)](https://dart.dev/)
[![Riverpod](https://img.shields.io/badge/Riverpod-2.6-4B3A8F)](https://riverpod.dev/)
[![SQLite](https://img.shields.io/badge/SQLite-local-003B57?logo=sqlite&logoColor=white)](https://sqlite.org/)
[![Cloudflare D1](https://img.shields.io/badge/Cloudflare-D1-F38020?logo=cloudflare&logoColor=white)](https://developers.cloudflare.com/d1/)
[![Android](https://img.shields.io/badge/Android-8%2B-3DDC84?logo=android&logoColor=white)](#)
[![Windows](https://img.shields.io/badge/Windows-10%2B-0078D6?logo=windows&logoColor=white)](#)

</div>

---

> **ELA Academy** (paquete `ela_academy`) es la aplicación con la que un centro
> educativo administra su año escolar: matrícula, docentes, niveles y secciones,
> pagos, asistencia, calificaciones, certificados y recibos. Corre en **Windows
> y Android**, trabaja **sin conexión** y sincroniza con **Cloudflare D1** al
> recuperar red.

## Características

| Área | Qué incluye |
|---|---|
| **Estudiantes** | Matrícula, datos de contacto, nivel/sección y estado; importación desde plantilla de Excel. |
| **Docentes** | Registro, asignación por nivel y control de acceso al sistema. |
| **Niveles** | Estructura académica del centro y organización de los grupos. |
| **Pagos** | Cobros por concepto, historial por estudiante y estado de cuenta. |
| **Asistencia** | Pase de lista por grupo y fecha, con histórico consultable. |
| **Calificaciones** | Registro de notas por periodo y materia. |
| **Recibos** | Recibo en HTML con el emblema del centro, enviado por WhatsApp. |
| **Certificados** | Plantilla PPTX → PDF/PNG clonando la diapositiva por estudiante y reemplazando marcadores. |
| **Usuarios** | Cuentas locales con roles; el acceso se guarda offline con SHA-256. |
| **Respaldos** | Copia con `VACUUM INTO` en `Documents/ELA Academy/Backups` e importación selectiva de tablas. |

### Detalles que se notan al usarla

- **Tema de sistema, claro u oscuro**, con **9 acentos** estilo macOS aplicados
  desde un solo `app_theme.dart`.
- **Sincronización bilateral** con cursores y *tombstones*: dos equipos pueden
  registrar datos sin conexión y reconciliar al volver.
- **WhatsApp desde el escritorio** con el motor nativo de Compass Go (Go +
  `whatsmeow`, empaquetado como sidecar autocontenido) que se gestiona desde la
  barra superior: QR, código de vinculación y últimos envíos.
- **Asistente de primera configuración**: conexión al worker, prueba de
  credenciales y primera sincronización guiadas.

## Stack

| Capa | Tecnología |
|---|---|
| Framework | Flutter 3.38+ · Dart 3.10+ |
| Estado | Riverpod 2.6 |
| Rutas | `go_router` 14 (ShellRoute + NavigationRail) |
| BD local | `sqlite3` nativo, sin ORM ni codegen |
| Nube | Cloudflare D1 mediante el kit de sincronización de Compass Go (instancia `ela-academy-flutter`) |
| WhatsApp | Sidecar nativo de Compass Go (`whatsapp-host.exe`, Go + `whatsmeow`) |
| Documentos | Plantilla PPTX → PDF/PNG vía PowerPoint COM (PowerShell) |
| Plataformas | Android · Windows |

## Requisitos

- [Flutter 3.38+](https://docs.flutter.dev/get-started/install) con Dart 3.10+
- Android SDK (para compilar el APK) y JDK 17–21
- Windows 10+ para la variante de escritorio y el envío por WhatsApp
- Node.js 20+ solo para el tooling de Flutter/Compass (el motor de WhatsApp ya
  no lo necesita: es un binario Go autocontenido)

## Compilar

```bash
flutter pub get

# Windows
flutter build windows

# Android
flutter build apk --release
```

> La carpeta `whatsapp_engine/` la genera Compass Go (`whatsapp-host.exe` con el
> motor nativo dentro); no se edita a mano ni se versiona.

## Estructura

```
ELA Group/
├── lib/
│   ├── app.dart                # arranque, carga de BD e inicio de sesión
│   ├── database/               # CRUD SQLite y esquemas de sincronización
│   ├── services/               # auth, D1, WhatsApp, respaldos, certificados
│   ├── router/                 # GoRouter con guardia de autenticación
│   ├── ui/
│   │   ├── pages/              # inicio, estudiantes, docentes, pagos, notas…
│   │   ├── components/         # diálogos y widgets compartidos
│   │   └── themes/             # acentos macOS y modo claro/oscuro
│   └── main.dart
├── assets/                     # iconos, emblema y plantilla de recibo
├── android/ · windows/         # proyectos por plataforma
└── test/
```

## Sincronización

Los datos se guardan primero en el SQLite del dispositivo y luego se empujan al
worker de **Cloudflare D1** del kit de sincronización de Compass Go. El motor
(`lib/services/d1_sync.dart`) resuelve cursores, borrados lógicos y relaciones
por `sync_id`, y la app reintenta sola cuando vuelve la conexión.

---

<div align="center">
<sub>Flutter para el aula, SQLite para la tranquilidad de no perder datos.</sub>
</div>
