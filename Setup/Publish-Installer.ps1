$ErrorActionPreference = 'Stop'
$project = Join-Path $PSScriptRoot '..\S3Silo\S3Silo.csproj'

$isccPath = @(
    'C:\Program Files\Inno Setup 7\ISCC.exe',
    'C:\Program Files (x86)\Inno Setup 7\ISCC.exe',
    'C:\Program Files\Inno Setup 6\ISCC.exe',
    'C:\Program Files (x86)\Inno Setup 6\ISCC.exe'
) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $isccPath) {
    $iscc = Get-Command ISCC.exe -ErrorAction SilentlyContinue
    if ($iscc) { $isccPath = $iscc.Source }
}
if (-not $isccPath) { throw 'Inno Setup compiler ISCC.exe was not found.' }

$publishDir = Join-Path ([System.IO.Path]::GetTempPath()) ('S3Silo-publish-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $publishDir | Out-Null
try {
    & dotnet publish $project -c Release -r win-x64 --self-contained false -o $publishDir
    if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed with exit code $LASTEXITCODE." }
    & $isccPath "/DPublishDir=$publishDir" (Join-Path $PSScriptRoot 'installer.iss')
    if ($LASTEXITCODE -ne 0) { throw "Inno Setup compilation failed with exit code $LASTEXITCODE." }
    Write-Host "Installer created: $(Join-Path $PSScriptRoot 'Output\S3Silo-Setup-x64.exe')"
}
finally {
    Remove-Item -LiteralPath $publishDir -Recurse -Force
}
