; Instalador de ELA Academy (Inno Setup 6 o 7).
;
; La versión se pasa desde tool/release.ps1:
;   ISCC.exe /DAppVersion=1.2.3 installer\ela_academy.iss
; Si se compila a mano sin /D, se usa 1.0.0.

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

#define AppName "ELA Academy"
#define AppExe "ela_academy.exe"
#define AppPublisher "Keimer Labs"
#define SourceDir "..\build\windows\x64\runner\Release"

[Setup]
; AppId fijo: no cambiarlo nunca o las actualizaciones se instalarán aparte.
AppId={{8F3C1B24-6D57-4E2A-9A61-000000000001}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
OutputDir=..\build\installer
OutputBaseFilename=ELA-Academy-{#AppVersion}-setup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=admin
CloseApplications=force
RestartApplications=no
UninstallDisplayIcon={app}\{#AppExe}
SetupIconFile=..\windows\runner\resources\app_icon.ico
; Sin firma Authenticode Windows mostrará SmartScreen la primera vez.

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"

[Tasks]
Name: "desktopicon"; Description: "Crear un acceso directo en el escritorio"; GroupDescription: "Accesos directos:"

[Files]
; Bundle completo: exe, DLLs, data\flutter_assets y whatsapp_engine\.
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
; Sin skipifsilent: tras una actualización silenciosa la app se vuelve a abrir.
Filename: "{app}\{#AppExe}"; Description: "Abrir {#AppName}"; Flags: nowait postinstall
