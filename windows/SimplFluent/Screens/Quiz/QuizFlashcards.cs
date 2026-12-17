using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using Simpl.Kit;
using Wpf.Ui.Controls;
using TextBlock = System.Windows.Controls.TextBlock;

namespace Simpl.Screens;

// (0.3.126) Flashcards from a finished attempt's feedback (the Mac's QuizFlashcards.swift, 1.4.14): a card for each
// question whose answer the quiz shows — the question on its front; on its back the correct answer, and the worked
// solution where there is one. The cards are made from the feedback on the screen and held only by its pane, in memory:
// they are never written anywhere (no settings, no file, nothing sent), and they are gone once the popup closes.

/// <summary>A question as a flashcard: its words, and what its back shows (the right answer as the feedback gives it).</summary>
internal sealed class QuizFlashcard
{
    public required QuizFeedback.Row Row { get; init; }
    /// <summary>The right answer's words (or the student's own, where it was marked right and the quiz shows no other).</summary>
    public List<QuizFeedback.Part>? Parts { get; init; }
    /// <summary>A choice question's right options.</summary>
    public List<QuizFeedback.Opt>? Options { get; init; }
    /// <summary>A matching question's pairs (those whose right match is known).</summary>
    public List<(string Left, string Right)>? Pairs { get; init; }

    public int N => Row.N;

    /// <summary>The questions of <paramref name="rows"/> that make a card: those with an answer or a worked solution to
    /// show — not an essay, nor one whose answer the quiz keeps back.</summary>
    public static List<QuizFlashcard> Deck(IEnumerable<QuizFeedback.Row> rows)
    {
        var deck = new List<QuizFlashcard>();
        foreach (var r in rows)
        {
            if (r.Essay) continue;
            var c = Of(r);
            if (c.Parts == null && c.Options == null && c.Pairs == null && r.Solution == null) continue;
            deck.Add(c);
        }
        return deck;
    }

    private static QuizFlashcard Of(QuizFeedback.Row r)
    {
        static bool Said(QuizFeedback.Part p) => p.Text.Length > 0 || p.Html.Length > 0;
        if (r.Match is { } m)
        {
            var pairs = m.Rows
                .Select(p => (p.Left, Right: (m.ShowRight ? p.Right : null) ?? (p.Ok == true ? p.Mine : null)))
                .Where(p => p.Right != null)
                .Select(p => (p.Left, p.Right!))
                .ToList();
            return new QuizFlashcard { Row = r, Pairs = pairs.Count > 0 ? pairs : null };
        }
        if (r.Options?.Where(o => o.Right).ToList() is { Count: > 0 } opts) return new QuizFlashcard { Row = r, Options = opts };
        if (r.Right.Where(Said).ToList() is { Count: > 0 } right) return new QuizFlashcard { Row = r, Parts = right };
        if (r.Verdict == "right" && r.Yours.Where(Said).ToList() is { Count: > 0 } yours) return new QuizFlashcard { Row = r, Parts = yours };
        return new QuizFlashcard { Row = r };
    }
}

/// <summary>
/// The flashcards, in the feedback's page in place of the questions: one card at a time — a click or Space turns it over,
/// ← and → go between them, and once its answer shows, Got it or Still learning goes on to the next. At the end, how it
/// went, and the ones still being learned studied again. Shuffle deals them in another order. Every bit of it lives in
/// this object; nothing is kept once the pane lets it go.
/// </summary>
internal sealed class QuizFlashcardsView
{
    private readonly QuizSheet s;
    private readonly List<QuizFlashcard> cards;
    private readonly string only;
    private readonly Action done;
    private List<QuizFlashcard> deck;
    private int at;
    private bool flipped, finished, shuffled, forward = true, turning;
    private readonly HashSet<int> got = new(), learning = new();

    private readonly TextBlock count = K.Text("", Ty.Body, B.Text2);
    private readonly Border fill = new() { CornerRadius = new CornerRadius(2), HorizontalAlignment = HorizontalAlignment.Left };
    private readonly Grid bar;
    private readonly ContentControl stage = new() { Focusable = false, HorizontalContentAlignment = HorizontalAlignment.Stretch };
    private readonly Wpf.Ui.Controls.Button shuffleButton;
    private Border? card;

    public FrameworkElement View { get; }

    /// <param name="from">What the cards were made from ("All", "To review", "Correct").</param>
    public QuizFlashcardsView(QuizSheet s, List<QuizFlashcard> cards, string from, Action done)
    {
        this.s = s;
        this.cards = cards;
        this.done = done;
        deck = cards.ToList();
        only = from == "All" ? "" : $" · {from} only";
        // (the screenshots' --quiz-flashcards back: the first card shown answer up — read, never written)
        flipped = Support.Launch.Get("quiz-flashcards") == "back";

        count.Digits();
        System.Windows.Automation.AutomationProperties.SetLiveSetting(count, System.Windows.Automation.AutomationLiveSetting.Polite);
        shuffleButton = QuizUi.Button("Shuffle", () => SetShuffled(!shuffled), icon: SymbolRegular.ArrowShuffle24);
        shuffleButton.ToolTip = "Deal the cards in another order";
        var doneButton = QuizUi.Button("Done", done);
        doneButton.ToolTip = "Back to the questions";
        var head = K.Columns("*, auto",
            K.V(4, K.Text("Flashcards", Ty.Title), count).Col(0),
            K.H(8, shuffleButton, doneButton).Align(HorizontalAlignment.Right, VerticalAlignment.Center).Col(1));

        fill.Background = K.Brush(s.Tint);
        var track = new Border { CornerRadius = new CornerRadius(2) }.Bg(B.Subtle);
        bar = new Grid { Height = 4, Children = { track, fill } };
        System.Windows.Automation.AutomationProperties.SetName(bar, "Progress");

        var note = K.H(6, K.Icon(SymbolRegular.LockClosed24, 12, B.Text2), K.Text("Made from this attempt’s feedback, only while it is open. Nothing is saved.", Ty.Caption, B.Text2));
        View = K.V(16, head, bar, stage, note);
        bar.SizeChanged += (_, _) => Progress(false);
        Draw();
        // (how many, never what: the cards' words go nowhere)
        Support.Log.Write($"flashcards: {cards.Count} card(s) dealt");
    }

    private QuizFlashcard? Card => at >= 0 && at < deck.Count ? deck[at] : null;

    // ---- the keys (the popup's, before the focused control's) ----

    public void Keys(KeyEventArgs e)
    {
        if (QuizUi.Typing() || Keyboard.Modifiers != ModifierKeys.None) return;
        if (Keyboard.FocusedElement is ComboBox or ComboBoxItem) return;
        switch (e.Key)
        {
            case System.Windows.Input.Key.Left: Step(-1); e.Handled = true; return;
            case System.Windows.Input.Key.Right: Step(1); e.Handled = true; return;
            case System.Windows.Input.Key.Space:
                // (Space turns the card over — unless a button has the focus: Space presses it, as ever)
                if (Keyboard.FocusedElement is ButtonBase) return;
                Flip();
                e.Handled = true;
                return;
        }
    }

    /// <summary>A question's tile pressed in the column at the side: its card shown (put back in the deck if a round
    /// of the ones still being learned had left it out).</summary>
    public void GoTo(int n)
    {
        var i = deck.FindIndex(x => x.N == n);
        if (i < 0)
        {
            if (cards.FirstOrDefault(x => x.N == n) is not { } left) return;
            deck.Add(left);
            i = deck.Count - 1;
        }
        Show(i);
    }

    // ---- drawing ----

    private void Head()
    {
        count.Text = finished
            ? $"{deck.Count} {(deck.Count == 1 ? "card" : "cards")}{only}"
            : $"Card {at + 1} of {deck.Count}{only}{(got.Count + learning.Count > 0 ? $" · {got.Count} got it · {learning.Count} still learning" : "")}";
        shuffleButton.Appearance = shuffled ? ControlAppearance.Primary : ControlAppearance.Secondary;
        System.Windows.Automation.AutomationProperties.SetName(shuffleButton, shuffled ? "Shuffle, on" : "Shuffle, off");
        System.Windows.Automation.AutomationProperties.SetItemStatus(bar, finished ? "Finished" : $"Card {at + 1} of {deck.Count}");
        Progress(true);
    }

    private void Progress(bool animate)
    {
        var share = deck.Count == 0 ? 0 : finished ? 1 : (double)at / deck.Count;
        var to = Math.Max(5, bar.ActualWidth * share);
        if (animate && fill.ActualWidth > 0) Motion.To(fill, FrameworkElement.WidthProperty, to, Motion.Medium, Motion.Out);
        else { fill.BeginAnimation(FrameworkElement.WidthProperty, null); fill.Width = to; }
    }

    private void Draw()
    {
        Head();
        if (finished)
        {
            card = null;
            var end = End();
            stage.Content = end;
            Motion.Enter(end, 0, 12, 300);
            Support.Shot.Moved();
            return;
        }
        if (Card is not { } c) return;
        card = CardFor(c);
        var whole = K.V(14, card, Controls());
        stage.Content = whole;
        Motion.SlideIn(card, forward, 36);
        Support.Shot.Moved();
    }

    private Border CardFor(QuizFlashcard c)
    {
        var b = new Border
        {
            CornerRadius = new CornerRadius(12),
            BorderThickness = new Thickness(1),
            Padding = new Thickness(28, 22, 28, 26),
            MinHeight = 260,
            Cursor = Cursors.Hand,
            RenderTransformOrigin = new Point(0.5, 0.5),
            // (the turn's scale, and the slide in's move: Motion.SlideIn finds the move in the group, leaving the scale be)
            RenderTransform = new TransformGroup { Children = { new ScaleTransform(1, 1), new TranslateTransform() } },
            Child = flipped ? Back(c) : Front(c),
        };
        Face(b);
        // (heard though Canvas's words, a read-only text box, take the click for themselves)
        b.AddHandler(UIElement.MouseLeftButtonUpEvent, new MouseButtonEventHandler((_, e) =>
        {
            // (a link in the words goes where it goes, and words being selected stay selected; anywhere else on the
            //  card turns it over)
            if (e.OriginalSource is DependencyObject d)
            {
                if (d is System.Windows.Documents.Hyperlink || FindParent<System.Windows.Documents.Hyperlink>(d) != null) return;
                if ((d as System.Windows.Controls.Primitives.TextBoxBase ?? FindParent<System.Windows.Controls.Primitives.TextBoxBase>(d)) is System.Windows.Controls.RichTextBox { Selection.IsEmpty: false }) return;
            }
            Flip();
        }), handledEventsToo: true);
        System.Windows.Automation.AutomationProperties.SetName(b, flipped ? $"Answer to question {c.N}" : $"Question {c.N}");
        System.Windows.Automation.AutomationProperties.SetHelpText(b, flipped ? "Click or press Space to turn the card back to the question" : "Click or press Space to see the answer");
        return b;
    }

    /// <summary>The card's colours: the theme's card, washed green with a green edge once its answer shows.</summary>
    private void Face(Border b)
    {
        if (flipped)
        {
            b.Background = K.Brush(K.WithAlpha(QuizUi.Green, Support.Appearance.Dark ? 0.14 : 0.08));
            b.BorderBrush = K.Brush(K.WithAlpha(QuizUi.Green, 0.5));
        }
        else
        {
            b.Bg(B.Card);
            b.Stroke(B.CardStroke);
        }
    }

    private static T? FindParent<T>(DependencyObject d) where T : DependencyObject
    {
        for (var p = LogicalTreeHelper.GetParent(d) ?? (d is Visual ? VisualTreeHelper.GetParent(d) : null); p != null; p = LogicalTreeHelper.GetParent(p) ?? (p is Visual ? VisualTreeHelper.GetParent(p) : null))
            if (p is T t) return t;
        return null;
    }

    private FrameworkElement Front(QuizFlashcard c)
    {
        var verdict = Verdict(c.Row);
        var top = K.Columns("*, auto", K.Text($"Question {c.N}", Ty.BodyStrong, B.Text2).Col(0), verdict?.Col(1));
        var hint = K.Text("Click the card or press Space to see the answer", Ty.Caption, B.Text2).Center();
        hint.Margin = new Thickness(0, 6, 0, 0);
        return K.Rows("auto, *, auto", top.Row(0), QuizUi.Rich(s.Engine, c.Row.Html, 18).Margin(0, 14, 0, 14).Row(1), hint.Row(2));
    }

    private FrameworkElement Back(QuizFlashcard c)
    {
        var answer = K.Text("Answer", Ty.BodyStrong);
        answer.Foreground = QuizUi.Ink(QuizUi.Green);
        var top = K.Columns("auto, *, auto",
            K.H(6, K.Icon(SymbolRegular.CheckmarkCircle24, 16, QuizUi.Green, filled: true), answer).Col(0),
            K.Text($"Question {c.N}", Ty.Body, B.Text2).Col(2));
        var v = K.V(18, top);
        if (Answer(c) is { } a) v.Children.Add(a);
        if (c.Row.Solution is { } sol)
        {
            var head = K.H(8, K.Icon(SymbolRegular.Lightbulb24, 16, B.Text), K.Text("Worked solution", Ty.BodyStrong));
            FrameworkElement text = sol.Html.Length > 0 ? QuizUi.Rich(s.Engine, sol.Html, 15) : K.Wrapped(sol.Text, Ty.Body);
            v.Children.Add(QuizUi.Edge(K.V(8, head, text), s.Tint, 0.55));
        }
        return v;
    }

    private FrameworkElement? Answer(QuizFlashcard c)
    {
        if (c.Pairs is { } pairs)
        {
            var v = K.V(0);
            for (var k = 0; k < pairs.Count; k++)
            {
                if (k > 0) v.Children.Add(K.Divider());
                var arrow = K.Icon(SymbolRegular.ArrowRight24, 14, QuizUi.Green);
                arrow.VerticalAlignment = VerticalAlignment.Top;
                arrow.Margin = new Thickness(0, 3, 0, 0);
                var g = K.Columns("*, 34, *", K.Wrapped(pairs[k].Left, Ty.BodyStrong).Col(0), arrow.Align(HorizontalAlignment.Center, VerticalAlignment.Top).Col(1), K.Wrapped(pairs[k].Right, Ty.Body).Col(2));
                g.Margin = new Thickness(0, 9, 0, 9);
                v.Children.Add(g);
            }
            return v;
        }
        if (c.Options is { } opts)
        {
            var v = K.V(10);
            foreach (var o in opts)
            {
                var letter = K.Text(o.Letter, Ty.BodyStrong);
                letter.Foreground = QuizUi.Ink(QuizUi.Green);
                letter.Width = 26;
                v.Children.Add(K.Columns("auto, *", letter.Col(0), QuizUi.OptionText(s.Engine, o.Text, o.Html).Col(1)));
            }
            return v;
        }
        if (c.Parts is { } parts)
        {
            var v = K.V(8);
            foreach (var p in parts)
            {
                if (p.Text.Length > 0)
                {
                    var t = K.Wrapped(p.Text, Ty.Subtitle);
                    t.TextTrimming = TextTrimming.None;
                    v.Children.Add(t);
                }
                else if (p.Html.Length > 0) v.Children.Add(QuizUi.Rich(s.Engine, p.Html, 17));
            }
            return v;
        }
        return null;
    }

    private static FrameworkElement? Verdict(QuizFeedback.Row r)
    {
        if (r.VerdictText.Length == 0) return null;
        return QuizFeedbackPane.Ink(r.Verdict) is { } c ? K.Chip(QuizUi.Sentence(r.VerdictText), c, strong: true) : K.Chip(QuizUi.Sentence(r.VerdictText), K.Tone("gray"));
    }

    /// <summary>Previous; Show answer, or Still learning and Got it once it shows; Next (Finish on the last card).</summary>
    private FrameworkElement Controls()
    {
        var prev = QuizUi.Button("Previous", () => Step(-1), icon: SymbolRegular.ChevronLeft24);
        prev.IsEnabled = at > 0;
        prev.ToolTip = "The card before (←)";
        var next = QuizUi.Button(at == deck.Count - 1 ? "Finish" : "Next", () => Step(1), icon: SymbolRegular.ChevronRight24, after: true);
        next.ToolTip = "The next card (→)";
        FrameworkElement mid;
        if (flipped)
        {
            var learn = QuizUi.Button("Still learning", () => Mark(false), icon: SymbolRegular.ArrowCounterclockwise24, look: ControlAppearance.Caution);
            learn.ToolTip = "Study this one again at the end";
            var know = QuizUi.Button("Got it", () => Mark(true), icon: SymbolRegular.Checkmark24, look: ControlAppearance.Success);
            know.ToolTip = "Go on to the next card";
            mid = K.H(8, learn, know);
        }
        else
        {
            var show = QuizUi.Button("Show answer", Flip, accent: true);
            show.ToolTip = "Turn the card over (Space)";
            mid = show;
        }
        return K.Columns("auto, *, auto, *, auto", prev.Col(0), mid.Col(2), next.Col(4));
    }

    private FrameworkElement End()
    {
        var again = learning.Count;
        var icon = again == 0 ? K.Icon(SymbolRegular.CheckmarkStarburst24, 44, QuizUi.Green, filled: true) : K.Icon(SymbolRegular.ArrowRepeatAll24, 44, s.Tint);
        var title = K.Text(deck.Count == 1 ? "You went through the card" : $"You went through all {deck.Count} cards", Ty.Subtitle).Center();
        var line = K.Text($"{got.Count} got it · {learning.Count} still learning · {Math.Max(0, deck.Count - got.Count - learning.Count)} not marked", Ty.Body, B.Text2).Digits().Center();
        var buttons = K.H(8);
        buttons.HorizontalAlignment = HorizontalAlignment.Center;
        if (again > 0) buttons.Children.Add(QuizUi.Button($"Study {again} again", StudyAgain, accent: true));
        buttons.Children.Add(QuizUi.Button("Start over", StartOver));
        buttons.Children.Add(QuizUi.Button("Done", done));
        var v = K.V(12, icon.Align(HorizontalAlignment.Center, VerticalAlignment.Top), title, line, buttons.Margin(0, 8, 0, 0));
        v.HorizontalAlignment = HorizontalAlignment.Center;
        var box = K.Card(v, new Thickness(24, 32, 24, 32), 12);
        box.MinHeight = 260;
        // (the first button takes the focus once it is drawn: Enter or Space presses it)
        box.Loaded += (_, _) => (buttons.Children.OfType<UIElement>().FirstOrDefault())?.Focus();
        return box;
    }

    // ---- moving ----

    /// <summary>The card turned over: it narrows to its edge, its other face comes up, and it widens back (under
    /// Windows' Animation effects off, at once).</summary>
    private void Flip()
    {
        if (finished || Card is not { } c || card is not { } b || turning) return;
        flipped = !flipped;
        var scale = ((TransformGroup)b.RenderTransform).Children.OfType<ScaleTransform>().First();
        void Turned()
        {
            b.Child = flipped ? Back(c) : Front(c);
            Face(b);
            System.Windows.Automation.AutomationProperties.SetName(b, flipped ? $"Answer to question {c.N}" : $"Question {c.N}");
            if (stage.Content is Stack whole && whole.Children.Count > 1) { whole.Children.RemoveAt(1); whole.Children.Add(Controls()); }
            Head();
            Support.Shot.Moved();
        }
        if (!Motion.On)
        {
            Turned();
            return;
        }
        turning = true;
        Motion.FromTo(scale, ScaleTransform.ScaleXProperty, 1, 0, 110, Motion.Accelerate, done: () =>
        {
            Turned();
            Motion.FromTo(scale, ScaleTransform.ScaleXProperty, 0, 1, 190, Motion.Out, done: () => turning = false);
        });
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
        flipped = false;
        turning = false;
        Draw();
    }

    private void Mark(bool knew)
    {
        if (Card is not { } c) return;
        if (knew) { got.Add(c.N); learning.Remove(c.N); }
        else { learning.Add(c.N); got.Remove(c.N); }
        Step(1);
    }

    private static List<QuizFlashcard> Shuffled(IEnumerable<QuizFlashcard> list) => list.OrderBy(_ => Random.Shared.Next()).ToList();

    private void SetShuffled(bool on)
    {
        shuffled = on;
        var ids = deck.Select(c => c.N).ToHashSet();
        var kept = cards.Where(c => ids.Contains(c.N)).ToList();
        deck = on ? Shuffled(kept) : kept;
        Restart();
    }

    private void StudyAgain()
    {
        var again = cards.Where(c => learning.Contains(c.N)).ToList();
        deck = shuffled ? Shuffled(again) : again;
        got.Clear();
        learning.Clear();
        Restart();
    }

    private void StartOver()
    {
        deck = shuffled ? Shuffled(cards) : cards.ToList();
        got.Clear();
        learning.Clear();
        Restart();
    }

    private void Restart()
    {
        forward = true;
        at = 0;
        flipped = false;
        finished = false;
        turning = false;
        Draw();
    }
}
