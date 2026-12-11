using System.ComponentModel;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using Simpl.Engine;
using Simpl.Kit;
using Simpl.Models;
using Simpl.Screens;
using Simpl.Support;
using Wpf.Ui.Controls;
using MenuItem = System.Windows.Controls.MenuItem;
using Button = System.Windows.Controls.Button;
using TextBlock = System.Windows.Controls.TextBlock;
using TextBox = Wpf.Ui.Controls.TextBox;

namespace Simpl.Shell;

/// <summary>
/// The app once the school is ready (the Mac's MainShell), laid out as Windows 11's Settings app: the navigation pane at
/// the left — the search box at its head; the places (Dashboard, To Do & Calendar, Grades, Notifications, Inbox, Tools,
/// External Tools), the courses (the one open with its sections under it), one Groups row that lists the groups and what
/// the school added to Canvas's own navigation (More from Canvas: History, its tools, Help); and at its foot Settings,
/// then who is signed in, where and as whom (the Mac's account bar, with the account menu) — and the page at the right:
/// its title (a breadcrumb once something is opened on it), its commands, and the screen. As WinUI's NavigationView
/// does, below 1200 wide the pane is a compact rail of symbols (its button at its head opens the whole pane over the
/// page), and below 880 it folds away behind the title bar's button, Search moving up into the title bar.
/// </summary>
public sealed partial class AppShell : Grid, IDisposable
{
    public const double PaneWidth = 304;
    /// <summary>The compact rail's width (WinUI's CompactPaneLength): a 40-wide row and 4 on each side.</summary>
    public const double RailWidth = 48;
    /// <summary>Below this wide the pane is the compact rail, so the page keeps its room (a 1024 window's month
    /// cut every name short beside the whole pane); at 1200 and over, the whole pane.</summary>
    public const double CompactBelow = 1200;
    public const double NarrowBelow = 880;

    private readonly Engine.Engine engine;
    private readonly MainWindow window;
    private readonly Grid pane = new();
    private readonly Border paneHolder = new();
    private readonly Grid page = new();
    private readonly NavList nav = new();
    /// <summary>The pane's foot: Settings, over who is signed in (Windows 11's NavigationView keeps Settings there).</summary>
    private readonly NavList footNav = new();
    private readonly ScrollViewer navScroll;
    private readonly Border foot;
    private readonly ContentControl paneScene = new() { Focusable = false, IsHitTestVisible = false, HorizontalContentAlignment = HorizontalAlignment.Stretch, VerticalContentAlignment = VerticalAlignment.Stretch };
    /// <summary>(0.3.70) The pane's own colour, where Appearance gave it one: a wash over its ground and its photo, under its
    /// rows (none over a photo with its Ink off, shown as it is).</summary>
    private readonly Border paneTint = new() { IsHitTestVisible = false, Focusable = false };
    /// <summary>Where the pane's picture was last masked for: the foot of its rows and the top of its foot (MaskScene).</summary>
    private (double Rows, double Foot)? sceneMasked;
    private readonly ContentControl account = new() { Focusable = false };
    /// <summary>The pane's search box: pressed, it brings up the floating search (SearchPalette), which has the keys.</summary>
    private readonly TextBox searchBox;
    private readonly SearchPalette palette;
    private readonly Grid header = new();
    private readonly ContentControl titleHost = new() { Focusable = false };
    /// <summary>The title under the breadcrumb, the header's whole width (a page opened on a place), and the line under it.</summary>
    private readonly ContentControl belowHost = new() { Focusable = false, Visibility = Visibility.Collapsed };
    // (a little room between the title and the first command, so a long title never runs into "Previous")
    private readonly ContentControl commandsHost = new() { Focusable = false, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(12, 0, 0, 0) };
    private readonly Border toast = new();
    private readonly TextBlock toastText;
    private readonly FrameworkElement toastSpinner;
    private readonly TranslateTransform toastShift = new();
    private bool toastShown;
    private int toastTurn;
    private readonly Border scrim = new() { Visibility = Visibility.Collapsed };
    /// <summary>Where a piece of work's quick look is drawn, over the page (WorkPreview).</summary>
    private readonly Canvas previewLayer = new() { ClipToBounds = true };
    private readonly HashSet<string> expanded = new();
    /// <summary>The row of the course (or the groups) open that its chevron folded away, and where the window was then:
    /// it stays folded until another place is opened.</summary>
    private (string Key, string? At)? folded;
    private readonly Dictionary<Place, Screen> placeScreens = new();
    private readonly Dictionary<string, Screen> routeScreens = new();
    /// <summary>When each kept screen was last shown (a count of showings), so the least lately shown are let go first.</summary>
    private readonly Dictionary<Screen, long> shownAt = new();
    private long showings;
    private readonly Prefetcher prefetch;
    /// <summary>The screen on show checked against the school while the window shows (Shell/LiveCheck.cs).</summary>
    private readonly LiveCheck live;
    private Screen? current;
    private bool narrow, compact, paneOpen, sheetOpen;
    /// <summary>(0.3.114) The pane folded to the compact rail by the title bar's button, at any width (kept for next
    /// time); the pointer on the rail opens the whole pane out over the page, the page not moving, and leaving folds it.</summary>
    private bool railChosen = Prefs.Bool("paneRail") || Launch.Flag("pane-rail");
    /// <summary>The whole pane is over the page because the pointer came onto the rail (no scrim; leaving folds it).</summary>
    private bool openedByPointer;
    /// <summary>The account's menu is up (from the pane opened by the pointer: it stays open under it).</summary>
    private bool menuUp;
    private double lastWidth;
    private readonly System.Windows.Threading.DispatcherTimer hoverOpen = new() { Interval = TimeSpan.FromMilliseconds(110) };
    private readonly System.Windows.Threading.DispatcherTimer hoverShut = new() { Interval = TimeSpan.FromMilliseconds(220) };
    /// <summary>The compact rail's head: the button that opens the whole pane over the page (kept at the head of the pane
    /// while it is open, to close it again), and Search.</summary>
    private readonly Button railMenu, railSearch;
    private int lastNav = -1;
    /// <summary>Who the account tile shows, as last drawn (null: to be drawn).</summary>
    private (string? Name, string? Initials, string? Avatar, string? Email, string Host, string? Site)? accountDrawn;
    /// <summary>The header as last drawn: the screen, its breadcrumb's words and line under it, its commands.</summary>
    private (Screen Screen, string Words, FrameworkElement? Commands)? headerDrawn;
    /// <summary>What the school added to Canvas's own navigation (More from Canvas), as last read: what was read last time
    /// until the page says.</summary>
    private MoreNav? more;
    private bool disposed;

    public bool Narrow => narrow;

    /// <summary>Where the page is — beside the pane, or the whole width on a narrow window — in <paramref name="to"/>'s
    /// terms: what a popup over the window is centred on (MainWindow.PopupRoom).</summary>
    public Rect PageArea(Visual to)
    {
        if (!page.IsLoaded || page.ActualWidth <= 0 || !to.IsAncestorOf(page)) return Rect.Empty;
        var at = page.TransformToAncestor(to).Transform(new Point(0, 0));
        return new Rect(at, new Size(page.ActualWidth, page.ActualHeight));
    }

    public AppShell(Engine.Engine engine, MainWindow window)
    {
        this.engine = engine;
        this.window = window;
        ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(PaneWidth) });
        ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

        // ---- the pane ----
        searchBox = new TextBox
        {
            PlaceholderText = $"Search {engine.LmsName} or type /", Icon = new SymbolIcon { Symbol = SymbolRegular.Search24 }, IconPlacement = ElementPlacement.Right,
            ClearButtonEnabled = false, Margin = new Thickness(16, 4, 16, 12), MinHeight = 34,
        };
        // (0.3.56) the search as the web's box afloat, over the page (the Mac's FloatingSearch): the pane's box only brings
        //  it up — it never takes the keyboard itself, so a window come back to never reopens the search
        palette = SearchPalette.Attach(engine, window);
        palette.Ran += ClosePane;
        searchBox.Focusable = false;
        searchBox.IsTabStop = false;
        searchBox.Cursor = Cursors.Arrow;
        searchBox.ToolTip = "Search (Ctrl+F)";
        System.Windows.Automation.AutomationProperties.SetName(searchBox, "Search (Ctrl+F)");
        searchBox.PreviewMouseLeftButtonDown += (_, e) => { e.Handled = true; FocusSearch(); };
        // (the compact rail's head, WinUI's: the pane's button, then Search as a symbol — the box needs the whole pane)
        railMenu = K.IconButton(SymbolRegular.LineHorizontal320, TogglePane, "Navigation", 16, 40);
        railSearch = K.IconButton(SymbolRegular.Search24, FocusSearch, "Search (Ctrl+F)", 16, 40);
        foreach (var b in new[] { railMenu, railSearch })
        {
            b.Height = 36;
            b.HorizontalAlignment = HorizontalAlignment.Left;
            b.Margin = new Thickness(4, 0, 4, 4);
            b.Visibility = Visibility.Collapsed;
        }
        railMenu.Margin = new Thickness(4, 6, 4, 4);
        railSearch.Mark(TourSpot.Search);
        navScroll = new ScrollViewer { Content = nav, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, Padding = new Thickness(0, 0, 0, 8) };
        // (the Mac's sidebar: the search at the top, the places and courses; at the foot Settings — Windows 11's place
        // for it — and who is signed in, whose menu holds Settings too, as the Mac's account bar does)
        searchBox.Margin = SearchAtHead;
        footNav.Show(FootEntries(), null);
        foot = new Border { BorderThickness = new Thickness(0, 1, 0, 0), Child = K.V(2, footNav, account), Padding = new Thickness(0, 6, 0, 6) };
        foot.SetResourceReference(Border.BorderBrushProperty, B.Divider);
        pane.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        pane.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        pane.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        pane.Children.Add(K.V(0, railMenu, railSearch, searchBox).Row(0));
        pane.Children.Add(navScroll.Row(1));
        pane.Children.Add(foot.Row(2));
        paneHolder.Child = new Grid { Children = { paneScene, paneTint, pane } };
        // (the picture behind the pane's words kept faint where the rows are: masked again as they move)
        nav.SizeChanged += (_, _) => MaskScene();
        navScroll.ScrollChanged += (_, _) => MaskScene();
        foot.SizeChanged += (_, _) => MaskScene();
        paneHolder.SizeChanged += (_, _) => { MaskScene(); FootFits(); };
        // (0.3.114) the rail opened out by the pointer on it, after a moment's intent; folded again a moment after it leaves
        hoverOpen.Tick += (_, _) => { hoverOpen.Stop(); if (Rail && paneHolder.IsMouseOver) OpenPane(byPointer: true); };
        hoverShut.Tick += (_, _) => { hoverShut.Stop(); if (paneOpen && openedByPointer && !paneHolder.IsMouseOver && !menuUp) ClosePane(); };
        paneHolder.MouseEnter += (_, _) => { hoverShut.Stop(); if (Rail) hoverOpen.Start(); };
        paneHolder.MouseLeave += (_, _) => { hoverOpen.Stop(); if (paneOpen && openedByPointer) hoverShut.Start(); };
        pane.Mark(TourSpot.Pane);
        pane.Place("side"); // (0.3.31: Appearance's photo button on it)
        searchBox.Mark(TourSpot.Search);
        Children.Add(paneHolder.Col(0));

        // ---- the page: its header, then the screen ----
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        header.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        header.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        header.Children.Add(titleHost.Col(0));
        header.Children.Add(commandsHost.Col(1));
        header.Children.Add(belowHost.Row(1).Col(0, 2));
        header.Margin = new Thickness(40, 4, 40, 20);
        // (0.3.122: over them, the tab bar while a tab is open — Shell/AppShellTabs.cs)
        page.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        page.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        page.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        page.Children.Add(header.Row(1));
        page.Children.Add(deck.Row(2));
        page.SizeChanged += (_, _) => { Widths(); window.PopupRoomMoved(); };
        Children.Add(page.Col(1));
        BuildTabs();

        // a file on its way (FilePreview's word), at the foot of the page, as Windows 11's snackbar
        toastText = K.Text("", Ty.Body);
        toastSpinner = K.Spinner(16);
        toast.Child = K.H(12, toastSpinner, toastText);
        toast.Padding = new Thickness(16, 12, 20, 12);
        toast.CornerRadius = new CornerRadius(8);
        toast.HorizontalAlignment = HorizontalAlignment.Center;
        toast.VerticalAlignment = VerticalAlignment.Bottom;
        toast.Margin = new Thickness(0, 0, 0, 24);
        toast.Effect = K.Shadow(24, 6, 0.2);
        toast.Bg(B.Flyout).Stroke(B.FlyoutStroke);
        toast.RenderTransform = toastShift;
        toast.Visibility = Visibility.Collapsed;
        Children.Add(toast.Col(1));
        Children.Add(previewLayer.Col(1));
        WorkPreview.Attach(previewLayer, engine);
        PreviewMouseDown += (_, e) => Pressed(e);
        FilePreview.Shared.PropertyChanged += OnFile;

        // the pane over the page while the window is narrow, and what dims the page behind it
        scrim.Background = K.Brush(Color.FromArgb(1, 0, 0, 0));
        scrim.MouseLeftButtonDown += (_, _) => ClosePane();
        Grid.SetColumnSpan(scrim, 2);
        Children.Add(scrim);

        engine.PropertyChanged += OnEngine;
        engine.PrepareRequested += OnPrepare;
        prefetch = new Prefetcher(engine, loc => ScreenAt(loc, make: false) != null, () => (ContentWidth, WindowActualWidth));
        live = new LiveCheck(engine, window, () => current, main: true);
        Updates();
        Navigate();
        paneScene.Content = Scenes.Backdrop("side");
        Scenes.PlainWords(pane, Appearance.Plain("side")); // (0.3.59: its photo's Ink off — dark words, a white border)
        TintPane();
        more = engine.Kept<MoreNav>("moreFromCanvas");
        BuildPane();
        _ = engine.LoadSidebar();
        _ = LoadMore();
        prefetch.Start();
        WarmMainPages();
        // (the screenshot suite: --place-window section:courses/101:grades opens that place in a window of its own, over
        // the main one, once it is up)
        // (or a page of the school's by its address — --place-window /courses/101/assignments/1012 — on its own screen)
        if (Launch.Take("", "place-window") is { Length: > 0 } apart)
        {
            if (Engine.Engine.PlaceNamed(apart) is { } elsewhere)
                Dispatcher.BeginInvoke(() => PlaceWindow.Open(engine, elsewhere), System.Windows.Threading.DispatcherPriority.ApplicationIdle);
            else if (apart.StartsWith('/') && engine.NativeRoute(apart, "") is { } page)
                Dispatcher.BeginInvoke(() => PlaceWindow.Open(engine, page), System.Windows.Threading.DispatcherPriority.ApplicationIdle);
        }
        // (0.3.86) Silent mode, the whole app's: chosen or put back anywhere (the Dashboard, the account's menu), the pane
        //  follows it, and (0.3.87) the courses' colours go quiet with it (QuietColors)
        _ = QuietColors(SilentMode.Shown);
        SilentMode.Changed += () => Dispatcher.BeginInvoke(() => { Header(); _ = QuietColors(SilentMode.Shown); });
        // (0.3.85, the screenshot suite: --file-view sample shows a PDF of notes in the file preview window, --file-view
        //  card a Word document, which it cannot draw, as its card)
        if (Launch.Take("", "file-view") is { Length: > 0 } viewed)
            Dispatcher.BeginInvoke(() => FilePreview.Sample(viewed == "card"), System.Windows.Threading.DispatcherPriority.ApplicationIdle);
    }

    /// <summary>A screen is being read ahead now (a pointer resting on another waits its turn).</summary>
    private bool PrefetchBusy => prefetch.Busy;

    // ---- what the engine says ----

    private void OnEngine(object? sender, PropertyChangedEventArgs e)
    {
        switch (e.PropertyName)
        {
            case nameof(Engine.Engine.NavVersion): Navigate(); BuildPane(); break;
            case nameof(Engine.Engine.Courses) or nameof(Engine.Engine.Groups) or nameof(Engine.Engine.Sections) or nameof(Engine.Engine.Snapshot): BuildPane(); Header(); break;
            case nameof(Engine.Engine.TodoOpen): BuildPane(); break;
            case nameof(Engine.Engine.DataVersion): current?.Refresh(); _ = LoadMore(); break;
            // (0.3.56: the pane's box only brings the search up, so it never holds the words typed — it names the school)
            case nameof(Engine.Engine.LmsName): searchBox.PlaceholderText = $"Search {engine.LmsName} or type /"; break;
            // (signed out, or the page no longer the app's: History and Help go — the student's list never left over the
            //  sign-in page, nor handed to whoever signs in next)
            case nameof(Engine.Engine.Phase): if (engine.Phase != Phase.Native) MoreFromCanvas.CloseAll(); break;
        }
    }

    private void OnFile(object? sender, PropertyChangedEventArgs e)
    {
        var s = FilePreview.Shared.Status;
        if (s != null)
        {
            toastText.Text = s; // (its words kept while it goes)
            // (0.3.85: a spinner while a file comes, none for what it says after — saved to Downloads, or why it could not be)
            toastSpinner.Visibility = s.EndsWith('…') ? Visibility.Visible : Visibility.Collapsed;
        }
        var on = s != null;
        if (on == toastShown) return;
        toastShown = on;
        var turn = ++toastTurn;
        if (on && toast.Visibility == Visibility.Visible)
        {
            // (back while it was going: it turns round from where it is)
            Motion.To(toastShift, TranslateTransform.YProperty, 0, Motion.Normal, Motion.Decelerate);
            Motion.To(toast, OpacityProperty, 1, Motion.Normal, Motion.Decelerate);
        }
        else if (on)
        {
            toast.Visibility = Visibility.Visible;
            Motion.Enter(toast, 0, 24, 333);
        }
        else
        {
            // it goes the way it came, quicker: down a little, fading (Motion.Normal, decelerating), then folds away
            Motion.To(toastShift, TranslateTransform.YProperty, 12, Motion.Normal, Motion.Decelerate);
            Motion.To(toast, OpacityProperty, 0, Motion.Normal, Motion.Decelerate, 0, () =>
            {
                if (turn != toastTurn) return;
                toast.Visibility = Visibility.Collapsed;
                toast.BeginAnimation(OpacityProperty, null);
                toast.Opacity = 1;
                toastShift.BeginAnimation(TranslateTransform.YProperty, null);
                toastShift.Y = 0;
            });
        }
    }

    /// <summary>(0.3.82) A course's name in its own colour, as the web's sidebar names it — lifted toward white in the dark
    /// look and deepened in the light (the web's 72% and 80%; dark words, the light look's, where the pane's photo has its
    /// Ink off), so it reads on the pane: a photo or a theme never washes the course colours out.</summary>
    private static Color CourseInk(Color c)
    {
        var lift = Appearance.Dark && !Appearance.Plain("side");
        byte Mix(byte v) => (byte)Math.Round(lift ? v + (255 - v) * 0.28 : v * 0.8);
        return Color.FromRgb(Mix(c.R), Mix(c.G), Mix(c.B));
    }

    /// <summary>The app's own places in the pane (not a course, a group or a school's link, which keep their colours).</summary>
    private static readonly HashSet<string> OwnPlaces = new() { "dashboard", "calendar", "grades", "notifications", "inbox", "tools", "externaltools", "courses", "groups" };

    /// <summary>
    /// (0.3.74, the web's tabShades, the Mac's themed sidebar) A colour worn — the pane's own (Appearance, its photo
    /// button's Colour…), else the theme's — the app's places wear its shades, one each down the pane, each standing
    /// 3 to 1 on the pane; with none, each its own colour as before.
    /// </summary>
    private static void ShadePlaces(List<NavEntry> list)
    {
        if ((Appearance.Tint("side") ?? (Appearance.Themed ? Appearance.Accent : null)) is not { } seed) return;
        var places = list.Where(e => e.Key is { } k && OwnPlaces.Contains(k)).ToList();
        var shades = Appearance.Shades(seed, places.Count, Appearance.Dark ? Color.FromRgb(0x20, 0x20, 0x20) : Color.FromRgb(0xf3, 0xf3, 0xf3));
        for (var i = 0; i < places.Count; i++) places[i].Tint = shades[i];
    }

    /// <summary>The pane's foot: Settings (Windows 11's NavigationView keeps it there).</summary>
    private NavEntry[] FootEntries() => new[]
    {
        new NavEntry { Key = "settings", Title = "Settings", Icon = SymbolRegular.Settings24, Tint = Gray, Tip = "Settings (Ctrl+,)", Go = () => { ClosePane(); window.OpenSettings(); } },
    };

    // ---- (0.3.84) Silent mode's look ----

    /// <summary>The pane in Silent mode's look, as the last Header drew it.</summary>
    private bool silentLook;
    /// <summary>The title bar black over the Dashboard's Silent mode, as the last Header drew it.</summary>
    private bool silentDash;

    /// <summary>
    /// (0.3.84) Silent mode up: the pane as the web's goes — black, words alone in white and grey, no glyphs, chevrons,
    /// course colours, photo or picture of anyone, its search box away (Ctrl+F still searches) — and, over the Dashboard's
    /// Silent mode (<paramref name="dash"/>), the title bar black, its buttons in grey (MainWindow.SilentLook); its own look
    /// again after. (0.3.86) Silent mode is the whole app's: the pane stays quiet on every screen while it is on, and the
    /// courses' colours go quiet (QuietColors).
    /// </summary>
    private void SilentLook(bool on, bool dash)
    {
        if (dash != silentDash)
        {
            silentDash = dash;
            window.SilentLook(dash);
        }
        if (on == silentLook) return;
        silentLook = on;
        paneScene.Visibility = on ? Visibility.Collapsed : Visibility.Visible;
        paneTint.Visibility = on ? Visibility.Collapsed : Visibility.Visible;
        HeadShown();
        Scenes.PlainWords(pane, Appearance.Plain("side") && !on);
        Quiet(paneHolder, on);
        PaneGround();
        nav.Plain = on;
        footNav.Plain = on;
        footNav.Set(FootEntries(), null);
        accountDrawn = null;
        BuildPane(redraw: true);
        if (!on) { sceneMasked = null; MaskScene(); }
        Log.Write($"silent mode: {(on ? "up" : "down")}");
    }

    /// <summary>The courses' colours were last made quiet (so turning Silent off reads every screen again in its own).</summary>
    private bool quietWas;

    /// <summary>
    /// (0.3.87) Silent mode's quiet colours, as the web's (2.99.128) and the Mac's (1.3.192): the engine draws the courses'
    /// own colours as a hint of each while it is on — what a colour means (late, done, a grade, a button) keeps its own,
    /// and so does what a page holds — and every screen reads again in them, or in their own colours once it is off.
    /// (0.3.86 drew every window in black and white.)
    /// </summary>
    private async Task QuietColors(bool on)
    {
        if (!await engine.Act("quietColors", new { on })) return;
        if (on || quietWas) engine.DataChanged();
        quietWas = on;
        Log.Write($"silent mode: the courses' colours quiet: {(on ? "yes" : "no")}");
    }

    /// <summary>The pane's ground: black in Silent mode; the flyout's while it is open over the page (a narrow window, or
    /// the compact rail's); else none (the window's own shows through).</summary>
    private void PaneGround()
    {
        if (silentLook) paneHolder.Background = Brushes.Black;
        else if (paneOpen) paneHolder.Bg(B.Flyout);
        else paneHolder.Background = null;
    }

    /// <summary>The pane's head as the pane is drawn: the search box in the whole pane; in the compact rail its button and
    /// Search as symbols; the rail's button kept over the search box while the whole pane is open over the page, to close
    /// it where it was opened. Silent mode puts Search away (Ctrl+F still searches).</summary>
    private void HeadShown()
    {
        var rail = Rail;
        railMenu.Visibility = compact && !railChosen ? Visibility.Visible : Visibility.Collapsed; // (0.3.114: folded by the title bar's button, that button is the one: no second ☰ on the rail)
        railSearch.Visibility = rail && !silentLook ? Visibility.Visible : Visibility.Collapsed;
        searchBox.Visibility = !rail && !silentLook ? Visibility.Visible : Visibility.Collapsed;
    }

    /// <summary>(0.3.84) The theme's words, lines and soft fills under <paramref name="e"/> in Silent mode's white and greys
    /// (the web's: words at 58%, quiet words at 34%, lines at 12%, a row under the pointer at 7%) — or its own again.</summary>
    internal static void Quiet(FrameworkElement e, bool on)
    {
        string[] keys = { B.Text, B.Text2, B.Text3, B.Divider, B.Subtle, B.Subtle3, B.Control, B.Control2, B.ControlStroke, B.CardStroke };
        foreach (var k in keys) e.Resources.Remove(k);
        if (!on) return;
        static SolidColorBrush W(double a)
        {
            var b = new SolidColorBrush(Color.FromArgb((byte)Math.Round(a * 255), 255, 255, 255));
            b.Freeze();
            return b;
        }
        e.Resources[B.Text] = W(0.58);
        e.Resources[B.Text2] = W(0.34);
        e.Resources[B.Text3] = W(0.34);
        e.Resources[B.Divider] = W(0.12);
        e.Resources[B.Subtle] = W(0.07);
        e.Resources[B.Subtle3] = W(0.05);
        e.Resources[B.Control] = W(0.06);
        e.Resources[B.Control2] = W(0.09);
        e.Resources[B.ControlStroke] = W(0.12);
        e.Resources[B.CardStroke] = W(0.12);
    }

    /// <summary>Light, dark or the accent changed: what is drawn with colours of its own is drawn again.</summary>
    private void TintPane() =>
        paneTint.Background = Appearance.Tint("side") is { } t && !Appearance.Plain("side") ? K.Brush(K.WithAlpha(t, Appearance.Dark ? 0.2 : 0.14)) : null;

    public void Retheme()
    {
        paneScene.Content = Scenes.Backdrop("side");
        Scenes.PlainWords(pane, Appearance.Plain("side") && !silentLook);
        TintPane();
        sceneMasked = null;
        MaskScene();
        accountDrawn = null;
        BuildPane(redraw: true);
        headerDrawn = null;
        Header();
        RestyleScreens();
    }

    // ---- the pane ----

    private static readonly Color Blue = Color.FromRgb(0x00, 0x78, 0xd4), Red = Color.FromRgb(0xd1, 0x34, 0x38),
        Purple = Color.FromRgb(0x88, 0x64, 0xd8), Orange = Color.FromRgb(0xe3, 0x6c, 0x0a), Teal = Color.FromRgb(0x00, 0x99, 0xbc), Gray = Color.FromRgb(0x76, 0x76, 0x7c),
        Gold = Color.FromRgb(0xc1, 0x8a, 0x00), Orchid = Color.FromRgb(0xc2, 0x39, 0xb3);

    /// <summary>
    /// The pane brought up to date (after every step and every new count): who is signed in drawn again only when they
    /// changed (their picture is not fetched again), the rows only when what they draw changed — else only the choice
    /// moves. Its scene is drawn at start and with the look (<see cref="Retheme"/>). Redraw builds every row again.
    /// </summary>
    private void BuildPane(bool redraw = false)
    {
        var me = engine.Snapshot?.Me;
        var who = (me?.Name, me?.Initials, me?.Avatar, me?.Email, engine.Host, engine.Snapshot?.Site);
        if (accountDrawn is not { } drawn || !drawn.Equals(who))
        {
            accountDrawn = who;
            account.Content = AccountTile();
        }
        var snap = engine.Snapshot;
        // (a pointer resting on a row reads its screen; pressed, builds it: Kit.Ahead)
        Action<bool> Ready(Place p) => build => engine.Prepare(p, build);
        var notes = snap?.NotifUnread ?? 0;
        var mail = snap?.InboxUnread ?? 0;
        var todo = engine.TodoOpen ?? 0;
        // (0.3.82) the web's order: the Dashboard, then All courses with the courses under it — each named in its colour, its
        // chevron at the right, its sections folding out under it — and Groups, then the places of every day
        var list = new List<NavEntry>
        {
            new() { Key = "dashboard", Title = "Dashboard", Icon = SymbolRegular.Home24, Tint = Blue, Go = () => GoPlace(Place.Dashboard), Prepare = Ready(Place.Dashboard), Spot = TourSpot.DashboardRow },
            new() { Key = "courses", Title = "All courses", Icon = SymbolRegular.Library24, Tint = Gold, Go = () => GoPlace(Place.Courses), Prepare = Ready(Place.Courses) },
        };
        // (the course open: its row folds out, as the Mac's sidebar unfolds the one open — the chevron folds out any other)
        var openCtx = engine.Nav.Current.Place.Ctx;
        if (folded is { } f && f.At != openCtx) folded = null;
        // (the sections of a course folded out, asked for once the rows are shown: read once, and at once when kept)
        var toRead = new List<string>();
        var courses = engine.Courses;
        foreach (var c in courses)
        {
            var ctx = $"courses/{c.Id}";
            var label = string.IsNullOrEmpty(c.Code) ? c.Name : c.Code;
            var isOpen = expanded.Contains(ctx) || (openCtx == ctx && folded?.Key != ctx);
            if (isOpen) toRead.Add(ctx);
            // (its unread announcements, drawn as the Notifications badge is, saying what it counts)
            var unread = engine.CoursesLive ? c.Unread ?? 0 : 0;
            var entry = new NavEntry
            {
                // (its colour and first letter: its square in the compact rail)
                Key = ctx, Title = label, Ink = CourseInk(K.Hex(c.Color, Blue)), Tint = K.Hex(c.Color, Blue), Letter = Initial(label ?? ""),
                Badge = unread,
                BadgeLabel = !string.IsNullOrEmpty(c.UnreadLabel) ? c.UnreadLabel : unread == 1 ? "1 unread announcement" : $"{unread} unread announcements",
                Go = () => GoPlace(Place.Home(ctx)),
                Prepare = Ready(Place.Home(ctx)),
                Expanded = isOpen,
                // (the chevron folds the course open away too, until another place is opened)
                Toggle = open =>
                {
                    if (open) { expanded.Add(ctx); if (folded?.Key == ctx) folded = null; _ = engine.LoadSections(ctx); }
                    else { expanded.Remove(ctx); if (openCtx == ctx) folded = (ctx, openCtx); }
                    BuildPane();
                },
                Spot = c == courses[0] ? TourSpot.FirstCourse : null,
                Hover = () => Tour.Did(TourEvent.CourseHover),
            };
            if (engine.Sections.TryGetValue(ctx, out var secs))
                entry.Children = secs.Where(s => s.Kind != "home").Select(s => new NavEntry
                {
                    Key = $"{ctx}:{s.Kind}", Title = s.Label, Icon = Glyph.Section(s.Kind), Tint = K.Hex(c.Color, Blue),
                    Go = () => GoPlace(Place.Section(ctx, s.Kind)),
                    Prepare = Ready(Place.Section(ctx, s.Kind)),
                }).ToList();
            list.Add(entry);
        }
        var groups = engine.Groups;
        if (groups.Count > 0 && !engine.OnBrightspace)
        {
            // (the Mac's: one Groups row that opens the Groups page, its chevron listing the groups under it — never
            //  each one pinned to the pane; the group open is listed under it as a course's section is)
            var groupOpen = groups.Any(g => openCtx == $"groups/{g.Id}");
            list.Add(new NavEntry
            {
                Key = "groups", Title = "Groups", Icon = SymbolRegular.People24, Tint = Teal, Folds = "groups",
                Go = () => GoPlace(Place.Groups), Prepare = Ready(Place.Groups),
                Expanded = expanded.Contains("groups") || (groupOpen && folded?.Key != "groups"),
                Toggle = open =>
                {
                    if (open) { expanded.Add("groups"); if (folded?.Key == "groups") folded = null; }
                    else { expanded.Remove("groups"); if (groupOpen) folded = ("groups", openCtx); }
                    BuildPane();
                },
                Children = groups.Select(g =>
                {
                    var ctx = $"groups/{g.Id}";
                    return new NavEntry { Key = ctx, Title = g.Name, Icon = SymbolRegular.PeopleTeam24, Tint = K.Hex(g.Color, Teal), Go = () => GoPlace(Place.Home(ctx)), Prepare = Ready(Place.Home(ctx)) };
                }).ToList(),
            });
        }
        // (0.3.64) To Do and the Calendar are one place, To Do & Calendar (the web's 2.99.112): the calendar with To Do
        // beside it, in the Calendar's place, To Do's count on it
        list.Add(new NavEntry { Key = "calendar", Title = CalendarScreen.PlaceName, Icon = SymbolRegular.CalendarLtr24, Tint = Red, Badge = todo, BadgeLabel = todo == 1 ? "1 thing to do" : $"{todo} things to do", Go = () => GoPlace(Place.Calendar), Prepare = Ready(Place.Calendar) });
        list.Add(new NavEntry { Key = "grades", Title = "Grades", Icon = SymbolRegular.DataBarVertical24, Tint = Purple, Go = () => GoPlace(Place.Grades), Prepare = Ready(Place.Grades), Spot = TourSpot.GradesRow });
        list.Add(new NavEntry { Key = "notifications", Title = "Notifications", Icon = SymbolRegular.Alert24, Tint = Orange, Badge = notes, BadgeLabel = notes == 1 ? "1 new notification" : $"{notes} new notifications", Go = () => GoPlace(Place.Notifications), Prepare = Ready(Place.Notifications) });
        list.Add(new NavEntry { Key = "inbox", Title = "Inbox", Icon = SymbolRegular.Mail24, Tint = Teal, Badge = mail, BadgeLabel = mail == 1 ? "1 unread message" : $"{mail} unread messages", Go = () => GoPlace(Place.Inbox), Prepare = Ready(Place.Inbox) });
        list.Add(new NavEntry { Key = "tools", Title = "Tools", Icon = SymbolRegular.Toolbox24, Tint = Gray, Go = () => GoPlace(Place.Tools), Prepare = Ready(Place.Tools), Spot = TourSpot.ToolsRow });
        // (the Mac's: right under Tools, every tool the school provides in the courses — Canvas's, so not on Brightspace)
        if (!engine.OnBrightspace)
            list.Add(new NavEntry { Key = "externaltools", Title = "External tools", Icon = SymbolRegular.PuzzlePiece24, Tint = Orchid, Go = () => GoPlace(Place.ExternalTools), Prepare = Ready(Place.ExternalTools) });
        // (what the school added to Canvas's own navigation — History, its tools, Help —, under Simpl's own places as the
        //  extension's sidebar has it; nothing when it adds nothing)
        list.AddRange(MoreFromCanvas.Entries(more, it => { ClosePane(); MoreFromCanvas.Open(engine, it, window); }));
        ShadePlaces(list);
        foreach (var e in list) Apart(e);
        if (redraw) nav.Set(list, SelectedKey(engine.Nav.Current.Place));
        else nav.Show(list, SelectedKey(engine.Nav.Current.Place));
        foreach (var ctx in toRead) _ = engine.LoadSections(ctx);
    }

    /// <summary>More from Canvas read again, at start and whenever what the screens show may have changed (quick: the
    /// page's menu is read as it is, a tool's picture drawn once); the pane's rows are built again only if what they show
    /// changed.</summary>
    private async Task LoadMore()
    {
        try
        {
            var read = await engine.Call<MoreNav>("moreFromCanvas");
            if (disposed) return;
            more = read;
            BuildPane();
            // (a picture run says what the section listed, for the screenshot suite's checks)
            if (Shot.Asked) Log.Write($"more from canvas: {string.Join(", ", read.Items.Select(i => i.Label + (MoreFromCanvas.Picture(i) != null ? " (picture)" : "")))} ({read.From})");
        }
        catch { /* the section stays as it was */ }
        MoreAsked();
    }

    /// <summary>The screenshot suite: --open more brings the section into sight once it is read; --open more:history,
    /// more:help, more:tool presses that item's row too, as a click does.</summary>
    private async void MoreAsked()
    {
        // (a narrow window's pane too, opened over the page for the picture by --pane-open; the compact rail's, which names
        //  none of it, opened over the page for it as a click on its button does)
        if (disposed || (narrow && !Launch.Flag("pane-open")) || !MoreFromCanvas.Shown(more) || Launch.Take("more") is not { } asked) return;
        // (once the first screen is up and the pane has marked its row — which scrolls that row into sight —, as a
        //  student's press comes after; the section can be read before the first screen shows. And once WPF-UI's styles
        //  are in their one dictionary: put in place, they lay the pane out afresh at its top — on a slow runner that came
        //  just after the scroll, and the picture showed the pane's first rows. The picture waits for the scroll.)
        Shot.Began();
        try
        {
            for (var i = 0; i < 60 && current == null; i++) await Task.Delay(250);
            await Task.Delay(1200);
            for (var i = 0; i < 50 && FlatResources.Copying; i++) await Task.Delay(100);
            // (a narrow window's pane, or the rail's: once it is open over the page and has slid in)
            if (compact && !paneOpen) OpenPane();
            for (var i = 0; i < 40 && (narrow || compact) && !paneOpen; i++) await Task.Delay(250);
            if (narrow || compact) await Task.Delay(600);
            if (disposed) return;
            // (scrolled, its item pressed, and the pane scrolled again over the next two seconds whenever something has laid
            //  it out afresh at its top meanwhile — the narrow pane's picture, and once Help's, showed its first rows; where
            //  it ended said for the suite's check)
            navScroll.ScrollToEnd();
            await Task.Delay(250);
            if (asked.TrimStart(':') is { Length: > 0 } kind && more!.Items.FirstOrDefault(i => i.Kind == kind) is { } it) nav.Press("more:" + it.Id);
            for (var i = 0; i < 8; i++)
            {
                if (disposed) return;
                if (navScroll.VerticalOffset < navScroll.ScrollableHeight - 1) navScroll.ScrollToEnd();
                await Task.Delay(250);
            }
            navScroll.UpdateLayout();
            Log.Write($"more from canvas: the pane scrolled to {navScroll.VerticalOffset:0} of {navScroll.ScrollableHeight:0}");
        }
        finally { Shot.Ended(); }
    }

    /// <summary>A row's place in a window of its own (its menu's Open in new window, Shift+click): every place row, its
    /// sections too — the place read back from the row's key.</summary>
    private void Apart(NavEntry e)
    {
        if (!e.Header && !e.Separator && PlaceOfKey(e.Key) is { } place) e.OpenApart = () => PlaceWindow.Open(engine, place);
        foreach (var c in e.Children ?? new List<NavEntry>()) Apart(c);
    }

    /// <summary>The place a pane row's key names (SelectedKey backwards): "grades", "courses/101", "courses/101:assignments".</summary>
    private static Place? PlaceOfKey(string key)
    {
        if (key.Length == 0) return null;
        if (key.StartsWith("courses/") || key.StartsWith("groups/"))
        {
            var at = key.IndexOf(':');
            return at < 0 ? Place.Home(key) : Place.Section(key[..at], key[(at + 1)..]);
        }
        return Engine.Engine.PlaceNamed(key);
    }

    private static string Initial(string s)
    {
        var m = System.Text.RegularExpressions.Regex.Match(s ?? "", @"^(?:[A-Za-z]{1,3}\d{2,4}[-_ :]+)?(?<rest>.*)$");
        var rest = m.Success ? m.Groups["rest"].Value : s ?? "";
        var c = rest.FirstOrDefault(char.IsLetter);
        if (c == default) c = (s ?? "").FirstOrDefault(char.IsLetterOrDigit);
        return c != default ? char.ToUpperInvariant(c).ToString() : "•";
    }

    private static string? SelectedKey(Place p) => p.Kind switch
    {
        PlaceKind.Home => p.Ctx,
        PlaceKind.Section => $"{p.Ctx}:{p.Arg}",
        PlaceKind.Search => null,
        _ => p.Kind.ToString().ToLowerInvariant(),
    };

    /// <summary>A screen's line under its title with the parts the breadcrumb already says taken out (parts are " · "
    /// apart); null when nothing else is left.</summary>
    internal static string? WithoutCrumbs(string? subtitle, IEnumerable<string> crumbs)
    {
        if (string.IsNullOrEmpty(subtitle)) return subtitle;
        var said = crumbs.Where(c => c.Length > 0).ToHashSet(StringComparer.Ordinal);
        if (said.Count == 0) return subtitle;
        var parts = subtitle.Split(" · ").Where(p => !said.Contains(p.Trim())).ToList();
        return parts.Count == 0 ? null : string.Join(" · ", parts);
    }

    private void GoPlace(Place p)
    {
        ShowScreens(); // (0.3.122: a row of the pane brings Simpl's screens to the front again, over a tab)
        if (engine.Nav.Current.Place == p && engine.Nav.Current.Path.Count > 0) engine.PopToRoot();
        else engine.Go(p);
        ClosePane();
    }

    /// <summary>The pane shorter than this (a 1024×681 window, a 1366×768 laptop) keeps its foot compact, so the courses
    /// keep their room: Settings a gear beside the account's ⋯ instead of a row of its own, and the email and the school
    /// on one line.</summary>
    private const double CompactFootBelow = 760;

    private bool footCompact;

    /// <summary>The foot as compact as the pane's height asks (drawn again only when that changes); the compact rail's
    /// always has Settings and who is signed in as symbols, one over the other.</summary>
    private void FootFits()
    {
        var shorter = paneHolder.ActualHeight > 0 && paneHolder.ActualHeight < CompactFootBelow;
        if (shorter == footCompact) return;
        footCompact = shorter;
        footNav.Visibility = footCompact && !Rail ? Visibility.Collapsed : Visibility.Visible;
        if (accountDrawn != null) account.Content = AccountTile();
    }

    /// <summary>Who is signed in, at the pane's foot (the Mac's account bar): their name, the email they sign in with, and
    /// the school they are signed in to — said once, here — and a click opens the account menu. In a short pane
    /// (<see cref="FootFits"/>), the email and the school on one line and Settings a gear beside the ⋯.</summary>
    private FrameworkElement AccountTile()
    {
        var me = engine.Snapshot?.Me;
        var name = me?.Name ?? "Signed in";
        var school = engine.Snapshot?.Site is { Length: > 0 } site ? site : engine.Host;
        if (Rail) return RailAccount(name, school);
        // (0.3.84: Silent mode — no picture of anyone, the name in white, ⋯ in words)
        FrameworkElement avatar = silentLook ? new Border { Width = 0 } : K.Avatar(name, me?.Initials, me?.Avatar, 36);
        var nameText = K.Text(name, Ty.BodyStrong);
        if (silentLook) nameText.Foreground = Brushes.White;
        nameText.TextTrimming = TextTrimming.CharacterEllipsis;
        var words = K.V(0, nameText);
        var lines = new List<string>();
        if (me?.Email is { Length: > 0 } email) lines.Add(email);
        if (!lines.Contains(school, StringComparer.OrdinalIgnoreCase)) lines.Add(school);
        foreach (var line in footCompact ? new[] { string.Join(" · ", lines) } : lines.ToArray())
        {
            var t = K.Text(line, Ty.Caption, B.Text2);
            t.TextTrimming = TextTrimming.CharacterEllipsis;
            words.Children.Add(t);
        }
        words.VerticalAlignment = VerticalAlignment.Center;
        // (the ⋯ that says the tile opens a menu: what the tour's last step lights, alone — where Report a bug is)
        var more = new Border { Width = 28, Height = 28, Child = silentLook ? K.Text("⋯", Ty.BodyStrong, B.Text) : K.Icon(SymbolRegular.MoreHorizontal20, 16, B.Text2), VerticalAlignment = VerticalAlignment.Center };
        more.Mark(TourSpot.AccountMenu);
        var grid = K.Columns("auto, *, auto", avatar.Col(0), words.Margin(silentLook ? 4 : 12, 0, 4, 0).Col(1), more.Col(2));
        Button? tile = null;
        tile = K.Subtle(grid, () => AccountMenu(tile!), new Thickness(10, 8, 10, 8), 6);
        tile.Margin = new Thickness(4, 0, 4, 0);
        tile.ToolTip = string.Join("\n", lines.Prepend(name));
        System.Windows.Automation.AutomationProperties.SetName(tile, $"{string.Join(", ", lines.Prepend(name))}, account menu");
        accountTile = tile;
        tile.Mark(TourSpot.Account);
        if (!footCompact) return tile;
        // (a short pane: Settings as a gear at the account's right, the row it had given back to the courses)
        var gear = K.IconButton(SymbolRegular.Settings24, () => { ClosePane(); window.OpenSettings(); }, "Settings (Ctrl+,)", 16, 36);
        gear.Height = 36;
        gear.VerticalAlignment = VerticalAlignment.Center;
        System.Windows.Automation.AutomationProperties.SetName(gear, "Settings");
        tile.Margin = new Thickness(4, 0, 0, 0);
        return K.Columns("*, auto", tile.Col(0), gear.Margin(2, 0, 6, 0).Col(1));
    }

    private Button? accountTile;

    /// <summary>Who is signed in, at the compact rail's foot: their picture (in Silent mode, a symbol — no picture of
    /// anyone), their name, email and school its tooltip, a click the account menu, as the whole pane's tile.</summary>
    private FrameworkElement RailAccount(string name, string school)
    {
        var me = engine.Snapshot?.Me;
        var lines = new List<string> { name };
        if (me?.Email is { Length: > 0 } email) lines.Add(email);
        if (!lines.Contains(school, StringComparer.OrdinalIgnoreCase)) lines.Add(school);
        FrameworkElement face = silentLook ? K.Icon(SymbolRegular.Person24, 16, B.Text) : K.Avatar(name, me?.Initials, me?.Avatar, 26);
        face.HorizontalAlignment = HorizontalAlignment.Center;
        face.VerticalAlignment = VerticalAlignment.Center;
        Button? tile = null;
        tile = K.Subtle(face, () => AccountMenu(tile!), new Thickness(0), 4);
        tile.Width = 40;
        tile.Height = 40;
        tile.HorizontalContentAlignment = HorizontalAlignment.Center;
        tile.HorizontalAlignment = HorizontalAlignment.Left;
        tile.Margin = new Thickness(4, 0, 4, 0);
        tile.ToolTip = string.Join("\n", lines);
        System.Windows.Automation.AutomationProperties.SetName(tile, $"{string.Join(", ", lines)}, account menu");
        accountTile = tile;
        tile.Mark(TourSpot.Account);
        tile.Mark(TourSpot.AccountMenu);
        return tile;
    }

    /// <summary>The account menu (the Mac's ⋯ by your name), over the account bar, in Windows 11's sentence case:
    /// Settings…, Take the tour, the school's profile and settings, Report a bug…, Sign out…, and Quit Simpl (closing the
    /// window only puts Simpl in the notification area).</summary>
    private void AccountMenu(FrameworkElement at)
    {
        var menu = new ContextMenu { PlacementTarget = at, Placement = System.Windows.Controls.Primitives.PlacementMode.Top, MinWidth = 260 };
        MenuItem Item(string text, SymbolRegular icon, Action act)
        {
            var mi = new MenuItem { Header = text, Icon = new SymbolIcon { Symbol = icon } };
            mi.Click += (_, _) => act();
            return mi;
        }
        menu.Items.Add(Item("Settings…", SymbolRegular.Settings24, window.OpenSettings));
        // (0.3.31) the theme, the photos and the courses' colours, over the window itself
        menu.Items.Add(Item("Appearance…", SymbolRegular.PaintBrush24, () => { ClosePane(); window.StartAppearance(); }));
        // (0.3.86) Silent mode from any screen, and the way out of it off the Dashboard (the web's 2.99.127)
        menu.Items.Add(Item(SilentMode.On ? "Exit Silent mode" : "Silent mode", SymbolRegular.WeatherMoon24, () => SilentMode.Set(!SilentMode.On)));
        menu.Items.Add(Item("Take the tour", SymbolRegular.Map24, window.StartTour));
        // (0.3.114) no What's new here (Settings has it); the school's own profile and settings a press away
        menu.Items.Add(new Separator());
        menu.Items.Add(Item($"{engine.LmsName} profile", SymbolRegular.Person24, () => engine.OpenWebScreen("/profile", "Profile")));
        if (!engine.OnBrightspace)
        {
            menu.Items.Add(Item($"{engine.LmsName} settings", SymbolRegular.Settings24, () => engine.OpenWebScreen("/profile/settings", $"{engine.LmsName} settings")));
            menu.Items.Add(Item("Notification settings", SymbolRegular.Alert24, () => engine.OpenWebScreen("/profile/communication", "Notification settings")));
        }
        menu.Items.Add(new Separator());
        menu.Items.Add(Item("Report a bug…", SymbolRegular.Bug24, () => Engine.Engine.OpenExternally(new Uri("https://simplcourses.com/report/"))));
        menu.Items.Add(new Separator());
        menu.Items.Add(Item("Sign out…", SymbolRegular.SignOut24, () => Dialogs.Confirm(window, $"Sign out of {engine.LmsName} on this PC?",
            $"Your {engine.LmsName} session and any saved sign-in are cleared; settings stay.", "Sign out", engine.SignOut)));
        menu.Items.Add(Item("Quit Simpl", SymbolRegular.Power24, EraseAll.Quit));
        menu.Opened += (_, _) => menuUp = true;
        menu.Closed += (_, _) => { menuUp = false; if (paneOpen && openedByPointer && !paneHolder.IsMouseOver) hoverShut.Start(); };
        menu.IsOpen = true;
    }

    /// <summary>A press anywhere in the window: the quick look (0.3.64) and the screen's own panel fold back when it is
    /// outside them.</summary>
    public void Pressed(MouseButtonEventArgs e)
    {
        WorkPreview.Pressed(e);
        current?.Pressed(e);
    }

    /// <summary>The floating search, over the page (the window puts it among its layers).</summary>
    public FrameworkElement SearchLayer => palette.Layer;

    /// <summary>Search (Ctrl+F, the pane's box, the title bar's Search on a narrow window): the floating search, what it
    /// held chosen to type over.</summary>
    public void FocusSearch()
    {
        if (paneOpen) ClosePane();
        palette.Show(selectAll: true);
    }

    /// <summary>Ctrl+1 to Ctrl+4 while the search is up: one of its kinds searched in (else the pane's places).</summary>
    public bool SearchScopeKey(int index) => palette.ScopeKey(index);

    /// <summary>The search box's place at the pane's head.</summary>
    private static readonly Thickness SearchAtHead = new(16, 12, 16, 12);

    /// <summary>
    /// The pane's picture (a theme's scene, or a photo of the student's) kept faint behind the pane's words — at about a
    /// sixth of its strength behind the rows and the foot — and whole only in the room the rows leave empty above the
    /// foot, so its lines never cross a label (one mask, moved as the rows grow, fold or scroll).
    /// </summary>
    private void MaskScene()
    {
        if (paneScene.Content == null || Appearance.Plain("side")) { paneScene.OpacityMask = null; sceneMasked = null; return; } // (0.3.59: a photo with its Ink off is whole)
        var h = paneHolder.ActualHeight;
        if (h < 1 || !paneScene.IsVisible) return;
        double rows, footTop;
        try
        {
            rows = Math.Min(nav.TranslatePoint(new Point(0, nav.ActualHeight), paneScene).Y, navScroll.TranslatePoint(new Point(0, navScroll.ActualHeight), paneScene).Y);
            footTop = foot.TranslatePoint(new Point(0, 0), paneScene).Y;
        }
        catch (InvalidOperationException) { return; }
        rows = Math.Clamp(Math.Round(rows), 0, h);
        footTop = Math.Clamp(Math.Round(footTop), rows, h);
        if (sceneMasked is { } was && was == (rows, footTop) && paneScene.OpacityMask != null) return;
        sceneMasked = (rows, footTop);
        const double faint = 0.15, ramp = 32;
        var mask = new LinearGradientBrush { MappingMode = BrushMappingMode.Absolute, StartPoint = new Point(0, 0), EndPoint = new Point(0, h) };
        void Stop(double y, double a) => mask.GradientStops.Add(new GradientStop(Color.FromArgb((byte)Math.Round(a * 255), 0, 0, 0), Math.Clamp(y / h, 0, 1)));
        Stop(0, faint);
        // (room enough under the rows for the picture to show: whole there, fading in below the last row and out above
        //  the foot; else faint all through)
        var start = rows + 8;
        if (footTop - start > 2 * ramp)
        {
            Stop(start, faint);
            Stop(start + ramp, 1);
            Stop(footTop - ramp / 2, 1);
            Stop(footTop, faint);
        }
        Stop(h, faint);
        mask.Freeze();
        paneScene.OpacityMask = mask;
    }

    // ---- the page ----

    /// <summary>The title (a breadcrumb: the place, then what is opened on it — each part but the last goes back to it),
    /// the line under it, and the screen's own commands.</summary>
    private void Header()
    {
        if (current == null) return;
        // (0.3.84) a page with no header of its own (the Dashboard's Silent mode): the header goes and the page is drawn
        //  edge to edge — and, while it is the Dashboard's, the pane and the title bar take Silent mode's look
        header.Visibility = current.Bare ? Visibility.Collapsed : front != null ? Visibility.Hidden : Visibility.Visible;
        strip.SimplTitle(current.Title);
        Remount();
        SilentLook(SilentMode.Shown, current is DashboardScreen { Silent: true } && engine.Nav.Current.Path.Count == 0);
        var loc = engine.Nav.Current;
        var crumbs = new List<(string Title, Action? Go)>();
        if (loc.Path.Count > 0)
        {
            var root = ScreenFactory.TitleOf(engine, loc.Place);
            crumbs.Add((root, () => engine.PopToRoot()));
            for (var i = 0; i < loc.Path.Count - 1; i++)
            {
                var n = i + 1;
                var r = loc.Path[i];
                var t = CrumbTitle(r);
                crumbs.Add((t, () => engine.SetPath(loc.Path.Take(n).ToList())));
            }
        }
        foreach (var (t, go) in current.Before) crumbs.Add((t, go));
        crumbs.Add((current.Title, null));
        // (the line under the title never names again what the breadcrumb already does: "Discussion", not "Discussion ·
        //  F26-MATH 021 20" under "F26-MATH 021 20 ›")
        var subtitle = WithoutCrumbs(current.Subtitle, crumbs.Take(crumbs.Count - 1).Select(c => c.Title));
        var commands = current.Commands;
        window.Title = current.Title == "Dashboard" ? "Simpl" : $"{current.Title} – Simpl";
        // (the same screen with the same words, the same steps under it and the same commands: drawn already — kept, its
        // buttons with it; a screen that makes its commands anew each time is drawn again each time)
        var words = string.Join("\u001f", crumbs.Select(c => (c.Go != null ? ">" : "") + c.Title).Concat(loc.Path.Select(r => r.ToString())).Append(subtitle ?? "").Append(current.TitleColor?.ToString() ?? ""));
        (Screen Screen, string Words, FrameworkElement? Commands) drawn = (current, words, commands);
        if (headerDrawn is { } was && was.Equals(drawn)) return;
        headerDrawn = drawn;
        // (a page opened on a place — a discussion, an assignment, a course's own Grades — has the way back to it as a
        //  breadcrumb on a line of its own, sharing it with the commands, and its title under it with the header's whole
        //  width: beside the commands, a long title wrapped to three lines and was cut, and the course in the breadcrumb
        //  shrank to a bare "…". A place's own page keeps its title beside its commands, on one line)
        var steps = new List<(FrameworkElement Step, string Title, Action Go)>();
        FrameworkElement? titleText = null;
        for (var i = 0; i < crumbs.Count; i++)
        {
            var (title, go) = crumbs[i];
            var last = i == crumbs.Count - 1;
            if (go != null && !last)
            {
                // (each step cut short with "…" when the line is too narrow for all of them, its whole name its tooltip)
                var name = K.Text(title, Ty.Body, B.Text2);
                TipWhenCut(name);
                var b = K.Subtle(name, go, new Thickness(4, 3, 4, 3));
                b.Cursor = Cursors.Hand;
                b.VerticalAlignment = VerticalAlignment.Center;
                System.Windows.Automation.AutomationProperties.SetName(b, $"Back to {title}");
                steps.Add((b, title, go));
            }
            else
            {
                var t = current.TitleLines > 1 ? K.Wrapped(title, Ty.Title, B.Text, current.TitleLines) : K.Text(title, Ty.Title, B.Text);
                TipWhenCut(t);
                titleText = t;
            }
        }
        titleText ??= K.Text(current.Title, Ty.Title);
        var stack = K.V(2);
        if (steps.Count > 0)
        {
            // (a page of a course's: the square in its colour at the breadcrumb's start, never between its parts)
            Border? lead = current.TitleColor is { } tint
                ? new Border { Width = 10, Height = 10, CornerRadius = new CornerRadius(3), Background = K.Brush(tint), VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 4, 0) }
                : null;
            titleHost.Content = new CrumbLine(lead, steps, null, small: true) { MinHeight = 32 };
            commandsHost.VerticalAlignment = VerticalAlignment.Center;
            stack.Children.Add(titleText.Margin(0, 6, 0, 0));
            belowHost.Content = stack;
            belowHost.Visibility = Visibility.Visible;
        }
        else
        {
            // (a page of a course's: a square in its colour beside the title's first line, as the Mac's headings have —
            //  the page's course at a glance, the colour of its card and its square in the pane)
            Border? square = current.TitleColor is { } tint
                ? new Border { Width = 14, Height = 14, CornerRadius = new CornerRadius(4), Background = K.Brush(tint), VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, 11, 10, 0) }
                : null;
            stack.Children.Add(new CrumbLine(square, steps, titleText));
            titleHost.Content = stack;
            belowHost.Content = null;
            belowHost.Visibility = Visibility.Collapsed;
            // (a title that may wrap keeps the commands at the top right, beside its first line)
            commandsHost.VerticalAlignment = current.TitleLines > 1 ? VerticalAlignment.Top : VerticalAlignment.Center;
        }
        if (subtitle is { Length: > 0 } sub) stack.Children.Add(K.Text(sub, Ty.Body, B.Text2));
        commandsHost.Content = commands;
        HeaderWidth();
    }

    /// <summary>The title's whole words as its tooltip, while it is cut short (too long for the header beside the
    /// commands); none while it all shows.</summary>
    private static void TipWhenCut(TextBlock t)
    {
        t.SizeChanged += (_, _) =>
        {
            if (t.ActualWidth <= 0) return;
            var face = new Typeface(t.FontFamily, t.FontStyle, t.FontWeight, t.FontStretch);
            var full = new FormattedText(t.Text, System.Globalization.CultureInfo.CurrentUICulture, t.FlowDirection, face, t.FontSize, Brushes.Black, VisualTreeHelper.GetDpi(t).PixelsPerDip);
            if (t.TextWrapping != TextWrapping.NoWrap) full.MaxTextWidth = t.ActualWidth;
            var cut = t.TextWrapping == TextWrapping.NoWrap ? full.Width > t.ActualWidth + 0.5 : full.Height > t.ActualHeight + 1;
            t.ToolTip = cut ? t.Text : null;
        };
    }

    private double ContentWidth => Math.Max(200, page.ActualWidth - 80);

    /// <summary>The window's width, the pane's and the page's together: what the Dashboard's counters follow.</summary>
    private double WindowActualWidth => window.ActualWidth;

    private void Widths()
    {
        PageWidths();
        header.Margin = page.ActualWidth < 560 ? new Thickness(20, 4, 20, 16) : new Thickness(40, 4, 40, 20);
        HeaderWidth();
    }

    /// <summary>The heading as wide as the screen's content where the screen keeps that to a width of its own, so the
    /// commands at its right line up with the content's right edge, not the window's.</summary>
    private void HeaderWidth()
    {
        // (a width, not a greatest width: a heading held to the left is otherwise only as wide as its words, and the
        //  commands would follow the title rather than end where the content does)
        var w = current?.HeaderWidth;
        header.MaxWidth = double.PositiveInfinity;
        if (w is { } x && x > 0)
        {
            var room = page.ActualWidth - header.Margin.Left - header.Margin.Right;
            header.Width = room > 0 ? Math.Min(x, room) : x;
            header.HorizontalAlignment = HorizontalAlignment.Left;
        }
        else
        {
            header.Width = double.NaN;
            header.HorizontalAlignment = HorizontalAlignment.Stretch;
        }
    }

    /// <summary>The room under a page that scrolls with the shell.</summary>
    private double Foot => page.ActualWidth < 560 ? 32 : 40;

    public bool Escape()
    {
        if (palette.Escape()) return true;
        if (paneOpen) { ClosePane(); return true; }
        if (WorkPreview.IsOpen) { WorkPreview.Close(); return true; }
        if (front != null) return false; // (a tab in front: Escape is its page's)
        return current?.Escape() == true;
    }

    /// <summary>A sheet over the window: a page's own web view (a window of its own) steps aside meanwhile.</summary>
    public void SheetOpen(bool open)
    {
        if (sheetOpen == open) return;
        sheetOpen = open;
        CoverPages();
    }

    // ---- the pane's three ways: whole, the compact rail, folded away ----

    /// <summary>The pane is the compact rail now: the window between <see cref="NarrowBelow"/> and
    /// <see cref="CompactBelow"/> wide, the whole pane not opened over the page.</summary>
    private bool Rail => compact && !paneOpen;

    /// <summary>
    /// The pane as wide as the window lets it be, as WinUI's NavigationView (Auto) is: whole from 1200 wide; below that
    /// the compact rail, its symbols, counts and courses' squares (its button opening the whole pane over the page); below
    /// 880 folded away behind the title bar's button. Laid out again only when the way changes.
    /// </summary>
    public void WindowWidth(double w)
    {
        lastWidth = w;
        var n = w < NarrowBelow;
        var c = !n && (w < CompactBelow || railChosen); // (0.3.114: or folded to the rail by the title bar's button)
        if (n == narrow && c == compact && laidOut) return;
        laidOut = true;
        // (the pane open over the page closes at once: it is laid out afresh for the new width)
        if (paneOpen)
        {
            paneOpen = false;
            scrim.Visibility = Visibility.Collapsed;
            CoverPages();
        }
        narrow = n;
        compact = c;
        ColumnDefinitions[0].Width = new GridLength(narrow ? 0 : compact ? RailWidth : PaneWidth);
        InColumn();
        Grid.SetColumn(page, narrow ? 0 : 1);
        Grid.SetColumnSpan(page, narrow ? 2 : 1);
        Grid.SetColumn(toast, narrow ? 0 : 1);
        Grid.SetColumnSpan(toast, narrow ? 2 : 1);
        Grid.SetColumn(previewLayer, narrow ? 0 : 1);
        Grid.SetColumnSpan(previewLayer, narrow ? 2 : 1);
        Panel.SetZIndex(paneHolder, narrow || compact ? 10 : 0);
        Panel.SetZIndex(scrim, 9);
        PaneLook();
        // (a picture run says which, for the screenshot suite's checks)
        if (Shot.Asked || Launch.IsDevelopment) Log.Write($"pane: {(narrow ? "folded away" : compact ? "the compact rail" : "whole")} ({w:0} wide)");
    }

    /// <summary>The pane has been laid out for a width once.</summary>
    private bool laidOut;

    /// <summary>The pane back where it lives while it is not open over the page: its column (whole, or the rail), or —
    /// a narrow window — folded away at the window's left, ready to slide over the page.</summary>
    private void InColumn()
    {
        paneHolder.RenderTransform = Transform.Identity;
        Grid.SetColumn(paneHolder, 0);
        Grid.SetColumnSpan(paneHolder, narrow ? 2 : 1);
        paneHolder.HorizontalAlignment = narrow ? HorizontalAlignment.Left : HorizontalAlignment.Stretch;
        paneHolder.Width = narrow ? PaneWidth : double.NaN;
        paneHolder.Visibility = narrow ? Visibility.Collapsed : Visibility.Visible;
        Chrome(over: false);
    }

    /// <summary>The flyout's ground, line and shadow while the pane is open over the page; none in its column.</summary>
    private void Chrome(bool over)
    {
        if (over)
        {
            paneHolder.Stroke(B.FlyoutStroke);
            paneHolder.BorderThickness = new Thickness(0, 1, 1, 0);
            paneHolder.CornerRadius = new CornerRadius(0, 8, 0, 0);
            paneHolder.Effect = K.Shadow(32, 0, 0.28);
        }
        else
        {
            paneHolder.BorderThickness = new Thickness(0);
            paneHolder.CornerRadius = new CornerRadius(0);
            paneHolder.Effect = null;
        }
        PaneGround(); // (0.3.84: black in Silent mode)
    }

    /// <summary>The pane's rows, head and foot drawn for the way it is now: the rail's symbols, or the whole pane's names.</summary>
    private void PaneLook()
    {
        var rail = Rail;
        nav.Compact = rail;
        footNav.Compact = rail;
        HeadShown();
        // (the rail scrolls by the wheel, its bar out of the way of its 40-wide rows)
        navScroll.VerticalScrollBarVisibility = rail ? ScrollBarVisibility.Hidden : ScrollBarVisibility.Auto;
        footNav.Visibility = footCompact && !rail ? Visibility.Collapsed : Visibility.Visible;
        footNav.Set(FootEntries(), null);
        accountDrawn = null;
        BuildPane();
        sceneMasked = null;
        MaskScene();
    }

    public void TogglePane() { if (paneOpen) ClosePane(); else OpenPane(); }

    /// <summary>(0.3.114) The title bar's pane button: a narrow window's pane over the page, as before; otherwise the pane
    /// folded to its rail of symbols, or back to the whole pane (a window too narrow for the whole pane keeps the rail,
    /// the button opening the pane over the page).</summary>
    public void PaneButton()
    {
        if (narrow || (compact && !railChosen)) { TogglePane(); return; }
        railChosen = !railChosen;
        Prefs.Set("paneRail", railChosen ? true : null);
        laidOut = false;
        WindowWidth(lastWidth);
        if (Shot.Asked || Launch.IsDevelopment) Log.Write($"pane: {(railChosen ? "folded to the rail by its button" : "whole again by its button")}");
    }

    /// <summary>The pane is folded to the rail by the title bar's button (for the button's tooltip).</summary>
    public bool RailChosen => railChosen;

    /// <summary>The whole pane over the page (the title bar's button on a narrow window, the rail's own): it slides in
    /// from the left — out of the rail, which it covers — on the flyout's ground, the page behind it taking a click to close it.</summary>
    private void OpenPane(bool byPointer = false)
    {
        if ((!narrow && !compact) || paneOpen) return;
        paneOpen = true;
        openedByPointer = byPointer;
        Grid.SetColumnSpan(paneHolder, 2);
        paneHolder.HorizontalAlignment = HorizontalAlignment.Left;
        paneHolder.Width = PaneWidth;
        paneHolder.Visibility = Visibility.Visible;
        Chrome(over: true);
        if (compact) PaneLook();
        // (opened by the pointer on the rail: no scrim — the page stays as it is, the pane folding when the pointer leaves)
        scrim.Visibility = byPointer ? Visibility.Collapsed : Visibility.Visible;
        CoverPages();
        var hidden = -(PaneWidth - (compact ? RailWidth : 0));
        if (Shot.Asked) Log.Write($"pane: opened over the page ({(compact ? "from the compact rail" : "folded away")})");
        var t = new TranslateTransform(hidden, 0);
        paneHolder.RenderTransform = t;
        Motion.FromTo(t, TranslateTransform.XProperty, hidden, 0, Motion.Medium, Motion.Decelerate);
    }

    /// <summary>The pane open over the page put away: it slides back the way it came, then is folded away again (a narrow
    /// window) or the rail again.</summary>
    private void ClosePane()
    {
        if (!paneOpen) return;
        paneOpen = false;
        openedByPointer = false;
        hoverShut.Stop();
        scrim.Visibility = Visibility.Collapsed;
        CoverPages();
        var hidden = -(PaneWidth - (compact ? RailWidth : 0));
        if (paneHolder.RenderTransform is TranslateTransform t)
            Motion.FromTo(t, TranslateTransform.XProperty, 0, hidden, Motion.Normal, Motion.Accelerate, 0, () => { if (!paneOpen) Closed(); });
        else Closed();

        void Closed()
        {
            InColumn();
            if (compact) PaneLook();
        }
    }

    private void Updates()
    {
        // (a picture asked for with the narrow window: the pane shown open)
        Loaded += async (_, _) =>
        {
            if ((narrow || compact) && Launch.Flag("pane-open")) OpenPane(byPointer: Launch.Flag("pane-hover")); // (--pane-hover: as the pointer on the rail opens it, no scrim)
            // (the screenshot suite: --search-bar presses a narrow window's Search, a moment before --open palette:… types)
            if (narrow && Launch.Flag("search-bar")) { await Task.Delay(2500); FocusSearch(); }
            // (the screenshot suite: --open menu shows the account menu once the window has settled)
            if (Launch.Get("open") == "menu") { await Task.Delay(3000); if (accountTile != null) AccountMenu(accountTile); }
        };
    }

    /// <summary>The search's commands (Ctrl+K).</summary>
    public void OpenCommands()
    {
        if (paneOpen) ClosePane();
        palette.OpenCommands();
    }

    public void Dispose()
    {
        disposed = true;
        CloseTabs();
        prefetch.Stop();
        live.Dispose();
        // (another school: History and Help go with the account they were read for)
        MoreFromCanvas.CloseAll();
        palette.Dispose();
        engine.PropertyChanged -= OnEngine;
        engine.PrepareRequested -= OnPrepare;
        FilePreview.Shared.PropertyChanged -= OnFile;
        foreach (var s in placeScreens.Values.Concat(routeScreens.Values).ToList()) Release(s);
        current = null;
    }
}
