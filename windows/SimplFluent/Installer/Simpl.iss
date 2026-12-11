; Simpl for Windows (windows/SimplFluent), installed: made with Inno Setup 6 (7 reads it too) by CI right after `dotnet
; publish`, from the published folder (.github/workflows/windows-fluent.yml), as Simpl-Install.exe -- (0.3.117) carried
; inside Simpl-Setup.exe (windows/SetupFront), the window a student sees, which runs it silently; started with any
; arguments, as Simpl's own updates start it, Simpl-Setup.exe is this installer, arguments and exit code alike.
;
; Easy on the student: installed for them alone, in %LOCALAPPDATA%\Programs\Simpl, so no administrator's permission is
; asked; no welcome page and one question (a desktop shortcut too?), then the last page with Open Simpl ticked. A Start
; menu shortcut, an entry in Settings > Apps, and an uninstaller that takes the program away and leaves what Simpl keeps
; (%LOCALAPPDATA%\Simpl -- its settings, grade history, saved sign-in and web view, never in the program's folder; what
; is the student's encrypted by Simpl itself, its key held by the PC's TPM and Windows: Support/Vault.cs).
;
; An update, as Simpl runs it (Support/Updates.cs: by itself once nothing is open that it must not cut off, or when
; Settings > Updates > Restart to Update is pressed):
;   Simpl-Setup.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS /LAUNCH
; waits for Simpl to have quit (asking it to, if it has not), puts the new version in place, and (/LAUNCH) opens it --
; or, if it could not (another Simpl that would not quit, a file it could not replace), opens the version that was there.
;
; Built with:
;   ISCC /DAppVersion=0.2.0.12 "/DAppDisplayVersion=0.2.0 (v012)" /DSourceDir=<dist\Simpl> /DOutputDir=<dist> Simpl.iss
;
; (Plain ASCII on purpose: read the same by every Inno Setup, whatever code page it reads a file without a BOM in.)

#if Ver < EncodeVer(6,0,0)
  #error Inno Setup 6 or later is needed
#endif

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef AppDisplayVersion
  #define AppDisplayVersion AppVersion
#endif
#ifndef SourceDir
  #define SourceDir "..\..\..\dist\Simpl"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\..\dist"
#endif
#ifndef OutputName
  #define OutputName "Simpl-Setup"
#endif

; The names Simpl itself uses (Program.cs: AppIdentity and Instance) -- the same on both sides, always.
#define AppUserModelID "SimplCourses.Simpl"
#define AppMutexName "SimplCourses.Simpl.App"
#define QuitEventName "Local\SimplCourses.Simpl.Quit"

[Setup]
; (fixed for good: Windows knows the installed Simpl by it, an update finds the copy before it by it, and Simpl's
; Updates reads its uninstall entry by it -- Support/Updates.cs, InstallerAppId)
AppId={{B65F70B7-E13E-4CCC-9E1C-0B659660D130}
AppName=Simpl
AppVersion={#AppVersion}
AppVerName=Simpl {#AppDisplayVersion}
AppPublisher=Simpl Courses
AppPublisherURL=https://simplcourses.com/
AppSupportURL=https://simplcourses.com/report/
VersionInfoVersion={#AppVersion}
VersionInfoProductName=Simpl
VersionInfoProductTextVersion={#AppDisplayVersion}
VersionInfoDescription=Simpl Setup
VersionInfoCompany=Simpl Courses

; for the student alone: no administrator, and the program apart from the files Simpl keeps (%LOCALAPPDATA%\Simpl)
PrivilegesRequired=lowest
DefaultDirName={localappdata}\Programs\Simpl
MinVersion=10.0.17763
#if Ver >= EncodeVer(6,3,0)
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
#else
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
#endif

; the fewest pages: no welcome, no folder, no Start menu folder, no "ready" -- the desktop shortcut's box (with Install
; under it), the progress, the end
DisableWelcomePage=yes
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
DisableFinishedPage=no
ShowLanguageDialog=no
#if Ver >= EncodeVer(6,6,0)
WizardStyle=modern dynamic windows11
#else
WizardStyle=modern
#endif
SetupIconFile=..\Assets\Simpl.ico
#if Ver >= EncodeVer(6,5,2)
WizardSmallImageFile=..\Assets\Simpl-256.png
#endif

; Simpl open (it stays in the notification area when its window is closed) is closed first: its mutex tells Setup and
; Uninstall it is there, [Code] asks it to quit, and Restart Manager closes whatever else holds the files
AppMutex={#AppMutexName}
SetupMutex=SimplCourses.Simpl.Setup
CloseApplications=yes
RestartApplications=no

; Settings > Apps
UninstallDisplayName=Simpl
UninstallDisplayIcon={app}\Simpl.exe

OutputDir={#OutputDir}
OutputBaseFilename={#OutputName}
Compression=lzma2/max
SolidCompression=yes
; (as small, made on four cores at once: CI makes it in about a third of the time)
LZMAUseSeparateProcess=yes
LZMANumBlockThreads=4
SetupLogging=yes

; signed, when CI has a way to sign (Artifact Signing; windows/SimplFluent/README.md, Signing): ISCC /DSign
; "/Ssimpl=<signtool ... $f>" signs Setup itself and its uninstaller, so neither is from an unknown publisher
#ifdef Sign
SignTool=simpl
SignedUninstaller=yes
#endif

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Messages]
WizardSelectTasks=Install Simpl
SelectTasksDesc=For you on this PC. No administrator needed.
SelectTasksLabel2=Simpl goes in your Start menu. Click Install to begin.
FinishedHeadingLabel=Simpl is installed
FinishedLabelNoIcons=Simpl is on this PC.
FinishedLabel=Find Simpl in your Start menu. Your settings and sign-in are kept apart from the app, so they stay through updates.
ClickFinish=Click Finish to close Setup.
; (%1: Simpl for the AppMutex check, "Setup" for the SetupMutex one -- another Setup already running -- as Setup
; fills it in for each)
SetupAppRunningError=%1 is still open. Close it, then click OK. Or click Cancel to stop.%n%nIf it is Simpl, it may be in the notification area, by the clock: right-click its icon there and choose Quit Simpl.
UninstallAppRunningError=%1 is still open. It may be in the notification area, by the clock.%n%nRight-click its icon there and choose Quit Simpl, then click OK. Or click Cancel to stop.
ConfirmUninstall=Uninstall Simpl from this PC?%n%nYour settings, grade history and saved sign-in are kept, encrypted (in AppData\Local\Simpl), in case you install Simpl again. To erase them too, first open Simpl's Settings > Data > Reset everything.
UninstalledAll=Simpl was removed from this PC.%n%nYour settings and saved sign-in are still in AppData\Local\Simpl, encrypted. Delete that folder if you no longer want them.

[CustomMessages]
SimplIsOpen=Simpl is open, so Setup will close it first.%n%nIt opens again at the end if you leave Open Simpl ticked.

[Tasks]
Name: "desktopicon"; Description: "Put a shortcut on the &desktop"; GroupDescription: "Shortcuts:"; Flags: unchecked

; (0.3.121) an earlier version's own folders -- extension and Web, the page's scripts -- are no longer deleted here
; ([InstallDelete]), before anything is put in: Setup never undoes that, so an update that failed after it left Simpl
; with no page scripts, opened on its kept screens and never ready again ("Couldn't update"). They are moved aside as
; the installing starts and put back if it never finishes ([Code], CurStepChanged and DeinitializeSetup).

[UninstallDelete]
; (what a Setup that was stopped dead -- the PC switched off -- left aside)
Type: filesandordirs; Name: "{app}\extension.before-update"
Type: filesandordirs; Name: "{app}\Web.before-update"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
; (both carry Simpl's app id: its windows, its taskbar button and these are one app, pinned as one)
Name: "{autoprograms}\Simpl"; Filename: "{app}\Simpl.exe"; WorkingDir: "{app}"; AppUserModelID: "{#AppUserModelID}"; Comment: "Your courses, as a Windows app"
Name: "{autodesktop}\Simpl"; Filename: "{app}\Simpl.exe"; WorkingDir: "{app}"; AppUserModelID: "{#AppUserModelID}"; Comment: "Your courses, as a Windows app"; Tasks: desktopicon

[Registry]
; (the name and picture Windows puts on Simpl's notifications, for its app id; gone with the uninstall)
Root: HKCU; Subkey: "Software\Classes\AppUserModelId\{#AppUserModelID}"; ValueType: string; ValueName: "DisplayName"; ValueData: "Simpl"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\AppUserModelId\{#AppUserModelID}"; ValueType: string; ValueName: "IconUri"; ValueData: "{app}\Assets\Simpl-256.png"

[Run]
; the last page's Open Simpl (ticked)
Filename: "{app}\Simpl.exe"; WorkingDir: "{app}"; Description: "Open Simpl"; Flags: nowait postinstall skipifsilent
; an update Simpl ran (/LAUNCH): Simpl opened again once the new version is in place
Filename: "{app}\Simpl.exe"; WorkingDir: "{app}"; Flags: nowait; Check: LaunchAfterUpdate

[Code]
const
  EVENT_MODIFY_STATE = $0002;

var
  { the new version put in place (ssPostInstall): an update that never got there opens the old one again }
  InstallDone: Boolean;
  { (0.3.121) the earlier version's extension and Web folders moved aside (ssInstall), to be put back if the new
    version never gets there }
  MovedAside: Boolean;

{ kernel32, to ask an open Simpl to quit. (Setup is a 32-bit program, as Inno Setup makes it by default: a handle fits
  in an Integer, and a BOOL is one.) }
function SimplOpenEvent(DesiredAccess: Cardinal; InheritHandle: Integer; Name: String): Integer;
  external 'OpenEventW@kernel32.dll stdcall';
function SimplSetEvent(Handle: Integer): Integer;
  external 'SetEvent@kernel32.dll stdcall';
function SimplCloseHandle(Handle: Integer): Integer;
  external 'CloseHandle@kernel32.dll stdcall';

function CommandLineHas(const Name: String): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 1 to ParamCount do
    if CompareText(ParamStr(I), Name) = 0 then
      Result := True;
end;

{ Run by Simpl to update itself (Restart to Update): Simpl is quitting already, and is opened again at the end. }
function UpdatingFromSimpl: Boolean;
begin
  Result := CommandLineHas('/LAUNCH');
end;

function LaunchAfterUpdate: Boolean;
begin
  Result := WizardSilent and UpdatingFromSimpl;
end;

{ A Simpl is open: every copy holds this mutex while it runs (Program.cs, Instance.Claim). }
function SimplRunning: Boolean;
begin
  Result := CheckForMutexes('{#AppMutexName}');
end;

{ Simpl asked to quit -- it listens for this event and quits as its own Quit Simpl does -- and given until Timeout
  (ms) to have gone. Each open copy takes one signal, so it is given again each second while one is left. True once
  none is open. }
function CloseSimpl(Timeout: Integer): Boolean;
var
  Waited, QuitEvent: Integer;
begin
  Waited := 0;
  while SimplRunning and (Waited < Timeout) do
  begin
    if Waited mod 1000 = 0 then
    begin
      QuitEvent := SimplOpenEvent(EVENT_MODIFY_STATE, 0, '{#QuitEventName}');
      if QuitEvent <> 0 then
      begin
        SimplSetEvent(QuitEvent);
        SimplCloseHandle(QuitEvent);
      end;
    end;
    Sleep(250);
    Waited := Waited + 250;
  end;
  Result := not SimplRunning;
  if Waited = 0 then
    Exit;
  if Result then
  begin
    Log('Simpl was open: asked to quit, it had gone after ' + IntToStr(Waited) + ' ms.');
    { (its web view's helper processes let go of their files a moment after it) }
    Sleep(1500);
  end
  else
    Log('Simpl was open: asked to quit, it was still open after ' + IntToStr(Waited) + ' ms.');
end;

{ Before Setup's own check that Simpl is not open: someone who opened Setup themselves is asked first; an update or a
  silent install closes it. Still open after that: Setup's check says so, with OK to try again. }
function InitializeSetup: Boolean;
begin
  Result := True;
  if not SimplRunning then
    Exit;
  if not WizardSilent and not UpdatingFromSimpl then
    if SuppressibleMsgBox(CustomMessage('SimplIsOpen'), mbConfirmation, MB_OKCANCEL, IDOK) <> IDOK then
    begin
      Result := False;
      Exit;
    end;
  CloseSimpl(30000);
end;

{ The desktop shortcut's page is the last before installing (the "ready" page is off): its button says Install. }
procedure CurPageChanged(CurPageID: Integer);
begin
  if CurPageID = wpSelectTasks then
    WizardForm.NextButton.Caption := SetupMessage(msgButtonInstall);
end;

{ (0.3.121) One of the earlier version's own folders (extension, Web, in the app's folder) moved aside as the installing starts,
  so nothing it had and this one has not is left to be read -- not deleted: Setup never undoes a delete, and an update
  that failed after one left Simpl with no page scripts. Left in place (and its files written over) if it cannot be
  moved. }
procedure MoveAside(const Name: String);
var
  Dir, Aside: String;
begin
  Dir := ExpandConstant('{app}\' + Name);
  Aside := Dir + '.before-update';
  if DirExists(Aside) then
    DelTree(Aside, True, True, True);
  if not DirExists(Dir) then
    Exit;
  if RenameFile(Dir, Aside) then
    Log('Moved aside until the new version is in: ' + Name)
  else
    Log('Could not move ' + Name + ' aside: its files are written over where they are.');
end;

{ The installing never finished: the folder as the earlier version had it put back in place of whatever part of the
  new one got there (Setup's own rollback takes back what it wrote, not what was moved). }
procedure PutBack(const Name: String);
var
  Dir, Aside: String;
begin
  Dir := ExpandConstant('{app}\' + Name);
  Aside := Dir + '.before-update';
  if not DirExists(Aside) then
    Exit;
  if DirExists(Dir) then
    DelTree(Dir, True, True, True);
  if RenameFile(Aside, Dir) then
    Log('The installing did not finish: ' + Name + ' put back as it was.')
  else
    Log('The installing did not finish, and ' + Name + ' could not be put back.');
end;

{ The new version is in: what was moved aside is not needed. }
procedure DropAside(const Name: String);
var
  Aside: String;
begin
  Aside := ExpandConstant('{app}\' + Name) + '.before-update';
  if DirExists(Aside) then
    DelTree(Aside, True, True, True);
end;

{ The installing starts (ssInstall: before anything is written): the earlier version's own folders moved aside. The new
  version is in place: ssPostInstall comes only after a successful install (and after the [Run] entries, which also run
  only then). }
procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssInstall then
  begin
    MovedAside := True;
    MoveAside('extension');
    MoveAside('Web');
  end;
  if CurStep = ssPostInstall then
  begin
    InstallDone := True;
    DropAside('extension');
    DropAside('Web');
  end;
end;

{ An update Simpl ran (Restart to Update) that could not put the new version in place -- another Simpl that would not
  quit (Setup's check answered Cancel, as /SUPPRESSMSGBOXES does), another Setup running, a file it could not replace:
  Simpl has quit already and [Run] never comes, so the version that was there is opened again rather than left closed.
  (Called whenever Setup ends, even before anything is installed.) }
procedure DeinitializeSetup;
var
  Dir, Exe: String;
  ResultCode: Integer;
begin
  { (0.3.121) any install that started and did not finish, an update or not: the page's scripts as they were }
  if MovedAside and not InstallDone then
  begin
    PutBack('extension');
    PutBack('Web');
  end;
  if InstallDone or not WizardSilent or not UpdatingFromSimpl then
    Exit;
  { (the installed copy's entry in Settings > Apps, named by AppId) }
  if not RegQueryStringValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{B65F70B7-E13E-4CCC-9E1C-0B659660D130}_is1',
    'InstallLocation', Dir) then
  begin
    Log('The update did not finish, and no installed Simpl was found to open again.');
    Exit;
  end;
  Exe := AddBackslash(Dir) + 'Simpl.exe';
  if not FileExists(Exe) then
  begin
    Log('The update did not finish, and ' + Exe + ' is not there to open again.');
    Exit;
  end;
  Log('The update did not finish: opening the copy before it again (' + Exe + ').');
  Exec(Exe, '', Dir, SW_SHOWNORMAL, ewNoWait, ResultCode);
end;

{ Uninstalling, once it is confirmed: an open Simpl is closed before Uninstall's own check that it is not. }
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usAppMutexCheck then
    CloseSimpl(15000);
end;
