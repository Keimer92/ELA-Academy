# Usuarios actuales del inicio de sesión

Usuarios activos en la base de datos local (`ela_academy.db`) al 2026-12-24.

| # | Nombre | Usuario | Rol | Profesor | Contraseña |
|---|---|---|---|---|---|
| 1 | Melida Alduvin | `Melida Alduvin` | Staff | Sí | No disponible (hash SHA-256) |
| 2 | Julissa | `Julissa` | Staff | Sí | No disponible (hash SHA-256) |
| 3 | Carlos Guido | `Carlos Guido` | Administrador | Sí | No disponible (hash SHA-256) |
| 4 | Alder Sandoval | `Alder Sandoval` | Administrador | No | No disponible (hash SHA-256) |
| 5 | Pedro Barrera | `Pedro Barrera` | Administrador | Sí | `keimer00` |
| 6 | Carlos Sandoval | `Carlos Sandoval` | Administrador | Sí | No disponible (hash SHA-256) |

## Notas

- El campo **Usuario** es el valor exacto que se escribe en el inicio de sesión (respetando mayúsculas y espacios).
- Las contraseñas se guardan en la base de datos únicamente como **hash SHA-256**, por lo que no se pueden recuperar desde la app ni desde la base de datos.
- La única contraseña en texto plano disponible es la de **Pedro Barrera** (`keimer00`), tomada del archivo `Contraseñas Teachers.txt`.
- Si necesitas recuperar el acceso de los demás usuarios, un **Administrador** puede restablecer su contraseña desde **Miembros → Editar miembro → Contraseña** (no pide la contraseña anterior).
- Este archivo contiene credenciales: no lo compartas ni lo publiques en repositorios públicos.
