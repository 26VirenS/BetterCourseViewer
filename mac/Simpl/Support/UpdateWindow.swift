import AppKit
import SwiftUI

/// (1.4.10) An update's window while Simpl is away. Between the old copy quitting and the new one's window coming up
/// nothing of Simpl is on screen, and a student cannot tell whether it is still going or has gone wrong. So, when the
/// update goes in while Simpl is in front, a small window stays up across that gap: "Updating Simpl…" with a progress
/// line, then "Simpl is up to date" with the version once the new copy's window is up, and it fades away a moment later.
///
/// It is the new copy's own program (Simpl.app/Contents/MacOS/Simpl `--update-window <pid> <version>`), started by the
/// old copy just before it quits (AppPlacement.relaunch) and run as this window alone: no Dock icon, no menu bar, never
/// made the active app, never anything else of Simpl's (SimplMain). The new copy leaves it be (AppDelegate.onlyCopy asks
/// only copies with a Dock icon to quit). An update while Simpl is behind another app shows none: nothing is pulled
/// over what the student is doing. Developer ▸ Updates shows it with Simulate Update (Restart on) or Preview.
enum UpdateWindow {
    static let flag = "--update-window"
    /// (the first version that has this window: an update to an earlier one — a version put back — shows none)
    private static let since = "1.4.10"

    /// Started from the copy that is quitting: the window from the copy at `app`, which this one waits for. `preview`:
    /// played through over this copy, which stays (Developer ▸ Updates).
    @MainActor
    static func show(for app: URL, preview: Bool = false) {
        // (read from the file, not Bundle(url:): the bundle at this path may be the one cached for the copy it replaced)
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) as? [String: Any],
              let program = info["CFBundleExecutable"] as? String,
              let version = info["CFBundleShortVersionString"] as? String,
              !Updater.isNewer(since, than: version) else { return }
        let p = Process()
        p.executableURL = app.appendingPathComponent("Contents/MacOS").appendingPathComponent(program)
        var args = [flag, String(ProcessInfo.processInfo.processIdentifier), version]
        // (centred on the window the student was looking at)
        if let frame = (NSApp.keyWindow ?? NSApp.mainWindow)?.frame {
            args += ["--at", "\(Int(frame.midX)),\(Int(frame.midY))"]
        }
        if preview { args.append("--preview") }
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { NSLog("[Simpl] update window: could not start: \(error.localizedDescription)") }
    }

    /// This program as the window alone (SimplMain, when started with `--update-window`).
    @MainActor
    static func run(_ arguments: [String]) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory) // (before it is up: no Dock icon, ever)
        let shown = Shown(arguments)
        Shown.current = shown
        app.delegate = shown
        app.run()
    }
}

/// What the window says, and how far along its line is.
@MainActor
final class UpdateProgress: ObservableObject {
    enum Stage { case closing, opening, slow, done }
    @Published var stage: Stage = .closing
    @Published var fraction: Double = 0.04
}

/// The window's program: it watches the old copy go and the new one come, and says so.
@MainActor
private final class Shown: NSObject, NSApplicationDelegate {
    static var current: Shown?

    private let old: pid_t
    private let version: String
    private let at: NSPoint?
    private let preview: Bool
    private let model = UpdateProgress()
    private var panel: NSPanel?
    private var timer: Timer?
    private var stageAt = Date()
    private var lastLook = Date.distantPast
    private var launchedAt: Date?

    init(_ arguments: [String]) {
        var rest = Array(arguments.drop(while: { $0 != UpdateWindow.flag }).dropFirst())
        old = pid_t(rest.first ?? "") ?? 0
        if !rest.isEmpty { rest.removeFirst() }
        version = rest.first.flatMap { $0.hasPrefix("--") ? nil : $0 } ?? ""
        if let i = arguments.firstIndex(of: "--at"), i + 1 < arguments.count {
            let xy = arguments[i + 1].split(separator: ",").compactMap { Double($0) }
            at = xy.count == 2 ? NSPoint(x: xy[0], y: xy[1]) : nil
        } else {
            at = nil
        }
        preview = arguments.contains("--preview")
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let look = UserDefaults.standard.string(forKey: "SimplAppearance") { // (Simpl's own Light or Dark, AppLook)
            NSApp.appearance = NSAppearance(named: look == "dark" ? .darkAqua : .aqua)
        }
        let size = NSSize(width: 340, height: 236)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Updating Simpl"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { panel.standardWindowButton(b)?.isHidden = true }
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false // (this program is never the active one)
        panel.level = .floating // (over the new copy's window as it comes up, so "up to date" is seen)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.contentView = NSHostingView(rootView: UpdateProgressView(model: model, version: version))
        let screen = NSScreen.screens.first(where: { s in at.map { s.frame.contains($0) } ?? false }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let centre = at ?? NSPoint(x: visible.midX, y: visible.midY)
        var origin = NSPoint(x: centre.x - size.width / 2, y: centre.y - size.height / 2)
        origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - size.height)
        panel.setFrameOrigin(origin)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            panel.animator().alphaValue = 1
        }
        self.panel = panel
        // (a frame's worth for the line; what the copies are doing looked at five times a second)
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { _ in
            MainActor.assumeIsolated { Shown.current?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = Date()
        let inStage = now.timeIntervalSince(stageAt)
        // the line: never back, a steady approach to where this stage ends, all the way once it is done
        let target: Double
        switch model.stage {
        case .closing: target = 0.42 * (1 - exp(-inStage / 1.2))
        case .opening, .slow: target = 0.45 + 0.5 * (1 - exp(-inStage / 2.5))
        case .done: target = 1
        }
        let next = model.fraction + (max(target, model.fraction) - model.fraction) * 0.14
        if abs(next - model.fraction) > 0.0005 { model.fraction = next }

        guard now.timeIntervalSince(lastLook) >= 0.2 else { return }
        lastLook = now
        switch model.stage {
        case .closing:
            // the old copy gone (thirty-five seconds at most: its own wait is thirty)
            let gone = preview ? inStage > 1.4 : (old <= 0 || (kill(old, 0) != 0 && errno == ESRCH))
            if gone || inStage > 35 { move(to: .opening) }
        case .opening, .slow:
            if let copy = newCopy() {
                if launchedAt == nil { launchedAt = now }
                // up once its window is on screen — or, one opened minimized (as it was left), a moment after it launched
                let up = hasWindow(copy) || now.timeIntervalSince(launchedAt ?? now) > 4
                if up && (!preview || inStage > 2) { move(to: .done) }
            }
            if model.stage == .opening && inStage > 15 { move(to: .slow) }
            if inStage > 45 { finish() } // (it never came: the window goes quietly; Simpl opens from the Dock as ever)
        case .done:
            if inStage > 1.5 { finish() }
        }
    }

    private func move(to stage: UpdateProgress.Stage) {
        withAnimation(.easeOut(duration: 0.22)) { model.stage = stage }
        stageAt = Date()
    }

    /// The new copy: Simpl with a Dock icon that is neither the old one nor this one (in a preview, the copy itself).
    private func newCopy() -> NSRunningApplication? {
        guard let id = Bundle.main.bundleIdentifier else { return nil }
        let me = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
            $0.processIdentifier != me && (preview || $0.processIdentifier != old) && !$0.isTerminated
                && $0.isFinishedLaunching && $0.activationPolicy == .regular
        }
    }

    /// A window of the copy's on screen (its owner and size only: no permission is needed for those).
    private func hasWindow(_ copy: NSRunningApplication) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        return list.contains { w in
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == copy.processIdentifier,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let h = (b["Height"] as? NSNumber)?.doubleValue else { return false }
            return h > 200
        }
    }

    private func finish() {
        timer?.invalidate()
        timer = nil
        guard let panel else { exit(0) }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            panel.animator().alphaValue = 0
        }, completionHandler: { exit(0) })
    }
}

private struct UpdateProgressView: View {
    @ObservedObject var model: UpdateProgress
    let version: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 72, height: 72)
                if model.stage == .done {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .green)
                        .background(Circle().fill(Color(nsColor: .windowBackgroundColor)).padding(-2.5))
                        .offset(x: 5, y: 4)
                        .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .padding(.bottom, 14)
            Text(model.stage == .done ? "Simpl is up to date" : "Updating Simpl…")
                .font(.system(size: 16, weight: .semibold))
                .contentTransition(.opacity)
            Text(detail)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
                .padding(.top, 3)
            ProgressView(value: model.fraction)
                .progressViewStyle(.linear)
                .frame(width: 220)
                .padding(.top, 16)
                .opacity(model.stage == .done ? 0 : 1)
        }
        .padding(.horizontal, 28)
        .frame(width: 340, height: 236)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let v = version.isEmpty ? "" : " \(version)"
        switch model.stage {
        case .closing: return "Closing the old version…"
        case .opening: return "Opening Simpl\(v)…"
        case .slow: return "Simpl is taking a moment to open…"
        case .done: return version.isEmpty ? "Opening now" : "Version \(version)"
        }
    }
}
