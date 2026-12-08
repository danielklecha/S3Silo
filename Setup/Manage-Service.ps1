param(
    [Parameter(Mandatory = $true)][ValidateSet('Stop', 'Install', 'Remove')][string]$Action,
    [string]$AppDir,
    [string]$StateDir,
    [ValidateRange(1, 65535)][int]$Port = 8000
)

$ErrorActionPreference = 'Stop'
$name = 'S3Silo'
$firewallName = 'S3Silo-Inbound'
$service = Get-CimInstance -ClassName Win32_Service -Filter "Name='$name'"
if ($Action -eq 'Stop' -or $Action -eq 'Remove') {
    if ($service -and $service.State -ne 'Stopped') {
        Stop-Service -Name $name -Force
        (Get-Service -Name $name).WaitForStatus('Stopped', [TimeSpan]::FromSeconds(60))
    }
}
if ($Action -eq 'Install') {
    if (-not $AppDir -or -not $StateDir) { throw 'AppDir and StateDir are required.' }
    $exe = Join-Path $AppDir 'S3Silo.exe'
    $credentialPath = Join-Path $StateDir 'credentials.json'
    $binaryPath = "`"$exe`" --S3Silo:CredentialsFile=`"$credentialPath`""
    if ($service) {
        $result = Invoke-CimMethod -InputObject $service -MethodName Change -Arguments @{
            PathName = $binaryPath
            StartMode = 'Automatic'
            StartName = 'LocalSystem'
        }
        if ($result.ReturnValue -ne 0) { throw "Failed to update the service ($($result.ReturnValue))." }
    }
    else {
        New-Service -Name $name -DisplayName 'S3Silo' -BinaryPathName $binaryPath -StartupType Automatic | Out-Null
    }
    $rule = Get-NetFirewallRule -PolicyStore PersistentStore | Where-Object Name -eq $firewallName
    if ($rule) { $rule | Remove-NetFirewallRule }
    New-NetFirewallRule -Name $firewallName -DisplayName 'S3Silo' -Direction Inbound -Action Allow `
        -Protocol TCP -LocalPort $Port -Program $exe -Enabled True | Out-Null
    Start-Service -Name $name
    (Get-Service -Name $name).WaitForStatus('Running', [TimeSpan]::FromSeconds(60))
    $timeout = [Diagnostics.Stopwatch]::StartNew()
    do {
        $current = Get-CimInstance -ClassName Win32_Service -Filter "Name='$name'"
        if (-not $current -or $current.State -ne 'Running') {
            throw 'S3Silo stopped before its listener became available.'
        }
        $listener = Get-NetTCPConnection -State Listen | Where-Object {
            $_.LocalPort -eq $Port -and $_.OwningProcess -eq $current.ProcessId
        }
        if ($listener) { break }
        Start-Sleep -Milliseconds 500
    } while ($timeout.Elapsed.TotalSeconds -lt 30)
    if (-not $listener) { throw "S3Silo did not start listening on port $Port." }
}
if ($Action -eq 'Remove') {
    $rule = Get-NetFirewallRule -PolicyStore PersistentStore | Where-Object Name -eq $firewallName
    if ($rule) { $rule | Remove-NetFirewallRule }
    if ($service) {
        $result = Invoke-CimMethod -InputObject $service -MethodName Delete
        if ($result.ReturnValue -ne 0) { throw "Failed to delete the service ($($result.ReturnValue))." }
    }
}
