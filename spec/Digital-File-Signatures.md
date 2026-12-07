# Digital-File-Signatures

> Este documento es la especificación y el manual de uso. Tests: `tests/Digital-File-Signatures.Tests.ps1`.

`Digital-File-Signatures` detecta si los archivos de una carpeta, y opcionalmente de todas sus subcarpetas, fueron modificados, renombrados, movidos o eliminados. Calcula la huella SHA-256 de cada archivo, guarda la primera huella como referencia en un archivo oculto `.digital_file_signatures.json` y, en cada ejecución, registra con fecha y hora todo cambio que encuentre. También detecta archivos duplicados, genera reportes en pantalla y los exporta a CSV, JSON o Excel.

| Dato | Valor |
| --- | --- |
| Archivo | `lib/Digital-File-Signatures.ps1` |
| Función | `Digital-File-Signatures` |
| Alias | `dfs` |
| Alcance | La carpeta actual; con `-Recurse`, todo el árbol |
| Algoritmo | SHA-256 (`Get-FileHash`) |
| Compatibilidad | Windows PowerShell 5.1 y PowerShell 7 |
| Dependencia opcional | Módulo `ImportExcel`, solo para exportar `.xlsx` |

## Uso rápido

1. Ubicarse en la carpeta a controlar:

   ```powershell
   cd C:\ruta\a\controlar
   ```

2. Crear la línea base. Elegir un modo:

   ```powershell
   dfs                       # solo esta carpeta
   dfs -Recurse              # todo el árbol, un único .json en la raíz
   dfs -Recurse -PerFolder   # todo el árbol, un .json en cada carpeta
   ```

3. Ejecuciones siguientes: verifica cada archivo y registra los cambios detectados. Con un `.json` recursivo, `dfs` a secas ya recorre todo el árbol.

   ```powershell
   dfs
   ```

4. Consultar el estado **sin modificar nada**:

   ```powershell
   dfs -Status
   dfs -Detail Hashes
   ```

5. Exportar un reporte:

   ```powershell
   dfs -Detail History -Export C:\reportes\historial.xlsx
   ```

6. Buscar archivos duplicados:

   ```powershell
   dfs -Duplicates
   dfs -Duplicates -Export C:\reportes\duplicados.xlsx
   ```

## Parámetros

| Parámetro | Alias | Descripción |
| --- | --- | --- |
| *(ninguno)* | | Escanea, registra los eventos y guarda el `.json`. |
| `-Recurse` | | Recorre todo el árbol con un único `.json` en la raíz. El modo queda guardado en el `.json`. |
| `-PerFolder` | | Junto con `-Recurse`: recorre el árbol y mantiene un `.json` en cada carpeta. |
| `-Status` | | Reporte en pantalla de nivel `Files`. No escribe el `.json`. |
| `-Detail <nivel>` | | Reporte en pantalla del nivel indicado: `Summary`, `Files`, `Hashes` o `History`. No escribe el `.json`. |
| `-Name <patrón>` | | Filtra el reporte por nombre o patrón (`*.pdf`). En modo recursivo compara la ruta relativa (`Fixture\*`). |
| `-Since <fecha>` | | Filtra los eventos del reporte desde esa fecha (`2026-12-01`). |
| `-Duplicates` | | Agrega al reporte los grupos de archivos con el mismo contenido. |
| `-Export <archivo>` | | Exporta el reporte. El formato sale de la extensión: `.csv`, `.json` o `.xlsx`. |
| `-Help` | `-h` | Muestra la ayuda. |

`-Status`, `-Detail`, `-Name`, `-Since`, `-Duplicates` y `-Export` activan el **modo reporte**: el `.json` nunca se modifica. Sin `-Detail`, el nivel es `Files`.

## Comportamiento

### Escaneo

| ID | Regla |
| --- | --- |
| S1 | Sin `-Recurse`, trabaja sobre los archivos de la carpeta actual, incluidos los ocultos, sin entrar en subcarpetas. |
| S2 | Todo archivo llamado `.digital_file_signatures.json`, en cualquier nivel, se excluye del control. El `.json` se guarda con el atributo *Oculto*. |
| S3 | Si el `.json` no existe, lo crea: calcula la huella de cada archivo y registra un evento `added` por archivo. |
| S4 | Si el `.json` existe, lo lee y verifica **todos** los archivos en **cada** ejecución. |
| S5 | La huella original (`hash`) es la línea base y **nunca se sobrescribe**. La última huella observada se guarda aparte, en `currentHash`. |
| S6 | Si el contenido de un archivo cambia, se marca `modified` y se registra el evento `modified`. Si en la siguiente ejecución sigue igual de cambiado, no se repite el evento. |
| S7 | Si un archivo modificado vuelve a tener su huella original, pasa a `present` y se registra `reverted`. |
| S8 | Si un archivo registrado ya no está, se marca `missing` y se registra `missing` una sola vez. |
| S9 | Si aparece un archivo nuevo, en la misma carpeta, cuya huella coincide con la de un archivo desaparecido, se considera un **renombre**: se actualiza el nombre y se registra `renamed` con el nombre anterior. |
| S10 | Si un archivo marcado `missing` vuelve a aparecer con el mismo nombre, se registra `restored`. |
| S11 | Un archivo nuevo que no coincide con ningún desaparecido se agrega a la lista y se registra `added`. |
| S12 | Todo evento guarda en `at` la fecha y hora en que **se detectó**, en formato ISO 8601 con zona horaria. |
| S13 | El modo reporte hace el mismo análisis pero no escribe nada: el `.json` queda idéntico. Si no hay `.json`, avisa que todavía no hay línea base y no lo crea. |

### Recorrido recursivo

| ID | Regla |
| --- | --- |
| S14 | `-Recurse` recorre la carpeta actual y todas sus subcarpetas, incluidas las ocultas, con un único `.json` en la raíz. En `files[].name` guarda la ruta relativa a la raíz (`Fixture\plano.pdf`). |
| S15 | El `.json` recursivo guarda `"recurse": true`. Un `dfs` posterior sin `-Recurse` sobre ese `.json` recorre igual todo el árbol. |
| S16 | `dfs -Recurse` sobre un `.json` existente no recursivo lo convierte en recursivo: los archivos de las subcarpetas se registran como `added`. |
| S17 | Si un archivo nuevo tiene la huella de un desaparecido que estaba en **otra** carpeta, se considera un **movimiento**: se actualiza la ruta y se registra `moved` con la ruta anterior. |
| S18 | `-Recurse -PerFolder` recorre el árbol y aplica las reglas S1 a S13 en cada carpeta, cada una con su propio `.json`, no recursivo. Retoma los `.json` que ya existan. |
| S19 | Si alguna carpeta del árbol tiene un `.json` recursivo, `-PerFolder` da error y no modifica nada, para no mezclar los dos modos. Lo mismo si algún `.json` del árbol está dañado. |
| S20 | El recorrido no entra en carpetas que son enlaces simbólicos o *junctions*, para evitar ciclos. |

### Reportes

| ID | Regla |
| --- | --- |
| S21 | `-Detail` tiene cuatro niveles acumulativos: cada uno muestra lo del anterior y agrega lo suyo (ver [Niveles de reporte](#niveles-de-reporte)). `-Status` equivale a `-Detail Files`. |
| S22 | El reporte en pantalla es coloreado. Incluye los cambios pendientes: lo que una ejecución normal registraría ahora. |
| S23 | `-Name` filtra archivos y eventos cuyo nombre, o ruta relativa, coincida con el patrón. En los eventos también compara el nombre anterior. |
| S24 | `-Since` filtra los eventos cuya fecha de detección sea igual o posterior a la fecha indicada. |
| S25 | Con `-Recurse -PerFolder`, el reporte une los `.json` de todas las carpetas y muestra las rutas relativas a la carpeta actual. Las carpetas sin `.json` se informan como "sin línea base". |
| S26 | `-Export` escribe el reporte en un archivo. Si el archivo ya existe, lo reemplaza. Una extensión que no sea `.csv`, `.json` o `.xlsx` da error. |
| S27 | El `.csv` usa el separador de lista de Windows (`;` en configuración regional de español o portugués) y UTF-8 con BOM, para que Excel lo abra bien con doble clic. |
| S28 | El `.xlsx` requiere el módulo `ImportExcel` (`Install-Module ImportExcel -Scope CurrentUser`, sin permisos de administrador, una vez en 5.1 y otra en 7). Si no está instalado, da error con el comando para instalarlo y no escribe nada. |

### Duplicados

| ID | Regla |
| --- | --- |
| S29 | Dos o más archivos son **duplicados** si tienen la misma huella actual (`currentHash`). Los archivos `missing` no cuentan. Con `-PerFolder` se comparan los archivos de todas las carpetas. |
| S30 | El resumen de todos los niveles incluye los duplicados: cantidad de grupos, cantidad de archivos y espacio recuperable (el tamaño de las copias sobrantes). |
| S31 | `-Duplicates` agrega al reporte un bloque con cada grupo: su huella, el tamaño de un archivo y la lista de archivos idénticos. Los grupos se ordenan por espacio recuperable, de mayor a menor. |
| S32 | Con `-Duplicates`, la exportación incluye los grupos: una fila por archivo con `group`, `hash`, `name` y `size`. El `.xlsx` agrega la hoja `Duplicates`, el `.json` el bloque `duplicates` y el `.csv` exporta esa tabla en lugar de la del nivel. |
| S33 | `-Name` se aplica antes de agrupar: `dfs -Duplicates -Name '*.pdf'` busca duplicados solo entre los PDF. |

## Niveles de reporte

| Nivel | Pantalla | Exportación |
| --- | --- | --- |
| `Summary` | Totales por estado, cambios pendientes y duplicados. | Una fila con los totales. |
| `Files` | Lo anterior, más una línea por archivo con su estado. | Una fila por archivo: `name`, `status`. |
| `Hashes` | Lo anterior, más huella original, huella actual si difiere, tamaño y fecha de la línea base. | Una fila por archivo con todas esas columnas. |
| `History` | Lo anterior, más todos los eventos con su fecha de detección, incluidos los pendientes. | Una fila por evento: `at`, `event`, `name`, `previousName`, `hash`, `pending`. |

Contenido de cada formato de exportación:

| Formato | Contenido |
| --- | --- |
| `.csv` | La tabla principal del nivel (la columna *Exportación* de arriba). Con `-Duplicates`, la tabla de duplicados. |
| `.json` | Un objeto con `summary` y, según el nivel, `files` e `history`. Con `-Duplicates`, también `duplicates`. |
| `.xlsx` | Una hoja por bloque acumulado: `Summary`, `Files` e `History`, según el nivel. Con `-Duplicates`, también `Duplicates`. |

## Eventos

| Evento | Cuándo se registra | Estado resultante |
| --- | --- | --- |
| `added` | Aparece un archivo que no estaba en la lista. | `present` |
| `modified` | La huella actual es distinta de la última observada y de la original. | `modified` |
| `reverted` | Un archivo `modified` recupera su huella original. | `present` |
| `missing` | Un archivo de la lista ya no está. | `missing` |
| `restored` | Un archivo `missing` reaparece con el mismo nombre. | `present` o `modified` según su huella |
| `renamed` | Un archivo nuevo, en la misma carpeta, tiene la huella de uno desaparecido. | Se conserva el estado y la línea base |
| `moved` | Solo con `-Recurse`: un archivo nuevo, en otra carpeta, tiene la huella de uno desaparecido. | Se conserva el estado y la línea base |

## Formato del archivo `.digital_file_signatures.json`

```json
{
  "version": 1,
  "algorithm": "SHA256",
  "recurse": true,
  "createdAt": "2026-12-07T11:10:23.0000000-03:00",
  "lastScanAt": "2026-12-09T08:30:00.0000000-03:00",
  "files": [
    {
      "name": "Fixture\\contrato.pdf",
      "hash": "9F86D081884C7D65...",
      "currentHash": "9F86D081884C7D65...",
      "size": 183245,
      "hashedAt": "2026-12-07T11:10:23.0000000-03:00",
      "status": "present"
    }
  ],
  "history": [
    {
      "at": "2026-12-07T11:10:23.0000000-03:00",
      "event": "added",
      "name": "Fixture\\contrato.pdf",
      "hash": "9F86D081884C7D65..."
    }
  ]
}
```

### Campos

| Campo | Descripción |
| --- | --- |
| `version` | Versión del formato. Hoy es `1`. |
| `algorithm` | Algoritmo de huella. Hoy es `SHA256`. |
| `recurse` | `true` si la línea base cubre todo el árbol. Si falta, es `false`: los `.json` creados antes de esta opción siguen siendo válidos. |
| `createdAt` | Fecha y hora de creación de la línea base. |
| `lastScanAt` | Fecha y hora del último escaneo que se guardó. |
| `files[].name` | Nombre actual del archivo. En modo recursivo, ruta relativa a la raíz. |
| `files[].hash` | Huella original (línea base). No cambia nunca. |
| `files[].currentHash` | Última huella observada. |
| `files[].size` | Tamaño en bytes en la última observación. |
| `files[].hashedAt` | Fecha y hora en que se calculó la huella original. |
| `files[].status` | `present`, `modified` o `missing`. |
| `history[].at` | Fecha y hora en que se detectó el evento. |
| `history[].event` | Tipo de evento (ver [Eventos](#eventos)). |
| `history[].name` | Nombre o ruta del archivo al momento del evento. |
| `history[].previousName` | Solo en `renamed` y `moved`: nombre o ruta anterior. |
| `history[].hash` | Huella observada al momento del evento. |

El historial solo crece: ningún evento se borra ni se edita.

## Ejemplo completo

| Día | Acción en la carpeta | Resultado de `dfs` |
| --- | --- | --- |
| 1 | Hay `contrato.pdf` y `anexo.docx`. | Crea el `.json`, 2 eventos `added`. |
| 2 | Alguien edita `contrato.pdf`. | `modified` para `contrato.pdf`. La línea base no cambia. |
| 3 | Nadie toca nada. | Sin eventos nuevos. `contrato.pdf` sigue `modified`. |
| 4 | Se renombra `anexo.docx` a `anexo-final.docx`. | `renamed` (`previousName: anexo.docx`). |
| 5 | Se borra `anexo-final.docx`. | `missing`. |
| 6 | Se restaura el `contrato.pdf` original desde un respaldo. | `reverted`. |

Con `-Recurse`, mover `contrato.pdf` a la subcarpeta `Firmados` registra `moved` (`Firmados\contrato.pdf`, `previousName: contrato.pdf`).

## Limitaciones y seguridad

- **Una huella no protege contra quien puede escribir en la carpeta.** Esa persona puede cambiar un archivo y además reescribir el `.json`. Para una protección real, guardar una copia del `.json` fuera de la carpeta o firmarlo (ver etapa futura).
- **Archivos idénticos:** si dos archivos tienen el mismo contenido, un renombre o movimiento se asocia al primer desaparecido en orden alfabético.
- **Con `-PerFolder`, un archivo movido entre carpetas** se registra como `missing` en una y `added` en la otra, porque cada `.json` conoce solo su carpeta. Para detectar movimientos, usar `-Recurse` con un único `.json`.
- **`-PerFolder` no queda recordado** en la carpeta raíz: para volver a recorrer todas las carpetas hay que repetir `dfs -Recurse -PerFolder`.
- **Exportar dentro de la carpeta controlada** agrega el archivo exportado a la próxima ejecución como `added`. Conviene exportar a otra carpeta.
- **Rendimiento:** cada ejecución recalcula todas las huellas. No se usa la fecha de modificación como atajo porque se puede falsificar.

### Etapa futura (fuera de alcance)

Firmar la línea base con un catálogo de Windows (`New-FileCatalog` + `Set-AuthenticodeSignature`) para detectar también la manipulación del propio `.json`.

## Estándares evaluados

| Herramienta / estándar | Qué hace | Por qué no alcanza por sí solo |
| --- | --- | --- |
| `New-FileCatalog` / `Test-FileCatalog` | Catálogo `.cat` de Windows con huellas; se puede firmar. Viene con PowerShell. | No guarda historial ni detecta renombres. |
| `sha256sum -c`, hashdeep | Manifiestos de huellas en texto plano. | Pensados para Linux; sin historial ni renombres. |
| BagIt (RFC 8493) | Estándar de archivística con manifiestos de huellas. | Orientado a empaquetar y transferir, no a vigilar una carpeta viva. |
| AIDE, Tripwire | Monitoreo de integridad de todo el sistema. | Demasiado pesados para una carpeta. |

Por eso se usa un `.json` propio, con historial y detección de renombres.

## Anexo: requerimiento original

Pedido inicial:

> Necesito hacer el cálculo de la firma digital para saber si fueron modificados deshonestamente.

Flujo pedido:

> Este flujo me serviría, con un script en **powershell**, con una función nueva `Digital-File-Signatures` como caso de uso:
>
> 1. Que el nombre del script sea: `Digital-File-Signatures.ps1`
> 2. Que el directorio donde se ejecuta ese script, intente leer el archivo json `.digital_file_signatures.json`, "oculto", que mantiene las firmas digitales de los archivos de ese directorio; conversemos y propongamos un formato.
> 3. Si no existe ese archivo `.json`, lo crea. Si ya existe, lo lee.
> 4. Que en la creación del json, si no existe, calcule las firmas digitales de todos los archivos del directorio y los almacene en ese `.json` con el timestamp de cuando se realizó el cálculo del hash también.
> 5. Que si el `.json` existe, verifique la existencia de cada archivo de la lista en el `.json`; si no existe algún archivo de ese directorio, los ingrese a la lista del .json y calcule su hash; si algún archivo de la lista del `.json` no existe en el directorio, marcarlo como movido o eliminado. Puede ser que el archivo haya cambiado de nombre simplemente, entonces ingresar ese cambio de nombre del archivo comparando todos los hash de la lista hasta detectar que alguien cambió el nombre del archivo. Es bueno mantener ese listado de cambios con timestamp de la detección de los cambios.

Precisiones sobre eventos y reporte:

> Sí, hay que conservar el hash y marcar en el history como modificado, de hecho es bueno mantener el timestamp `"at":` de cuando fue detectada esa situación; y todos los eventos. Cuando se detectan estos eventos? Respuesta: Cada vez que corremos el script.
> Todo este flujo lo hace sin opciones en la linea de comandos, pero me gustaría una opción, tipo `status`, o `report` o la que mejor encaje, para obtener un reporte del estado actual de ese directorio.

Recorrido recursivo:

> Ahora que funciona, vamos a agregar la opción de recorrido recursivo. Está bueno tener un solo .json en la raiz del directorio donde vamos a realizar la recursión; pero también me interesa una opción para guardar cada .json en cada sub-directorio que recorra.
>
> Sí, me cierra el tema de recordar el modo de ejecución.

Reportes detallados y exportación:

> Necesitamos agregar un modo de reporte un poco más detallado aparte del `-Status` con distintos niveles de información, desde los valores de los hashes, hasta los eventos.
>
> Que el reporte original vaya a la pantalla coloreado. En todo caso, para exportar a CSV, EXCEL, etc, mejor lo hagamos con otra opción de salida del reporte directamente desde el script, sin usar `|`.
>
> Agregame el excel nativo .xlsx con Módulo ImportExcel.

Duplicados:

> Sería util detectar duplicados. Sí, lo agreguemos. Porque en estas pruebas son ejemplos con pocos archivos, pero en muchos archivos sirve más.

Decisiones: el modo recursivo queda guardado en el `.json`; los niveles de reporte son `Summary`, `Files`, `Hashes` e `History`; el formato de exportación sale de la extensión del archivo.
