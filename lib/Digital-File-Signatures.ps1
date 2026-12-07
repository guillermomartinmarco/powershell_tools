function Digital-File-Signatures {
    <#
    .SYNOPSIS
        Detecta archivos modificados, renombrados, movidos o eliminados.

    .DESCRIPTION
        Calcula la huella SHA-256 de cada archivo de la carpeta actual (o de todo el arbol
        con -Recurse) y la guarda en el archivo oculto .digital_file_signatures.json. La
        primera huella es la linea base y nunca se sobrescribe. En cada ejecucion registra,
        con fecha y hora de deteccion, los eventos added, modified, reverted, renamed,
        moved, missing y restored. Tambien genera reportes en pantalla y los exporta a
        CSV, JSON o Excel. Especificacion: spec/Digital-File-Signatures.md

    .PARAMETER Recurse
        Recorre todo el arbol con un unico .json en la raiz. El modo queda guardado.

    .PARAMETER PerFolder
        Junto con -Recurse: mantiene un .json en cada carpeta del arbol.

    .PARAMETER Status
        Reporte en pantalla de nivel Files. No modifica el .json.

    .PARAMETER Detail
        Nivel del reporte: Summary, Files, Hashes o History. No modifica el .json.

    .PARAMETER Name
        Filtra el reporte por nombre, ruta relativa o patron.

    .PARAMETER Since
        Filtra los eventos del reporte desde esa fecha.

    .PARAMETER Duplicates
        Agrega al reporte los grupos de archivos con la misma huella actual.

    .PARAMETER Export
        Exporta el reporte a .csv, .json o .xlsx (este ultimo requiere ImportExcel).

    .PARAMETER Help
        Muestra la ayuda.
    #>

    [CmdletBinding()]
    param (
        [switch]$Recurse,

        [switch]$PerFolder,

        [switch]$Status,

        [ValidateSet('Summary', 'Files', 'Hashes', 'History')]
        [string]$Detail,

        [string]$Name,

        [datetime]$Since,

        [switch]$Duplicates,

        [string]$Export,

        [Alias('h')]
        [switch]$Help
    )

    $NombreJson = '.digital_file_signatures.json'
    $Niveles = @{ Summary = 0; Files = 1; Hashes = 2; History = 3 }
    $Colores = @{
        added = 'Green'; modified = 'Red'; reverted = 'Cyan'; renamed = 'Yellow'
        moved = 'Yellow'; missing = 'Magenta'; restored = 'Cyan'
    }

    # ---------------------------------------------------------
    # AYUDA (-Help o -h)
    # ---------------------------------------------------------
    if ($Help) {
        Write-Host "🔏 COMANDO: Digital-File-Signatures (alias: dfs)" -ForegroundColor Cyan
        Write-Host "Detecta archivos modificados, renombrados, movidos o eliminados.`n"
        Write-Host "SINTAXIS:" -ForegroundColor Yellow
        Write-Host "  Digital-File-Signatures [-Recurse [-PerFolder]]"
        Write-Host "  Digital-File-Signatures [-Status | -Detail <nivel>] [-Name <patrón>] [-Since <fecha>] [-Duplicates] [-Export <archivo>]`n"
        Write-Host "PARÁMETROS:" -ForegroundColor Yellow
        Write-Host "  (ninguno)        Escanea, registra los eventos y guarda $NombreJson."
        Write-Host "  -Recurse         Recorre todo el árbol con un único .json en la raíz (el modo queda guardado)."
        Write-Host "  -PerFolder       Con -Recurse: un .json en cada carpeta."
        Write-Host "  -Status          Reporte de archivos y cambios pendientes. No modifica el .json."
        Write-Host "  -Detail <nivel>  Summary, Files, Hashes o History. No modifica el .json."
        Write-Host "  -Name <patrón>   Filtra el reporte por nombre o ruta relativa (ej: '*.pdf', 'Fixture\*')."
        Write-Host "  -Since <fecha>   Filtra los eventos desde esa fecha (ej: 2026-12-01)."
        Write-Host "  -Duplicates      Agrega los grupos de archivos con el mismo contenido."
        Write-Host "  -Export <archivo> Exporta el reporte a .csv, .json o .xlsx (requiere ImportExcel)."
        Write-Host "  -Help, -h        Muestra esta pantalla de ayuda.`n"
        Write-Host "EJEMPLOS:" -ForegroundColor Yellow
        Write-Host "  dfs -Recurse" -ForegroundColor Gray
        Write-Host "  dfs -Status" -ForegroundColor Gray
        Write-Host "  dfs -Detail History -Since 2026-12-01 -Export C:\reportes\historial.xlsx" -ForegroundColor Gray
        return
    }

    # =========================================================
    # FUNCIONES AUXILIARES (privadas)
    # =========================================================

    function Get-DfsRelativePath([string]$Raiz, [string]$Ruta) {
        $Ruta.Substring($Raiz.TrimEnd('\').Length).TrimStart('\')
    }

    function Join-DfsName([string]$Prefijo, [string]$Nombre) {
        if ($Prefijo) { "$Prefijo\$Nombre" } else { $Nombre }
    }

    function Get-DfsFolder([string]$Nombre) {
        [IO.Path]::GetDirectoryName($Nombre)
    }

    # Carpetas del árbol (S14, S20): incluye ocultas, no sigue enlaces ni junctions.
    function Get-DfsDirectories([string]$Raiz) {
        $cola = [System.Collections.Generic.Queue[string]]::new()
        $cola.Enqueue($Raiz)
        while ($cola.Count -gt 0) {
            $dir = $cola.Dequeue()
            $dir
            Get-ChildItem -LiteralPath $dir -Directory -Force -ErrorAction SilentlyContinue |
                Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } |
                Sort-Object Name |
                ForEach-Object { $cola.Enqueue($_.FullName) }
        }
    }

    # Nota: las listas se crean con ::new(). New-Object las envuelve en un PSObject
    # y @() sobre esa envoltura falla con "Argument types do not match".

    # Archivos a controlar (S1, S2, S14): ruta relativa -> FileInfo.
    function Get-DfsFiles([string]$Raiz, [bool]$EsRecursivo) {
        $mapa = @{}
        $dirs = if ($EsRecursivo) { @(Get-DfsDirectories $Raiz) } else { @($Raiz) }
        foreach ($dir in $dirs) {
            foreach ($f in @(Get-ChildItem -LiteralPath $dir -File -Force -ErrorAction SilentlyContinue)) {
                if ($f.Name -eq $NombreJson) { continue }
                $mapa[(Get-DfsRelativePath $Raiz $f.FullName)] = $f
            }
        }
        $mapa
    }

    function Get-DfsHash($Archivo, [string]$Nombre) {
        try {
            (Get-FileHash -LiteralPath $Archivo.FullName -Algorithm SHA256 -ErrorAction Stop).Hash
        } catch {
            Write-Warning "No se pudo leer '$Nombre': $($_.Exception.Message). Se omite en esta ejecución."
            $null
        }
    }

    function New-DfsEvent([string]$Ahora, [string]$Evento, [string]$Nombre, [string]$Huella, [string]$Anterior) {
        $datos = [ordered]@{ at = $Ahora; event = $Evento; name = $Nombre }
        if ($Anterior) { $datos.previousName = $Anterior }
        $datos.hash = $Huella
        [pscustomobject]$datos
    }

    function New-DfsDb([bool]$EsRecursivo, [string]$Ahora) {
        [pscustomobject][ordered]@{
            version    = 1
            algorithm  = 'SHA256'
            recurse    = $EsRecursivo
            createdAt  = $Ahora
            lastScanAt = $Ahora
            files      = @()
            history    = @()
        }
    }

    function Read-DfsDb([string]$RutaJson) {
        # PowerShell 7.5+ convierte las fechas ISO a DateTime; -DateKind String las conserva tal cual.
        $params = @{ ErrorAction = 'Stop' }
        if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $params.DateKind = 'String' }
        $db = [IO.File]::ReadAllText($RutaJson) | ConvertFrom-Json @params
        if ($null -eq $db -or $null -eq $db.PSObject.Properties['files']) { throw "falta la lista 'files'" }
        if ($null -eq $db.PSObject.Properties['recurse']) {
            $db | Add-Member -NotePropertyName recurse -NotePropertyValue $false
        }
        $db
    }

    function Save-DfsDb($Ambito, [string]$Ahora) {
        $db = $Ambito.Db
        $db.lastScanAt = $Ahora
        $db.files = @($Ambito.Entradas)
        $db.history = @(@($db.history) | Where-Object { $null -ne $_ }) + @($Ambito.Eventos)
        $json = ConvertTo-Json -InputObject $db -Depth 5

        # Un archivo oculto no se puede sobrescribir con .NET: se desoculta, se escribe y se vuelve a ocultar.
        if (Test-Path -LiteralPath $Ambito.RutaJson) {
            $item = Get-Item -LiteralPath $Ambito.RutaJson -Force
            $item.Attributes = $item.Attributes -band (-bnot [IO.FileAttributes]::Hidden)
        }
        [IO.File]::WriteAllText($Ambito.RutaJson, $json, (New-Object System.Text.UTF8Encoding $false))
        $item = Get-Item -LiteralPath $Ambito.RutaJson -Force
        $item.Attributes = $item.Attributes -bor [IO.FileAttributes]::Hidden
    }

    # Compara la carpeta con la línea base (S3 a S11, S17). Modifica las entradas en memoria.
    function Invoke-DfsScan($Db, [hashtable]$Archivos, [string]$Ahora) {
        $entradas = [System.Collections.Generic.List[object]]::new()
        foreach ($e in @($Db.files)) { if ($null -ne $e) { $entradas.Add($e) } }
        $eventos = [System.Collections.Generic.List[object]]::new()
        $pendientes = $Archivos.Clone()
        $desaparecidas = [System.Collections.Generic.List[object]]::new()

        # Archivos registrados (S5, S6, S7, S10)
        foreach ($e in $entradas) {
            $archivo = $pendientes[$e.name]
            if ($null -eq $archivo) { $desaparecidas.Add($e); continue }
            $pendientes.Remove($e.name)

            $huella = Get-DfsHash $archivo $e.name
            if ($null -eq $huella) { continue }
            $e.size = $archivo.Length

            if ($e.status -eq 'missing') {
                $eventos.Add((New-DfsEvent $Ahora 'restored' $e.name $huella))
                $e.status = if ($e.currentHash -eq $e.hash) { 'present' } else { 'modified' }
            }
            if ($huella -ne $e.currentHash) {
                if ($huella -eq $e.hash) {
                    $eventos.Add((New-DfsEvent $Ahora 'reverted' $e.name $huella))
                    $e.status = 'present'
                } else {
                    $eventos.Add((New-DfsEvent $Ahora 'modified' $e.name $huella))
                    $e.status = 'modified'
                }
                $e.currentHash = $huella
            }
        }

        # Archivos nuevos: renombre (S9), movimiento (S17) o alta (S3, S11)
        foreach ($nombre in @($pendientes.Keys | Sort-Object)) {
            $archivo = $pendientes[$nombre]
            $huella = Get-DfsHash $archivo $nombre
            if ($null -eq $huella) { continue }
            $carpeta = Get-DfsFolder $nombre

            # Entre varios candidatos se prefiere uno de la misma carpeta y, luego, el primero por nombre.
            $origen = $desaparecidas |
                Where-Object { $_.currentHash -eq $huella -or $_.hash -eq $huella } |
                Sort-Object @{ Expression = { (Get-DfsFolder $_.name) -ne $carpeta } }, name |
                Select-Object -First 1

            if ($null -ne $origen) {
                $tipo = if ((Get-DfsFolder $origen.name) -eq $carpeta) { 'renamed' } else { 'moved' }
                $eventos.Add((New-DfsEvent $Ahora $tipo $nombre $huella $origen.name))
                [void]$desaparecidas.Remove($origen)
                $origen.name = $nombre
                $origen.size = $archivo.Length
                if ($huella -ne $origen.currentHash) {
                    $eventos.Add((New-DfsEvent $Ahora 'reverted' $nombre $huella))
                }
                $origen.currentHash = $huella
                $origen.status = if ($huella -eq $origen.hash) { 'present' } else { 'modified' }
            } else {
                $eventos.Add((New-DfsEvent $Ahora 'added' $nombre $huella))
                $entradas.Add([pscustomobject][ordered]@{
                    name        = $nombre
                    hash        = $huella
                    currentHash = $huella
                    size        = $archivo.Length
                    hashedAt    = $Ahora
                    status      = 'present'
                })
            }
        }

        # Archivos desaparecidos (S8)
        foreach ($e in $desaparecidas) {
            if ($e.status -ne 'missing') {
                $eventos.Add((New-DfsEvent $Ahora 'missing' $e.name $e.currentHash))
                $e.status = 'missing'
            }
        }

        [pscustomobject]@{ Entradas = $entradas.ToArray(); Eventos = $eventos.ToArray() }
    }

    function Convert-DfsEventRow([string]$Prefijo, $Evento, [bool]$Pendiente) {
        $anterior = ''
        if ($Evento.PSObject.Properties['previousName'] -and $Evento.previousName) {
            $anterior = Join-DfsName $Prefijo $Evento.previousName
        }
        [pscustomobject][ordered]@{
            at           = [string]$Evento.at
            event        = $Evento.event
            name         = Join-DfsName $Prefijo $Evento.name
            previousName = $anterior
            hash         = $Evento.hash
            pending      = $Pendiente
        }
    }

    # Datos del reporte (S21, S23, S24, S25): independiente de la presentación.
    function New-DfsReport($Ambitos, [string]$Patron, $Desde, [int]$SinLineaBase) {
        $archivos = [System.Collections.Generic.List[object]]::new()
        $historial = [System.Collections.Generic.List[object]]::new()
        foreach ($a in $Ambitos) {
            if ($null -eq $a.Db) { continue }
            foreach ($e in $a.Entradas) {
                $archivos.Add([pscustomobject][ordered]@{
                    name        = Join-DfsName $a.Prefijo $e.name
                    status      = $e.status
                    hash        = $e.hash
                    currentHash = $e.currentHash
                    size        = $e.size
                    hashedAt    = [string]$e.hashedAt
                })
            }
            foreach ($ev in @($a.Db.history)) {
                if ($null -ne $ev) { $historial.Add((Convert-DfsEventRow $a.Prefijo $ev $false)) }
            }
            foreach ($ev in $a.Eventos) { $historial.Add((Convert-DfsEventRow $a.Prefijo $ev $true)) }
        }

        $filasArchivos = @($archivos | Sort-Object name)
        $filasHistorial = @($historial)
        if ($Patron) {
            $filasArchivos = @($filasArchivos | Where-Object { $_.name -like $Patron })
            $filasHistorial = @($filasHistorial | Where-Object { $_.name -like $Patron -or ($_.previousName -and $_.previousName -like $Patron) })
        }
        if ($null -ne $Desde) {
            $filasHistorial = @($filasHistorial | Where-Object { [DateTimeOffset]::Parse($_.at) -ge $Desde })
        }
        # Orden cronológico estable (Sort-Object no es estable en 5.1).
        $i = 0
        $filasHistorial = @($filasHistorial |
            ForEach-Object { [pscustomobject]@{ Fila = $_; Orden = $i++; Fecha = [DateTimeOffset]::Parse($_.at) } } |
            Sort-Object Fecha, Orden |
            ForEach-Object { $_.Fila })

        # Duplicados (S29, S31, S33): misma huella actual, sin contar los missing, después de -Name.
        $grupos = @($filasArchivos |
            Where-Object { $_.status -ne 'missing' } |
            Group-Object currentHash |
            Where-Object { $_.Count -ge 2 } |
            ForEach-Object {
                $tamano = [long]@($_.Group)[0].size
                [pscustomobject]@{
                    Hash        = $_.Name
                    Size        = $tamano
                    Recuperable = $tamano * ($_.Count - 1)
                    Nombres     = @($_.Group | ForEach-Object { $_.name } | Sort-Object)
                }
            } |
            Sort-Object @{ Expression = 'Recuperable'; Descending = $true }, Hash)
        $filasDuplicados = [System.Collections.Generic.List[object]]::new()
        $numero = 0
        foreach ($g in $grupos) {
            $numero++
            foreach ($n in $g.Nombres) {
                $filasDuplicados.Add([pscustomobject][ordered]@{ group = $numero; hash = $g.Hash; name = $n; size = $g.Size })
            }
        }

        $resumen = [pscustomobject][ordered]@{
            files                  = $filasArchivos.Count
            present                = @($filasArchivos | Where-Object { $_.status -eq 'present' }).Count
            modified               = @($filasArchivos | Where-Object { $_.status -eq 'modified' }).Count
            missing                = @($filasArchivos | Where-Object { $_.status -eq 'missing' }).Count
            pending                = @($filasHistorial | Where-Object { $_.pending }).Count
            duplicateGroups        = $grupos.Count
            duplicateFiles         = $filasDuplicados.Count
            duplicateBytes         = [long](($grupos | Measure-Object -Property Recuperable -Sum).Sum)
            foldersWithoutBaseline = $SinLineaBase
        }
        [pscustomobject]@{
            Summary = $resumen; Files = $filasArchivos; History = $filasHistorial
            DuplicateGroups = $grupos; Duplicates = $filasDuplicados.ToArray()
        }
    }

    function Format-DfsBytes([long]$Bytes) {
        if ($Bytes -ge 1GB) { '{0:N1} GB' -f ($Bytes / 1GB) }
        elseif ($Bytes -ge 1MB) { '{0:N1} MB' -f ($Bytes / 1MB) }
        elseif ($Bytes -ge 1KB) { '{0:N1} KB' -f ($Bytes / 1KB) }
        else { "$Bytes bytes" }
    }

    function Write-DfsEventLine($Fila, [string]$Sangria, [switch]$ConFecha) {
        $detalle = if ($Fila.previousName) { "$($Fila.previousName) -> $($Fila.name)" } else { $Fila.name }
        $fecha = if ($ConFecha) { "$($Fila.at)  " } else { '' }
        $marca = if ($ConFecha -and $Fila.pending) { '  (pendiente)' } else { '' }
        Write-Host ("{0}{1}[{2,-8}] {3}{4}" -f $Sangria, $fecha, $Fila.event, $detalle, $marca) -ForegroundColor $Colores[$Fila.event]
    }

    # Presentación en pantalla (S21, S22).
    function Show-DfsReport($Reporte, [string]$Nivel, [bool]$ConDuplicados) {
        $n = $Niveles[$Nivel]
        $s = $Reporte.Summary
        Write-Host ("Archivos: {0} · present: {1} · modified: {2} · missing: {3} · cambios pendientes: {4}" -f
            $s.files, $s.present, $s.modified, $s.missing, $s.pending)
        $colorDup = if ($s.duplicateGroups -gt 0) { 'Yellow' } else { 'Gray' }
        Write-Host ("Duplicados: {0} grupo(s) · {1} archivo(s) · {2} recuperables" -f
            $s.duplicateGroups, $s.duplicateFiles, (Format-DfsBytes $s.duplicateBytes)) -ForegroundColor $colorDup
        if ($s.foldersWithoutBaseline -gt 0) {
            Write-Host "Carpetas sin línea base: $($s.foldersWithoutBaseline)" -ForegroundColor Yellow
        }

        if ($n -ge 1) {
            Write-Host ""
            foreach ($f in $Reporte.Files) {
                $color = switch ($f.status) { 'present' { 'Gray' } 'modified' { 'Red' } default { 'Magenta' } }
                Write-Host ("  {0,-8} {1}" -f $f.status, $f.name) -ForegroundColor $color
                if ($n -ge 2) {
                    Write-Host ("           base:   {0}  ({1} bytes, {2})" -f $f.hash, $f.size, $f.hashedAt) -ForegroundColor DarkGray
                    if ($f.currentHash -ne $f.hash) {
                        Write-Host ("           actual: {0}" -f $f.currentHash) -ForegroundColor Red
                    }
                }
            }
        }

        if ($n -in 1, 2) {
            Write-Host ""
            $pendientes = @($Reporte.History | Where-Object { $_.pending })
            if ($pendientes.Count -gt 0) {
                Write-Host "Cambios detectados desde el último escaneo (no guardados):" -ForegroundColor Yellow
                foreach ($p in $pendientes) { Write-DfsEventLine $p '  ' }
            } else {
                Write-Host "Sin cambios desde el último escaneo." -ForegroundColor Green
            }
        }

        if ($n -ge 3) {
            Write-Host ""
            Write-Host "Historial:" -ForegroundColor Yellow
            foreach ($h in $Reporte.History) { Write-DfsEventLine $h '  ' -ConFecha }
        }

        if ($ConDuplicados) {
            Write-Host ""
            if (@($Reporte.DuplicateGroups).Count -eq 0) {
                Write-Host "Archivos duplicados: ninguno." -ForegroundColor Green
            } else {
                Write-Host "Archivos duplicados:" -ForegroundColor Yellow
                $numero = 0
                foreach ($g in $Reporte.DuplicateGroups) {
                    $numero++
                    Write-Host ("  [{0}] {1}  ({2} c/u, {3} recuperables)" -f
                        $numero, $g.Hash, (Format-DfsBytes $g.Size), (Format-DfsBytes $g.Recuperable)) -ForegroundColor Yellow
                    foreach ($nombre in $g.Nombres) { Write-Host "      $nombre" }
                }
            }
        }
    }

    # Exportación a archivo (S26, S27, S28, S32).
    function Export-DfsReport($Reporte, [string]$Nivel, [string]$Ruta, [string]$Ext, [bool]$ConDuplicados) {
        $n = $Niveles[$Nivel]
        $filas = if ($n -eq 1) { @($Reporte.Files | Select-Object name, status) } else { @($Reporte.Files) }
        if (Test-Path -LiteralPath $Ruta) { Remove-Item -LiteralPath $Ruta -Force }

        switch ($Ext) {
            '.json' {
                $o = [ordered]@{ summary = $Reporte.Summary }
                if ($n -ge 1) { $o.files = $filas }
                if ($n -ge 3) { $o.history = @($Reporte.History) }
                if ($ConDuplicados) { $o.duplicates = @($Reporte.Duplicates) }
                $json = ConvertTo-Json -InputObject ([pscustomobject]$o) -Depth 5
                [IO.File]::WriteAllText($Ruta, $json, (New-Object System.Text.UTF8Encoding $false))
            }
            '.csv' {
                $tabla = if ($ConDuplicados) { @($Reporte.Duplicates) } else {
                    switch ($n) { 0 { @($Reporte.Summary) } 3 { @($Reporte.History) } default { $filas } }
                }
                # 'UTF8' en 5.1 ya incluye BOM; en 7 hay que pedirlo. -NoTypeInformation es obsoleto en 7.
                $paramsCsv = @{ LiteralPath = $Ruta; Delimiter = (Get-Culture).TextInfo.ListSeparator }
                if ($PSVersionTable.PSVersion.Major -ge 6) {
                    $paramsCsv.Encoding = 'utf8BOM'
                } else {
                    $paramsCsv.Encoding = 'UTF8'
                    $paramsCsv.NoTypeInformation = $true
                }
                $tabla | Export-Csv @paramsCsv
            }
            '.xlsx' {
                Import-Module ImportExcel -ErrorAction Stop
                @($Reporte.Summary) | Export-Excel -Path $Ruta -WorksheetName 'Summary' -AutoSize
                if ($n -ge 1 -and $filas.Count -gt 0) {
                    $filas | Export-Excel -Path $Ruta -WorksheetName 'Files' -AutoSize
                }
                if ($n -ge 3 -and @($Reporte.History).Count -gt 0) {
                    @($Reporte.History) | Export-Excel -Path $Ruta -WorksheetName 'History' -AutoSize
                }
                if ($ConDuplicados -and @($Reporte.Duplicates).Count -gt 0) {
                    @($Reporte.Duplicates) | Export-Excel -Path $Ruta -WorksheetName 'Duplicates' -AutoSize
                }
            }
        }
    }

    # =========================================================
    # FLUJO PRINCIPAL
    # =========================================================

    $Raiz = (Get-Location).ProviderPath
    $Ahora = Get-Date -Format o
    if ($PerFolder) { $Recurse = $true }
    $ModoReporte = $Status -or $Duplicates -or $PSBoundParameters.ContainsKey('Detail') -or $PSBoundParameters.ContainsKey('Name') -or
        $PSBoundParameters.ContainsKey('Since') -or $PSBoundParameters.ContainsKey('Export')
    $Nivel = if ($Detail) { $Detail } else { 'Files' }
    $Desde = if ($PSBoundParameters.ContainsKey('Since')) { [DateTimeOffset]$Since } else { $null }

    # Validar la exportación antes de escanear (S26, S28).
    if ($Export) {
        $RutaExport = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Export)
        $Ext = [IO.Path]::GetExtension($RutaExport).ToLower()
        if ($Ext -notin '.csv', '.json', '.xlsx') {
            Write-Error "Formato de exportación no soportado: '$Ext'. Use .csv, .json o .xlsx."
            return
        }
        if ($Ext -eq '.xlsx' -and -not (Get-Module -ListAvailable -Name ImportExcel)) {
            Write-Error "Para exportar a .xlsx se necesita el módulo ImportExcel. Para instalarlo: Install-Module ImportExcel -Scope CurrentUser"
            return
        }
    }

    # Cargar todas las líneas base antes de modificar nada (S19).
    $Ambitos = [System.Collections.Generic.List[object]]::new()
    $Carpetas = if ($PerFolder) { @(Get-DfsDirectories $Raiz) } else { @($Raiz) }
    foreach ($dir in $Carpetas) {
        $rutaJson = Join-Path $dir $NombreJson
        $db = $null
        if (Test-Path -LiteralPath $rutaJson) {
            try {
                $db = Read-DfsDb $rutaJson
            } catch {
                Write-Error "No se pudo leer '$rutaJson' ($($_.Exception.Message)). No se modificó ningún archivo."
                return
            }
        }
        $Ambitos.Add([pscustomobject]@{
            Dir = $dir; Prefijo = (Get-DfsRelativePath $Raiz $dir); RutaJson = $rutaJson
            Db = $db; Existia = ($null -ne $db); Recursivo = $false; Entradas = $null; Eventos = $null
        })
    }

    if ($PerFolder) {
        $recursivos = @($Ambitos | Where-Object { $null -ne $_.Db -and $_.Db.recurse })
        if ($recursivos.Count -gt 0) {
            $lista = ($recursivos | ForEach-Object { $_.RutaJson }) -join ', '
            Write-Error "-PerFolder no se puede usar: hay líneas base recursivas en el árbol ($lista). No se modificó ningún archivo."
            return
        }
        $Modo = 'por carpeta'
    } else {
        $unico = $Ambitos[0]
        if ($null -eq $unico.Db) {
            if ($ModoReporte) {
                Write-Host "No hay línea base en esta carpeta. Para crearla, ejecute 'dfs'." -ForegroundColor Yellow
                return
            }
        } elseif ($Recurse -and -not $unico.Db.recurse) {
            $unico.Db.recurse = $true   # S16: se convierte a recursivo
        }
        $unico.Recursivo = if ($null -ne $unico.Db) { [bool]$unico.Db.recurse } else { [bool]$Recurse }
        $Modo = if ($unico.Recursivo) { 'recursivo' } else { 'carpeta' }
    }

    # Escanear cada ámbito.
    $SinLineaBase = 0
    foreach ($a in $Ambitos) {
        if ($null -eq $a.Db) {
            if ($ModoReporte) { $SinLineaBase++; continue }
            $a.Db = New-DfsDb $a.Recursivo $Ahora
        }
        $resultado = Invoke-DfsScan $a.Db (Get-DfsFiles $a.Dir $a.Recursivo) $Ahora
        $a.Entradas = $resultado.Entradas
        $a.Eventos = $resultado.Eventos
    }

    Write-Host "🔏 Digital-File-Signatures: $Raiz  (modo: $Modo)" -ForegroundColor Cyan

    # ---------------------------------------------------------
    # MODO REPORTE: nunca escribe el .json (S13)
    # ---------------------------------------------------------
    if ($ModoReporte) {
        $Reporte = New-DfsReport $Ambitos $Name $Desde $SinLineaBase
        if ($Export) {
            Export-DfsReport $Reporte $Nivel $RutaExport $Ext $Duplicates.IsPresent
            Write-Host "Reporte exportado (nivel $Nivel): $RutaExport" -ForegroundColor Green
        } else {
            Show-DfsReport $Reporte $Nivel $Duplicates.IsPresent
        }
        return
    }

    # ---------------------------------------------------------
    # EJECUCIÓN NORMAL: guardar y resumir
    # ---------------------------------------------------------
    $TotalEventos = 0
    foreach ($a in $Ambitos) {
        Save-DfsDb $a $Ahora
        $TotalEventos += $a.Eventos.Count
        $sangria = if ($PerFolder) { '    ' } else { '  ' }
        if ($PerFolder -and ((-not $a.Existia) -or $a.Eventos.Count -gt 0)) {
            $etiqueta = if ($a.Prefijo) { $a.Prefijo } else { '.' }
            Write-Host "  📁 $etiqueta" -ForegroundColor Cyan
        }
        if (-not $a.Existia) {
            Write-Host "$($sangria.Substring(2))Línea base creada con $($a.Entradas.Count) archivo(s)." -ForegroundColor Green
        } elseif ($a.Eventos.Count -gt 0) {
            Write-Host "$($sangria.Substring(2))$($a.Eventos.Count) cambio(s) registrado(s):" -ForegroundColor Yellow
            foreach ($ev in $a.Eventos) { Write-DfsEventLine (Convert-DfsEventRow '' $ev $true) $sangria }
        } elseif (-not $PerFolder) {
            Write-Host "Sin cambios." -ForegroundColor Green
        }
    }
    if ($PerFolder) {
        Write-Host "$($Ambitos.Count) carpeta(s) escaneada(s), $TotalEventos cambio(s) registrado(s)." -ForegroundColor Green
    }
}
