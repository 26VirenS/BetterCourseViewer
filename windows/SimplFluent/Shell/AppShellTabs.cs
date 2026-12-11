using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using Simpl.Engine;
using Simpl.Kit;
using Simpl.Screens;
using Simpl.Shell.Tabs;
using Simpl.Support;
using Wpf.Ui.Controls;
using MenuItem = System.Windows.Controls.MenuItem;

namespace Simpl.Shell;

/// <summary>
/// (0.3.122) The main window's tabs (the Mac's AppTabs, 1.4.0–1.4.9): a tool, a page of the school's or another site's,
/// and a file of the school's open in a tab over the page, beside Simpl's own screens, instead of a window of their own;
/// and so do a quiz being taken, Knewton Alta, Macmillan, ALEKS, a tool of Simpl's, feedback and a rubric, instead of a
/// popup (<see cref="SheetTab"/>).
/// The tab bar shows only while a tab is open (<see cref="TabStrip"/>); the tab in front stands in the screens' place,
/// the others keep their state behind. Ctrl+W (or Ctrl+F4) closes the tab in front — never the window; Ctrl+Shift+T
/// opens again the last closed; Ctrl+Tab and Ctrl+Shift+Tab (Ctrl+PageDown, Ctrl+PageUp) go along them, Simpl's own
/// screens first. Ctrl and a click opens one behind. A row of the pane, or anything that opens one of Simpl's screens,
/// brings Simpl's screens to the front again. Closing the tab in front goes back to where it was opened from, when
/// nothing else was chosen meanwhile; else to the tab beside it.
/// </summary>
public sealed partial class AppShell
{
    private TabStrip strip = null!;
    /// <summary>Where the tab in front stands: over the header and the screen, in their place.</summary>
    private readonly Grid tabHost = new() { Visibility = Visibility.Collapsed };
    private readonly List<AppTab> tabs = new();
    /// <summary>The tab in front (null: Simpl's own screens).</summary>
    private AppTab? front;
    /// <summary>Where the tab in front was opened from (Simpl's screens, or a tab), while nothing else has been chosen.</summary>
    private (AppTab Tab, AppTab? From)? openedFrom;
    /// <summary>The tabs closed, each as it can be made again: Ctrl+Shift+T, the latest first.</summary>
    private readonly List<Func<AppTab?>> closedTabs = new();
    /// <summary>Something of Simpl's over the page (a sheet, the pane, the search): the pages, windows of their own, step
    /// aside meanwhile.</summary>
    private bool pagesCovered;

    /// <summary>The tabs opened, closed or brought forward, or the one in front changed what it can do (the title bar's
    /// Back, Forward and Refresh are its while it is a page's).</summary>
    public event Action? TabsChanged;

    /// <summary>The tab in front (null: Simpl's own screens).</summary>
    public AppTab? FrontTab => front;

    /// <summary>A tab is open.</summary>
    public bool HasTabs => tabs.Count > 0;

    /// <summary>The bar and the tabs' place, made with the page (its first row, over the header).</summary>
    private void BuildTabs()
    {
        strip = new TabStrip { Visibility = Visibility.Collapsed };
        strip.Chosen += t => Front(t);
        strip.CloseAsked += t => CloseTab(t, hold: true);
        strip.MenuAsked += TabMenu;
        page.Children.Add(strip.Row(0));
        page.Children.Add(tabHost.Row(1, 2));
        // (a file opened: a tab of its own, open from the click — while the window is in sight; else the preview window)
        FilePreview.Arrive = name =>
        {
            if (disposed || !window.IsVisible || window.WindowState == WindowState.Minimized) return null;
            var t = new FileTab(name);
            OpenTab(t, behind: MainWindow.TakeBehind());
            if (!window.IsActive) window.Activate();
            return t;
        };
        palette.Layer.IsVisibleChanged += (_, _) => CoverPages();
        // (0.3.123: a quiz, Knewton Alta, Macmillan, ALEKS, a tool, feedback, a rubric asked over the window, in sight: a
        //  tab of its own — behind, for Ctrl and a click)
        SheetHost.Tabs = (s, over) =>
        {
            // (--popups: the screenshot suite's pictures of the popups themselves — their sizes, moves and steps)
            if (disposed || over != window || !window.IsVisible || window.WindowState == WindowState.Minimized || Launch.Flag("popups")) return false;
            var tab = new SheetTab(s, window, t => CloseTab(t, force: true));
            s.BringForward = () => Front(tab);
            s.TabInFront = () => front == tab;
            OpenTab(tab, behind: MainWindow.TakeBehind());
            return true;
        };
    }

    /// <summary>A tool or a page in a tab (behind, for Ctrl and a click); false while the window is out of sight (the
    /// caller opens it in a window of its own).</summary>
    public bool OpenPage(ToolLaunch t, bool behind)
    {
        if (disposed || !window.IsVisible || window.WindowState == WindowState.Minimized) return false;
        OpenPage(new WebPage(engine, t, "tab"), behind, null);
        if (!window.IsActive) window.Activate();
        return true;
    }

    private void OpenPage(WebPage page, bool behind, AppTab? after)
    {
        WebTab? tab = null;
        // (a window the page asks for: a tab beside it — behind, for Ctrl and a click on the page's link)
        tab = new WebTab(page, asked => OpenPage(asked, behind: MainWindow.TakeBehind(), after: tab));
        OpenTab(tab, behind, after);
    }

    /// <summary>A tab opened beside the one in front (or <paramref name="after"/>), and brought to the front unless
    /// <paramref name="behind"/>.</summary>
    private void OpenTab(AppTab tab, bool behind, AppTab? after = null)
    {
        var at = after != null && tabs.Contains(after) ? tabs.IndexOf(after) + 1 : front != null ? tabs.IndexOf(front) + 1 : tabs.Count;
        tabs.Insert(at, tab);
        tab.View.Visibility = Visibility.Hidden;
        tabHost.Children.Add(tab.View);
        tab.Changed += () => TabChanged(tab);
        if (tab is WebTab w) w.PoppedOut += () => CloseTab(w, remember: false);
        strip.Add(tab, at);
        strip.Visibility = Visibility.Visible;
        Log.Write($"tabs: {Kind(tab)} opened{(behind ? " behind" : "")} ({tabs.Count} open)");
        if (behind) { TabsChanged?.Invoke(); return; }
        var from = front;
        Front(tab);
        openedFrom = (tab, from);
    }

    private static string Kind(AppTab t) => t switch
    {
        FileTab => "a file",
        SheetTab { Sheet.Tab: { } k } => k switch { "alta" => "Knewton Alta", "look" => "a publisher's assignment", "feedback" => "feedback", "rubric" => "a rubric", _ => "a " + k },
        _ => "a page",
    };

    private void TabChanged(AppTab tab)
    {
        strip.Changed(tab);
        if (tab != front) return;
        // (a file's tab with its file in: a web view now, out of sight under a popup)
        Shows();
        TabsChanged?.Invoke();
    }

    /// <summary>A tab brought to the front (null: Simpl's own screens): it stands in the screens' place, the others hidden
    /// with their state.</summary>
    private void Front(AppTab? tab)
    {
        if (tab != null && !tabs.Contains(tab)) return;
        openedFrom = null;
        var changed = tab != front;
        front = tab;
        foreach (var t in tabs) t.View.Visibility = t == tab ? Visibility.Visible : Visibility.Hidden;
        Shows();
        strip.Front(tab);
        if (tab != null && changed) Dispatcher.BeginInvoke(() => { if (front == tab) tab.Shown(); }, DispatcherPriority.Input);
        TabsChanged?.Invoke();
    }

    /// <summary>What shows in the page: the tab in front (out of sight while something of Simpl's is over it — it is a
    /// window of its own), or the header and the screen.</summary>
    private void Shows()
    {
        var tab = front != null;
        // (0.3.123: a tab of Simpl's own — a quiz, a rubric — stays in sight under the popup: it can be drawn over)
        tabHost.Visibility = !tab ? Visibility.Collapsed : pagesCovered && front!.Windowed ? Visibility.Hidden : Visibility.Visible;
        header.Visibility = current?.Bare == true ? Visibility.Collapsed : tab ? Visibility.Hidden : Visibility.Visible;
        deck.Visibility = tab ? Visibility.Hidden : Visibility.Visible;
    }

    /// <summary>Simpl's own screens brought to the front (a row of the pane, a screen opened).</summary>
    public void ShowScreens()
    {
        if (front != null) Front(null);
    }

    /// <summary>A tab closed (its × or the middle button: the others keep their width a moment, <paramref name="hold"/>);
    /// kept to be opened again (Ctrl+Shift+T) unless it moved to a window of its own. (0.3.123) One that asks first (a
    /// quiz's attempt) is asked, and closes itself if so — <paramref name="force"/>: it has.</summary>
    public void CloseTab(AppTab tab, bool hold = false, bool remember = true, bool force = false)
    {
        var i = tabs.IndexOf(tab);
        if (i < 0) return;
        if (!force && !tab.MayClose()) { if (tab != front) Front(tab); return; }
        if (remember && tab.Again() is { } again)
        {
            closedTabs.Insert(0, again);
            if (closedTabs.Count > 20) closedTabs.RemoveAt(closedTabs.Count - 1);
        }
        var back = openedFrom is { } o && o.Tab == tab ? o.From : null;
        var wentBack = openedFrom is { } o2 && o2.Tab == tab;
        tabs.RemoveAt(i);
        tabHost.Children.Remove(tab.View);
        strip.Remove(tab, hold);
        tab.Close();
        Log.Write($"tabs: {Kind(tab)} closed ({tabs.Count} open)");
        if (tabs.Count == 0) strip.Visibility = Visibility.Collapsed;
        if (tab == front)
        {
            // (back to where it was opened from, nothing chosen since; else the tab that took its place, or the one before)
            AppTab? next = wentBack && (back == null || tabs.Contains(back)) ? back : tabs.Count == 0 ? null : tabs[Math.Min(i, tabs.Count - 1)];
            front = null;
            Front(next);
        }
        else TabsChanged?.Invoke();
    }

    /// <summary>Ctrl+W, Ctrl+F4: the tab in front closed (Simpl's own screens never close, nor the window).</summary>
    public void CloseFrontTab()
    {
        if (front != null) CloseTab(front);
    }

    /// <summary>Ctrl+Shift+T: the last tab closed, opened again.</summary>
    public void ReopenTab()
    {
        while (closedTabs.Count > 0)
        {
            var again = closedTabs[0];
            closedTabs.RemoveAt(0);
            if (again() is { } t) { OpenTab(t, behind: false); return; }
        }
        System.Media.SystemSounds.Beep.Play();
    }

    /// <summary>Ctrl+Tab (+1), Ctrl+Shift+Tab (−1): the next tab along, Simpl's own screens first, round again.</summary>
    public void CycleTab(int by)
    {
        if (tabs.Count == 0) return;
        var all = new List<AppTab?> { null };
        all.AddRange(tabs);
        var at = front == null ? 0 : tabs.IndexOf(front) + 1;
        Front(all[((at + by) % all.Count + all.Count) % all.Count]);
    }

    /// <summary>A tab's menu: Close tab, Close other tabs, Reopen closed tab; a page's Open in new window, Open in browser
    /// and Copy link.</summary>
    private void TabMenu(AppTab tab, FrameworkElement from)
    {
        var menu = new ContextMenu { PlacementTarget = from, Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom, MinWidth = 220 };
        void Item(string text, SymbolRegular icon, Action act, bool enabled = true, string? keys = null)
        {
            var mi = new MenuItem { Header = text, Icon = new SymbolIcon { Symbol = icon }, IsEnabled = enabled, InputGestureText = keys ?? "" };
            mi.Click += (_, _) => act();
            menu.Items.Add(mi);
        }
        Item("Close tab", SymbolRegular.Dismiss24, () => CloseTab(tab), keys: "Ctrl+W");
        Item("Close other tabs", SymbolRegular.TabDesktopMultiple24, () => { foreach (var t in tabs.Where(t => t != tab).ToList()) CloseTab(t); }, tabs.Count > 1);
        Item("Reopen closed tab", SymbolRegular.ArrowUndo24, ReopenTab, closedTabs.Count > 0, "Ctrl+Shift+T");
        if (tab.Address is { } u)
        {
            menu.Items.Add(new Separator());
            if (tab.IsPage)
                Item("Open in new window", SymbolRegular.WindowNew24, () =>
                {
                    new WebWindow(u, tab.Title, window).Show();
                    CloseTab(tab, remember: false);
                });
            Item("Open in browser", SymbolRegular.Globe24, () => Engine.Engine.OpenExternally(u));
            Item("Copy link", SymbolRegular.Link24, () => { try { Clipboard.SetText(u.ToString()); } catch { /* the clipboard busy */ } });
        }
        menu.IsOpen = true;
    }

    /// <summary>A sheet, the pane or the search over the page: the pages (windows of their own, which nothing drawn here
    /// can go over) step aside meanwhile — the school's page on a screen, and the tab in front.</summary>
    private void CoverPages()
    {
        var over = sheetOpen || paneOpen || palette.IsOpen;
        WebScreen.SheetOver(over);
        if (over == pagesCovered) return;
        pagesCovered = over;
        Shows();
    }

    /// <summary>Every tab closed (another school, the window's shell let go).</summary>
    private void CloseTabs()
    {
        FilePreview.Arrive = null;
        SheetHost.Tabs = null;
        foreach (var t in tabs.ToList()) t.Close();
        tabs.Clear();
        closedTabs.Clear();
        tabHost.Children.Clear();
        front = null;
    }
}
