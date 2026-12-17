using System.Globalization;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using Simpl.Kit;
using Wpf.Ui.Controls;
using TextBlock = System.Windows.Controls.TextBlock;
using TextBox = Wpf.Ui.Controls.TextBox;

namespace Simpl.Screens;

// (0.3.126) Practice this quiz (the Mac's QuizPractice.swift, 1.4.15; the web's 2.99.167): every question of a finished
// attempt asked again, right or wrong, one at a time, each checked the moment it is answered — from what the feedback
// knows and no more. Where the right answer shows, that is right and the rest wrong; where only the answer given is known
// to be wrong, that one is wrong and the rest can't be told. The engine works out what is known (quiz.js practiceOf, as
// native-app.js quizFeedback's `practice`); an answer is judged here as the web and the Mac judge it (quiz.js
// practiceCheck, QuizModels.swift's QuizFeedback.Practice.check). Every answer lives in the pane's memory only: never
// written anywhere (no settings, no file, nothing sent), and gone once the popup closes.

/// <summary>A question as there is to practise it: what can be answered, and what is known of each answer.</summary>
public sealed class QuizPractice
{
    public sealed class Choice
    {
        public string Id { get; set; } = "";
        public string Letter { get; set; } = "";
        public string Text { get; set; } = "";
        public string Html { get; set; } = "";
    }

    /// <summary>One thing known: an option (<c>id</c>) or an answer in words or figures (<c>text</c>, with
    /// <c>lo</c>…<c>hi</c> for a figure) is "right", "wrong" or "partial".</summary>
    public sealed class Known
    {
        public string? Id { get; set; }
        public string? Text { get; set; }
        public double? Lo { get; set; }
        public double? Hi { get; set; }
        public string Mark { get; set; } = "";
    }

    /// <summary>A thing to answer: the question itself, an item to match, a blank. <c>input</c> is "pick" (one of the
    /// choices), "picks" (any of them), "text" or "number". Anything not in the marks is <c>others</c> ("wrong"), or can't
    /// be told (null).</summary>
    public sealed class Slot
    {
        public string? Label { get; set; }
        public string Html { get; set; } = "";
        public string Input { get; set; } = "text";
        public List<Choice>? Choices { get; set; }
        public List<Known> Marks { get; set; } = new();
        public string? Others { get; set; }
        /// <summary>The attempt's own answer here (an option's id, ids joined by commas, or words).</summary>
        public string? Mine { get; set; }
    }

    /// <summary>What an answer comes to: the question's result ("right", "wrong", "partial", "unknown") and each slot's.</summary>
    public sealed record Checked(string Result, List<string?> Marks);

    /// <summary>"choice", "multi", "match", "dropdowns", "blanks", "text", "number" or "open" (nothing to check against).</summary>
    public string Kind { get; set; } = "open";
    public List<Slot> Slots { get; set; } = new();
    /// <summary>How the attempt's own answer was marked.</summary>
    public string? MineMark { get; set; }
    /// <summary>Whether a right answer is known for every slot (Show answer).</summary>
    public bool RightKnown { get; set; }

    /// <summary>An answer checked: a value a slot — an option's id, the ids ticked joined by commas, or the words typed.</summary>
    public Checked Check(IReadOnlyList<string> values)
    {
        string V(int i) => i < values.Count ? values[i] : "";
        var marks = Slots.Select((s, i) => MarkOf(s, V(i))).ToList();
        string result;
        if (marks.Count > 0 && marks.All(m => m != null))
            result = marks.All(m => m == "right") ? "right" : marks.All(m => m == "wrong") ? "wrong" : "partial";
        else if (MineMark is { } mine && Slots.Select((s, i) => Same(s, V(i))).All(x => x))
            result = mine; // (the attempt's own answer, as it was marked)
        else if (marks.Any(m => m is "wrong" or "partial"))
            result = marks.Any(m => m is "right" or "partial") ? "partial" : "wrong";
        else
            result = "unknown";
        return new Checked(result, marks);
    }

    public static List<string> Ids(string v) => v.Split(',', StringSplitOptions.RemoveEmptyEntries).ToList();

    private static readonly Regex NumberShape = new(@"^[-+]?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?$", RegexOptions.CultureInvariant);

    /// <summary>A number as typed or as Canvas writes one ("1,250", "−3.15"), or null.</summary>
    public static double? Number(string t)
    {
        var s = t.Trim().Replace('\u2212', '-').Replace(",", "");
        if (!NumberShape.IsMatch(s)) return null;
        return double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out var d) ? d : null;
    }

    private static string Words(string? s) => string.Join(' ', (s ?? "").Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries)).ToLowerInvariant();

    private static bool Nearly(double n, double lo, double hi)
    {
        var eps = 1e-9 * Math.Max(1, Math.Max(Math.Abs(lo), Math.Abs(hi)));
        return n >= lo - eps && n <= hi + eps;
    }

    /// <summary>What is known of one slot's answer: "right", "wrong", "partial", or null where it can't be told.</summary>
    public static string? MarkOf(Slot s, string v)
    {
        if (s.Input == "picks")
        {
            if (s.Choices is not { Count: > 0 } cs || s.Marks.Count < cs.Count) return null;
            var picked = Ids(v).ToHashSet();
            var right = s.Marks.Where(m => m.Mark == "right" && m.Id != null).Select(m => m.Id!).ToHashSet();
            var hits = picked.Count(right.Contains);
            if (hits == right.Count && picked.Count == right.Count) return "right";
            return hits > 0 ? "partial" : "wrong";
        }
        var t = v.Trim();
        if (t.Length == 0) return null;
        if (s.Input == "pick") return s.Marks.FirstOrDefault(m => m.Id == t)?.Mark ?? s.Others;
        var n = Number(t);
        var hit = s.Marks.FirstOrDefault(m => m.Lo is { } lo && m.Hi is { } hi ? n is { } x && Nearly(x, lo, hi) : Words(m.Text) == Words(t));
        return hit?.Mark ?? s.Others;
    }

    /// <summary>An answer to the slot the same as the attempt's own.</summary>
    public static bool Same(Slot s, string v)
    {
        if (s.Input == "picks")
        {
            var sorted = Ids(v);
            sorted.Sort(string.CompareOrdinal);
            return string.Join(",", sorted) == (s.Mine ?? "");
        }
        var t = v.Trim();
        if (s.Mine is not { } mine) return t.Length == 0;
        if (t.Length == 0) return false;
        if (s.Input == "pick") return t == mine;
        if (s.Input == "number" && Number(t) is { } a && Number(mine) is { } b) return Nearly(a, b, b);
        return Words(t) == Words(mine);
    }
}

/// <summary>
/// Practice this quiz, in the feedback's page in place of the questions: one question at a time — a choice checked as it
/// is picked; anything else with Check (or Enter). Once checked: the verdict, the worked solution, and Try again or Show
/// answer. ← and → go between questions; Shuffle asks them in another order; the end says how the first tries went and
/// practises the missed ones again. Every bit of it lives in this object; nothing is kept once the pane lets it go.
/// </summary>
internal sealed class QuizPracticeView
{
    /// <summary>A question's answer so far: a value a slot, what it came to once checked, the first try's result, and
    /// whether its right answer is shown.</summary>
    private sealed class Answer
    {
        public string[] Values = Array.Empty<string>();
        public QuizPractice.Checked? Checked;
        public string? First;
        public bool Shown;
    }

    private readonly QuizSheet s;
    private readonly List<QuizFeedback.Row> items;
    private readonly Action done;
    private List<int> deck;
    private readonly Dictionary<int, Answer> answers = new();
    private int at;
    private bool finished, shuffled, forward = true;

    private readonly TextBlock count = K.Text("", Ty.Body, B.Text2);
    private readonly Border fill = new() { CornerRadius = new CornerRadius(2), HorizontalAlignment = HorizontalAlignment.Left };
    private readonly Grid bar;
    private readonly ContentControl stage = new() { Focusable = false, HorizontalContentAlignment = HorizontalAlignment.Stretch };
    private readonly Wpf.Ui.Controls.Button shuffleButton;
    private Wpf.Ui.Controls.Button? checkButton;

    public FrameworkElement View { get; }

    /// <summary>The questions there are to practise: every one the feedback has (whatever the filter shows).</summary>
    public static List<QuizFeedback.Row> Items(IEnumerable<QuizFeedback.Row> rows) => rows.Where(r => r.Practice != null).ToList();

    public QuizPracticeView(QuizSheet s, List<QuizFeedback.Row> rows, Action done)
    {
        this.s = s;
        this.done = done;
        items = Items(rows);
        deck = items.Select(r => r.N).ToList();

        count.Digits();
        System.Windows.Automation.AutomationProperties.SetLiveSetting(count, System.Windows.Automation.AutomationLiveSetting.Polite);
        shuffleButton = QuizUi.Button("Shuffle", () => SetShuffled(!shuffled), icon: SymbolRegular.ArrowShuffle24);
        shuffleButton.ToolTip = "Ask the questions in another order";
        var doneButton = QuizUi.Button("Done", done);
        doneButton.ToolTip = "Back to the feedback";
        var head = K.Columns("*, auto",
            K.V(4, K.Text("Practice this quiz", Ty.Title), count).Col(0),
            K.H(8, shuffleButton, doneButton).Align(HorizontalAlignment.Right, VerticalAlignment.Center).Col(1));

        fill.Background = K.Brush(s.Tint);
        var track = new Border { CornerRadius = new CornerRadius(2) }.Bg(B.Subtle);
        bar = new Grid { Height = 4, Children = { track, fill } };
        System.Windows.Automation.AutomationProperties.SetName(bar, "Progress");

        var note = K.H(6, K.Icon(SymbolRegular.LockClosed24, 12, B.Text2), K.Text("Checked against this attempt’s feedback, only while it is open. Nothing is saved.", Ty.Caption, B.Text2));
        View = K.V(16, head, bar, stage, note);
        bar.SizeChanged += (_, _) => Progress(false);
        Draw();
        // (how many, never what: the questions' words and the answers go nowhere)
        Support.Log.Write($"practice: {deck.Count} question(s) to practise");
        AnswerForShot();
    }

    private QuizFeedback.Row? Current => at >= 0 && at < deck.Count ? items.FirstOrDefault(r => r.N == deck[at]) : null;

    private Answer AnswerOf(QuizFeedback.Row r)
    {
        if (!answers.TryGetValue(r.N, out var a))
        {
            a = new Answer { Values = Enumerable.Repeat("", r.Practice?.Slots.Count ?? 0).ToArray() };
            answers[r.N] = a;
        }
        return a;
    }

    // ---- the keys (the popup's, before the focused control's) ----

    public void Keys(KeyEventArgs e)
    {
        if (QuizUi.Typing() || Keyboard.Modifiers != ModifierKeys.None) return;
        switch (e.Key)
        {
            case Key.Left: Step(-1); e.Handled = true; return;
            case Key.Right: Step(1); e.Handled = true; return;
        }
    }

    /// <summary>What Enter does where nothing else takes it: Check, or on to the next question once it is checked.</summary>
    public void Enter()
    {
        if (finished || Current is not { } r || r.Practice is not { } p) return;
        if (AnswerOf(r).Checked != null || p.Kind == "open") Step(1);
        else if (p.Kind != "choice") Check(r);
    }

    /// <summary>A question's tile pressed in the column at the side: that question shown (put back in at the end if a
    /// round of the missed ones had left it out).</summary>
    public void GoTo(int n)
    {
        var i = deck.IndexOf(n);
        if (i < 0)
        {
            if (items.All(r => r.N != n)) return;
            deck.Add(n);
            i = deck.Count - 1;
        }
        Show(i);
    }

    // ---- the head ----

    /// <summary>How the first tries went, over the questions being practised.</summary>
    private Dictionary<string, int> Tally()
    {
        var t = new Dictionary<string, int>();
        foreach (var n in deck)
            if (answers.TryGetValue(n, out var a) && a.First is { } f) t[f] = t.GetValueOrDefault(f) + 1;
        return t;
    }

    private void Head()
    {
        if (finished) count.Text = $"{deck.Count} {(deck.Count == 1 ? "question" : "questions")}";
        else
        {
            var t = Tally();
            var line = new List<string> { $"Question {at + 1} of {deck.Count}" };
            foreach (var (k, word) in new[] { ("right", "right"), ("partial", "partly right"), ("wrong", "wrong"), ("unknown", "can’t tell") })
                if (t.GetValueOrDefault(k) > 0) line.Add($"{t[k]} {word}");
            count.Text = string.Join(" · ", line);
        }
        shuffleButton.Appearance = shuffled ? ControlAppearance.Primary : ControlAppearance.Secondary;
        System.Windows.Automation.AutomationProperties.SetName(shuffleButton, shuffled ? "Shuffle, on" : "Shuffle, off");
        System.Windows.Automation.AutomationProperties.SetItemStatus(bar, finished ? "Finished" : $"Question {at + 1} of {deck.Count}");
        Progress(true);
    }

    private void Progress(bool animate)
    {
        var share = deck.Count == 0 ? 0 : finished ? 1 : (double)at / deck.Count;
        var to = Math.Max(5, bar.ActualWidth * share);
        if (animate && fill.ActualWidth > 0) Motion.To(fill, FrameworkElement.WidthProperty, to, Motion.Medium, Motion.Out);
        else { fill.BeginAnimation(FrameworkElement.WidthProperty, null); fill.Width = to; }
    }

    // ---- drawing ----

    /// <summary>The question shown afresh: sliding in from the side it is gone to (<paramref name="slide"/>), or in place
    /// once it is checked.</summary>
    private void Draw(bool slide = true)
    {
        Head();
        checkButton = null;
        if (finished)
        {
            var end = End();
            stage.Content = end;
            Motion.Enter(end, 0, 12, 300);
            Support.Shot.Moved();
            return;
        }
        if (Current is not { } r || r.Practice is not { } p) return;
        var card = Card(r, p);
        stage.Content = K.V(14, card, Controls(r, p));
        if (slide) Motion.SlideIn(card, forward, 36);
        Support.Shot.Moved();
    }

    private Border Card(QuizFeedback.Row r, QuizPractice p)
    {
        var a = AnswerOf(r);
        var v = K.V(18, K.Text($"Question {r.N}", Ty.BodyStrong, B.Text2), QuizUi.Rich(s.Engine, r.Html, 17));
        switch (p.Kind)
        {
            case "open":
                var why = K.Wrapped("Nothing to check here — this one is answered in your own words, and your instructor marks it.", Ty.Body, B.Text2);
                v.Children.Add(Soft(K.Columns("auto, *", MarkDot("unknown", 22).Col(0), why.Margin(10, 0, 0, 0).Col(1))));
                break;
            case "choice" or "multi":
                if (p.Slots.FirstOrDefault() is { } first) v.Children.Add(Options(r, first, a));
                break;
            default:
                v.Children.Add(SlotRows(r, p, a));
                break;
        }
        if (a.Checked is { } c) v.Children.Add(Verdict(c, p));
        if ((a.Checked != null || p.Kind == "open") && r.Solution is { } sol)
        {
            var head = K.H(8, K.Icon(SymbolRegular.Lightbulb24, 16, B.Text), K.Text("Worked solution", Ty.BodyStrong));
            FrameworkElement text = sol.Html.Length > 0 ? QuizUi.Rich(s.Engine, sol.Html, 15) : K.Wrapped(sol.Text, Ty.Body);
            v.Children.Add(QuizUi.Edge(K.V(8, head, text), s.Tint, 0.55));
        }
        var b = new Border
        {
            CornerRadius = new CornerRadius(12),
            BorderThickness = new Thickness(1),
            Padding = new Thickness(28, 22, 28, 26),
            Child = v,
            RenderTransform = new TranslateTransform(),
        };
        b.Bg(B.Card);
        b.Stroke(B.CardStroke);
        System.Windows.Automation.AutomationProperties.SetName(b, $"Question {r.N}");
        return b;
    }

    private static Border Soft(UIElement child) => new Border { Child = child, Padding = new Thickness(12), CornerRadius = new CornerRadius(10) }.Bg(B.Subtle);

    /// <summary>A mark: a tick (right), a cross (wrong), a dash (partly right), a question mark (can't tell), on a wash of
    /// its colour.</summary>
    private static FrameworkElement MarkDot(string mark, double size)
    {
        var color = MarkColor(mark);
        var symbol = mark switch
        {
            "right" => SymbolRegular.Checkmark24,
            "wrong" => SymbolRegular.Dismiss24,
            "partial" => SymbolRegular.Subtract24,
            _ => SymbolRegular.Question24,
        };
        var icon = K.Icon(symbol, size * 0.5, K.Darkened(color), filled: true);
        icon.HorizontalAlignment = HorizontalAlignment.Center;
        icon.VerticalAlignment = VerticalAlignment.Center;
        var dot = new Border
        {
            Width = size, Height = size, CornerRadius = new CornerRadius(size / 2),
            Background = K.Brush(K.WithAlpha(color, Support.Appearance.Dark ? 0.24 : 0.16)),
            Child = icon, VerticalAlignment = VerticalAlignment.Center,
        };
        return dot;
    }

    private static Color MarkColor(string? m) => m switch
    {
        "right" or "answer" => QuizUi.Green,
        "wrong" => QuizUi.Red,
        "partial" => QuizUi.Orange,
        _ => K.Tone("gray"),
    };

    private static string Word(string m) => m switch
    {
        "right" => "Correct",
        "wrong" => "Not quite",
        "partial" => "Partly right",
        _ => "Can’t tell",
    };

    /// <summary>A choice's options (or several answers'), a row each, the whole row the target. Once checked, a pick wears
    /// its mark; with the answer shown, the right ones are pointed out.</summary>
    private FrameworkElement Options(QuizFeedback.Row r, QuizPractice.Slot slot, Answer a)
    {
        var multi = slot.Input == "picks";
        var picked = (multi ? QuizPractice.Ids(a.Values.FirstOrDefault() ?? "") : new List<string> { a.Values.FirstOrDefault() ?? "" }).ToHashSet();
        var complete = slot.Marks.Count >= (slot.Choices?.Count ?? 0);
        var list = new Stack { Orientation = Orientation.Vertical, Spacing = 6 };
        foreach (var c in slot.Choices ?? new List<QuizPractice.Choice>())
        {
            var on = picked.Contains(c.Id);
            var known = slot.Marks.FirstOrDefault(m => m.Id == c.Id)?.Mark ?? slot.Others;
            var mark = PickMark(a, on, multi, complete, known);
            var isAnswer = a.Shown && known == "right";
            var state = mark ?? (isAnswer ? "answer" : on ? "picked" : null);

            ToggleButton tick = multi ? new CheckBox() : new RadioButton();
            tick.IsChecked = on;
            tick.IsHitTestVisible = false;
            tick.Focusable = false;
            tick.IsTabStop = false;
            tick.MinWidth = 0;
            tick.Padding = new Thickness(0);
            tick.VerticalAlignment = VerticalAlignment.Center;
            var letter = K.Text(c.Letter, Ty.BodyStrong, B.Text2);
            letter.MinWidth = 18;
            letter.VerticalAlignment = VerticalAlignment.Center;
            var g = K.Columns("auto, auto, *, auto, auto", tick.Col(0), letter.Margin(8, 0, 16, 0).Col(1), QuizUi.OptionText(s.Engine, c.Text, c.Html).Col(2));
            if (isAnswer)
            {
                var said = K.Text("Correct answer", Ty.Caption);
                said.FontWeight = FontWeights.SemiBold;
                said.Foreground = QuizUi.Ink(QuizUi.Green);
                said.VerticalAlignment = VerticalAlignment.Center;
                g.Children.Add(said.Margin(12, 0, 0, 0).Col(3));
            }
            if (mark != null) g.Children.Add(MarkDot(mark, 22).Margin(12, 0, 0, 0).Col(4));
            var wash = new Border { Child = g, Padding = new Thickness(15, 8, 15, 8), CornerRadius = new CornerRadius(10), MinHeight = 46, BorderThickness = new Thickness(state == "answer" ? 2 : 1) };
            Paint(wash, state);
            var id = c.Id;
            var row = K.Subtle(wash, () => Choose(r, id, multi), new Thickness(0), 10);
            if (a.Checked != null) row.Cursor = Cursors.Arrow;
            System.Windows.Automation.AutomationProperties.SetName(row, c.Text.Length == 0 ? $"Option {c.Letter}" : $"{c.Letter}. {c.Text}");
            System.Windows.Automation.AutomationProperties.SetItemStatus(row, mark != null ? Word(mark) : isAnswer ? "Correct answer" : on ? "Chosen" : "");
            list.Children.Add(row);
        }
        return list;
    }

    /// <summary>An option's row: a hairline at rest; picked, the colour's wash; once checked, the mark's colour; the right
    /// answer pointed out, a green edge.</summary>
    private void Paint(Border wash, string? state)
    {
        if (state == null)
        {
            wash.Background = Brushes.Transparent;
            wash.Stroke(B.CardStroke);
            return;
        }
        var color = state == "picked" ? s.Tint : MarkColor(state);
        var dark = Support.Appearance.Dark;
        wash.Background = state == "answer" ? Brushes.Transparent : K.Brush(K.WithAlpha(color, dark ? 0.22 : 0.12));
        wash.BorderBrush = K.Brush(K.WithAlpha(color, state == "unknown" ? 0.45 : 0.65));
    }

    /// <summary>The mark an option wears once checked: none unless it was picked; a pick of a several-answers question
    /// whose right options aren't all known wears the answer's, as a whole.</summary>
    private static string? PickMark(Answer a, bool on, bool multi, bool complete, string? known)
    {
        if (a.Checked is not { } c || !on) return null;
        if (multi && complete) return known;
        return c.Marks.FirstOrDefault();
    }

    /// <summary>An item to match, a blank, a box to type in: a row each — a list of the choices, or a field.</summary>
    private FrameworkElement SlotRows(QuizFeedback.Row r, QuizPractice p, Answer a)
    {
        var v = new Stack { Orientation = Orientation.Vertical, Spacing = 12 };
        for (var i = 0; i < p.Slots.Count; i++)
        {
            var slot = p.Slots[i];
            var mark = a.Checked is { } c ? (i < c.Marks.Count ? c.Marks[i] ?? "unknown" : "unknown") : null;
            var field = K.Columns("*, auto", Field(r, i, slot, a).Col(0));
            if (mark != null) field.Children.Add(MarkDot(mark, 22).Margin(10, 0, 0, 0).Col(1));
            var right = K.V(6, field);
            var rights = a.Shown ? slot.Marks.Where(m => m.Mark == "right").ToList() : new List<QuizPractice.Known>();
            if (rights.Count > 0)
            {
                var label = K.Text("CORRECT", Ty.Caption);
                label.FontWeight = FontWeights.SemiBold;
                label.Foreground = QuizUi.Ink(QuizUi.Green);
                var words = K.Wrapped(RightWords(slot, rights), Ty.BodyStrong);
                words.Foreground = QuizUi.Ink(QuizUi.Green);
                right.Children.Add(K.Columns("auto, *", label.Align(HorizontalAlignment.Left, VerticalAlignment.Center).Col(0), words.Margin(8, 0, 0, 0).Col(1)));
            }
            if (slot.Label is { } name)
            {
                FrameworkElement left = slot.Html.Length > 0 ? QuizUi.Rich(s.Engine, slot.Html, 15) : K.Wrapped(name, Ty.BodyStrong);
                left.VerticalAlignment = VerticalAlignment.Center;
                var g = K.Columns("*, 16, 360", left.Col(0), right.Col(2));
                v.Children.Add(g);
            }
            else
            {
                right.MaxWidth = 520;
                right.HorizontalAlignment = HorizontalAlignment.Left;
                right.MinWidth = 300;
                v.Children.Add(right);
            }
        }
        return v;
    }

    private static string RightWords(QuizPractice.Slot slot, List<QuizPractice.Known> rights) =>
        string.Join(" / ", rights.Select(m => slot.Choices?.FirstOrDefault(c => c.Id == m.Id) is { } c ? (c.Text.Length == 0 ? "—" : c.Text) : m.Text ?? "—"));

    private FrameworkElement Field(QuizFeedback.Row r, int i, QuizPractice.Slot slot, Answer a)
    {
        var name = slot.Label ?? "Your answer";
        var value = i < a.Values.Length ? a.Values[i] : "";
        if (slot.Input == "pick")
        {
            var box = new ComboBox { MinWidth = 220, HorizontalAlignment = HorizontalAlignment.Stretch, IsEnabled = a.Checked == null };
            box.Items.Add(new ComboBoxItem { Content = "Choose…" });
            var sel = 0;
            foreach (var c in slot.Choices ?? new List<QuizPractice.Choice>())
            {
                box.Items.Add(new ComboBoxItem { Content = c.Text.Length == 0 ? "—" : c.Text, Tag = c.Id });
                if (c.Id == value) sel = box.Items.Count - 1;
            }
            box.SelectedIndex = sel;
            System.Windows.Automation.AutomationProperties.SetName(box, name);
            box.SelectionChanged += (_, _) => Set(r, i, (box.SelectedItem as ComboBoxItem)?.Tag as string ?? "");
            box.DropDownOpened += (_, _) => s.Hold(true);
            box.DropDownClosed += (_, _) => s.Hold(false);
            return box;
        }
        var numeric = slot.Input == "number";
        var text = new TextBox { PlaceholderText = numeric ? "A number" : "Your answer", Text = value, ClearButtonEnabled = false, IsEnabled = a.Checked == null };
        if (numeric) System.Windows.Documents.Typography.SetNumeralAlignment(text, FontNumeralAlignment.Tabular);
        System.Windows.Automation.AutomationProperties.SetName(text, name);
        text.TextChanged += (_, _) => Set(r, i, text.Text);
        text.KeyDown += (_, e) =>
        {
            if (e.Key != Key.Enter) return;
            Check(r);
            e.Handled = true;
        };
        return text;
    }

    private void Set(QuizFeedback.Row r, int i, string v)
    {
        var a = AnswerOf(r);
        if (a.Checked != null || i >= a.Values.Length) return;
        a.Values[i] = v;
        if (checkButton != null) checkButton.IsEnabled = Ready(r);
    }

    private FrameworkElement Verdict(QuizPractice.Checked c, QuizPractice p)
    {
        var line = c.Result switch
        {
            "right" => p.Slots.Count > 1 ? "Every part of it is right." : "That’s the right answer.",
            "unknown" => KnownLine(p),
            "partial" => p.RightKnown ? "Some of it is right. Try again, or show the answer." : "Some of it is right.",
            _ => p.RightKnown ? "Try again, or show the answer." : "Try again — the feedback doesn’t show the right answer.",
        };
        var title = K.Text(Word(c.Result), Ty.BodyStrong);
        title.Foreground = c.Result == "unknown" ? (Brush)K.Brush(K.Tone("gray")) : QuizUi.Ink(MarkColor(c.Result));
        var box = Soft(K.Columns("auto, *", MarkDot(c.Result, 30).Col(0), K.V(2, title, K.Wrapped(line, Ty.Body, B.Text2)).Margin(12, 0, 0, 0).Col(1)));
        System.Windows.Automation.AutomationProperties.SetName(box, $"{Word(c.Result)}. {line}");
        System.Windows.Automation.AutomationProperties.SetLiveSetting(box, System.Windows.Automation.AutomationLiveSetting.Assertive);
        return box;
    }

    /// <summary>What the feedback knows of a question, in a line, for an answer it can't judge.</summary>
    private static string KnownLine(QuizPractice p)
    {
        if (p.Slots.Count != 1) return "The feedback doesn’t show enough to check every part of this answer.";
        var s = p.Slots[0];
        if (s.Input == "picks" && p.MineMark != null) return "The feedback only marks the answer you gave as a whole.";
        string? Name(QuizPractice.Known m) => s.Choices != null ? s.Choices.FirstOrDefault(c => c.Id == m.Id)?.Letter : m.Text is { } t ? $"“{t}”" : null;
        var rights = s.Marks.Where(m => m.Mark == "right").Select(Name).OfType<string>().ToList();
        var wrongs = s.Marks.Where(m => m.Mark == "wrong").Select(Name).OfType<string>().ToList();
        if (rights.Count > 0) return $"The feedback only shows that {string.Join(" and ", rights)} {(rights.Count == 1 ? "is" : "are")} right.";
        if (wrongs.Count > 0) return $"The feedback only shows that {string.Join(" and ", wrongs)} {(wrongs.Count == 1 ? "is" : "are")} wrong.";
        return "The feedback doesn’t show the right answer for this one.";
    }

    // ---- the buttons under the question ----

    private bool Ready(QuizFeedback.Row r)
    {
        if (r.Practice is not { Slots.Count: > 0 } p) return false;
        var a = AnswerOf(r);
        return a.Values.Length == p.Slots.Count && a.Values.All(v => v.Trim().Length > 0);
    }

    /// <summary>Previous; Check, or Try again and Show answer once checked; Next (Skip before it is answered, Finish on
    /// the last question).</summary>
    private FrameworkElement Controls(QuizFeedback.Row r, QuizPractice p)
    {
        var a = AnswerOf(r);
        var last = at == deck.Count - 1;
        var moved = a.Checked != null || p.Kind == "open";
        var prev = QuizUi.Button("Previous", () => Step(-1), icon: SymbolRegular.ChevronLeft24);
        prev.IsEnabled = at > 0;
        prev.ToolTip = "The question before (←)";
        var mid = K.H(8);
        if (a.Checked is { } c)
        {
            if (c.Result != "right")
            {
                var again = QuizUi.Button("Try again", () => TryAgain(r), icon: SymbolRegular.ArrowCounterclockwise24);
                again.ToolTip = "Answer this question again";
                mid.Children.Add(again);
            }
            if (p.RightKnown && c.Result != "right" && !a.Shown)
            {
                var show = QuizUi.Button("Show answer", () => ShowAnswer(r));
                show.ToolTip = "Point out the right answer";
                mid.Children.Add(show);
            }
        }
        else if (p.Kind is not ("open" or "choice"))
        {
            checkButton = QuizUi.Button("Check", () => Check(r), accent: true);
            checkButton.IsEnabled = Ready(r);
            checkButton.ToolTip = "Check your answer (Enter)";
            mid.Children.Add(checkButton);
        }
        var next = QuizUi.Button(last ? "Finish" : moved ? "Next" : "Skip", () => Step(1), accent: moved, icon: SymbolRegular.ChevronRight24, after: true);
        next.ToolTip = last ? "See how it went" : moved ? "The next question (→ or Enter)" : "The next question (→)";
        return K.Columns("auto, *, auto, *, auto", prev.Col(0), mid.Col(2), next.Col(4));
    }

    // ---- the end ----

    private FrameworkElement End()
    {
        var t = Tally();
        var missed = deck.Where(n => answers.TryGetValue(n, out var a) && a.First is "wrong" or "partial").ToList();
        var checkedCount = t.Values.Sum();
        int Of(string k) => t.GetValueOrDefault(k);
        var parts = new List<string> { $"{Of("right")} right" };
        if (Of("partial") > 0) parts.Add($"{Of("partial")} partly right");
        parts.Add($"{Of("wrong")} wrong");
        if (Of("unknown") > 0) parts.Add($"{Of("unknown")} can’t tell");
        if (deck.Count > checkedCount) parts.Add($"{deck.Count - checkedCount} not checked");
        var icon = missed.Count == 0 ? K.Icon(SymbolRegular.CheckmarkStarburst24, 44, QuizUi.Green, filled: true) : K.Icon(SymbolRegular.ArrowRepeatAll24, 44, s.Tint);
        var title = K.Text(deck.Count == 1 ? "You went through the question" : $"You went through all {deck.Count} questions", Ty.Subtitle).Center();
        var line = K.Text(string.Join(" · ", parts) + " on the first try", Ty.Body, B.Text2).Digits().Center();
        var buttons = K.H(8);
        buttons.HorizontalAlignment = HorizontalAlignment.Center;
        if (missed.Count > 0) buttons.Children.Add(QuizUi.Button($"Practice the {missed.Count} missed", () => Restart(missed), accent: true));
        buttons.Children.Add(QuizUi.Button("Practice again", () => Restart(items.Select(r => r.N).ToList())));
        buttons.Children.Add(QuizUi.Button("Done", done));
        var v = K.V(12, icon.Align(HorizontalAlignment.Center, VerticalAlignment.Top), title, line, buttons.Margin(0, 8, 0, 0));
        v.HorizontalAlignment = HorizontalAlignment.Center;
        var box = K.Card(v, new Thickness(24, 32, 24, 32), 12);
        box.MinHeight = 260;
        // (the first button takes the focus once it is drawn: Enter or Space presses it)
        box.Loaded += (_, _) => buttons.Children.OfType<UIElement>().FirstOrDefault()?.Focus();
        return box;
    }

    // ---- answering ----

    private void Choose(QuizFeedback.Row r, string id, bool multi)
    {
        var a = AnswerOf(r);
        if (a.Checked != null || a.Values.Length == 0) return;
        if (multi)
        {
            var on = QuizPractice.Ids(a.Values[0]).ToHashSet();
            if (!on.Remove(id)) on.Add(id);
            var order = r.Practice?.Slots.FirstOrDefault()?.Choices?.Select(c => c.Id) ?? Enumerable.Empty<string>();
            a.Values[0] = string.Join(",", order.Where(on.Contains));
            Draw(slide: false);
        }
        else
        {
            a.Values[0] = id;
            Check(r); // (one pick, checked as it is made)
        }
    }

    private void Check(QuizFeedback.Row r)
    {
        if (r.Practice is not { } p || !Ready(r)) return;
        var a = AnswerOf(r);
        if (a.Checked != null) return;
        a.Checked = p.Check(a.Values);
        a.First ??= a.Checked.Result;
        Draw(slide: false);
        // (the keys' home again: the page, its field now done with)
        stage.Dispatcher.BeginInvoke(() => { if (Keyboard.FocusedElement is not ButtonBase) View.Focus(); }, DispatcherPriority.Loaded);
    }

    private void TryAgain(QuizFeedback.Row r)
    {
        var a = AnswerOf(r);
        a.Checked = null;
        a.Shown = false;
        if (r.Practice?.Kind == "choice") a.Values = new[] { "" };
        Draw(slide: false);
    }

    private void ShowAnswer(QuizFeedback.Row r)
    {
        AnswerOf(r).Shown = true;
        Draw(slide: false);
    }

    private void Step(int d)
    {
        if (finished || deck.Count == 0) return;
        var to = at + d;
        if (to >= deck.Count) { finished = true; Draw(); return; }
        if (to < 0) return;
        Show(to);
    }

    private void Show(int i)
    {
        forward = i >= at;
        finished = false;
        at = i;
        Draw();
    }

    /// <summary>A fresh round over <paramref name="list"/>: every answer and every mark of it put back to nothing.</summary>
    private void Restart(List<int> list)
    {
        foreach (var n in list) answers.Remove(n);
        var ordered = items.Select(r => r.N).Where(list.Contains).ToList();
        deck = shuffled ? ordered.OrderBy(_ => Random.Shared.Next()).ToList() : ordered;
        forward = true;
        at = 0;
        finished = false;
        Draw();
    }

    private void SetShuffled(bool on)
    {
        shuffled = on;
        var kept = items.Select(r => r.N).Where(deck.Contains).ToList();
        deck = on ? kept.OrderBy(_ => Random.Shared.Next()).ToList() : kept;
        forward = true;
        at = 0;
        finished = false;
        Draw();
    }

    /// <summary>The screenshots (--quiz-practice checked): the first question answered with an option the feedback knows
    /// is wrong, and its right answer shown, a moment after it shows. (Read, never written.)</summary>
    private void AnswerForShot()
    {
        if (Support.Launch.Get("quiz-practice") != "checked") return;
        Support.Shot.Began();
        var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        timer.Tick += (_, _) =>
        {
            timer.Stop();
            if (Current is { Practice: { Kind: "choice" } p } r && p.Slots.FirstOrDefault() is { } slot
                && slot.Choices?.FirstOrDefault(c => (slot.Marks.FirstOrDefault(m => m.Id == c.Id)?.Mark ?? slot.Others) == "wrong") is { } wrong)
            {
                Choose(r, wrong.Id, multi: false);
                ShowAnswer(r);
                Support.Log.Write($"practice: question {r.N} checked ({AnswerOf(r).Checked?.Result ?? "not checked"})");
            }
            else Support.Log.Write("practice: no option known to be wrong on the first question");
            Support.Shot.Ended();
        };
        timer.Start();
    }
}
