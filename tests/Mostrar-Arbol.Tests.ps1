# Pester 3.4 tests for Mostrar-Arbol (spec/Mostrar-Arbol.md).
# Run: Invoke-Pester .\tests\Mostrar-Arbol.Tests.ps1

$RepoRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RepoRoot 'lib\Mostrar-Arbol.ps1')

function New-TestTree {
    $root = Join-Path $TestDrive ([guid]::NewGuid().ToString())
    New-Item -ItemType Directory -Path "$root\src\deep", "$root\dist", "$root\docs" | Out-Null
    Set-Content -Path "$root\src\app.py" -Value 'x'
    Set-Content -Path "$root\src\deep\util.py" -Value 'x'
    Set-Content -Path "$root\src\deep\trace.log" -Value 'x'
    Set-Content -Path "$root\dist\out.js" -Value 'x'
    Set-Content -Path "$root\docs\guia.md" -Value 'x'
    Set-Content -Path "$root\debug.log" -Value 'x'
    Set-Content -LiteralPath "$root\a[1].txt" -Value 'x'
    Set-Content -Path "$root\a1.txt" -Value 'x'
    $root
}

function Get-Names([string[]]$Lines) {
    # Strip branch symbols and icon: keep the last whitespace-separated token.
    , @($Lines | ForEach-Object { ($_ -split '\s+')[-1] })
}

function Set-Gitignore([string]$Root, [string[]]$Lines) {
    Set-Content -Path (Join-Path $Root '.gitignore') -Value $Lines
}

Describe 'Mostrar-Arbol' {

    BeforeEach {
        $script:Root = New-TestTree
        Push-Location $script:Root
    }

    AfterEach {
        Pop-Location
    }

    Context 'existing behavior' {

        It 'S1/S3: lists every level sorted by name' {
            $names = Get-Names (Mostrar-Arbol)
            $names | Should Be @('a[1].txt', 'a1.txt', 'debug.log', 'dist', 'out.js', 'docs', 'guia.md', 'src', 'app.py', 'deep', 'trace.log', 'util.py')
        }

        It 'S4: draws branches and indentation' {
            $lines = Mostrar-Arbol -Ruta docs
            $lines | Should Be @('└── 📝 guia.md')
        }

        It 'S5/S7: a wildcard Ruta acts as filter and keeps only folders with matches' {
            $names = Get-Names (Mostrar-Arbol *.py)
            $names | Should Be @('src', 'app.py', 'deep', 'util.py')
        }

        It 'S8: -Excluir omits exact names at any level' {
            $names = Get-Names (Mostrar-Arbol -e dist, deep)
            $names -contains 'dist' | Should Be $false
            $names -contains 'util.py' | Should Be $false
            $names -contains 'src' | Should Be $true
        }

        It 'S8: -Excluir with brackets matches the exact name only' {
            $names = Get-Names (Mostrar-Arbol -e 'a[1].txt')
            $names -contains 'a[1].txt' | Should Be $false
            $names -contains 'a1.txt' | Should Be $true
        }

        It 'S8: -Excluir accepts pipeline input' {
            $names = Get-Names ('dist' | Mostrar-Arbol)
            $names -contains 'dist' | Should Be $false
        }

        It 'S9: -Gitignore honors names with a trailing slash and skips comments' {
            Set-Gitignore $script:Root @('# comment', '', 'dist/')
            $names = Get-Names (Mostrar-Arbol -g)
            $names -contains 'dist' | Should Be $false
            $names -contains 'docs' | Should Be $true
        }

        It 'S11: a missing Ruta prints nothing' {
            Mostrar-Arbol -Ruta .\nope | Should BeNullOrEmpty
        }
    }

    Context 'fix: -Gitignore leading slash and wildcards' {

        It 'S9: a leading slash is removed (/dist/ excludes dist)' {
            Set-Gitignore $script:Root @('/dist/')
            $names = Get-Names (Mostrar-Arbol -g)
            $names -contains 'dist' | Should Be $false
            $names -contains 'out.js' | Should Be $false
        }

        It 'S9: wildcard patterns exclude matching files at any level' {
            Set-Gitignore $script:Root @('*.log')
            $names = Get-Names (Mostrar-Arbol -g)
            $names -contains 'debug.log' | Should Be $false
            $names -contains 'trace.log' | Should Be $false
            $names -contains 'util.py' | Should Be $true
        }

        It 'S8: -Excluir accepts wildcard patterns' {
            $names = Get-Names (Mostrar-Arbol -e '*.log')
            $names -contains 'debug.log' | Should Be $false
            $names -contains 'trace.log' | Should Be $false
        }

        It 'S7/S8: a filtered folder whose only matches are excluded is hidden' {
            Mostrar-Arbol *.log -e '*.log' | Should BeNullOrEmpty
        }
    }
}
