#define MyAppName "S3Silo"
#define MyAppVersion "1.0.0"
#ifndef PublishDir
  #define PublishDir "..\S3Silo\bin\Release\net10.0\win-x64\publish"
#endif

[Setup]
AppId={{D61A0D88-C75F-4BA2-83AC-1A1D8DE015DB}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher=Daniel Klecha
AppPublisherURL=https://github.com/danielklecha/S3Silo
AppSupportURL=https://github.com/danielklecha/S3Silo/issues
UninstallDisplayIcon={app}\S3Silo.exe
SetupIconFile=..\icon.ico
MinVersion=10.0.17763
DefaultDirName={commonpf}\S3Silo
DisableProgramGroupPage=yes
OutputBaseFilename=S3Silo-Setup-x64
OutputDir=Output
Compression=lzma
SolidCompression=yes
PrivilegesRequired=admin
SetupLogging=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
LicenseFile=..\LICENSE.txt

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut named S3 Files"; GroupDescription: "Additional shortcuts:"

[Files]
Source: "{#PublishDir}\*"; Excludes: ".s3data\*,.s3upload\*,LICENSE.txt"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\LICENSE.txt"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\README.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\THIRD-PARTY-NOTICES.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "Manage-Service.ps1"; DestDir: "{app}\Setup"; Flags: ignoreversion
Source: "Manage-Service.ps1"; Flags: dontcopy
Source: "Initialize-State.ps1"; DestDir: "{app}\Setup"; Flags: ignoreversion
Source: "Initialize-Credentials.ps1"; DestDir: "{app}\Setup"; Flags: ignoreversion
Source: "Update-AppSettings.ps1"; DestDir: "{app}\Setup"; Flags: ignoreversion
Source: "Add-Certificate.ps1"; DestDir: "{app}\Setup"; Flags: ignoreversion
Source: "Remove-Certificate.ps1"; DestDir: "{app}\Setup"; Flags: ignoreversion
Source: "Initialize-State.ps1"; Flags: dontcopy
Source: "Initialize-Credentials.ps1"; Flags: dontcopy

[Icons]
Name: "{autodesktop}\S3 Files"; Filename: "{code:GetS3Folder}"; Tasks: desktopicon

[Run]
Filename: "{app}"; Description: "Open installation folder"; Flags: postinstall shellexec skipifsilent unchecked
Filename: "{code:GetS3Folder}"; Description: "Open S3 Files"; Flags: postinstall shellexec skipifsilent unchecked
Filename: "{app}\README.md"; Description: "View the README"; Flags: postinstall shellexec skipifsilent unchecked
Filename: "{app}\THIRD-PARTY-NOTICES.md"; Description: "View third-party notices"; Flags: postinstall shellexec skipifsilent unchecked
Filename: "{log}"; Description: "View the installer log"; Flags: postinstall shellexec skipifsilent unchecked

[Code]
#include "installer.pas"
