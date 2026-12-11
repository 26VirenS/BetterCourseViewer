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

**Started with arguments**, the installer inside is run with exactly those arguments, and its exit code is this
program's. Simpl's own updates (`Support/Updates.cs`: `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS
/LAUNCH`) and every silent install, `/DIR=` and `/LOG=` included, work as they did; the uninstaller is Inno Setup's.
With arguments the window does not show, except for an update Simpl starts while it is on screen:

**An update's window (0.3.124).** Simpl adds `/SIMPLWINDOW` when its window was up or the student pressed Restart to
Update (the installer never sees it; an earlier Simpl, which does not, is looked for on screen instead). The window,
titled "Updating Simpl" and kept above other windows, shows the update from its first frame: "Updating Simpl…", the
line following Simpl's own `/LOG=`, and "To 0.3.124 · Simpl opens again when it's done"; then "Simpl is up to date"
until the new Simpl's window is up (ten seconds at most), and it goes. An update that fails says so, "Simpl stays as it
was", and goes after six seconds, its exit code the installer's. Nothing to press; ✕ only once it is done.

Built by `.github/workflows/windows-fluent.yml` (the installer part), right after ISCC:

    cmake -S windows/SetupFront -B build-setup -A x64 -DSIMPL_INNER=<dist\Simpl-Install.exe> -DSIMPL_FILE_COUNT=<n>
          -DSIMPL_VERSION=0.3.117.512 "-DSIMPL_DISPLAY_VERSION=0.3.117 (v512)"
    cmake --build build-setup --config Release

then signed like the rest. The same part opens it as a student would (`SIMPL_SETUP_TEST=install` presses Install
1.5 s after it is up), times how long its window takes to show, pictures it (`setup-window.png`,
`setup-window-installing.png`), and checks Simpl was installed, listed in Settings > Apps and opened. Its update over
an open Simpl runs with `/SIMPLWINDOW` and checks the update's window comes up (`update-window.png`).
