import SwiftUI

/// (1.3.232) The sidebar folded by its button (or by a narrow window) is a rail of its icons down the window's left, not
/// gone: the places' glyphs, the courses' colours, the account's picture, the place showing marked and a dot where
/// something waits — as the web's (2.99.158). The pointer on the rail (a moment's intent) opens the whole sidebar out
/// over the screen, the screen not moving under it; leaving it folds it again. The screen keeps the rail's width.
@MainActor
final class RailHover: ObservableObject {
    /// The whole sidebar out over the screen. (The screenshot suite: -SimplRailOpen yes opens it from the start.)
    @Published private(set) var open = UserDefaults.standard.string(forKey: "SimplRailOpen") == "yes"
    private var pending: Task<Void, Never>?

    /// The pointer came onto the rail or the sidebar out over the screen (true), or left it: after a moment's intent
    /// (opening), or a moment's grace to come back (folding).
    func pointer(inside: Bool) {
        pending?.cancel()
        let wait: UInt64 = inside ? 110_000_000 : 200_000_000
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: wait)
            guard !Task.isCancelled, let self, self.open != inside else { return }
            withAnimation(Motion.snappy) { self.open = inside }
        }
    }

    /// Folded at once (the sidebar brought back whole by its button).
    func fold() {
        pending?.cancel()
        open = false
    }
}

/// The rail and, opened, the whole sidebar over the screen: one panel at the window's left that grows from the rail's
/// width to the sidebar's, the rows fading in as it does.
struct SidebarRailPanel: View {
    @ObservedObject var hover: RailHover
    @EnvironmentObject private var engine: Engine
    @ObservedObject private var silent = SilentMode.shared

    var body: some View {
        ZStack(alignment: .topLeading) {
            SidebarRail()
                .frame(width: SidebarRail.width)
                .opacity(hover.open ? 0 : 1)
                .allowsHitTesting(!hover.open)
            if hover.open {
                Sidebar(tabs: engine.tabs) // (1.3.241: a row pressed shows Simpl's screens in front of a tab)
                    .environment(\.silentUp, silent.shown)
                    .frame(width: SidebarRail.openWidth)
                    .transition(.opacity.animation(.easeOut(duration: 0.18).delay(0.06)))
            }
        }
        .frame(width: hover.open ? SidebarRail.openWidth : SidebarRail.width, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            // (over the screen it must not show the screen through: the window's own ground under the sidebar's, whose
            // material is thin — made for a column beside the screen, not over it)
            if silent.shown {
                Color.black
            } else {
                ZStack {
                    Color(nsColor: .windowBackgroundColor)
                    SidebarGround()
                }
            }
        }
        .clipped()
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color.primary.opacity(0.1)).frame(width: 0.5)
        }
        .shadow(color: .black.opacity(hover.open ? 0.22 : 0), radius: 24, x: 0, y: 10)
        .contentShape(Rectangle())
        .onHover { hover.pointer(inside: $0) }
        .animation(Motion.snappy, value: hover.open)
    }
}

/// The rail itself: a button for each place, in the sidebar's order.
struct SidebarRail: View {
    static let width: CGFloat = 60
    static let openWidth: CGFloat = 270

    @EnvironmentObject private var engine: Engine
    @ObservedObject private var silent = SilentMode.shared

    var body: some View {
        let s = engine.snapshot
        let live = engine.countsLive
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 3) {
                    place(.dashboard, "square.grid.2x2", "Dashboard")
                    place(.courses, "books.vertical", "All Courses")
                    ForEach(engine.courses) { c in course(c) }
                    if !engine.onBrightspace, !engine.groups.isEmpty {
                        place(.groups, "person.2", "Groups")
                    }
                    place(.calendar, "calendar", "To Do & Calendar", count: live ? (s?.todoOpen ?? 0) : 0)
                    place(.grades, "chart.bar.xaxis", "Grades")
                    place(.notifications, "bell", "Notifications", count: live ? (s?.notifUnread ?? 0) : 0)
                    if !engine.onBrightspace {
                        place(.inbox, "tray", "Inbox", count: live ? (s?.inboxUnread ?? 0) : 0)
                    }
                    place(.tools, "wrench.and.screwdriver", "Tools")
                    if !engine.onBrightspace {
                        place(.externalTools, "puzzlepiece.extension", "External Tools")
                    }
                }
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
            }
            Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 0.5).padding(.horizontal, 12)
            Group {
                if silent.shown {
                    Image(systemName: "person.crop.circle").font(.system(size: 22)).foregroundStyle(.secondary)
                } else {
                    Avatar(person: s?.me, size: 30)
                }
            }
            .padding(.vertical, 11)
            .help(s?.me?.name ?? "Account")
        }
    }

    private func place(_ p: Place, _ symbol: String, _ name: String, count: Int = 0) -> some View {
        let on = engine.nav.current.place == p
        return Button {
            engine.tabs.showApp() // (1.3.241)
            engine.go(p)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? (silent.shown ? Color.primary : Theme.accentIcon) : Color.secondary)
                .frame(width: 40, height: 34)
                .background {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(on ? Color.primary.opacity(0.1) : .clear)
                }
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Circle().fill(Color.accentColor).frame(width: 7, height: 7).offset(x: -6, y: 6)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(count > 0 ? "\(name) (\(count))" : name)
        .accessibilityLabel(count > 0 ? "\(name), \(count)" : name)
    }

    private func course(_ c: CourseRow) -> some View {
        let ctx = "courses/\(c.id)"
        let on = engine.nav.current.place.ctx == ctx
        let fill = silent.shown ? Color.secondary : Color(hex: c.color)
        return Button {
            engine.tabs.showApp() // (1.3.241)
            engine.go(.home(ctx))
        } label: {
            Circle()
                .fill(fill)
                .frame(width: 16, height: 16)
                .padding(3)
                .overlay { if on { Circle().strokeBorder(fill, lineWidth: 1.6) } }
                .frame(width: 40, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(c.code)
        .accessibilityLabel(c.code)
    }
}
