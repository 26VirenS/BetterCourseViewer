using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;
using Simpl.Engine;
using Simpl.Kit;
using Simpl.Support;
using Wpf.Ui.Controls;
using Button = System.Windows.Controls.Button;
using MenuItem = System.Windows.Controls.MenuItem;
using TextBlock = System.Windows.Controls.TextBlock;

namespace Simpl.Shell;

/// <summary>
/// A tool, or a page of the school's own, in a window of its own, signed in as the app is (the engine's web data) — the
/// Mac's ToolWindow, as Windows 11 draws one: Mica round the page, the page's title in the title bar, and Back, Forward
/// and Refresh at the title bar's left (Alt+←, Alt+→, F5), More at its right (Open in browser, Copy link), a thin line
/// under the title bar while a page loads. The page itself, its tool's launch and its failures, is a
/// <see cref="WebPage"/> (0.3.122: the same as a page's tab shows). A window the page opens (window.open, a link to a
/// new window) opens as another of these, its page in light too and the page that opened it still its opener.
/// </summary>
public sealed class WebWindow : FluentWindow
{
    private const double BarHeight = 48;

    private readonly TitleBar bar;
    private readonly Grid root = new();
    private WebPage page;
    private readonly Button back, forward, refresh, more;
    /// <summary>(0.3.91) Developer mode's Record: the page's code, data and a picture saved each time it changes
    /// (<see cref="PageRecorder"/>), and while it records, how many steps it has saved, beside it.</summary>
    private readonly Button rec;
    private readonly TextBlock recSaid = K.Text("", Ty.Caption, B.Critical);
    /// <summary>(0.3.92) On Macmillan Learning's pages, (0.3.93) and ALEKS's, Simpl look — every publisher's popup's one
    /// look control (Kit/PopupHeader.cs): Simpl's look over the page (<see cref="PageLook"/>), or the page as the tool
    /// draws it.</summary>
    private readonly Button lookButton;
    /// <summary>The line under the title bar while a page loads.</summary>
    private readonly ProgressBar loading = new() { IsIndeterminate = true, Height = 2, MinHeight = 2, VerticalAlignment = VerticalAlignment.Bottom, Visibility = Visibility.Collapsed, IsHitTestVisible = false };

    /// <summary>A page of the school's (or another site's), at its address.</summary>
    public WebWindow(Uri url, string title, Window? owner) : this(new WebPage(url, title, "web window"), owner) { }

    /// <summary>A launch (a tool, a page): a tool by the school's one-time launch, else at its address.</summary>
    public WebWindow(Engine.Engine engine, ToolLaunch t, Window? owner) : this(new WebPage(engine, t, "web window"), owner) { }

    /// <summary>A page made already (one a page asked for as a window of its own), in a window.</summary>
    public WebWindow(WebPage page, Window? owner)
    {
        this.page = page;
        Title = page.Title;
        Owner = owner;
        WindowBackdropType = Appearance.Backdrop;
        ExtendsContentIntoTitleBar = true;
        FontFamily = K.TextFace;
        SetResourceReference(ForegroundProperty, B.Text);
        if (Shot.Asked || Fx.Opaque) SetResourceReference(BackgroundProperty, B.Window);
        Placement.Restore(this, "web", 1100, 760, 480, 360);
        if (owner != null) WindowStartupLocation = WindowStartupLocation.CenterOwner;

        // the title bar: Back, Forward and Refresh at its left (outside the drag area), the page's title, More at its right
        back = BarButton(SymbolRegular.ArrowLeft24, "Back (Alt+Left)", () => this.page.GoBack());
        forward = BarButton(SymbolRegular.ArrowRight24, "Forward (Alt+Right)", () => this.page.GoForward());
        refresh = BarButton(SymbolRegular.ArrowClockwise24, "Refresh (F5)", () => this.page.Refresh());
        more = K.IconButton(SymbolRegular.MoreHorizontal24, () => More(), "More", 16, 40);
        more.Height = 36;
        more.VerticalAlignment = VerticalAlignment.Center;
        rec = K.IconButton(SymbolRegular.Record24, ToggleRecord, "Record this page", 16, 40);
        rec.Height = 36;
        rec.VerticalAlignment = VerticalAlignment.Center;
        recSaid.VerticalAlignment = VerticalAlignment.Center;
        recSaid.Margin = new Thickness(0, 0, 4, 0);
        lookButton = K.IconButton(SymbolRegular.Sparkle24, ToggleLook, "Simpl look", 16, 40);
        lookButton.Height = 36;
        lookButton.VerticalAlignment = VerticalAlignment.Center;
        var lead = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(4, 6, 0, 6), VerticalAlignment = VerticalAlignment.Top, HorizontalAlignment = HorizontalAlignment.Left, Children = { back, forward, refresh } };
        bar = new TitleBar
        {
            Title = Title, Height = BarHeight, Margin = new Thickness(8 + 3 * 40 + 4, 0, 0, 0),
            TrailingContent = new StackPanel { Orientation = Orientation.Horizontal, Children = { recSaid, rec, lookButton, more } },
            Icon = new ImageIcon { Source = new BitmapImage(new Uri("pack://application:,,,/Assets/Simpl-256.png")), Width = 16, Height = 16 },
        };
        loading.SetResourceReference(Control.ForegroundProperty, B.Accent);
        loading.Background = Brushes.Transparent;
        // (with Windows' animation effects off, a still line in place of the running one)
        if (!Motion.On) { loading.IsIndeterminate = false; loading.Value = 100; loading.Opacity = 0.6; }
        else K.OnlyWhileShown(loading);
        root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(BarHeight) });
        root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        root.Children.Add(bar);
        root.Children.Add(lead);
        // (on the title bar's foot, not over the page: the page is a window of its own, and nothing drawn here goes over it)
        root.Children.Add(loading);
        Content = root;
        Hold(page);
        Paint();

        SizeChanged += (_, _) => Placement.Save(this, "web");
        PreviewKeyDown += OnKey;
        PreviewMouseDown += (_, e) =>
        {
            if (e.ChangedButton == MouseButton.XButton1) { this.page.GoBack(); e.Handled = true; }
            if (e.ChangedButton == MouseButton.XButton2) { this.page.GoForward(); e.Handled = true; }
        };
        DevMode.Changed += DevChanged;
        Closed += (_, _) =>
        {
            DevMode.Changed -= DevChanged;
            this.page.Close(); // (the window closed: a recording ends where it is)
        };
    }

    /// <summary>The page put in the window's place for it (at first, and afresh once its web view went).</summary>
    private void Hold(WebPage p)
    {
        page = p;
        Grid.SetRow(p, 1);
        root.Children.Add(p);
        p.Changed += Paint;
        // (a window the page opens: another of these, owned as this one is)
        p.WindowAsked = asked =>
        {
            new WebWindow(asked, Owner).Show();
            return true;
        };
        p.Renew += () =>
        {
            if (p.Afresh() is not { } again) return;
            root.Children.Remove(p);
            p.Close();
            Hold(again);
            Paint();
        };
    }

    /// <summary>Developer mode turned on or off: Record shown or hidden (and a recording ended with it).</summary>
    private void DevChanged()
    {
        if (!DevMode.On) page.Recorder?.Stop(reveal: false);
        PaintRecord();
    }

    private void ToggleRecord()
    {
        if (page.Recorder is not { } r) { System.Media.SystemSounds.Beep.Play(); return; }
        r.Toggle(Title);
    }

    /// <summary>Record (developer mode, once there is a page) — red Stop and "Recording · N saved" while it records.</summary>
    private void PaintRecord() => PaintRecord(rec, recSaid, page);

    /// <summary>Record, as a page stands (the web window's title bar, a page's tab).</summary>
    internal static void PaintRecord(Button rec, TextBlock recSaid, WebPage page)
    {
        var recorder = page.Recorder;
        var on = recorder?.On == true;
        rec.Visibility = DevMode.On && (on || page.Ready) ? Visibility.Visible : Visibility.Collapsed;
        rec.Content = on ? K.Icon(SymbolRegular.RecordStop24, 16, B.Critical, filled: true) : K.Icon(SymbolRegular.Record24, 16);
        var tip = on
            ? $"Stop recording: {recorder!.Steps} saved, {PageRecorder.Size(recorder.Bytes)} (developer mode)"
            : "Record this page: its code, data and a screenshot each time it changes, into a folder in Downloads (developer mode)";
        rec.ToolTip = tip;
        System.Windows.Automation.AutomationProperties.SetName(rec, on ? "Stop recording" : "Record");
        recSaid.Text = on ? $"Recording · {recorder!.Steps} saved" : "";
        recSaid.Visibility = on ? Visibility.Visible : Visibility.Collapsed;
    }

    private static Button BarButton(SymbolRegular icon, string tip, Action click)
    {
        var b = K.IconButton(icon, click, tip, 14, 40);
        b.Height = 36;
        ToolTipService.SetShowOnDisabled(b, true);
        return b;
    }

    /// <summary>The page's title in the title bar; Back and Forward as the page's history stands; Refresh and More once
    /// there is a page; the line while it loads.</summary>
    private void Paint()
    {
        if (Title != page.Title) { Title = page.Title; bar.Title = Title; }
        back.IsEnabled = page.CanGoBack;
        forward.IsEnabled = page.CanGoForward;
        refresh.IsEnabled = !page.Busy;
        more.IsEnabled = page.Current() != null;
        loading.Visibility = page.Loading ? Visibility.Visible : Visibility.Collapsed;
        PaintLook();
        PaintRecord();
    }

    private async void ToggleLook()
    {
        if (page.Look is not { } look || PageLook.For(page.Current()) is not { } k) return;
        await look.Set(k, !look.On(k));
        PaintLook();
    }

    /// <summary>Simpl look, on a page of Macmillan's or ALEKS's: lit while that tool's look is on, as in their popup.</summary>
    private void PaintLook() => PaintLook(lookButton, page);

    /// <summary>Simpl look, as a page stands (the web window's title bar, a page's tab).</summary>
    internal static void PaintLook(Button lookButton, WebPage page)
    {
        var k = PageLook.For(page.Current());
        var on = k != null && page.Look?.On(k) != false;
        lookButton.Visibility = page.Look != null && k != null ? Visibility.Visible : Visibility.Collapsed;
        PopupHeader.PaintLook(lookButton, on, k?.Title ?? "the tool");
    }

    /// <summary>(0.3.103) The address showing now (or the one to open): an update never goes in over a quiz on it.</summary>
    public Uri? Showing => page.Showing;

    /// <summary>More: the page in the browser Windows has, or its address on the clipboard.</summary>
    private void More() => More(more, page.Current());

    /// <summary>More, for a page at <paramref name="u"/>: Open in browser, Copy link — and <paramref name="extra"/>'s first.</summary>
    internal static void More(FrameworkElement from, Uri? u, params (string Text, SymbolRegular Icon, Action Act)[] extra)
    {
        if (u == null) return;
        var menu = new ContextMenu { PlacementTarget = from, Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom, MinWidth = 200 };
        MenuItem Item(string text, SymbolRegular icon, Action act)
        {
            var mi = new MenuItem { Header = text, Icon = new SymbolIcon { Symbol = icon } };
            mi.Click += (_, _) => act();
            return mi;
        }
        foreach (var x in extra) menu.Items.Add(Item(x.Text, x.Icon, x.Act));
        menu.Items.Add(Item("Open in browser", SymbolRegular.Globe24, () => Engine.Engine.OpenExternally(u)));
        menu.Items.Add(Item("Copy link", SymbolRegular.Link24, () => { try { Clipboard.SetText(u.ToString()); } catch { /* the clipboard busy */ } }));
        menu.IsOpen = true;
    }

    /// <summary>Alt+← and Alt+→ walk the page's history, F5 (or Ctrl+R) loads it again.</summary>
    private void OnKey(object sender, KeyEventArgs e)
    {
        var key = e.Key == Key.System ? e.SystemKey : e.Key;
        var alt = (Keyboard.Modifiers & ModifierKeys.Alt) != 0;
        var ctrl = (Keyboard.Modifiers & ModifierKeys.Control) != 0;
        if (alt && key == Key.Left && back.IsEnabled) { page.GoBack(); e.Handled = true; }
        else if (alt && key == Key.Right && forward.IsEnabled) { page.GoForward(); e.Handled = true; }
        else if (key == Key.F5 || ctrl && key == Key.R) { page.Refresh(); e.Handled = true; }
    }

    /// <summary>(0.3.24) Canvas's form that launches a tool, sent on in the page (<see cref="WebPage.SendToolForm"/>).</summary>
    internal const string SendToolForm = WebPage.SendToolForm;

    /// <summary>Where a launch leads on the school's site (<see cref="WebPage.Address"/>).</summary>
    public static Uri? Address(Uri baseUrl, ToolLaunch t) => WebPage.Address(baseUrl, t);
}

/// <summary>
/// An outside tool's page in light, whatever Simpl's appearance or Windows' (the tool windows, Macmillan
/// Learning's page among them): the tools are made for light, and a page with a dark look of its own came out unreadable in dark mode. The
/// page — and each frame of it in a process of its own, a tool framed in the school's page or the tool's own frames — is
/// told the student prefers light (prefers-color-scheme: light), on the white its web view already has; Simpl's own title
/// bar and buttons round it stay as the app is. Told per web view, through the browser's own DevTools protocol: the
/// colour scheme a WebView2 profile prefers is shared by every web view of Simpl's, and the school's pages shown in the
/// app follow the app's appearance.
/// </summary>
internal static class LightPages
{
    private const string Light = "{\"features\":[{\"name\":\"prefers-color-scheme\",\"value\":\"light\"}]}";
    private const string AutoAttach = "{\"autoAttach\":true,\"waitForDebuggerOnStart\":true,\"flatten\":true}";

    /// <summary>
    /// The web view's page, and every frame attached to it from now on, told the student prefers light. A frame in a
    /// process of its own is held at its start until it has been told (waitForDebuggerOnStart), then let go: let run at
    /// once, a tool's script that reads the colour scheme once as it starts could read dark before it was told. Every
    /// target held is let go whatever happens (a worker too, which has no colour scheme to be told). In the screenshot
    /// suite each of the page's frames says in simpl.log, after <paramref name="what"/>, which it prefers once loaded.
    /// </summary>
    public static async Task Apply(CoreWebView2 core, string what)
    {
        try
        {
            // (the screenshot suite: a profile that prefers dark, as a Windows in dark mode has it, so the picture shows
            //  the tool's page in light all the same)
            if (Shot.Asked && Launch.Get("web-scheme") == "dark") core.Profile.PreferredColorScheme = CoreWebView2PreferredColorScheme.Dark;
            if (Shot.Asked) core.FrameCreated += (_, e) => e.Frame.NavigationCompleted += (_, _) => TellFrame(e.Frame, what);
            core.GetDevToolsProtocolEventReceiver("Target.attachedToTarget").DevToolsProtocolEventReceived += async (_, e) =>
            {
                string? session = null;
                var waiting = false;
                try
                {
                    var said = System.Text.Json.Nodes.JsonNode.Parse(e.ParameterObjectAsJson);
                    session = said?["sessionId"]?.GetValue<string>();
                    waiting = said?["waitingForDebugger"]?.GetValue<bool>() == true;
                    if (session is not { Length: > 0 } || said!["targetInfo"]?["type"]?.GetValue<string>() is not ("iframe" or "page")) return;
                    await core.CallDevToolsProtocolMethodForSessionAsync(session, "Emulation.setEmulatedMedia", Light);
                    await core.CallDevToolsProtocolMethodForSessionAsync(session, "Target.setAutoAttach", AutoAttach);
                }
                catch (Exception x) { Log.Write("light page: a frame: " + x.Message); }
                finally
                {
                    if (waiting && session is { Length: > 0 })
                    {
                        try { await core.CallDevToolsProtocolMethodForSessionAsync(session, "Runtime.runIfWaitingForDebugger", "{}"); }
                        catch (Exception x) { Log.Write("light page: a frame let go: " + x.Message); }
                    }
                }
            };
            await core.CallDevToolsProtocolMethodAsync("Emulation.setEmulatedMedia", Light);
            await core.CallDevToolsProtocolMethodAsync("Target.setAutoAttach", AutoAttach);
        }
        catch (Exception x) { Log.Write("light page: " + x.Message); }
    }

    /// <summary>(the screenshot suite) Whether a frame of the page prefers light, in simpl.log, for CI to read.</summary>
    private static async void TellFrame(CoreWebView2Frame frame, string what)
    {
        try
        {
            var dark = await frame.ExecuteScriptAsync("matchMedia('(prefers-color-scheme: dark)').matches");
            Log.Write($"{what}: a frame prefers {(dark == "true" ? "dark" : "light")}");
        }
        catch (Exception x) { Log.Write($"{what}: a frame: {x.Message}"); }
    }

    /// <summary>(the screenshot suite) Whether the page shown prefers light, in simpl.log, for CI to read.</summary>
    public static async void Tell(CoreWebView2? core, string what)
    {
        if (!Shot.Asked || core == null) return;
        try
        {
            var dark = await core.ExecuteScriptAsync("matchMedia('(prefers-color-scheme: dark)').matches");
            Log.Write($"{what}: the page prefers {(dark == "true" ? "dark" : "light")} (its profile: {core.Profile.PreferredColorScheme})");
        }
        catch (Exception x) { Log.Write($"{what}: {x.Message}"); }
    }
}
