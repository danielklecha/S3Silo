param(
    [Parameter(Mandatory = $true)][string]$AppDir,
    [Parameter(Mandatory = $true)][ValidateSet('http', 'https')][string]$Scheme,
    [Parameter(Mandatory = $true)][ValidateRange(1, 65535)][int]$Port,
    [Parameter(Mandatory = $true)][string]$DataDir,
    [Parameter(Mandatory = $true)][string]$StateDir
)

$ErrorActionPreference = 'Stop'
if (-not [System.IO.Path]::IsPathRooted($DataDir)) {
    throw 'The data directory must be an absolute path.'
}
foreach ($directory in @((Join-Path $DataDir '.s3data'), (Join-Path $DataDir '.s3upload'))) {
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
    $acl = Get-Acl -LiteralPath $directory
    $identity = [System.Security.Principal.SecurityIdentifier]::new('S-1-5-18')
    $acl.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new(
        $identity, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    Set-Acl -LiteralPath $directory -AclObject $acl
}
$path = Join-Path $AppDir 'appsettings.Production.json'
if (-not (Test-Path -LiteralPath $path)) {
    throw 'The published appsettings.Production.json was not found.'
}
$config = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
$endpoint = @{ Url = "${Scheme}://0.0.0.0:$Port" }
if ($Scheme -eq 'https') {
    $endpointName = 'Https'
    $thumbprint = (Get-Content -LiteralPath (Join-Path $StateDir 'certificate-thumbprint.txt') -Raw).Trim()
    if ($thumbprint -notmatch '^[0-9A-Fa-f]{40}$') { throw 'Invalid certificate thumbprint.' }
    $cert = Get-Item -LiteralPath "Cert:\LocalMachine\My\$thumbprint"
    $subject = $cert.GetNameInfo([System.Security.Cryptography.X509Certificates.X509NameType]::SimpleName, $false)
    $endpoint.Certificate = @{
        Subject = $subject
        Store = 'My'
        Location = 'LocalMachine'
        AllowInvalid = $true
    }
}
else {
    $endpointName = 'Http'
}
$endpoints = @{}
$endpoints[$endpointName] = $endpoint
$config | Add-Member -NotePropertyName Kestrel -NotePropertyValue @{
    Endpoints = $endpoints
} -Force
if (-not $config.SharpS3) {
    $config | Add-Member -NotePropertyName SharpS3 -NotePropertyValue ([pscustomobject]@{})
}
$config.SharpS3 | Add-Member -NotePropertyName FileSystem -NotePropertyValue @{
    RootDirectory = Join-Path $DataDir '.s3data'
    UploadDirectory = Join-Path $DataDir '.s3upload'
} -Force
[System.IO.File]::WriteAllText($path, ($config | ConvertTo-Json -Depth 20), [System.Text.UTF8Encoding]::new($false))
