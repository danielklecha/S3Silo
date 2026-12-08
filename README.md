# S3Silo

[![win | installer](https://img.shields.io/badge/win-installer-blue)](https://github.com/danielklecha/S3Silo/releases/latest/download/S3Silo-Setup-x64.exe)
[![GitHub downloads](https://img.shields.io/github/downloads/danielklecha/S3Silo/total.svg)](https://github.com/danielklecha/S3Silo/releases)
[![License](https://img.shields.io/badge/license-MIT-green.svg)](https://github.com/danielklecha/S3Silo)

S3Silo makes it easy to run your own S3-compatible object store on your machine or network. It combines SharpS3 with ASP.NET Core Kestrel, stores objects on the local filesystem by default, and listens on HTTP port 8000 so you can start quickly without extra services or cloud accounts.

## Features

- **S3-compatible API** - Connect existing S3 tools and applications with standard object storage workflows.
- **Simple local storage** - Keep objects and temporary uploads in predictable filesystem folders.
- **Fast setup** - Start with sensible defaults or use the Windows installer to choose the port, transport,
  installation directory, data location, and credentials.
- **Flexible hosting** - Run on Windows, Linux, or macOS, directly with Kestrel or behind a trusted reverse proxy.
- **Secure transport options** - Use HTTPS for encrypted connections and protect credential configuration in production.
- **Signed request support** - Validate S3 Signature V4 requests and optionally enable unsigned payloads for compatible clients.
- **Operational visibility** - Diagnose S3, signature, and HTTP activity with logging and console OpenTelemetry traces and metrics.

## Windows installer

The x64 installer requires Windows 10 version 1809 or later and the x64 ASP.NET Core Runtime 10.0.
To build it, install the .NET 10 SDK and Inno Setup 6 or 7, then run:

```powershell
.\Setup\Publish-Installer.ps1
```

The resulting `Setup\Output\S3Silo-Setup-x64.exe` installs an automatically started `S3Silo` Windows
service running as Local System. Setup creates an inbound TCP firewall rule for the selected port.
The wizard offers Express and Advanced installation choices. Express installation uses port 8000,
self-signed HTTPS, and `C:\ProgramData\S3Silo` for data. Advanced installation can configure the
installation destination, connection protocol, port, and absolute data path. Object and temporary upload data
are stored in `.s3data` and `.s3upload` subfolders respectively.

Pushing a `v`-prefixed version tag builds the installer and framework-dependent win-x64, linux-x64,
and osx-x64 release archives. SharpS3 is restored from NuGet.

For unattended installation, for example:

```powershell
.\S3Silo-Setup-x64.exe /VERYSILENT /SUPPRESSMSGBOXES /PORT=9000 /SCHEME=https /DATADIR="D:\S3Data"
```

`/PORT` accepts 1–65535; `/SCHEME` accepts `https` or `http`. If omitted, these settings and
the data directory are retained on upgrades, or use the defaults on a fresh install. Changing the
data directory does not move existing data. The installer stops and updates the service during upgrades.

Setup generates an access key and secret before the installation and displays both in editable
text boxes on the credentials page. Copy or modify them before continuing. They are stored
**in plaintext** in `C:\ProgramData\S3Silo\settings\credentials.json`; unattended installs
generate or retrieve credentials there. The installer restricts this settings directory to Local
System and administrators. Existing credentials are preserved on reinstall unless changed on the
credentials page or edited in the `SharpS3.Credentials` object in that file. Restart the
`S3Silo` service after changing the file. Keep the file and any copies protected: access to the
file reveals the secret.

HTTPS creates a self-signed certificate for `localhost` and the computer name, and trusts it in
the installing machine's trusted-root store. Remote clients must trust the certificate separately
and use a matching hostname; IP addresses and other DNS aliases are not covered. HTTP does not
encrypt credentials or data. Setup removes its service, firewall rule, and tracked certificate on
uninstall, but preserves object data and the plaintext credentials file. Remove those separately
if they are no longer needed.

The non-destructive installer configuration and signed S3 smoke tests can be run after a release build:

```powershell
.\Setup\Test-Installer.ps1
```

## Credentials and transport

Configure `SharpS3:Credentials` with real access keys and secrets using a protected configuration provider.
For example, set the environment variable `SharpS3__Credentials__<access-key>` to its secret before starting
the application. Startup fails if no credentials are configured. Production has no built-in credentials.
Development loads the example credentials from `appsettings.Development.json`, including when additional
credentials are configured; do not expose the development configuration.

Use HTTPS, either configured in Kestrel or provided by a trusted reverse proxy. The default HTTP listener
does not protect credentials or object data in transit.

`SharpS3:AllowUnsignedPayloads` is enabled for WinSCP compatibility. Signature validation remains enabled,
but signatures do not authenticate the bytes of unsigned uploads. Use HTTPS on every untrusted network hop,
and set `AllowUnsignedPayloads` to `false` if all clients sign or hash their upload payloads.

## Diagnostics

`SharpS3:Logging` enables request, signature, and HTTP diagnostics routed through ASP.NET Core logging.
Set the corresponding `S3Requests`, `SignatureV4Validation`, or `HttpRequests` values to `false` to disable
individual categories. These messages can contain object paths, access-key identifiers, and signature
diagnostic data; restrict access to logs.

OpenTelemetry traces and metrics are exported to the console. SharpS3's source and meter both default to
`S3Server`; their names and emission switches can be configured under `SharpS3:Telemetry`. Console metrics
are exported periodically, not necessarily immediately after a request. The console trace configuration
samples every request, including requests whose upstream parent was not sampled; adjust the sampler and
exporter for production traffic. In a Windows service, arrange for
console output to be captured or configure an appropriate exporter for the hosting environment.
