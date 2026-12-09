[Setup]
AppName=MALIX REMOTE
AppVersion=1.0
DefaultDirName={autopf}\MALIX REMOTE
DefaultGroupName=MALIX REMOTE
UninstallDisplayIcon={app}\Start_Malix.bat
Compression=lzma2
SolidCompression=yes
OutputDir=Output
OutputBaseFilename=MalixRemote_Setup

[Files]
Source: "D:\MalixRemote\MalixRemote-Final\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\MALIX REMOTE"; Filename: "{app}\Start_Malix.bat"; WorkingDir: "{app}"
Name: "{commondesktop}\MALIX REMOTE"; Filename: "{app}\Start_Malix.bat"; WorkingDir: "{app}"

[Run]
Filename: "{app}\Start_Malix.bat"; Description: "Launch MALIX REMOTE"; Flags: nowait postinstall skipifsilent