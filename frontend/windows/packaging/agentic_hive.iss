; Inno Setup script for the Windows installer of Agentic Hive.
; Built by .github/workflows/release.yml from an assembled Bundle:
;
;   ISCC /DAppVersion=<version> /DBundleDir=<bundle-dir> /DOutputDir=<dir> ^
;        /DOutputBaseFilename=<name> frontend\windows\packaging\agentic_hive.iss

#ifndef AppVersion
  #error Pass /DAppVersion=<version>.
#endif
#ifndef BundleDir
  #error Pass /DBundleDir=<bundle-dir>.
#endif
#ifndef OutputDir
  #define OutputDir "."
#endif
#ifndef OutputBaseFilename
  #define OutputBaseFilename "agentic-hive-setup"
#endif

#define AppName "Agentic Hive"
#define AppExeName "agentic_hive.exe"

[Setup]
; Never change AppId: upgrades and uninstall find the installed app by it.
AppId={{7AB44E22-2A35-4D90-BBFB-54BC0B8409A7}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=Agentic Hive
AppPublisherURL=https://github.com/OthavioH/agentic-hive
AppSupportURL=https://github.com/OthavioH/agentic-hive/issues
AppUpdatesURL=https://github.com/OthavioH/agentic-hive/releases
; Per-user install: no UAC prompt, {autopf} is %LOCALAPPDATA%\Programs.
PrivilegesRequired=lowest
DefaultDirName={autopf}\{#AppName}
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExeName}
UninstallDisplayName={#AppName}
OutputDir={#OutputDir}
OutputBaseFilename={#OutputBaseFilename}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
; The app and its backend keep running in the tray; ask to close them first.
CloseApplications=yes
RestartApplications=no

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[InstallDelete]
; Drop files of the previous version that the new Bundle no longer ships.
Type: filesandordirs; Name: "{app}\backend"
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "{#BundleDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExeName}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
