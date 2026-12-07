# Digital-File-Signatures

> Este documento es la especificación y el manual de uso. Tests: `tests/Digital-File-Signatures.Tests.ps1`.

`Digital-File-Signatures` detecta si los archivos de una carpeta fueron modificados, renombrados o eliminados. Calcula la huella SHA-256 de cada archivo, guarda la primera huella como referencia en un archivo oculto `.digital_file_signatures.json` y, en cada ejecución, registra con fecha y hora todo cambio que encuentre.

| Dato | Valor |
| --- | --- |
| Archivo | `lib/Digital-File-Signatures.ps1` |
| Función | `Digital-File-Signatures` |
| Alias | `dfs` |
| Alcance | Solo el directorio actual (no recorre subcarpetas) |
| Algoritmo | SHA-256 (`Get-FileHash`) |
| Compatibilidad | Windows PowerShell 5.1 y PowerShell 7 |

## Uso rápido

1. Ubicarse en la carpeta a controlar:

   ```powershell
   cd C:\ruta\a\controlar
   ```

2. Primera ejecución: crea la línea base con la huella de todos los archivos.

   ```powershell
   dfs
   ```

3. Ejecuciones siguientes: verifica cada archivo y registra los cambios detectados.

   ```powershell
   dfs
   ```

4. Consultar el estado actual **sin modificar nada**:

   ```powershell
   dfs -Status
   ```

## Parámetros

| Parámetro | Alias | Descripción |
| --- | --- | --- |
| *(ninguno)* | | Escanea la carpeta, registra los eventos y guarda el `.json`. |
| `-Status` | | Escanea y muestra el reporte, pero **no escribe** el `.json`. |
| `-Help` | `-h` | Muestra la ayuda. |

## Comportamiento

| ID | Regla |
| --- | --- |
| S1 | Trabaja sobre los archivos del directorio actual, incluidos los ocultos. No entra en subcarpetas. |
| S2 | El archivo `.digital_file_signatures.json` se excluye del control y se guarda con el atributo *Oculto*. |
| S3 | Si el `.json` no existe, lo crea: calcula la huella de cada archivo y registra un evento `added` por archivo. |
| S4 | Si el `.json` existe, lo lee y verifica **todos** los archivos en **cada** ejecución. |
| S5 | La huella original (`hash`) es la línea base y **nunca se sobrescribe**. La última huella observada se guarda aparte, en `currentHash`. |
| S6 | Si el contenido de un archivo cambia, se marca `modified` y se registra el evento `modified`. Si en la siguiente ejecución sigue igual de cambiado, no se repite el evento. |
| S7 | Si un archivo modificado vuelve a tener su huella original, pasa a `present` y se registra `reverted`. |
| S8 | Si un archivo registrado ya no está en la carpeta, se marca `missing` y se registra `missing` una sola vez. |
| S9 | Si aparece un archivo nuevo cuya huella coincide con la de un archivo desaparecido, se considera un **renombre**: se actualiza el nombre y se registra `renamed` con el nombre anterior. |
| S10 | Si un archivo marcado `missing` vuelve a aparecer con el mismo nombre, se registra `restored`. |
| S11 | Un archivo nuevo que no coincide con ningún desaparecido se agrega a la lista y se registra `added`. |
| S12 | Todo evento guarda en `at` la fecha y hora en que **se detectó**, en formato ISO 8601 con zona horaria. |
| S13 | `-Status` hace el mismo análisis pero no escribe nada: el `.json` queda idéntico. Si el `.json` no existe, avisa que todavía no hay línea base. |

## Eventos

| Evento | Cuándo se registra | Estado resultante |
| --- | --- | --- |
| `added` | Aparece un archivo que no estaba en la lista. | `present` |
| `modified` | La huella actual es distinta de la última observada y de la original. | `modified` |
| `reverted` | Un archivo `modified` recupera su huella original. | `present` |
| `missing` | Un archivo de la lista ya no está en la carpeta. | `missing` |
| `restored` | Un archivo `missing` reaparece con el mismo nombre. | `present` o `modified` según su huella |
| `renamed` | Un archivo nuevo tiene la huella de uno desaparecido. | Se conserva el estado y la línea base |

## Formato del archivo `.digital_file_signatures.json`

```json
{
  "version": 1,
  "algorithm": "SHA256",
  "createdAt": "2026-12-07T11:10:23.0000000-03:00",
  "lastScanAt": "2026-12-09T08:30:00.0000000-03:00",
  "files": [
    {
      "name": "contrato.pdf",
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
      "name": "contrato.pdf",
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
| `createdAt` | Fecha y hora de creación de la línea base. |
| `lastScanAt` | Fecha y hora del último escaneo que se guardó. |
| `files[].name` | Nombre actual del archivo. |
| `files[].hash` | Huella original (línea base). No cambia nunca. |
| `files[].currentHash` | Última huella observada. |
| `files[].size` | Tamaño en bytes en la última observación. |
| `files[].hashedAt` | Fecha y hora en que se calculó la huella original. |
| `files[].status` | `present`, `modified` o `missing`. |
| `history[].at` | Fecha y hora en que se detectó el evento. |
| `history[].event` | Tipo de evento (ver [Eventos](#eventos)). |
| `history[].name` | Nombre del archivo al momento del evento. |
| `history[].previousName` | Solo en `renamed`: nombre anterior. |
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

## Limitaciones y seguridad

- **Una huella no protege contra quien puede escribir en la carpeta.** Esa persona puede cambiar un archivo y además reescribir el `.json`. Para una protección real, guardar una copia del `.json` fuera de la carpeta o firmarlo (ver etapa futura).
- **Archivos idénticos:** si dos archivos tienen el mismo contenido, un renombre se asocia al primer desaparecido en orden alfabético.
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

Decisiones posteriores: solo directorio actual (sin recursión); `-Status` verifica sin guardar.
