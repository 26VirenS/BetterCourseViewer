using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using Simpl.Kit;
using Wpf.Ui.Controls;
using Button = System.Windows.Controls.Button;
using TextBlock = System.Windows.Controls.TextBlock;

namespace Simpl.Shell;

/// <summary>An entry in the navigation pane: a place to go, its symbol and colour (Windows 11 Settings' colourful
/// icons), a count beside it saying what it counts, and — for a course — its sections under it (for Groups, the groups).</summary>
public sealed class NavEntry
{
    public string Key = "";
    public string Title = "";
    public SymbolRegular Icon;
    public Color Tint;
    /// <summary>A course's own colour: a rounded square with its first letter, in place of a symbol. With no letter, the
    /// square holds <see cref="Picture"/>, else the symbol (a tool of the school's own on the colour of Canvas's nav).</summary>
    public Color? Square;
    public string? Letter;
    /// <summary>(0.3.82) A course named in its own colour, as the web's sidebar names it: no glyph, its name where the rows'
    /// names start.</summary>
    public Color? Ink;
    /// <summary>The school's own picture for it, on its <see cref="Square"/> (a tool's icon in Canvas's nav).</summary>
    public ImageSource? Picture;
    /// <summary>It opens in a Simpl window of its own (a tool, another site): the window's mark at the row's end, as a
    /// course's More and External Tools have it.</summary>
    public bool OwnWindow;
    public int Badge;
    /// <summary>What the count counts, in words ("2 unread announcements"): its tooltip, and what a screen reader says.</summary>
    public string? BadgeLabel;
    /// <summary>The row's tooltip ("Settings (Ctrl+,)"); a long name is its own otherwise.</summary>
    public string? Tip;
    /// <summary>What folds out under it, for its chevron's tooltip: "sections", "groups".</summary>
    public string Folds = "sections";
    public Action? Go;
    public List<NavEntry>? Children;
    public bool Expanded;
    public Action<bool>? Toggle;
    /// <summary>Its right-click menu's items, made as it opens (More from Canvas's tools and links: Open, Copy link).</summary>
    public Action<ItemCollection>? Menu;
    /// <summary>A heading over entries (Courses, Groups), not a place.</summary>
    public bool Header;
    public bool Separator;
    /// <summary>The tour's name for this row, if it lights it.</summary>
    public TourSpot? Spot;
    public Action? Hover;
    /// <summary>Its screen got ready ahead of a click: read as a pointer rests on the row, built as it is pressed (Kit.Ahead).</summary>
    public Action<bool>? Prepare;
    /// <summary>The place in a window of its own (the row's menu: Open in new window; Shift+click), or null.</summary>
    public Action? OpenApart;
}

/// <summary>
/// The navigation pane's list, as Windows 11's Settings draws it: 36-tall rows rounded 4, a symbol at 16 and the name at
/// 48, the row under the pointer filled softly, the chosen one filled and marked by the accent's pill at its left — the
/// pill sliding from the row it was on to the one chosen, stretching on the way (WinUI's NavigationView), in the same
/// motion and time as the page coming in (Motion.Out, Motion.Page), moved and stretched by its transforms alone. A
/// course's sections fold out under it.
/// </summary>
public sealed class NavList : Grid
{
    private readonly Stack items = new() { Orientation = Orientation.Vertical, Spacing = 4 };
    private readonly Canvas overlay = new() { IsHitTestVisible = false };
    private readonly Border pill = new() { Width = 3, Height = 16, CornerRadius = new CornerRadius(1.5) };
    private readonly TranslateTransform pillMove = new();
    private readonly ScaleTransform pillStretch = new(1, 1);
    private readonly Dictionary<string, Button> rows = new();
    /// <summary>(0.3.84) Each row's name, for Silent mode to light the one chosen.</summary>
    private readonly Dictionary<string, TextBlock> names = new();
    private string? selected;
    private bool plain, compact;

    /// <summary>
    /// The rows as WinUI's NavigationView draws them in its compact mode (a window too narrow for the whole pane, wide
    /// enough to keep a rail): 40 by 36, the symbol alone in the middle, a count as a small badge at the symbol's top
    /// right, the name a tooltip. A course is a square in its colour with its first letter; a heading is a line, and a
    /// course's sections are not drawn (the course is marked while one of them shows). Set, the rows are built again at
    /// the next Set or Show.
    /// </summary>
    public bool Compact
    {
        get => compact;
        set
        {
            if (compact == value) return;
            compact = value;
            drawn = null;
        }
    }

    /// <summary>
    /// (0.3.84) Silent mode's rows, as the web's sidebar draws them then: words alone — no symbols, squares, chevrons or
    /// counts' pills, no course colours — in grey, the one chosen white on a faint wash (no accent pill), each name where
    /// it was. Set, the rows are built again at the next Set or Show.
    /// </summary>
    public bool Plain
    {
        get => plain;
        set
        {
            if (plain == value) return;
            plain = value;
            drawn = null;
            if (plain) pill.Visibility = Visibility.Hidden;
        }
    }

    private static readonly SolidColorBrush PlainName = Frozen(0.58), PlainChosen = Frozen(1), PlainQuiet = Frozen(0.34), PlainWash = Frozen(0.13);

    private static SolidColorBrush Frozen(double a)
    {
        var b = new SolidColorBrush(Color.FromArgb((byte)Math.Round(a * 255), 255, 255, 255));
        b.Freeze();
        return b;
    }
    private double? pillAt;
    /// <summary>What the rows built last draw (<see cref="Signature"/>).</summary>
    private string? drawn;
    /// <summary>(0.3.118) The rows whose sections were folded out when the rows were last built: a course opening slides its
    /// sections out under it, one closing slides them in, rather than every row below jumping.</summary>
    private HashSet<string> unfolded = new();
    /// <summary>The rows have been built once: the first build shows them as they are, with no slide.</summary>
    private bool everDrawn;
    /// <summary>A course whose sections are sliding out: scrolled into sight once they are out.</summary>
    private string? opening;

    public NavList()
    {
        pill.SetResourceReference(Border.BackgroundProperty, B.Accent);
        pill.RenderTransformOrigin = new Point(0.5, 0.5);
        pill.RenderTransform = new TransformGroup { Children = { pillStretch, pillMove } };
        Canvas.SetTop(pill, 0);
        overlay.Children.Add(pill);
        pill.Visibility = Visibility.Hidden;
        Children.Add(items);
        Children.Add(overlay);
        LayoutUpdated += (_, _) => PlacePill(animate: false);
    }

    /// <summary>The rows built again from the entries, the one chosen marked.</summary>
    public void Set(IEnumerable<NavEntry> entries, string? chosen)
    {
        var list = entries as IReadOnlyList<NavEntry> ?? entries.ToList();
        Set(list, chosen, Signature(list));
    }

    /// <summary>
    /// The entries shown: the rows are built again only when something they draw changed (a count, a course, a course's
    /// sections folded out or in); otherwise they stay as they are — their tour marks and keyboard focus with them — and
    /// only the choice moves, the pill sliding to it.
    /// </summary>
    public void Show(IReadOnlyList<NavEntry> entries, string? chosen)
    {
        var sign = Signature(entries);
        if (sign == drawn) Select(chosen);
        else Set(entries, chosen, sign);
    }

    private void Set(IReadOnlyList<NavEntry> entries, string? chosen, string sign)
    {
        drawn = sign;
        var before = unfolded;
        unfolded = new HashSet<string>();
        var slide = everDrawn && Motion.On && !compact && !plain;
        everDrawn = true;
        items.Children.Clear();
        rows.Clear();
        names.Clear();
        foreach (var e in entries) Add(e, 0, before, slide);
        Select(chosen);
    }

    /// <summary>Everything the entries' rows draw, in order, as words: the same words, the same rows. A course's sections
    /// count only while they are folded out (they are drawn only then).</summary>
    public static string Signature(IEnumerable<NavEntry> entries)
    {
        var s = new System.Text.StringBuilder();
        void Sign(NavEntry e, int depth)
        {
            s.Append(depth).Append(e.Separator ? 'S' : e.Header ? 'H' : 'R').Append('\u001f')
                .Append(e.Key).Append('\u001f').Append(e.Title).Append('\u001f')
                .Append((int)e.Icon).Append('\u001f').Append(e.Tint.ToString()).Append('\u001f')
                .Append(e.Square?.ToString()).Append('\u001f').Append(e.Letter).Append('\u001f').Append(e.Ink?.ToString()).Append('\u001f')
                .Append(e.Picture?.GetHashCode()).Append(e.OwnWindow ? 'W' : '_').Append('\u001f')
                .Append(e.Badge).Append('\u001f').Append(e.BadgeLabel).Append('\u001f').Append(e.Tip).Append('\u001f').Append(e.Folds).Append('\u001f').Append(e.Expanded ? '+' : '-').Append(e.Toggle != null ? 'T' : '_')
                .Append(e.Hover != null ? 'h' : '_').Append('\u001f').Append(e.Spot?.ToString()).Append('\u001e');
            if (e.Expanded && e.Children != null)
                foreach (var c in e.Children) Sign(c, depth + 1);
        }
        foreach (var e in entries) Sign(e, 0);
        return s.ToString();
    }

    private void Add(NavEntry e, int depth) => Add(e, depth, null, false);

    private void Add(NavEntry e, int depth, HashSet<string>? before, bool slide)
    {
        if (e.Separator || (e.Header && compact))
        {
            items.Children.Add(K.Divider().Margin(compact ? 10 : 16, 6, compact ? 10 : 16, 6));
            return;
        }
        if (e.Header)
        {
            // (a heading for Narrator too: Courses, Groups, More from Canvas)
            var head = K.Text(e.Title, Ty.BodyStrong);
            if (plain) head.Foreground = PlainQuiet;
            System.Windows.Automation.AutomationProperties.SetHeadingLevel(head, System.Windows.Automation.AutomationHeadingLevel.Level2);
            items.Children.Add(head.Margin(16, 14, 16, 4));
            return;
        }
        var row = compact ? CompactRow(e) : Row(e, depth);
        rows[e.Key] = row;
        if (e.Spot is { } spot) row.Mark(spot);
        if (e.Hover is { } hover) row.MouseEnter += (_, _) => hover();
        if (e.Prepare is { } prepare) Ahead.On(row, prepare);
        items.Children.Add(row);
        if (compact || e.Children == null) return;
        var was = before?.Contains(e.Key) == true;
        if (e.Expanded)
        {
            unfolded.Add(e.Key);
            if (!slide || was)
            {
                foreach (var c in e.Children) Add(c, depth + 1);
                return;
            }
            // (0.3.118) folded out just now: its sections slide out under it, as the Mac's do — not every row below jumping
            var fold = new Stack { Orientation = Orientation.Vertical, Spacing = 4 };
            var holder = new Border { Child = fold, ClipToBounds = true, Height = 0, Opacity = 0 };
            items.Children.Add(holder);
            var at = items.Children.Count;
            foreach (var c in e.Children) Add(c, depth + 1);
            // (the rows Add put after the holder go into it)
            while (items.Children.Count > at)
            {
                var r = items.Children[at];
                items.Children.RemoveAt(at);
                fold.Children.Add(r);
            }
            opening = e.Key;
            SlideOut(holder, fold);
        }
        else if (slide && was)
        {
            // (folded in just now: its sections slide in under it, a picture of them that takes nothing — not the rows
            //  themselves, gone already)
            var fold = new Stack { Orientation = Orientation.Vertical, Spacing = 4, IsHitTestVisible = false };
            foreach (var c in e.Children) if (!c.Separator && !c.Header) fold.Children.Add(Row(c, depth + 1));
            var holder = new Border { Child = fold, ClipToBounds = true, IsHitTestVisible = false };
            items.Children.Add(holder);
            SlideIn(holder);
        }
    }

    /// <summary>A course's sections sliding out: the space under it opening to their height, they fading in as it does.</summary>
    private void SlideOut(Border holder, FrameworkElement fold)
    {
        void Go()
        {
            holder.Loaded -= Loaded;
            // (their height as they would stand, measured now they are in the window, styled: the holder's own measure
            //  passes them nothing, being 0 tall)
            var w = holder.ActualWidth > 0 ? holder.ActualWidth : items.ActualWidth;
            fold.Measure(new Size(w > 0 ? w : double.PositiveInfinity, double.PositiveInfinity));
            var h = fold.DesiredSize.Height;
            if (h <= 0) { holder.ClearValue(HeightProperty); holder.Opacity = 1; return; }
            Motion.FromTo(holder, OpacityProperty, 0, 1, Motion.Page, Motion.Out);
            Motion.FromTo(holder, HeightProperty, 0, h, Motion.Page, Motion.Out, 0, () =>
            {
                holder.BeginAnimation(HeightProperty, null);
                holder.ClearValue(HeightProperty);
                holder.BeginAnimation(OpacityProperty, null);
                holder.Opacity = 1;
                ShowOpened();
            });
        }
        void Loaded(object? _, RoutedEventArgs __) => Go();
        holder.Loaded += Loaded;
    }

    /// <summary>A course's sections sliding in: the space under it closing, they fading out; then gone.</summary>
    private void SlideIn(Border holder)
    {
        void Loaded(object? _, RoutedEventArgs __)
        {
            holder.Loaded -= Loaded;
            var h = holder.ActualHeight;
            Motion.FromTo(holder, OpacityProperty, 1, 0, Motion.Page * 0.8, Motion.Out);
            Motion.FromTo(holder, HeightProperty, h, 0, Motion.Page, Motion.Out, 0, () => items.Children.Remove(holder));
        }
        holder.Loaded += Loaded;
    }

    /// <summary>A course just opened, its sections out: it and they scrolled into sight, smoothly, only as far as they
    /// need (the course at the top if they are taller than the pane).</summary>
    private void ShowOpened()
    {
        if (opening is not { } key) return;
        opening = null;
        if (rows.TryGetValue(key, out var head) && head.IsVisible) Reveal(head, BlockHeight(key));
    }

    /// <summary>How tall a course's row and its sections are, from the top of its row to the foot of its last section.</summary>
    private double BlockHeight(string key)
    {
        if (!rows.TryGetValue(key, out var head)) return 0;
        var prefix = key + ":";
        double top, bottom;
        try
        {
            top = head.TranslatePoint(new Point(0, 0), items).Y;
            bottom = top + head.ActualHeight;
            foreach (var kv in rows)
                if (kv.Key.StartsWith(prefix, StringComparison.Ordinal) && kv.Value.IsVisible)
                    bottom = Math.Max(bottom, kv.Value.TranslatePoint(new Point(0, kv.Value.ActualHeight), items).Y);
        }
        catch { return head.ActualHeight; }
        return bottom - top;
    }

    /// <summary>
    /// A row (and <paramref name="height"/> of what is under it) scrolled into sight, smoothly and only as far as it must:
    /// nothing moves when it is in sight already; a block taller than the pane shows from its top.
    /// </summary>
    private void Reveal(FrameworkElement row, double height)
    {
        DependencyObject? up = row;
        while (up != null && up is not ScrollViewer) up = VisualTreeHelper.GetParent(up);
        if (up is not ScrollViewer viewer) return;
        double y;
        try { y = row.TranslatePoint(new Point(0, 0), viewer).Y; } catch { return; }
        const double room = 8;
        var h = Math.Max(row.ActualHeight, height);
        double by = 0;
        if (y < room) by = y - room;
        else if (y + h > viewer.ViewportHeight - room) by = Math.Min(y - room, y + h - (viewer.ViewportHeight - room));
        if (Math.Abs(by) < 1) return;
        ScrollTo(viewer, viewer.VerticalOffset + by);
    }

    private static EventHandler? scrolling;

    /// <summary>The pane scrolled to <paramref name="to"/> over the page's own time and curve (at once without motion);
    /// a scroll on its way when another comes is taken over from where it is.</summary>
    private static void ScrollTo(ScrollViewer viewer, double to)
    {
        if (scrolling != null) { CompositionTarget.Rendering -= scrolling; scrolling = null; }
        to = Math.Clamp(to, 0, viewer.ScrollableHeight);
        var from = viewer.VerticalOffset;
        if (!Motion.On || Math.Abs(to - from) < 1) { viewer.ScrollToVerticalOffset(to); return; }
        var started = Environment.TickCount64;
        EventHandler? tick = null;
        tick = (_, _) =>
        {
            var t = Math.Min(1, (Environment.TickCount64 - started) / (double)Motion.Page);
            viewer.ScrollToVerticalOffset(from + (to - from) * Motion.Out.Ease(t));
            if (t < 1) return;
            CompositionTarget.Rendering -= tick;
            if (scrolling == tick) scrolling = null;
        };
        scrolling = tick;
        CompositionTarget.Rendering += tick;
    }

    /// <summary>A row of the compact rail (<see cref="Compact"/>): its symbol (a course's lettered square, a tool's
    /// picture) in the middle of a 40 by 36 button, its count over the symbol's corner, its name and count a tooltip.</summary>
    private Button CompactRow(NavEntry e)
    {
        FrameworkElement glyph;
        // (a course: a square in its own colour with its first letter, as a course's square is drawn elsewhere — the
        //  name it has in the full pane is its tooltip; quiet in Silent mode, as the words there are)
        var square = e.Square ?? (e.Ink != null ? e.Tint : (Color?)null);
        if (square is { } sq && (e.Letter != null || e.Picture != null || e.Square != null))
        {
            var fill = plain ? Color.FromArgb(0x30, 0xff, 0xff, 0xff) : sq;
            FrameworkElement inside = e.Letter != null
                ? new TextBlock { Text = e.Letter, FontSize = 10, FontWeight = FontWeights.SemiBold, Foreground = plain ? PlainChosen : K.Brush(K.InkOn(sq)), FontFamily = K.SmallFace }
                : e.Picture is { } picture ? Picture(picture)
                : K.Icon(e.Icon, 12, K.InkOn(sq), filled: true);
            inside.HorizontalAlignment = HorizontalAlignment.Center;
            inside.VerticalAlignment = VerticalAlignment.Center;
            glyph = new Border { Width = 18, Height = 18, CornerRadius = new CornerRadius(4), Background = K.Brush(fill), Child = inside };
        }
        else if (plain) glyph = new SymbolIcon { Symbol = e.Icon, FontSize = 16, Foreground = PlainName };
        else glyph = K.Icon(e.Icon, 16, e.Tint, filled: true);
        glyph.HorizontalAlignment = HorizontalAlignment.Center;
        glyph.VerticalAlignment = VerticalAlignment.Center;
        var box = new Grid { Width = 40, Height = 36, Background = Brushes.Transparent };
        box.Children.Add(glyph);
        if (e.Badge > 0)
        {
            // (WinUI's InfoBadge over a compact item: the count at the symbol's top right, overlapping its corner)
            var count = new TextBlock { Text = e.Badge > 99 ? "99+" : e.Badge.ToString(), FontSize = 9.5, FontWeight = FontWeights.SemiBold, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
            var badge = new Border
            {
                MinWidth = 14, Height = 14, CornerRadius = new CornerRadius(7), Padding = new Thickness(3, 0, 3, 0),
                HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(24, 4, 0, 0), Child = count,
            };
            if (plain)
            {
                badge.Background = PlainWash;
                count.Foreground = PlainChosen;
            }
            else
            {
                badge.SetResourceReference(Border.BackgroundProperty, B.Accent);
                count.SetResourceReference(TextBlock.ForegroundProperty, B.OnAccent);
            }
            box.Children.Add(badge);
        }
        var b = K.Subtle(box, () =>
        {
            if (e.OpenApart is { } apart && System.Windows.Input.Keyboard.Modifiers == System.Windows.Input.ModifierKeys.Shift) apart();
            else e.Go?.Invoke();
        }, new Thickness(0));
        b.Width = 40;
        b.Height = 36;
        b.HorizontalContentAlignment = HorizontalAlignment.Center;
        b.Margin = new Thickness(4, 0, 4, 0);
        b.HorizontalAlignment = HorizontalAlignment.Left;
        // (its name, as the full pane says it, and what its count counts)
        b.ToolTip = e.Badge > 0 && e.BadgeLabel != null ? $"{e.Tip ?? e.Title} · {e.BadgeLabel}" : e.Tip ?? e.Title;
        System.Windows.Automation.AutomationProperties.SetName(b, e.Badge > 0 && e.BadgeLabel != null ? $"{e.Title}, {e.BadgeLabel}" : e.Title);
        if (e.Menu is { } fill2) Screens.CourseKit.Menu(b, fill2);
        else if (e.OpenApart is { } open)
        {
            var menu = new ContextMenu();
            var item = new System.Windows.Controls.MenuItem { Header = "Open in new window", Icon = new SymbolIcon { Symbol = SymbolRegular.WindowNew24 }, InputGestureText = "Shift+click" };
            item.Click += (_, _) => open();
            menu.Items.Add(item);
            b.ContextMenu = menu;
        }
        return b;
    }

    private Button Row(NavEntry e, int depth)
    {
        FrameworkElement glyph;
        if (plain) glyph = new Border { Width = 16 }; // (0.3.84: Silent mode — words alone, each where it was)
        else if (e.Square is { } sq)
        {
            // (its letter white only where white reads on the course's colour, else near-black: the course cards' rule)
            FrameworkElement inside = e.Letter != null
                ? new TextBlock { Text = e.Letter, FontSize = 10, FontWeight = FontWeights.SemiBold, Foreground = K.Brush(K.InkOn(sq)), HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, FontFamily = K.SmallFace }
                : e.Picture is { } picture ? Picture(picture)
                : K.Icon(e.Icon, 12, K.InkOn(sq), filled: true);
            inside.HorizontalAlignment = HorizontalAlignment.Center;
            inside.VerticalAlignment = VerticalAlignment.Center;
            glyph = new Border { Width = 18, Height = 18, CornerRadius = new CornerRadius(4), Background = K.Brush(sq), Child = inside, VerticalAlignment = VerticalAlignment.Center };
        }
        else if (e.Ink != null) glyph = new Border { Width = 16 }; // (a course: its colour in its name, no glyph)
        else glyph = K.Icon(e.Icon, 16, e.Tint, filled: true);
        var title = K.Text(e.Title, Ty.Body);
        if (plain) title.Foreground = PlainName;
        else if (e.Ink is { } ink) title.Foreground = K.Brush(ink);
        names[e.Key] = title;
        var grid = K.Columns("auto, *, auto, auto", glyph.Col(0), title.Margin(14, 0, 8, 0).Col(1));
        if (e.Badge > 0 && plain)
        {
            // (0.3.84: the count in grey words, no pill)
            var count = new TextBlock { Text = e.Badge > 99 ? "99+" : e.Badge.ToString(), FontSize = 12, Foreground = PlainQuiet, VerticalAlignment = VerticalAlignment.Center, ToolTip = e.BadgeLabel };
            grid.Children.Add(count.Col(2));
        }
        else if (e.Badge > 0)
        {
            var badge = new Border
            {
                MinWidth = 16, Height = 16, CornerRadius = new CornerRadius(8), Padding = new Thickness(5, 0, 5, 0), VerticalAlignment = VerticalAlignment.Center,
                Child = new TextBlock { Text = e.Badge > 99 ? "99+" : e.Badge.ToString(), FontSize = 11, FontWeight = FontWeights.SemiBold, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center },
            };
            badge.SetResourceReference(Border.BackgroundProperty, B.Accent);
            ((TextBlock)badge.Child).SetResourceReference(TextBlock.ForegroundProperty, B.OnAccent);
            badge.ToolTip = e.BadgeLabel;
            grid.Children.Add(badge.Col(2));
        }
        if (e.OwnWindow && !plain) grid.Children.Add(Screens.CourseKit.OwnWindowMark(12, B.Text3).Col(2));
        if (e.Toggle != null && !plain)
        {
            var chev = K.Icon(e.Expanded ? SymbolRegular.ChevronUp20 : SymbolRegular.ChevronDown20, 12, B.Text2);
            var t = K.Subtle(chev, () => e.Toggle(!e.Expanded), new Thickness(6), 4);
            t.Width = 28;
            t.Height = 28;
            t.Margin = new Thickness(4, 0, -6, 0);
            t.ToolTip = e.Expanded ? $"Hide {e.Folds}" : $"Show {e.Folds}";
            System.Windows.Automation.AutomationProperties.SetName(t, (e.Expanded ? $"Hide {e.Folds} of " : $"Show {e.Folds} of ") + e.Title);
            grid.Children.Add(t.Col(3));
        }
        // (Shift+click, as Windows opens a link in a window of its own)
        var b = K.Subtle(grid, () =>
        {
            if (e.OpenApart is { } apart && System.Windows.Input.Keyboard.Modifiers == System.Windows.Input.ModifierKeys.Shift) apart();
            else e.Go?.Invoke();
        }, new Thickness(12 + depth * 28, 0, 8, 0));
        b.Height = 36;
        b.Margin = new Thickness(4, 0, 4, 0);
        b.ToolTip = e.Tip ?? (e.Title.Length > 26 ? e.Title : e.Badge > 0 ? e.BadgeLabel : null);
        System.Windows.Automation.AutomationProperties.SetName(b, e.Badge > 0 && e.BadgeLabel != null ? $"{e.Title}, {e.BadgeLabel}" : e.Title);
        if (e.Menu is { } fill) Screens.CourseKit.Menu(b, fill);
        else if (e.OpenApart is { } open)
        {
            var menu = new ContextMenu();
            var item = new System.Windows.Controls.MenuItem { Header = "Open in new window", Icon = new SymbolIcon { Symbol = SymbolRegular.WindowNew24 }, InputGestureText = "Shift+click" };
            item.Click += (_, _) => open();
            menu.Items.Add(item);
            b.ContextMenu = menu;
        }
        return b;
    }

    /// <summary>A row pressed as a click presses it — the keyboard put on it (so it is in sight, and stays the pane's own
    /// when the window is active again), then what it does — for the screenshot suite (--open more:history). False when
    /// no row has that key.</summary>
    public bool Press(string key)
    {
        if (!rows.TryGetValue(key, out var row)) return false;
        row.Focus();
        row.RaiseEvent(new RoutedEventArgs(System.Windows.Controls.Primitives.ButtonBase.ClickEvent, row));
        return true;
    }

    /// <summary>The school's own picture on a row's square: 13 across, made smaller smoothly from the 64 it comes at.</summary>
    private static FrameworkElement Picture(ImageSource source)
    {
        var image = new System.Windows.Controls.Image { Source = source, Width = 13, Height = 13, Stretch = Stretch.Uniform };
        RenderOptions.SetBitmapScalingMode(image, BitmapScalingMode.HighQuality);
        return image;
    }

    /// <summary>
    /// The row chosen marked. A course's section whose row is not drawn (its sections not read yet, or folded away)
    /// marks its course instead, so the pane always says where the page is; and a row newly chosen is scrolled into
    /// sight (a course's Grades far down its sections).
    /// </summary>
    public void Select(string? key)
    {
        if (selected != null && rows.TryGetValue(selected, out var old)) old.Background = Brushes.Transparent;
        if (plain && selected != null && names.TryGetValue(selected, out var oldName)) oldName.Foreground = PlainName;
        if (key != null && !rows.ContainsKey(key) && key.IndexOf(':') is > 0 and var colon && rows.ContainsKey(key[..colon])) key = key[..colon];
        // (a group whose row is not drawn — the groups folded away, or the compact rail, which lists none — marks Groups)
        if (key != null && !rows.ContainsKey(key) && key.StartsWith("groups/", StringComparison.Ordinal) && rows.ContainsKey("groups")) key = "groups";
        selected = key;
        if (key != null && rows.TryGetValue(key, out var row))
        {
            if (plain)
            {
                // (0.3.84: Silent mode — the one chosen white on a faint wash)
                row.Background = PlainWash;
                if (names.TryGetValue(key, out var name)) name.Foreground = PlainChosen;
            }
            else row.SetResourceReference(Control.BackgroundProperty, B.Subtle);
            if (key != shownKey)
            {
                // (0.3.118) the row chosen brought into sight only when it is out of it, smoothly and only as far as it must —
                // no jump of the course to the pane's top (0.3.26): a course opening is shown with its sections once they
                // have slid out (ShowOpened). Once the pane has settled — its foot and its rows laid out — and only when the
                // choice moved, so a pane scrolled by hand stays put; the row looked up then, not now: the rows may be built
                // again meanwhile, as counts and sections arrive
                shownKey = key;
                Dispatcher.BeginInvoke(System.Windows.Threading.DispatcherPriority.ApplicationIdle, () =>
                {
                    if (opening != null) return;
                    if (selected != null && rows.TryGetValue(selected, out var shown) && shown.IsVisible) Reveal(shown, shown.ActualHeight);
                });
            }
        }
        PlacePill(animate: true);
    }

    /// <summary>The row last scrolled into sight for its choice.</summary>
    private string? shownKey;

    private void PlacePill(bool animate)
    {
        if (plain || selected == null || !rows.TryGetValue(selected, out var row) || !row.IsVisible)
        {
            pill.Visibility = Visibility.Hidden;
            pillAt = null;
            return;
        }
        Point p;
        try { p = row.TranslatePoint(new Point(0, 0), overlay); } catch { return; }
        var y = p.Y + (row.ActualHeight - 16) / 2;
        if (Math.Abs(Canvas.GetLeft(pill) - p.X) > 0.1 || double.IsNaN(Canvas.GetLeft(pill))) Canvas.SetLeft(pill, p.X);
        if (pillAt is { } from && Math.Abs(from - y) < 0.5 && pill.Visibility == Visibility.Visible) return;
        pill.Visibility = Visibility.Visible;
        if (animate && pillAt is { } start && Math.Abs(start - y) > 1 && Motion.On)
        {
            // (WinUI's: the pill stretches toward the row chosen, then settles into it — from wherever it is, if it
            // was on its way somewhere else)
            Motion.To(pillMove, TranslateTransform.YProperty, y, Motion.Page, Motion.Out);
            var stretch = new System.Windows.Media.Animation.DoubleAnimationUsingKeyFrames { Duration = Motion.Ms(Motion.Page) };
            stretch.KeyFrames.Add(new System.Windows.Media.Animation.EasingDoubleKeyFrame(Math.Min(2.5, 1 + Math.Abs(y - start) / 48), System.Windows.Media.Animation.KeyTime.FromPercent(0.35)) { EasingFunction = Motion.Out });
            stretch.KeyFrames.Add(new System.Windows.Media.Animation.EasingDoubleKeyFrame(1, System.Windows.Media.Animation.KeyTime.FromPercent(1)) { EasingFunction = Motion.Out });
            pillStretch.BeginAnimation(ScaleTransform.ScaleYProperty, stretch);
        }
        else
        {
            pillMove.BeginAnimation(TranslateTransform.YProperty, null);
            pillStretch.BeginAnimation(ScaleTransform.ScaleYProperty, null);
            pillMove.Y = y;
        }
        pillAt = y;
    }
}
