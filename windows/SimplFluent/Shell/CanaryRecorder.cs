using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Simpl.Support;

namespace Simpl.Shell;

/// <summary>
/// (0.3.125) A canary tester's recording, only while Simpl's maker has it on for this copy (Support/CanaryTesting.cs),
/// and only of Simpl itself. Noted: each click (what was clicked, where in which window; in a web page, where only),
/// key shortcuts and keys like Enter, Escape and Tab — never the letters, digits or words typed, and nothing at all in a
/// password box — each window and popup that opens or closes, Simpl coming to the front or going behind, Simpl's own log
/// lines, and how much memory it uses each minute. Pictured: Simpl's window in front, with whatever of Simpl's floats
/// over it (a menu, a popup, a tooltip), a moment after a click, a key, or a window opening or closing — and every 5
/// seconds — each time it is not the same as the last picture. Only Simpl's own windows are ever pictured (PrintWindow,
/// each window on its own), so another app over Simpl is never in a picture; nothing is pictured while another app is
/// in front. Notes go every 10 seconds; each is sealed for the owner as it is handed over (CanaryTesting.Add).
/// </summary>
public static class CanaryRecorder
{
    private static bool on, inited, handlers, capturing;
    private static Dispatcher? ui;
    private static readonly object Gate = new();
    private static List<JsonObject> notes = new();
    private static string session = "";
    private static DispatcherTimer? timer;
    private static int ticks;
    private static DateTime lastShot, lastFlush, lastPerf;
    private static TimeSpan lastCpu;
    private static readonly List<(DateTime At, string Why)> soon = new();
    private static Dictionary<IntPtr, Win> windows = new();
    private static IntPtr front;
    private static byte[]? lastLook;
    private static int lastW, lastH;
    private static RoutedEventArgs? lastMouse, lastKey;
    private static DateTime wpfClickAt;
    private static readonly uint Me = (uint)Environment.ProcessId;

    private sealed record Win(IntPtr H, string Class, string Title, int L, int T, int W, int Ht, bool Min);

    /// <summary>At the app's start, once: recording begins and ends as CanaryTesting says.</summary>
    public static void Init()
    {
        if (inited || Application.Current == null) return;
        inited = true;
        ui = Application.Current.Dispatcher;
        CanaryTesting.Changed += () => ui.BeginInvoke(Sync);
        Application.Current.Exit += (_, _) =>
        {
            if (on) { Note("quit"); Flush(); }
            CanaryTesting.Quit();
        };
        Sync();
    }

    private static void Sync()
    {
        var want = CanaryTesting.Joined && CanaryTesting.Recording;
        if (want && !on) Begin();
        else if (!want && on) End();
    }

    private static void Begin()
    {
        on = true;
        session = Convert.ToHexString(RandomNumberGenerator.GetBytes(6)).ToLowerInvariant();
        if (!handlers)
        {
            // (class handlers cannot be taken off: each asks whether recording is on)
            handlers = true;
            EventManager.RegisterClassHandler(typeof(UIElement), UIElement.PreviewMouseDownEvent, new MouseButtonEventHandler(OnMouse), true);
            EventManager.RegisterClassHandler(typeof(UIElement), UIElement.PreviewKeyDownEvent, new KeyEventHandler(OnKey), true);
        }
        Log.Wrote += OnLog;
        Hook.Start();
        lastShot = lastFlush = lastPerf = DateTime.UtcNow;
        lastCpu = CpuTime();
        windows = OursNow(out _);
        timer = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromMilliseconds(250) };
        timer.Tick += (_, _) => Tick();
        timer.Start();
        Note("start", o =>
        {
            o["version"] = Updates.Version;
            o["os"] = Environment.OSVersion.Version.ToString();
            o["culture"] = CultureInfo.CurrentUICulture.Name;
            o["screen"] = $"{SystemParameters.PrimaryScreenWidth:0}×{SystemParameters.PrimaryScreenHeight:0}";
            if (Application.Current.MainWindow is { } mw) o["scale"] = VisualTreeHelper.GetDpi(mw).DpiScaleX;
            o["dark"] = Appearance.Dark;
            o["developer"] = DevMode.On;
            o["windows"] = windows.Count;
        });
        Soon("start", 300);
        Log.Write("canary: recording this copy for Simpl's maker");
    }

    private static void End()
    {
        Note("stop");
        Flush();
        on = false;
        timer?.Stop();
        timer = null;
        Hook.Stop();
        Log.Wrote -= OnLog;
        lock (Gate) { soon.Clear(); lastLook = null; }
        windows.Clear();
        front = IntPtr.Zero;
    }

    // ---- notes ------------------------------------------------------------------------------------------------------------

    private static long Ms(DateTime utc) => new DateTimeOffset(utc).ToUnixTimeMilliseconds();

    private static void Note(string kind, Action<JsonObject>? fill = null)
    {
        if (!on) return;
        var o = new JsonObject { ["t"] = Ms(DateTime.UtcNow), ["k"] = kind };
        try { fill?.Invoke(o); } catch (Exception e) { o["error"] = e.Message; }
        lock (Gate) notes.Add(o);
    }

    /// <summary>What was noted, handed over to be sealed and sent (gzipped JSON).</summary>
    private static void Flush()
    {
        List<JsonObject> taken;
        lock (Gate)
        {
            if (notes.Count == 0) return;
            taken = notes;
            notes = new();
        }
        lastFlush = DateTime.UtcNow;
        var first = DateTimeOffset.FromUnixTimeMilliseconds(taken[0]["t"]!.GetValue<long>()).UtcDateTime;
        var doc = new JsonObject { ["v"] = 1, ["session"] = session, ["version"] = Updates.Version, ["events"] = new JsonArray(taken.ToArray<JsonNode?>()) };
        var bytes = Encoding.UTF8.GetBytes(doc.ToJsonString());
        Task.Run(() => CanaryTesting.Add(1, CanarySeal.Gzip(bytes), first));
    }

    private static void OnLog(string line)
    {
        if (line.StartsWith("canary: recording this copy", StringComparison.Ordinal)) return;
        Note("log", o => o["text"] = line.Length > 600 ? line[..600] + "…" : line);
    }

    private static void Soon(string why, int ms)
    {
        lock (Gate)
        {
            if (soon.Count > 20) soon.RemoveAt(0);
            soon.Add((DateTime.UtcNow.AddMilliseconds(ms), why));
        }
    }

    private static void Tick()
    {
        if (!on) return;
        ticks++;
        var now = DateTime.UtcNow;
        if (ticks % 2 == 0) Watch();
        string? why = null;
        lock (Gate)
        {
            var due = soon.Where(s => s.At <= now).OrderBy(s => s.At).ToList();
            if (due.Count > 0 && !capturing && now - lastShot > TimeSpan.FromMilliseconds(700))
            {
                why = due[0].Why;
                soon.RemoveAll(s => s.At <= now);
            }
        }
        if (why == null && !capturing && now - lastShot > TimeSpan.FromSeconds(5)) why = "still";
        if (why != null) Capture(why);
        int count;
        lock (Gate) count = notes.Count;
        if (count > 0 && (now - lastFlush > TimeSpan.FromSeconds(10) || count >= 400)) Flush();
        if (now - lastPerf > TimeSpan.FromMinutes(1)) Perf();
    }

    private static TimeSpan CpuTime()
    {
        try { using var p = Process.GetCurrentProcess(); return p.TotalProcessorTime; } catch { return TimeSpan.Zero; }
    }

    private static void Perf()
    {
        var now = DateTime.UtcNow;
        var cpu = CpuTime();
        var share = (cpu - lastCpu).TotalMilliseconds / Math.Max(1, (now - lastPerf).TotalMilliseconds) / Environment.ProcessorCount * 100;
        lastPerf = now;
        lastCpu = cpu;
        Note("perf", o =>
        {
            using var p = Process.GetCurrentProcess();
            o["memoryMB"] = p.WorkingSet64 / 1048576;
            o["privateMB"] = p.PrivateMemorySize64 / 1048576;
            o["managedMB"] = GC.GetTotalMemory(false) / 1048576;
            o["handles"] = p.HandleCount;
            o["threads"] = p.Threads.Count;
            o["cpu"] = Math.Round(share, 1);
        });
    }

    // ---- clicks and keys --------------------------------------------------------------------------------------------------

    private static void OnMouse(object sender, MouseButtonEventArgs e)
    {
        if (!on || ReferenceEquals(e, lastMouse)) return;
        lastMouse = e;
        wpfClickAt = DateTime.UtcNow;
        var source = sender is Visual v ? PresentationSource.FromVisual(v) as HwndSource : null;
        Note("click", o =>
        {
            o["button"] = e.ChangedButton.ToString().ToLowerInvariant();
            if (e.ClickCount > 1) o["count"] = e.ClickCount;
            o["w"] = NameOf(source);
            if (source?.RootVisual is Visual root && GetWindowRect(Root(source.Handle), out var r))
            {
                var at = root.PointToScreen(e.GetPosition(root as IInputElement));
                o["x"] = (int)Math.Round(at.X) - r.L;
                o["y"] = (int)Math.Round(at.Y) - r.T;
            }
            o["on"] = Describe(e.OriginalSource as DependencyObject);
        });
        Soon("click", 600);
        Soon("click", 2000);
    }

    /// <summary>A click the mouse hook saw in one of Simpl's windows that WPF did not (a web page, a native popup).</summary>
    private static void OnRawClick(IntPtr target, int x, int y, string button, DateTime when)
    {
        if (!on) return;
        if (wpfClickAt >= when.AddMilliseconds(-100) && wpfClickAt <= when.AddMilliseconds(800)) return;
        var root = Root(target);
        GetWindowRect(root, out var r);
        var cls = ClassOf(target);
        Note("click", o =>
        {
            o["t"] = Ms(when);
            o["button"] = button;
            o["w"] = TitleOf(root);
            o["x"] = x - r.L;
            o["y"] = y - r.T;
            o["on"] = cls.StartsWith("Chrome_", StringComparison.Ordinal) ? "a web page" : cls;
        });
        Soon("click", 600);
        Soon("click", 2000);
    }

    private static void OnKey(object sender, KeyEventArgs e)
    {
        if (!on || ReferenceEquals(e, lastKey)) return;
        lastKey = e;
        if (e.IsRepeat) return;
        var key = e.Key == Key.System ? e.SystemKey : e.Key == Key.ImeProcessed ? e.ImeProcessedKey : e.Key;
        if (key is Key.LeftCtrl or Key.RightCtrl or Key.LeftAlt or Key.RightAlt or Key.LeftShift or Key.RightShift or Key.LWin or Key.RWin
            or Key.CapsLock or Key.NumLock or Key.Scroll or Key.None or Key.DeadCharProcessed) return;
        // (nothing at all from a password box)
        if (e.OriginalSource is PasswordBox || Keyboard.FocusedElement is PasswordBox) return;
        var mods = Keyboard.Modifiers;
        var typing = e.OriginalSource is TextBoxBase || Keyboard.FocusedElement is TextBoxBase;
        var chord = (mods & (ModifierKeys.Control | ModifierKeys.Alt | ModifierKeys.Windows)) != 0;
        // (Ctrl+Alt in a text box is AltGr on many keyboards: a letter typed)
        if (typing && (mods & (ModifierKeys.Control | ModifierKeys.Alt)) == (ModifierKeys.Control | ModifierKeys.Alt)) return;
        var always = key is Key.Enter or Key.Escape or Key.Tab or Key.Apps || key is >= Key.F1 and <= Key.F24;
        var moving = key is Key.Up or Key.Down or Key.Left or Key.Right or Key.PageUp or Key.PageDown or Key.Home or Key.End or Key.Delete or Key.Back;
        // what is typed is never noted: only shortcuts, and keys that move or act (in a text box, the ones that act)
        if (!chord && !always && !(moving && !typing)) return;
        var source = sender is Visual v ? PresentationSource.FromVisual(v) as HwndSource : null;
        Note("key", o =>
        {
            o["key"] = (mods == ModifierKeys.None ? "" : mods.ToString().Replace(", ", "+") + "+") + key;
            o["w"] = NameOf(source);
            o["on"] = Describe(e.OriginalSource as DependencyObject);
        });
        if (chord || always) Soon("key", 600);
    }

    private static string NameOf(HwndSource? s) => s?.RootVisual switch
    {
        Window w => string.IsNullOrWhiteSpace(w.Title) ? w.GetType().Name : w.Title,
        null => "?",
        var x => "a popup (" + x.GetType().Name + ")",
    };

    private static DependencyObject? Up(DependencyObject d)
    {
        if (d is Visual or System.Windows.Media.Media3D.Visual3D) return VisualTreeHelper.GetParent(d) ?? LogicalTreeHelper.GetParent(d);
        return LogicalTreeHelper.GetParent(d);
    }

    private static string Clip(string s)
    {
        s = string.Join(' ', s.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));
        return s.Length > 80 ? s[..80] + "…" : s;
    }

    /// <summary>The words a control shows: its own text, or the first text inside it.</summary>
    private static string? Words(object? content)
    {
        switch (content)
        {
            case string s when s.Trim().Length > 0: return Clip(s);
            case TextBlock t when t.Text.Trim().Length > 0: return Clip(t.Text);
            case DependencyObject d:
                var queue = new Queue<DependencyObject>();
                queue.Enqueue(d);
                for (var n = 0; queue.Count > 0 && n < 60; n++)
                {
                    var x = queue.Dequeue();
                    if (x is TextBlock tb && tb.Text.Trim().Length > 0) return Clip(tb.Text);
                    if (x is not Visual) continue;
                    for (var i = 0; i < VisualTreeHelper.GetChildrenCount(x); i++) queue.Enqueue(VisualTreeHelper.GetChild(x, i));
                }
                return null;
            default: return null;
        }
    }

    /// <summary>What a click or a key landed on, as words: "button “Grades”", "list item “Calculus I”", "a text box".</summary>
    private static string Describe(DependencyObject? d)
    {
        string? text = null;
        for (var i = 0; d != null && i < 30; i++, d = Up(d))
        {
            if (d is PasswordBox) return "a password box";
            var named = d is UIElement or ContentElement ? AutomationProperties.GetName(d) : null;
            if (string.IsNullOrWhiteSpace(named)) named = null;
            string Say(string kind, string? words) => (words ?? named) is { } w ? $"{kind} “{Clip(w)}”" : kind;
            switch (d)
            {
                case TextBoxBase: return named != null ? $"a text box “{Clip(named)}”" : "a text box";
                case Hyperlink h: return Say("link", new TextRange(h.ContentStart, h.ContentEnd).Text);
                case CheckBox c: return Say(c.IsChecked == true ? "check box (was ticked)" : "check box", Words(c.Content));
                case RadioButton rb: return Say("choice", Words(rb.Content));
                case ToggleButton t: return Say(t.IsChecked == true ? "toggle (was on)" : "toggle", Words(t.Content) ?? t.ToolTip as string);
                case MenuItem m: return Say("menu item", Words(m.Header));
                case TabItem tab: return Say("tab", Words(tab.Header));
                case ComboBoxItem ci: return Say("option", Words(ci.Content));
                case ComboBox cb: return Say("drop-down", Words(cb.SelectedItem) ?? cb.Text);
                case TreeViewItem tv: return Say("tree item", Words(tv.Header));
                case ListBoxItem li: return Say("list item", Words(li.Content) ?? Words(li));
                case ButtonBase b: return Say("button", Words(b.Content) ?? b.ToolTip as string);
                case Slider: return Say("slider", null);
                case ScrollBar: return "a scroll bar";
                case Thumb: text ??= "a handle"; break;
                case Microsoft.Web.WebView2.Wpf.WebView2: return "a web page";
            }
            if (named != null && d is Control) return Say(d.GetType().Name, null);
            if (text == null && d is TextBlock tb && tb.Text.Trim().Length > 0) text = $"“{Clip(tb.Text)}”";
        }
        return text ?? "";
    }

    // ---- windows and popups ----------------------------------------------------------------------------------------------

    private static void Watch()
    {
        var now = OursNow(out var order);
        foreach (var w in now.Values)
        {
            if (!windows.TryGetValue(w.H, out var was)) { Note("open", o => Fill(o, w)); Soon("open", 350); }
            else if (was.Min != w.Min) { Note(w.Min ? "minimize" : "restore", o => Fill(o, w)); if (!w.Min) Soon("restore", 350); }
            else if (was.Title != w.Title) Note("title", o => Fill(o, w));
            else if (was.W != w.W || was.Ht != w.Ht) { Note("resize", o => Fill(o, w)); Soon("resize", 800); }
        }
        foreach (var w in windows.Values)
            if (!now.ContainsKey(w.H)) { Note("close", o => Fill(o, w)); Soon("close", 350); }
        windows = now;
        var fg = Root(GetForegroundWindow());
        var f = now.ContainsKey(fg) ? fg : IntPtr.Zero;
        if (f != front)
        {
            front = f;
            if (f == IntPtr.Zero) Note("away");
            else { Note("front", o => o["w"] = TitleOf(f)); Soon("front", 300); }
        }
    }

    private static void Fill(JsonObject o, Win w)
    {
        o["w"] = w.Title;
        o["class"] = w.Class;
        o["size"] = $"{w.W}×{w.Ht}";
        o["at"] = $"{w.L},{w.T}";
    }

    /// <summary>Simpl's top-level windows on screen (its own, and the ones its web pages open for it), top first.</summary>
    private static Dictionary<IntPtr, Win> OursNow(out List<IntPtr> order)
    {
        var found = new Dictionary<IntPtr, Win>();
        var z = new List<IntPtr>();
        EnumWindows((h, _) =>
        {
            if (!IsWindowVisible(h) || !IsOurs(h)) return true;
            if (DwmGetWindowAttribute(h, 14, out int cloaked, 4) == 0 && cloaked != 0) return true;
            if (!GetWindowRect(h, out var r) || r.R - r.L < 2 || r.B - r.T < 2) return true;
            z.Add(h);
            found[h] = new Win(h, ClassOf(h), TitleOf(h), r.L, r.T, r.R - r.L, r.B - r.T, IsIconic(h));
            return true;
        }, IntPtr.Zero);
        order = z;
        return found;
    }

    internal static bool IsOurs(IntPtr h)
    {
        if (h == IntPtr.Zero) return false;
        GetWindowThreadProcessId(h, out var pid);
        if (pid == Me) return true;
        var owner = GetAncestor(h, 3); // GA_ROOTOWNER: a web page's popup is owned by Simpl's window
        if (owner == IntPtr.Zero || owner == h) return false;
        GetWindowThreadProcessId(owner, out pid);
        return pid == Me;
    }

    private static IntPtr Root(IntPtr h) => h == IntPtr.Zero ? h : GetAncestor(h, 2) is var r && r != IntPtr.Zero ? r : h; // GA_ROOT

    private static string TitleOf(IntPtr h)
    {
        var sb = new StringBuilder(256);
        GetWindowText(h, sb, sb.Capacity);
        return sb.ToString();
    }

    private static string ClassOf(IntPtr h)
    {
        var sb = new StringBuilder(128);
        GetClassName(h, sb, sb.Capacity);
        return sb.ToString();
    }

    // ---- pictures ------------------------------------------------------------------------------------------------------------

    /// <summary>Simpl's window in front, with what of Simpl's floats over it, pictured; sent if not the same as the last.</summary>
    private static void Capture(string why)
    {
        lastShot = DateTime.UtcNow;
        var root = Root(GetForegroundWindow());
        var all = OursNow(out var order);
        if (!all.TryGetValue(root, out var main) || main.Min || main.W < 40 || main.Ht < 40) return; // (another app in front: nothing)
        RenderTargetBitmap shot;
        try
        {
            var dv = new DrawingVisual();
            using (var dc = dv.RenderOpen())
            {
                if (Print(root, main.W, main.Ht) is not { } image) return;
                dc.DrawImage(image, new Rect(0, 0, main.W, main.Ht));
                var above = order.TakeWhile(h => h != root).Reverse();
                foreach (var h in above)
                {
                    var w = all[h];
                    if (w.Min || w.L >= main.L + main.W || w.T >= main.T + main.Ht || w.L + w.W <= main.L || w.T + w.Ht <= main.T) continue;
                    var over = HwndSource.FromHwnd(h) is { RootVisual: { } rv, CompositionTarget: { } ct } src && rv is not Window
                        ? Render(rv, w.W, w.Ht, ct.TransformToDevice)
                        : Print(h, w.W, w.Ht);
                    if (over != null) dc.DrawImage(over, new Rect(w.L - main.L, w.T - main.T, w.W, w.Ht));
                }
            }
            shot = new RenderTargetBitmap(main.W, main.Ht, 96, 96, PixelFormats.Pbgra32);
            shot.Render(dv);
            shot.Freeze();
        }
        catch (Exception e)
        {
            Note("shot-failed", o => o["error"] = e.Message);
            return;
        }
        capturing = true;
        var when = DateTime.UtcNow;
        var title = main.Title;
        Task.Run(() => Finish(shot, why, title, when)).ContinueWith(_ => ui?.BeginInvoke(() => capturing = false));
    }

    private static void Finish(BitmapSource image, string why, string title, DateTime when)
    {
        var look = Look(image);
        lock (Gate)
        {
            if (lastLook != null && lastW == image.PixelWidth && lastH == image.PixelHeight && Same(lastLook, look)) return;
            lastLook = look;
            lastW = image.PixelWidth;
            lastH = image.PixelHeight;
        }
        var jpeg = Jpeg(image, 1600, 72);
        if (jpeg.Length > 1_700_000) jpeg = Jpeg(image, 1280, 50);
        var id = CanaryTesting.Add(2, jpeg, when);
        if (id == null) return;
        Note("screen", o =>
        {
            o["t"] = Ms(when);
            o["shot"] = id;
            o["why"] = why;
            o["w"] = title;
            o["size"] = $"{image.PixelWidth}×{image.PixelHeight}";
            o["bytes"] = jpeg.Length;
        });
    }

    /// <summary>A picture at 64 by 36, grey: enough to tell whether anything changed.</summary>
    private static byte[] Look(BitmapSource image)
    {
        var small = new TransformedBitmap(image, new ScaleTransform(64.0 / image.PixelWidth, 36.0 / image.PixelHeight));
        var grey = new FormatConvertedBitmap(small, PixelFormats.Gray8, null, 0);
        var px = new byte[grey.PixelWidth * grey.PixelHeight];
        grey.CopyPixels(px, grey.PixelWidth, 0);
        return px;
    }

    private static bool Same(byte[] a, byte[] b)
    {
        if (a.Length != b.Length) return false;
        var moved = 0;
        for (var i = 0; i < a.Length; i++) if (Math.Abs(a[i] - b[i]) > 10 && ++moved >= 2) return false;
        return true;
    }

    private static byte[] Jpeg(BitmapSource image, int widest, int quality)
    {
        BitmapSource b = image;
        if (image.PixelWidth > widest)
        {
            var s = (double)widest / image.PixelWidth;
            b = new TransformedBitmap(image, new ScaleTransform(s, s));
        }
        var enc = new JpegBitmapEncoder { QualityLevel = quality };
        enc.Frames.Add(BitmapFrame.Create(new FormatConvertedBitmap(b, PixelFormats.Bgr24, null, 0)));
        using var ms = new MemoryStream();
        enc.Save(ms);
        return ms.ToArray();
    }

    /// <summary>A WPF popup (a menu, a flyout, a tooltip) drawn as WPF draws it, its see-through edges kept.</summary>
    private static BitmapSource? Render(Visual v, int w, int h, Matrix toDevice)
    {
        try
        {
            var rtb = new RenderTargetBitmap(w, h, 96 * toDevice.M11, 96 * toDevice.M22, PixelFormats.Pbgra32);
            rtb.Render(v);
            return rtb;
        }
        catch { return null; }
    }

    /// <summary>A window's own pixels, as Windows composes them (PW_RENDERFULLCONTENT: its web views too) — never what
    /// lies over it on the screen.</summary>
    private static BitmapSource? Print(IntPtr hwnd, int width, int height)
    {
        var wdc = GetWindowDC(hwnd);
        if (wdc == IntPtr.Zero) return null;
        var mdc = CreateCompatibleDC(wdc);
        var bmp = CreateCompatibleBitmap(wdc, width, height);
        var old = SelectObject(mdc, bmp);
        try
        {
            if (!PrintWindow(hwnd, mdc, 2)) return null;
            SelectObject(mdc, old);
            var src = Imaging.CreateBitmapSourceFromHBitmap(bmp, IntPtr.Zero, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions());
            src.Freeze();
            return src;
        }
        finally
        {
            DeleteObject(bmp);
            DeleteDC(mdc);
            ReleaseDC(hwnd, wdc);
        }
    }

    // ---- the mouse hook: clicks in Simpl's web pages and other windows WPF does not see --------------------------------------

    /// <summary>A low-level mouse hook on a thread of its own (a busy window never slows the mouse), only while
    /// recording. It looks only at where a button went down, and passes on only a click in one of Simpl's windows.</summary>
    private static class Hook
    {
        private delegate IntPtr Proc(int code, IntPtr w, IntPtr l);
        private static Proc? proc;
        private static uint thread;
        private static IntPtr handle;

        public static void Start()
        {
            if (thread != 0) return;
            using var ready = new ManualResetEventSlim();
            var t = new Thread(() => Run(ready)) { IsBackground = true, Name = "Simpl canary clicks" };
            t.Start();
            ready.Wait(1000);
        }

        public static void Stop()
        {
            var id = thread;
            thread = 0;
            if (id != 0) PostThreadMessage(id, 0x0012, IntPtr.Zero, IntPtr.Zero); // WM_QUIT
        }

        private static void Run(ManualResetEventSlim ready)
        {
            thread = GetCurrentThreadId();
            proc = Callback;
            handle = SetWindowsHookEx(14, proc, GetModuleHandle(null), 0); // WH_MOUSE_LL
            var error = Marshal.GetLastWin32Error();
            try { ready.Set(); } catch (ObjectDisposedException) { }
            if (handle == IntPtr.Zero)
            {
                thread = 0;
                Log.Write($"canary: clicks in web pages are not noted (no mouse hook: {error})");
                return;
            }
            while (GetMessage(out _, IntPtr.Zero, 0, 0) > 0) { }
            UnhookWindowsHookEx(handle);
            handle = IntPtr.Zero;
        }

        private static IntPtr Callback(int code, IntPtr w, IntPtr l)
        {
            var m = (int)w;
            if (code >= 0 && m is 0x0201 or 0x0204 or 0x0207) // a button down: left, right, middle
            {
                var s = Marshal.PtrToStructure<MouseLL>(l);
                var target = WindowFromPoint(s.Pt);
                if (IsOurs(target))
                {
                    var when = DateTime.UtcNow;
                    var button = m == 0x0201 ? "left" : m == 0x0204 ? "right" : "middle";
                    ui?.BeginInvoke(DispatcherPriority.Background, () => OnRawClick(target, s.Pt.X, s.Pt.Y, button, when));
                }
            }
            return CallNextHookEx(handle, code, w, l);
        }

        [StructLayout(LayoutKind.Sequential)] private struct MouseLL { public Point32 Pt; public uint Data, Flags, Time; public IntPtr Extra; }
        [StructLayout(LayoutKind.Sequential)] private struct Msg { public IntPtr Hwnd; public uint Message; public IntPtr W, L; public uint Time; public Point32 Pt; }
        [DllImport("user32.dll", SetLastError = true)] private static extern IntPtr SetWindowsHookEx(int id, Proc proc, IntPtr module, uint thread);
        [DllImport("user32.dll")] private static extern bool UnhookWindowsHookEx(IntPtr hook);
        [DllImport("user32.dll")] private static extern IntPtr CallNextHookEx(IntPtr hook, int code, IntPtr w, IntPtr l);
        [DllImport("user32.dll")] private static extern int GetMessage(out Msg m, IntPtr hwnd, uint min, uint max);
        [DllImport("user32.dll")] private static extern bool PostThreadMessage(uint thread, uint msg, IntPtr w, IntPtr l);
        [DllImport("kernel32.dll")] private static extern uint GetCurrentThreadId();
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr GetModuleHandle(string? name);
    }

    [StructLayout(LayoutKind.Sequential)] private struct Point32 { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] private struct Rect32 { public int L, T, R, B; }
    private delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc proc, IntPtr l);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] private static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr h, out Rect32 r);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] private static extern IntPtr GetAncestor(IntPtr h, uint flags);
    [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] private static extern IntPtr WindowFromPoint(Point32 p);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("dwmapi.dll")] private static extern int DwmGetWindowAttribute(IntPtr h, int attribute, out int value, int size);
    [DllImport("user32.dll")] private static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
    [DllImport("user32.dll")] private static extern IntPtr GetWindowDC(IntPtr h);
    [DllImport("user32.dll")] private static extern int ReleaseDC(IntPtr h, IntPtr hdc);
    [DllImport("gdi32.dll")] private static extern IntPtr CreateCompatibleDC(IntPtr hdc);
    [DllImport("gdi32.dll")] private static extern IntPtr CreateCompatibleBitmap(IntPtr hdc, int w, int h);
    [DllImport("gdi32.dll")] private static extern IntPtr SelectObject(IntPtr hdc, IntPtr obj);
    [DllImport("gdi32.dll")] private static extern bool DeleteObject(IntPtr obj);
    [DllImport("gdi32.dll")] private static extern bool DeleteDC(IntPtr hdc);
}
