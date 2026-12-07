function Digital-File-Signatures {
    <#
    .SYNOPSIS
        Detecta archivos modificados, renombrados o eliminados en la carpeta actual.

    .DESCRIPTION
        Calcula la huella SHA-256 de cada archivo del directorio actual (sin subcarpetas)
        y la guarda en el archivo oculto .digital_file_signatures.json. La primera huella
        es la linea base y nunca se sobrescribe. En cada ejecucion registra, con fecha y
        hora de deteccion, los eventos added, modified, reverted, renamed, missing y
        restored. Especificacion: spec/Digital-File-Signatures.md

    .PARAMETER Status
        Escanea y muestra el estado actual sin modificar el archivo .json.

    .PARAMETER Help
        Muestra la ayuda.
    #>

    [CmdletBinding()]
    param (
        [switch]$Status,

        [Alias('h')]
        [switch]$Help
    )

    $NombreJson = '.digital_file_signatures.json'

    # ---------------------------------------------------------
    # AYUDA (-Help o -h)
    # ---------------------------------------------------------
    if ($Help) {
        Write-Host "🔏 COMANDO: Digital-File-Signatures (alias: dfs)" -ForegroundColor Cyan
        Write-Host "Detecta archivos modificados, renombrados o eliminados en la carpeta actual.`n"
        Write-Host "SINTAXIS:" -ForegroundColor Yellow
        Write-Host "  Digital-File-Signatures [-Status] [-Help]`n"
        Write-Host "PARÁMETROS:" -ForegroundColor Yellow
        Write-Host "  (ninguno)    Escanea, registra los eventos y guarda $NombreJson."
        Write-Host "  -Status      Muestra el estado actual sin modificar el .json."
        Write-Host "  -Help, -h    Muestra esta pantalla de ayuda.`n"
        Write-Host "EJEMPLOS:" -ForegroundColor Yellow
        Write-Host "  dfs" -ForegroundColor Gray
        Write-Host "  dfs -Status" -ForegroundColor Gray
        return
    }

    $Directorio = (Get-Location).ProviderPath
    $RutaJson = Join-Path $Directorio $NombreJson
    $Ahora = Get-Date -Format o

    # ---------------------------------------------------------
    # LEER O INICIALIZAR LA LÍNEA BASE
    # ---------------------------------------------------------
    $ExisteJson = Test-Path -LiteralPath $RutaJson
    if (-not $ExisteJson) {
        if ($Status) {
            Write-Host "No hay línea base en esta carpeta. Ejecutá 'dfs' para crearla." -ForegroundColor Yellow
            return
        }
        $Db = [pscustomobject]@{
            version    = 1
            algorithm  = 'SHA256'
            createdAt  = $Ahora
            lastScanAt = $Ahora
            files      = @()
            history    = @()
        }
    } else {
        try {
            # PowerShell 7.5+ convierte las fechas ISO a DateTime; -DateKind String las conserva tal cual.
            $ParamsJson = @{ ErrorAction = 'Stop' }
            if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $ParamsJson.DateKind = 'String' }
            $Db = [IO.File]::ReadAllText($RutaJson) | ConvertFrom-Json @ParamsJson
            if ($null -eq $Db -or $null -eq $Db.PSObject.Properties['files']) {
                throw "falta la lista 'files'"
            }
        } catch {
            Write-Error "No se pudo leer '$RutaJson' ($($_.Exception.Message)). El archivo no se modificó."
            return
        }
    }

    $Entradas = [System.Collections.Generic.List[object]]::new()
    foreach ($e in @($Db.files)) { if ($null -ne $e) { $Entradas.Add($e) } }
    $Eventos = [System.Collections.Generic.List[object]]::new()

    $NuevoEvento = {
        param([string]$Evento, [string]$Nombre, [string]$Huella, [string]$NombreAnterior)
        $datos = [ordered]@{ at = $Ahora; event = $Evento; name = $Nombre }
        if ($NombreAnterior) { $datos.previousName = $NombreAnterior }
        $datos.hash = $Huella
        $Eventos.Add([pscustomobject]$datos)
    }

    $CalcularHuella = {
        param($Archivo)
        try {
            (Get-FileHash -LiteralPath $Archivo.FullName -Algorithm SHA256 -ErrorAction Stop).Hash
        } catch {
            Write-Warning "No se pudo leer '$($Archivo.Name)': $($_.Exception.Message). Se omite en esta ejecución."
            $null
        }
    }

    # ---------------------------------------------------------
    # ESCANEO DE LA CARPETA (S1, S2)
    # ---------------------------------------------------------
    $PorNombre = @{}
    Get-ChildItem -LiteralPath $Directorio -File -Force |
        Where-Object { $_.Name -ne $NombreJson } |
        ForEach-Object { $PorNombre[$_.Name] = $_ }

    # ---------------------------------------------------------
    # ARCHIVOS REGISTRADOS (S5, S6, S7, S10)
    # ---------------------------------------------------------
    $Desaparecidas = [System.Collections.Generic.List[object]]::new()
    foreach ($e in $Entradas) {
        $archivo = $PorNombre[$e.name]
        if ($null -eq $archivo) { $Desaparecidas.Add($e); continue }
        $PorNombre.Remove($e.name)

        $huella = & $CalcularHuella $archivo
        if ($null -eq $huella) { continue }
        $e.size = $archivo.Length

        if ($e.status -eq 'missing') {
            & $NuevoEvento 'restored' $e.name $huella
            $e.status = if ($e.currentHash -eq $e.hash) { 'present' } else { 'modified' }
        }
        if ($huella -ne $e.currentHash) {
            if ($huella -eq $e.hash) {
                & $NuevoEvento 'reverted' $e.name $huella
                $e.status = 'present'
            } else {
                & $NuevoEvento 'modified' $e.name $huella
                $e.status = 'modified'
            }
            $e.currentHash = $huella
        }
    }

    # ---------------------------------------------------------
    # ARCHIVOS NUEVOS: RENOMBRE (S9) O ALTA (S3, S11)
    # ---------------------------------------------------------
    foreach ($nombre in @($PorNombre.Keys | Sort-Object)) {
        $archivo = $PorNombre[$nombre]
        $huella = & $CalcularHuella $archivo
        if ($null -eq $huella) { continue }

        $origen = $Desaparecidas |
            Where-Object { $_.currentHash -eq $huella -or $_.hash -eq $huella } |
            Sort-Object name |
            Select-Object -First 1

        if ($null -ne $origen) {
            & $NuevoEvento 'renamed' $nombre $huella $origen.name
            [void]$Desaparecidas.Remove($origen)
            $origen.name = $nombre
            $origen.size = $archivo.Length
            if ($huella -ne $origen.currentHash) {
                & $NuevoEvento 'reverted' $nombre $huella
            }
            $origen.currentHash = $huella
            $origen.status = if ($huella -eq $origen.hash) { 'present' } else { 'modified' }
        } else {
            & $NuevoEvento 'added' $nombre $huella
            $Entradas.Add([pscustomobject][ordered]@{
                name        = $nombre
                hash        = $huella
                currentHash = $huella
                size        = $archivo.Length
                hashedAt    = $Ahora
                status      = 'present'
            })
        }
    }

    # ---------------------------------------------------------
    # ARCHIVOS DESAPARECIDOS (S8)
    # ---------------------------------------------------------
    foreach ($e in $Desaparecidas) {
        if ($e.status -ne 'missing') {
            & $NuevoEvento 'missing' $e.name $e.currentHash
            $e.status = 'missing'
        }
    }

    $Colores = @{
        added = 'Green'; modified = 'Red'; reverted = 'Cyan'
        renamed = 'Yellow'; missing = 'Magenta'; restored = 'Cyan'
    }
    $MostrarEventos = {
        foreach ($ev in $Eventos) {
            $detalle = if ($ev.PSObject.Properties['previousName']) { "$($ev.previousName) -> $($ev.name)" } else { $ev.name }
            Write-Host ("  [{0,-8}] {1}" -f $ev.event, $detalle) -ForegroundColor $Colores[$ev.event]
        }
    }

    Write-Host "🔏 Digital-File-Signatures: $Directorio" -ForegroundColor Cyan

    # ---------------------------------------------------------
    # REPORTE SIN GUARDAR (S13)
    # ---------------------------------------------------------
    if ($Status) {
        Write-Host "Línea base: $($Db.createdAt) · Último escaneo guardado: $($Db.lastScanAt)" -ForegroundColor DarkGray
        Write-Host ""
        foreach ($e in ($Entradas | Sort-Object name)) {
            Write-Host ("  {0,-8} {1}" -f $e.status, $e.name) -ForegroundColor $(switch ($e.status) { 'present' { 'Gray' } 'modified' { 'Red' } default { 'Magenta' } })
        }
        Write-Host ""
        if ($Eventos.Count -gt 0) {
            Write-Host "Cambios detectados desde el último escaneo (no guardados):" -ForegroundColor Yellow
            & $MostrarEventos
        } else {
            Write-Host "Sin cambios desde el último escaneo." -ForegroundColor Green
        }
        return
    }

    # ---------------------------------------------------------
    # GUARDAR (S2, S12)
    # ---------------------------------------------------------
    $Db.lastScanAt = $Ahora
    $Db.files = @($Entradas)
    $Db.history = @(@($Db.history) | Where-Object { $null -ne $_ }) + @($Eventos)
    $Json = ConvertTo-Json -InputObject $Db -Depth 5

    if ($ExisteJson) {
        $item = Get-Item -LiteralPath $RutaJson -Force
        $item.Attributes = $item.Attributes -band (-bnot [IO.FileAttributes]::Hidden)
    }
    [IO.File]::WriteAllText($RutaJson, $Json, (New-Object System.Text.UTF8Encoding $false))
    $item = Get-Item -LiteralPath $RutaJson -Force
    $item.Attributes = $item.Attributes -bor [IO.FileAttributes]::Hidden

    if (-not $ExisteJson) {
        Write-Host "Línea base creada con $($Entradas.Count) archivo(s)." -ForegroundColor Green
    } elseif ($Eventos.Count -eq 0) {
        Write-Host "Sin cambios." -ForegroundColor Green
    } else {
        Write-Host "$($Eventos.Count) cambio(s) registrado(s):" -ForegroundColor Yellow
        & $MostrarEventos
    }
}
