using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Microsoft.Web.WebView2.Wpf;
using Simpl.Engine;
using Simpl.Kit;
using Simpl.Support;
using Wpf.Ui.Controls;
using Button = System.Windows.Controls.Button;
using TextBlock = System.Windows.Controls.TextBlock;

namespace Simpl.Shell;

/// <summary>
/// (0.3.85) A file from the school in a preview window of Simpl's own before anything is downloaded (the Mac's 1.3.191):
/// a click on a file fetches it into a folder of Simpl's own (<see cref="FilePreview"/>, not Downloads) and shows it here
/// — a PDF in Edge's own viewer, a picture, a film or a sound, plain text — with its app and Download over it
/// (<see cref="FileView"/>, 0.3.122: the same as a file's tab shows). Escape closes it; another file opened while it is up
/// takes its place. One window, kept where it was last put. (0.3.122) A file opened in the main window's time opens in a
/// tab of its own there instead (Shell/Tabs); this window is for a file with no main window to go to.
/// </summary>
public sealed class FileViewWindow : FluentWindow
{
    private const double BarHeight = 48;
    private static FileViewWindow? shared;

    private readonly TitleBar bar;
    private readonly FileView view = new();
    private bool closed;

    /// <summary>The file in the preview window (made the first time; brought up over the window it was opened from).</summary>
    public static void Show(string path, string name)
    {
        var owner = Application.Current?.Windows.OfType<Window>().FirstOrDefault(w => w.IsActive && w is not FileViewWindow) ?? Application.Current?.MainWindow;
        if (shared == null || shared.closed)
        {
            shared = new FileViewWindow();
            if (owner != null && owner.IsVisible) { shared.Owner = owner; shared.WindowStartupLocation = WindowStartupLocation.CenterOwner; }
        }
        var w = shared;
        w.view.Open(path, name);
        w.Title = w.view.Name;
        w.bar.Title = w.view.Name;
        if (!w.IsVisible) w.Show();
        if (w.WindowState == WindowState.Minimized) w.WindowState = WindowState.Normal;
        w.Activate();
    }

    private FileViewWindow()
    {
        Title = "Preview";
        WindowBackdropType = Appearance.Backdrop;
        ExtendsContentIntoTitleBar = true;
        FontFamily = K.TextFace;
        SetResourceReference(ForegroundProperty, B.Text);
        if (Shot.Asked || Fx.Opaque) SetResourceReference(BackgroundProperty, B.Window);
        Placement.Restore(this, "preview", 1000, 760, 520, 400);
        view.Actions.Margin = new Thickness(0, 0, 12, 0);
        bar = new TitleBar
        {
            Title = Title, Height = BarHeight, Margin = new Thickness(8, 0, 0, 0), TrailingContent = view.Actions,
            Icon = new ImageIcon { Source = new BitmapImage(new Uri("pack://application:,,,/Assets/Simpl-256.png")), Width = 16, Height = 16 },
        };
        var root = new Grid();
        root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(BarHeight) });
        root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        root.Children.Add(bar);
        Grid.SetRow(view, 1);
        root.Children.Add(view);
        Content = root;
        SizeChanged += (_, _) => Placement.Save(this, "preview");
        LocationChanged += (_, _) => Placement.Save(this, "preview");
        PreviewKeyDown += (_, e) =>
        {
            if (e.Key == Key.Escape) { Close(); e.Handled = true; }
            else if (e.Key == Key.S && Keyboard.Modifiers == ModifierKeys.Control && view.Download()) e.Handled = true;
        };
        Closed += (_, _) =>
        {
            closed = true;
            if (ReferenceEquals(shared, this)) shared = null;
            view.Close();
        };
    }
}

/// <summary>
/// (0.3.85) A file from the school, shown before anything is downloaded: a PDF in Edge's own viewer, a picture, a film or
/// a sound, plain text — and its app and Download (<see cref="Actions"/>, put where its host has room: the preview
/// window's title bar, the tab bar's end). Only Download (Ctrl+S) puts a copy in Downloads (FilePreview says so), and
/// then offers Show in folder; Open in its app opens a copy kept in Downloads too. A kind of file no web view draws (a
/// Word document, a slide deck, a zip) shows its name, kind and size, with the same two ways out.
/// </summary>
public sealed class FileView : Grid
{
    /// <summary>What a web view draws as it is: Edge's PDF viewer, pictures, films and sounds, plain text.</summary>
    private static readonly HashSet<string> Drawn = new(StringComparer.OrdinalIgnoreCase)
    {
        ".pdf", ".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp", ".svg", ".ico", ".avif",
        ".mp4", ".webm", ".m4v", ".mov", ".mp3", ".m4a", ".wav", ".ogg", ".oga", ".aac", ".flac",
        ".txt", ".log", ".json", ".xml", ".htm", ".html",
    };

    private readonly WebView2 web = new() { DefaultBackgroundColor = System.Drawing.Color.White, Visibility = Visibility.Collapsed };
    private readonly ContentControl card = new() { Focusable = false };
    private bool webReady, closed;
    private string file = "", name = "";
    /// <summary>Its copy in Downloads, once it has one.</summary>
    private string? saved;

    public FileView()
    {
        Children.Add(web);
        Children.Add(card);
    }

    /// <summary>Its app and Download — Show in folder once it is downloaded: for the host to put where it has room.</summary>
    public ContentControl Actions { get; } = new() { Focusable = false, VerticalAlignment = VerticalAlignment.Center };

    /// <summary>The file's name, as shown.</summary>
    public new string Name => name;

    /// <summary>The file it shows (in Simpl's own folder, or Downloads).</summary>
    public string FilePath => file;

    /// <summary>Let go: its web view goes.</summary>
    public void Close()
    {
        closed = true;
        try { web.Dispose(); } catch { /* already gone */ }
    }

    /// <summary>The file shown: in the web view where one draws it, else its card.</summary>
    public async void Open(string path, string shownName)
    {
        file = path;
        name = string.IsNullOrWhiteSpace(shownName) ? Path.GetFileName(path) : shownName;
        saved = null;
        PaintActions();
        Log.Write($"files: preview {Path.GetExtension(path)} file, not downloaded"); // (never its name: the student's)
        if (!Drawn.Contains(Path.GetExtension(path)))
        {
            Card(null);
            return;
        }
        card.Content = null;
        try
        {
            if (!webReady)
            {
                var env = await Engine.Engine.WebEnvironment();
                await web.EnsureCoreWebView2Async(env);
                if (closed) return;
                web.CoreWebView2.Settings.AreDevToolsEnabled = false;
                web.CoreWebView2.Settings.IsStatusBarEnabled = false;
                // (a file the web view will not draw after all, and offers to download: its card instead)
                web.CoreWebView2.DownloadStarting += (_, e) => { e.Cancel = true; Dispatcher.BeginInvoke(() => Card(null)); };
                webReady = true;
            }
            if (file != path) return; // (another file came meanwhile)
            web.Visibility = Visibility.Visible;
            web.CoreWebView2.Navigate(new Uri(path).AbsoluteUri);
        }
        catch (Exception e)
        {
            Card(e.Message);
        }
    }

    /// <summary>A file no web view draws here: its kind, its size and its name, and the ways out.</summary>
    private void Card(string? why)
    {
        web.Visibility = Visibility.Collapsed;
        long size = 0;
        try { size = new FileInfo(file).Length; } catch { /* gone */ }
        var kind = Path.GetExtension(file).TrimStart('.').ToUpperInvariant();
        var icon = K.Icon(SymbolRegular.Document48, 64, B.Text2);
        icon.HorizontalAlignment = HorizontalAlignment.Center;
        var title = K.Text(name, Ty.Subtitle, B.Text, TextWrapping.Wrap);
        title.TextAlignment = TextAlignment.Center;
        title.HorizontalAlignment = HorizontalAlignment.Center;
        var line = K.Text($"{(kind.Length > 0 ? kind + " · " : "")}{Size(size)}", Ty.Body, B.Text2);
        line.HorizontalAlignment = HorizontalAlignment.Center;
        var note = K.Text(why ?? $"Simpl can’t show this kind of file here. {AppNote()}", Ty.Body, B.Text2, TextWrapping.Wrap);
        note.TextAlignment = TextAlignment.Center;
        note.HorizontalAlignment = HorizontalAlignment.Center;
        note.MaxWidth = 420;
        var open = K.Button(Screens.AssignKit.OpenTitle(name), OpenInApp, icon: SymbolRegular.Open24);
        var down = K.Button("Download", () => Download(), accent: true, icon: SymbolRegular.ArrowDownload24);
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 8, 0, 0), Children = { open, down } };
        open.Margin = new Thickness(0, 0, 8, 0);
        var stack = new StackPanel { Orientation = Orientation.Vertical, VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center, MaxWidth = 520, Margin = new Thickness(24) };
        foreach (var e in new UIElement[] { icon, title, line, note, buttons }) stack.Children.Add(e);
        title.Margin = new Thickness(0, 16, 0, 4);
        note.Margin = new Thickness(0, 16, 0, 8);
        card.Content = stack;
        Motion.Enter(stack, 0, 12, 300);
    }

    private string AppNote() => Screens.AssignKit.AppFor(name) is { } app ? $"Open it in {app}, or download it." : "Download it to open it.";

    private static string Size(long bytes) => bytes switch
    {
        < 1024 => $"{bytes} bytes",
        < 1024 * 1024 => $"{bytes / 1024.0:0} KB",
        _ => $"{bytes / (1024.0 * 1024.0):0.0} MB",
    };

    /// <summary>Its buttons: its app, and Download — Show in folder once it is downloaded.</summary>
    private void PaintActions()
    {
        var open = K.Button(Screens.AssignKit.OpenTitle(name), OpenInApp, icon: SymbolRegular.Open24);
        open.ToolTip = "A copy in Downloads, opened in its app";
        FrameworkElement last;
        if (saved == null)
        {
            var down = K.Button("Download", () => Download(), accent: true, icon: SymbolRegular.ArrowDownload24);
            down.ToolTip = "Save it to your Downloads folder (Ctrl+S)";
            last = down;
        }
        else
        {
            var show = K.Button("Show in folder", () => Reveal(saved), icon: SymbolRegular.FolderOpen24);
            show.ToolTip = "Downloaded: show it in File Explorer";
            last = show;
        }
        open.Margin = new Thickness(0, 0, 8, 0);
        Actions.Content = new StackPanel { Orientation = Orientation.Horizontal, Children = { open, last } };
    }

    /// <summary>Download (Ctrl+S): a copy in Downloads, under a name not yet taken. False when it has one already.</summary>
    public bool Download()
    {
        if (saved != null || file.Length == 0) return false;
        if (FilePreview.KeepCopy(file, name) is not { } copy) return true;
        saved = copy;
        PaintActions();
        Log.Write("files: preview downloaded");
        return true;
    }

    /// <summary>Its app: the copy in Downloads (made now, if it has none) opened there.</summary>
    private void OpenInApp()
    {
        var path = saved ?? FilePreview.KeepCopy(file, name, quiet: true);
        if (path == null) return;
        if (saved == null) { saved = path; PaintActions(); }
        try { Process.Start(new ProcessStartInfo(path) { UseShellExecute = true }); }
        catch (Exception e) { Dialogs.Fail($"{name} could not be opened", e.Message); }
    }

    private static void Reveal(string? path)
    {
        if (path == null) return;
        try { Process.Start(new ProcessStartInfo("explorer.exe", $"/select,\"{path}\"") { UseShellExecute = true }); } catch { /* no Explorer */ }
    }
}
