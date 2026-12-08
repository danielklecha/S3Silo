param([Parameter(Mandatory = $true)][string]$StateDir)

$ErrorActionPreference = 'Stop'
$thumbprintPath = Join-Path $StateDir 'certificate-thumbprint.txt'
$cert = $null
if (Test-Path -LiteralPath $thumbprintPath) {
    $thumbprint = (Get-Content -LiteralPath $thumbprintPath -Raw).Trim()
    if ($thumbprint -notmatch '^[0-9A-Fa-f]{40}$') {
        throw "Invalid certificate thumbprint in $thumbprintPath."
    }
    $cert = Get-Item -LiteralPath "Cert:\LocalMachine\My\$thumbprint" -ErrorAction Stop
    if (-not $cert.HasPrivateKey -or $cert.NotAfter -le (Get-Date)) {
        throw 'The existing S3Silo certificate is expired or has no private key.'
    }
}
else {
    $subject = 'S3Silo-' + [guid]::NewGuid().ToString('N')
    $cert = New-SelfSignedCertificate -Subject "CN=$subject" -DnsName @('localhost', $env:COMPUTERNAME) `
        -CertStoreLocation 'Cert:\LocalMachine\My' -FriendlyName 'S3Silo server' -NotAfter (Get-Date).AddYears(5)
    [System.IO.File]::WriteAllText($thumbprintPath, $cert.Thumbprint)
}

$root = [System.Security.Cryptography.X509Certificates.X509Store]::new('Root', 'LocalMachine')
try {
    $root.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
    if (-not ($root.Certificates | Where-Object Thumbprint -eq $cert.Thumbprint)) {
        $root.Add($cert)
    }
}
finally {
    $root.Close()
}
Write-Output "Using S3Silo certificate $($cert.Thumbprint)."
