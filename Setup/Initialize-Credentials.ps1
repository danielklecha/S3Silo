param(
    [Parameter(Mandatory = $true)][string]$StateDir,
    [string]$AccessKey,
    [string]$SecretKey,
    [string]$OutputPath,
    [switch]$Regenerate
)

$ErrorActionPreference = 'Stop'
$path = Join-Path $StateDir 'credentials.json'
$hasAccessKey = -not [string]::IsNullOrWhiteSpace($AccessKey)
$hasSecretKey = -not [string]::IsNullOrWhiteSpace($SecretKey)
if ($hasAccessKey -xor $hasSecretKey) {
    throw 'AccessKey and SecretKey must be provided together.'
}

if ($hasAccessKey) {
    $accessKey = $AccessKey.Trim()
    $secretKey = $SecretKey.Trim()
    foreach ($credential in @($accessKey, $secretKey)) {
        if ($credential.IndexOf([char]0) -ge 0 -or $credential.IndexOf('"') -ge 0 -or
            $credential.IndexOf([char]13) -ge 0 -or $credential.IndexOf([char]10) -ge 0 -or
            $credential -match '\s') {
            throw 'Credentials cannot contain whitespace, quotes, or control characters.'
        }
    }
    $credentials = @{ SharpS3 = @{ Credentials = @{ $accessKey = $secretKey } } }
    $json = $credentials | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText($path, $json, [System.Text.UTF8Encoding]::new($false))
    $created = $true
}
elseif ($Regenerate -or -not (Test-Path -LiteralPath $path)) {
    function New-RandomHex([int]$byteCount) {
        $bytes = New-Object byte[] $byteCount
        $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
        try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
        return ([BitConverter]::ToString($bytes) -replace '-', '')
    }
    $accessKey = New-RandomHex 16
    $secretKey = New-RandomHex 32
    $credentials = @{ SharpS3 = @{ Credentials = @{ $accessKey = $secretKey } } }
    $json = $credentials | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText($path, $json, [System.Text.UTF8Encoding]::new($false))
    $created = $true
}
else {
    $created = $false
}

$config = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
if (-not $config.SharpS3 -or -not $config.SharpS3.Credentials -or
    @($config.SharpS3.Credentials.PSObject.Properties).Count -eq 0) {
    throw "No credentials found in $path."
}
foreach ($entry in $config.SharpS3.Credentials.PSObject.Properties) {
    if ([string]::IsNullOrWhiteSpace($entry.Name) -or $entry.Value -isnot [string] -or
        [string]::IsNullOrWhiteSpace($entry.Value)) {
        throw "Invalid credentials in $path."
    }
}

$fileAcl = [System.Security.AccessControl.FileSecurity]::new()
$fileAcl.SetAccessRuleProtection($true, $false)
foreach ($sid in @('S-1-5-18', 'S-1-5-32-544')) {
    $identity = [System.Security.Principal.SecurityIdentifier]::new($sid)
    $rule = [System.Security.AccessControl.FileSystemAccessRule]::new(
        $identity, 'FullControl', 'Allow')
    $fileAcl.AddAccessRule($rule)
}
Set-Acl -LiteralPath $path -AclObject $fileAcl

if (-not [string]::IsNullOrWhiteSpace($OutputPath)) {
    $entry = @($config.SharpS3.Credentials.PSObject.Properties)[0]
    $lines = @($entry.Name, $entry.Value)
    [System.IO.File]::WriteAllLines($OutputPath, $lines, [System.Text.UTF8Encoding]::new($false))
}
