using System.IO;
using System.Windows;
using System.Windows.Controls;
using Simpl.Engine;
using Simpl.Kit;
using Simpl.Support;
using Wpf.Ui.Controls;
using Button = System.Windows.Controls.Button;
using TextBlock = System.Windows.Controls.TextBlock;

namespace Simpl.Shell.Tabs;

/// <summary>
/// (0.3.122) A tab of the main window's, beside Simpl's own screens (the Mac's AppTabs, 1.4.0–1.4.9): what opened in a
/// window or a popup of its own before — a tool, a page of the school's, another site; a file of the school's; a quiz,
/// Knewton Alta, Macmillan, ALEKS, a tool of Simpl's, feedback or a rubric (<see cref="SheetTab"/>). Its
/// view stands in the screens' place while it is in front, and keeps its state behind.
/// </summary>
public abstract class AppTab
{
    /// <summary>Its title, its line along the tab's foot, what it can do, or its commands changed.</summary>
    public event Action? Changed;

    protected void Changes() => Changed?.Invoke();

    public abstract string Title { get; }

    public abstract SymbolRegular Icon { get; }

    /// <summary>What stands in the screens' place while it is in front.</summary>
    public abstract FrameworkElement View { get; }

    /// <summary>Its commands, at the tab bar's end while it is in front (or none).</summary>
    public virtual FrameworkElement? Commands => null;

    /// <summary>The line along the tab's foot: none (null); running, for as long as a page loads (NaN); or how much of a
    /// file has come (0 to 1).</summary>
    public virtual double? Progress => null;

    /// <summary>A page's tab: Back, Forward and Refresh are the page's while it is in front.</summary>
    public virtual bool IsPage => false;
    public virtual bool CanGoBack => false;
    public virtual bool CanGoForward => false;
    public virtual void GoBack() { }
    public virtual void GoForward() { }
    public virtual void Refresh() { }

    /// <summary>The page's address, for Open in browser, Copy link and Open in new window (or none).</summary>
    public virtual Uri? Address => null;

    /// <summary>(0.3.123) A web view inside it — a window of its own, which nothing of Simpl's can be drawn over: it steps
    /// aside while a popup, the pane or the search is over the tab.</summary>
    public virtual bool Windowed => false;

    /// <summary>(0.3.123) Its ×, Ctrl+W: true to close it now; false when it asks first (a quiz's attempt), closing
    /// itself if so.</summary>
    public virtual bool MayClose() => true;

    /// <summary>Ctrl+S: a file's copy in Downloads (false: nothing to save).</summary>
    public virtual bool Save() => false;

    /// <summary>Brought to the front: the keyboard to what it shows.</summary>
    public virtual void Shown() { }

    /// <summary>The same tab made again (Ctrl+Shift+T), as it was when it closed — asked for before it closes; null when
    /// it cannot be.</summary>
    public abstract Func<AppTab?>? Again();

    /// <summary>Closed: what it holds let go.</summary>
    public virtual void Close() { }
}

/// <summary>A tool, a page of the school's or another site's, in a tab: a <see cref="WebPage"/>, as a web window shows
/// one. A window the page asks for opens as a tab beside it.</summary>
public sealed class WebTab : AppTab
{
    private readonly Grid holder = new();
    private readonly Action<WebPage> asked;
    private readonly Button rec, look, more;
    private readonly TextBlock recSaid = K.Text("", Ty.Caption, B.Critical);
    private readonly StackPanel commands;
    private WebPage page;

    /// <summary><paramref name="asked"/>: a window the page asks for, opened as a tab beside it.</summary>
    public WebTab(WebPage page, Action<WebPage> asked)
    {
        this.asked = asked;
        this.page = page;
        rec = K.IconButton(SymbolRegular.Record24, () => { if (this.page.Recorder is { } r) r.Toggle(Title); }, "Record this page", 16, 32);
        look = K.IconButton(SymbolRegular.Sparkle24, ToggleLook, "Simpl look", 16, 32);
        more = K.IconButton(SymbolRegular.MoreHorizontal24, () => WebWindow.More(more!, Address, ("Open in new window", SymbolRegular.WindowNew24, PopOut)), "More", 16, 32);
        recSaid.VerticalAlignment = VerticalAlignment.Center;
        recSaid.Margin = new Thickness(0, 0, 4, 0);
        commands = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center, Children = { recSaid, rec, look, more } };
        Hold(page);
        DevMode.Changed += Paint;
    }

    private void Hold(WebPage p)
    {
        page = p;
        holder.Children.Clear();
        holder.Children.Add(p);
        p.Changed += OnPage;
        p.WindowAsked = w => { asked(w); return true; };
        p.Renew += () =>
        {
            if (p.Afresh() is not { } again) return;
            p.Changed -= OnPage;
            p.Close();
            Hold(again);
            Changes();
        };
        Paint();
    }

    private void OnPage()
    {
        Paint();
        Changes();
    }

    private void Paint()
    {
        WebWindow.PaintRecord(rec, recSaid, page);
        WebWindow.PaintLook(look, page);
        more.IsEnabled = page.Current() != null;
    }

    private async void ToggleLook()
    {
        if (page.Look is not { } l || PageLook.For(page.Current()) is not { } k) return;
        await l.Set(k, !l.On(k));
        Paint();
    }

    /// <summary>Open in new window: the page at its address in a web window of its own, and its tab closed.</summary>
    private void PopOut()
    {
        if (Address is not { } u) return;
        new WebWindow(u, Title, Application.Current?.MainWindow).Show();
        PoppedOut?.Invoke();
    }

    /// <summary>Moved to a window of its own (the shell closes the tab).</summary>
    public event Action? PoppedOut;

    public override string Title => page.Title;
    public override SymbolRegular Icon => SymbolRegular.Globe24;
    public override FrameworkElement View => holder;
    public override FrameworkElement? Commands => commands;
    public override double? Progress => page.Loading ? double.NaN : null;
    public override bool IsPage => true;
    public override bool Windowed => true;
    public override bool CanGoBack => page.CanGoBack;
    public override bool CanGoForward => page.CanGoForward;
    public override void GoBack() => page.GoBack();
    public override void GoForward() => page.GoForward();
    public override void Refresh() => page.Refresh();
    public override Uri? Address => page.Current();

    /// <summary>(0.3.103) A quiz on it: an update never goes in over it.</summary>
    public Uri? Showing => page.Showing;

    public override void Shown() => page.FocusPage();

    public override Func<AppTab?>? Again()
    {
        var title = Title;
        var at = page.Current();
        if (at == null) return null;
        var opener = asked;
        return () => new WebTab(new WebPage(at, title, "tab"), opener);
    }

    public override void Close()
    {
        DevMode.Changed -= Paint;
        page.Changed -= OnPage;
        page.Close();
    }
}

/// <summary>
/// A file of the school's in a tab (the Mac's 1.4.9): open from the click, the line along its foot filling as it comes,
/// then shown as the preview window shows it (<see cref="FileView"/>) — its app and Download at the tab bar's end. One
/// that could not be had says why, in its place.
/// </summary>
public sealed class FileTab : AppTab, FilePreview.IArrival
{
    private readonly Grid holder = new();
    private readonly FileView view = new();
    private string title;
    private double? progress = double.NaN;
    private bool done;

    public FileTab(string title)
    {
        this.title = string.IsNullOrWhiteSpace(title) ? "File" : title;
        var waiting = K.V(12, K.Spinner(28), K.Text($"Opening {this.title}…", Ty.Body, B.Text2).Center());
        waiting.HorizontalAlignment = HorizontalAlignment.Center;
        waiting.VerticalAlignment = VerticalAlignment.Center;
        holder.Children.Add(waiting);
    }

    public override string Title => title;
    public override SymbolRegular Icon => Kind(title);
    public override FrameworkElement View => holder;
    public override FrameworkElement? Commands => done ? view.Actions : null;
    public override double? Progress => progress;
    public override bool Windowed => done;

    public override bool Save() => done && view.Download();

    /// <summary>How much has come (0 to 1; null: not known, the line runs).</summary>
    public void Progressed(double? share)
    {
        var p = share is { } s ? Math.Clamp(s, 0, 1) : double.NaN;
        if (Equals(progress, p)) return;
        progress = p;
        Changes();
    }

    /// <summary>It has come: shown.</summary>
    public void Arrived(string path, string name)
    {
        done = true;
        progress = null;
        if (!string.IsNullOrWhiteSpace(name)) title = name;
        holder.Children.Clear();
        holder.Children.Add(view);
        view.Open(path, title);
        Changes();
    }

    /// <summary>It could not be had: why, in its place.</summary>
    public void Failed(string why)
    {
        progress = null;
        holder.Children.Clear();
        var icon = K.Icon(SymbolRegular.DocumentError24, 48, B.Text2);
        icon.HorizontalAlignment = HorizontalAlignment.Center;
        var head = K.Text($"{title} couldn’t open", Ty.Subtitle, B.Text, TextWrapping.Wrap);
        head.TextAlignment = TextAlignment.Center;
        head.HorizontalAlignment = HorizontalAlignment.Center;
        head.Margin = new Thickness(0, 16, 0, 4);
        var note = K.Text(why, Ty.Body, B.Text2, TextWrapping.Wrap);
        note.TextAlignment = TextAlignment.Center;
        note.HorizontalAlignment = HorizontalAlignment.Center;
        note.MaxWidth = 420;
        var stack = new StackPanel { VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(24), Children = { icon, head, note } };
        holder.Children.Add(stack);
        Changes();
    }

    public override Func<AppTab?>? Again()
    {
        if (!done || !File.Exists(view.FilePath)) return null;
        var (path, name) = (view.FilePath, title);
        return () =>
        {
            var t = new FileTab(name);
            t.Arrived(path, name);
            return t;
        };
    }

    public override void Close() => view.Close();

    /// <summary>A file's symbol by its kind.</summary>
    private static SymbolRegular Kind(string name) => Path.GetExtension(name).ToLowerInvariant() switch
    {
        ".pdf" => SymbolRegular.DocumentPdf24,
        ".png" or ".jpg" or ".jpeg" or ".gif" or ".webp" or ".bmp" or ".svg" or ".heic" => SymbolRegular.Image24,
        ".mp4" or ".webm" or ".m4v" or ".mov" => SymbolRegular.Video24,
        ".mp3" or ".m4a" or ".wav" or ".ogg" or ".aac" or ".flac" => SymbolRegular.MusicNote224,
        ".zip" => SymbolRegular.FolderZip24,
        ".ppt" or ".pptx" => SymbolRegular.SlideText24,
        ".xls" or ".xlsx" or ".csv" => SymbolRegular.Table24,
        _ => SymbolRegular.Document24,
    };
}
