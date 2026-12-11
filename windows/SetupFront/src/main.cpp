// Simpl Setup: the installer as a student meets it. One small window, drawn with Direct2D and DirectWrite so it is
// up the moment it is opened: Simpl's mark, its name, Install; then a thin line as Simpl goes in; then "Simpl is ready",
// and Simpl opens by itself. No pages, no questions.
//
// The installing itself is Inno Setup's, as before (windows/SimplFluent/Installer/Simpl.iss, built as Simpl-Install.exe
// and carried in this file as resource 101): written to a folder of its own in %TEMP% and run silently. Started with
// any arguments at all -- Simpl's own updates run Simpl-Setup.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART
// /CLOSEAPPLICATIONS /LAUNCH (Support/Updates.cs) -- the installer inside is run with those same arguments, and its exit
// code is this one's. (0.3.124) An update Simpl starts while its window is on screen (/SIMPLWINDOW, which the installer
// never sees), or one an earlier Simpl starts while its window is up, shows this window as it goes: "Updating Simpl",
// the line following the files, then "Simpl is up to date" until the new Simpl is open -- so the time Simpl is away is
// never a blank. Otherwise it stays as quiet as ever.
#include <windows.h>
#include <shellapi.h>
#include <shlwapi.h>
#include <dwmapi.h>
#include <d2d1.h>
#include <dwrite.h>
#include <wincodec.h>

#include <atomic>
#include <cmath>
#include <cwctype>
#include <cstring>
#include <string>
#include <thread>

#ifndef SIMPL_FILE_COUNT
#define SIMPL_FILE_COUNT 0
#endif
#if __has_include("version.h")
#include "version.h" // (SIMPL_DISPLAY_VERSION_TEXT, written by CMake: "0.3.124 (v460)")
#endif
#ifndef SIMPL_DISPLAY_VERSION_TEXT
#define SIMPL_DISPLAY_VERSION_TEXT L""
#endif

namespace {

// ---- small COM holder ---------------------------------------------------------------------------------------------
template <class T>
struct Com {
    T* p = nullptr;
    Com() = default;
    Com(const Com&) = delete;
    Com& operator=(const Com&) = delete;
    ~Com() { reset(); }
    void reset() { if (p) { p->Release(); p = nullptr; } }
    T** put() { reset(); return &p; }
    T* operator->() const { return p; }
    explicit operator bool() const { return p != nullptr; }
};

constexpr int kInnerResource = 101;
constexpr int kLogoResource = 102;
constexpr wchar_t kUninstallKey[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\{B65F70B7-E13E-4CCC-9E1C-0B659660D130}_is1";
constexpr wchar_t kAppMutex[] = L"SimplCourses.Simpl.App";
constexpr wchar_t kTitle[] = L"Simpl Setup";
constexpr wchar_t kUpdateTitle[] = L"Updating Simpl";
constexpr wchar_t kWindowFlag[] = L"/SIMPLWINDOW";
constexpr UINT WM_INSTALLED = WM_APP + 1; // wParam: the installer's exit code
constexpr UINT_PTR kFrameTimer = 1, kCloseTimer = 2, kTestTimer = 3, kOpenedTimer = 4;

// The window, in DIPs.
constexpr float kWidth = 420, kHeight = 300, kCloseW = 46, kCloseH = 32;

// ---- the installer inside ------------------------------------------------------------------------------------------

std::wstring TempFolder() {
    wchar_t tmp[MAX_PATH + 1] = {};
    GetTempPathW(MAX_PATH, tmp);
    std::wstring dir = std::wstring(tmp) + L"Simpl-Setup-" + std::to_wstring(GetCurrentProcessId());
    CreateDirectoryW(dir.c_str(), nullptr);
    return dir;
}

// Writes the installer carried inside to `dir`; its path, or "" when it could not (no resource: a Setup built without
// one, a disk that is full).
std::wstring WriteInner(const std::wstring& dir) {
    HRSRC res = FindResourceW(nullptr, MAKEINTRESOURCEW(kInnerResource), MAKEINTRESOURCEW(10) /* RT_RCDATA */);
    if (!res) return L"";
    HGLOBAL global = LoadResource(nullptr, res);
    const BYTE* data = global ? static_cast<const BYTE*>(LockResource(global)) : nullptr;
    DWORD size = SizeofResource(nullptr, res);
    if (!data || size == 0) return L"";
    std::wstring path = dir + L"\\Simpl-Install.exe";
    HANDLE file = CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (file == INVALID_HANDLE_VALUE) return L"";
    DWORD done = 0;
    bool ok = true;
    while (done < size && ok) {
        DWORD chunk = (size - done) < (8u << 20) ? (size - done) : (8u << 20), wrote = 0;
        ok = WriteFile(file, data + done, chunk, &wrote, nullptr) && wrote == chunk;
        done += wrote;
    }
    CloseHandle(file);
    if (!ok) { DeleteFileW(path.c_str()); return L""; }
    return path;
}

// Runs the installer with `args` (as typed after its name) and waits; its exit code, or a code of Setup's own:
// 1 (as Inno Setup's "failed to initialize") when it could not be started.
DWORD RunInner(const std::wstring& exe, const std::wstring& args, const std::wstring& dir) {
    std::wstring command = L"\"" + exe + L"\"" + (args.empty() ? L"" : L" " + args);
    STARTUPINFOW si = {};
    si.cb = sizeof si;
    PROCESS_INFORMATION pi = {};
    if (!CreateProcessW(exe.c_str(), command.data(), nullptr, nullptr, FALSE, 0, nullptr, dir.c_str(), &si, &pi)) return 1;
    CloseHandle(pi.hThread);
    WaitForSingleObject(pi.hProcess, INFINITE);
    DWORD code = 1;
    GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hProcess);
    return code;
}

// The folder of Setup's own, gone (its installer may hold on to its file for a moment after it has ended).
void RemoveFolder(const std::wstring& dir, bool keepLog = false) {
    std::wstring exe = dir + L"\\Simpl-Install.exe";
    for (int i = 0; i < 20 && GetFileAttributesW(exe.c_str()) != INVALID_FILE_ATTRIBUTES && !DeleteFileW(exe.c_str()); i++) Sleep(150);
    if (keepLog) return; // (an install that failed: its log stays, for whoever helps)
    DeleteFileW((dir + L"\\Setup.log").c_str());
    RemoveDirectoryW(dir.c_str());
}

// What follows this program's own name on its command line, exactly as typed.
std::wstring ArgumentsAsTyped() {
    const wchar_t* s = GetCommandLineW();
    if (*s == L'"') {
        s++;
        while (*s && *s != L'"') s++;
        if (*s) s++;
    } else {
        while (*s && *s != L' ' && *s != L'\t') s++;
    }
    while (*s == L' ' || *s == L'\t') s++;
    return s;
}

std::wstring Lower(std::wstring s) {
    for (auto& c : s) c = static_cast<wchar_t>(towlower(c));
    return s;
}

// `flag` taken out of `args` (any case, as a word of its own); whether it was there.
bool TakeFlag(std::wstring& args, const wchar_t* flag) {
    std::wstring low = Lower(args), want = Lower(flag);
    for (size_t at = low.find(want); at != std::wstring::npos; at = low.find(want, at + 1)) {
        size_t end = at + want.size();
        bool starts = at == 0 || low[at - 1] == L' ' || low[at - 1] == L'\t';
        bool ends = end == low.size() || low[end] == L' ' || low[end] == L'\t';
        if (!starts || !ends) continue;
        while (end < args.size() && (args[end] == L' ' || args[end] == L'\t')) end++;
        args.erase(at, end - at);
        while (!args.empty() && (args.back() == L' ' || args.back() == L'\t')) args.pop_back();
        return true;
    }
    return false;
}

bool HasFlag(const std::wstring& args, const wchar_t* flag) {
    std::wstring copy = args;
    return TakeFlag(copy, flag);
}

// The log the installer is told to write (/LOG="..." or /LOG=...), or "".
std::wstring LogFromArgs(const std::wstring& args) {
    std::wstring low = Lower(args);
    size_t at = low.find(L"/log=");
    if (at == std::wstring::npos) return L"";
    bool quoted = at > 0 && args[at - 1] == L'"';
    size_t from = at + 5, to = quoted ? args.find(L'"', from) : args.find_first_of(L" \t", from);
    std::wstring path = args.substr(from, to == std::wstring::npos ? std::wstring::npos : to - from);
    if (!path.empty() && path.front() == L'"') path.erase(0, 1);
    if (!path.empty() && path.back() == L'"') path.pop_back();
    return path;
}

// Where Simpl is installed (Settings > Apps' entry, by the installer's AppId), else where it goes by default.
std::wstring InstalledFolder() {
    wchar_t buf[MAX_PATH * 2] = {};
    DWORD size = sizeof buf;
    if (RegGetValueW(HKEY_CURRENT_USER, kUninstallKey, L"InstallLocation", RRF_RT_REG_SZ, nullptr, buf, &size) == ERROR_SUCCESS && buf[0]) {
        std::wstring dir = buf;
        while (!dir.empty() && (dir.back() == L'\\' || dir.back() == L'/')) dir.pop_back();
        return dir;
    }
    wchar_t local[MAX_PATH] = {};
    DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", local, MAX_PATH);
    return n ? std::wstring(local) + L"\\Programs\\Simpl" : L"";
}

bool Installed() {
    HKEY key = nullptr;
    if (RegOpenKeyExW(HKEY_CURRENT_USER, kUninstallKey, 0, KEY_READ, &key) != ERROR_SUCCESS) return false;
    RegCloseKey(key);
    return true;
}

bool SimplOpen() {
    HANDLE m = OpenMutexW(SYNCHRONIZE, FALSE, kAppMutex);
    if (!m) return false;
    CloseHandle(m);
    return true;
}

// A window of Simpl's on screen now: shown, not minimized, not cloaked (another desktop), window-sized.
BOOL CALLBACK FindSimplWindow(HWND h, LPARAM lp) {
    if (!IsWindowVisible(h) || IsIconic(h) || GetWindow(h, GW_OWNER)) return TRUE;
    DWORD cloaked = 0;
    if (SUCCEEDED(DwmGetWindowAttribute(h, 14 /* DWMWA_CLOAKED */, &cloaked, sizeof cloaked)) && cloaked) return TRUE;
    RECT r;
    if (!GetWindowRect(h, &r) || r.right - r.left < 200 || r.bottom - r.top < 150) return TRUE;
    DWORD pid = 0;
    GetWindowThreadProcessId(h, &pid);
    if (!pid || pid == GetCurrentProcessId()) return TRUE;
    HANDLE p = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
    if (!p) return TRUE;
    wchar_t path[MAX_PATH * 2] = {};
    DWORD n = MAX_PATH * 2;
    bool simpl = QueryFullProcessImageNameW(p, 0, path, &n) && lstrcmpiW(PathFindFileNameW(path), L"Simpl.exe") == 0;
    CloseHandle(p);
    if (!simpl) return TRUE;
    *reinterpret_cast<bool*>(lp) = true;
    return FALSE;
}

bool SimplOnScreen() {
    bool found = false;
    EnumWindows(FindSimplWindow, reinterpret_cast<LPARAM>(&found));
    return found;
}

// The version going in, as a student reads it: "0.3.124" (of "0.3.124 (v460)").
std::wstring ShortVersion() {
    std::wstring v = SIMPL_DISPLAY_VERSION_TEXT;
    size_t cut = v.find(L" (");
    if (cut != std::wstring::npos) v.resize(cut);
    return v == L"0.0.0" ? L"" : v;
}

// ---- how it looks ----------------------------------------------------------------------------------------------------

bool DarkMode() {
    DWORD light = 1, size = sizeof light;
    RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", L"AppsUseLightTheme",
                 RRF_RT_REG_DWORD, nullptr, &light, &size);
    return light == 0;
}

DWORD WindowsBuild() {
    using RtlGetVersionFn = LONG(WINAPI*)(OSVERSIONINFOW*);
    auto fn = reinterpret_cast<RtlGetVersionFn>(reinterpret_cast<void*>(GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "RtlGetVersion")));
    OSVERSIONINFOW v = {};
    v.dwOSVersionInfoSize = sizeof v;
    return fn && fn(&v) == 0 ? v.dwBuildNumber : 0;
}

D2D1_COLOR_F Rgb(UINT32 rgb, float a = 1.f) {
    return D2D1::ColorF(((rgb >> 16) & 0xff) / 255.f, ((rgb >> 8) & 0xff) / 255.f, (rgb & 0xff) / 255.f, a);
}

struct Palette {
    D2D1_COLOR_F ground, ink, ink2, ink3, track, accent, accentHover, accentPress, accentInk, closeHover, ok;
};

Palette PaletteFor(bool dark) {
    if (dark)
        return {Rgb(0x202020), Rgb(0xffffff), Rgb(0xc5c5c5), Rgb(0x9a9a9a), Rgb(0xffffff, .12f), Rgb(0x4cc2ff), Rgb(0x6fcdff), Rgb(0x3aa0d6),
                Rgb(0x000000), Rgb(0xc42b1c), Rgb(0x6ccb5f)};
    return {Rgb(0xf3f3f3), Rgb(0x1b1b1b), Rgb(0x5f5f5f), Rgb(0x8a8a8a), Rgb(0x000000, .09f), Rgb(0x0067c0), Rgb(0x1975c5), Rgb(0x0f5ba3),
            Rgb(0xffffff), Rgb(0xc42b1c), Rgb(0x0f7b0f)};
}

float EaseOut(float t) { t = t < 0 ? 0 : t > 1 ? 1 : t; return 1 - (1 - t) * (1 - t) * (1 - t); }

// ---- the window ------------------------------------------------------------------------------------------------------

enum class Stage { Ready, Installing, Done, Failed };

struct App {
    HWND hwnd = nullptr;
    UINT dpi = 96;
    bool dark = false, mica = false;
    Palette pal{};
    Stage stage = Stage::Ready;
    DWORD exitCode = 0;
    bool wasInstalled = false, wasOpen = false;
    bool update = false;          // (0.3.124) an update Simpl started: shown as it goes, then gone once Simpl is open
    std::wstring updateArgs;      // ...the installer's arguments, as Simpl gave them
    ULONGLONG doneAt = 0;

    Com<ID2D1Factory> d2d;
    Com<IDWriteFactory> dw;
    Com<ID2D1HwndRenderTarget> rt;
    Com<ID2D1SolidColorBrush> brush;
    Com<ID2D1Bitmap> logo;
    Com<IDWriteTextFormat> titleFmt, subFmt, buttonFmt, fineFmt;
    Com<IWICImagingFactory> wic;
    Com<IWICBitmapSource> logoSource; // (kept to make the bitmap again, at the screen's own size, for a new target)

    // the pointer
    bool overButton = false, overClose = false, pressingButton = false, pressingClose = false;

    // motion: the stage's words arriving, the line's progress
    ULONGLONG stageAt = 0, installAt = 0;
    float shown = 0;              // the line as drawn, 0..1
    std::atomic<int> filesSeen{0};
    std::wstring folder, logPath;
    long long logRead = 0;
    std::thread worker;
};

App g;

float Scale() { return g.dpi / 96.f; }

D2D1_RECT_F ButtonRect() {
    // (the Ready and Failed stages' button, centred, where the layout below puts it)
    const float w = 168, h = 36, top = (kHeight - 206) / 2 + 72 + 18 + 30 + 6 + 20 + 26;
    return D2D1::RectF((kWidth - w) / 2, top, (kWidth + w) / 2, top + h);
}
D2D1_RECT_F CloseRect() { return D2D1::RectF(kWidth - kCloseW, 0, kWidth, kCloseH); }
bool ButtonShown() { return !g.update && (g.stage == Stage::Ready || g.stage == Stage::Failed); }
bool Inside(const D2D1_RECT_F& r, float x, float y) { return x >= r.left && x < r.right && y >= r.top && y < r.bottom; }

void Animate() { SetTimer(g.hwnd, kFrameTimer, 15, nullptr); }

void MakeTextFormats() {
    auto make = [](Com<IDWriteTextFormat>& f, const wchar_t* family, DWRITE_FONT_WEIGHT weight, float size) {
        g.dw->CreateTextFormat(family, nullptr, weight, DWRITE_FONT_STYLE_NORMAL, DWRITE_FONT_STRETCH_NORMAL, size, L"en-us", f.put());
        if (f) {
            f->SetTextAlignment(DWRITE_TEXT_ALIGNMENT_CENTER);
            f->SetParagraphAlignment(DWRITE_PARAGRAPH_ALIGNMENT_CENTER);
            f->SetWordWrapping(DWRITE_WORD_WRAPPING_WRAP);
        }
    };
    // (Segoe UI Variable on Windows 11; DirectWrite gives Segoe UI where it is not there)
    make(g.titleFmt, L"Segoe UI Variable Display", DWRITE_FONT_WEIGHT_SEMI_BOLD, 24);
    make(g.subFmt, L"Segoe UI Variable Text", DWRITE_FONT_WEIGHT_NORMAL, 13.5f);
    make(g.buttonFmt, L"Segoe UI Variable Text", DWRITE_FONT_WEIGHT_SEMI_BOLD, 14);
    make(g.fineFmt, L"Segoe UI Variable Text", DWRITE_FONT_WEIGHT_NORMAL, 11.5f);
}

void LoadLogo() {
    HRSRC res = FindResourceW(nullptr, MAKEINTRESOURCEW(kLogoResource), MAKEINTRESOURCEW(10));
    HGLOBAL global = res ? LoadResource(nullptr, res) : nullptr;
    BYTE* data = global ? static_cast<BYTE*>(LockResource(global)) : nullptr;
    if (!data) return;
    if (FAILED(CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER, __uuidof(IWICImagingFactory), reinterpret_cast<void**>(g.wic.put())))) return;
    IWICImagingFactory* wic = g.wic.p;
    Com<IWICStream> stream;
    Com<IWICBitmapDecoder> decoder;
    Com<IWICBitmapFrameDecode> frame;
    Com<IWICFormatConverter> converter;
    if (FAILED(wic->CreateStream(stream.put())) || FAILED(stream->InitializeFromMemory(data, SizeofResource(nullptr, res)))) return;
    if (FAILED(wic->CreateDecoderFromStream(stream.p, nullptr, WICDecodeMetadataCacheOnLoad, decoder.put()))) return;
    if (FAILED(decoder->GetFrame(0, frame.put())) || FAILED(wic->CreateFormatConverter(converter.put()))) return;
    if (FAILED(converter->Initialize(frame.p, GUID_WICPixelFormat32bppPBGRA, WICBitmapDitherTypeNone, nullptr, 0, WICBitmapPaletteTypeCustom))) return;
    converter->QueryInterface(__uuidof(IWICBitmapSource), reinterpret_cast<void**>(g.logoSource.put()));
}

void ApplyLook() {
    g.dark = DarkMode();
    g.pal = PaletteFor(g.dark);
    BOOL dark = g.dark;
    DwmSetWindowAttribute(g.hwnd, 20 /* DWMWA_USE_IMMERSIVE_DARK_MODE */, &dark, sizeof dark);
    DWORD build = WindowsBuild();
    // (Windows 11's own surface colour, solid: Mica needs the frame drawn into the window, and Windows then draws its own
    //  minimise and close buttons over it -- two closes in the corner)
    g.mica = false;
    if (build >= 22000) {
        int round = 2; // DWMWCP_ROUND
        DwmSetWindowAttribute(g.hwnd, 33 /* DWMWA_WINDOW_CORNER_PREFERENCE */, &round, sizeof round);
    }
    InvalidateRect(g.hwnd, nullptr, FALSE);
}

bool EnsureTarget() {
    if (g.rt) return true;
    RECT rc;
    GetClientRect(g.hwnd, &rc);
    D2D1_RENDER_TARGET_PROPERTIES props = D2D1::RenderTargetProperties(
        D2D1_RENDER_TARGET_TYPE_DEFAULT, D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, g.mica ? D2D1_ALPHA_MODE_PREMULTIPLIED : D2D1_ALPHA_MODE_IGNORE), 96.f, 96.f); // (opaque: ClearType text)
    if (FAILED(g.d2d->CreateHwndRenderTarget(props, D2D1::HwndRenderTargetProperties(g.hwnd, D2D1::SizeU(rc.right - rc.left, rc.bottom - rc.top)), g.rt.put())))
        return false;
    g.rt->SetDpi(static_cast<float>(g.dpi), static_cast<float>(g.dpi));
    g.rt->SetTextAntialiasMode(g.mica ? D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE : D2D1_TEXT_ANTIALIAS_MODE_CLEARTYPE);
    g.rt->CreateSolidColorBrush(g.pal.ink, g.brush.put());
    if (g.logoSource) {
        // the mark scaled once to its size on this screen (72 DIPs), so it is drawn pixel for pixel, sharp
        UINT side = static_cast<UINT>(std::lround(72 * Scale()));
        Com<IWICBitmapScaler> scaler;
        if (g.wic && SUCCEEDED(g.wic->CreateBitmapScaler(scaler.put())) &&
            SUCCEEDED(scaler->Initialize(g.logoSource.p, side, side, WICBitmapInterpolationModeFant)))
            g.rt->CreateBitmapFromWicBitmap(scaler.p, nullptr, g.logo.put());
        else
            g.rt->CreateBitmapFromWicBitmap(g.logoSource.p, nullptr, g.logo.put());
    }
    return true;
}

void Text(const wchar_t* s, IDWriteTextFormat* f, D2D1_COLOR_F c, float top, float height, float alpha) {
    if (!f) return;
    c.a *= alpha;
    g.brush->SetColor(c);
    g.rt->DrawText(s, static_cast<UINT32>(wcslen(s)), f, D2D1::RectF(36, top, kWidth - 36, top + height), g.brush.p);
}

void Logo(float top, float alpha) {
    D2D1_RECT_F r = D2D1::RectF((kWidth - 72) / 2, top, (kWidth + 72) / 2, top + 72);
    if (g.logo) g.rt->DrawBitmap(g.logo.p, r, alpha, D2D1_BITMAP_INTERPOLATION_MODE_LINEAR);
}

void Paint() {
    if (!EnsureTarget()) return;
    g.rt->BeginDraw();
    g.rt->Clear(g.mica ? D2D1::ColorF(0, 0, 0, 0) : g.pal.ground);
    const Palette& p = g.pal;
    ULONGLONG now = GetTickCount64();
    float arrive = EaseOut((now - g.stageAt) / 220.f);       // the stage's words fading in
    float rise = (1 - arrive) * 6;                           // ...from a little below

    // the window's own close button: the only thing in its corner
    if (g.overClose && g.stage != Stage::Installing) {
        g.brush->SetColor(p.closeHover);
        g.rt->FillRectangle(CloseRect(), g.brush.p);
    }
    {
        D2D1_COLOR_F x = g.overClose && g.stage != Stage::Installing ? Rgb(0xffffff) : p.ink2;
        if (g.stage == Stage::Installing) x.a *= .35f;
        g.brush->SetColor(x);
        float cx = kWidth - kCloseW / 2, cy = kCloseH / 2, h = 5;
        g.rt->DrawLine(D2D1::Point2F(cx - h, cy - h), D2D1::Point2F(cx + h, cy + h), g.brush.p, 1.f);
        g.rt->DrawLine(D2D1::Point2F(cx + h, cy - h), D2D1::Point2F(cx - h, cy + h), g.brush.p, 1.f);
    }

    switch (g.stage) {
    case Stage::Ready:
    case Stage::Failed: {
        bool failed = g.stage == Stage::Failed;
        float top = (kHeight - 206) / 2;
        Logo(top, 1);
        top += 72 + 18;
        Text(failed ? (g.update ? L"Simpl couldn’t be updated" : L"Simpl couldn’t be installed") : L"Simpl", g.titleFmt.p, p.ink, top + rise, 30, arrive);
        top += 30 + 6;
        std::wstring sub;
        if (failed && g.update) {
            sub = L"Simpl stays as it was, and tries again later.";
        } else if (failed) {
            sub = g.exitCode == 2 || g.exitCode == 5 ? L"It was stopped before it finished."
                : g.exitCode == 1 ? L"Setup couldn’t start. Try again in a moment."
                : L"Something went wrong (code " + std::to_wstring(g.exitCode) + L").";
        } else {
            sub = g.wasOpen ? L"Simpl is open. It closes, and opens again once it’s done." : L"Canvas and Brightspace, simply.";
        }
        Text(sub.c_str(), g.subFmt.p, p.ink2, top + rise, 20, arrive);
        if (!ButtonShown()) break; // (an update's: it closes by itself, Simpl opened as it was)
        D2D1_RECT_F b = ButtonRect();
        g.brush->SetColor(g.pressingButton && g.overButton ? p.accentPress : g.overButton ? p.accentHover : p.accent);
        g.rt->FillRoundedRectangle(D2D1::RoundedRect(b, 18, 18), g.brush.p);
        const wchar_t* word = failed ? L"Try Again" : g.wasInstalled ? L"Update" : L"Install";
        g.brush->SetColor(p.accentInk);
        if (g.buttonFmt) g.rt->DrawText(word, static_cast<UINT32>(wcslen(word)), g.buttonFmt.p, b, g.brush.p);
        const wchar_t* fine = failed ? L"Press Try Again, or close this and open Simpl-Setup.exe again." : L"For you on this PC · No administrator needed";
        Text(fine, g.fineFmt.p, p.ink3, kHeight - 16 - 18, 18, 1);
        break;
    }
    case Stage::Installing: {
        float top = (kHeight - (g.update ? 196 : 153)) / 2;
        Logo(top, 1);
        top += 72 + 18;
        Text(g.update ? L"Updating Simpl…" : g.wasInstalled ? L"Updating…" : L"Installing…", g.titleFmt.p, p.ink, top + rise, 30, arrive);
        top += 30 + 30;
        const float w = 220, x = (kWidth - w) / 2;
        g.brush->SetColor(p.track);
        g.rt->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(x, top, x + w, top + 4), 2, 2), g.brush.p);
        float fill = 4 + (w - 4) * (g.shown < 0 ? 0 : g.shown > 1 ? 1 : g.shown);
        g.brush->SetColor(p.accent);
        g.rt->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(x, top, x + fill, top + 4), 2, 2), g.brush.p);
        if (g.update) {
            // (what the student is waiting for, said once: Simpl is away until this is done)
            std::wstring v = ShortVersion();
            std::wstring line = v.empty() ? L"Simpl opens again when it’s done." : L"To " + v + L" · Simpl opens again when it’s done.";
            Text(line.c_str(), g.fineFmt.p, p.ink3, top + 4 + 19, 20, arrive);
        }
        break;
    }
    case Stage::Done: {
        float top = (kHeight - 146) / 2;
        Logo(top, 1);
        // a tick on the mark's corner, grown in
        float pop = EaseOut((now - g.stageAt) / 260.f);
        float cx = (kWidth + 72) / 2 - 2, cy = top + 72 - 2, r = 13 * (0.6f + 0.4f * pop);
        g.brush->SetColor(g.mica ? p.ground : p.ground);
        g.rt->FillEllipse(D2D1::Ellipse(D2D1::Point2F(cx, cy), r + 3, r + 3), g.brush.p);
        D2D1_COLOR_F ok = p.ok;
        ok.a *= pop;
        g.brush->SetColor(ok);
        g.rt->FillEllipse(D2D1::Ellipse(D2D1::Point2F(cx, cy), r, r), g.brush.p);
        g.brush->SetColor(D2D1::ColorF(1, 1, 1, pop));
        float s = r / 13;
        g.rt->DrawLine(D2D1::Point2F(cx - 5.5f * s, cy + .5f * s), D2D1::Point2F(cx - 1.5f * s, cy + 4.5f * s), g.brush.p, 2.2f * s);
        g.rt->DrawLine(D2D1::Point2F(cx - 1.5f * s, cy + 4.5f * s), D2D1::Point2F(cx + 6 * s, cy - 4.5f * s), g.brush.p, 2.2f * s);
        top += 72 + 18;
        if (g.update) {
            std::wstring v = ShortVersion();
            std::wstring sub = v.empty() ? L"Opening Simpl…" : L"Version " + v + L" · Opening Simpl…";
            Text(L"Simpl is up to date", g.titleFmt.p, p.ink, top + rise, 30, arrive);
            Text(sub.c_str(), g.subFmt.p, p.ink2, top + 36 + rise, 20, arrive);
        } else {
            Text(L"Simpl is ready", g.titleFmt.p, p.ink, top + rise, 30, arrive);
            Text(L"Opening now…", g.subFmt.p, p.ink2, top + 36 + rise, 20, arrive);
        }
        break;
    }
    }
    if (g.rt->EndDraw() == static_cast<HRESULT>(D2DERR_RECREATE_TARGET)) {
        g.logo.reset();
        g.brush.reset();
        g.rt.reset();
    }
}

void SetStage(Stage s) {
    g.stage = s;
    g.stageAt = GetTickCount64();
    g.overButton = g.pressingButton = false;
    Animate();
    InvalidateRect(g.hwnd, nullptr, FALSE);
}

// The installer's log, read as it grows: each file it writes is a "Dest filename:" line.
void ReadLog() {
    if (g.logPath.empty()) return;
    HANDLE f = CreateFileW(g.logPath.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, 0, nullptr);
    if (f == INVALID_HANDLE_VALUE) return;
    LARGE_INTEGER size = {};
    GetFileSizeEx(f, &size);
    if (size.QuadPart > g.logRead) {
        LARGE_INTEGER at = {};
        at.QuadPart = g.logRead > 64 ? g.logRead - 64 : 0; // (a little before, so a line split between reads is seen whole)
        SetFilePointerEx(f, at, nullptr, FILE_BEGIN);
        std::string chunk(static_cast<size_t>(size.QuadPart - at.QuadPart), '\0');
        DWORD got = 0;
        if (ReadFile(f, chunk.data(), static_cast<DWORD>(chunk.size()), &got, nullptr)) {
            chunk.resize(got);
            const char* key = "Dest filename:";
            size_t from = g.logRead - at.QuadPart, pos = chunk.find(key, 0);
            int seen = 0;
            while (pos != std::string::npos) {
                if (pos >= from) seen++;
                pos = chunk.find(key, pos + 1);
            }
            g.filesSeen += seen;
            g.logRead = at.QuadPart + got;
        }
    }
    CloseHandle(f);
}

void Frame() {
    ULONGLONG now = GetTickCount64();
    bool moving = now - g.stageAt < 300;
    if (g.stage == Stage::Installing) {
        ReadLog();
        // the files written so far, where their number is known, else (and never less than) a steady approach
        float t = (now - g.installAt) / 1000.f;
        float byTime = 0.9f * (1 - std::exp(-t / 7.f));
        float byFiles = SIMPL_FILE_COUNT > 0 ? 0.97f * g.filesSeen / static_cast<float>(SIMPL_FILE_COUNT) : 0;
        float target = byFiles > byTime ? byFiles : byTime;
        if (target > 0.97f) target = 0.97f;
        g.shown += (target - g.shown) * 0.12f;
        moving = true;
    } else if (g.stage == Stage::Done && g.shown < 1) {
        g.shown = 1;
    }
    if (!moving) KillTimer(g.hwnd, kFrameTimer);
    InvalidateRect(g.hwnd, nullptr, FALSE);
}

// Simpl, opened as the Start menu opens it.
void OpenSimpl() {
    std::wstring dir = InstalledFolder();
    if (dir.empty()) return;
    std::wstring exe = dir + L"\\Simpl.exe";
    ShellExecuteW(nullptr, L"open", exe.c_str(), nullptr, dir.c_str(), SW_SHOWNORMAL);
}

void Install() {
    if (g.stage == Stage::Installing || g.stage == Stage::Done) return;
    g.wasOpen = SimplOpen();
    g.shown = 0;
    g.filesSeen = 0;
    g.logRead = 0;
    g.installAt = GetTickCount64();
    SetStage(Stage::Installing);
    if (g.worker.joinable()) g.worker.join();
    g.folder = TempFolder();
    g.logPath = g.folder + L"\\Setup.log";
    // silently, as an update does, but with no /LAUNCH: Simpl is opened from here, once it is in place -- or (an update
    // Simpl started) with Simpl's own arguments, its /LAUNCH opening it, its log followed
    std::wstring args = L"/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS /LOG=\"" + g.logPath + L"\"";
    bool opensItself = false;
    if (g.update) {
        args = g.updateArgs;
        std::wstring given = LogFromArgs(args);
        if (given.empty()) args += L" /LOG=\"" + g.logPath + L"\"";
        else g.logPath = given;
        opensItself = HasFlag(args, L"/LAUNCH");
    }
    HWND hwnd = g.hwnd;
    std::wstring folder = g.folder;
    g.worker = std::thread([hwnd, folder, args, opensItself] {
        CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE); // (ShellExecute, to open Simpl)
        DWORD code = 1;
        std::wstring exe = WriteInner(folder);
        if (!exe.empty()) code = RunInner(exe, args, folder);
        if (code == 0 && !opensItself) OpenSimpl();
        PostMessageW(hwnd, WM_INSTALLED, code, 0);
        CoUninitialize();
    });
}

void Track(HWND hwnd) {
    TRACKMOUSEEVENT t = {sizeof t, TME_LEAVE, hwnd, 0};
    TrackMouseEvent(&t);
}

LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    switch (msg) {
    case WM_NCCALCSIZE:
        if (wp) return 0; // (no title bar: the whole window is drawn here; Windows keeps its shadow and round corners)
        break;
    case WM_NCHITTEST: {
        LRESULT hit = DefWindowProcW(hwnd, msg, wp, lp);
        if (hit != HTCLIENT) return hit;
        POINT pt = {static_cast<short>(LOWORD(lp)), static_cast<short>(HIWORD(lp))};
        ScreenToClient(hwnd, &pt);
        float x = pt.x / Scale(), y = pt.y / Scale();
        if (Inside(CloseRect(), x, y) || (ButtonShown() && Inside(ButtonRect(), x, y))) return HTCLIENT;
        return HTCAPTION; // (held anywhere else, the window moves)
    }
    case WM_MOUSEMOVE: {
        float x = static_cast<short>(LOWORD(lp)) / Scale(), y = static_cast<short>(HIWORD(lp)) / Scale();
        bool b = ButtonShown() && Inside(ButtonRect(), x, y), c = Inside(CloseRect(), x, y);
        if (b != g.overButton || c != g.overClose) {
            g.overButton = b;
            g.overClose = c;
            InvalidateRect(hwnd, nullptr, FALSE);
        }
        Track(hwnd);
        return 0;
    }
    case WM_SETCURSOR:
        if (LOWORD(lp) == HTCLIENT) {
            SetCursor(LoadCursorW(nullptr, g.overButton ? IDC_HAND : IDC_ARROW));
            return TRUE;
        }
        break;
    case WM_MOUSELEAVE:
    case WM_NCMOUSEMOVE:
        if (g.overButton || g.overClose) {
            g.overButton = g.overClose = false;
            InvalidateRect(hwnd, nullptr, FALSE);
        }
        return 0;
    case WM_LBUTTONDOWN:
        SetCapture(hwnd);
        g.pressingButton = g.overButton;
        g.pressingClose = g.overClose;
        InvalidateRect(hwnd, nullptr, FALSE);
        return 0;
    case WM_LBUTTONUP: {
        ReleaseCapture();
        bool button = g.pressingButton && g.overButton, close = g.pressingClose && g.overClose;
        g.pressingButton = g.pressingClose = false;
        if (button) Install();
        else if (close) PostMessageW(hwnd, WM_CLOSE, 0, 0);
        InvalidateRect(hwnd, nullptr, FALSE);
        return 0;
    }
    case WM_KEYDOWN:
        if ((wp == VK_RETURN || wp == VK_SPACE) && ButtonShown()) Install();
        else if (wp == VK_ESCAPE) PostMessageW(hwnd, WM_CLOSE, 0, 0);
        return 0;
    case WM_TIMER:
        if (wp == kFrameTimer) Frame();
        else if (wp == kCloseTimer) { KillTimer(hwnd, kCloseTimer); DestroyWindow(hwnd); }
        else if (wp == kTestTimer) { KillTimer(hwnd, kTestTimer); Install(); }
        else if (wp == kOpenedTimer) {
            // (an update's "Simpl is up to date": up until the new Simpl's window is, a moment at least, ten seconds at most
            //  -- one opened minimized or to the notification area has no window to wait for)
            ULONGLONG since = GetTickCount64() - g.doneAt;
            bool open = SimplOpen() && (SimplOnScreen() || since > 4000);
            if ((open && since > 1200) || since > 10000) { KillTimer(hwnd, kOpenedTimer); DestroyWindow(hwnd); }
        }
        return 0;
    case WM_INSTALLED:
        g.exitCode = static_cast<DWORD>(wp);
        if (g.exitCode == 0) {
            g.shown = 1;
            SetStage(Stage::Done);
            g.doneAt = GetTickCount64();
            if (g.update) SetTimer(hwnd, kOpenedTimer, 200, nullptr);
            else SetTimer(hwnd, kCloseTimer, 1400, nullptr); // (long enough to read; Simpl is opening behind it)
        } else {
            SetStage(Stage::Failed);
            if (g.update) SetTimer(hwnd, kCloseTimer, 6000, nullptr); // (Simpl opens as it was: nothing to press)
        }
        return 0;
    case WM_CLOSE:
        if (g.stage == Stage::Installing) return 0; // (the installer is mid-way: it finishes first)
        DestroyWindow(hwnd);
        return 0;
    case WM_SETTINGCHANGE:
        if (lp && lstrcmpiW(reinterpret_cast<LPCWSTR>(lp), L"ImmersiveColorSet") == 0) {
            ApplyLook();
            g.brush.reset();
            g.logo.reset();
            g.rt.reset();
        }
        break;
    case WM_DPICHANGED: {
        g.dpi = HIWORD(wp);
        const RECT* r = reinterpret_cast<const RECT*>(lp);
        SetWindowPos(hwnd, nullptr, r->left, r->top, r->right - r->left, r->bottom - r->top, SWP_NOZORDER | SWP_NOACTIVATE);
        g.brush.reset();
        g.logo.reset();
        g.rt.reset();
        return 0;
    }
    case WM_SIZE:
        if (g.rt) g.rt->Resize(D2D1::SizeU(LOWORD(lp), HIWORD(lp)));
        return 0;
    case WM_ERASEBKGND:
        return 1;
    case WM_PAINT: {
        PAINTSTRUCT ps;
        BeginPaint(hwnd, &ps);
        Paint();
        EndPaint(hwnd, &ps);
        return 0;
    }
    case WM_DESTROY:
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

int RunWindow(HINSTANCE inst, int show, const std::wstring& updateArgs = L"") {
    g.update = !updateArgs.empty();
    g.updateArgs = updateArgs;
    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, __uuidof(ID2D1Factory), nullptr, reinterpret_cast<void**>(g.d2d.put()));
    DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, __uuidof(IDWriteFactory), reinterpret_cast<IUnknown**>(g.dw.put()));
    if (!g.d2d || !g.dw) return 1;
    MakeTextFormats();
    LoadLogo();
    g.wasInstalled = g.update || Installed();
    g.wasOpen = SimplOpen();

    WNDCLASSEXW wc = {sizeof wc};
    wc.lpfnWndProc = WndProc;
    wc.hInstance = inst;
    wc.hIcon = LoadIconW(inst, MAKEINTRESOURCEW(1));
    wc.hIconSm = wc.hIcon;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.lpszClassName = L"SimplSetup";
    RegisterClassExW(&wc);

    // the size and place for the screen it opens on: centred in its work area
    POINT cursor;
    GetCursorPos(&cursor);
    HMONITOR mon = MonitorFromPoint(cursor, MONITOR_DEFAULTTOPRIMARY);
    MONITORINFO mi = {sizeof mi};
    GetMonitorInfoW(mon, &mi);
    UINT dpiX = 96, dpiY = 96;
    using GetDpiForMonitorFn = HRESULT(WINAPI*)(HMONITOR, int, UINT*, UINT*);
    HMODULE shcore = LoadLibraryW(L"shcore.dll");
    if (auto fn = shcore ? reinterpret_cast<GetDpiForMonitorFn>(reinterpret_cast<void*>(GetProcAddress(shcore, "GetDpiForMonitor"))) : nullptr) fn(mon, 0, &dpiX, &dpiY);
    g.dpi = dpiX;
    int w = static_cast<int>(std::lround(kWidth * Scale())), h = static_cast<int>(std::lround(kHeight * Scale()));
    int x = mi.rcWork.left + (mi.rcWork.right - mi.rcWork.left - w) / 2, y = mi.rcWork.top + (mi.rcWork.bottom - mi.rcWork.top - h) / 2;

    // (an update's: over the Simpl that opens at its end, so "Simpl is up to date" is seen; it goes a moment later)
    g.hwnd = CreateWindowExW(g.update ? WS_EX_TOPMOST : 0, wc.lpszClassName, g.update ? kUpdateTitle : kTitle,
                             WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX, x, y, w, h, nullptr, nullptr, inst, nullptr);
    if (!g.hwnd) return 1;
    if (UINT actual = GetDpiForWindow(g.hwnd)) g.dpi = actual;
    ApplyLook();
    // (the frame recalculated now that WM_NCCALCSIZE takes the title bar away)
    SetWindowPos(g.hwnd, nullptr, 0, 0, 0, 0, SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER);
    g.stageAt = GetTickCount64();
    if (g.update) Install(); // (under way from the first frame: nothing to press)
    ShowWindow(g.hwnd, show);
    UpdateWindow(g.hwnd);
    Animate();
    // (CI only: SIMPL_SETUP_TEST=install presses Install a moment after the window is up, as a student would --
    //  .github/workflows/windows-fluent.yml, the installer part)
    wchar_t test[16] = {};
    if (GetEnvironmentVariableW(L"SIMPL_SETUP_TEST", test, 16) && lstrcmpiW(test, L"install") == 0) SetTimer(g.hwnd, kTestTimer, 1500, nullptr);

    MSG m;
    while (GetMessageW(&m, nullptr, 0, 0) > 0) {
        TranslateMessage(&m);
        DispatchMessageW(&m);
    }
    if (g.worker.joinable()) g.worker.join();
    if (!g.folder.empty()) RemoveFolder(g.folder, g.stage == Stage::Failed && !g.update); // (an update's log is Simpl's)
    return g.stage == Stage::Done ? 0 : g.stage == Stage::Failed ? static_cast<int>(g.exitCode) : 0;
}

} // namespace

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE, PWSTR, int show) {
    std::wstring args = ArgumentsAsTyped();
    if (!args.empty()) {
        // (0.3.124) an update Simpl started with its window on screen: this window, as it goes (/SIMPLWINDOW is Simpl's
        // word for it; an earlier Simpl, which does not say it, is looked for on screen instead)
        bool shown = TakeFlag(args, kWindowFlag);
        if (!shown && HasFlag(args, L"/LAUNCH") && HasFlag(args, L"/VERYSILENT")) shown = SimplOnScreen();
        if (shown && !args.empty()) return RunWindow(inst, SW_SHOWNORMAL, args);
        // Simpl's own update, or anyone's command line: the installer inside, as it is, with every argument given
        std::wstring folder = TempFolder();
        std::wstring exe = WriteInner(folder);
        DWORD code = exe.empty() ? 1 : RunInner(exe, args, folder);
        RemoveFolder(folder);
        return static_cast<int>(code);
    }
    return RunWindow(inst, show);
}
