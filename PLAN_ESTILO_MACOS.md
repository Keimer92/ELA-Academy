# Rediseño visual estilo macOS

## Context
El usuario quiere una UX más moderna y estilizada con estética macOS: no le gustan los acentos actuales, pide **modo sistema / claro / oscuro** con acentos apropiados para cada modo, y botones, formularios, modales, dropdowns, etc. con look macOS.

Hoy el sistema acopla color + modo en 18 temas (`indigo-light`…`slate-dark`), tiñe el fondo con el color del tema, sólo define 5 component themes y no tiene tipografía ni `ThemeMode.system`. La app corre en Windows ( Flutter 3.38, Material 3, Riverpod, go_router) con ~12.766 líneas de UI en 17 páginas.

**Decisiones confirmadas con el usuario:**
1. **Un color, dos tonos** — se elige un acento; claro usa un tono oscuro, oscuro usa un tono claro. Sin setting separado por modo.
2. **Paleta macOS** — 9 acentos nuevos, reemplazando los 18 temas.
3. **Look macOS centralizado** — mantener MaterialApp; lograr la estética casi enteramente en `ThemeData`. NO migrar a Cupertino (se vería ajeno en Windows y obligaría a reescribir toda la app).

## Decisiones de diseño
- Mantener API pública de `AppTheme` (`id`, `label`, `light`, `dark`, `lightTheme`, `darkTheme`, `allThemes`) para que `app.dart` no cambie y minimizar riesgo.
- **Fondos neutros, no teñidos** (clave del look macOS): claro `#FFFFFF` superficie / `#F5F5F7` fondo; oscuro `#1C1C1E` superficie / `#111113` fondo. El acento tiñe controles, no el background.
- Pares de tonos **elegidos a mano** (no derivación HSL en runtime): contraste determinista y legible en ambos modos.
- Default de instalación nueva: **`ThemeMode.system`**.
- Reutilizar la key de setting `theme` como id de acento (no agregar key nueva → no tocar whitelist de sync ni esquema).

## Archivos a modificar

### `lib/ui/themes/app_theme.dart` (núcleo)
- `allThemes` pasa de 18 temas a **9 acentos** con ids sin sufijo:
  `blue` (Azul), `purple` (Púrpura), `pink` (Rosa), `red` (Rojo), `orange` (Naranja), `yellow` (Ámbar), `green` (Verde), `graphite` (Grafito), `slate` (Pizarra). Cada uno con `light`/`dark` = tonos del acento curados a mano (azul macOS `#007AFF` claro / `#0A84FF` oscuro, etc.).
- `_buildTheme`: reemplazar el `switch(id)` de 18 casos por dos constantes de superficie según brightness. `primary = isDark ? dark : light`. `ColorScheme.fromSeed(seedColor: primary, brightness, surface)` + `copyWith(surfaceTint: Colors.transparent)`.
- Eliminar variables `sidebar*` sin uso (o usarlas en `navigationRailTheme`).
- Agregar **todos** los component themes con estética macOS (siempre tipos `*ThemeData` de Material 3):
  - `textTheme`: fuente del sistema (`Segoe UI Variable` / `Segoe UI` en Windows, fallback `SF Pro Display`/`.SF NS`), escalas 12/13/14/16/20/24, pesos 400/500/600/700.
  - `dialogTheme` + `bottomSheetTheme`: radio 14, borde sutil, elevación ~0, fondo de superficie.
  - `elevatedButtonTheme` / `filledButtonTheme` / `outlinedButtonTheme` / `textButtonTheme`: radio 7, borde 1px sutil, padding compacto, sin elevación agresiva, color de acento.
  - `iconButtonTheme`, `segmentedButtonTheme`, `inputDecorationTheme` (fondo neutro, foco con acento, radio 7), `dropdownMenuTheme`, `cardTheme` (radio 10-12, borde sutil).
  - `dataTableTheme` (encabezados neutros), `switchTheme` / `checkboxTheme` / `radioTheme` (color de acento), `progressIndicatorTheme`, `tooltipTheme`, `snackBarTheme`, `dividerTheme`, `listTileTheme`, `chipTheme`, `tabBarTheme`, `popupMenuTheme`, `navigationRailTheme`, `appBarTheme`, `floatingActionButtonTheme`.
  - `ConfirmDialog` ya usa `colorScheme.error`, sigue funcionando sin cambios.

### `lib/ui/themes/theme_provider.dart`
- Defaults: `themeModeProvider` → `ThemeMode.system`, `activeThemeProvider` → acento `blue`.
- `themeInitProvider`: leer `theme` (default `blue`) y `theme_mode` (default `system`); mapear `system|light|dark`.
- Normalizar ids legacy sin escribir en DB: `indigo*`→`blue`, `ocean*`→`blue`, `teal*`→`green`, `forest*`→`green`, `sunset*`→`orange`, `amber*`→`yellow`, `lavender*`→`purple`, `rose*`→`pink`, `slate*`→`slate`. Así una instalación existente no se queda sin tema.

### `lib/router/app_router.dart` (`_showThemePicker`, ~617-699)
- Reemplazar el grid de 18 temas por:
  - **Segmentado** Sistema / Claro / Oscuro → escribe `theme_mode` (`system`/`light`/`dark`) y setea `themeModeProvider`.
  - **Grilla de 9 acentos** (muestras de tono claro y oscuro) → escribe `theme` y setea `activeThemeProvider`.
- Ya no derivar el modo del sufijo del id.

### `lib/ui/components/*.dart` (ajuste puntual)
- `confirm_dialog.dart`, `sync_history_dialog.dart`, `whatsapp_topbar_button.dart`: reemplazar hex duros / `Colors.grey.shade300` por `colorScheme.onSurface`/`outline` con opacidad donde peleen con el tema oscuro.

### Pasada acotada a colores hardcodeados (sólo los más repetidos)
- `0xFF64748b` (×11), `0xFF1e293b` (×10), `0xFF22c55e` (×4) en los 5 archivos grandes (`payments`, `students`, `general`, `teachers`, `grades`) → `colorScheme.onSurface`/`outline` con opacidad, para que el texto siga legible en oscuro. No reescribir estilos por página masivamente.

### Sin cambios
- `lib/app.dart` — hereda el default system; la API de `AppTheme` se mantiene.
- `lib/services/d1_sync.dart` — se reutiliza `theme`/`theme_mode`, ambos ya local-only.
- `pubspec.yaml` — sin fuentes nuevas (se usa fuente del sistema, sin dependencias).

## Plan en la raíz del proyecto
Antes de tocar código, copiar este plan a `D:\Mis Proyectos\Flutter\ELA Group\PLAN_ESTILO_MACOS.md` para que quede versionado junto al proyecto.

## Orden de implementación
1. `app_theme.dart`: 9 acentos, superficies neutras, textTheme y todos los component themes.
2. `theme_provider.dart`: defaults system, parseo de `system`, aliases legacy.
3. `_showThemePicker` en `app_router.dart`: segmented + grilla de acentos.
4. Componentes compartidos y pasada acotada a hex duros.
5. Verificación.

## Verificación
- `flutter analyze` → **0 issues** (cuidado con tipos `*ThemeData`, `unused_local_variable` y `use_build_context_synchronously`).
- `flutter build windows --debug` con la app cerrada; si se compila release fuera de Compass, antes `compass-go.exe -p "<ruta>" -t whatsapp`.
- `flutter run -d windows` y checklist visual:
  - Cambiar el modo del Windows → la app lo sigue (modo sistema).
  - Alternar Sistema/Claro/Oscuro en el picker.
  - Probar los 9 acentos en claro y oscuro (contraste de texto botones/encabezados).
  - Revisar formulario (foco, dropdown, switch/checkbox), diálogo de confirmación, tabla, snackbar, NavigationRail y el modal de tema.
- Confirmar que cambiar tema no genera pushes a D1 (settings local-only).

## Riesgos y mitigación
- **Colores hardcodeados** que el tema no alcanza → pasada a los hex más repetidos; iterar si se detectan textos ilegibles en oscuro.
- **Material 3 ignora estilos legacy** → usar los tipos `*ThemeData` correctos en cada property.
- **Fonts**: SF Pro no existe en Windows → `fontFamilyFallback` con Segoe UI.
- **Parpadeo inicial**: `themeInitProvider` es async → minimizado con default system y la misma pantalla de loading.
