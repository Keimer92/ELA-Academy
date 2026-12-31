# ELA Academy — Project Context

## Stack
- **Framework:** Flutter 3.38+ (Dart 3.10+)
- **State management:** Riverpod (flutter_riverpod 2.6, riverpod 2.6)
- **Routing:** go_router 14.8 (ShellRoute + NavigationRail)
- **Local DB:** raw sqlite3 (`sqlite3` + `sqlite3_flutter_libs`, no codegen)
- **Remote DB:** Cloudflare D1 via shared kit (now inside Compass at `D:\Mis Proyectos\Go + Wails v3\Compass Go UX\kit-d1`), instance `ela-academy-flutter`
- **Auth:** Local SHA-256 (offline only)
- **WhatsApp:** sidecar nativo de Compass Go (`whatsapp-host.exe`, Go + `whatsmeow`, sin Node) via `dart:io` Process
- **Platforms:** Android + Windows (WhatsApp: Windows only)

## Architecture
- `lib/database/database.dart` — All CRUD (~55 functions, ~1964 lines) + `dataChangeCallbacks` list for triggering sync
- `lib/database/sync_schemas.dart` — Postgres-compatible DDL for all 12 sync tables (legacy, unused by D1)
- `lib/services/` — Auth, Activation, D1 client/engine, WhatsApp service, Sync provider
- `lib/services/sync_provider.dart` — `SyncStateNotifier` (StateNotifier), debounced auto-sync, full sync logic
- `lib/ui/pages/` — 10 screens (home, students, teachers, levels_courses, payments, attendance, grades, users, settings, info). La pantalla **Niveles y Cursos** (`levels_courses_page.dart`, ruta `/levels`, pageKey `levels`) une ambas gestiones: los niveles se muestran en solo lectura (son los 10 niveles por defecto de los que salen los cursos) y los cursos se crean, editan, activan, cierran y matriculan ahí. WhatsApp ya no tiene página: se gestiona desde `lib/ui/components/whatsapp_topbar_button.dart` (dropdown en el topbar: QR, código de vinculación, iniciar/cerrar, últimos pagos). El toggle de auto-enviar de recibos (`lib/ui/components/receipt_toggle_button.dart`) vive dentro del header de ese dropdown, no en la barra superior (solo Windows).
- `lib/ui/components/` — Shared widgets (ConfirmDialog)
- `lib/ui/themes/` — 9 acentos macOS + theme provider (modo sistema/claro/oscuro)
- `lib/router/` — GoRouter config with auth redirect guard
- `whatsapp_engine/` — carpeta **generada** por Compass Go (no versionada): `whatsapp-host` / `whatsapp-host.exe` (sidecar con el motor nativo dentro). No editar a mano.
- `whatsapp_engine_src/` — fuentes Go del sidecar (`Kit-Whatsapp/go/whatsapp` de Compass Go) versionadas para que el workflow de GitHub Actions compile `whatsapp_engine/whatsapp-host` antes de `flutter build`. Al cambiar el kit, recopiar esta carpeta.

## Conventions
- No comments in code unless necessary
- Spanish UI labels
- **Imports sin deprecaciones:** usar `package:material_ui/material_ui.dart` (y `cupertino_ui` si hace falta) en lugar de `package:flutter/material.dart`; no introducir APIs deprecadas de Flutter. `flutter analyze --no-pub` debe quedar en «No issues found!». **Nunca ejecutar `dart format` sobre archivos completos** (genera diffs masivos en archivos grandes); formatear solo el bloque editado a mano.
- **Notas en Android: edición inline.** En `grades_page.dart`, la nota se captura dentro del mismo input de la fila (sin abrir modal), solo con teclado; no hay botones `+`/`-`.
- **Fechas y horas: `27/Nov/2026` y `8:35 A.M` en toda la UI.** Usar siempre los helpers de `lib/utils/date_format.dart` (`formatDate`, `formatTime`, `formatDateTime`) — en pantallas, modales, tablas, PDFs, recibos y mensajes de WhatsApp. El ISO `yyyy-MM-dd` (y `yyyy-MM`) queda reservado para la base de datos, el sync y los `TextEditingController` internos; se formatea solo al mostrarlo. No usar `DateFormat`/`intl` ni construir fechas a mano con `substring`
- CRUD pages: ConsumerStatefulWidget, DataTable inside Card (full width, no horizontal scroll), AlertDialog forms
- **Toolbar de Pagos en Android:** fila 1 = pestañas (Pagos/Pendientes/Ganancias) + selector de año compacto + botón de búsqueda; fila 2 = dropdown de Profesor + badge de estudiantes + botón «Exonerar meses» (píldora con degradado del acento e icono `auto_awesome_rounded`); fila 3 = los 4 chips de estadísticas (Total pagos, Multas cobradas, Total general, Deuda pendiente) en una sola fila con `_compactStatBadge`. En el modo **Ganancias** en móvil los 6 chips (los 4 anteriores + Gastos + Ganancia neta) también van en una sola fila con `_miniStatBadge` (icono arriba, valor y etiqueta con `FittedBox.scaleDown` para no truncar; tooltip con el dato completo).
- **Home en móvil:** los botones de acciones rápidas (Registrar pago, Tomar asistencia, Estudiantes) van en una sola fila con `Expanded` y texto con `FittedBox.scaleDown`, y los 4 chips del panel de Asistencia (Presentes, Ausentes, Justificados, Sin registrar) también en una sola fila (variante compacta de `_chip`, etiqueta escalada).
- **Barras móviles compactas (una fila):** Asistencia → chips de conteo (contador, P/A/J) + botón Guardar en la misma fila, y en modo Reporte año + mes + Exportar PDF/Imprimir en una fila; Notas → Guardar y Certificados lado a lado; Estudiantes → selector de estado (`_statusPopover(compact: true)`), Nuevo, Plantilla (icono), Importar (icono), ayuda y búsqueda en una sola fila; Miembros → campo de búsqueda + botón Nuevo miembro en la misma fila (en móvil el botón sale del `AppPageHeader`); Niveles y Cursos → en móvil Modalidad (flex 2) + Inicio + Fin en una fila.
- **Android: páginas edge-to-edge.** En móvil (`width < 600`) la página ocupa toda la pantalla: sin `Card` contenedor, sin padding lateral (máx. 12 px solo en barras de filtros/toolbar) y sin márgenes. Las filas van planas sobre el fondo del `Scaffold` con `Border(bottom: BorderSide(color: dividerColor))`, como `grades_page.dart` (`_buildMobileGradeList`). El `Card` con esquinas redondeadas y el padding de 24 px son solo para escritorio. Aplica a todas las páginas y a todas sus vistas (p. ej. en Pagos: lista, detalle, Ganancias y Pendientes)
- **Buscador en móvil: `SearchOverlayButton`** (`lib/ui/components/search_overlay_button.dart`). No se usa un `TextField` inline en móvil: es una lupa de 40×40 que se coloca dentro de una fila/Wrap que ya existe y al pulsarla abre una barra superpuesta (OverlayEntry) con el campo enfocado. El `TextField` ancho se mantiene solo en escritorio
- **Teléfonos con código de país.** En los modales de estudiante y de profesor el teléfono se captura con `CountryPhoneField` (`lib/ui/components/country_phone_field.dart`): selector de país con bandera (`assets/flags/*.svg` vía `SvgPicture`) + código de marcado, **Nicaragua (`+505`) por defecto**. El valor se guarda normalizado como `+<código><número>` (`composePhone`), que es exactamente lo que WhatsApp necesita para enviar recibos; al editar se separa con `countryFromPhone`/`phoneLocalPart`. La lista de países es `kCountries` en ese archivo (agregar uno = una entrada + el SVG en `assets/flags/`)
- **Avatar obligatorio al crear/editar profesor.** `_showFormDialog` de `teachers_page.dart` valida `selectedAvatar` aparte del `Form` (`avatarError`) y `showAvatarPicker(..., allowClear: false)` para que no se pueda quitar
- **Usuario del profesor = el nombre literal.** El modal de Nuevo Profesor tiene un campo **Usuario** que se autocompleta con el nombre y se puede editar; `createTeacherWithUser(username:)` lo guarda tal cual (solo `uniqueUsername` agrega sufijo si ya existe entre usuarios vivos — ignora los `deleted_at`). El modal de credenciales muestra ese mismo valor. `login()` y el selector de usuarios del topbar buscan por `users.username`, nunca por el nombre visible.
- **Nuevo Profesor crea la cuenta con rol elegible.** El modal incluye el selector "Tipo de cuenta" (`Staff` por defecto / `Administrador`) que viaja como `role` a `createTeacherWithUser()`. Los roles válidos son solo `Administrador` y `Staff` (CHECK en el esquema). **La contraseña inicial es obligatoria** (mínimo 6 caracteres, campo `obscureText` con toggle): el botón Guardar no pasa la validación si está vacía. La cuenta nueva arranca con `permissions = ["students"]` (páginas base del Staff), nunca con pagos/usuarios/ajustes.
- **Profesores en modo autoservicio para Staff.** `hasPageAccess()` de `auth_service.dart` trata `teachers` como página base, así que todo Staff entra; dentro, `TeachersPage._staffMode` (`role != 'Administrador'`) filtra `_filtered` a su propio registro (por `teacherId`, o por nombre si no hay vínculo), oculta "Nuevo Profesor", el botón Cursos, el buscador y las acciones de restablecer contraseña/cursos, y abre `_showFormDialog(restricted: true)`: solo avatar, correo, teléfono y dirección. **El nombre queda de solo lectura** porque `updateTeacher` regenera el `username` al renombrar y el profesor perdería el acceso; el nivel y la modalidad tampoco se editan (cambian el nivel de todos sus estudiantes). En Usuarios, `teachers` va en `_alwaysEnabledPages`.
- **Profesor con rol Administrador: filtro propio por defecto, acceso total siempre.** Al abrir o volver a una página, los dropdowns/filtros (Pagos, Asistencia, Notas, Estudiantes, etc.) se inicializan en su propio profesor usando `resolveOwnTeacherId(user, teachers)` (igual que Staff), pero conserva acceso completo: puede elegir otro profesor o «Todos» en cualquier momento.
- **Modal de edición de usuario/profesor con campo Usuario.** El formulario de edición de persona incluye el input de nombre de usuario (login) también para profesores. Al actualizar un usuario **no se debe perder el avatar** (mantener la clave `avatar_<username>` / mover la imagen si cambia el username en lugar de dejarla vacía o poner el avatar genérico).
- **El panel de control respeta permisos.** `home_page.dart` consulta `payment`/`payment_exemption` solo si `user.hasPageAccess('payments')`; para Staff se ocultan KPIs/paneles de cobro, retrasos y últimos pagos (queda el buscador de sus estudiantes, Asistencia, cobros del mes en modo informativo sin enlace y Próximos a promover). El buscador de estudiantes filtra por `teacher_id` para Staff y abre el expediente con `showStudentProfileDialog` (`student_profile_dialog.dart`). La tarjeta de estudiantes activos no es sensible y se muestra siempre.
- **Inicio (panel de control) renovado.** `home_page.dart` muestra: acciones rápidas (Registrar pago, Tomar asistencia, Estudiantes según permisos), buscador global de estudiantes (nombre o nivel, debounce por secuencia `_searchSeq`, máx. 20 resultados, primeros 8 visibles), fila de KPIs (`_KpiCard`: estudiantes activos, % asistencia del último sábado, recaudado vs. esperado del mes, con retraso, por promover), paneles existentes de Asistencia y Retrasos, `_MonthBillingPanel` (recaudado/esperado del mes con barra de progreso y conteo de pagos usando `monthly_price` + overrides y excluyendo meses no cobrables/inscripciones futuras), `_PromotePanel` (estudiantes cuyo tiempo desde `level_started_at` o `enrollment_date` supera `getLevelCycleMonths()`; abre `/levels` si `hasPageAccess('levels')`) y `_RecentPaymentsPanel` (últimos 5 pagos `completed` con monto neto `amount - discount + fine`). El expediente del estudiante (`student_profile_dialog.dart`, modal moderno en todas las plataformas) tiene pestañas Resumen / Pagos / Asistencia / Notas / Historial con selector de año y estados por mes (Pagado/Pendiente/Exento/No cobrable/Futuro/—).
- **Formulario de estudiante: profesor no desaparece al elegir curso.** En `students_page.dart` el dropdown de Profesor usa `teachersIn(curso)`, que ofrece los profesores con estudiantes en ese curso, **los profesores sin ningún estudiante activo (`studentCount == 0`)**, el propio profesor de la cuenta (admin-profesor o Staff) y, si el curso no tiene estudiantes, el catálogo completo. Además hay un toggle «Mostrar todos los profesores» (`showAllTeachers`) para asignar cualquier profesor aunque tenga estudiantes en otros cursos; al desactivarlo se limpia el profesor si ya no está permitido. Al editar un estudiante cuyo profesor quedaría fuera de la lista, el toggle se activa solo.
- **Recuperación de contraseña por pregunta de seguridad.** Cada usuario puede tener una pregunta (`kSecurityQuestions` en `database.dart`, 6 opciones) y su respuesta se guarda **hasheada** en el setting `security_answers` (`{"<userId>": {"q": ..., "h": sha256}}`). La respuesta se normaliza antes de hashear (`normalizeSecurityAnswer`: minúsculas, sin tildes/ñ, sin signos, espacios colapsados), así "San José" y "san jose" coinciden. Se configura en el modal de edición de Usuarios (sección "Pregunta de seguridad"); en el login, "¿Olvidaste tu contraseña?" pide respuesta + nueva contraseña y llama `verifySecurityAnswer` + `updateAppUserPassword`. Sin pregunta configurada no hay recuperación desde el login (mensaje explicativo). Helpers: `getSecurityQuestion`, `setSecurityAnswer`, `clearSecurityAnswer`, `verifySecurityAnswer`.
- Auth: `authStateProvider` (StateProvider<AuthUser?>) via Riverpod
- Router: `appRouterProvider` (Provider<GoRouter>) with `_RouterNotifier` + `refreshListenable`
- DB: synchronous-style `getDb()` (returns a wrapper around sqlite3.Database), no async ORM
- Passwords: SHA-256 via `sha256Hex()` from database.dart
- Look macOS centralizado en `app_theme.dart`: fondos neutros (el acento tiñe controles, no el background), tipografía del sistema (Segoe UI), todos los component themes definidos ahí — no estilos inline por página
- Temas: modo `system|light|dark` (setting `theme_mode`, default `system`) + acento (setting `theme`, 15 ids sin sufijo: blue, purple, pink, red, orange, yellow, green, teal, indigo, cyan, fuchsia, brown, lime, graphite, slate). `AppTheme.fromId()` y `parseThemeMode()` normalizan valores legacy sin escribir en DB. Selector solo en `_showThemePicker()` de `app_router.dart` (botón de paleta del topbar); ya no hay fila de Apariencia en Configuración. **Contraste y color en claro:** los acentos `light` son versiones más oscuras (≥4.5:1 sobre blanco/fondo); `onPrimary`/`onTertiary` se eligen por contraste real (`_onColor`), no por luminancia fija. Las superficies `surfaceContainer*`, `primaryContainer`, `secondaryContainer`, `tertiaryContainer`, `subtle` y el fondo llevan un tinte suave del acento (`tint()`), y `chipTheme`/`segmentedButtonTheme` usan `selectedColor` tintado del acento con label legible; `AppColors.light` (success/info/danger/neutral) también está oscurecido para cumplir contraste sobre sus superficies. No volver a poner superficies blancas/grises planas en claro ni colores de texto primario claros sobre blanco.
- **Login estilo macOS:** `login_page.dart` usa fondo con degradado + dos `_Glow` del acento (`_LoginBackdrop`) y, desde 980 px de ancho, layout partido: `_BrandPanel` (gradiente del acento) + tarjeta blanca de radio 26 con los campos. En el panel de marca el nombre del colegio va arriba y **el logo va debajo, grande y centrado, ocupando el espacio libre** (`LayoutBuilder` → `min(ancho*0.78, alto*0.94)`, clamp 90–300) **sin tile: `_Logo(bare: true)` lo recorta en círculo con `ClipOval`** (el PNG no tiene alpha, así que el recorte elimina las esquinas blancas). Los inputs se envuelven en `_glowField()`: halo del acento fuerte en el campo enfocado y tenue en el otro (`_focused` se sincroniza con `_userFocus`/`_passwordFocus`). Por debajo de 980 px la tarjeta va sola con un encabezado compacto. Los inputs usan `_loginInputTheme()` (relleno gris, radio 12, foco del acento) en vez del `InputDecorationTheme` global. **Animaciones:** `_intro` (760 ms) para la entrada —panel con fade+slide horizontal, tarjeta con fade+slide+scale—, `_ambient` (7 s, `repeat(reverse)`) que hace flotar el logo y pulsa los resplandores, `_shake` (420 ms) que sacude la tarjeta cuando falla el login, y `_fieldFade/_fieldSlide` para la entrada escalonada de los campos (`_stagger(i, child)`)
- Identidad de la app: nombre UX **ELA Academy**; técnico `ela_academy` (paquete Dart, `BINARY_NAME`, namespace/Android id `com.keimerlabs.ela_academy`), clase raíz `ElaAcademyApp`. El folder del repo sigue llamándose `ELA Group` y eso no afecta al build. NO renombrar las claves de datos: los settings `d1_worker_url`/`d1_school_key`/`d1_device_id` (se migran tal cual a `d1_config`), las claves de auth ni los `sync_id` — cambiarlas rompería la sincronización y el login de instalaciones existentes
- **El archivo de la base de datos sigue el nombre de la app: `<kAppSlug>.db`** (`kAppSlug = 'ela_academy'` → `ela_academy.db`, y la carpeta es `kAppName`). Regla: si se renombra la app, se cambian `kAppName`/`kAppSlug` en `database.dart` y la base se migra sola — nunca dejar un nombre histórico tipo `school_tracker.db` en el código. Los nombres viejos viven solo en `_legacyDbFiles` (hoy `['school_tracker.db']`) y `_migrateLegacyDb()` los mueve con su `-wal`/`-shm`.
- **Ubicación de la base de datos:** `appDataDirectory()` en `database.dart` usa la carpeta con el nombre de la app (`ELA Academy`): en Windows `%LOCALAPPDATA%\ELA Academy\ela_academy.db`, en macOS `~/Library/Application Support/ELA Academy/ela_academy.db` y en Linux `$XDG_DATA_HOME/ELA Academy/ela_academy.db` (o `~/.local/share/ELA Academy`); en Android/iOS, el soporte sandbox de la app. La carpeta antigua `com.keimerlabs.ela_academy` se migra sola a `ELA Academy` al arrancar. **Ya no se usa Documentos** (carpeta expuesta a sincronización/backup del sistema). Los **respaldos manuales sí siguen en `Documents/ELA Academy/Backups`** por decisión del usuario.

## Key Files
| File | Purpose |
|------|---------|
| `lib/app.dart` | Entry point, loads DB + auth init |
| `lib/database/database.dart` | All SQL CRUD operations (~55 functions, ~1964 lines) |
| `lib/database/sync_schemas.dart` | Postgres-compatible DDL for all 12 sync tables |
| `lib/services/auth_service.dart` | login, checkAuth, logout, initAuth |
| `lib/services/auth_provider.dart` | authStateProvider, authInitProvider |
| `lib/ui/components/absences_report_dialog.dart` | Reporte de inasistencias por estudiante: períodos (mes, 30 días, año, todo), conteo de ausencias/justificadas/tardanzas, tasa de asistencia y marca «En riesgo» desde `kAbsenceRiskThreshold` (3) ausencias; abre el expediente al tocar. Se abre desde Asistencia («Inasistencias») o desde `/attendance?view=absences`; el panel de Inicio muestra estudiantes en riesgo del mes. `getStudentAbsenceStats()` en `database.dart` hace el agregado |
| `lib/services/analytics.dart` | PostHog: `Analytics.init()` no bloqueante con token público embebido (override con `POSTHOG_PROJECT_TOKEN`/`POSTHOG_HOST` vía `.env` o `--dart-define`), `setUser(AuthUser?)` con `sync_id` + cola de identidad, `captureAfterIdentify`, `log` (PostHog Logs, servicio `ela-academy`); error tracking de Flutter/PlatformDispatcher enlazado en `error_reporting.dart`. Eventos de uso en login/pagos/estudiantes/asistencia/notas/respaldos/WhatsApp. Pantallas vía `PosthogObserver` y `_trackTabScreen` en `app_router.dart` (rutas con `name:`). `posthog.json` y `.env.example` documentan el proyecto |
| `lib/services/avatar_store.dart` | Avatares de usuario/profesor: caché en memoria + `settings` key `avatar_<username>` (sincroniza) |
| `lib/ui/components/user_avatar.dart` | `UserAvatar` (imagen o inicial) + `showAvatarPicker` (grid de `assets/avatars/`) |
| `lib/ui/components/country_phone_field.dart` | `CountryPhoneField` (bandera + código de país, Nicaragua por defecto), `kCountries`, `composePhone` / `countryFromPhone` / `phoneLocalPart` — teléfonos normalizados a `+<código><número>` para WhatsApp |
| `lib/ui/components/brand_icons.dart` | `CloudflareIcon` / `WhatsAppIcon` (SVG de `assets/brand/`, tintados con `colorFilter`) + `kCloudflareOrange` / `kWhatsAppGreen` |
| `lib/services/whatsapp_service.dart` | WhatsApp process manager (prefiere `whatsapp-host.exe`; cae a Node si no existe) |
| `lib/services/whatsapp_provider.dart` | whatsAppStateProvider (StateNotifier) + pending auto-send |
| `lib/services/sync_provider.dart` | SyncStateNotifier (StateNotifier), debounced auto-sync, full sync logic |
| `lib/services/d1_sync.dart` | D1 client + `D1SyncEngine` (push/pull, cursores, tombstones, FKs por `sync_id`) + `D1Config` sobre la tabla local `d1_config` |
| `lib/services/d1_defaults.dart` | Conexión por defecto de la instancia kit-d1: URL del worker + clave del tenant (embebida, rotable) |
| `lib/ui/pages/cloud_setup_page.dart` | Conexión al worker: importar `.key`, prueba y primera sincronización |
| `lib/services/certificate_service.dart` | PPTX template → PDF/PNG via PowerPoint COM (Windows), LibreOffice `soffice` + `pdftoppm` (Linux/macOS), or opened in WPS Office on Android (`openWithWps`, user exports); per-student slide cloning + placeholder replacement |
| `lib/services/backup_service.dart` | Respaldo manual (`VACUUM INTO`) a `Documents/ELA Academy/Backups` + importación selectiva de tablas desde un `.db` externo |
| `lib/services/file_saver.dart` | `savePdfToDownloads()` (solo Android): MethodChannel `ela_academy/files` → `MainActivity.kt` → MediaStore en `Downloads/ELA Academy` |
| `lib/utils/date_format.dart` | `formatDate` / `formatTime` / `formatDateTime` + `kShortMonths` — único formateador de fechas de la UI (`27/Nov/2026`, `8:35 A.M`) |
| `lib/router/app_router.dart` | GoRouter routes, _RouterNotifier, AppShell |
| `lib/ui/themes/app_theme.dart` | 9 acentos macOS (`blue`…`slate`), fondos neutros, textTheme + todos los component themes |
| `lib/ui/themes/theme_provider.dart` | `themeModeProvider` (default `system`), `activeThemeProvider` (default `blue`), `parseThemeMode`, aliases legacy |
| `lib/services/billing_config.dart` | `BillingConfig`: parsea/codifica los settings `monthly_price_overrides` (`{"0": 350}`, índice de mes 0–11 → precio) y `billing_excluded_months` (`[11]`, meses que no se cobran) |
| `lib/ui/components/receipt_viewer.dart` | `showReceiptViewer`: visor de recibo a pantalla completa con cabecera degradada, zoom (`InteractiveViewer`) y barra de acciones inferior |
| `lib/ui/pages/payments_page.dart` | Full Tauri parity — pestañas Pagos · Pendientes · Ganancias; Pagos y Pendientes usan SplitLayout (lista de estudiantes a la izquierda, detalle a la derecha). Diálogos de pagos con el patrón de card moderna (`_ModernCardDialog`, `_QuickPaymentDialog`, `_PaymentFormDialog`) |
| `whatsapp_engine/whatsapp-host.exe` | **Generado por Compass** — sidecar con el motor nativo (gitignored) |
| `use-whatsapp-engine` | Marcador (vacío) que le dice a Compass que el proyecto usa el motor |
| `windows/CMakeLists.txt` | Instala `whatsapp_engine/` junto al exe; `project(ela_academy)` / `BINARY_NAME "ela_academy"` (nombre técnico del exe) |

## WhatsApp Architecture
- `whatsapp_service.dart` spawns `node whatsapp_engine/index.js` as a child process (Windows only; Android returns `supported=false`)
- Engine reads JSON commands from stdin (`send`, `send_image`)
- Engine writes status lines to stdout (`STATUS:`, `QR:`, `PAIR_CODE:`, `SENDING:`, etc.) — el QR se emite como `QR:<dataUrl>`, **no** `QR_DATA_URL:`
- `_findEngine()` (`whatsapp_service.dart:63`) busca el motor en `cwd/whatsapp_engine` → `exeDir/whatsapp_engine` → `appDataDirectory()/whatsapp_engine` (con Documentos solo como legacy de lectura); `exeDir` se resuelve con `Platform.resolvedExecutable` (no con `Directory.current`)

- Dart parses stdout lines and emits state via Riverpod
- Engine session auth is stored in `{app_data_dir}/whatsapp_auth/`
- Auto-send pending receipts: `WhatsAppStateNotifier._processPendingPayments()` corre al conectar (`status == 'connected'`) **y** al registrar pagos: `createPayment()` devuelve el id y `payments_page.dart` (modal normal, pago rápido) y la importación en `students_page.dart` llaman `notifyPaymentsCreated(ids)`, que respeta el toggle `whatsapp_auto_send` (si está en `'false'` limpia `whatsapp_pending`), encola los recibos sin esperar reconexión y está protegido contra ejecuciones simultáneas con `_loadingPending`. Al enviarse un recibo con éxito, el notifier emite el nombre del estudiante por `receiptSentStream` y `_AppShellState` (en `app_router.dart`) muestra el toast `AppSnack.success('Recibo enviado por WhatsApp a …')` usando `appNavigatorKey.currentContext` (`appNavigatorKey` vive en `app_snack.dart` y se pasa como `navigatorKey` del `GoRouter`). El notifier escucha `dataChangeCallbacks` (debounce 600 ms): cuando llega por sync un pago con `whatsapp_pending = 1` (p. ej. registrado en Android u otra máquina) lo encola si está conectado; `_queuedPaymentIds` evita duplicados entre disparadores. Ventana horaria por defecto 0–24 h (configurable en Ajustes; antes 8–20 bloqueaba los envíos nocturnos). Plantilla de texto única con emoji 💳 (`Su pago ha sido registrado con éxito…`); para pagos de uno o varios meses se envía **una sola** imagen del recibo (`ReceiptRenderer.renderToPng`, la misma de la vista previa) con ese texto como caption; si la imagen falla o `whatsapp_image_receipts` está en false, se manda solo el texto. Botón de reenvío en el modal de mes **pagado** (`_showMonthActionDialog`, solo `status == 'paid'`, no en pendientes): en escritorio dice «Reenviar recibo» y marca el pago pendiente (`markWhatsappPending`) para usar la cola normal (`resendPayment` → `_processPendingPayments(force: true)`, ignora el toggle de auto-envío) y manda la imagen con caption; en Android dice «Enviar por WhatsApp» (icono `WhatsAppIcon`) y abre WhatsApp con el mensaje prellenado. `getPayments()` incluye `s.phone as student_phone` en `PaymentWithStudent.studentPhone` (necesario para el prompt/resend de Android). En Android, al registrar un pago (modal normal o pago rápido) `whatsappPending` es false y se abre `_promptAndroidReceipt(ids)` con `ConfirmDialog` «¿Enviar recibo por WhatsApp?»: si confirma, abre WhatsApp con `_receiptMessage(payments)` prellenado. En Android el visor de recibo oculta «Imprimir» y deja solo el botón WhatsApp a ancho completo. En Android no hay motor: `_sendAndroidReceipt()` renderiza el mismo PNG del recibo (`ReceiptRenderer.renderToPng`) en `getTemporaryDirectory()` y lo comparte con WhatsApp mediante MethodChannel `ela_academy/files` `shareWhatsappImage` (Intent ACTION_SEND `image/png` + EXTRA_TEXT caption + FileProvider `cache-path`); si falla cae a `openWhatsappChat()` → `openWhatsapp` → `https://wa.me/<número>?text=<mensaje>`. Se usa en el botón del visor de recibo, en «Enviar por WhatsApp» del modal pagado y en el prompt tras registrar un pago
- UI: no hay página de WhatsApp; todo se gestiona desde el dropdown del botón del topbar (`whatsapp_topbar_button.dart`). El QR del motor es texto plano (`QR:2@...`), así que se renderiza con `QrImageView` (fallback) y solo usa `Image.memory` si viene como `data:image/`. El archivo `whatsapp_page.dart` fue eliminado. El motor emite `STATUS:connected:<nombre>||<teléfono>||<foto>` (parseado en `whatsapp_service.dart` → `clientInfo`); cuando la cuenta está conectada y hay nombre o foto, el botón del topbar deja de mostrar el icono de WhatsApp y muestra una píldora con la foto de perfil (o inicial/icono si falla) y el nombre del perfil, con el punto de estado.

### WhatsApp — motor canónico y cómo lo integra Compass

> El motor de WhatsApp es **centralizado** y vive en el **corekit de Compass Go**
> (`corekit/whatsapp`). Este proyecto **no contiene ni edita** el motor: Compass
> copia (etaja) una copia compilada en `whatsapp_engine/` cada vez que compila o
> ejecuta el proyecto.

**Dónde vive el motor canónico** (resuelto por Compass, en este orden):
1. Variable de entorno `COMPASS_WHATSAPP_ENGINE` (la fija `install.bat` de Compass apuntando a `%LOCALAPPDATA%\Programs\Keimer\corekit\whatsapp`)
2. `<carpeta del exe de Compass>/corekit/whatsapp`
3. `<cwd de Compass>/corekit/whatsapp` (modo desarrollo desde el repo)

**Qué etaja Compass en este proyecto** (`internal/tasks/whatsapp_engine.go` de Compass):

| Archivo | Origen | Formato |
|---|---|---|
| `whatsapp_engine/index.js` | `corekit/whatsapp/single/index.js` | bundle **single-file** (`node bundle.mjs --single`), ~4.4 MB |
| `whatsapp_engine/node.exe` | `corekit/whatsapp/node.exe` | sidecar Node, ~70 MB |

**Cuándo se etaja:** al ejecutar la tarea `whatsapp` de Compass, al compilar
(`flutter build windows --release`) y al lanzar (`flutter run -d windows`), vía
`prepareWhatsappEngine()` en `internal/tasks/flutter.go`.

**Cuándo se borra:** tras un release correcto desde Compass, el motor se
elimina de `whatsapp_engine/` del proyecto porque CMake ya copió su propia
versión dentro de `build\windows\x64\runner\Release\whatsapp_engine\`. La
carpeta **solo existe mientras dura el build**; no se mantiene duplicada.

**Motor en uso al recompilar:** si abres la app (o el portable) y luego
recompilas, queda un `node.exe` vivo dentro del Release; Windows no deja
sobrescribirlo y CMake falla con `Permission denied` (MSB3073). Compass cierra
automáticamente esos motores del proyecto antes de compilar — solo los que
están bajo esta carpeta, nunca los `node.exe` del sistema. No necesitas otro
compilador (Flutter Windows usa MSVC). Si compilas con `flutter build` **fuera**
de Compass y te sale el error, cierra la app antes o mata los `node.exe` de este
proyecto.

> Si compilas con `flutter build` **fuera** de Compass (o tras un release de
> Compass), ejecuta antes `compass-go.exe -p "<ruta de este proyecto>" -t whatsapp`
> para volver a etajarla; si no, el release saldría sin motor.

**Cómo lo detecta Compass** (`projectUsesWhatsappEngine`), en este orden:
1. **marcador `use-whatsapp-engine`** en la raíz del proyecto — **canónico**,
   el mismo mecanismo que usa GymPro y válido para cualquier plataforma
   (Flutter, Kotlin, Python, Go, Go+Wails);
2. carpeta `whatsapp_engine/` que traiga la fuente `engine.js` (motor propio);
3. en Flutter, que `windows/CMakeLists.txt` o el código Dart de `lib/`
   mencionen `whatsapp_engine` (detección heredada);
4. en Go, que las fuentes importen un paquete cuya ruta contenga `whatsapp`.

Este proyecto tiene el marcador, así que Compass lo detecta aunque renombres
archivos o refactorices el CMake/Dart.

**¿Hace falta tener `whatsapp_engine/` en el repo?** **No.** Es una carpeta
generada: Compass la crea antes de compilar o ejecutar. Lo que sí hace falta es:

| Pieza | Para qué | ¿Versionada? |
|---|---|---|
| `use-whatsapp-engine` | que Compass sepa que el proyecto usa el motor | **Sí** |
| `whatsapp_engine/` (`index.js` + `node.exe`) | payload que consume el runtime | No (existe solo durante el build) |
| regla `install()` en `windows/CMakeLists.txt` | que el motor viaje con el release | **Sí** (Compass la añade sola si falta) |
| resolución de rutas en `whatsapp_service.dart` | encontrarlo en runtime | **Sí** |

**Rutas buscadas en runtime** (`lib/services/whatsapp_service.dart:63-125`):
0. `whatsapp-host.exe` (sidecar): `{COMPASS_WHATSAPP_ENGINE}/host/`,
   `{cwd}/whatsapp_engine/`, `{exe}/../whatsapp_engine/`, `{app_data_dir}`.
   Si existe, el host resuelve Node y el bundle y **no se busca nada más**.
1. `{COMPASS_WHATSAPP_ENGINE}/single` (dev: kit canónico instalado, sin copia
   en el proyecto) — después `{COMPASS_WHATSAPP_ENGINE}` si tiene `node_modules`
2. `{cwd}/whatsapp_engine` (dev)
3. `{exe}/../whatsapp_engine` (release: lo instala CMake junto al ejecutable)
4. `{app_data_dir}/whatsapp_engine` (fallback: se crea vacía → el motor no arranca)

Sin sidecar, `_findNode()` (`whatsapp_service.dart:452`) prefiere el `node.exe`
que viaja dentro de `whatsapp_engine/` y solo cae al Node del sistema si no está.

**Sesión:** `{app_data_dir}/whatsapp_auth`.

### Misma convención que GymPro en dev; distinto empaquetado

GymPro y este proyecto consumen **el mismo motor canónico** y comparten la
convención de resolución en desarrollo: primero `COMPASS_WHATSAPP_ENGINE` y,
si no está, la copia local. Lo que cambia es el formato del bundle y dónde se
empaqueta en el release:

| | GymPro (Go + Wails v3) | Este proyecto (Flutter) |
|---|---|---|
| Formato del bundle | `whatsapp-engine-bundle/` (assets, varios archivos) | `index.js` único (`--single`) |
| Destino del staging | `bin/resources/` (salida de build, se borra al terminar) | `whatsapp_engine/` (raíz del proyecto; solo en release) |
| Resolución runtime | Go: env `COMPASS_WHATSAPP_ENGINE` → `resources/` relativo a cwd/exe | Dart: `whatsapp-host.exe` (mismo supervisor Go); si falta, env `COMPASS_WHATSAPP_ENGINE/single` → cwd → exe → `appDataDirectory()` |
| Empaquetado | NSIS de Wails embebe `node.exe` + bundle en `%LOCALAPPDATA%\Programs\GymPro\resources` | `windows/CMakeLists.txt` instala `whatsapp_engine/` junto al exe |
| Portable de un solo exe | Stub Go que extrae el payload a `%LOCALAPPDATA%\<App>\<hash>` | Stub Go similar: extrae la carpeta Release completa (tar.gz) a `%LOCALAPPDATA%\<App>\<hash>` |
| Instalador | NSIS de Wails | NSIS de carpeta (`File /r` de todo el Release) |
| Arquitecturas del release | x86 / x64 / ARM64 (Go cruza) | Solo la del equipo (Flutter no tiene `--target-platform`) |
| Ubicación de `node.exe` | `bin/resources/node.exe` | `whatsapp_engine/node.exe` |

## Releases de Windows (tarjetas de Compass)

La tarjeta **Windows Build** ofrece tres subcards:

| Subcard | Tarea | Artefacto en `bin/` |
|---|---|---|
| Windows `<arch>` | `windows-build` | carpeta Release (solo build) |
| Portable (un exe) | `flutter-portable` | `<name> v<ver> <arch> portable.exe` (~48 MB, extrae al arrancar) |
| Instalador | `flutter-installer` | `<name> v<ver> <arch> Setup.exe` (~32 MB, NSIS LZMA) |

> `<name>` en los artefactos es el **nombre visible** `display_name:` de
> `pubspec.yaml` (en este proyecto, `ELA Academy`), no el nombre técnico
> `name:`. Compass lee `display_name:` para nombrar todo artefacto de release
> (Windows, portable, installer, APK, AAB); si no existe, cae a `name:`. El exe
> real del Release sigue llamándose `ela_academy.exe` (lo decide CMake, no
> Compass). Sin `display_name:`, el instalador saldría `ela_academy v...`.

- El portable comprime la carpeta Release completa con gzip (`BestCompression`),
  la extrae a `%LOCALAPPDATA%\<App>\<hash>\` y lanza el exe real con cwd ahí,
  heredando argumentos y propagando el código de salida. Incluye `data/`,
  `flutter_windows.dll` y `whatsapp_engine/`, así que es autocontenido.
- El instalador usa `File /r` de todo el Release y ofrece acceso directo en
  escritorio + menú Inicio y desinstalador.
- El exe real se renombra a `app.exe` **dentro del portable** para que el stub
  pueda lanzarlo con nombre fijo (los nombres con espacios rompen los ldflags).
- Tras generar cualquiera de los dos, Compass limpia el `whatsapp_engine/`
  etajado (CMake ya lo copió al Release) si la regla `install()` existe.

> Para compilar con `flutter build` **fuera** de Compass y luego generar el
> portable/instalador a mano, antes ejecuta `compass-go -t whatsapp` para etajar
> el motor; si no, el Release saldría sin `whatsapp_engine/`.

### Reglas para agentes de IA (mantener la compilación con Compass)

1. **Mantén el marcador `use-whatsapp-engine`** en la raíz (archivo vacío,
   versionado). Es la señal canónica: sin él, Compass solo detecta el proyecto
   por la mención a `whatsapp_engine` en el CMake/Dart, que es más frágil.
2. **No crees** `whatsapp_engine/engine.js`, `whatsapp_engine/package.json` ni
   `whatsapp_engine/bundle.mjs`. El motor ya no vive en el proyecto; si los
   creas, vuelves al esquema viejo y queda código muerto duplicado.
3. **No escribas rutas absolutas** del motor (p. ej. `D:\Mis Proyectos\WhatsApp Engine`).
   Compass resuelve la ruta solo.
4. **Mantén** la regla `install(DIRECTORY "${CMAKE_SOURCE_DIR}/../whatsapp_engine" ...)`
   en `windows/CMakeLists.txt` y la resolución de rutas del servicio Dart: sin
   ellas el motor se etaja pero no llega al release. Si borras la regla del
   CMake, Compass la vuelve a añadir sola al siguiente build (con el comentario
   `# Compass Go: bundle del motor de WhatsApp ...`).
5. **No versiones** `whatsapp_engine/` (está en `.gitignore`, son ~74 MB
   regenerables en cada build).
6. **No borres** `whatsapp_engine/index.js` ni `node.exe` a mano para "limpiar";
   Compass los regenera, pero un `flutter build` externo sin ellos produce un
   release sin motor.
7. Para actualizar el motor se edita **solo** en `corekit/whatsapp/` de Compass
   y se re-etaja con la tarea de Compass (ver abajo).

## Sync Architecture
- `sync_provider.dart` exposes `SyncStateNotifier` via `StateNotifierProvider<SyncStateNotifier, SyncState>`
- Every data mutation in `database.dart` appends to `dataChangeCallbacks` list; a 3-second debounce triggers `syncNow()`. NO hay polling periódico: el sync es 100% event-driven (cambio local, aviso WS, reconexión o botón manual). `applyingRemoteChanges` en `d1_sync.dart` se activa mientras se aplica el pull para que el callback de `markDirty` no reprograme un sync en bucle; los callbacks de la UI sí se disparan para refrescar pantallas.
- `D1SyncEngine` itera las 12 tablas del manifiesto `sync.schema.json` de la instancia y hace `POST /push` + `POST /pull`
- Columnas calculadas (`student_sync_id`, `teacher_sync_id`, `curso_sync_id`) se resuelven por `LEFT JOIN` local al enviar y se traducen a id local al recibir
- Cursores: `push_cursor` (UTC, ventana de 5 min) y `pull_cursor` (`serverTime` del worker); el `push_cursor` se fija a `now()` solo tras push exitoso. Viven en la tabla local `d1_config`, no en `settings`
- Conflictos: al aplicar filas remotas solo se sobrescribe si el `updated_at` remoto es más reciente que el local
- Tombstones: `sync_deletions` local se envía como `deletions[{tabla, pk:[sync_id]}]` y se limpia tras push exitoso
- **Todos los timestamps (`now()`) van en UTC con sufijo `Z`.** El worker sella `updated_at` en UTC (`YYYY-MM-DD HH:MM:SS`); antes `now()` usaba hora local, así que los timestamps locales quedaban 6 h por detrás de los del servidor y, al mezclarse, el `push_cursor` saltaba al futuro y `_selectForPush` omitía cambios locales en silencio (usuario/avatar creados en Android no llegaban a la nube). No volver a usar hora local en `now()`. La migración única `sync_utc_timestamps_v1` convierte las filas heredadas (formato ISO con `T` y sin `Z`) a UTC, marca las filas sincronizadas editadas localmente en el setting local `sync_pending_push_v1` para que el próximo push las envíe aunque el cursor viejo las dejara fuera, y fija el `push_cursor` a la hora actual para no reenviar filas antiguas traídas del servidor
- **No reenviar filas traídas del servidor.** Las filas del pull ya tienen `updated_at` en UTC del servidor; tras el push el cursor avanza a `now()` (no al `updated_at` máximo enviado) para evitar que un dispositivo reenvíe copias viejas y pise cambios más nuevos de otro dispositivo
- **Cambiar de cuenta recrea el router (y todas las páginas).** `appRouterProvider` hace `ref.watch(authStateProvider.select((u) => '${u?.id}|${u?.role}|${u?.teacherId}'))` y dispone el GoRouter anterior: al pasar de Administrador a Staff se descartan las pantallas montadas con los datos del admin (antes, usando `StatefulShellRoute.indexedStack`, los estudiantes/profesores seguían visibles hasta cerrar sesión). Cambios de solo nombre/permisos no recrean el router (solo refrescan `_routerNotifier`). `_SwitchUserDialog` hace `login()` con `remember: true` (guarda la nueva sesión) y `_switchToUser` ya NO llama a `logout()`, que antes borraba la sesión recién guardada.
- **La sesión (`authStateProvider`) se refresca al cambiar los datos.** `AppShell` escucha `dataChangeCallbacks` (debounce 350 ms), relee la sesión con `checkAuth()` y actualiza `authStateProvider` + `storeAuth()` si cambió `username`, `role`, `teacherId` o permisos. Sin esto, si otro equipo renombra al usuario de la sesión, la barra superior sigue mostrando el username viejo y busca el avatar con esa clave vieja (aunque la BD y el servidor ya tengan la fila nueva). No quitar este refresco ni asumir que `authStateProvider` se actualiza solo tras un pull
- **El pull descarta filas cuyo padre no existe localmente**: `_applyPulledRow` pone `teacher_id`/`curso_id` en `NULL` si el profesor o curso no se encuentra, y **omite** (no inserta) notas, asistencias, pagos e historial de un estudiante desconocido. Antes conservaba el `id` numérico del otro dispositivo y la fila quedaba colgada de un estudiante equivocado
- **Notas duplicadas**: `grade` se identifica localmente por `(student_id, level)` pero viaja por `sync_id`. Si llega una nota duplicada se conserva la de `updated_at` más reciente y la otra se marca en `sync_deletions` para que el servidor también la elimine (`_dropDuplicateGrade`)
- **Borrado fiable frente al sync.** En `d1_sync.dart` el push borra solo las tumbas enviadas (`DELETE FROM sync_deletions WHERE table_name = ? AND sync_id = ? AND deleted_at = ?`) en vez de vaciar toda la tabla (si se borraba algo durante el push en vuelo, la tumba se perdía); y `_applyPulledRow` ignora filas cuyo `sync_id` tenga una eliminación local pendiente para que un pull no reinserten un pago recién borrado. En `payments_page.dart`, `_load()` usa `_loadSeq` para descartar respuestas viejas si se solapó otra carga. **Además el worker (plantilla `Compass Go/Kit-D1/worker/template/src/engine.ts`, `buildUpsert`) ignora atómicamente cualquier upsert cuyo pk ya tenga tombstone en `sync_tombstone`** (`SELECT ... WHERE NOT EXISTS (SELECT 1 FROM sync_tombstone ...)`): antes, otro equipo que aún tenía la fila y sincronizaba antes de bajar la tumba la reenviaba dentro de la ventana de solape de 5 min y la resucitaba en el servidor; el equipo que borró la volvía a bajar en el pull y el borrado «se deshacía». Este cambio vive en el template de Kit-D1: tras editar `engine.ts` hay que ejecutar `node scripts/build-instance.mjs ela-academy-flutter` y desplegar el worker (`npx wrangler deploy` en `worker/instances/ela-academy-flutter`)
- **`deleteStudent` arrastra en cascada** notas, asistencias, pagos, exenciones e historial (con sus tombstones). Antes solo borraba la fila del estudiante y dejaba huérfanos invisibles en la nube
- **Backfill de `sync_id` al arrancar** (`_backfillSyncIds`): los 10 niveles y las 2 modalidades del seed nacían con `sync_id` NULL y nunca se sincronizaban; además el historial de cursos se re-sella una sola vez (marca local `history_resync_v1` en `_localOnlySettings`) porque la migración lo creó con el `updated_at` viejo del estudiante y quedaba siempre detrás del cursor
- `syncStateProvider` is watched by `_buildSyncIndicator()` in `app_router.dart`: chip interactivo con el logo real de Cloudflare (`CloudflareIcon` de `lib/ui/components/brand_icons.dart`) + punto de estado. Estados: azul "Sincronizando", rojo "Error de sync", gris "Sin conexión" (WS caído), ámbar "Cambios pendientes", verde "Al día". Clic abre el historial; long-press fuerza "Sincronizar ahora". Se oculta solo si el setting `hide_sync_icon` es `'true'` (por defecto visible)
- Tiempo real: `D1Socket` conecta a `wss://<worker>/ws?key=<clave>` (Durable Object `SYNC_HUB`); al recibir `{type:'changes', from}` de otro dispositivo dispara un sync con debounce de 300 ms; al reconectar (`onStatus(true)`) también dispara un sync de puesta al día (no hay polling que cubra cambios perdidos durante la desconexión); reconexión con backoff 2→30 s y ping cada 30 s. El worker solo hace `broadcast` si hubo `realChanges > 0` en el push (`engine.ts`), así que no hay ecos.
- No hay página de sincronización: el chip de sync del topbar abre `lib/ui/components/sync_history_dialog.dart` (últimos 50 syncs guardados en el setting local `sync_history`) y desde ahí se puede forzar "Sincronizar ahora" o "Reenviar todo" (limpia el `push_cursor` con `D1Config.clearPushCursor()` y hace un push completo; el `pull_cursor` se conserva). Cada entrada del historial guarda también `changes` (`D1SyncChange`: tabla, acción push/pull/delete y descripción legible tipo «Ramón Vargas · Pago Enero 2026 (C$500.00)», «… · Exoneración Febrero 2026»); `D1SyncEngine` arma esas descripciones con `_describeRow` (resuelve el nombre del estudiante con caché local) y el modal muestra bajo «Última sincronización» la lista «Qué se sincronizó» (hasta 10 con «+N cambios más») y un resumen en cada fila del historial. Se guardan como máximo 60 cambios por entrada.

## Credenciales de la nube (D1) — regla de seguridad

**La app lleva la clave del tenant embebida en `lib/services/d1_defaults.dart`** para que ningún usuario tenga que configurarla (decisión del dueño del proyecto: distribución privada, una sola escuela). Consecuencia aceptada: la clave es extraíble del APK/exe, así que **rotarla es la única mitigación** si el binario se filtra.

| Pieza | Dónde vive | ¿Viaja al servidor? |
|---|---|---|
| `workerUrl` (pública) | `lib/services/d1_defaults.dart` + `d1_config` | No (solo se usa como destino) |
| `schoolKey` (secreta) | `d1_defaults.dart` (default) y `d1_config` (si se importó un `.key`) | **No** |
| `device_id`, cursores push/pull | tabla local `d1_config` | No |

- `d1_config` **no está en el manifiesto de sync** (`d1Tables` en `d1_sync.dart`) ni en `_localOnlySettings`: simplemente no se envía nunca. No la añadas a `d1Tables`.
- **Filas con UNIQUE local además de `sync_id`**: `level.name`, `modality.name` y `payment_exemption(student_id, month, year)` se siembran/crean en cada equipo con su propio `sync_id`, así que la misma entidad llega del servidor con otro `sync_id` y el INSERT revienta (`UNIQUE constraint failed`) abortando **todo** el pull (los settings/avatares vienen al final de `d1Tables` y nunca se aplicaban). Se declaran en `D1TableSpec.naturalKey` y `_adoptRemoteSyncId()` hace que la fila local adopte el `sync_id` del servidor. Si añades una tabla con UNIQUE propio, declara su `naturalKey`.
- Los settings legacy `d1_worker_url`/`d1_school_key`/`d1_device_id`/`d1_pull_cursor`/`d1_push_cursor` se migran a `d1_config` al arrancar (`_migrateD1Config()` en `database.dart`) y se **borran** de `settings` para que no se suban. Siguen en `_localOnlySettings` como red de seguridad si alguna fila vieja reaparece.
- Los `avatar_<username>` **sí se sincronizan**: los de galería viajan como ruta de asset y los subidos/tomados con cámara como data URI base64 (`data:image/jpeg;base64,...`), comprimidos a 256 px. Renombrar un profesor cambia el `username` y por tanto la clave: `updateTeacher()` devuelve el username nuevo para que `_edit()` mueva la imagen a la clave nueva y deje la vieja en `''`. `certificate_last_template` es local-only porque es una ruta absoluta de Windows; `_applyTombstone` ignora los tombstones de claves en `_localOnlySettings` para no borrar valores locales.
- Prioridad de resolución (`D1Config`): `--dart-define=D1_WORKER_URL/D1_SCHOOL_KEY` → `d1_config` → `D1Defaults`. O sea, un `.key` importado manda sobre lo embebido; así se puede dar una clave distinta a un equipo sin tocar el código.
- Entrega de la clave, en orden de preferencia:
  1. **Embebida** (`D1Defaults.schoolKey`) — caso normal, cero configuración.
  2. **Archivo `.key`** — JSON `{ "workerUrl": "...", "schoolKey": "..." }`, importado desde *Configuración → Conexión a la nube → Importar archivo .key* (`_importKey()` en `cloud_setup_page.dart`, vía `FilePicker`). Útil para dar a un equipo una clave propia.
  3. **Manual** en la misma pantalla.
  4. **Build**: `flutter build ... --dart-define=D1_WORKER_URL=... --dart-define=D1_SCHOOL_KEY=...`.
- **Rotación / revocación** (lado kit-d1): `node generate-key.mjs --dir <instancia> --nueva` emite otra clave y la registra en el KV `SCHOOL_ROUTING`; el worker valida con `env.SCHOOL_ROUTING.get(schoolKey)` (`engine.ts`). Borrar una entrada del KV revoca ese equipo. Tras rotar, actualiza `D1Defaults.schoolKey` y vuelve a compilar.
- **Respaldos**: `VACUUM INTO` copia el archivo completo, incluida `d1_config`. Un backup exportado puede contener la clave — trátalo como secreto. La importación selectiva de tablas no toca `d1_config` (no está en su mapa), así que importar un `.db` ajeno no roba ni pisa la identidad de nube del equipo.
- No subas la clave a un log, a un mensaje de commit ni a la documentación. Si algún día se distribuye fuera de la escuela, vuelve al esquema sin clave embebida (`.key` + clave por dispositivo).

## Historial de cursos (`student_curso_history`)

- Tabla local + sincronizada (12ª tabla del manifiesto): `student_id`, `curso_id`, `curso_name` (desnormalizado), `started_at`, `ended_at`.
- `_recordCursoChange()` en `database.dart` cierra la fila abierta (`ended_at = now`) e inserta la nueva; se llama desde `createStudent`, `updateStudent` y `setStudentCurso` solo si el `curso_id` cambió.
- `deleteCurso()` cierra las filas abiertas de ese curso; `closeCurso()` no toca el historial (los estudiantes siguen en el curso cerrado).
- Migración de arranque: rellena una fila abierta para cada estudiante con `curso_id` que aún no tenga historial (`NOT EXISTS`), así los estudiantes previos aparecen con su curso actual.
- UI: el modal de edición de estudiante muestra "Historial de cursos" (curso, desde/hasta, punto verde en el actual).

## Backups manuales (Configuración → Respaldos)

- `lib/services/backup_service.dart`: exporta con `VACUUM INTO` a `Documents/ELA Academy/Backups/ela_backup_YYYYMMDD_HHMMSS.db`, lista respaldos e importa tablas de un `.db` externo.
- `inspect()` mapea `estudiante` (esquema School Tracker legacy) → `student`; las demás tablas nativas (`student`, `teacher`, `level`, `modality`, `curso`, `payment`, `grade`, `attendance`, `payment_exemption`, `users`) se importan tal cual; el resto queda como "Sin equivalente".
- Import legacy: `estudiante LEFT JOIN grado` → `student` (nombre → `name` capitalizado, `grado` → nivel local por número, `sexo` M/F → `Masculino`/`Femenino`, `estudiante_retirado` → `status='inactive'`, `codigo` → `notes`). Los estudiantes quedan sin profesor asignado.
- Import nativo: intersección de columnas (sin `id`), dedupe por `sync_id` y por `name`/`username`, traduce `teacher_sync_id`/`curso_sync_id`/`student_sync_id` a ids locales y sella `updated_at`; al final dispara `dataChangeCallbacks` para que el sync suba lo importado.
- UI: pestaña "Respaldos" en `general_page.dart` (visible para todos los roles), con modal de selección de tablas y resumen de la importación.
- El `.db` exportado incluye la tabla `d1_config`, o sea **la clave de sincronización**. Trata el archivo como secreto. Al importar tablas de un `.db` ajeno, `d1_config` se ignora: la identidad de nube del equipo nunca se pisa.

## Importación de estudiantes desde Excel

- En `students_page.dart`: botón **Plantilla** descarga un `.xlsx` y **Importar** lee el archivo. Hoja preferida `Estudiantes`.
- Columnas canónicas: `name`, `teacher`, `gender` (obligatorias); `level`, `modality`, `email`, `phone`, `birth_date`, `enrollment_date` (opcionales); `amount`, `month`, `year` (pago opcional por fila — `year` solo hace falta si hay pago).
- `_headerAliases` acepta encabezados en español (`nombre`, `profesor`, `nivel`, `modalidad`, `género`, `año`, `fecha de inscripción`, …) y los traduce a la columna canónica; `_normKey` quita acentos y espacios. La fila de encabezados se detecta dinámicamente en las primeras 15 filas.
- **La importación no crea profesores ni cursos.** Antes de abrir el selector de archivo se muestra siempre el aviso `_showImportWarning()` con esas reglas. Los profesores deben existir y el nombre se compara con `_normName()` (sin mayúsculas, tildes, puntos, espacios repetidos ni títulos como `Prof.`/`Profesor`/`Lic.`); lo que no coincida se mapea a mano a un profesor existente y, si se cancela, no se importa nada. Si no hay curso activo para el nivel/modalidad, el estudiante queda con `curso_id = NULL` y se matricula después en Niveles y Cursos.
- El nivel/modalidad sale del archivo o, si falta, del profesor. El curso se resuelve con `getActiveCursoForLevel()`, así que el estudiante cae en el grupo correcto sin crearlo a mano.
- `_isoDate()` normaliza fechas de Excel (`YYYY-MM-DD`, con hora o `DateTime`) antes de guardarlas.

## WhatsApp Setup

El motor **no se instala ni se compila dentro de este proyecto**. Compass Go lo
etaja solo. Para forzarlo manualmente:

```bat
compass-go.exe -p "<ruta de este proyecto>" -t whatsapp
```

Eso deja `whatsapp_engine/index.js` + `whatsapp_engine/node.exe`. Después:

```bat
flutter build windows --release
```

Si necesitas hacerlo sin Compass (raro), usa el `node.exe` del propio corekit:

```bat
cd "%LOCALAPPDATA%\Programs\Keimer\corekit\whatsapp"
.\node.exe bundle.mjs --single
copy /y single\index.js "<ruta del proyecto>\whatsapp_engine\index.js"
copy /y node.exe "<ruta del proyecto>\whatsapp_engine\node.exe"
```

> Nunca hagas `npm install` ni edites nada dentro de `whatsapp_engine/`: esa
> carpeta es de Compass y se sobrescribe en cada build.

## Build
> **REGLA: no compilar.** El agente nunca ejecuta `flutter build` (ni `--debug` ni
> `--release`) ni `flutter run`. La compilación la hace el usuario. La única
> verificación permitida es `flutter analyze` (debe quedar en 0 issues).

- Windows (dev): `flutter run -d windows`
- Android (dev): `flutter run`
- Windows (release): `flutter build windows --release`
- Android (release): `flutter build apk --release`
- Static analysis: `flutter analyze` (must pass with 0 issues)
- Build scripts: `build.bat` / `build.ps1` (menu-driven; each option opens a new console window)
- Environment: pass `--dart-define=D1_WORKER_URL=... --dart-define=D1_SCHOOL_KEY=...` o configurar desde la pantalla "Conexión a la nube" (se guarda en la tabla local `d1_config`)
- **El bundle local no depende de `CMAKE_INSTALL_PREFIX`.** `windows/CMakeLists.txt` instala todo con `DESTINATION "$<TARGET_FILE_DIR:${BINARY_NAME}>"`, así que siempre cae en `build\windows\x64\runner\<CONFIG>`. No volver a poner `CMAKE_INSTALL_PREFIX` con un generator expression: CMake lo escribe en `CMakeCache.txt` y luego falla al releerlo (`Parse error in cache file ... Offending entry`). Si aparece ese error, borra `build\windows\x64\CMakeCache.txt`. Tampoco compilar con Compass Go y `flutter run` a la vez: comparten `build/`.

## Key Patterns
```dart
// Page template
class XxxPage extends ConsumerStatefulWidget {
  const XxxPage({super.key});
  @override
  ConsumerState<XxxPage> createState() => _XxxPageState();
}
class _XxxPageState extends ConsumerState<XxxPage> {
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { /* setState */ }
  @override Widget build(BuildContext context) {
    return Scaffold(
      body: Column(children: [
        AppPageHeader(title: 'Página', subtitle: '...', icon: Icons.x, actions: [...]),
        Expanded(child: AppCard(padding: EdgeInsets.zero, child: /* tabla o lista */)),
      ]),
    );
  }
}
```

## Cobros y facturación (Configuración → General)

- **Precio mensual normal** en el setting `monthly_price`. **Precio por mes**: setting `monthly_price_overrides` (JSON `{"0": 350}` con índice de mes 0–11; p. ej. enero más barato que el resto). Se edita en *General → Cobros y recibos → Precio por mes*; vaciar el campo elimina el override.
- **Exoneración masiva (agregar y quitar).** El diálogo `_BulkExemptionDialog` tiene un `SegmentedButton` «Exonerar» / «Quitar exoneración». En modo quitar solo se habilitan los meses en que al menos uno de los estudiantes filtrados tiene exoneración y se aplica con `bulkRemoveExemptions(studentIds, months, year)` (`database.dart`), que borra las filas de `payment_exemption` y crea su tumba en `sync_deletions` para sincronizar el borrado. El modo exonerar conserva la detección de pagos existentes y `bulkAddExemptions`.
- **Meses sin cobro**: setting `billing_excluded_months` (JSON `[11]` = diciembre). Se edita con chips en *General → Cobros y recibos → Meses sin cobro* y se **guarda al instante** al marcar/desmarcar. Un mes excluido nunca es cobrable (`_isMonthExcluded`), no aparece en modales de pago/exoneración masiva ni en pendientes/deuda, y su estado es `excluded` (no genera multa).
- Toda la lectura/escritura de ambos settings pasa por `BillingConfig` (`lib/services/billing_config.dart`); nunca parsear el JSON a mano en las páginas.
- **Multa y mes por defecto**: la multa solo se calcula sobre meses impagos y cobrables desde `_firstBillableIdx` (inscripción) y saltando meses excluidos/exonerados/pagados. El modal de Registrar pago preselecciona el mes actual cobrable (no un mes viejo). Si no hay meses disponibles muestra «No hay meses disponibles para cobrar».
- **Selector de año acotado a los datos.** `_minYear`/`_maxYear` salen de inscripciones, pagos y cursos (`startYear`/`endYear`), incluyendo años futuros si hay estudiantes inscritos para ellos. Al abrir la página se elige automáticamente `_initialBillingYear()`: (1) el último año elegido manualmente, persistido en el setting `payments_year` (`BillingConfig.selectedYearKey`, se guarda al usar las flechas), si es ≥ año actual y ≤ `_maxYear`; (2) si al año actual ya no le quedan meses cobrables (`_hasBillableMonthsLeft()`: todos los meses restantes están excluidos, p. ej. diciembre configurado como no lectivo) se avanza al siguiente año con inscripciones o, si no, al año siguiente dentro de `_maxYear`; (3) si no hay año futuro con datos, el año actual o, si todos los estudiantes son de un año futuro, el año de inscripción más antiguo. El panel de inicio (`home_page.dart`) ignora estudiantes con inscripción futura y meses excluidos al calcular retrasos.
- **Panel de pagos — clic en fila del mes:** mes pagable (impago o adelanto) → abre directo la card rápida de pago (`_QuickPaymentDialog`); mes futuro o excluido → warning inline con `AppSnack.warning` (no abre modal); pagado/pendiente/exonerado → abre el modal de detalle del pago (`_showMonthActionDialog` con `_ModernCardDialog`).
- **Montos en la UI de pagos: enteros, sin decimales.** El modal de pago muestra y acepta solo enteros en *Monto Base*, *Descuento* y *Total a pagar* (`TextInputType.number`, sin `decimal: true`, formateo con `.round()`). Los montos siguen guardándose como `double`; solo cambia la presentación/entrada. Aplica a cualquier campo o etiqueta de dinero nueva en Pagos.

## Configuración (pestañas)

`general_page.dart` se organiza en pestañas: **General**, **Impresora** (solo Windows), **WhatsApp**, **Respaldos** y **Peligro** (solo Administrador).

- **General**: grupo «Academia» (Nombre, Logo, Cadencia de niveles, Duración del curso) y grupo «Cobros y recibos» (Precio Mensual, Precio especial, Meses sin cobro, Multa por Retraso, Recibí Conforme, Adelanto de Pagos, Recibos como imagen —auto-guarda—, Vista previa del recibo, Ocultar chip de sincronización, Inicio con Windows/sistema si aplica). **No existe pestaña Sistema**: la apariencia vive solo en el topbar y las actualizaciones manuales se lanzan desde el chip de versión del sidebar (escritorio) o la tarjeta de versión del drawer (móvil), que llaman a `_checkUpdatesManually()` en `app_router.dart`.
- **Drawer móvil con estilo de modal**: `_buildDrawerHeader()` en `app_router.dart` usa la cabecera degradada `primary → lerp(primary, tertiary, 0.42)`, tile con `AppBrandMark`, eyebrow «MENÚ PRINCIPAL», título `kAppName`, círculos decorativos y botón de cerrar; el Drawer tiene radio 26 a la derecha y `ClipRRect`; `AppDrawerItem` pinta el ítem activo con degradado `primary` 0.16→0.06, borde `primary` 0.22 y chevron.
- **Impresora**: solo la impresora de recibos. **WhatsApp**: límite diario y ventana horaria. **Respaldos**: backups manuales. **Peligro**: acciones destructivas (solo admin).
- Al mover o añadir un ajuste, colocarlo en la pestaña/grupo que le corresponde; no duplicar filas entre pestañas.
- **Estilo de modales obligatorio:** todo modal, diálogo, visor o panel nuevo (incluido el drawer móvil) debe seguir la estética de los modales de pago/recibo: card con radio grande, cabecera degradada con el acento actual (`primary → lerp(primary, tertiary, 0.42)`), tile de icono, círculos decorativos, título/eyebrow en `onPrimary`, botón de cerrar circular y sombras/bordes suaves. No introducir diálogos planos ni colores de acento fijos.

## Diálogos modernos (estilo de pagos y cuenta)

- Los diálogos de pagos (registrar pago, pago rápido, editar pago, detalle del mes, gastos, exoneración masiva) usan el patrón de **card moderna**: `Dialog(backgroundColor: Colors.transparent, elevation: 0)` → `ConstrainedBox(maxWidth: 420, maxHeight: 90% pantalla)` → `Container` con radio 24, borde `outlineVariant` al 50 %, sombra (`black` alpha 0.18 claro / 0.45 oscuro, blur 30, offset (0,12)), `clipBehavior: Clip.antiAlias`, `SingleChildScrollView`; **cabecera con degradado** `primary → lerp(primary, tertiary, 0.35)` con tile de icono 40×40 (`onPrimary` alpha 0.18, radio 13), eyebrow + título en `onPrimary`, chip opcional y fila opcional de total (`fontSize 28, w800`); cuerpo con `Padding(20, 18, 20, 20)`, inputs `OutlineInputBorder` compactos, banner de multa (`warningSurface` radio 12), selector de método con `ChoiceChip` (`selectedColor: primaryContainer`, `showCheckmark: false`, radio 10), botones Cancelar (`OutlinedButton`, alto 44, radio 12) + acción (`FilledButton.icon`, flex 2, con spinner).
- **`AppDialogFrame` usa la misma card moderna en todas las plataformas** (incluido Android, donde antes < 600 px abría `Dialog.fullscreen` con `AppBar`): card radio 24, **cabecera con el acento actual de la app** (`primary` → `lerp(primary, tertiary, 0.35)`; nunca un color fijo de acento, ni siquiera en diálogos destructivos), `Material(type: MaterialType.transparency)` para que los `ListTile` internos (p. ej. `CountryPhoneField`) no fallen, cuerpo desplazable y acciones abajo. `destructive: true` solo pinta el botón de confirmar en `error`/peligro; no cambia el degradado de la cabecera. Acciones: 1 → ancho completo; 2 → fila `flex 1` / `flex 2`; >2 → apiladas a ancho completo. `ConfirmDialog` (eliminar pago, eliminar persona, etc.), `showAppDialog`, `showAppFormDialog` y los formularios que usan `AppDialogFrame` heredan este look automáticamente; no volver a añadir una variante fullscreen en móvil.
- `_ModernCardDialog` (en `payments_page.dart`) es el marco reutilizable de pagos: recibe `icon`, `eyebrow`, `title`, `chip`, `trailingLabel/trailingAmount` y `child`. Reutilizarlo para nuevos diálogos de pagos en vez de copiar el degradado; para diálogos genéricos usar `AppDialogFrame` / `showAppDialog` / `ConfirmDialog`.
- El **dropdown de cambio de cuenta del topbar** (`_openUserMenu` + `_buildUserMenuCard` en `app_router.dart`) y el **diálogo de contraseña al cambiar de cuenta** (`_SwitchUserDialog`) usan la misma estética (card radio 20/24, cabecera degradada, avatar, lista con `InkWell` radio 12, cerrar sesión en `dangerSurface`).
- **Errores de contraseña inline:** en login, «Configura tu cuenta», «Recuperar acceso» y cambio de cuenta se muestra un banner `dangerSurface` radio 14 con borde `danger` alpha 0.25, tile de icono 30×30 `danger` alpha 0.14 y texto 12.5 w500 en `colors.danger` (`_InlineError` en `login_page.dart`; el diálogo de cambio de cuenta lo replica y no se cierra al fallar, manteniendo el foco en el campo).
- El **modal de nube / historial de sincronización** (`sync_history_dialog.dart`, abierto desde el chip Cloudflare del topbar) usa la card moderna con cabecera degradada en **todas las plataformas**, incluido Android (`showDialog` siempre; ya no abre una página a pantalla completa en móvil).
- El **selector de apariencia del topbar** (`_showThemePicker` en `app_router.dart`) también usa la card moderna: cabecera degradada con chip del modo actual, `SegmentedButton` de modo y grid de acentos en tarjetas redondeadas con el activo resaltado.
- El **selector de avatar** (`showAvatarPicker` en `user_avatar.dart`) usa la misma estética de card moderna: cabecera degradada «Galería de avatares / Elegir avatar», grid circular de avatares con borde primario en el seleccionado, y acciones apiladas a ancho completo (`Tomar selfie` en Android, `Subir imagen`, `Quitar avatar`, `Cancelar`) para evitar botones truncados. La cámara usa el canal nativo `ela_academy/files` → `captureSelfie` (`ACTION_IMAGE_CAPTURE` + FileProvider a cache) y devuelve el avatar comprimido en base64 (`AvatarStore.captureSelfie`).
- **`FilePicker.saveFile` en Android exige `bytes`.** Llamar `saveFile` sin `bytes` lanza `ArgumentError` en Android/iOS. Siempre pasar `bytes: Uint8List.fromList(...)`; el plugin escribe el archivo vía SAF y devuelve una ruta de documento que **no** debe reescribirse con `File()` (solo en escritorio se ajusta la extensión con `File.writeAsBytes`). Aplica a la plantilla de estudiantes.
- El **visor de recibo** (`showReceiptViewer`) es una **card modal** en todas las plataformas (escritorio y Android): `showDialog` con card radio 24, cabecera degradada con el acento actual, tile de icono, título y chip «Pellizca para ampliar», recibo con sombra dentro de `InteractiveViewer` y acciones abajo. Mantener la firma `showReceiptViewer<T>(context, {title, receipt, actions})` porque la usan Pagos y Configuración; ya no abre una página completa con `PageRouteBuilder`.

## Sistema de diseño (UI)
Todo lo visual sale de `lib/ui/design/` y del tema global; no inventar colores,
radios ni paddings sueltos en las páginas.

- `app_tokens.dart`: `AppRadius` (input/button 12, card 16, dialog 20, pill 999),
  `AppSpace` (4/8/12/16/24/32), `AppDurations` (160/240/400 ms),
  `AppShadows.card/dialog` y `AppColors` (ThemeExtension con success/warning/
  info/danger/neutral + superficies). Leer con `AppColors.of(context)`.
- `app_card.dart`: `AppCard` (superficie + borde + radio 16 + sombra) y
  `SectionCard` (cabecera con icono/título/subtítulo/acciones + cuerpo).
- `app_dialog.dart`: `showAppDialog` / `showAppFormDialog` / `AppDialogFrame`.
  `AppDialogFrame` es el reemplazo directo de `AlertDialog` (título String,
  icono, subtítulo, acciones) y renderiza la card moderna en todas las
  plataformas, sin variante a pantalla completa.
- `app_badge.dart`: `AppBadge.success/warning/info/danger/neutral`,
  `AppInfoChip` y `AppPill` (filtros seleccionables).
- `app_page_header.dart`, `app_empty_state.dart`, `app_loader.dart`
  (`AppLoader`, `AppButtonLoader`), `app_row_actions.dart` (`AppRowAction` /
  `AppRowActions` con overflow automático) y `app_snack.dart`
  (`AppSnack.success/error/info/warning`).
- `confirm_dialog.dart` usa `AppDialogFrame`; `onConfirm` es `Future<bool>
  Function()?` y admite `content`, `isDestructive` y textos personalizados.
- Reglas: `withAlpha` → `withValues(alpha:)`; radios con `AppRadius.*`;
  colores semánticos con `AppColors`; botones primarios `FilledButton`,
  secundarios `OutlinedButton`. No tocar `receipt_template.dart` (colores de
  marca del recibo) ni los colores de los temas en `app_theme.dart`.
- No debe quedar ningún `AlertDialog`, `SimpleDialog`, `Card` ni `SnackBar`
  suelto fuera de `lib/ui/design/`: usar `showAppDialog` / `AppDialogFrame`,
  `AppCard` / `SectionCard` y `AppSnack`. Los colores literales
  (`Colors.green`, `.shade700`, etc.) también se sustituyen por `AppColors`
  para que el modo oscuro funcione. Excepción: los diálogos de pagos/cuenta
  usan el patrón de card moderna (`_ModernCardDialog` / `Dialog` transparente,
  ver «Diálogos modernos»).
- `AppDialogFrame` reparte las acciones en todos los anchos: una ocupa todo
  el ancho, dos van en fila (`flex 1` / `flex 2`) y más de dos se apilan a
  ancho completo.
- Los diálogos que necesitan estado propio (errores de validación, listas que
  se recargan) se envuelven en `StatefulBuilder` **dentro** de `content` o
  alrededor de `AppDialogFrame` cuando el título depende del estado.
- `app_nav.dart`: `AppNavStyle` (anchos, altos, iconos, tipografía y
  transparencias del rail/drawer), `AppRailItem`, `AppDrawerItem` y
  `AppBrandMark` (el logo cuadrado con degradado). El router solo compone.

### Dónde se cambia cada cosa (para no refactorizar después)

| Quiero cambiar… | Se toca solo… |
| --- | --- |
| Paleta de un tema (colores base, superficies) | `ui/themes/app_theme.dart` |
| Colores semánticos (éxito, aviso, peligro, info) | `AppColors` en `ui/design/app_tokens.dart` |
| Radios, espaciados, duraciones, sombras | `AppRadius` / `AppSpace` / `AppDurations` / `AppShadows` en `app_tokens.dart` |
| Ancho del rail, altos de ítem, cuándo se ven las etiquetas, transparencias de la navegación | `AppNavStyle` en `ui/design/app_nav.dart` |
| Logo del shell (tamaño, radio, sombra, icono) | `AppBrandMark` en `app_nav.dart` |
| Nombre de la app en toda la UI y en la BD | `kAppName` en `database/database.dart` |
| Ancho, cabecera, acciones y layout de los diálogos | `AppDialogFrame` en `app_dialog.dart` |
| Estilo de tarjetas, badges, avisos, encabezados | su archivo en `ui/design/` (`app_card`, `app_badge`, `app_snack`, `app_page_header`) |

Regla: si un valor visual aparece en más de una página, primero se convierte
en token o en parámetro del componente; nunca se copia el número.

## Actualizaciones (auto-update)

- Fuente: último release publicado en GitHub (`GET
  https://api.github.com/repos/Keimer92/ELA-Academy/releases/latest`, se cambia
  con `--dart-define=UPDATE_RELEASE_URL=...`). No se publica `latest.json`: la
  versión sale de `tag_name` (`vX.Y.Z`), el build se deriva de `X.Y.Z`
  (`major*10000+minor*100+patch`), las notas del cuerpo del release y los
  paquetes de los assets (`windows` `.exe`, `android` `.apk`, `linux`
  `.tar.gz`). Toda la lógica está en `lib/services/update_service.dart`.
- Flujo: comprobación silenciosa 4 s después de entrar que **siempre hace la
  petición condicional** al release (ETag/If-None-Match) aunque la caché de 6 h
  esté fresca, para detectar al instante un release nuevo sin pulsar el chip;
  la caché solo se usa como respaldo si falla la red en una comprobación
  automática. Manual desde el chip/tarjeta de versión del sidebar/drawer
  (`_checkUpdatesManually()` en `app_router.dart`, `check(force: true)`); en el
  drawer se cierra primero el menú para que el aviso/diálogo quede delante. Si hay versión
  nueva se abre `showUpdateDialog` (notas, progreso, hash); si no hay, se muestra un `AppSnack` de éxito con la versión actual; un HTTP 404 del manifiesto se trata como «no hay actualización publicada» (no como error). "Omitir esta
  versión" se guarda en `settings.update_skipped_version`; por debajo de
  `min_supported` no se puede posponer.
- Windows: descarga el instalador de Inno Setup, hace un backup de la BD y lo
  ejecuta con `/SILENT /CLOSEAPPLICATIONS /FORCECLOSEAPPLICATIONS`; Inno cierra
  la app y la vuelve a abrir al terminar. Requiere `installer/ela_academy.iss`
  (AppId fijo, no cambiarlo) e Inno Setup 6 o 7 instalado para compilarlo.
- Android: descarga el APK y lo entrega con `FileProvider` al instalador del
  sistema (`MethodChannel ela_academy/updater`, `REQUEST_INSTALL_PACKAGES`).
  **El APK debe firmarse con la misma clave y con `versionCode` mayor**: usar
  `android/app/key.properties` (ver `android/key.properties.example`).
- Versión: única fuente `pubspec.yaml` (`1.2.3`, siempre `X.Y.Z`; los tags
  son `vX.Y.Z`). `AppVersion` expone nombre y build; el build (que es el
  `versionCode` de Android) no se guarda en `pubspec.yaml`: se deriva al
  compilar (`major*10000+minor*100+patch`) y, si un pubspec antiguo trae
  `+N`, ese valor manda.
- Publicación: el release se publica en **GitHub** con el sistema universal
  de Compass Go: card **Release GitHub** o `compass-go --task publish-release --path .`.
  Compass Go detecta versión y notas del `CHANGELOG.md`, recoge/empaqueta los
  artefactos en `build/release/` (`ELA-Academy-<ver>-setup.exe`,
  `ELA-Academy-<ver>.apk`, `ELA-Academy-<ver>-linux-x64.tar.gz`), crea el
  release con tag `v<ver>` y sube solo los binarios (nada de `latest.json`).
  Al publicar se borran los releases y tags anteriores: el repositorio conserva
  solo la última versión. `tool/release.ps1` (Windows) y
  `tool/release_linux.sh` (Linux) siguen compilando/empaquetando; con
  `-Upload`/`--upload` invocan a `compass-go --task publish-release` (requiere
  el binario en el PATH o `COMPASS_GO_BIN` y la sesión de GitHub iniciada en
  Compass Go). El antiguo Worker de Cloudflare (`tool/updates/wrangler.jsonc`)
  queda como legado y ya no se usa.
- Nunca publicar un release cuyo `tag_name` no sea `vX.Y.Z`, y nunca bajar
  `build` respecto al publicado.

## Status
- All 11 core pages implemented
- Activation bypassed (no license key required)
- WhatsApp engine integrated (Node.js sidecar, Windows only)
- Cloudflare D1 conectado (instancia `ela-academy-flutter` del kit compartido); Supabase eliminado
- Certificate generation: Windows via PowerPoint COM (PowerShell); Linux/macOS via LibreOffice (`soffice --headless --convert-to pdf`) + `pdftoppm` for PNG; Android keeps the PPTX and opens it in WPS Office via `openWithWps` (channel `ela_academy/files`, FileProvider URI, packages `cn.wps.moffice_eng`, `cn.wps.moffice_i18n`, `cn.wps.moffice_eng.xiaomi.lite`). If WPS is missing the channel throws `wps_not_installed` and the UI shows «Se requiere WPS Office instalado para exportar certificados en Android.»
- Certificate button is enabled on Windows, Linux, macOS and Android; the export hint banner is platform-aware (PowerPoint / LibreOffice+poppler-utils / WPS Office)
- WhatsApp pending auto-send: `_processPendingPayments()` en cola al conectarse
- WhatsApp engine etajado por Compass Go en `whatsapp_engine/` (`index.js` single-file + `node.exe`), instalado junto al exe por CMake
- D1 config se lee de `--dart-define` (`D1_WORKER_URL`/`D1_SCHOOL_KEY`), de la tabla local `d1_config` o de `D1Defaults` (URL + clave embebidas). Un `.key` importado manda sobre lo embebido
- DataTable horizontal scroll removed from all pages (tables fill full card width)
- **Curso = grupo académico por nivel + modalidad, NO propiedad de un profesor.** `curso.teacher_id` sigue en la tabla y en el manifiesto (acepta NULL) pero ya no define dueño: varios profesores pueden tener estudiantes en el mismo curso. El curso se crea una sola vez por nivel/modalidad en la pantalla **Niveles y Cursos** (global: lista todos los cursos y matricula estudiantes de cualquier profesor; los botones "Cursos" de Profesores solo navegan a `/levels`). Los **niveles son de solo lectura** en esa pantalla: son los 10 niveles por defecto y el formulario de curso los toma de la tabla `level`, sin CRUD de niveles en la UI. `setCursoActive(id)` cierra solo los activos del mismo nivel+modalidad. El **nivel** del curso es solo de referencia: el nivel real lo lleva cada estudiante (`student.level`).
- **El curso es la generación; el nivel vive en el estudiante.** `curso.level` queda solo como nivel de referencia (lo que pide el formulario al crear). Lo que manda es `student.level`: dos profesores del mismo "Curso Adolescentes 2026 - 2028" pueden llevar 4to y 6to a la vez. El nombre del curso se deriva de modalidad + años (`_autoName` en `levels_courses_page.dart`, p. ej. «Curso Adolescentes 2026 - 2028») y por eso la modalidad ya no se repite en la línea de info de cada curso ni en los desplegables de curso; `_backfillCursoNames()` en `database.dart` renombra los cursos con el formato viejo al arrancar y re-sella `updated_at` para sincronizarlo. **Cambiar el nivel de un estudiante ya NO lo mueve de curso**: `_edit()` de `students_page.dart` solo re-resuelve el curso si cambió la modalidad, y el desplegable de curso del modal filtra por modalidad (no por nivel).
- **Fijar nivel / Promover** (`levels_courses_page.dart`): por cada curso, "Nivel del grupo" fija el nivel de un subconjunto (opcionalmente filtrado por profesor) y "Promover al siguiente nivel" salta al siguiente de la tabla `level`. Ambos abren un diálogo con vista previa de cuántos estudiantes cambian y escriben vía `setStudentsLevel(ids, level)` (`database.dart`), que reinicia `level_started_at` con la fecha de hoy.
- **Aviso de cadencia (`level_started_at` + `level_cycle_months`).** `student.level_started_at` guarda cuándo empezó el nivel actual (se rellena desde `enrollment_date`/`created_at` y se reinicia al cambiar el nivel, tanto en `updateStudent` como en `setStudentsLevel`). El curso muestra el chip ámbar "N estudiantes por promover" cuando superan la cadencia del setting `level_cycle_months` (default 3, editable en Configuración → General → "Cadencia de niveles"). Nada se promueve solo: el profesor confirma. `level_started_at` viaja en el manifiesto de D1 (columna añadida a `schema.sql` y `sync.schema.json` de la instancia).
- **Matrícula automática por nivel.** `getActiveCursoForLevel(level, modality)` asigna el curso al crear un estudiante y al importar. Ya no se crea curso desde el modal de profesor: `createTeacherWithUser()` reutiliza el curso activo de su nivel/modalidad o lo crea una sola vez.
- **Filtros de curso globales.** En Pagos, Asistencia, Notas y Estudiantes la lista de cursos ya no se filtra por profesor; el filtro de profesor se aplica al estudiante.
- **Cobro desde la fecha de inscripción.** `enrollment_date` se captura en el modal de estudiante y en el Excel (`enrollment_date`, opcional). En Pagos, `_firstBillableMonthFor()` marca como `future` (guion) los meses anteriores al mes de inscripción y `_lastBillableIdx` cierra el año en el mes actual; un estudiante inscrito en marzo no debe enero ni febrero. Los estudiantes viejos sin fecha se rellenan desde `created_at` (`_backfillEnrollmentDates`); si tampoco hay, se factura desde enero. Además se saltan los meses excluidos (`billing_excluded_months`) y se usa `_priceForMonth(i)` para el precio por mes.
- **Filtros sin selector de Modalidad.** Como la modalidad vive en el curso (`curso.modality`) y el estudiante la hereda, las barras de filtro de Asistencia, Notas y Estudiantes usan solo **Profesor · Curso · Nivel** (la modalidad queda implícita al elegir curso). No volver a añadir el dropdown de Modalidad. El **Nivel** sí se mantiene: vive en `student.level`, no en el curso, y un mismo curso puede tener varios niveles.
- **Desplegables sin truncar.** Todos los `DropdownButtonFormField` llevan `isExpanded: true` (nunca se omiten) y los filtros de las barras no usan anchos fijos tipo `SizedBox(width: 140)`: en contenedores acotados (`AppControlGrid`/`Expanded`/columnas de diálogo) el padre decide el ancho; en `Wrap`/`Row` sin ancho fijo se envuelven en `SizedBox(width: appDropdownWidth(context, labels, style: ...))` (`app_control_layout.dart`, mide la opción más larga con `TextPainter`), así «Curso Adolescentes 2026 - 2028» se ve completo. **Nunca** dejar un `DropdownButtonFormField` con `isExpanded: false` dentro de `Wrap`/`Row`: el `InputDecorator` lanza `cannot have an unbounded width`. En móvil los filtros van en una sola fila horizontal (`AppControlRow`, desplegables de igual ancho) aunque el valor seleccionado se trunque; los filtros usan `AppDropdownField<T>` (`app_control_layout.dart`, imita a `DropdownButtonFormField` con `InputDecorator` + `DropdownButton`) que acepta `menuWidth` y `selectedItemBuilder`: el botón muestra el valor con elipsis y el menú se abre con el ancho de la opción más larga (`appDropdownWidth`) para mostrar el texto completo.
- **Selector de año acotado a los datos (incluye años futuros con estudiantes).** En Pagos va del año más antiguo con datos al año más reciente con datos (inscripciones, pagos o cursos), con las flechas deshabilitadas en los extremos; al abrir se auto-selecciona `_initialBillingYear()` (ver «Cobros y facturación»), que además recuerda el último año elegido (`payments_year`) y avanza solo al siguiente año cuando el actual ya no tiene meses cobrables (p. ej. diciembre excluido). Los meses futuros del año en curso siguen sin ser cobrables salvo el adelanto habilitado.
- **Asistencia:** solo sábados. El selector de fecha de `attendance_page.dart` es el diálogo propio `_SaturdayPickerDialog` (navegación por mes y chips únicamente con los sábados de ese mes, rango 2020–2030), no `showDatePicker`, para que no aparezcan días no lectivos; por defecto el último sábado. Modo "Reporte" con tabla mes × sábados; la tabla calcula el ancho de la columna de nombres para ocupar todo el panel en escritorio. El botón de salida del reporte depende de la plataforma: **Windows** → `Printing.layoutPdf` abre el diálogo de impresión nativo (el PDF solo vive en memoria, no se guarda archivo); **Android** → exporta el PDF a `Downloads/ELA Academy` vía `FileSaver.savePdfToDownloads()` (MethodChannel `ela_academy/files` → `MainActivity.kt`, MediaStore en API 29+, ruta pública en versiones anteriores)
- **Usuarios y profesores se eliminan solo desde la página de Usuarios.** `deleteAppUser()` borra el usuario y, si tiene `teacher_id`, también el profesor (`deleteTeacher()`: hard delete + tombstone). La UI bloquea la eliminación si el profesor tiene estudiantes asignados (`countStudentsForTeacher()`); hay que reasignarlos primero. Los cursos ya no bloquean porque no pertenecen al profesor. La página de Profesores ya no tiene botón de eliminar: si solo se borrara el usuario, `initAuth()` recrearía la cuenta al siguiente arranque porque el profesor seguiría existiendo
- **Diálogos con `TextEditingController`: nunca se liberan tras `await showDialog`.** El `Future` del diálogo se completa al hacer `pop`, pero la ruta sigue animándose y reconstruyendo sus campos; liberarlos ahí lanza `A TextEditingController was used after being disposed`. Se envuelve el contenido en `_ControllerDisposer` (StatefulWidget que libera en su `dispose()`), como en `_showFormDialog()` de `teachers_page.dart`
- PaymentsPage full Tauri parity: SplitLayout, fine calc, expense CRUD, multi-month payments, bulk exemption, per-month price overrides y meses excluidos (`BillingConfig`), card rápida al tocar la fila de un mes pagable
- Build scripts spawn each option in a new console window
- **Certificate generation:** Per-student PPTX built with `archive` 3.6.1 (ZipDecoder/ZipEncoder); placeholders `[[KEY]]` or `((KEY))` (`nombre|nota|nivel|profesor|fecha`) replaced per-page at the XML level, preserving layout
- **archive gotchas:** `ArchiveFile.isFile == true` means a regular file (directories are `false`); `Archive.files` is an unmodifiable `UnmodifiableListView` — use `Archive.addFile()`/`removeFile()`, never `files.add()`/`remove()`
- **Placeholder replacement:** PowerPoint often splits a placeholder across several `<a:t>` runs (e.g. `[[`+`Profesor`+`]]`). `_replacePlaceholders` iterates each `<a:p>`, joins run text to detect placeholders, then writes values back in-place per `<a:t>` (empty extra runs) so line breaks/`<a:br/>`/run formatting are preserved
- **Sync implementation:** `SyncStateNotifier` via Riverpod, debounced auto-sync on every data mutation, D1 push/pull con cursores y tombstones, conflict resolution por `updated_at`, sync indicator in topbar
- **Backups manuales:** pestaña "Respaldos" en Configuración; exporta con `VACUUM INTO` a `Documents/ELA Academy/Backups` e importa tablas seleccionables desde cualquier `.db` (incluye mapeo legacy `estudiante` → `student`)
- **Icono de la app (launcher, ventana Linux y marca del shell).** Fuente: `assets/icons/ELA Academy.png` (birrete + libro abierto en colores de Google sobre blanco). `assets/icons/favicon.png` (1024×1024) se genera desde ahí y lo usan `AppBrandMark`, login, bienvenida, info y la ventana Linux; Android/Windows se regeneran con `dart run flutter_launcher_icons` (config en `pubspec.yaml`: fondo adaptativo `#FFFFFF`, `adaptive_icon_foreground_inset: 16`). El logo de recibos (`settings['receipt_logo']` / `assets/receipt/ela_emblem.png`, generado desde `assets/receipt/Receipt Logo.jpeg`) es independiente. Los iconos anteriores están en `assets/icons/Past/`.
- **Tipografía y logo del recibo.** El nombre de la academia usa `PlayfairDisplay` (Black 900, negro puro, 34 px; ciudad en Bold 700, 20 px) empaquetada en `assets/fonts/` y declarada en `pubspec.yaml` (no depender de fuentes del sistema como Papyrus). El logo del recibo se dibuja a 108×108 en la cabecera (`_buildHeader`/`_buildLogo` en `receipt_template.dart`).
- **Emojis a color en textos dinámicos.** `AppTheme._fontFallback` (expuesto como `AppTheme.fontFallback`) incluye primero fuentes de texto (`Segoe UI`, `SF Pro Text`, `Roboto`, `Noto Sans`, `DejaVu Sans`, `Liberation Sans`, `sans-serif`) y **al final** las de emoji (`Noto Color Emoji`, `Segoe UI Emoji`, `Apple Color Emoji`, `Twemoji Mozilla`, `EmojiOne Color`, `Android Emoji`). El badge de WhatsApp del topbar y la sección de cliente del overlay usan `AppTheme.fontFallback`. El orden es obligatorio: si una fuente de emoji queda antes que una de texto disponible (p. ej. en Linux sin `Segoe UI`/`Roboto`), Flutter toma de ella espacios/dígitos y el texto se ve muy espaciado; y sin ellas los emojis salen en blanco y negro.
- **Historial de recibos enviados (local).** Tabla local `receipt_history` (no está en `D1TableSpec`, no se sincroniza) con `student_name`, `amount`, `sent_at` ISO y `channel` (`whatsapp` o `print`). Se registra con `logReceiptSent()` desde: cola de WhatsApp de escritorio al confirmar envío (`whatsapp_provider.dart`, `_processNext`), envío/compartir en Android (`_sendAndroidReceipt` en `payments_page.dart`) e impresión exitosa (`ReceiptTemplate.printReceipt`). El panel «Recibos enviados» de Inicio (solo con acceso a Pagos) muestra nombre, monto y fecha/hora exacta (`formatExactDateTime`), con selector `AppDropdownField` de últimos 50/80/100 (`getReceiptHistory(limit:)`); se recarga por `dataChangeCallbacks`.
- **Configuración → logo de recibos y Precio especial.** El logo editable en Configuración es `settings['receipt_logo']` (solo recibos); si está vacío se usa `assets/receipt/ela_emblem.png` (escudo). El logo de la app (`settings['logo']`, launcher/sidebar vía `LogoStore`) no se toca. `ReceiptTemplate`/`ReceiptTemplateMulti` aceptan `logoDataUrl`; `ReceiptRenderer.renderToPng` y los modales de recibo lo leen de `receipt_logo`. La fila «Precio especial» muestra 12 `FilterChip` (resaltados los meses con override; tocarlos selecciona el mes para editarlo) además del dropdown y `_PriceInput`. `_fieldWithAction` usa `Row` con `Expanded` para dejar los botones Guardar siempre a la derecha. El visor de recibo (`receipt_viewer.dart`) es un modal con cabecera degradada, botón de cerrar, fondo decorado, marco tipo papel y pie para acciones; `showReceiptViewer` acepta `eyebrow` y `hint` para reutilizarse (el preview del logo en Configuración lo abre al tocarlo, con zoom y escudo por defecto).

## Firma y actualización Android (regla obligatoria)

- **Nunca publicar un APK firmado en debug.** El release debe firmarse con la
  misma keystore release que las versiones ya instaladas; si cambia la firma,
  Android rechaza la actualización con «app not installed». Flutter escribe
  `android/key.properties` y su copia `android/app/key.properties`; Wails usa
  `ANDROID_KEYSTORE_FILE`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` y
  `ANDROID_KEY_PASSWORD`, y solo usa `signingConfigs.debug` si no hay keystore.
- **Verificación automática.** El workflow de release (`.github/workflows/compass-release.yml`,
  plantilla `internal/tasks/ci_workflow.go` en Compass Go) y los scripts
  locales de release deben ejecutar `apksigner verify --print-certs` sobre cada
  `dist/*.apk` y fallar si aparece `CN=Android Debug` con
  `ANDROID_KEYSTORE_BASE64` configurado. Los cuatro secretos
  `ANDROID_KEYSTORE_*` deben estar en GitHub Actions.
- **Actualizador Android.** Antes de descargar, reutilizar el APK en caché si
  coinciden tamaño y `sha256`. Si falta el permiso «Instalar apps
  desconocidas», guardar el APK pendiente, abrir Ajustes y devolver
  `needs_permission`; en `onResume`, si el permiso ya está concedido, relanzar
  el instalador automáticamente con ese archivo sin volver a descargarlo.

<!-- compass-go:begin -->
## Compass Go (herramienta del entorno)

Los builds, releases y tareas de desarrollo de este proyecto se lanzan
con Compass Go. Si algo falla en un build o en una tarea, revisa el codigo
de Compass **antes** de culpar a este proyecto.

- Raíz de Compass: `/mnt/coding/Mis Proyectos/ELA Academy` (variable `COMPASS_HOME`).
- Documentación completa y mapa de código: `/mnt/coding/Mis Proyectos/ELA Academy/AGENTS.md`.
- Entrypoint GUI: `/mnt/coding/Mis Proyectos/ELA Academy/cmd/compass-web/main.go`.
- Puente Go/UI: `/mnt/coding/Mis Proyectos/ELA Academy/internal/webui`.
- Tareas por plataforma: `/mnt/coding/Mis Proyectos/ELA Academy/internal/tasks`.

**Empaquetado Wails v3 en Linux (fallo conocido):**
- `build/linux/Taskfile.yml` debe entrecomillar `"{{.ROOT_DIR}}"` en `-out`, `-builddir`,
  `-outputdir`, `mkdir -p`, etc. Si la ruta del proyecto tiene espacios (p. ej.
  `Mis Proyectos`), `wails3 tool package` recibe argumentos partidos y sale con
  codigo 0 sin generar el `.deb`/`.rpm`/`.AppImage`.
- `build/linux/nfpm/nfpm.yaml` no debe referenciar `*.exe` (ni en `name`, ni en
  `contents.src`/`dst`, ni en el `.desktop`): el binario Linux es `bin/<APP_NAME>`.
  Compass Go repara ambos automaticamente antes de empaquetar
  (`ensureWailsLinuxPackaging` en `internal/tasks/wails_linux_fix.go`).

**Reglas universales de identidad y carpetas de la app:**
- Identificador de la app: `com.keimerlabs.<nombre-de-la-app>`
  (p. ej. `com.keimerlabs.gympro`).
- Las carpetas de datos, base de datos, logs e instalacion usan el **nombre
  visible de la app** (p. ej. `GymPro`, `ELA Academy`), nunca el identificador
  inverso (`com.keimerlabs.gympro`) ni un slug. Si existen instalaciones
  previas con el identificador como carpeta, migrar sus datos automaticamente
  a la carpeta con el nombre de la app.
- En Windows el instalador instala en `C:\Program Files\<App>` (sin carpeta
  de compania) y en modo usuario en `%LOCALAPPDATA%\Programs\<App>`. Los
  datos van a `%APPDATA%\<App>` y `%LOCALAPPDATA%\<App>`. En Wails, corregir
  `build/windows/nsis/project.nsi` para no incluir `${INFO_COMPANYNAME}` en
  `InstallDir`.

Este bloque lo gestiona Compass; editalo solo dentro de los marcadores.
<!-- compass-go:end -->
