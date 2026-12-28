# Empacota o GrandoJ TUI para Windows: zip com grandoj.exe, runtime
# completo e icone. Descompacte em qualquer pasta e rode bin\grandoj.exe;
# nada e instalado no registro e nenhuma dependencia alem do Windows.
#
# Uso: scripts\grandoj\package-windows.ps1 [-Out DIR]
# O nome do artefato e estavel entre releases (links releases/latest
# do README); a versao vai no arquivo VERSION dentro do pacote.
param([string]$Out = "dist")
$ErrorActionPreference = "Stop"

$root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
Set-Location $root

$version = (Get-Content VERSION -Raw).Trim()
$exe = Join-Path $root "build\bin\grandoj.exe"
if (-not (Test-Path $exe)) {
    throw "package-windows.ps1: build\bin\grandoj.exe nao existe; compile antes"
}
$binVersion = (& $exe --version | Select-Object -First 1) -replace '^GrandoJ TUI ', ''
if ($binVersion -ne $version) {
    throw "package-windows.ps1: versao divergente: VERSION=$version, binario=$binVersion"
}

$name = "grandoj-windows-x86_64"
New-Item -ItemType Directory -Force $Out | Out-Null
$outFull = (Resolve-Path $Out).Path
$work = Join-Path ([System.IO.Path]::GetTempPath()) ([System.Guid]::NewGuid().ToString())
$pkg = Join-Path $work $name
New-Item -ItemType Directory -Force $pkg | Out-Null

try {
    cmake --install build --prefix $pkg | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "cmake --install falhou" }
    Copy-Item LICENSE.txt, README.md, CHANGELOG.md, VERSION $pkg
    Set-Content -Path (Join-Path $pkg "portable") -Value "GrandoJ portatil: config e estado ficam em data/ nesta pasta. Apague este arquivo para usar as pastas do sistema."
    if (Test-Path runtime\grandoj.png) {
        Copy-Item runtime\grandoj.png (Join-Path $pkg "grandoj.png")
    }

    foreach ($required in @(
        "bin\grandoj.exe",
        "share\grandoj\runtime\lua\grandoj\init.lua",
        "LICENSE.txt"
    )) {
        if (-not (Test-Path (Join-Path $pkg $required))) {
            throw "package-windows.ps1: arquivo obrigatorio ausente no pacote: $required"
        }
    }

    $zip = Join-Path $outFull "$name.zip"
    if (Test-Path $zip) { Remove-Item $zip }
    Compress-Archive -Path $pkg -DestinationPath $zip
    Write-Host "Artefato em $outFull :"
    Get-Item $zip | Format-List Name, Length
    (Get-FileHash $zip -Algorithm SHA256).Hash
} finally {
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
