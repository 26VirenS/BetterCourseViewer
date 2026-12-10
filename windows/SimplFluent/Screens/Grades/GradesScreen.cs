using System.Globalization;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using System.Windows.Threading;
using Simpl.Engine;
using Simpl.Kit;
using Simpl.Models;
using Simpl.Support;
using Wpf.Ui.Controls;
using Button = System.Windows.Controls.Button;
using TextBlock = System.Windows.Controls.TextBlock;

namespace Simpl.Screens;

/// <summary>
/// Grades (the Mac's GradesView): the term GPA, your goal for it and how it has moved; then (0.3.118, as the Mac's 1.3.231
/// to 1.3.236) every course in a bar — its name in its colour, its score and letter, no rings — and the one picked under
/// it, whole, as its own Grades shows it (CourseGradesScreen, embedded): its rings and total, target and grading scale,
/// What-If, its groups' weights and each group's work on a card of its colour.
/// </summary>
public sealed class GradesScreen : Screen
{
    private const double WideAt = 880;
    /// <summary>(0.3.118) The narrowest a course's tile in the bar is: fewer to a line on a narrow page.</summary>
    private const double TileMin = 150;
    private static readonly CultureInfo Inv = CultureInfo.InvariantCulture;

    private readonly Loader<GradesData> data;
    private readonly DispatcherTimer goalSave = new() { Interval = TimeSpan.FromMilliseconds(500) };
    private double goal = 4;
    private double? goalSeen;
    private bool goalTouched;
    /// <summary>The course shown under the bar (the first until another is picked).</summary>
    private string? picked;
    /// <summary>(0.3.118) The course picked, under the bar, as its own Grades shows it (the Mac's CourseGradesView,
    /// embedded): its rings and total, target and grading scale, What-If, its groups and each group's work.</summary>
    private CourseGradesScreen? panel;
    private string? panelId;
    private FrameworkElement? commands;
    private string? lastSub;

    // what a change of the goal moves, in place (the buttons pressed keep the keyboard)
    private TextBlock? goalText;
    private ContentControl? diffHolder, gpaBarHolder;
    private Button? lower, raise;
    private GradesTrendChart? trend;

    public GradesScreen(Engine.Engine engine) : base(engine)
    {
        data = Watch(new Loader<GradesData>());
        data.Changed += Arrived;
        // the goal, saved half a second after the last change (a run of presses is one save), half up to two places
        goalSave.Tick += (_, _) =>
        {
            goalSave.Stop();
            _ = this.engine.Act("setGoal", new { goal = (double)GradesKit.Half(goal, 2) });
        };
    }

    public override string Title => "Grades";

    /// <summary>The term, how many courses and how many graded items (the Mac's heading line).</summary>
    public override string? Subtitle => data.Data is { } d ? Headline(d) : null;

    /// <summary>More: Open in Canvas, Copy Link (the Mac's toolbar CanvasMenu).</summary>
    public override FrameworkElement? Commands => commands ??= GradesKit.More(engine, () => engine.SchoolUrl(Place.Grades)?.ToString(), () => "Grades");

    public override void Refresh()
    {
        data.Ensure(engine, "grades");
        panel?.Refresh();
    }

    // (the course under the bar goes, comes back and is let go with the page)
    public override void Hide()
    {
        base.Hide();
        panel?.Hide();
    }

    public override void Release()
    {
        panel?.Hide();
        panel?.Release();
        panel = null;
        panelId = null;
        base.Release();
    }

    /// <summary>A score being typed in the course under the bar: Escape leaves its field.</summary>
    public override bool Escape() => panel?.Escape() ?? false;

    /// <summary>What-If on in the course under the bar: no live check meanwhile, and the page kept.</summary>
    public override string? LiveHold => panel?.LiveHold ?? base.LiveHold;

    public override bool Busy => panel?.LiveHold != null;

    private static string Headline(GradesData d)
    {
        var parts = new List<string>();
        if (!string.IsNullOrEmpty(d.Term)) parts.Add(d.Term!);
        parts.Add(d.Rows.Count == 1 ? "1 course" : $"{d.Rows.Count} courses");
        if (d.Items.Count > 0) parts.Add(d.Items.Count == 1 ? "1 graded item" : $"{d.Items.Count} graded items");
        return string.Join(" · ", parts);
    }

    /// <summary>The grades came: the goal as the page keeps it (unless one is being saved), the picked course's own grades read.</summary>
    private void Arrived()
    {
        if (data.Data is not { } d) return;
        if (!goalSave.IsEnabled && (goalSeen is not { } seen || Math.Abs(seen - d.Goal) > 0.0001))
        {
            goal = Math.Clamp(d.Goal, 0, 4);
            goalSeen = d.Goal;
        }
        // (the screenshot suite: --open grades:101 opens that course's grades; --open grading-scale the shown course's scale)
        if (Launch.Take("grades:") is { } id && d.Rows.Any(r => r.Id == id)) engine.Go(Place.Section($"courses/{id}", "grades"));
        else if (d.Rows.Count > 0 && Launch.Take("grading-scale") != null)
        {
            var r = Shown(d);
            Application.Current.Dispatcher.BeginInvoke(DispatcherPriority.ApplicationIdle, () => GradesSheets.Scale(engine, r.Id, r.Code, r.Scale ?? d.Scale, r.OwnScale == true, r.ScaleWords, r.ScaleBack));
        }
    }

    private GradeRow Shown(GradesData d) => d.Rows.FirstOrDefault(r => r.Id == picked) ?? d.Rows[0];

    /// <summary>How many of <paramref name="n"/> courses go on a line of the bar: up to eight, two lines past eight (split
    /// evenly, 9 as 5 and 4), fewer where the page is too narrow for them.</summary>
    private static int PerLine(int n, double w)
    {
        var per = n <= 8 ? n : (n + 1) / 2;
        var fit = Math.Max(1, (int)Math.Floor((Math.Max(320, w) - 16 + 6) / (TileMin + 6)));
        return Math.Max(1, Math.Min(per, fit));
    }

    protected override bool LayoutChanges(double before, double now)
    {
        // (the course under the bar follows the page's width as its own page would)
        panel?.SetWidth(now, WindowWidth);
        var n = data.Data?.Rows.Count ?? 0;
        return (before >= WideAt) != (now >= WideAt) || PerLine(n, before) != PerLine(n, now);
    }

    protected override FrameworkElement Build()
    {
        var sub = Subtitle;
        if (sub != lastSub) { lastSub = sub; HeaderChange(); }
        trend = null;
        if (data.Data is not { } d) return K.LoadState(data.Error, () => data.Reload(engine, "grades"));
        var w = Math.Max(320, Width);
        // (0.3.118, as the Mac's 1.3.231–1.3.236: the term, every course in a bar, the one picked under it, whole — no list
        //  with a summary beside it, no Item grades)
        var page = new Stack { Orientation = Orientation.Vertical, Spacing = 28 };
        page.Children.Add(Summary(d, w));
        page.Children.Add(Courses(d, w));
        return page;
    }

    // ---- the term: GPA, goal, trend ----

    /// <summary>The term GPA, the goal and the trend: side by side on a wide page, the trend under the other two on a narrow
    /// one. The GPA and the goal keep to 540 across on a wide page, the trend or not, so their words stay together.</summary>
    private FrameworkElement Summary(GradesData d, double w)
    {
        var pair = K.Columns("*, 18, *", GpaCard(d).Col(0), GoalCard(d).Col(2));
        var points = TrendPoints(d.Trend);
        if (points.Count < 2) return w >= WideAt ? K.Columns("540, *", pair.Col(0)) : pair;
        var a = d.MinY ?? 2.4;
        var b = d.MaxY ?? 4;
        var lo = Math.Min(a, b);
        var hi = Math.Max(a, b);
        if (hi <= lo) hi = lo + 1;
        var trendCard = TrendCard(points, lo, hi);
        if (w >= WideAt) return K.Columns("540, 18, *", pair.Col(0), trendCard.Col(2));
        return K.V(18, pair, trendCard);
    }

    /// <summary>The page's snapshots as days, oldest first (one a day), each with its readout as the engine writes it
    /// ("Oct 12 · 3.43").</summary>
    private static List<(DateTime Day, double Gpa, string Label)> TrendPoints(List<TrendPoint>? trend)
    {
        var seen = new HashSet<DateTime>();
        var list = new List<(DateTime, double, string)>();
        foreach (var p in trend ?? new())
        {
            if (!double.IsFinite(p.Gpa) || !DateTime.TryParseExact(p.Date, "yyyy-MM-dd", Inv, DateTimeStyles.None, out var day) || !seen.Add(day)) continue;
            var date = !string.IsNullOrEmpty(p.DateText) ? p.DateText : day.ToString(day.Year == DateTime.Today.Year ? "MMM d" : "MMM d, yyyy", Inv);
            var gpa = !string.IsNullOrEmpty(p.GpaText) ? p.GpaText : GradesKit.Gpa(p.Gpa);
            list.Add((day, p.Gpa, $"{date} · {gpa}"));
        }
        return list.OrderBy(p => p.Item1).ToList();
    }

    // ---- the GPA as the engine rounds it, and the goal against it ----

    /// <summary>The GPA as it is shown — rounded once, half up to two places (3.425 is 3.43) — for everything worked out
    /// from it here (the bar, the gap to a goal being moved), so the figures on the page add up. Null without one.</summary>
    private static double? ShownGpa(GradesData d) => d.GpaShown ?? (d.Gpa is { } g ? (double)GradesKit.Half(g, 2) : null);

    /// <summary>The GPA in words: the engine's ("3.43"; "–" with none).</summary>
    private static string GpaWords(GradesData d) =>
        !string.IsNullOrEmpty(d.GpaText) ? d.GpaText! : d.Gpa is { } g ? GradesKit.Gpa(g) : "–";

    /// <summary>The goal as it is saved: the page's words for it, until it is moved here.</summary>
    private string GoalWords(GradesData d) =>
        Math.Abs(goal - d.Goal) < 0.0001 && !string.IsNullOrEmpty(d.GoalText) ? d.GoalText! : GradesKit.Gpa(goal);

    /// <summary>
    /// How far the GPA shown is from the goal, worked out from the two as they are shown (3.43 and 4.00: 0.57 below goal),
    /// signed: the engine's own line for the goal it has saved, the same sum here while the goal is being moved. Null
    /// without a GPA.
    /// </summary>
    private (string Words, bool Up)? Gap(GradesData d)
    {
        if (Math.Abs(goal - d.Goal) < 0.0001 && !string.IsNullOrEmpty(d.GoalLine))
            return (d.GoalLine!, (d.GoalGap ?? 0) >= 0);
        if (ShownGpa(d) is not { } shown) return null;
        var gap = GradesKit.Half(shown, 2) - GradesKit.Half(goal, 2);
        var words = gap < 0 ? $"{(-gap).ToString("0.00", Inv)} below goal" : gap > 0 ? $"+{gap.ToString("0.00", Inv)} above goal" : "On your goal";
        return (words, gap >= 0);
    }

    private FrameworkElement GpaCard(GradesData d)
    {
        // (what the GPA is made of, and what it leaves out — a total the instructor hides — as the engine says it)
        var scored = d.Rows.Count(r => r.Pct != null);
        var counted = !string.IsNullOrEmpty(d.GpaNote) ? d.GpaNote!
            : scored == 0 ? "No course has a score yet." : $"From {scored} {(scored == 1 ? "course" : "courses")}, each counting equally.";
        var number = new TextBlock { TextWrapping = TextWrapping.NoWrap }.Tabular();
        var main = new Run(GpaWords(d)) { FontSize = 40, FontWeight = FontWeights.SemiBold, FontFamily = K.DisplayFace };
        main.SetResourceReference(TextElement.ForegroundProperty, B.Text);
        var tail = new Run("  of 4.00") { FontSize = 14, FontFamily = K.TextFace };
        tail.SetResourceReference(TextElement.ForegroundProperty, B.Text2);
        number.Inlines.Add(main);
        number.Inlines.Add(tail);
        gpaBarHolder = new ContentControl { Focusable = false, IsTabStop = false, Content = GpaBar(d) };
        var v = K.V(10, GradesKit.CardHeading("Term GPA", "4.0 scale"), number, gpaBarHolder, K.Wrapped(counted, Ty.Caption, B.Text2));
        var card = K.Card(v, new Thickness(18));
        AutomationProperties.SetName(card, $"Term GPA {(ShownGpa(d) != null ? GpaWords(d) : "none yet")} of 4.00. {counted}");
        return card;
    }

    /// <summary>The GPA out of 4, green at or above the goal and orange under it, the goal a tick across it.</summary>
    private FrameworkElement GpaBar(GradesData d)
    {
        var shown = ShownGpa(d);
        var color = shown != null ? K.Tone(Gap(d)?.Up == true ? "green" : "orange") : Appearance.Accent;
        return GradesKit.Bar(shown / 4, color, 8, goal / 4, "grades:gpa");
    }

    private FrameworkElement GoalCard(GradesData d)
    {
        goalText = new TextBlock { Text = GoalWords(d), FontSize = 40, FontWeight = FontWeights.SemiBold, FontFamily = K.DisplayFace, VerticalAlignment = VerticalAlignment.Center }.Tabular();
        goalText.Fg(B.Text);
        diffHolder = new ContentControl { Focusable = false, IsTabStop = false, Content = Diff(d) };
        var row = K.H(14, goalText, Stepper());
        var v = K.V(10, GradesKit.CardHeading("Goal", "saved as you change it"), row, diffHolder);
        return K.Card(v, new Thickness(18));
    }

    /// <summary>The goal's stepper (two buttons in one control's frame): 0 to 4, in twentieths.</summary>
    private FrameworkElement Stepper()
    {
        lower = K.IconButton(SymbolRegular.Subtract24, () => Step(-0.05), "Lower your goal", 14, 32);
        raise = K.IconButton(SymbolRegular.Add24, () => Step(0.05), "Raise your goal", 14, 32);
        lower.IsEnabled = goal > 0;
        raise.IsEnabled = goal < 4;
        var line = new Border { Width = 1, Margin = new Thickness(0, 7, 0, 7) }.Bg(B.Divider);
        var box = new Border { Child = K.H(0, lower, line, raise), CornerRadius = new CornerRadius(4), Padding = new Thickness(1), VerticalAlignment = VerticalAlignment.Center };
        box.Bg(B.Control).Stroke(B.ControlStroke);
        box.ToolTip = "Raise or lower your goal";
        return box;
    }

    /// <summary>Above or below the goal, by how much (green or orange), or that there is no score yet.</summary>
    private FrameworkElement Diff(GradesData d)
    {
        if (Gap(d) is not { } gap) return K.Text("No score to compare yet", Ty.Body, B.Text2);
        var up = gap.Up;
        var color = K.Tone(up ? "green" : "orange");
        var words = K.Text(gap.Words, Ty.Body).Tabular();
        words.FontWeight = FontWeights.Medium;
        words.Foreground = K.Brush(K.Darkened(color));
        return K.H(6, K.Icon(up ? SymbolRegular.ArrowCircleUp24 : SymbolRegular.ArrowCircleDown24, 18, color, filled: true), words);
    }

    /// <summary>The goal moved: shown at once (the number, above or below, the bar's colour and tick, the trend's rule); saved soon.</summary>
    private void Step(double by)
    {
        var g = Math.Clamp((double)GradesKit.Half(goal + by, 2), 0, 4);
        if (Math.Abs(g - goal) < 0.0001) return;
        goal = g;
        if (data.Data is { } d)
        {
            if (goalText != null) goalText.Text = GoalWords(d);
            if (diffHolder != null) diffHolder.Content = Diff(d);
            if (gpaBarHolder != null) gpaBarHolder.Content = GpaBar(d);
        }
        trend?.SetGoal(goal);
        if (lower != null) lower.IsEnabled = goal > 0;
        if (raise != null) raise.IsEnabled = goal < 4;
        if (data.Data is not { } saved || (Math.Abs(g - saved.Goal) <= 0.001 && !goalTouched)) return;
        goalTouched = true;
        goalSave.Stop();
        goalSave.Start();
    }

    private FrameworkElement TrendCard(List<(DateTime Day, double Gpa, string Label)> points, double lo, double hi)
    {
        var readout = K.Text("", Ty.Caption, B.Text2).Tabular();
        trend = new GradesTrendChart(points, lo, hi, goal, readout);
        return K.Card(K.V(10, GradesKit.CardHeadingWith("Trend", readout), trend), new Thickness(18));
    }

    // ---- the courses: a bar, and the one picked under it ----

    /// <summary>Every course in a bar, always in sight, and the one picked under it as its own Grades shows it.</summary>
    private FrameworkElement Courses(GradesData d, double w)
    {
        var v = new Stack { Orientation = Orientation.Vertical, Spacing = 0 };
        v.Children.Add(Heading.Section("Courses", d.Rows.Count == 0 ? null : "Pick a course to see all of it"));
        if (d.Rows.Count == 0)
        {
            v.Children.Add(K.Card(K.Empty(SymbolRegular.Library24, "No current courses.")));
            return v;
        }
        var shown = Shown(d);
        v.Children.Add(CourseBar(d, w, shown));
        var p = PanelFor(shown.Id);
        p.SetWidth(w, WindowWidth);
        if (!Away) p.Show();
        Detach(p.View);
        p.View.Margin = new Thickness(0, 18, 0, 0);
        v.Children.Add(p.View);
        return v;
    }

    /// <summary>The course under the bar: the one kept, or made for the course picked (the one before it let go).</summary>
    private CourseGradesScreen PanelFor(string id)
    {
        if (panel != null && panelId == id) return panel;
        if (panel != null) { panel.Hide(); panel.Release(); }
        panel = new CourseGradesScreen(engine, $"courses/{id}", embedded: true);
        panelId = id;
        return panel;
    }

    private static void Detach(FrameworkElement e)
    {
        switch (e.Parent)
        {
            case Panel p: p.Children.Remove(e); break;
            case ContentControl c: c.Content = null; break;
            case Decorator dd: dd.Child = null; break;
        }
    }

    /// <summary>The bar: a tile a course, in one card, as many to a line as <see cref="PerLine"/> says.</summary>
    private FrameworkElement CourseBar(GradesData d, double w, GradeRow shown)
    {
        var per = PerLine(d.Rows.Count, w - 16);
        var grid = new Grid();
        for (var c = 0; c < per; c++)
        {
            if (c > 0) grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(6) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        }
        var lines = (d.Rows.Count + per - 1) / per;
        for (var r = 0; r < lines; r++)
        {
            if (r > 0) grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(6) });
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        }
        for (var k = 0; k < d.Rows.Count; k++)
        {
            var tile = CourseTile(d.Rows[k], d.Rows[k].Id == shown.Id);
            Grid.SetColumn(tile, (k % per) * 2);
            Grid.SetRow(tile, (k / per) * 2);
            grid.Children.Add(tile);
        }
        AutomationProperties.SetName(grid, "Courses");
        return K.Card(grid, new Thickness(8), 12);
    }

    /// <summary>A course in the bar: its name in its colour, its other name, its score and letter (no rings); the one
    /// picked in a wash and a ring of its colour. Pressed, it is the one shown under the bar.</summary>
    private FrameworkElement CourseTile(GradeRow r, bool on)
    {
        var color = K.Hex(r.Color);
        var name = K.Text(r.Code, Ty.BodyStrong);
        name.Foreground = K.Brush(K.Darkened(color));
        name.TextTrimming = TextTrimming.CharacterEllipsis;
        var words = K.V(2, name);
        if (GradesKit.SecondName(r) is { } alt)
        {
            var second = K.Text(alt, Ty.Caption, B.Text2);
            second.TextTrimming = TextTrimming.CharacterEllipsis;
            words.Children.Add(second);
        }
        var score = K.Text(GradesKit.Percent(r.PctText, r.Pct), Ty.Subtitle, r.Pct == null ? B.Text2 : B.Text).Tabular();
        var line = K.H(6, score.Align(HorizontalAlignment.Left, VerticalAlignment.Center));
        if (r.Letter is { } l) line.Children.Add(GradesKit.Letter(l).Align(HorizontalAlignment.Left, VerticalAlignment.Center));
        else if (GradesKit.Why(r) is { } why)
        {
            var note = K.Text(why, Ty.Caption, B.Text2);
            note.TextTrimming = TextTrimming.CharacterEllipsis;
            line.Children.Add(note.Align(HorizontalAlignment.Left, VerticalAlignment.Center));
        }
        words.Children.Add(line.Margin(0, 3, 0, 0));
        var face = new Border { Child = words, Padding = new Thickness(11, 10, 11, 10), CornerRadius = new CornerRadius(10), BorderThickness = new Thickness(1.5) };
        if (on)
        {
            face.Background = K.Brush(K.WithAlpha(color, Appearance.Dark ? 0.16 : 0.12));
            face.BorderBrush = K.Brush(color);
        }
        else face.BorderBrush = Brushes.Transparent;
        var b = K.Subtle(face, () => Pick(r.Id), new Thickness(0), 10);
        b.HorizontalContentAlignment = HorizontalAlignment.Stretch;
        b.ToolTip = GradesKit.Why(r) is { } tipWhy ? $"{r.Code}: {tipWhy}" : $"{r.Code}: its groups and every grade";
        AutomationProperties.SetName(b, Spoken(r));
        AutomationProperties.SetItemStatus(b, on ? "Selected" : "");
        b.ContextMenu = CourseMenu(r);
        return b;
    }

    private void Pick(string id)
    {
        if (id == picked) return;
        picked = id;
        Render();
    }

    private static string Spoken(GradeRow r)
    {
        var score = r.Pct != null ? GradesKit.Percent(r.PctText, r.Pct).Replace("%", " percent") : GradesKit.Why(r) ?? "no score";
        var letter = r.Letter is { } l ? $", {l}" : "";
        return $"{r.Code}, {score}{letter}, {GradesKit.GradedLine(r)}";
    }

    /// <summary>A course's menu: Open course, Course grades; Open in Canvas, Copy link.</summary>
    private ContextMenu? CourseMenu(GradeRow r)
    {
        var link = r.Url ?? $"/courses/{r.Id}/grades";
        return GradesKit.Menu(new object[]
        {
            GradesKit.Item("Open course", SymbolRegular.ArrowUpRight24, () => engine.Go(Place.Home($"courses/{r.Id}"))),
            GradesKit.Item("Course grades", SymbolRegular.DataBarVertical24, () => engine.Go(Place.Section($"courses/{r.Id}", "grades"))),
            new Separator(),
            GradesKit.Item($"Open in {engine.LmsName}", SymbolRegular.Globe24, () => engine.OpenWebScreen(link, r.Code)),
            GradesKit.Item("Copy link", SymbolRegular.Link24, () => GradesKit.Copy(engine, link)),
        });
    }

    /// <summary>An assignment's letter on the course's scale, from the score it has.</summary>
    internal static string? LetterOf(CGRow r, List<ScaleStep> scale)
    {
        if (r.Effective is not { } e || r.Possible <= 0) return null;
        var p = e / r.Possible * 100;
        return scale.FirstOrDefault(s => p >= s.Min)?.Letter ?? scale.LastOrDefault()?.Letter;
    }
}
