using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using Simpl.Kit;
using Simpl.Support;
using Wpf.Ui.Controls;
using TextBox = Wpf.Ui.Controls.TextBox;

namespace Simpl.Shell;

/// <summary>
/// (0.3.125) The popup Get canary updates opens (Developer ▸ Updates) for a copy that has not joined canary testing: what a
/// canary is, what is recorded while Simpl's maker has recording on and how it is kept, the privacy policy's part on it,
/// a code from Simpl's maker, and the agreement (13 or older). Join sends the code (Support/CanaryTesting.cs); once it is
/// taken, canary updates are on and the popup goes. And the question turning them off asks: leaving lets go of the code,
/// stops the recording, and has the site delete what this copy sent.
/// </summary>
public static class CanaryJoinWindow
{
    public const string PrivacyUrl = "https://simplcourses.com/privacy#canary";

    /// <summary>The popup, over the Developer window: done(true) once this copy has joined, done(false) if it has not.</summary>
    public static void Open(Window over, Action<bool> done)
    {
        var joined = false;
        var intro = K.Wrapped("Canary updates are Simpl’s newest builds, before the betas. They may not work. To get them, you need a code from Simpl’s maker, and you agree to help test them:", Ty.Body);
        FrameworkElement Point(SymbolRegular icon, string text) =>
            K.Columns("auto, *", K.Icon(icon, 16, B.AccentText).Margin(0, 1, 10, 0).Align(HorizontalAlignment.Left, VerticalAlignment.Top).Col(0), K.Wrapped(text, Ty.Body).Col(1));
        var points = K.V(10,
            Point(SymbolRegular.CursorClick24, "While Simpl’s maker has recording on for your copy, Simpl notes what you click, the windows and popups that open and close, and key shortcuts such as Ctrl+F or Enter. It never notes the letters, numbers or words you type."),
            Point(SymbolRegular.Camera24, "It takes pictures of Simpl’s own windows each time they change, showing what Simpl shows: your courses, grades and messages included. Other apps and your desktop are never pictured, and passwords show only as dots."),
            Point(SymbolRegular.DocumentText24, "It sends Simpl’s log, and how much memory and processor it uses."),
            Point(SymbolRegular.LockClosed24, "Everything is encrypted on this PC so only Simpl’s maker can open it, and sent over HTTPS. It is used only to fix Simpl, never sold or shared, and deleted after 30 days."),
            Point(SymbolRegular.ArrowExit20, "Turning canary updates off stops it at once and deletes what was sent. This copy then goes back to beta updates."));
        var privacy = K.Link("Read about canary testing in the privacy policy", () => OpenUrl(PrivacyUrl), Ty.Caption).Margin(-6, 0, 0, 0);
        privacy.HorizontalAlignment = HorizontalAlignment.Left;

        var code = new TextBox { PlaceholderText = "XXXXX-XXXXX", MaxLength = 13, CharacterCasing = CharacterCasing.Upper, FontFamily = new System.Windows.Media.FontFamily("Cascadia Mono, Consolas") };
        System.Windows.Automation.AutomationProperties.SetName(code, "Code from Simpl’s maker");
        var agree = new CheckBox { Content = K.Wrapped("I’m 13 or older, and I agree to the recording described above while I get canary updates.", Ty.Body) };
        var error = K.Wrapped("", Ty.Caption, B.Critical);
        error.Visibility = Visibility.Collapsed;
        System.Windows.Automation.AutomationProperties.SetLiveSetting(error, System.Windows.Automation.AutomationLiveSetting.Assertive);
        var form = K.V(14, intro, points, privacy, K.V(6, K.Text("Code from Simpl’s maker", Ty.BodyStrong), code), agree, error);
        var body = new ScrollViewer { Content = form, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, MaxHeight = 560, Padding = new Thickness(0, 0, 6, 0) };

        var s = new Sheet { Title = "Join canary testing", Body = body, Width = 520, Floats = true, Dims = true, Name = "Join canary testing" };
        SheetButton? go = null;
        var busy = false;
        void Ready()
        {
            if (go != null) go.Enabled = !busy && agree.IsChecked == true && Clean(code.Text).Length == 10;
        }
        async void Join()
        {
            if (busy || go == null || agree.IsChecked != true || Clean(code.Text).Length != 10) return;
            busy = true;
            Ready();
            go.Relabel("Joining…");
            code.IsEnabled = agree.IsEnabled = false;
            error.Visibility = Visibility.Collapsed;
            var why = await CanaryTesting.Join(code.Text);
            busy = false;
            if (why == null)
            {
                joined = true;
                s.Close();
                return;
            }
            error.Text = why;
            error.Visibility = Visibility.Visible;
            go.Relabel("Join");
            code.IsEnabled = agree.IsEnabled = true;
            Ready();
            code.Focus();
            code.SelectAll();
        }
        go = s.Add("Join", SheetButtonKind.Primary, Join, closes: false);
        s.Add("Cancel", SheetButtonKind.Close);
        code.TextChanged += (_, _) => Ready();
        code.KeyDown += (_, e) => { if (e.Key == Key.Enter) { e.Handled = true; Join(); } };
        agree.Checked += (_, _) => Ready();
        agree.Unchecked += (_, _) => Ready();
        s.Closed += () => done(joined);
        FloatPopup.Show(s, over);
        Ready();
        code.Focus();
    }

    /// <summary>Turning canary updates off, asked first: done(true) to leave.</summary>
    public static void ConfirmLeave(Window over, Action<bool> done)
    {
        var left = false;
        var s = new Sheet
        {
            Title = "Stop canary testing?",
            Body = K.Wrapped("Recording stops at once, simplcourses.com deletes everything this copy sent, and your code can’t be used again. Simpl goes back to beta updates (it stays on this canary until a newer version comes). To be a canary again, you’ll need a new code.", Ty.Body),
            Width = 440, Floats = true, Dims = true, Name = "Stop canary testing?",
        };
        s.Add("Stop testing", SheetButtonKind.Primary, () => left = true);
        s.Add("Cancel", SheetButtonKind.Close);
        s.Closed += () => done(left);
        FloatPopup.Show(s, over);
    }

    /// <summary>The code's letters and digits alone (the dash and spaces dropped).</summary>
    private static string Clean(string? s) => new((s ?? "").Where(char.IsLetterOrDigit).ToArray());

    private static void OpenUrl(string url)
    {
        try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); }
        catch (Exception e) { Log.Write("canary: the privacy policy could not be opened: " + e.Message); }
    }
}
