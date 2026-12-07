# Mostrar-Arbol

> Este documento es la especificación y el manual de uso. Describe el comportamiento actual de `lib/Mostrar-Arbol.ps1`.

`Mostrar-Arbol` muestra la estructura de una carpeta en forma de árbol, con un ícono por tipo de archivo. Recorre todas las subcarpetas, puede filtrar por nombre de archivo y omitir carpetas o archivos por nombre.

| Dato | Valor |
| --- | --- |
| Archivo | `lib/Mostrar-Arbol.ps1` |
| Función | `Mostrar-Arbol` |
| Alias | `ma`, `arbol` |
| Alcance | La carpeta indicada y todas sus subcarpetas, sin límite de profundidad |
| Salida | Texto por la canalización (`Write-Output`): se puede redirigir a un archivo |
| Compatibilidad | Windows PowerShell 5.1 y PowerShell 7 |

## Uso rápido

1. Árbol de la carpeta actual:

   ```powershell
   ma
   ```

   ```text
   ├── 📄 debug.log
   ├── 📁 docs
   │   └── 📝 guia.md
   └── 📁 src
       ├── 📜 app.py
       └── 📁 deep
           └── 📜 util.py
   ```

2. Solo los archivos Python, con las carpetas que los contienen:

   ```powershell
   ma *.py
   ```

   ```text
   └── 📁 src
       ├── 📜 app.py
       └── 📁 deep
           └── 📜 util.py
   ```

3. Omitir carpetas por nombre:

   ```powershell
   ma -e .venv, node_modules
   ```

4. Guardar el árbol en un archivo:

   ```powershell
   ma > arbol.txt
   ```

## Parámetros

| Parámetro | Alias | Posición | Por defecto | Descripción |
| --- | --- | --- | --- | --- |
| `-Ruta` | | 0 | `.` | Carpeta base del árbol. |
| `-Filtro` | | 1 | `*` | Patrón de nombre de archivo (ej. `*.py`, `*3D*`). |
| `-Excluir` | `-e` | | *(vacío)* | Nombres exactos de carpetas o archivos a omitir. Acepta una lista y entrada por canalización. |
| `-Gitignore` | `-g` | | | Agrega a las exclusiones las líneas del `.gitignore` de `-Ruta` (ver [Limitaciones](#limitaciones)). |
| `-Help` | `-h` | | | Muestra la ayuda. |
| `-Prefijo` | | | `""` | Uso interno de la recursión: sangría de cada nivel. No se usa a mano. |

## Comportamiento

| ID | Regla |
| --- | --- |
| S1 | Recorre `-Ruta` y todas sus subcarpetas, sin límite de profundidad. |
| S2 | Incluye archivos y carpetas ocultos. |
| S3 | En cada nivel ordena los elementos por nombre, mezclando carpetas y archivos. |
| S4 | Cada línea tiene la rama (`├──`, o `└──` para el último elemento del nivel), el ícono y el nombre. Los niveles se sangran con `│` y espacios, o solo con espacios bajo un último elemento. |
| S5 | Si `-Ruta` contiene `*` o `?`, se toma como filtro y la ruta pasa a ser la carpeta actual. Así `ma *.py` equivale a `ma . *.py`. |
| S6 | Con un filtro distinto de `*`, solo se muestran los archivos que coinciden (`-like`, sin distinguir mayúsculas). |
| S7 | Con un filtro distinto de `*`, una carpeta solo se muestra si contiene, en cualquier nivel, al menos un archivo que coincide. |
| S8 | `-Excluir` omite todo elemento, carpeta o archivo, cuyo nombre sea **exactamente** uno de los indicados, en cualquier nivel. Una carpeta excluida no se recorre. |
| S9 | `-Gitignore` lee el `.gitignore` de `-Ruta` (solo ese, no los de subcarpetas). Ignora líneas vacías y comentarios (`#`), quita la `/` final y agrega cada línea a las exclusiones de S8. |
| S10 | El ícono depende de la extensión, sin distinguir mayúsculas (ver [Íconos](#íconos)). Las carpetas usan 📁 y las extensiones desconocidas, 📄. |
| S11 | Si `-Ruta` no existe, no muestra nada y no da error. |
| S12 | `-Help` muestra la ayuda y no recorre nada. |

## Íconos

| Ícono | Extensiones |
| --- | --- |
| 📁 | Carpetas |
| 📄 | `.txt` y cualquier extensión no listada |
| 📝 | `.md` |
| 📖 | `.pdf` |
| 📘 | `.doc`, `.docx` |
| 📊 | `.csv`, `.xls`, `.xlsx`, `.xlsm` |
| 📽️ | `.ppt`, `.pptx` |
| 📜 | `.bat`, `.c`, `.cpp`, `.java`, `.m`, `.ps1`, `.py`, `.sh` |
| 🌐 | `.css`, `.html`, `.js`, `.php` |
| ⚙️ | `.cfg`, `.dll`, `.exe`, `.ini`, `.json`, `.xml`, `.yaml`, `.yml` |
| 🗄️ | `.db`, `.sql` |
| 🖼️ | `.bmp`, `.gif`, `.ico`, `.jpeg`, `.jpg`, `.png`, `.tiff` |
| 🎨 | `.ai`, `.psd`, `.svg` |
| 🎬 | `.avi`, `.mkv`, `.mov`, `.mp4` |
| 🎵 | `.flac`, `.mp3`, `.wav` |
| 📦 | `.7z`, `.gz`, `.rar`, `.tar`, `.zip` |
| 📐 | `.dwg`, `.dxf` |
| 🧊 | `.jt`, `.obj`, `.step`, `.stl`, `.stp` |
| 🔑 | `.key` |

Para agregar una extensión, editar el catálogo `$Iconos` en `lib/Mostrar-Arbol.ps1`.

## Ejemplos

| Comando | Resultado |
| --- | --- |
| `ma` | Árbol completo de la carpeta actual. |
| `ma C:\proyectos\web` | Árbol completo de otra carpeta. |
| `ma *3D*` | Solo archivos con "3D" en el nombre y sus carpetas. |
| `ma . *.pdf -e respaldo` | PDFs de la carpeta actual, sin entrar en `respaldo`. |
| `'.venv', 'dist' \| ma` | Exclusiones por canalización. |
| `ma -g` | Aplica el `.gitignore` de la carpeta actual (con las limitaciones de abajo). |
| `ma > arbol.txt` | Guarda el árbol en un archivo de texto. |

## Limitaciones

Comprobadas sobre el código actual:

- **`-Gitignore` no entiende comodines.** Cada línea se compara con el nombre exacto: `*.log` no excluye `debug.log`.
- **`-Gitignore` no quita la `/` inicial.** La regex `'^\+/'` busca `+/` en lugar de `/`, así que `/dist/` queda como `/dist` y no excluye la carpeta `dist`. Sí funcionan `dist` y `dist/`.
- **`-Gitignore` no soporta negaciones (`!`) ni rutas** como `src/build`.
- **`-Excluir` compara solo nombres**, no rutas: `-e build` omite todas las carpetas `build` del árbol.
- Con filtro (S7), una carpeta puede aparecer vacía si sus únicos archivos coincidentes están dentro de una subcarpeta excluida.
- En carpetas grandes con filtro, el chequeo de S7 vuelve a recorrer cada subcarpeta y puede ser lento.

## Anexo: requerimiento original

Pedido inicial:

> Muestra el arbol de directorios a fondo. Hacer esta función en Powershell
> Puede tener filtro por tipo de archivos

Ejemplos de uso del pedido original:

> `Mostrar-Arbol`
> `Mostrar-Arbol *3D*`

El primer borrador del código quedó en el historial de git (commit `2690851`, `spec/Mostrar-Arbol.md`). Después se agregaron `-Excluir`, `-Gitignore`, `-Help`, la inclusión de ocultos y el catálogo de íconos ampliado.
