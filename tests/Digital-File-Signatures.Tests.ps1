# Pester 3.4 tests for Digital-File-Signatures (spec/Digital-File-Signatures.md, S1-S13).
# Run: Invoke-Pester .\tests\Digital-File-Signatures.Tests.ps1

$RepoRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RepoRoot 'lib\Digital-File-Signatures.ps1')

$JsonName = '.digital_file_signatures.json'

function New-TestFolder {
    $path = Join-Path $TestDrive ([guid]::NewGuid().ToString())
    New-Item -ItemType Directory -Path $path | Out-Null
    $path
}

function Read-Db {
    $params = @{}
    if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $params.DateKind = 'String' }
    [IO.File]::ReadAllText((Join-Path (Get-Location).ProviderPath $JsonName)) | ConvertFrom-Json @params
}

function Get-Sha256([string]$Name) {
    (Get-FileHash -LiteralPath (Join-Path (Get-Location).ProviderPath $Name) -Algorithm SHA256).Hash
}

function Invoke-Dfs {
    param([switch]$Status)
    Digital-File-Signatures -Status:$Status 6>$null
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
