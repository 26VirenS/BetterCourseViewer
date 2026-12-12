using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using Simpl.Engine;
using Simpl.Kit;
using Simpl.Support;
using Wpf.Ui.Controls;
using TextBlock = System.Windows.Controls.TextBlock;

namespace Simpl.Shell;

/// <summary>
/// The main window's side of updates (Support/Updates.cs): what it has open that an update must not cut off — a dialog
/// over it (Hand In, the setup, a message, a task, a tool opened whole), the sign-in, the tour, a window of a page of the
/// school's or a tool's, a dialog in Settings, a menu or a flyout, the quick look, a file on its way; where it is, kept
/// as Simpl quits for an update; how it opens again after one — in front, minimized, or in the notification area, as it
/// was left; and the notice at the top of the window (the Mac's CriticalUpdateNotice, for every update here): an update
/// waiting for something to close, for a few seconds (a Critical Update's stays), and one going in.
/// </summary>
public static class UpdateWatch
{
    private static Border? pill;
    private static TextBlock? words;
    private static ContentControl? mark;
    private static string? briefShown;
    private static int turn;

    /// <summary>The window's part, as it is made: before it shows (how it opens after an update), once it has (the checks
    /// begin), and the notice over everything in it.</summary>
    public static void Attach(MainWindow main, Grid root, Func<Engine.Engine?> engine, Func<bool> touring)
    {
        Reopen(main);
        Updates.Watch = () => Holding(main, engine(), touring());
        Updates.Away = () => !main.IsVisible;
        Updates.WindowShown = () => main.IsVisible && main.WindowState != WindowState.Minimized;
        Updates.Where = () => Where(main, engine());
        // (0.3.103: a quiz on a page of the school's — a window of its own, or the window's own page — as Simpl's own quiz)
        Updates.QuizPage = () => Simpl.Screens.WebScreen.ShowsQuiz()
            || Application.Current.Windows.OfType<WebWindow>().Any(w => w.IsVisible && Updates.IsQuizPage(w.Showing))
            || WebPage.TabShowsQuiz(); // (0.3.122: or in a tab, in front or behind)
        Updates.PromptChanged += () => main.Dispatcher.BeginInvoke(() => Prompt(main));

        words = K.Text("", Ty.Body);
        words.TextTrimming = TextTrimming.CharacterEllipsis;
        mark = new ContentControl { Focusable = false, VerticalAlignment = VerticalAlignment.Center };
        pill = new Border
        {
            Child = K.Columns("auto, *", mark.Col(0), words.Margin(10, 0, 0, 0).Col(1)),
            Padding = new Thickness(12, 6, 16, 7), CornerRadius = new CornerRadius(16), BorderThickness = new Thickness(1),
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Top,
            Effect = K.Shadow(16, 4, 0.18), IsHitTestVisible = false, Visibility = Visibility.Collapsed,
        };
        pill.Bg(B.Flyout).Stroke(B.FlyoutStroke);
        // (over everything in the window, the sheets' smoke too: it says what an open quiz is holding up)
        Grid.SetRowSpan(pill, 2);
        Panel.SetZIndex(pill, 1001);
        root.Children.Add(pill);
        main.SizeChanged += (_, _) => Fit(main);
        Fit(main);

        Updates.Changed += () => main.Dispatcher.BeginInvoke(() => Say());
        var began = false;
        main.Loaded += (_, _) =>
        {
            if (began) return;
            began = true;
            // (0.3.125: canary testing first — the one move back to beta comes before the first look for updates)
            CanaryTesting.Start();
            Updates.Start();
            CanaryRecorder.Init();
            Test(main);
        };
    }

    // ---- opening again after an update ----

    /// <summary>
    /// Opened again by an update: (0.3.100) as the window was left, never pushed in front of what the student is in.
    /// In front, it comes back in front. Behind other windows or minimized, it comes back minimized, without taking the
    /// front. In the notification area — which no update goes in from now, but the installer's own reopening after a
    /// failed install can still come here — shown a moment minimized so it starts as ever, then put away. (0.3.79 to
    /// 0.3.99 raised it over everything however it was left, and an update that went in from the notification area
    /// opened Simpl by itself on top of whatever the student was doing.) What's New waits until the window is in view.
    /// </summary>
    private static void Reopen(MainWindow main)
    {
        if (Updates.Resumed is not { } r) return;
        if (r.Window is "behind" or "hidden")
        {
            main.ShowActivated = false;
            main.WindowState = WindowState.Minimized;
            void Quiet(object sender, RoutedEventArgs e)
            {
                main.Loaded -= Quiet;
                main.ShowActivated = true;
                if (r.Window == "hidden") main.Hide();
                Log.Write(r.Window == "hidden" ? "update: opened again in the notification area, as it was left" : "update: opened again minimized, as it was left behind");
            }
            main.Loaded += Quiet;
            return;
        }
        void Front(object? sender, EventArgs e)
        {
            main.ContentRendered -= Front;
            main.Activate();
            Log.Write("update: opened again in front, as it was left");
        }
        main.ContentRendered += Front;
    }

    /// <summary>Where the window is: its place and what is opened on it, and how it stands.</summary>
    private static Updates.Resume Where(MainWindow main, Engine.Engine? e)
    {
        var r = new Updates.Resume();
        if (e is { Phase: Phase.Native })
        {
            r.Place = e.Nav.Current.Place.Name;
            r.Path = Updates.Kept(e.Nav.Current.Path);
        }
        var inUse = Application.Current?.Windows.OfType<Window>().Any(w => w.IsActive) == true;
        r.Window = !main.IsVisible ? "hidden" : main.WindowState == WindowState.Minimized || !inUse ? "behind" : "front";
        return r;
    }

    // ---- what holds an update back ----

    /// <summary>What the window has open that an update waits for (Updates.HeldBy asks; the quiz, Alta and a
    /// page of the school's in the window hold by themselves).</summary>
    private static Updates.Holding? Holding(MainWindow main, Engine.Engine? e, bool touring)
    {
        // (Simpl opening, a moment; the sign-in while it is on screen — finding the school, the card, "Logging you in",
        // the school's own page — not one left waiting in the notification area)
        if (e is { Phase: Phase.Starting }) return new Updates.Holding(Updates.Opening, null);
        if (main.IsVisible && main.WindowState != WindowState.Minimized && (e == null || e.Login.Covers || e.Phase == Phase.Web))
            return new Updates.Holding("the sign-in", "when you’ve signed in");
        if (touring) return new Updates.Holding("the tour", "when the tour is over");
        if (Simpl.Screens.HandInSheet.Open) return new Updates.Holding("Hand in", "when you close Hand in");
        if (main.Sheets.Current is { HoldsUpdates: true }) return new Updates.Holding("a dialog", "when you close the dialog");
        // (0.3.123: a popup in a tab — feedback, a rubric — as it held floating; a tool's, used beside the page, not)
        if (Tabs.SheetTab.Open.FirstOrDefault(t => t.Sheet.HoldsUpdates && !t.Sheet.Beside) is { } tab)
            return new Updates.Holding($"a tab: {tab.Title}", $"when you close {tab.Title}");
        foreach (var w in Application.Current.Windows.OfType<Window>())
        {
            if (w == main || !w.IsVisible) continue;
            if (w is SettingsWindow settings)
            {
                if (settings.Sheets.IsOpen) return new Updates.Holding("a dialog in Settings", "when you close the dialog in Settings");
                continue;
            }
            // (a popup floating over the window — Hand In, a tool, New message — by its name; What's New holds nothing)
            if (w is FloatPopup popup)
            {
                if (!popup.HoldsUpdates) continue;
                return new Updates.Holding($"a popup: {w.Title}", $"when you close {(w.Title == "Simpl" ? "the popup" : w.Title)}");
            }
            // (a page of the school's or a tool's in a window of its own, Alta's graph: by its title)
            var title = string.IsNullOrWhiteSpace(w.Title) || w.Title == "Simpl" ? "the page’s window" : $"“{w.Title}”";
            return new Updates.Holding($"a window: {w.Title}", $"when you close {title}");
        }
        if (Simpl.Screens.WorkPreview.IsOpen) return new Updates.Holding("the quick look", null);
        if (FilePreview.Shared.Status != null) return new Updates.Holding("a file on its way", null);
        if (MenuOpen()) return new Updates.Holding("a menu", null);
        return null;
    }

    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr hwnd);

    /// <summary>A menu, a flyout, a drop-down or the search's suggestions open (each a window of its own, drawn by WPF;
    /// a tooltip is not one): an update waits for it, and so does the live check (Shell/LiveCheck.cs).</summary>
    internal static bool MenuOpen()
    {
        foreach (var s in PresentationSource.CurrentSources.OfType<HwndSource>())
        {
            if (s.IsDisposed || s.RootVisual is Window or null || !IsWindowVisible(s.Handle)) continue;
            if (Tip(s.RootVisual)) continue;
            return true;
        }
        return false;
    }

    private static bool Tip(DependencyObject d, int depth = 0)
    {
        if (d is System.Windows.Controls.ToolTip) return true;
        if (depth > 4) return false;
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(d) && i < 4; i++) if (Tip(VisualTreeHelper.GetChild(d, i), depth + 1)) return true;
        return false;
    }

    // ---- the notice ----

    /// <summary>The notice at the top of the window: in the title bar's band where it has room, under it where it has not.</summary>
    private static void Fit(MainWindow main)
    {
        if (pill == null) return;
        var room = main.ActualWidth > 0 ? main.ActualWidth : main.Width;
        if (double.IsNaN(room) || room <= 0) room = 1024;
        var inBand = room - 580 >= 360;
        pill.Margin = new Thickness(0, inBand ? 7 : MainWindow.TitleBarHeight + 8, 0, 0);
        pill.MaxWidth = inBand ? room - 580 : Math.Max(200, room - 48);
    }

    /// <summary>
    /// What the notice says now: an update going in (until Simpl quits); one downloaded and waiting for something to
    /// close — a few seconds, once for each thing it waits for, or for as long as it waits when it is a Critical Update;
    /// a Critical Update that could not go in yet, a few seconds. Else nothing.
    /// </summary>
    private static void Say()
    {
        if (pill == null || words == null || mark == null) return;
        // (0.3.83: an update played through from the developer tools says what a real one would, to this version)
        var rehearsal = Updates.Rehearsing;
        var v = rehearsal != null ? WhatsNew.Number : Updates.Found?.Version ?? "";
        string? text = null;
        var stays = false;
        var critical = rehearsal != null ? Updates.RehearsingCritical : Updates.Critical;
        FrameworkElement icon = critical ? K.Icon(SymbolRegular.Warning24, 16, Color.FromRgb(0xe3, 0x6c, 0x0a), filled: true) : K.Icon(SymbolRegular.ArrowSync24, 16, B.AccentText);
        if (Updates.State == Updates.Mode.Installing || rehearsal == Updates.Rehearsal.Installing)
        {
            text = critical ? $"Installing critical update {v} — Simpl opens again in a moment." : $"Updating Simpl to {v} — it opens again in a moment.";
            icon = K.Spinner(16);
            stays = true;
        }
        // (one played through, downloading: nothing over the window, as for a real one)
        else if (rehearsal == null && Updates.State == Updates.Mode.Ready && Updates.Waiting is { When: { } when })
        {
            text = critical ? $"Critical update {v} installs {when}." : $"Simpl updates to {v} {when}.";
            stays = critical;
        }
        else if (rehearsal == null && critical && Updates.State == Updates.Mode.Failed && Updates.Found != null)
            text = $"Critical update {v} couldn’t be installed yet; Simpl tries again shortly.";

        if (text == null) { Hide(); return; }
        if (!stays && text == briefShown && pill.Visibility != Visibility.Visible) return; // (said once already)
        var again = pill.Visibility == Visibility.Visible && words.Text == text;
        words.Text = text;
        mark.Content = icon;
        if (!again)
        {
            pill.BeginAnimation(UIElement.OpacityProperty, null);
            pill.Opacity = 1;
            pill.Visibility = Visibility.Visible;
            Motion.Enter(pill, 0, -10, 333);
            Shot.Moved();
        }
        var mine = ++turn;
        if (stays || Shot.Asked) return;
        briefShown = text;
        _ = Later(TimeSpan.FromSeconds(8), () => { if (mine == turn) Hide(); });
    }

    private static void Hide()
    {
        if (pill is not { Visibility: Visibility.Visible }) return;
        var mine = ++turn;
        Motion.FadeOut(pill, () => { if (mine == turn && pill != null) pill.Visibility = Visibility.Collapsed; }, Motion.Normal);
    }

    private static async Task Later(TimeSpan wait, Action then)
    {
        await Task.Delay(wait);
        then();
    }

    // ---- the prompt before an update kept waiting goes in ----

    private static Sheet? prompt;
    private static string? promptVersion;
    private static TextBlock? promptLeft;
    private static System.Windows.Threading.DispatcherTimer? promptTick;

    /// <summary>
    /// (0.3.103, the Mac's ForcedUpdatePrompt) An update that has waited a day for what is open says, in a popup over the
    /// window, that it goes in in half an hour, and counts it down: Later puts it away (it comes back with five minutes
    /// left), Update now puts it in now. It holds nothing up itself, and goes once the update does, or a quiz opens.
    /// </summary>
    private static void Prompt(MainWindow main)
    {
        if (Updates.Prompt is not { } p)
        {
            promptTick?.Stop();
            var open = prompt;
            prompt = null;
            open?.Close();
            return;
        }
        if (prompt != null && promptVersion == p.Version) { Count(p); return; }
        // (a newer version found while it was up: shown again for that one)
        if (prompt is { } before) { prompt = null; before.Close(); }
        promptLeft = K.Text("", Ty.BodyStrong, B.Text);
        promptLeft.Foreground = new SolidColorBrush(Color.FromRgb(0xe3, 0x6c, 0x0a));
        var head = K.Columns("auto, *",
            K.Icon(SymbolRegular.ArrowCircleDown24, 28, B.AccentText, filled: true).Col(0),
            K.V(2, K.Text($"Simpl {p.Version} is ready", Ty.BodyStrong), K.Text("An update has waited a day for open windows to close.", Ty.Caption, B.Text2)).Margin(12, 0, 0, 0).Col(1));
        var body = K.V(14, head,
            K.Wrapped("Save your work: when the time is up, Simpl restarts on the new version, whatever is open. A quiz is never interrupted.", Ty.Body, B.Text),
            promptLeft);
        var s = new Sheet { Title = "Simpl needs to update", Body = body, Width = 420, Floats = true, HoldsUpdates = false, Name = "Update Simpl" };
        s.Add("Update now", SheetButtonKind.Primary, Updates.InstallFromPrompt);
        s.Add("Later", SheetButtonKind.Close, Updates.DismissPrompt);
        s.Closed += () =>
        {
            if (prompt != s) return;
            prompt = null;
            promptTick?.Stop();
            // (closed another way — Alt+F4, the window's own going: as Later)
            Updates.DismissPrompt();
        };
        prompt = s;
        promptVersion = p.Version;
        Count(p);
        promptTick ??= new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        promptTick.Tick -= OnPromptTick;
        promptTick.Tick += OnPromptTick;
        promptTick.Start();
        main.Sheets.Show(s);
        Log.Write($"update: the prompt shows over the window ({p.Version})");
    }

    private static void OnPromptTick(object? sender, EventArgs e)
    {
        if (Updates.Prompt is { } p) Count(p);
    }

    private static void Count(Updates.ForcePrompt p)
    {
        if (promptLeft == null) return;
        var left = p.At - DateTime.UtcNow;
        if (left < TimeSpan.Zero) left = TimeSpan.Zero;
        promptLeft.Text = $"Updates in {(int)left.TotalMinutes}:{left.Seconds:00}";
    }

    // ---- an update played through (--update-test) ----

    /// <summary>
    /// For CI's run of an update played through: --update-test-close &lt;seconds&gt; closes what is open over the window
    /// (the quiz) after that long, as the student would; --update-test-tray closes the window to the notification area a
    /// moment after it opens, as its close button does; (0.3.100) --update-test-reopen &lt;seconds&gt; opens it again from
    /// there after that long, as its icon does.
    /// </summary>
    private static void Test(MainWindow main)
    {
        if (!Updates.Testing) return;
        if (Launch.Flag("update-test-tray"))
            _ = Later(TimeSpan.FromSeconds(2), () =>
            {
                Log.Write("update test: the window closed to the notification area");
                main.Close();
            });
        if (Launch.Number("update-test-reopen", 0) is > 0 and var back)
            _ = Later(TimeSpan.FromSeconds(back), () =>
            {
                Log.Write("update test: the window opened again from the notification area");
                main.Bring();
            });
        if (Launch.Number("update-test-close", 0) is > 0 and var after)
            _ = Later(TimeSpan.FromSeconds(after), () =>
            {
                // (0.3.123: a quiz in a tab, as it is now, closed first — What's New, over the window beside it, holds nothing)
                if ((Tabs.SheetTab.Open.LastOrDefault()?.Sheet ?? main.Sheets.Current) is not { } open) { Log.Write("update test: nothing open over the window to close"); return; }
                Log.Write("update test: closing what is open over the window");
                open.Close();
            });
    }
}
