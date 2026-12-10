# Simpl-Setup.exe — the installer's window

What a student opens to install Simpl for Windows: one small window on Mica (a solid ground on Windows 10), drawn with
Direct2D and DirectWrite so it is up the moment it is opened. Simpl's mark, its name, **Install** (or **Update**, where
Simpl is installed already); then a thin line as Simpl goes in; then "Simpl is ready", Simpl opens, and the window goes.
No pages and no questions. It follows Windows' light or dark mode, and closes with Esc or its ✕ (not while installing).

The installing is Inno Setup's, as before: `../SimplFluent/Installer/Simpl.iss`, built by CI as `Simpl-Install.exe`
and carried inside this program (resource 101). Install writes it to a folder of its own in `%TEMP%` and runs it with
`/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS /LOG=…`: an open Simpl is asked to quit first (the
script's own code), the progress line follows the log's "Dest filename:" lines against the number of Simpl's files
(`SIMPL_FILE_COUNT`), and Simpl is opened from here once the installer says it is in.

**Started with any arguments at all, this window never shows**: the installer inside is run with exactly those
arguments, and its exit code is this program's. Simpl's own updates (`Support/Updates.cs`: `/VERYSILENT
/SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS /LAUNCH`) and every silent install, `/DIR=` and `/LOG=` included, work
as they did; the uninstaller is Inno Setup's.

Built by `.github/workflows/windows-fluent.yml` (the installer part), right after ISCC:

    cmake -S windows/SetupFront -B build-setup -A x64 -DSIMPL_INNER=<dist\Simpl-Install.exe> -DSIMPL_FILE_COUNT=<n>
          -DSIMPL_VERSION=0.3.117.512 "-DSIMPL_DISPLAY_VERSION=0.3.117 (v512)"
    cmake --build build-setup --config Release

then signed like the rest. The same part opens it as a student would (`SIMPL_SETUP_TEST=install` presses Install
1.5 s after it is up), times how long its window takes to show, pictures it (`setup-window.png`,
`setup-window-installing.png`), and checks Simpl was installed, listed in Settings > Apps and opened.
