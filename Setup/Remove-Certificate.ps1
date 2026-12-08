param([Parameter(Mandatory = $true)][string]$StateDir)

$ErrorActionPreference = 'Stop'
$path = Join-Path $StateDir 'certificate-thumbprint.txt'
if (-not (Test-Path -LiteralPath $path)) { return }
$thumbprint = (Get-Content -LiteralPath $path -Raw).Trim()
if ($thumbprint -notmatch '^[0-9A-Fa-f]{40}$') {
    throw "Invalid certificate thumbprint in $path."
}
foreach ($storeName in @('Root', 'My')) {
    $store = [System.Security.Cryptography.X509Certificates.X509Store]::new($storeName, 'LocalMachine')
    try {
        $store.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
        foreach ($cert in @($store.Certificates | Where-Object Thumbprint -eq $thumbprint)) {
            $store.Remove($cert)
        }
    }
    finally {
        $store.Close()
    }
}
Remove-Item -LiteralPath $path
