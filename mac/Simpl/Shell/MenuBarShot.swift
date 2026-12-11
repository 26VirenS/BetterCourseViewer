import AppKit

/// (1.3.241) The screenshot suite's look at a menu of the menu bar (-SimplMenuBar Go): a copy of that menu opened over
/// the window, under its toolbar, so the window's own picture has it (Support/Shot.swift pictures this app's menus over
/// the window). "Simpl" is the app's menu. Opened from the run loop's timer, as To Do's ⋯ menu is for its picture
/// (Screens/TodoPanel.swift): a menu holds what calls it until it closes. Only with the app in front (a menu closes as
/// its app goes behind another): until then, asked again every half second.
@MainActor
enum MenuBarShot {
    static let asked = UserDefaults.standard.string(forKey: "SimplMenuBar")
    /// The menu is up (Shot.swift pictures it once it is).
    private(set) static var isOpen = false
    private static var started = false
    /// (a menu closes as its app goes behind another copy of it, the suite's: opened again each time, until pictured)
    private static var opened = 0

    static func openIfAsked() {
        guard let asked, !asked.isEmpty, !started else { return }
        started = true
        openSoon(asked, after: 2.5, tries: 40)
    }

    private static func openSoon(_ title: String, after delay: TimeInterval, tries: Int) {
        _ = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { _ in
            MainActor.assumeIsolated {
                guard NSApp.isActive, let window = NSApp.mainWindow ?? NSApp.keyWindow else {
                    if tries > 0 { openSoon(title, after: 0.5, tries: tries - 1) }
                    return
                }
                open(title, over: window)
            }
        }
    }

    private static func open(_ title: String, over window: NSWindow) {
        guard let items = NSApp.mainMenu?.items else { return }
        let item = title.lowercased() == "simpl" ? items.first : items.first(where: { $0.title == title })
        guard let menu = item?.submenu else {
            NSLog("[Simpl] menu bar shot: no menu \(title)")
            return
        }
        // (its items made as the bar's menu makes them when it opens; then a copy, so the bar's own keeps its place)
        menu.delegate?.menuNeedsUpdate?(menu)
        menu.update()
        let copy = menu.copy() as? NSMenu
        let shown = (copy?.items.isEmpty == false) ? copy! : menu
        shown.update()
        let at = NSPoint(x: window.frame.minX + 300, y: window.frame.maxY - 64)
        isOpen = true
        opened += 1
        _ = shown.popUp(positioning: nil, at: at, in: nil)
        isOpen = false
        if opened < 30 { openSoon(title, after: 0.3, tries: 40) }
    }
}
