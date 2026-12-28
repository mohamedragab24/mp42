; فهمت — تطبيق سطح المكتب (ملف ٣ §8/§11)
; Inno Setup script. بيبني FahemtSetup-<version>.exe من مخرجات flutter build windows --release.
; ملاحظة: التوقيع (signtool) اختياري ومش بيتم من غير قرار صريح.

#define AppName "فهمت"
; الإصدار بييجي من pubspec.yaml وقت البناء (/DAppVersion=1.1.118)، والرقم الافتراضي
; ده احتياطي لو حد شغّل السكربت لوحده — عشان يبقى فيه رقم إصدار واحد للتطبيق والمثبّت.
#ifndef AppVersion
  #define AppVersion "1.1.119"
#endif
#define AppPublisher "Fahemt"
#define AppExeName "fahemt.exe"
#define AppIcon "..\assets\icons\app_icon.ico"

[Setup]
AppId={{8B1C7E42-FAHMT-4C1D-9A0E-2B6F5D7C1A33}
SetupIconFile={#AppIcon}
UninstallDisplayIcon={app}\{#AppExeName}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher={#AppPublisher}
DefaultDirName={autopf}\Fahemt
DefaultGroupName={#AppName}
OutputBaseFilename=FahemtSetup-{#AppVersion}
ArchitecturesInstallIn64BitMode=x64compatible
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
DisableProgramGroupPage=yes
; بيانات التطبيق بتتخزن في %LOCALAPPDATA%\Fahemt (المثبت مش بيمسحها عند إلغاء التثبيت)
UninstallDisplayName={#AppName}

[Files]
; ملفات flutter build كاملة + VC++ runtime لو محتاجة
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs

[Registry]
; W-49: تسجيل بروتوكول fahmny:// عشان روابط التطبيق تفتحه بعد التثبيت.
Root: HKCU; Subkey: "Software\Classes\fahmny"; ValueType: string; ValueName: ""; ValueData: "URL:Fahemt Protocol"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\fahmny"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\fahmny\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\{#AppExeName},0"
Root: HKCU; Subkey: "Software\Classes\fahmny\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#AppExeName}"" ""%1"""

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExeName}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Run]
Filename: "{app}\{#AppExeName}"; Flags: nowait postinstall skipifsilent
