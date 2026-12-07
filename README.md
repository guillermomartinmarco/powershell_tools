# Utilidades de PowerShell

Colección de funciones personales para la consola de PowerShell. Se cargan solas al abrir la consola y cada una tiene un alias corto.

## Utilidades

| Función | Alias | Qué hace | Estado |
| --- | --- | --- | --- |
| [Mostrar-Arbol](#mostrar-arbol) | `ma`, `arbol` | Muestra el árbol de directorios con íconos por tipo de archivo. | Estable |
| [Convert-DocToDocx](#convert-doctodocx) | `doc2docx` | Convierte los `.doc` de la carpeta actual a `.docx`. | Estable |
| [Digital-File-Signatures](#digital-file-signatures) | `dfs` | Detecta archivos modificados, renombrados o eliminados mediante huellas SHA-256. | Estable |

## Instalación

Ejecutar una vez, desde la consola donde se quieran usar las utilidades:

```powershell
. C:\U\powershell\init.ps1
```

`init.ps1` crea el perfil (`$PROFILE`) si no existe y agrega esta línea, para que las utilidades se carguen en cada consola nueva:

```powershell
# Cargar entorno personalizado de PowerShell
. "C:\U\powershell\init.ps1"
```

| Consola | Perfil |
| --- | --- |
| Windows PowerShell 5.1 | `Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1` |
| PowerShell 7 (`pwsh`) | `Documents\PowerShell\Microsoft.PowerShell_profile.ps1` |

Cada consola usa su propio perfil: hay que ejecutar `init.ps1` una vez en cada una. Para ver el perfil de la consola actual: `$PROFILE`.

## Cómo funciona

| Archivo | Función |
| --- | --- |
| `init.ps1` | Se asegura de estar en `$PROFILE` y llama a `load.ps1`. |
| `load.ps1` | Hace dot-source de **todos** los `lib\*.ps1`, registra las funciones detectadas y crea los alias de `$DiccionarioAlias`. |
| `unload.ps1` | Elimina de la sesión las funciones y los alias cargados. |

Recargar en la sesión actual después de un cambio:

```powershell
. C:\U\powershell\load.ps1
```

## Estructura del repositorio

```text
powershell/
├── init.ps1      # Arranque e inyección en $PROFILE
├── load.ps1      # Carga de funciones y alias
├── unload.ps1    # Descarga de funciones y alias
├── lib/          # Una utilidad por archivo: lib/<Nombre>.ps1
├── spec/         # Especificación y manual de cada utilidad: spec/<Nombre>.md
└── tests/        # Tests de Pester: tests/<Nombre>.Tests.ps1
```

## Tests

Los tests usan Pester 3.4 (viene con Windows) y corren en 5.1 y en 7:

```powershell
Invoke-Pester .\tests
```

## Agregar una utilidad nueva

1. Escribir la especificación en `spec\<Nombre>.md`: qué hace, parámetros, reglas y ejemplos.
2. Crear `lib\<Nombre>.ps1` con todo el código **dentro de una `function <Nombre>`**. El código suelto se ejecuta al abrir la consola, y un `exit` la cerraría.
3. Opcional: agregar un alias en `$DiccionarioAlias` de `load.ps1`.
4. Agregar la utilidad a la tabla [Utilidades](#utilidades) y una sección breve en este README.
5. Recargar: `. C:\U\powershell\load.ps1`.

## Mostrar-Arbol

Alias: `ma`, `arbol`

Muestra el árbol de directorios con íconos por tipo de archivo.

| Parámetro | Descripción |
| --- | --- |
| `-Ruta` | Carpeta base. Por defecto, la actual. |
| `-Filtro` | Muestra solo los archivos que coinciden (ej. `*.py`). |
| `-Excluir`, `-e` | Nombres o patrones de carpetas o archivos a omitir (ej. `-e .venv, '*.log'`). |
| `-Gitignore`, `-g` | Excluye los nombres y patrones del `.gitignore` de la ruta. |
| `-Help`, `-h` | Muestra la ayuda. |

```powershell
ma -e .venv, .vscode
ma *.pdf
ma -g
```

Especificación completa, íconos y limitaciones: [spec/Mostrar-Arbol.md](spec/Mostrar-Arbol.md).

## Convert-DocToDocx

Alias: `doc2docx`

Convierte todos los `.doc` de la carpeta actual a `.docx`. Usa `wordconv.exe` de Office si está instalado y, si no, Word por COM (cierra las instancias abiertas de Word).

| Parámetro | Descripción |
| --- | --- |
| `-Overwrite` | Sobrescribe los `.docx` existentes. |
| `-DeleteSource` | Borra los `.doc` convertidos correctamente. |

```powershell
cd C:\ruta\con\docs
doc2docx -Overwrite
```

## Digital-File-Signatures

Alias: `dfs`

Calcula la huella SHA-256 de cada archivo de la carpeta actual, o de todo el árbol, y la guarda en el archivo oculto `.digital_file_signatures.json`. En cada ejecución detecta y registra, con fecha y hora, los archivos agregados, modificados, renombrados, movidos, eliminados y restaurados. La huella original nunca se sobrescribe. Detecta duplicados y genera reportes en pantalla y los exporta a CSV, JSON o Excel.

| Parámetro | Descripción |
| --- | --- |
| *(ninguno)* | Escanea, registra los eventos y guarda el `.json`. |
| `-Recurse` | Todo el árbol con un único `.json` en la raíz (el modo queda guardado). |
| `-PerFolder` | Con `-Recurse`: un `.json` en cada carpeta. |
| `-Status` | Reporte de archivos y cambios pendientes, sin modificar el `.json`. |
| `-Detail <nivel>` | Reporte `Summary`, `Files`, `Hashes` o `History`, sin modificar el `.json`. |
| `-Name`, `-Since` | Filtran el reporte por nombre o ruta y por fecha de los eventos. |
| `-Duplicates` | Agrega los grupos de archivos con el mismo contenido y el espacio recuperable. |
| `-Export <archivo>` | Exporta el reporte a `.csv`, `.json` o `.xlsx`. |
| `-Help`, `-h` | Muestra la ayuda. |

```powershell
cd C:\ruta\a\controlar
dfs -Recurse                                     # crea la línea base de todo el árbol
dfs                                              # registra los cambios (recuerda el modo)
dfs -Status                                      # reporte sin guardar nada
dfs -Detail History -Export C:\reportes\h.xlsx   # historial a Excel
dfs -Duplicates                                  # archivos con el mismo contenido
```

Exportar a `.xlsx` requiere el módulo `ImportExcel`, que se instala sin permisos de administrador. Cada consola tiene su propia carpeta de módulos, así que hay que ejecutarlo una vez en Windows PowerShell 5.1 y otra en `pwsh`:

```powershell
Install-Module ImportExcel -Scope CurrentUser
```

Especificación completa, formato del `.json` y limitaciones: [spec/Digital-File-Signatures.md](spec/Digital-File-Signatures.md).
