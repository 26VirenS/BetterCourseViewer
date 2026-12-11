using System.Windows;
using System.Windows.Controls;
using Simpl.Kit;
using Wpf.Ui.Controls;

namespace Simpl.Shell.Tabs;

/// <summary>
/// (0.3.123, the Mac's 1.4.2–1.4.6) A popup of Simpl's own in a tab of the window (<see cref="Sheet.Tab"/>): a quiz
/// being taken, Knewton Alta, Macmillan Learning or ALEKS, a tool opened whole, an assignment's feedback or its rubric.
/// What the popup showed fills the tab, its heading at the top less its × — the tab's ×, Ctrl+W, closes it, asking
/// first where the popup asked (a quiz's attempt: Leave the quiz?). The popup's own Close closes the tab. Kept as it
/// is behind another tab; not opened again by Ctrl+Shift+T (an attempt or a session is not made again from nothing).
/// </summary>
public sealed class SheetTab : AppTab
{
    /// <summary>The popups open in tabs (an update waits for those that hold one, as it waits for a popup).</summary>
    public static readonly List<SheetTab> Open = new();

    private readonly Sheet sheet;
    private readonly Grid holder = new() { Focusable = false };
    private bool closed;

    /// <summary><paramref name="close"/>: the tab closed, the popup having closed itself (its Close, or its own ×'s
    /// question answered).</summary>
    public SheetTab(Sheet sheet, Window window, Action<SheetTab> close)
    {
        this.sheet = sheet;
        sheet.InTab = true;
        sheet.Window = window;
        sheet.CloseFloat = () => { if (!closed) close(this); };
        sheet.TitleChanged += Changes;
        // (its heading's × is the tab's: Kit/PopupHeader.cs hides it)
        PopupHeader.SetInTab(holder, true);
        holder.Children.Add(SheetHost.Content(sheet, Press, null));
        Open.Add(this);
    }

    /// <summary>A button at its foot pressed (a popup with buttons of its own).</summary>
    private void Press(SheetButton b)
    {
        b.Click?.Invoke();
        if (b.Closes) sheet.Close();
    }

    public Sheet Sheet => sheet;

    public override string Title => sheet.TabTitle ?? sheet.Name ?? sheet.Title ?? "Simpl";

    public override SymbolRegular Icon => sheet.TabSymbol ?? sheet.Tab switch
    {
        "quiz" => SymbolRegular.ClipboardTextLtr24,
        "alta" => SymbolRegular.BrainCircuit24,
        "look" => SymbolRegular.HatGraduation24,
        "tool" => SymbolRegular.Toolbox24,
        "feedback" => SymbolRegular.Comment24,
        "rubric" => SymbolRegular.TableSimple24,
        _ => SymbolRegular.Window24,
    };

    public override FrameworkElement View => holder;

    /// <summary>A web page inside it (Knewton Alta's, Macmillan's, ALEKS's, a tool's, a file's in feedback): a window of
    /// its own, which steps aside while something of Simpl's is over the tab.</summary>
    public override bool Windowed => sheet.Tab is not ("quiz" or "rubric");

    /// <summary>Its ×, Ctrl+W: asked as the popup's × asked (its Dismiss: Leave the quiz?), which closes the tab if so;
    /// else closed now.</summary>
    public override bool MayClose()
    {
        if (closed) return true;
        if (sheet.Dismiss is { } d) { d(); return false; }
        return true;
    }

    public override void Shown()
    {
        if (!holder.IsKeyboardFocusWithin && holder.Children.Count > 0 && holder.Children[0] is FrameworkElement g) SheetHost.FocusFirst(sheet, g);
    }

    public override Func<AppTab?>? Again() => null;

    /// <summary>Closed: the popup told (its Closed — what it holds let go: a quiz's clock, Alta's session, an update's
    /// hold).</summary>
    public override void Close()
    {
        if (closed) return;
        closed = true;
        Open.Remove(this);
        sheet.TitleChanged -= Changes;
        sheet.CloseFloat = null;
        sheet.RaiseClosed();
    }
}
