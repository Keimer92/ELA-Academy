<div align="center">

<img src="assets/icons/English ELA Academy Icon.png" alt="ELA Academy" width="160" />

# ELA Academy

**Gestión escolar completa, moderna y sin conexión para escritorio y móvil.**

Estudiantes · Profesores · Niveles y Cursos · Pagos · Asistencia · Calificaciones · Recibos · Certificados · Recordatorios

[![Flutter](https://img.shields.io/badge/Flutter-3.38-02569B?logo=flutter&logoColor=white)](https://flutter.dev/)
[![Dart](https://img.shields.io/badge/Dart-3.10-0175C2?logo=dart&logoColor=white)](https://dart.dev/)
[![Riverpod](https://img.shields.io/badge/Riverpod-2.6-4B3A8F)](https://riverpod.dev/)
[![SQLite](https://img.shields.io/badge/SQLite-local-003B57?logo=sqlite&logoColor=white)](https://sqlite.org/)
[![Cloudflare D1](https://img.shields.io/badge/Cloudflare-D1-F38020?logo=cloudflare&logoColor=white)](https://developers.cloudflare.com/d1/)
[![Android](https://img.shields.io/badge/Android-8%2B-3DDC84?logo=android&logoColor=white)](#)
[![Windows](https://img.shields.io/badge/Windows-10%2B-0078D6?logo=windows&logoColor=white)](#)
[![Linux](https://img.shields.io/badge/Linux-x64-FCC624?logo=linux&logoColor=black)](#)

</div>

---

**ELA Academy** (paquete `ela_academy`) es una aplicación de administración escolar pensada para el día a día de un centro educativo. Reúne en un solo lugar la matrícula, los profesores, los niveles y cursos, el control de pagos y gastos, la asistencia, las calificaciones, los recibos, los certificados y los recordatorios de cobro por WhatsApp.

Funciona **primero en local**: todos los datos se guardan en SQLite en el dispositivo, por lo que la app sigue siendo completamente usable **sin internet**. Cuando hay conexión, sincroniza de forma bilateral con **Cloudflare D1** para mantener varios equipos (escritorio y Android) al día.

## Lo que hace

### Inicio (panel de control)

- Acciones rápidas para **registrar un pago**, **tomar asistencia** o abrir **estudiantes**.
- Buscador global de estudiantes por nombre o nivel.
- Indicadores del día: estudiantes activos, porcentaje de asistencia, recaudado vs. esperado del mes, pagos con retraso y estudiantes próximos a promover.
- Resumen de asistencia y de pagos recientes.
- Aviso de **recordatorio de pago** cuando se acerca el siguiente mes y hay estudiantes activos con mensualidades pendientes, con acceso directo a la pestaña de pendientes.
- El panel respeta los permisos de cada usuario: el personal Staff solo ve lo que le corresponde.

### Estudiantes

- Registro completo con datos personales, contacto, nivel, profesor, curso, estado y avatar.
- Estados de matrícula: **Activo**, **Graduado** y **Retirado**.
- Filtros por estado, profesor, nivel y curso, además de búsqueda rápida.
- Importación masiva desde la **plantilla de Excel** incluida en el proyecto.
- Expediente del estudiante en un modal con pestañas de **Resumen, Pagos, Asistencia, Notas e Historial**.
- Los estudiantes **Retirados** se pueden eliminar definitivamente (hard delete local y en la nube).

### Miembros y usuarios

- Modelo unificado de **Miembros**: una misma cuenta puede ser Administrador o Staff, y además tener el rol de **profesor**.
- Creación de profesores con su propia cuenta de acceso, contraseña y permisos.
- Roles **Administrador** y **Staff** con permisos configurables por página.
- Recuperación de contraseña mediante **pregunta de seguridad** (respuesta guardada con hash).
- Avatar, cambio de nombre de usuario, contraseña (sin pedir la anterior) y datos de contacto.

### Niveles y Cursos

- Niveles académicos del centro (10 niveles por defecto) y duración configurable del ciclo.
- Creación y administración de cursos por modalidad, año de inicio y año de fin.
- Matrícula de estudiantes en cursos y control de estudiantes activos por curso.
- Historial de cambios de curso y de profesor por estudiante.

### Pagos

- **Pagos**: registro de cobros por estudiante, concepto, método, fecha, meses cubiertos, descuento y multa; pago rápido y registro de varios meses de una vez.
- **Pendientes**: lista de estudiantes con meses por cobrar, detalle por mes, multa por retraso y acciones para cobrar todos los meses o registrar el pago.
- **Ganancias**: resumen separado de **Ingresos**, **Gastos**, **Resultado neto** y **Deuda pendiente**; tabla mensual agrupada por año y detalle de gastos por concepto (Pago Profesores, Pago Alquiler Local, Pago Asistentes, Pago Alquiler Muebleria y conceptos personalizados).
- Los ingresos se contabilizan por la **fecha real de pago** (criterio de caja), no por el mes facturado.
- Configuración de **precio mensual**, precios especiales, **meses sin cobro** (por ejemplo diciembre), exoneraciones y **multa semanal por retraso**.
- **Recordatorios de pago por WhatsApp** para estudiantes activos con al menos un mes ya pendiente: envío individual, envío masivo y aviso diario automático.
- Recibos con el emblema del centro, vista previa, impresión y envío por WhatsApp (texto o imagen).

### Asistencia

- Pase de lista por fecha y grupo con estados **Presente, Ausente, Justificado y Tarde**.
- Histórico consultable y reportes por rango de fechas.
- Exportación e impresión de reportes en PDF.

### Calificaciones

- Registro de notas por estudiante y nivel con edición inline en móvil.
- Cálculo de promedio y visualización por periodo.
- Generación de **certificados** a partir de una plantilla PPTX, clonando la diapositiva por estudiante y reemplazando los marcadores de datos.

### Configuración e información

- Nombre y **logo de la academia**.
- Precios, meses excluidos, multa por retraso y configuración de niveles y cursos.
- Plantilla y vista previa del recibo, textos de "Recibí Conforme", envío de recibos como imagen y adelanto de pagos.
- **Respaldos** manuales con `VACUUM INTO` en `Documents/ELA Academy/Backups`, restauración e importación selectiva de tablas desde un `.db`.
- Impresora de recibos, límite diario y ventana horaria de envíos por WhatsApp.
- Tema **sistema, claro u oscuro** y **15 acentos** de color.
- Página de **Información** con versión instalada, actualizaciones, ayuda y estado de la licencia.
- **Actualizaciones** integradas desde el manifiesto de releases.

### Experiencia de uso

- Interfaz adaptable: barra lateral con navegación y efectos visuales en escritorio; navegación inferior y vistas compactas en móvil.
- Modales consistentes, animaciones suaves y retroalimentación visual (snacks, diálogos de confirmación, estados vacíos).
- Arranque maximizado en escritorio.
- Atajos y buscadores en todas las pantallas principales.

## Sincronización y nube

- **Local-first**: SQLite es la fuente de verdad en cada dispositivo.
- **Cloudflare D1** como backend de sincronización, mediante el kit de sincronización de Compass Go (instancia `ela-academy-flutter`).
- Sincronización **bilateral** con cursores de push/pull, ventana de solapamiento y reconciliación por `sync_id`.
- **Tombstones** (`sync_deletions`) para propagar eliminaciones físicas (hard delete) a la nube y a los demás dispositivos; aplica a estudiantes, pagos, gastos, notas, asistencias, exoneraciones, cursos, niveles y usuarios.
- Sincronización automática por eventos (cambios locales, avisos del WebSocket, reconexión o botón manual), con indicador de estado en la barra superior.
- Resolución de relaciones por `sync_id` y columnas calculadas para estudiantes, profesores y cursos.

## WhatsApp

- Envío de **recibos** y **recordatorios de pago** desde la app.
- En escritorio (Windows/Linux) se usa el motor nativo de Compass Go (Go + `whatsmeow`, sidecar autocontenido), gestionado desde el botón de WhatsApp de la barra superior: QR, código de vinculación, inicio/cierre de sesión y últimos envíos.
- En Android se abre WhatsApp con el mensaje preparado o se comparte la imagen del recibo.
- Cola de envíos con límite diario, ventana horaria y control de reintentos.

## Stack tecnológico

| Capa | Tecnología |
|---|---|
| Framework | Flutter 3.38+ · Dart 3.10+ |
| Estado | Riverpod 2.6 |
| Rutas | `go_router` 14 (`StatefulShellRoute` + barra lateral / navegación inferior) |
| Base de datos local | `sqlite3` nativo, sin ORM ni codegen |
| Nube | Cloudflare D1 mediante el kit de sincronización de Compass Go |
| WhatsApp | Sidecar nativo de Compass Go (`whatsapp-host`, Go + `whatsmeow`) y WhatsApp móvil |
| Documentos | Plantilla PPTX → PDF/PNG con PowerPoint COM (Windows), LibreOffice (Linux/macOS) o WPS Office (Android) |
| Excel | `excel` para importar estudiantes desde plantilla |
| PDF e impresión | `pdf`, `printing` |
| Plataformas | Android · Windows · Linux |

## Requisitos

- [Flutter 3.38+](https://docs.flutter.dev/get-started/install) con Dart 3.10+
- Android SDK (para el APK) y JDK 17–21
- Windows 10+ para la variante de escritorio y el envío por WhatsApp con motor nativo
- Linux con GTK 3 para compilar la variante de escritorio
- Node.js 20+ solo para el tooling de Flutter/Compass (el motor de WhatsApp es un binario Go autocontenido)

## Compilar y ejecutar

```bash
flutter pub get

# Desarrollo
flutter run -d linux      # o -d windows / -d android

# Releases
flutter build windows
flutter build linux
flutter build apk --release
```

Para regenerar los iconos de Android y Windows después de cambiar la imagen de la app:

```bash
flutter pub run flutter_launcher_icons
```

> La carpeta `whatsapp_engine/` la genera Compass Go con el motor nativo empaquetado; no se edita a mano ni se versiona.

## Estructura del proyecto

```
ELA Academy/
├── lib/
│   ├── app.dart                # arranque, carga de BD e inicio de sesión
│   ├── database/               # CRUD SQLite, esquemas y migraciones
│   ├── services/               # auth, sync D1, WhatsApp, respaldos, certificados, recordatorios, actualizaciones
│   ├── router/                 # GoRouter con guardia de autenticación y shell de navegación
│   ├── ui/
│   │   ├── pages/              # inicio, estudiantes, miembros, niveles y cursos, pagos, asistencia, notas, configuración, información
│   │   ├── components/         # diálogos, recibos, avatares, iconos de marca, visor de sync
│   │   ├── design/             # tokens de diseño y navegación
│   │   └── themes/             # acentos y modo claro/oscuro
│   └── main.dart
├── assets/
│   ├── icons/                  # icono de la app
│   ├── avatars/                # avatares seleccionables
│   ├── brand/                  # iconos SVG de Cloudflare y WhatsApp
│   ├── flags/                  # banderas para el selector de teléfono
│   ├── fonts/                  # Playfair Display
│   └── receipt/                # plantilla y emblema del recibo
├── android/ · windows/ · linux/ # proyectos por plataforma
├── test/
├── USUARIOS.md                 # usuarios actuales del inicio de sesión
└── README.md
```

## Datos y respaldos

- Base de datos local: `ela_academy.db` dentro de la carpeta de datos de la app (`%LOCALAPPDATA%\ELA Academy` en Windows, `~/.local/share/ELA Academy` en Linux, almacenamiento de la app en Android).
- Respaldos manuales: `Documents/ELA Academy/Backups`.
- La app migra automáticamente bases antiguas y renombra la base heredada si es necesario.

## Documentación adicional

- [AGENTS.md](AGENTS.md) — contexto técnico y convenciones del proyecto.
- [USUARIOS.md](USUARIOS.md) — usuarios actuales del inicio de sesión.

---

<div align="center">
<sub>Flutter para el aula, SQLite para la tranquilidad de no perder datos.</sub>
</div>
