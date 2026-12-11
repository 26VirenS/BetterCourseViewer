using System.Windows;
using System.Windows.Controls;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;
using Simpl.Engine;
using Simpl.Kit;
using Simpl.Support;

namespace Simpl.Shell;

/// <summary>
/// A tool, or a page of the school's own or another site's, signed in as the app is (the engine's web data): what a web
/// window shows (Shell/WebWindow.cs) and (0.3.122) what a page's tab shows (Shell/Tabs). An external tool opens by the
/// school's one-time launch (the engine's toolLaunch, as the Mac's window asks it): the tool alone, not inside a second
/// copy of the school's page — the school's own page for it only when the launch cannot be had. A tool that will not open
/// says why in its place, with Try again — and so does a page that will not load (its navigation failed, or its process
/// stopped): Simpl's own failure in its place (Kit/WebFailure.cs), with Try again and Open in browser, never the web
/// view's own error page. A window the page opens (window.open, a link to a new window) is handed to the host
/// (<see cref="WindowAsked"/>) as another of these, its page in light too and the page that opened it still its opener.
/// The host draws round it what it has: its Back, Forward and Refresh, its title, the line while it loads.
/// </summary>
public sealed class WebPage : Grid
{
    private sealed class LaunchAnswer
    {
        public string Url { get; set; } = "";
        public string? Name { get; set; }
        /// <summary>False when the school would not give the tool's one-time launch and the address is its own page for it.</summary>
        public bool Sessionless { get; set; } = true;
    }

    private static readonly List<WeakReference<WebPage>> All = new();

    /// <summary>
    /// The page, on the white a browser gives a page that sets no background of its own: many tools and plain pages set
    /// none, and their default black text cannot be read on a dark window. The page is told the student prefers light,
    /// too (<see cref="LightPages"/>), so a tool with a dark look of its own does not take it up. (It shows only once the
    /// page is asked for; "Opening …" and the failure are drawn in its place before that.)
    /// </summary>
    private readonly WebView2 web = new() { DefaultBackgroundColor = System.Drawing.Color.White, Visibility = Visibility.Hidden };
    private readonly Engine.Engine? engine;
    private readonly ToolLaunch? launch;
    private readonly string name;
    /// <summary>For the log: "web window", or "tab".</summary>
    private readonly string where;
    /// <summary>In the page's place until it shows: "Opening …", or why it could not open.</summary>
    private readonly ContentControl state = new() { Focusable = false };
    /// <summary>The address it opens (known at once for a page; the launch's answer for a tool).</summary>
    private Uri? start;
    private bool ready, opening, begun, closed;
    /// <summary>(0.3.24) The school's own page for a tool, opened because its one-time launch could not be had: once it
    /// has loaded, the tool's launch on it is sent here, in this page, rather than left behind Canvas's "Load … in a new
    /// window" button. Null once done (or for anything else).</summary>
    private Uri? loadOnPage;
    /// <summary>(0.3.98) When Canvas's "Load … in a new window" was pressed for the student: the window it opens is shown
    /// here instead.</summary>
    private DateTime pressedAt = DateTime.MinValue;
    private int loadTries;
    /// <summary>When a download last began: the navigation that turned into it ends unfinished, which is no failure.</summary>
    private DateTime downloadAt = DateTime.MinValue;
    /// <summary>A window a page asked for, still to be given this one's web view (<see cref="Opened"/>).</summary>
    private (CoreWebView2NewWindowRequestedEventArgs Asked, CoreWebView2Deferral Deferral)? asked;
    /// <summary>(a picture run's --record: the recording begun by itself once the page has loaded)</summary>
    private bool recordAsked = Simpl.Support.Launch.Flag("record");

    /// <summary>A page of the school's (or another site's), at its address.</summary>
    public WebPage(Uri url, string title, string where) : this(null, null, url, title, where) { }

    /// <summary>A launch (a tool, a page): a tool by the school's one-time launch, else at its address.</summary>
    public WebPage(Engine.Engine engine, ToolLaunch t, string where) : this(engine, t, null, t.Title, where) { }

    /// <summary>A window a page asked for: its web view handed to the page as the new window once it is set to light.</summary>
    private WebPage(CoreWebView2NewWindowRequestedEventArgs e, CoreWebView2Deferral deferral, string where)
        : this(null, null, Uri.TryCreate(e.Uri, UriKind.Absolute, out var u) ? u : null, u?.Host ?? "", where) => asked = (e, deferral);

    private WebPage(Engine.Engine? engine, ToolLaunch? launch, Uri? url, string title, string where)
    {
        this.engine = engine;
        this.launch = launch;
        this.where = where;
        start = url;
        name = string.IsNullOrEmpty(title) ? "Simpl" : title;
        Title = name;
        Children.Add(web);
        Children.Add(state);
        All.Add(new WeakReference<WebPage>(this));
        // (begun the first time it is in a window: WebView2 makes a web view only there — once, wherever it moves after)
        Loaded += (_, _) =>
        {
            if (begun || closed) return;
            begun = true;
            Open();
        };
    }

    /// <summary>What it is called: the page's own title once it has one, else what it was opened as.</summary>
    public string Title { get; private set; }

    /// <summary>A page is loading in it now.</summary>
    public bool Loading { get; private set; }

    /// <summary>The page has its web view (Record and Simpl look can be had).</summary>
    public bool Ready => ready;

    /// <summary>It is being opened (Refresh waits).</summary>
    public bool Busy => opening;

    /// <summary>(0.3.91) Developer mode's Record, once there is a web view (<see cref="PageRecorder"/>).</summary>
    public PageRecorder? Recorder { get; private set; }

    /// <summary>(0.3.92) Simpl look on Macmillan Learning's and ALEKS's pages (<see cref="PageLook"/>), once there is a web view.</summary>
    internal PageLook? Look { get; private set; }

    /// <summary>Its title, whether it loads, its history, its address, Record or Simpl look changed.</summary>
    public event Action? Changed;

    /// <summary>
    /// The page asked for a window of its own (window.open, a link to a new window): the host shows <c>page</c> — another
    /// web window, another tab — and says whether it did. One it does not show lets the request go, and the web view opens
    /// the window as it would have.
    /// </summary>
    public Func<WebPage, bool>? WindowAsked { get; set; }

    /// <summary>Try again once the web view itself has gone (its browser's process with it): the host puts
    /// <see cref="Afresh"/> in its place.</summary>
    public event Action? Renew;

    public bool CanGoBack => ready && web.CoreWebView2?.CanGoBack == true;
    public bool CanGoForward => ready && web.CoreWebView2?.CanGoForward == true;

    public void GoBack() { if (CanGoBack) web.CoreWebView2.GoBack(); }

    public void GoForward() { if (CanGoForward) web.CoreWebView2.GoForward(); }

    /// <summary>(0.3.103) The address showing now (or the one to open): an update never goes in over a quiz on it.</summary>
    public Uri? Showing => Current();

    /// <summary>(0.3.122) A page in a tab is a quiz being taken (Support/UpdatesForce.cs): an update never goes in over it,
    /// in front or behind.</summary>
    public static bool TabShowsQuiz()
    {
        foreach (var w in All.ToList())
        {
            if (!w.TryGetTarget(out var p)) { All.Remove(w); continue; }
            if (!p.closed && p.where == "tab" && Updates.IsQuizPage(p.Current())) return true;
        }
        return false;
    }

    /// <summary>The same page opened afresh, for its place (its web view gone with its browser's process).</summary>
    public WebPage? Afresh() =>
        engine != null && launch != null ? new WebPage(engine, launch, where) : start != null ? new WebPage(start, name, where) : null;

    /// <summary>Let go (its window or its tab closed): a recording ends where it is, a window asked for is let go, the web
    /// view goes.</summary>
    public void Close()
    {
        if (closed) return;
        closed = true;
        Recorder?.Stop(reveal: false);
        if (asked is { } a) { asked = null; try { a.Deferral.Complete(); } catch { /* already let go */ } }
        try { web.Dispose(); } catch { /* already gone */ }
    }

    /// <summary>Its keyboard focus: the page's own.</summary>
    public void FocusPage()
    {
        if (ready && web.Visibility == Visibility.Visible) web.Focus();
    }

    private void Changes()
    {
        if (!closed) Changed?.Invoke();
    }

    /// <summary>The page opened: the web view made (once), the tool's launch asked for (a tool), then its address loaded.</summary>
    private async void Open()
    {
        if (opening || closed) return;
        opening = true;
        state.Content = Waiting();
        Changes();
        try
        {
            if (!ready)
            {
                var env = await Engine.Engine.WebEnvironment();
                await web.EnsureCoreWebView2Async(env);
                if (closed) return;
                web.CoreWebView2.Settings.IsPasswordAutosaveEnabled = false;
                web.CoreWebView2.Settings.IsGeneralAutofillEnabled = false;
                web.CoreWebView2.DocumentTitleChanged += (_, _) =>
                {
                    if (string.IsNullOrEmpty(web.CoreWebView2.DocumentTitle)) return;
                    Title = web.CoreWebView2.DocumentTitle;
                    Changes();
                };
                web.CoreWebView2.DownloadStarting += (_, e) => { downloadAt = DateTime.UtcNow; e.Handled = true; FilePreview.Downloading(e); };
                web.CoreWebView2.NavigationStarting += (_, _) => { Loading = true; Changes(); };
                web.CoreWebView2.NavigationCompleted += (_, e) =>
                {
                    Loading = false;
                    Changes();
                    LightPages.Tell(web.CoreWebView2, where);
                    // (a page that did not load — no connection, a site that does not answer — Simpl's failure in its
                    //  place, not the web view's own error page; a page the site sent, an error of its own, stays)
                    if (WebFailure.ShowsOwnPage(e) && DateTime.UtcNow - downloadAt > TimeSpan.FromSeconds(3))
                    {
                        var at = Uri.TryCreate(web.CoreWebView2.Source, UriKind.Absolute, out var failedAt) && failedAt.Scheme is "http" or "https" ? failedAt : start;
                        CouldNotLoad($"its page, {e.WebErrorStatus}", WebFailure.Why(e.WebErrorStatus), at, () => Again(at));
                    }
                    if (e.IsSuccess) LoadToolOnPage();
                    if (recordAsked && e.IsSuccess && DevMode.On && Recorder is { On: false } r) { recordAsked = false; _ = r.Start(Title); }
                };
                web.CoreWebView2.HistoryChanged += (_, _) => Changes();
                web.CoreWebView2.SourceChanged += (_, _) => Changes();
                // (the page's process stopped — it crashed, or stopped answering: loaded afresh by Try again; with the
                //  browser's own process gone, the web view went with it, and Try again opens it afresh)
                web.CoreWebView2.ProcessFailed += (_, e) =>
                {
                    if (!WebFailure.TookPage(e.ProcessFailedKind)) return;
                    Uri? at;
                    try { at = Current(); } catch (Exception) { at = start; } // (the web view gone with its process)
                    if (e.ProcessFailedKind == CoreWebView2ProcessFailedKind.BrowserProcessExited)
                    {
                        ready = false;
                        CouldNotLoad($"its page's process, {e.ProcessFailedKind}", WebFailure.Stopped, at, () => Renew?.Invoke());
                    }
                    else CouldNotLoad($"its page's process, {e.ProcessFailedKind}", WebFailure.Stopped, at, () => Again(at));
                };
                // (a window the page opens — "Open in a new window", a sign-in's popup — is another of these, in light: left
                //  to the web view, it was a bare window of the browser's, dark when Windows is)
                web.CoreWebView2.NewWindowRequested += (_, e) =>
                {
                    // (0.3.98: the tool's own window, opened by Canvas's Load button pressed for the student: here instead)
                    if (DateTime.UtcNow - pressedAt < TimeSpan.FromSeconds(6) && Uri.TryCreate(e.Uri, UriKind.Absolute, out var to) && to.Scheme.StartsWith("http", StringComparison.Ordinal))
                    {
                        pressedAt = DateTime.MinValue;
                        e.Handled = true;
                        web.CoreWebView2.Navigate(to.ToString());
                        return;
                    }
                    Popup(e);
                };
                // (the tool's page in light, whatever the app's appearance or Windows': what is drawn round it stays as the app is)
                await LightPages.Apply(web.CoreWebView2, where);
                Recorder = new PageRecorder(web.CoreWebView2);
                Recorder.Changed += Changes;
                Look = await PageLook.Attach(web.CoreWebView2);
                ready = true;
                Changes();
            }
            if (asked is { } a)
            {
                // (the page that asked fills this web view itself: it is handed over, set to light, before it has loaded)
                asked = null;
                Opened(a.Asked, a.Deferral);
                state.Content = null;
                web.Visibility = Visibility.Visible;
                opening = false;
                Changes();
                return;
            }
            start ??= await Launch();
            if (closed) return;
            if (start == null) throw new InvalidOperationException("Simpl could not find where this tool opens.");
            // (in a picture run, where it opens: CI checks a school's tool opens on its borderless launch address)
            if (Shot.Asked) Log.Write($"{where}: opens {start.PathAndQuery}");
            state.Content = null;
            web.Visibility = Visibility.Visible;
            web.CoreWebView2.Navigate(start.ToString());
        }
        catch (Exception e)
        {
            // (a window asked for that could not be made: the page's request let go, so the page is not left waiting)
            if (asked is { } a) { asked = null; a.Deferral.Complete(); }
            web.Visibility = Visibility.Hidden;
            state.Content = Failed(e.Message);
        }
        opening = false;
        Changes();
    }

    /// <summary>A window the page asked for, handed to the host as another of these, the request held until it has its
    /// web view; one the host does not show (or that cannot be made) lets the request go, and the web view opens it as it
    /// would have.</summary>
    private void Popup(CoreWebView2NewWindowRequestedEventArgs e)
    {
        if (WindowAsked is not { } host) return;
        var deferral = e.GetDeferral();
        try
        {
            if (!host(new WebPage(e, deferral, where))) deferral.Complete();
        }
        catch (Exception x)
        {
            Log.Write($"{where}: a window the page asked for: " + x.Message);
            try { deferral.Complete(); } catch { /* already let go */ }
        }
    }

    /// <summary>This page's web view given to the page that asked for a window, and the request let go.</summary>
    private void Opened(CoreWebView2NewWindowRequestedEventArgs e, CoreWebView2Deferral deferral)
    {
        try
        {
            e.NewWindow = web.CoreWebView2;
            e.Handled = true;
        }
        catch (Exception x) { Log.Write($"{where}: handing over a window: " + x.Message); }
        finally { deferral.Complete(); }
    }

    /// <summary>
    /// Where a launch opens: an address as it is; a tool by the school's one-time launch (the engine's toolLaunch, as the
    /// Mac's window asks it) — the tool on its own page — and, when that cannot be had, the school's own page for it.
    /// </summary>
    private async Task<Uri?> Launch()
    {
        if (launch == null || engine == null) return null;
        if (launch.Args.TryGetValue("page", out _)) return Address(engine.BaseUrl, launch);
        if (launch.Args.ContainsKey("course"))
        {
            try
            {
                var a = await engine.Call<LaunchAnswer>("toolLaunch", launch.Args.ToDictionary(p => p.Key, p => (object)p.Value));
                if (Uri.TryCreate(a.Url, UriKind.Absolute, out var u))
                {
                    if (a.Name is { Length: > 0 } n && Title == name) { Title = n; Changes(); }
                    // (the school's own page for the tool, the one-time launch refused: its launch sent on from it)
                    if (!a.Sessionless) { loadOnPage = u; loadTries = 0; }
                    return u;
                }
            }
            catch (Exception e) { Log.Write($"WebWindow: toolLaunch {e.Message}"); }
            // (the school's own page for the tool: its launch sent on from it once it loads, LoadToolOnPage)
            var page = Address(engine.BaseUrl, launch);
            loadOnPage = page;
            loadTries = 0;
            return page;
        }
        return Address(engine.BaseUrl, launch);
    }

    /// <summary>
    /// (0.3.24) Canvas's form that launches a tool, on the school's page for it: a tool Canvas opens "in a new window"
    /// waits there behind a "Load … in a new window" button, its form aimed at a new window. That form is sent here
    /// instead, in this page — a page of its own already, framed by nothing — so the tool opens at once, as its one-time
    /// launch would have opened it. Sent with the form's own fields, as the button sends them; only on the page this
    /// opened for the tool (not one the student moves to after), and once. (0.3.98) Found too where real Canvas puts it:
    /// in a frame of Canvas's own on the page, or aimed at a window of its own name (Canvas's window launch,
    /// <c>data-tool-launch-type="window"</c>) — sent to the top of this page; and with no form, Canvas's "Load … in a new
    /// window" button pressed, the window it opens shown here. Any page of the school's (not only the very address asked
    /// for: Canvas may move on to another first), for the first few pages.
    /// </summary>
    internal const string SendToolForm = """
        (function () {
          var find = function (doc, depth) {
            var f = doc.getElementById('tool_form') || doc.querySelector('form[data-tool-launch-type]');
            if (f && f.action) return f;
            if (depth > 2) return null;
            var frames = doc.querySelectorAll('iframe');
            for (var i = 0; i < frames.length; i++) {
              try { var d = frames[i].contentDocument, g = d && find(d, depth + 1); if (g) return g; } catch (e) { /* another site's frame */ }
            }
            return null;
          };
          var f = find(document, 0);
          if (!f) {
            var bs = document.querySelectorAll('button, a.btn, [role="button"]');
            for (var j = 0; j < bs.length; j++) {
              var w = (bs[j].textContent || '').replace(/\s+/g, ' ').trim();
              if (/^load\b.*\bin a new (window|tab)$/i.test(w) && !bs[j].getAttribute('data-simpl-sent')) { bs[j].setAttribute('data-simpl-sent', '1'); bs[j].click(); return 'pressed'; }
            }
            return 'none';
          }
          if (f.getAttribute('data-simpl-sent')) return 'sent';
          var target = (f.getAttribute('target') || '').toLowerCase();
          var kind = (f.getAttribute('data-tool-launch-type') || '').toLowerCase();
          var windowed = kind === 'window' || kind === 'new_window' || !!f.querySelector('.load_tab') || /in a new (window|tab)/i.test(f.textContent || '');
          if (target && target !== '_blank' && target !== '_top' && target !== '_self' && !windowed) return 'framed';
          f.setAttribute('data-simpl-sent', '1');
          f.setAttribute('target', '_top');
          HTMLFormElement.prototype.submit.call(f);
          return 'sent';
        })()
        """;

    private async void LoadToolOnPage()
    {
        if (loadOnPage is not { } page || web.CoreWebView2 is not { } core) return;
        if (!Uri.TryCreate(core.Source, UriKind.Absolute, out var here) || !here.Host.Equals(page.Host, StringComparison.OrdinalIgnoreCase))
        {
            // (the page went elsewhere first — the school's sign-in: tried again when it comes back, a few times at most)
            if (++loadTries > 4) loadOnPage = null;
            return;
        }
        try
        {
            var said = (await core.ExecuteScriptAsync(SendToolForm)).Trim('"');
            // (no form on the page yet: Canvas may still be drawing it; another look a moment on, a few times, then left)
            if (said == "none" && ++loadTries <= 8) { await Task.Delay(700); if (loadOnPage != null && !closed) LoadToolOnPage(); return; }
            loadOnPage = null;
            if (said == "pressed") pressedAt = DateTime.UtcNow;
            Log.Write($"{where}: the school's page for the tool, its launch {said switch { "sent" => "sent on in this window", "pressed" => "pressed (Canvas's Load button), opened in this window", "framed" => "framed in the page as it is", _ => "not found" }}");
        }
        catch (Exception x) { loadOnPage = null; Log.Write($"{where}: sending the tool's launch: " + x.Message); }
    }

    /// <summary>Refresh: the page loaded again — or, where it never opened, opened again.</summary>
    public void Refresh()
    {
        if (closed) return;
        if (web.Visibility == Visibility.Visible && web.CoreWebView2 != null) web.CoreWebView2.Reload();
        else Open();
    }

    /// <summary>The address showing now (or the one to open).</summary>
    public Uri? Current()
    {
        try
        {
            if (ready && !closed && web.Visibility == Visibility.Visible && Uri.TryCreate(web.CoreWebView2.Source, UriKind.Absolute, out var u) && u.Scheme is "http" or "https") return u;
        }
        catch (Exception) { /* the web view gone */ }
        return start;
    }

    /// <summary>While the tool's launch is asked for: a spinner and what is opening.</summary>
    private FrameworkElement Waiting()
    {
        var v = K.V(12, K.Spinner(28), K.Text($"Opening {name}…", Ty.Body, B.Text2).Center());
        v.HorizontalAlignment = HorizontalAlignment.Center;
        v.VerticalAlignment = VerticalAlignment.Center;
        return new Grid { Children = { v } };
    }

    /// <summary>Why it could not open, in its place (it stays open), and Try again.</summary>
    private FrameworkElement Failed(string why) =>
        WebFailure.View($"{name} couldn’t open", why, Open, start is { } u ? () => Engine.Engine.OpenExternally(u) : null);

    /// <summary>The page could not load (<paramref name="what"/>, for the log): the web view out of sight — a window of its
    /// own, which nothing drawn here can cover — and Simpl's failure in its place: Try again (<paramref name="retry"/>) and
    /// Open in browser (<paramref name="at"/>, where there is one).</summary>
    private void CouldNotLoad(string what, string why, Uri? at, Action retry)
    {
        Log.Write($"{where}: could not load ({what}): Simpl's own error shown in its place");
        Loading = false;
        web.Visibility = Visibility.Hidden;
        state.Content = WebFailure.View($"{name} couldn’t load", why, retry, at != null ? () => Engine.Engine.OpenExternally(at) : null);
        Changes();
    }

    /// <summary>Try again on a page that did not load: asked for again, in this web view.</summary>
    private void Again(Uri? at)
    {
        if (!ready || web.CoreWebView2 is not { } core) { Renew?.Invoke(); return; }
        state.Content = null;
        web.Visibility = Visibility.Visible;
        try
        {
            if (at != null) core.Navigate(at.ToString());
            else core.Reload();
        }
        catch (Exception x) { Log.Write($"{where}: trying again: " + x.Message); Renew?.Invoke(); }
    }

    /// <summary>Where a launch leads on the school's site: its own page for the tool (the launch's fallback), or the page.</summary>
    public static Uri? Address(Uri baseUrl, ToolLaunch t)
    {
        var a = t.Args;
        string? path = null;
        if (a.TryGetValue("page", out var page)) return Uri.TryCreate(baseUrl, page, out var u) ? u : null;
        if (a.TryGetValue("course", out var c))
        {
            if (a.TryGetValue("tool", out var tool)) path = $"/courses/{c}/external_tools/{tool}";
            else if (a.TryGetValue("assignment", out var id)) path = $"/courses/{c}/assignments/{id}";
            else if (a.TryGetValue("moduleItem", out var item)) path = $"/courses/{c}/modules/items/{item}";
            else if (a.TryGetValue("url", out var raw)) path = $"/courses/{c}/external_tools/retrieve?url={Uri.EscapeDataString(raw)}";
        }
        return path != null ? new Uri(baseUrl, path) : null;
    }
}
