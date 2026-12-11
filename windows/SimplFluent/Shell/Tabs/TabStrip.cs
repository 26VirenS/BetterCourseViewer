using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Simpl.Kit;
using Wpf.Ui.Controls;
using Button = System.Windows.Controls.Button;
using TextBlock = System.Windows.Controls.TextBlock;

namespace Simpl.Shell.Tabs;

/// <summary>
/// (0.3.122) The tab bar over the page, beside the pane (the Mac's AppTabs bar, in Windows 11's look), shown only while a
/// tab is open: Simpl's own screens first, by the name of the one showing, then the tabs, each as wide as the others
/// (240 at most), the one in front raised — its symbol, its title, its × (Windows' place for it, at the right: on the
/// tab in front, and on another while the pointer is on it), a line along its foot while a page loads or a file comes.
/// A press brings a tab to the front; the middle button closes it; the right one has its menu. Closed by its ×, the
/// tabs keep their width a moment (or until the pointer leaves the bar), so the next × is under the pointer. The tab in
/// front's commands are at the bar's end.
/// </summary>
public sealed class TabStrip : Grid
{
    public const double BarHeight = 40;
    private const double ChipHeight = 30, MaxTab = 240, MinTab = 76;

    private readonly StackPanel row = new() { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
    private readonly ScrollViewer scroller;
    private readonly ContentControl commands = new() { Focusable = false, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(8, 0, 12, 0) };
    private readonly Chip simpl;
    private readonly List<Chip> chips = new();
    private readonly System.Windows.Threading.DispatcherTimer letGo = new() { Interval = TimeSpan.FromMilliseconds(1400) };
    /// <summary>The tabs' width, held after a × until the pointer leaves the bar or a moment passes.</summary>
    private double? held;
    private AppTab? front;

    /// <summary>Brought to the front by a press: a tab, or Simpl's own screens (null).</summary>
    public event Action<AppTab?>? Chosen;

    /// <summary>Its × or the middle button: the tab to close (the widths held).</summary>
    public event Action<AppTab>? CloseAsked;

    /// <summary>The right button on a tab: its menu, from the tab.</summary>
    public event Action<AppTab, FrameworkElement>? MenuAsked;

    public TabStrip()
    {
        Height = BarHeight;
        ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        simpl = new Chip(this, null);
        row.Children.Add(simpl.Root);
        row.Margin = new Thickness(8, 0, 0, 0);
        scroller = new ScrollViewer
        {
            Content = row, HorizontalScrollBarVisibility = ScrollBarVisibility.Hidden, VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
            Focusable = false, CanContentScroll = false,
        };
        Children.Add(scroller.Col(0));
        Children.Add(commands.Col(1));
        // (a line under it, between the bar and what is in front)
        var line = new Border { Height = 1, VerticalAlignment = VerticalAlignment.Bottom, IsHitTestVisible = false };
        line.Bg(B.Divider);
        Children.Add(line.Col(0, 2));
        SizeChanged += (_, _) => Widths();
        commands.SizeChanged += (_, _) => Widths();
        simpl.Root.SizeChanged += (_, _) => Widths();
        MouseLeave += (_, _) => LetGo();
        letGo.Tick += (_, _) => LetGo();
        // (the wheel over the bar moves along the tabs, as Windows' own tab bars do)
        PreviewMouseWheel += (_, e) =>
        {
            if (scroller.ScrollableWidth <= 0) return;
            scroller.ScrollToHorizontalOffset(scroller.HorizontalOffset - e.Delta / 2.0);
            e.Handled = true;
        };
    }

    /// <summary>Simpl's chip named for the screen showing.</summary>
    public void SimplTitle(string title) => simpl.Title(string.IsNullOrWhiteSpace(title) ? "Simpl" : title);

    /// <summary>A tab put in the bar at <paramref name="index"/> (among the tabs).</summary>
    public void Add(AppTab tab, int index)
    {
        var c = new Chip(this, tab);
        index = Math.Clamp(index, 0, chips.Count);
        chips.Insert(index, c);
        row.Children.Insert(index + 1, c.Root);
        c.Paint(tab == front);
        Widths();
        if (Motion.On) Motion.FadeIn(c.Root, Motion.Normal);
    }

    /// <summary>A tab taken out of the bar; <paramref name="hold"/>: the others keep their width a moment.</summary>
    public void Remove(AppTab tab, bool hold)
    {
        if (chips.FirstOrDefault(c => c.Tab == tab) is not { } c) return;
        if (hold && chips.Count > 1)
        {
            held = chips[0].Root.Width;
            letGo.Stop();
            letGo.Start();
        }
        chips.Remove(c);
        row.Children.Remove(c.Root);
        Widths();
    }

    /// <summary>The tab in front (null: Simpl's own screens), raised, its commands at the bar's end.</summary>
    public void Front(AppTab? tab)
    {
        front = tab;
        simpl.Paint(tab == null);
        foreach (var c in chips) c.Paint(c.Tab == tab);
        commands.Content = tab?.Commands;
        // (the one in front kept in sight where the tabs are more than the bar has room for)
        var chip = tab == null ? simpl : chips.FirstOrDefault(c => c.Tab == tab);
        chip?.Root.BringIntoView();
    }

    /// <summary>A tab's title, symbol, line or commands changed.</summary>
    public void Changed(AppTab tab)
    {
        if (chips.FirstOrDefault(c => c.Tab == tab) is { } c) c.Paint(tab == front);
        if (tab == front && !ReferenceEquals(commands.Content, tab.Commands)) commands.Content = tab.Commands;
    }

    private void LetGo()
    {
        letGo.Stop();
        if (held == null) return;
        held = null;
        Widths();
    }

    /// <summary>Each tab as wide as the others, as the bar has room for (the width held after a ×).</summary>
    private void Widths()
    {
        if (chips.Count == 0) return;
        var room = ActualWidth - commands.ActualWidth - commands.Margin.Left - commands.Margin.Right - simpl.Root.ActualWidth - row.Margin.Left - 8;
        var each = held ?? Math.Clamp(room / chips.Count, MinTab, MaxTab);
        foreach (var c in chips)
        {
            c.Width(each);
            c.Paint(c.Tab == front);
        }
    }

    /// <summary>One tab in the bar (or Simpl's own, its tab null).</summary>
    private sealed class Chip
    {
        private readonly TabStrip strip;
        public readonly AppTab? Tab;
        public readonly Border Root = new();
        private readonly ContentControl icon = new() { Focusable = false, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 8, 0) };
        private readonly TextBlock title = K.Text("", Ty.Body);
        private readonly Button? close;
        private readonly ProgressBar line = new() { Height = 2, MinHeight = 2, VerticalAlignment = VerticalAlignment.Bottom, Margin = new Thickness(10, 0, 10, 1), IsHitTestVisible = false, Visibility = Visibility.Collapsed };
        private bool isFront;
        private SymbolRegular? drawnIcon;

        public Chip(TabStrip strip, AppTab? tab)
        {
            this.strip = strip;
            Tab = tab;
            title.TextTrimming = TextTrimming.CharacterEllipsis;
            title.VerticalAlignment = VerticalAlignment.Center;
            var grid = new Grid();
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            grid.Children.Add(icon.Col(0));
            grid.Children.Add(title.Col(1));
            if (tab != null)
            {
                close = K.IconButton(SymbolRegular.Dismiss24, () => strip.CloseAsked?.Invoke(tab), "Close tab (Ctrl+W)", 12, 24);
                close.Height = 24;
                close.Margin = new Thickness(4, 0, 0, 0);
                close.VerticalAlignment = VerticalAlignment.Center;
                grid.Children.Add(close.Col(2));
            }
            else
            {
                icon.Content = new System.Windows.Controls.Image { Source = new BitmapImage(new Uri("pack://application:,,,/Assets/Simpl-256.png")), Width = 16, Height = 16 };
                title.Text = "Simpl";
            }
            line.SetResourceReference(Control.ForegroundProperty, B.Accent);
            line.Background = Brushes.Transparent;
            Root.Child = new Grid { Children = { grid, line } };
            Root.Height = ChipHeight;
            Root.Margin = new Thickness(0, 0, 4, 0);
            Root.Padding = new Thickness(10, 0, tab == null ? 12 : 4, 0);
            Root.CornerRadius = new CornerRadius(6);
            Root.BorderThickness = new Thickness(1);
            Root.VerticalAlignment = VerticalAlignment.Center;
            if (tab == null) Root.MaxWidth = 220;
            Root.Cursor = Cursors.Arrow;
            Root.MouseEnter += (_, _) => Paint(isFront);
            Root.MouseLeave += (_, _) => Paint(isFront);
            // (to the front on the press, not the release: the tab answers at once)
            Root.MouseLeftButtonDown += (_, e) =>
            {
                if (close?.IsMouseOver == true) return;
                strip.Chosen?.Invoke(tab);
                e.Handled = true;
            };
            Root.MouseDown += (_, e) =>
            {
                if (e.ChangedButton != MouseButton.Middle || tab == null) return;
                strip.CloseAsked?.Invoke(tab);
                e.Handled = true;
            };
            Root.MouseRightButtonUp += (_, e) =>
            {
                if (tab == null) return;
                strip.MenuAsked?.Invoke(tab, Root);
                e.Handled = true;
            };
        }

        public void Title(string t)
        {
            title.Text = t;
            Root.ToolTip = t;
            System.Windows.Automation.AutomationProperties.SetName(Root, t);
        }

        public void Width(double w) => Root.Width = w;

        /// <summary>Drawn as it stands: raised in front, a light wash under the pointer; its × in front or under the
        /// pointer; its symbol, its title and its line.</summary>
        public void Paint(bool inFront)
        {
            isFront = inFront;
            var hover = Root.IsMouseOver;
            if (inFront) { Root.Bg(B.Control); Root.Stroke(B.ControlStroke); }
            else
            {
                if (hover) Root.Bg(B.Subtle); else Root.Background = Brushes.Transparent;
                Root.BorderBrush = Brushes.Transparent;
            }
            title.SetResourceReference(TextBlock.ForegroundProperty, inFront ? B.Text : B.Text2);
            if (Tab == null) return;
            Title(Tab.Title);
            if (drawnIcon != Tab.Icon)
            {
                drawnIcon = Tab.Icon;
                icon.Content = K.Icon(Tab.Icon, 16, B.Text2);
            }
            // (a narrow tab not in front keeps its room for its title: its symbol away)
            icon.Visibility = inFront || Root.Width is double.NaN or >= 104 ? Visibility.Visible : Visibility.Collapsed;
            if (close != null) close.Visibility = inFront || hover ? Visibility.Visible : Visibility.Hidden;
            switch (Tab.Progress)
            {
                case null:
                    line.Visibility = Visibility.Collapsed;
                    line.IsIndeterminate = false;
                    break;
                case double p when double.IsNaN(p):
                    line.Visibility = Visibility.Visible;
                    // (with Windows' animation effects off, a still line in place of the running one)
                    if (Motion.On) line.IsIndeterminate = true;
                    else { line.IsIndeterminate = false; line.Value = 100; line.Opacity = 0.6; }
                    break;
                case double p:
                    line.Visibility = Visibility.Visible;
                    line.IsIndeterminate = false;
                    line.Opacity = 1;
                    line.Value = p * 100;
                    break;
            }
        }
    }
}
