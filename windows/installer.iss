; فهمت — تطبيق سطح المكتب (ملف ٣ — DSK-10)
; Inno Setup script. بيبني FahemtSetup-<version>.exe من مخرجات flutter build windows --release.
; ملاحظة: التوقيع (signtool) اختياري ومش بيتم من غير قرار صريح.
;
; DSK-10:
;  - تثبيت لكل مستخدم ({localappdata}\Programs\Fahemt) — من غير UAC.
;  - اختصار على سطح المكتب (اختياري) وفي قائمة ابدأ.
;  - مسار التثبيت بيتسجل في الريجستري (HKCU\Software\Fahemt\InstallPath) عشان
;    التحديث الذاتي يعرف مكان النسخة المثبتة.
;  - ترقية صامتة فوق نسخة قديمة: نفس AppId + UsePreviousAppDir + InstallDelete
;    لملفات التطبيق القديمة، وبيانات المستخدم (%LOCALAPPDATA%\Fahemt) ما بتتمسحش.
;  - إزالة كاملة: مجلد التطبيق + بياناته (التحميلات المشفّرة وملف المفتاح) +
;    مفتاح الريجستري + بروتوكول fahmny:// — مفيش ملف باقي.

#define AppName "فهمت"
; الإصدار بييجي من pubspec.yaml وقت البناء (/DAppVersion=1.1.141)، والرقم الافتراضي
; ده احتياطي لو حد شغّل السكربت لوحده — عشان يبقى فيه رقم إصدار واحد للتطبيق والمثبّت.
#ifndef AppVersion
  #define AppVersion "1.1.141"
#endif
#define AppPublisher "Fahemt"
#define AppExeName "fahemt.exe"
#define AppIcon "..\assets\icons\app_icon.ico"
; مجلد بيانات التطبيق (التحميلات المشفّرة + ملف المفتاح) — بيتشال مع الإزالة.
#define AppDataDir "{localappdata}\Fahemt"

[Setup]
AppId={{8B1C7E42-FAHMT-4C1D-9A0E-2B6F5D7C1A33}
SetupIconFile={#AppIcon}
UninstallDisplayIcon={app}\{#AppExeName}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher={#AppPublisher}
; تثبيت لكل مستخدم: مفيش UAC، وكل حساب ويندوز له نسخته وبياناته.
DefaultDirName={localappdata}\Programs\Fahemt
; الترقية بتحل محل النسخة القديمة في مكانها بدل ما تثبّت نسخة تانية.
UsePreviousAppDir=yes
; التطبيق لازم يقفل قبل ما نستبدل الملفات، وبنرجّعهوش لوحده بعد التحديث.
CloseApplications=yes
RestartApplications=no
PrivilegesRequired=lowest
DefaultGroupName={#AppName}
OutputDir=Output
OutputBaseFilename=FahemtSetup-{#AppVersion}
ArchitecturesInstallIn64BitMode=x64compatible
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
DisableProgramGroupPage=yes
UninstallDisplayName={#AppName}

[Files]
; ملفات flutter build كاملة + VC++ runtime لو محتاجة
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[InstallDelete]
; DSK-10: ملفات النسخة القديمة بتتشال قبل نسخ الجديدة (ترقية فوق نسخة قديمة).
; ملحوظة: دي ملفات التطبيق بس — بيانات المستخدم في {localappdata}\Fahemt ومش بتتمسح.
Type: filesandordirs; Name: "{app}\data"
Type: filesandordirs; Name: "{app}\*.dll"
Type: filesandordirs; Name: "{app}\*.exe"

[Registry]
; DSK-10: مسار التثبيت عشان التحديث الذاتي يلاقي النسخة المثبتة.
Root: HKCU; Subkey: "Software\Fahemt"; ValueType: string; ValueName: "InstallPath"; ValueData: "{app}"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Fahemt"; ValueType: string; ValueName: "AppVersion"; ValueData: "{#AppVersion}"; Flags: uninsdeletekey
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

[UninstallDelete]
; DSK-10: الإزالة بتشيل بيانات التطبيق كمان (التحميلات المشفّرة + المفتاح).
Type: filesandordirs; Name: {#AppDataDir}
Type: filesandordirs; Name: "{app}"

[Run]
Filename: "{app}\{#AppExeName}"; Flags: nowait postinstall skipifsilent
