param([string]$BuildDir = (Join-Path $PSScriptRoot '..\S3Silo\bin\Release\net10.0\win-x64'))

$ErrorActionPreference = 'Stop'
Import-Module Microsoft.PowerShell.Security
$setup = $PSScriptRoot
$root = Join-Path ([System.IO.Path]::GetTempPath()) ('S3Silo-tests-' + [guid]::NewGuid().ToString('N'))
$process = $null

function Assert($condition, [string]$message) {
    if (-not $condition) { throw $message }
}

# ACL application and certificate-store lookup are mocked to keep the test unprivileged.
function Set-Acl {
    param([string]$LiteralPath, $AclObject)
    if ($LiteralPath -like '*settings') {
        $rules = @($AclObject.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]))
        Assert ($rules.Count -eq 2) 'The state directory must have exactly two explicit access rules.'
        Assert ($AclObject.AreAccessRulesProtected) 'State directory ACL must not inherit permissions.'
    }
}
function Get-Item {
    param([string]$LiteralPath)
    if ($LiteralPath -like 'Cert:\LocalMachine\My\*') {
        $cert = [pscustomobject]@{}
        $cert | Add-Member -MemberType ScriptMethod -Name GetNameInfo -Value { 'S3Silo-test' }
        return $cert
    }
    return Microsoft.PowerShell.Management\Get-Item -LiteralPath $LiteralPath
}
function Start-IsolatedServer([string]$app, [string]$environment) {
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = (Get-Command dotnet.exe).Source
    $startInfo.Arguments = '"{0}"' -f (Join-Path $app 'S3Silo.dll')
    $startInfo.WorkingDirectory = $app
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    foreach ($key in @($startInfo.EnvironmentVariables.Keys)) {
        if ($key -like 'SharpS3__*' -or $key -like 'S3Silo__*') {
            $startInfo.EnvironmentVariables.Remove($key)
        }
    }
    $startInfo.EnvironmentVariables['ASPNETCORE_ENVIRONMENT'] = $environment
    $startInfo.EnvironmentVariables['DOTNET_ENVIRONMENT'] = $environment
    if ($environment -eq 'Development') {
        $startInfo.EnvironmentVariables['SharpS3__Credentials__AdditionalTestKey'] = 'AdditionalTestSecret'
    }
    $server = [System.Diagnostics.Process]::new()
    $server.StartInfo = $startInfo
    [void]$server.Start()
    return @{
        Process = $server
        Output = $server.StandardOutput.ReadToEndAsync()
        Error = $server.StandardError.ReadToEndAsync()
    }
}

try {
    $installerScript = Get-Content -LiteralPath (Join-Path $setup 'installer.iss') -Raw
    $installerPascal = Get-Content -LiteralPath (Join-Path $setup 'installer.pas') -Raw
    Assert ($installerScript -match '(?m)^LicenseFile=\.\.\\LICENSE\.txt\r?$') 'The installer must display the license before installation.'
    Assert ($installerScript -match '(?m)^Source: "\.\.\\LICENSE\.txt"; DestDir: "\{app\}";') 'The installer must install LICENSE.txt.'
    Assert ($installerScript -notmatch 'Description: "View the license"') 'The post-install license checkbox must remain disabled.'
    Assert ($installerPascal -match 'Select Installation Type') 'The installer must offer an express and advanced installation type.'
    Assert ($installerPascal -match 'Express Installation \(Recommended\)') 'Express installation must be offered as the recommended type.'
    Assert ($installerPascal -match 'Advanced Installation') 'Advanced installation must be offered as an option.'
    Assert ($installerPascal -match 'function ShouldSkipPage') 'The installer must skip customization pages in express mode.'
    Assert ($installerPascal -match '\(PageID <> wpReady\)') 'Express installation must keep the Ready summary page visible.'
    Assert ($installerPascal -match 'CurPageID = wpReady') 'The Ready summary page must display generated credentials.'
    Assert ($installerPascal -match "Result := ParameterOrPrevious\('PORT', '8000'\)") 'Express installation must use port 8000 by default.'
    Assert ($installerPascal -match "Lowercase\(ParameterOrPrevious\('SCHEME', 'https'\)") 'Express installation must use HTTPS by default.'

    $app = Join-Path $root 'app'
    $state = Join-Path $root 'settings'
    $data = Join-Path $root 'data'
    New-Item -ItemType Directory -Path $app -Force | Out-Null
    Get-ChildItem -LiteralPath $BuildDir -File | Where-Object {
        $_.Extension -in @('.dll', '.exe') -or $_.Name -in @('S3Silo.deps.json', 'S3Silo.runtimeconfig.json')
    } | Copy-Item -Destination $app
    Copy-Item (Join-Path $setup '..\S3Silo\appsettings.json') (Join-Path $app 'appsettings.json')
    Copy-Item (Join-Path $setup '..\S3Silo\appsettings.Production.json') (Join-Path $app 'appsettings.Production.json')

    & (Join-Path $setup 'Initialize-State.ps1') -StateDir $state
    & (Join-Path $setup 'Initialize-Credentials.ps1') -StateDir $state
    $credentialPath = Join-Path $state 'credentials.json'
    $first = Get-Content -LiteralPath $credentialPath -Raw
    $credential = (ConvertFrom-Json $first).SharpS3.Credentials.PSObject.Properties | Select-Object -First 1
    Assert ($credential.Name -match '^[0-9A-F]{32}$') 'The generated access key is invalid.'
    Assert ($credential.Value -match '^[0-9A-F]{64}$') 'The generated secret is invalid.'
    & (Join-Path $setup 'Initialize-Credentials.ps1') -StateDir $state
    Assert ((Get-Content -LiteralPath $credentialPath -Raw) -ceq $first) 'Reinstallation changed credentials.'
    & (Join-Path $setup 'Initialize-Credentials.ps1') -StateDir $state -Regenerate
    $regenerated = Get-Content -LiteralPath $credentialPath -Raw
    Assert ($regenerated -cne $first) 'Regeneration preserved the old credentials.'
    & (Join-Path $setup 'Initialize-Credentials.ps1') -StateDir $state -AccessKey 'CUSTOMACCESSKEY' -SecretKey 'CUSTOMSECRETKEY'
    $custom = (ConvertFrom-Json (Get-Content -LiteralPath $credentialPath -Raw)).SharpS3.Credentials.PSObject.Properties | Select-Object -First 1
    Assert ($custom.Name -ceq 'CUSTOMACCESSKEY') 'Custom access key was not saved.'
    Assert ($custom.Value -ceq 'CUSTOMSECRETKEY') 'Custom secret key was not saved.'
    $credential = $custom
    $invalidCredentials = $false
    try {
        & (Join-Path $setup 'Initialize-Credentials.ps1') -StateDir $state -AccessKey 'INVALID' -SecretKey 'BAD"SECRET'
    }
    catch { $invalidCredentials = $true }
    Assert $invalidCredentials 'Credentials containing quotes were accepted.'

    $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $port = $listener.LocalEndpoint.Port
    $listener.Stop()
    & (Join-Path $setup 'Update-AppSettings.ps1') -AppDir $app -Scheme http -Port $port -DataDir $data -StateDir $state
    $config = Get-Content -LiteralPath (Join-Path $app 'appsettings.Production.json') -Raw | ConvertFrom-Json
    Assert (@($config.Kestrel.Endpoints.PSObject.Properties).Count -eq 1) 'Exactly one endpoint is required.'
    Assert ($config.Kestrel.Endpoints.Http.Url -ceq "http://0.0.0.0:$port") 'Incorrect HTTP listener.'
    Assert ($config.SharpS3.FileSystem.RootDirectory -ceq (Join-Path $data '.s3data')) 'Incorrect storage path.'
    Assert ($config.SharpS3.FileSystem.UploadDirectory -ceq (Join-Path $data '.s3upload')) 'Incorrect upload path.'
    foreach ($invalidPort in @(0, 65536)) {
        $failed = $false
        try {
            & (Join-Path $setup 'Update-AppSettings.ps1') -AppDir $app -Scheme http -Port $invalidPort -DataDir $data -StateDir $state
        }
        catch { $failed = $true }
        Assert $failed "Invalid port $invalidPort was accepted."
    }

    $arguments = @("`"$(Join-Path $app 'S3Silo.dll')`"", "--S3Silo:CredentialsFile=`"$credentialPath`"")
    $process = Start-Process -FilePath 'dotnet.exe' -ArgumentList $arguments -WorkingDirectory (Join-Path $env:SystemRoot 'System32') `
        -RedirectStandardOutput (Join-Path $root 'stdout.log') -RedirectStandardError (Join-Path $root 'stderr.log') -PassThru
    $started = $false
    for ($i = 0; $i -lt 100; $i++) {
        if ($process.HasExited) { throw "S3Silo exited during startup: $(Get-Content (Join-Path $root 'stderr.log') -Raw)" }
        try {
            $client = [System.Net.Sockets.TcpClient]::new()
            $client.Connect('127.0.0.1', $port)
            $client.Dispose()
            $started = $true
            break
        }
        catch { Start-Sleep -Milliseconds 100 }
    }
    Assert $started 'S3Silo did not start listening.'
    $response = & curl.exe -sS -o (Join-Path $root 'response.xml') -w '%{http_code}' `
        --aws-sigv4 'aws:amz:us-east-1:s3' --user "$($credential.Name):$($credential.Value)" "http://127.0.0.1:$port/"
    Assert ($LASTEXITCODE -eq 0 -and $response -eq '200') "Signed S3 request failed: HTTP $response."
    $badResponse = & curl.exe -sS -o (Join-Path $root 'response.xml') -w '%{http_code}' `
        --aws-sigv4 'aws:amz:us-east-1:s3' --user "$($credential.Name):incorrect" "http://127.0.0.1:$port/"
    Assert ($LASTEXITCODE -eq 0 -and $badResponse -eq '403') "Invalid signature was not rejected: HTTP $badResponse."
    Stop-Process -Id $process.Id
    $process.WaitForExit()
    $process = $null

    $server = Start-IsolatedServer $app 'Production'
    $process = $server.Process
    Assert ($process.WaitForExit(10000)) 'Production without credentials did not fail promptly.'
    Assert ($process.ExitCode -ne 0) 'Production started without credentials.'
    Assert ($server.Error.Result -match 'Configure at least one credential in SharpS3:Credentials') 'Missing-credentials error was not reported.'
    $process = $null

    Copy-Item (Join-Path $setup '..\S3Silo\appsettings.Development.json') (Join-Path $app 'appsettings.Development.json')
    $development = Get-Content -LiteralPath (Join-Path $app 'appsettings.Development.json') -Raw | ConvertFrom-Json
    $development.Kestrel.Endpoints.Http.Url = "http://0.0.0.0:$port"
    [System.IO.File]::WriteAllText(
        (Join-Path $app 'appsettings.Development.json'),
        ($development | ConvertTo-Json -Depth 20),
        [System.Text.UTF8Encoding]::new($false))
    $server = Start-IsolatedServer $app 'Development'
    $process = $server.Process
    $started = $false
    for ($i = 0; $i -lt 100; $i++) {
        if ($process.HasExited) { throw "Development startup failed: $($server.Error.Result)" }
        try {
            $client = [System.Net.Sockets.TcpClient]::new()
            $client.Connect('127.0.0.1', $port)
            $client.Dispose()
            $started = $true
            break
        }
        catch { Start-Sleep -Milliseconds 100 }
    }
    Assert $started 'Development server did not start.'
    $development = Get-Content -LiteralPath (Join-Path $app 'appsettings.Development.json') -Raw | ConvertFrom-Json
    $example = $development.SharpS3.Credentials.PSObject.Properties | Select-Object -First 1
    $response = & curl.exe -sS -o (Join-Path $root 'response.xml') -w '%{http_code}' `
        --aws-sigv4 'aws:amz:us-east-1:s3' --user "$($example.Name):$($example.Value)" "http://127.0.0.1:$port/"
    Assert ($LASTEXITCODE -eq 0 -and $response -eq '200') "Development credential failed: HTTP $response."
    $response = & curl.exe -sS -o (Join-Path $root 'response.xml') -w '%{http_code}' `
        --aws-sigv4 'aws:amz:us-east-1:s3' --user 'AdditionalTestKey:AdditionalTestSecret' "http://127.0.0.1:$port/"
    Assert ($LASTEXITCODE -eq 0 -and $response -eq '200') "Additional development credential failed: HTTP $response."
    Stop-Process -Id $process.Id
    $process.WaitForExit()
    $process = $null

    '0123456789ABCDEF0123456789ABCDEF01234567' | Set-Content -LiteralPath (Join-Path $state 'certificate-thumbprint.txt')
    & (Join-Path $setup 'Update-AppSettings.ps1') -AppDir $app -Scheme https -Port 8000 -DataDir $data -StateDir $state
    $config = Get-Content -LiteralPath (Join-Path $app 'appsettings.Production.json') -Raw | ConvertFrom-Json
    Assert (@($config.Kestrel.Endpoints.PSObject.Properties).Count -eq 1) 'HTTPS left an extra endpoint.'
    Assert ($config.Kestrel.Endpoints.Https.Url -ceq 'https://0.0.0.0:8000') 'Incorrect HTTPS listener.'
    Assert ($config.Kestrel.Endpoints.Https.Certificate.Subject -ceq 'S3Silo-test') 'Incorrect certificate subject.'

    Write-Host 'Installer configuration and S3 authentication tests passed.'
}
finally {
    if ($process -and -not $process.HasExited) {
        Stop-Process -Id $process.Id
        $process.WaitForExit()
    }
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
}
