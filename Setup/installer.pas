var
  InstallTypePage: TInputOptionWizardPage;
  ProtocolPage: TInputOptionWizardPage;
  PortPage: TInputQueryWizardPage;
  DataPage: TInputDirWizardPage;
  CredentialAccessKey: string;
  CredentialSecretKey: string;

procedure RunScript(ScriptPath, Arguments: string); forward;

function SetEnvironmentVariable(Name, Value: string): Boolean;
  external 'SetEnvironmentVariableW@kernel32.dll stdcall';

function Quote(Value: string): string;
begin
  Result := '"' + Value + '"';
end;

function StateDir(): string;
begin
  Result := ExpandConstant('{commonappdata}\S3Silo\settings');
end;

function Protocol(): string; forward;
function ParameterOrPrevious(Name, Default: string): string; forward;
function IsExpressInstall(): Boolean;
begin
  Result := (InstallTypePage = nil) or (InstallTypePage.SelectedValueIndex = 0);
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := False;
  if IsExpressInstall() then
  begin
    if (PageID <> wpLicense) and (PageID <> InstallTypePage.ID) and
      (PageID <> wpReady) then
      Result := True;
  end;
end;

function EffectiveProtocol(): string;
begin
  if IsExpressInstall() then
    Result := Lowercase(ParameterOrPrevious('SCHEME', 'https'))
  else
  begin
    if ProtocolPage.SelectedValueIndex = 0 then Result := 'https'
    else Result := 'http';
  end;
end;

function GetS3Folder(Param: string): string;
begin
  if IsExpressInstall() then
    Result := ParameterOrPrevious('DATADIR', ExpandConstant('{commonappdata}\S3Silo'))
  else
    Result := DataPage.Values[0];
end;

function Protocol(): string;
begin
  Result := EffectiveProtocol();
end;

function ParameterOrPrevious(Name, Default: string): string;
var
  Value: string;
begin
  Value := ExpandConstant('{param:' + Name + '|}');
  if Value <> '' then Result := Value
  else Result := GetPreviousData(Name, Default);
end;

function EffectivePort(): string;
begin
  if IsExpressInstall() or (PortPage = nil) then
    Result := ParameterOrPrevious('PORT', '8000')
  else
    Result := PortPage.Values[0];
end;

function EffectiveDataDir(): string;
begin
  if IsExpressInstall() or (DataPage = nil) then
    Result := ParameterOrPrevious('DATADIR', ExpandConstant('{commonappdata}\S3Silo'))
  else
    Result := DataPage.Values[0];
end;

function ValidPort(Value: string): Boolean;
var
  I, Number: Integer;
begin
  Result := False;
  if Value = '' then Exit;
  for I := 1 to Length(Value) do
    if (Value[I] < '0') or (Value[I] > '9') then Exit;
  Number := StrToIntDef(Value, 0);
  Result := (Number >= 1) and (Number <= 65535);
end;

function ValidateSettings(): string;
begin
  Result := '';
  if not ValidPort(EffectivePort()) then
    Result := 'The port must be a number from 1 to 65535.'
  else if not ((Length(EffectiveDataDir()) >= 3) and
    (EffectiveDataDir()[2] = ':') and (EffectiveDataDir()[3] = '\')) and
    not (Copy(EffectiveDataDir(), 1, 2) = '\\') then
    Result := 'The data directory must be an absolute path.';
end;

function HasRequiredRuntime(): Boolean;
var
  DotNet, OutputPath: string;
  ResultCode, I: Integer;
  Lines: TArrayOfString;
  HasAspNet, HasCore: Boolean;
begin
  Result := False;
  DotNet := ExpandConstant('{commonpf64}\dotnet\dotnet.exe');
  if not FileExists(DotNet) then DotNet := 'dotnet.exe';
  OutputPath := ExpandConstant('{tmp}\s3silo-runtimes.txt');
  if not Exec(ExpandConstant('{cmd}'), '/C "' + Quote(DotNet) +
    ' --list-runtimes > ' + Quote(OutputPath) + '"', '', SW_HIDE,
    ewWaitUntilTerminated, ResultCode) then Exit;
  if (ResultCode <> 0) or not LoadStringsFromFile(OutputPath, Lines) then Exit;
  HasAspNet := False;
  HasCore := False;
  for I := 0 to GetArrayLength(Lines) - 1 do
  begin
    if Pos('Microsoft.AspNetCore.App 10.0.', Lines[I]) = 1 then HasAspNet := True;
    if Pos('Microsoft.NETCore.App 10.0.', Lines[I]) = 1 then HasCore := True;
  end;
  Result := HasAspNet and HasCore;
end;

function InitializeSetup(): Boolean;
begin
  Result := HasRequiredRuntime();
  if not Result then
    MsgBox('S3Silo requires the x64 ASP.NET Core Runtime 10.0 and .NET Runtime 10.0. Install the ASP.NET Core Runtime and run setup again.', mbError, MB_OK);
end;

procedure InitializeWizard();
var
  Scheme, OutputPath, SetupDir, CredentialArguments: string;
  Lines: TArrayOfString;
begin
  InstallTypePage := CreateInputOptionPage(wpLicense,
    'Select Installation Type',
    'How would you like to install S3Silo?',
    'Select an installation option:' + #13#10#13#10 +
    '1. Express Installation (Recommended): Uses HTTPS on port 8000, the standard ProgramData data directory, and the default service settings.' + #13#10#13#10 +
    '2. Advanced Installation: Customizes the installation destination, connection protocol, server port, and data directory.',
    True, False);
  InstallTypePage.Add('Express Installation (Recommended) - Use standard default settings');
  InstallTypePage.Add('Advanced Installation - Customize installation options');
  InstallTypePage.SelectedValueIndex := 0;

  ProtocolPage := CreateInputOptionPage(wpSelectDir, 'Connection protocol',
    'Choose how clients connect to S3Silo.',
    'HTTPS generates a self-signed certificate and trusts it on this machine.',
    True, False);
  ProtocolPage.Add('HTTPS with a self-signed certificate');
  ProtocolPage.Add('HTTP without transport encryption');
  Scheme := Lowercase(ParameterOrPrevious('SCHEME', 'https'));
  if Scheme = 'http' then ProtocolPage.SelectedValueIndex := 1
  else ProtocolPage.SelectedValueIndex := 0;
  if (Scheme <> 'http') and (Scheme <> 'https') then
    RaiseException('SCHEME must be http or https.');

  PortPage := CreateInputQueryPage(ProtocolPage.ID, 'Server port',
    'Choose the TCP port.', 'Enter a port between 1 and 65535.');
  PortPage.Add('Port:', False);
  PortPage.Values[0] := ParameterOrPrevious('PORT', '8000');

  DataPage := CreateInputDirPage(PortPage.ID, 'Data directory',
    'Choose where S3Silo stores objects and uploads.',
    'The service will create .s3data and .s3upload folders here. Data is preserved on uninstall.',
    False, '');
  DataPage.Add('Data directory:');
  DataPage.Values[0] := ParameterOrPrevious('DATADIR', ExpandConstant('{commonappdata}\S3Silo'));
  CredentialAccessKey := '';
  CredentialSecretKey := '';
  SetupDir := ExpandConstant('{tmp}\');
  ExtractTemporaryFile('Initialize-State.ps1');
  ExtractTemporaryFile('Initialize-Credentials.ps1');
  RunScript(SetupDir + 'Initialize-State.ps1', '-StateDir ' + Quote(StateDir()));
  OutputPath := ExpandConstant('{tmp}\s3silo-credentials.txt');
  CredentialArguments := '-StateDir ' + Quote(StateDir()) + ' -OutputPath ' + Quote(OutputPath);
  if GetPreviousData('SCHEME', '') = '' then
    CredentialArguments := CredentialArguments + ' -Regenerate';
  RunScript(SetupDir + 'Initialize-Credentials.ps1',
    CredentialArguments);
  if LoadStringsFromFile(OutputPath, Lines) and (GetArrayLength(Lines) >= 2) then
  begin
    CredentialAccessKey := Lines[0];
    CredentialSecretKey := Lines[1];
  end;
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if (CurPageID = wpReady) and (CredentialAccessKey <> '') then
  begin
    WizardForm.ReadyMemo.Lines.Add('');
    WizardForm.ReadyMemo.Lines.Add('S3 credentials:');
    WizardForm.ReadyMemo.Lines.Add('Access key: ' + CredentialAccessKey);
    WizardForm.ReadyMemo.Lines.Add('Secret key: ' + CredentialSecretKey);
    WizardForm.ReadyMemo.Lines.Add('Stored in plaintext at ' + StateDir() + '\credentials.json');
  end;
end;

procedure RegisterPreviousData(PreviousDataKey: Integer);
begin
  SetPreviousData(PreviousDataKey, 'SCHEME', EffectiveProtocol());
  SetPreviousData(PreviousDataKey, 'PORT', EffectivePort());
  SetPreviousData(PreviousDataKey, 'DATADIR', EffectiveDataDir());
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var
  ErrorText: string;
begin
  Result := True;
  if (CurPageID = PortPage.ID) or (CurPageID = DataPage.ID) then
  begin
    ErrorText := ValidateSettings();
    if ErrorText <> '' then
    begin
      MsgBox(ErrorText, mbError, MB_OK);
      Result := False;
    end;
  end;
end;

function PrepareToInstall(var NeedsRestart: Boolean): string;
begin
  Result := ValidateSettings();
end;

procedure RunScript(ScriptPath, Arguments: string);
var
  ResultCode, I: Integer;
  Command, OutputPath, Details: string;
  Lines: TArrayOfString;
begin
  OutputPath := ExpandConstant('{tmp}\s3silo-script-output.txt');
  Command := Quote(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe')) +
    ' -NoProfile -NonInteractive -ExecutionPolicy Bypass -File ' + Quote(ScriptPath) + ' ' + Arguments;
  if not SetEnvironmentVariable('S3SILO_SETUP_COMMAND', Command) or
    not SetEnvironmentVariable('S3SILO_SETUP_OUTPUT', OutputPath) then
    RaiseException('Unable to prepare the setup script environment.');
  Command := 'set "PSModulePath=%SystemRoot%\System32\WindowsPowerShell\v1.0\Modules;%PSModulePath%" && %S3SILO_SETUP_COMMAND%';
  if CompareText(ExtractFileName(ScriptPath), 'Initialize-Credentials.ps1') = 0 then
    Command := Command + ' > NUL 2>&1'
  else
    Command := Command + ' > "%S3SILO_SETUP_OUTPUT%" 2>&1';
  if not Exec(ExpandConstant('{cmd}'), '/S /C "' + Command + '"', '',
    SW_HIDE, ewWaitUntilTerminated, ResultCode) then
    RaiseException('Unable to launch ' + ScriptPath + '.');
  Details := '';
  if (CompareText(ExtractFileName(ScriptPath), 'Initialize-Credentials.ps1') <> 0) and
    LoadStringsFromFile(OutputPath, Lines) then
  begin
    for I := 0 to GetArrayLength(Lines) - 1 do
    begin
      Log(ExtractFileName(ScriptPath) + ': ' + Lines[I]);
      if (Details = '') and (Trim(Lines[I]) <> '') then Details := Lines[I];
    end;
    DeleteFile(OutputPath);
  end;
  if ResultCode <> 0 then
    RaiseException(ScriptPath + ' failed with exit code ' + IntToStr(ResultCode) + '. ' + Details + ' See the setup log.');
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  SetupDir: string;
begin
  if CurStep = ssInstall then
  begin
    ExtractTemporaryFile('Manage-Service.ps1');
    RunScript(ExpandConstant('{tmp}\Manage-Service.ps1'), '-Action Stop');
  end
  else if CurStep = ssPostInstall then
  begin
    SetupDir := ExpandConstant('{app}\Setup\');
    RunScript(SetupDir + 'Initialize-State.ps1', '-StateDir ' + Quote(StateDir()));
    if Protocol() = 'https' then
      RunScript(SetupDir + 'Add-Certificate.ps1', '-StateDir ' + Quote(StateDir()));
    RunScript(SetupDir + 'Update-AppSettings.ps1',
      '-AppDir ' + Quote(ExpandConstant('{app}')) + ' -Scheme ' + Protocol() +
        ' -Port ' + EffectivePort() + ' -DataDir ' + Quote(EffectiveDataDir()) +
      ' -StateDir ' + Quote(StateDir()));
    RunScript(SetupDir + 'Manage-Service.ps1', '-Action Install -AppDir ' +
      Quote(ExpandConstant('{app}')) + ' -StateDir ' + Quote(StateDir()) +
        ' -Port ' + EffectivePort());
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then
  begin
    RunScript(ExpandConstant('{app}\Setup\Manage-Service.ps1'), '-Action Remove');
    RunScript(ExpandConstant('{app}\Setup\Remove-Certificate.ps1'), '-StateDir ' + Quote(StateDir()));
  end;
end;
