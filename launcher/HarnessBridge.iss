; Build with scripts/Build-WindowsInstaller.ps1.
[Setup]
AppId=HarnessBridge.Windows
AppName=Harness Bridge
AppVersion={#BridgeVersion}
DefaultDirName={localappdata}\Programs\Harness Bridge
DefaultGroupName=Harness Bridge
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
OutputDir={#ReleaseDir}
OutputBaseFilename=HarnessBridge-{#BridgeVersion}-windows-x64-setup
Compression=lzma2
SolidCompression=yes
UninstallDisplayIcon={app}\app\Harness Bridge.exe
CloseApplications=yes
RestartApplications=no
VersionInfoDescription=Harness Bridge Windows Installer

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "brazilianportuguese"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[Files]
Source: "{#PayloadDir}\app\*"; DestDir: "{app}\app"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#PayloadDir}\runtime\*"; DestDir: "{app}\runtime"; Flags: ignoreversion
Source: "{#PayloadDir}\node_modules\*"; DestDir: "{app}\node_modules"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#PayloadDir}\LICENSE*"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#PayloadDir}\package*.json"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#PayloadDir}\requirements-media.txt"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\Harness Bridge"; Filename: "{app}\app\Harness Bridge.exe"; WorkingDir: "{app}\app"

[Run]
Filename: "{app}\app\Harness Bridge.exe"; Description: "{cm:LaunchProgram,Harness Bridge}"; Flags: nowait postinstall skipifsilent
