# Pester 3.4 tests for Digital-File-Signatures (spec/Digital-File-Signatures.md, S1-S28).
# Run: Invoke-Pester .\tests\Digital-File-Signatures.Tests.ps1

$RepoRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RepoRoot 'lib\Digital-File-Signatures.ps1')

$JsonName = '.digital_file_signatures.json'
$HasImportExcel = [bool](Get-Module -ListAvailable -Name ImportExcel)

function New-TestFolder {
    $path = Join-Path $TestDrive ([guid]::NewGuid().ToString())
    New-Item -ItemType Directory -Path $path | Out-Null
    $path
}

function Read-JsonFile([string]$Path) {
    $params = @{}
    if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $params.DateKind = 'String' }
    [IO.File]::ReadAllText($Path) | ConvertFrom-Json @params
}

function Read-Db([string]$Folder = '.') {
    Read-JsonFile (Join-Path (Resolve-Path -LiteralPath $Folder).ProviderPath $JsonName)
}

function Get-Sha256([string]$Name) {
    (Get-FileHash -LiteralPath (Join-Path (Get-Location).ProviderPath $Name) -Algorithm SHA256).Hash
}

function Get-JsonHash([string]$Folder = '.') {
    (Get-FileHash -LiteralPath (Join-Path (Resolve-Path -LiteralPath $Folder).ProviderPath $JsonName) -Algorithm SHA256).Hash
}

function Invoke-Dfs {
    Digital-File-Signatures @args 6>$null
}

function Get-ScreenText {
    # Captures Write-Host output (information stream 6) as one string.
    (Digital-File-Signatures @args 6>&1 | Out-String)
}

function Get-Entry($Db, [string]$Name) {
    @($Db.files) | Where-Object { $_.name -eq $Name }
}

function Get-Events($Db, [string]$EventName) {
    # Leading comma keeps a one-item array from being unrolled (5.1 has no .Count on PSCustomObject).
    , @(@($Db.history) | Where-Object { $_.event -eq $EventName })
}

Describe 'Digital-File-Signatures' {

    BeforeEach {
        Push-Location (New-TestFolder)
        Set-Content -Path 'a.txt' -Value 'alpha'
        Set-Content -Path 'b.txt' -Value 'bravo'
    }

    AfterEach {
        Pop-Location
    }

    It 'S3: creates the baseline with every file, its hash and an added event' {
        Invoke-Dfs
        $db = Read-Db
        $db.version | Should Be 1
        $db.algorithm | Should Be 'SHA256'
        @($db.files).Count | Should Be 2
        $a = Get-Entry $db 'a.txt'
        $a.hash | Should Be (Get-Sha256 'a.txt')
        $a.currentHash | Should Be $a.hash
        $a.status | Should Be 'present'
        $a.hashedAt | Should Not BeNullOrEmpty
        (Get-Events $db 'added').Count | Should Be 2
    }

    It 'S2: the JSON is hidden and excluded from the tracked files' {
        Invoke-Dfs
        $item = Get-Item -LiteralPath $JsonName -Force
        ($item.Attributes -band [IO.FileAttributes]::Hidden) | Should Be ([IO.FileAttributes]::Hidden)
        Get-Entry (Read-Db) $JsonName | Should BeNullOrEmpty
        { Invoke-Dfs } | Should Not Throw
    }

    It 'S1: tracks hidden files but not subfolders' {
        Set-Content -Path 'h.txt' -Value 'hidden'
        (Get-Item 'h.txt').Attributes = 'Hidden'
        New-Item -ItemType Directory -Path 'sub' | Out-Null
        Set-Content -Path 'sub\c.txt' -Value 'charlie'
        Invoke-Dfs
        $db = Read-Db
        Get-Entry $db 'h.txt' | Should Not BeNullOrEmpty
        @($db.files).Count | Should Be 3
    }

    It 'S4/S11: a new file is added on a later run' {
        Invoke-Dfs
        Set-Content -Path 'c.txt' -Value 'charlie'
        Invoke-Dfs
        $db = Read-Db
        (Get-Entry $db 'c.txt').status | Should Be 'present'
        (Get-Events $db 'added').Count | Should Be 3
    }

    It 'S5/S6: a modification keeps the baseline and is logged once' {
        Invoke-Dfs
        $baseline = Get-Sha256 'a.txt'
        Set-Content -Path 'a.txt' -Value 'tampered'
        Invoke-Dfs
        Invoke-Dfs
        $db = Read-Db
        $a = Get-Entry $db 'a.txt'
        $a.hash | Should Be $baseline
        $a.currentHash | Should Be (Get-Sha256 'a.txt')
        $a.status | Should Be 'modified'
        (Get-Events $db 'modified').Count | Should Be 1
    }

    It 'S6: a second, different modification is logged again' {
        Invoke-Dfs
        Set-Content -Path 'a.txt' -Value 'tampered'
        Invoke-Dfs
        Set-Content -Path 'a.txt' -Value 'tampered again'
        Invoke-Dfs
        (Get-Events (Read-Db) 'modified').Count | Should Be 2
    }

    It 'S7: restoring the original content logs reverted' {
        Invoke-Dfs
        Set-Content -Path 'a.txt' -Value 'tampered'
        Invoke-Dfs
        Set-Content -Path 'a.txt' -Value 'alpha'
        Invoke-Dfs
        $db = Read-Db
        (Get-Entry $db 'a.txt').status | Should Be 'present'
        (Get-Events $db 'reverted').Count | Should Be 1
    }

    It 'S8: a deleted file is marked missing once' {
        Invoke-Dfs
        Remove-Item 'b.txt'
        Invoke-Dfs
        Invoke-Dfs
        $db = Read-Db
        (Get-Entry $db 'b.txt').status | Should Be 'missing'
        (Get-Events $db 'missing').Count | Should Be 1
    }

    It 'S9: a renamed file keeps its baseline and logs renamed with previousName' {
        Invoke-Dfs
        $baseline = Get-Sha256 'b.txt'
        Rename-Item 'b.txt' 'b-final.txt'
        Invoke-Dfs
        $db = Read-Db
        Get-Entry $db 'b.txt' | Should BeNullOrEmpty
        $entry = Get-Entry $db 'b-final.txt'
        $entry.hash | Should Be $baseline
        $entry.status | Should Be 'present'
        $renamed = Get-Events $db 'renamed'
        $renamed.Count | Should Be 1
        $renamed[0].previousName | Should Be 'b.txt'
        $renamed[0].name | Should Be 'b-final.txt'
        (Get-Events $db 'missing').Count | Should Be 0
        (Get-Events $db 'added').Count | Should Be 2
    }

    It 'S9: a file renamed after being marked missing is also detected' {
        Invoke-Dfs
        Move-Item 'b.txt' '..\b.bak'
        Invoke-Dfs
        Move-Item '..\b.bak' 'b-back.txt'
        Invoke-Dfs
        $db = Read-Db
        (Get-Entry $db 'b-back.txt').status | Should Be 'present'
        (Get-Events $db 'renamed').Count | Should Be 1
    }

    It 'S10: a missing file that reappears logs restored' {
        Invoke-Dfs
        Remove-Item 'b.txt'
        Invoke-Dfs
        Set-Content -Path 'b.txt' -Value 'bravo'
        Invoke-Dfs
        $db = Read-Db
        (Get-Entry $db 'b.txt').status | Should Be 'present'
        (Get-Events $db 'restored').Count | Should Be 1
    }

    It 'S12: event timestamps are ISO 8601 with a time zone offset' {
        Invoke-Dfs
        $at = [string](@((Read-Db).history)[0].at)
        $at | Should Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?([+-]\d{2}:\d{2}|Z)$'
    }

    It 'S13: -Status writes nothing when the JSON exists' {
        Invoke-Dfs
        $before = (Get-FileHash -LiteralPath $JsonName -Algorithm SHA256).Hash
        Set-Content -Path 'a.txt' -Value 'tampered'
        Remove-Item 'b.txt'
        Invoke-Dfs -Status
        (Get-FileHash -LiteralPath $JsonName -Algorithm SHA256).Hash | Should Be $before
    }

    It 'S13: -Status does not create the JSON when there is no baseline' {
        Invoke-Dfs -Status
        Test-Path -LiteralPath $JsonName | Should Be $false
    }

    It 'reports an error and does not overwrite a corrupted JSON' {
        Set-Content -Path $JsonName -Value '{ not json'
        $err = $null
        Digital-File-Signatures -ErrorVariable err -ErrorAction SilentlyContinue 6>$null
        @($err).Count | Should BeGreaterThan 0
        Get-Content -LiteralPath $JsonName -Raw | Should Match 'not json'
    }

    It 'S12: timestamps are preserved unchanged across runs' {
        Invoke-Dfs
        $raw = [IO.File]::ReadAllText((Join-Path (Get-Location).ProviderPath $JsonName))
        $created = [regex]::Match($raw, '"createdAt":\s*"([^"]+)"').Groups[1].Value
        Invoke-Dfs
        $raw = [IO.File]::ReadAllText((Join-Path (Get-Location).ProviderPath $JsonName))
        [regex]::Match($raw, '"createdAt":\s*"([^"]+)"').Groups[1].Value | Should BeExactly $created
    }
}

Describe 'Digital-File-Signatures: recursive modes' {

    BeforeEach {
        Push-Location (New-TestFolder)
        Set-Content -Path 'a.txt' -Value 'alpha'
        New-Item -ItemType Directory -Path 'sub1\deep', 'sub2' | Out-Null
        Set-Content -Path 'sub1\c.txt' -Value 'charlie'
        Set-Content -Path 'sub1\deep\d.txt' -Value 'delta'
        Set-Content -Path 'sub2\e.txt' -Value 'echo'
    }

    AfterEach {
        Pop-Location
    }

    It 'S1: without -Recurse only the current folder is tracked' {
        Invoke-Dfs
        @((Read-Db).files).Count | Should Be 1
    }

    It 'S14: -Recurse tracks the whole tree with relative paths in one root JSON' {
        Invoke-Dfs -Recurse
        $db = Read-Db
        $db.recurse | Should Be $true
        $names = @($db.files | ForEach-Object { $_.name } | Sort-Object)
        $names | Should Be @('a.txt', 'sub1\c.txt', 'sub1\deep\d.txt', 'sub2\e.txt')
        Test-Path -LiteralPath "sub1\$JsonName" | Should Be $false
    }

    It 'S14: -Recurse includes hidden folders' {
        New-Item -ItemType Directory -Path 'hid' | Out-Null
        Set-Content -Path 'hid\h.txt' -Value 'hotel'
        (Get-Item 'hid').Attributes = 'Hidden, Directory'
        Invoke-Dfs -Recurse
        @((Read-Db).files | Where-Object { $_.name -eq 'hid\h.txt' }).Count | Should Be 1
    }

    It 'S2: nested JSON files are excluded in recursive mode' {
        Push-Location 'sub2'; Invoke-Dfs; Pop-Location
        Invoke-Dfs -Recurse
        @((Read-Db).files | Where-Object { $_.name -like "*$JsonName" }).Count | Should Be 0
    }

    It 'S15: a recursive JSON keeps recursing without -Recurse' {
        Invoke-Dfs -Recurse
        Set-Content -Path 'sub2\f.txt' -Value 'foxtrot'
        Invoke-Dfs
        $db = Read-Db
        @($db.files | Where-Object { $_.name -eq 'sub2\f.txt' }).Count | Should Be 1
        (Get-Events $db 'missing').Count | Should Be 0
    }

    It 'S16: -Recurse upgrades an existing flat JSON' {
        Invoke-Dfs
        Invoke-Dfs -Recurse
        $db = Read-Db
        $db.recurse | Should Be $true
        @($db.files).Count | Should Be 4
        (Get-Events $db 'added').Count | Should Be 4
    }

    It 'S17: a file moved to another folder logs moved and keeps its baseline' {
        Invoke-Dfs -Recurse
        $baseline = Get-Sha256 'sub1\c.txt'
        Move-Item 'sub1\c.txt' 'sub2\c.txt'
        Invoke-Dfs
        $db = Read-Db
        $entry = Get-Entry $db 'sub2\c.txt'
        $entry.hash | Should Be $baseline
        $moved = Get-Events $db 'moved'
        $moved.Count | Should Be 1
        $moved[0].previousName | Should Be 'sub1\c.txt'
        (Get-Events $db 'renamed').Count | Should Be 0
        (Get-Events $db 'missing').Count | Should Be 0
    }

    It 'S9: a rename inside a subfolder still logs renamed in recursive mode' {
        Invoke-Dfs -Recurse
        Rename-Item 'sub1\c.txt' 'c2.txt'
        Invoke-Dfs
        $db = Read-Db
        (Get-Events $db 'renamed').Count | Should Be 1
        (Get-Events $db 'moved').Count | Should Be 0
    }

    It 'S18: -PerFolder keeps one flat JSON in every folder' {
        Invoke-Dfs -Recurse -PerFolder
        foreach ($f in '.', 'sub1', 'sub1\deep', 'sub2') {
            $db = Read-Db $f
            $db.recurse | Should Be $false
            @($db.files).Count | Should Be 1
        }
    }

    It 'S18: -PerFolder resumes existing JSON files' {
        Push-Location 'sub2'; Invoke-Dfs; Pop-Location
        $created = (Read-Db 'sub2').createdAt
        Set-Content -Path 'sub2\e.txt' -Value 'tampered'
        Invoke-Dfs -Recurse -PerFolder
        $db = Read-Db 'sub2'
        $db.createdAt | Should Be $created
        (Get-Events $db 'modified').Count | Should Be 1
    }

    It 'S19: -PerFolder refuses a tree with a recursive JSON and writes nothing' {
        Push-Location 'sub1'; Invoke-Dfs -Recurse; Pop-Location
        $before = Get-JsonHash 'sub1'
        $err = $null
        Digital-File-Signatures -Recurse -PerFolder -ErrorVariable err -ErrorAction SilentlyContinue 6>$null
        @($err).Count | Should BeGreaterThan 0
        Get-JsonHash 'sub1' | Should Be $before
        Test-Path -LiteralPath $JsonName | Should Be $false
        Test-Path -LiteralPath "sub2\$JsonName" | Should Be $false
    }

    It 'S20: junctions are not followed' {
        New-Item -ItemType Junction -Path 'loop' -Target (Get-Location).ProviderPath | Out-Null
        try {
            Invoke-Dfs -Recurse
            @((Read-Db).files | Where-Object { $_.name -like 'loop\*' }).Count | Should Be 0
        } finally {
            (Get-Item -LiteralPath 'loop' -Force).Delete()
        }
    }
}

Describe 'Digital-File-Signatures: reports' {

    BeforeEach {
        Push-Location (New-TestFolder)
        Set-Content -Path 'a.txt' -Value 'alpha'
        Set-Content -Path 'b.pdf' -Value 'bravo'
        New-Item -ItemType Directory -Path 'sub' | Out-Null
        Set-Content -Path 'sub\c.pdf' -Value 'charlie'
        Invoke-Dfs -Recurse
        Set-Content -Path 'a.txt' -Value 'tampered'
        $script:Out = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        New-Item -ItemType Directory -Path $script:Out | Out-Null
    }

    AfterEach {
        Pop-Location
    }

    It 'S13/S21: -Detail and -Export never write the JSON' {
        $before = Get-JsonHash
        Invoke-Dfs -Detail History
        Invoke-Dfs -Detail Hashes -Export (Join-Path $script:Out 'r.json')
        Get-JsonHash | Should Be $before
    }

    It 'S21/S22: Summary shows totals only' {
        $text = Get-ScreenText -Detail Summary
        $text | Should Match '3'
        $text | Should Not Match 'b\.pdf'
    }

    It 'S21/S22: -Status equals Files: names but no hashes' {
        $text = Get-ScreenText -Status
        $text | Should Match 'b\.pdf'
        $text | Should Not Match (Get-Sha256 'b.pdf')
    }

    It 'S21/S22: Hashes shows full hashes but no history' {
        $text = Get-ScreenText -Detail Hashes
        $text | Should Match (Get-Sha256 'b.pdf')
        $text | Should Not Match 'added'
    }

    It 'S21/S22: History shows past and pending events' {
        $text = Get-ScreenText -Detail History
        $text | Should Match 'added'
        $text | Should Match 'modified'
    }

    It 'S21: exported JSON content grows with the level' {
        $p = Join-Path $script:Out 'r.json'
        Invoke-Dfs -Detail Summary -Export $p
        $r = Read-JsonFile $p
        $r.summary.files | Should Be 3
        $r.summary.modified | Should Be 1
        $r.summary.pending | Should Be 1
        $r.PSObject.Properties['files'] | Should BeNullOrEmpty

        Invoke-Dfs -Detail Files -Export $p
        $r = Read-JsonFile $p
        @($r.files).Count | Should Be 3
        @($r.files)[0].PSObject.Properties['hash'] | Should BeNullOrEmpty

        Invoke-Dfs -Detail Hashes -Export $p
        $r = Read-JsonFile $p
        (@($r.files) | Where-Object { $_.name -eq 'b.pdf' }).hash | Should Be (Get-Sha256 'b.pdf')
        $r.PSObject.Properties['history'] | Should BeNullOrEmpty

        Invoke-Dfs -Detail History -Export $p
        $r = Read-JsonFile $p
        @($r.history).Count | Should Be 4
        @(@($r.history) | Where-Object { $_.pending }).Count | Should Be 1
    }

    It 'S23: -Name filters files and events by relative path' {
        $p = Join-Path $script:Out 'r.json'
        Invoke-Dfs -Detail History -Name 'sub\*' -Export $p
        $r = Read-JsonFile $p
        @($r.files | ForEach-Object { $_.name }) | Should Be @('sub\c.pdf')
        @($r.history | ForEach-Object { $_.name }) | Should Be @('sub\c.pdf')
    }

    It 'S24: -Since filters events by detection date' {
        $p = Join-Path $script:Out 'r.json'
        Invoke-Dfs -Detail History -Since (Get-Date).AddDays(1) -Export $p
        $r = Read-JsonFile $p
        @($r.history | Where-Object { $_ }).Count | Should Be 0
    }

    It 'S25: -PerFolder report joins every folder and flags folders without baseline' {
        Remove-Item -LiteralPath $JsonName -Force
        Push-Location 'sub'; Invoke-Dfs; Pop-Location
        New-Item -ItemType Directory -Path 'empty' | Out-Null
        $p = Join-Path $script:Out 'r.json'
        Invoke-Dfs -Recurse -PerFolder -Detail Files -Export $p
        $r = Read-JsonFile $p
        @($r.files | ForEach-Object { $_.name }) | Should Be @('sub\c.pdf')
        $r.summary.foldersWithoutBaseline | Should Be 2
        Test-Path -LiteralPath $JsonName | Should Be $false
    }

    It 'S26: -Export replaces an existing file' {
        $p = Join-Path $script:Out 'r.json'
        Set-Content -Path $p -Value 'old content'
        Invoke-Dfs -Detail Summary -Export $p
        Get-Content -LiteralPath $p -Raw | Should Not Match 'old content'
    }

    It 'S26: an unsupported extension is an error and writes nothing' {
        $p = Join-Path $script:Out 'r.txt'
        $err = $null
        Digital-File-Signatures -Export $p -ErrorVariable err -ErrorAction SilentlyContinue 6>$null
        @($err).Count | Should BeGreaterThan 0
        Test-Path -LiteralPath $p | Should Be $false
    }

    It 'S27: CSV uses the Windows list separator and a UTF-8 BOM' {
        $p = Join-Path $script:Out 'r.csv'
        Invoke-Dfs -Detail Hashes -Export $p
        $bytes = [IO.File]::ReadAllBytes($p)
        ($bytes[0..2] -join ',') | Should Be '239,187,191'
        $sep = (Get-Culture).TextInfo.ListSeparator
        $header = ([IO.File]::ReadAllLines($p))[0]
        $header | Should Match ([regex]::Escape("`"name`"$sep"))
        @(Import-Csv -LiteralPath $p -Delimiter $sep).Count | Should Be 3
    }

    It 'S28: .xlsx without ImportExcel is an error and writes nothing' -Skip:$HasImportExcel {
        $p = Join-Path $script:Out 'r.xlsx'
        $err = $null
        Digital-File-Signatures -Detail History -Export $p -ErrorVariable err -ErrorAction SilentlyContinue 6>$null
        @($err).Count | Should BeGreaterThan 0
        $err[0].Exception.Message | Should Match 'Install-Module ImportExcel'
        Test-Path -LiteralPath $p | Should Be $false
    }

    It 'S28/S32: .xlsx with -Duplicates adds the Duplicates sheet' -Skip:(-not $HasImportExcel) {
        Set-Content -Path 'copy.pdf' -Value 'bravo'
        $p = Join-Path $script:Out 'd.xlsx'
        Invoke-Dfs -Detail Files -Duplicates -Export $p
        $sheets = @(Get-ExcelSheetInfo -Path $p | ForEach-Object { $_.Name })
        $sheets | Should Be @('Summary', 'Files', 'Duplicates')
        @(Import-Excel -Path $p -WorksheetName Duplicates).Count | Should Be 2
    }

    It 'S28: .xlsx with ImportExcel has one sheet per cumulative block' -Skip:(-not $HasImportExcel) {
        $p = Join-Path $script:Out 'r.xlsx'
        Invoke-Dfs -Detail History -Export $p
        $sheets = @(Get-ExcelSheetInfo -Path $p | ForEach-Object { $_.Name })
        $sheets | Should Be @('Summary', 'Files', 'History')
        @(Import-Excel -Path $p -WorksheetName Files).Count | Should Be 3
    }
}

Describe 'Digital-File-Signatures: duplicates' {

    BeforeEach {
        Push-Location (New-TestFolder)
        New-Item -ItemType Directory -Path 'sub' | Out-Null
        Set-Content -Path 'a.txt' -Value 'alpha'
        Set-Content -Path 'b.pdf' -Value 'bravo'
        Set-Content -Path 'sub\b-copy.pdf' -Value 'bravo'
        Set-Content -Path 'sub\b-copy2.pdf' -Value 'bravo'
        Set-Content -Path 'c.txt' -Value 'charlie'
        Set-Content -Path 'sub\c.txt' -Value 'charlie'
        Set-Content -Path 'd.txt' -Value 'delta'
        Invoke-Dfs -Recurse
        $script:Out = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        New-Item -ItemType Directory -Path $script:Out | Out-Null
        $script:P = Join-Path $script:Out 'r.json'
    }

    AfterEach {
        Pop-Location
    }

    It 'S30: the summary counts groups, files and recoverable bytes' {
        Invoke-Dfs -Detail Summary -Export $script:P
        $s = (Read-JsonFile $script:P).summary
        $s.duplicateGroups | Should Be 2
        $s.duplicateFiles | Should Be 5
        # 'bravo' + CRLF = 7 bytes (2 extra copies), 'charlie' + CRLF = 9 bytes (1 extra copy)
        $s.duplicateBytes | Should Be 23
    }

    It 'S29: missing files are not duplicates' {
        Remove-Item 'sub\c.txt'
        Invoke-Dfs -Detail Summary -Export $script:P
        (Read-JsonFile $script:P).summary.duplicateGroups | Should Be 1
    }

    It 'S29: duplicates use the current hash, not the baseline' {
        Set-Content -Path 'd.txt' -Value 'alpha'
        Invoke-Dfs -Detail Summary -Export $script:P
        (Read-JsonFile $script:P).summary.duplicateGroups | Should Be 3
    }

    It 'S29: -PerFolder finds duplicates across folders' {
        Remove-Item -LiteralPath $JsonName -Force
        Invoke-Dfs -Recurse -PerFolder
        Invoke-Dfs -Recurse -PerFolder -Detail Summary -Export $script:P
        (Read-JsonFile $script:P).summary.duplicateGroups | Should Be 2
    }

    It 'S31: -Duplicates lists each group on screen; other reports do not' {
        $text = Get-ScreenText -Detail Summary -Duplicates
        $text | Should Match 'Archivos duplicados'
        $text | Should Match ([regex]::Escape('sub\b-copy2.pdf'))
        Get-ScreenText -Detail Summary | Should Not Match 'Archivos duplicados'
    }

    It 'S31/S32: exported groups are sorted by recoverable space' {
        Invoke-Dfs -Duplicates -Export $script:P
        $rows = @((Read-JsonFile $script:P).duplicates)
        $rows.Count | Should Be 5
        $first = @($rows | Where-Object { $_.group -eq 1 } | ForEach-Object { $_.name } | Sort-Object)
        $first | Should Be @('b.pdf', 'sub\b-copy.pdf', 'sub\b-copy2.pdf')
        $rows[0].hash | Should Be (Get-Sha256 'b.pdf')
        $rows[0].size | Should Be 7
    }

    It 'S32: CSV with -Duplicates exports the duplicates table' {
        $csv = Join-Path $script:Out 'd.csv'
        Invoke-Dfs -Detail Hashes -Duplicates -Export $csv
        $sep = (Get-Culture).TextInfo.ListSeparator
        ([IO.File]::ReadAllLines($csv))[0] | Should Match ('^"group"' + [regex]::Escape($sep))
        @(Import-Csv -LiteralPath $csv -Delimiter $sep).Count | Should Be 5
    }

    It 'S13/S32: -Duplicates never writes the JSON' {
        $before = Get-JsonHash
        Invoke-Dfs -Duplicates
        Get-JsonHash | Should Be $before
    }

    It 'S33: -Name filters before grouping' {
        Invoke-Dfs -Duplicates -Name '*.pdf' -Export $script:P
        $r = Read-JsonFile $script:P
        $r.summary.duplicateGroups | Should Be 1
        @($r.duplicates).Count | Should Be 3
    }
}