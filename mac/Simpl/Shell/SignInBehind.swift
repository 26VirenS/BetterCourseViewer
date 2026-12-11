import SwiftUI
import WebKit

// (1.4.4) Signing in behind the app's screens, as the iPhone has since 1.9: the window opens straight on its screens,
// on what they showed last time, while the school's sign-in goes on underneath (Engine.updateLink). A line runs along
// the top of the window while it goes; when the sign-in needs the student it says Finish Login, and when it did not go
// through, Login Failed with Try Again. Either, pressed, brings the school's page up in a sheet (SignInSheet).

/// Where the sign-in behind the screens has got.
@MainActor
final class SignInStatus: ObservableObject {
    enum Link: Equatable {
        /// Signed in (or the sign-in is the school's page itself, on the first run): nothing to say.
        case on
        /// Signing in behind the screens.
        case signingIn
        /// The sign-in waits on the student: a form with nothing saved for it, a two-step code, a page to finish by hand.
        case needsInput
        /// The sign-in did not go through: the saved details were refused, the school could not be reached, or it took
        /// too long.
        case failed(String)
    }

    @Published var link: Link = .on
    /// The sign-in's page is up in a sheet over the window.
    @Published var sheetOpen = false

    var failure: String? {
        if case .failed(let why) = link { return why }
        return nil
    }
}

/// Over the whole window: the sign-in's own covers (LoginLayer) — or, signing in behind the screens, the line at the
/// top and its notice — and the sign-in's sheet.
struct SignInLayer: View {
    @ObservedObject var engine: Engine
    @ObservedObject var status: SignInStatus
    @EnvironmentObject private var session: AppSession

    var body: some View {
        let behind = engine.background && engine.phase == .native
        ZStack(alignment: .top) {
            LoginLayer(assist: engine.web.login, pageShown: engine.phase != .native, covers: !behind, alerts: !status.sheetOpen)
            if behind {
                SignInBar(status: status, open: { engine.showSignIn() }, retry: { engine.retrySignIn() })
            }
        }
        .sheet(isPresented: $status.sheetOpen) {
            SignInSheet(engine: engine, status: status, assist: engine.web.login)
                .environmentObject(engine)
                .environmentObject(session)
        }
    }
}

/// The line along the top of the window while the app signs in behind its screens (purple, as the iPhone's), and the
/// notice that hangs from it when the sign-in needs the student (yellow, Finish Login) or did not go through (red, Login
/// Failed, with Try Again). Pressed, the notice brings up the sign-in's page.
private struct SignInBar: View {
    @ObservedObject var status: SignInStatus
    let open: () -> Void
    let retry: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tint: Color {
        switch status.link {
        case .signingIn: return .purple
        case .needsInput: return .yellow
        case .failed: return .red
        case .on: return .accentColor
        }
    }

    private var noticeUp: Bool {
        switch status.link {
        case .needsInput, .failed: return true
        default: return false
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if status.link == .signingIn {
                    RunningLine(tint: tint, still: reduceMotion)
                        .transition(.opacity)
                } else if noticeUp {
                    Rectangle().fill(tint).transition(.opacity)
                }
            }
            .frame(height: 2)
            if noticeUp {
                notice
                    .padding(.top, 8)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.12), value: noticeUp)
        .animation(.easeInOut(duration: 0.25), value: status.link)
    }

    /// Finish Login, or Login Failed and why: pressed, the sign-in's page.
    private var notice: some View {
        let failed = status.failure
        let ink: Color = failed == nil ? .black : .white
        return HStack(spacing: 10) {
            Button(action: open) {
                HStack(spacing: 10) {
                    Image(systemName: failed == nil ? "person.badge.key.fill" : "exclamationmark.triangle.fill")
                        .font(.sCallout.weight(.bold))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(failed == nil ? "Finish Login" : "Login Failed")
                            .font(.sCallout.weight(.bold))
                        Text(failed ?? "Your school needs you to sign in.")
                            .font(.sCaption)
                            .lineLimit(1)
                            .opacity(0.85)
                    }
                    if failed == nil {
                        Image(systemName: "chevron.right").font(.sCaption.weight(.bold))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(failed == nil ? "Show your school’s sign-in to finish it" : "Show your school’s sign-in")
            .accessibilityLabel(failed == nil ? "Finish Login" : "Login Failed. \(failed ?? "")")
            if failed != nil {
                Button(action: retry) {
                    Text("Try Again")
                        .font(.sCaption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.white.opacity(0.22), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Begin signing in again")
            }
        }
        .foregroundStyle(ink)
        .padding(.leading, 14)
        .padding(.trailing, failed == nil ? 14 : 8)
        .padding(.vertical, 8)
        .frame(maxWidth: 440)
        .background(tint, in: Capsule())
        .shadow(color: Theme.shadow, radius: 12, y: 4)
        .accessibilityElement(children: .contain)
    }
}

/// The line's run: a stroke of colour across its track, again and again (under Reduce Motion, the track brightening and
/// dimming where it stands).
private struct RunningLine: View {
    let tint: Color
    let still: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            TimelineView(.animation) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate
                ZStack(alignment: .leading) {
                    Rectangle().fill(tint.opacity(0.18))
                    if still {
                        Rectangle().fill(tint.opacity(0.45 + 0.35 * sin(t * 3)))
                    } else {
                        let p = t.truncatingRemainder(dividingBy: 1.3) / 1.3
                        let eased = p < 0.5 ? 2 * p * p : 1 - pow(-2 * p + 2, 2) / 2
                        let seg = w * 0.36
                        Capsule()
                            .fill(tint)
                            .frame(width: seg)
                            .offset(x: -seg + (w + seg) * eased)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - The sign-in's page, in a sheet

/// The school's sign-in, brought up from the notice: the page itself (the web view moved into this sheet), with the
/// app's card, "Logging you in" or the note over it as the sign-in goes (LoginLayer), Start Over and Close at the top.
/// It goes away by itself once the student is signed in (and "Stay logged in?" is answered); closed, the sign-in
/// carries on behind the app and the notice stays.
private struct SignInSheet: View {
    let engine: Engine
    @ObservedObject var status: SignInStatus
    @ObservedObject var assist: LoginAssist
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: status.failure == nil ? "person.badge.key.fill" : "exclamationmark.triangle.fill")
                    .font(.sTitle3)
                    .foregroundStyle(status.failure == nil ? Color.accentColor : Color.red)
                VStack(alignment: .leading, spacing: 1) {
                    Text(status.failure == nil ? "Finish Login" : "Login Failed")
                        .font(.sCallout.weight(.semibold))
                    Text(status.failure ?? "Sign in to your school below. Simpl carries on once you’re through.")
                        .font(.sCaption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                Button {
                    engine.retrySignIn()
                } label: {
                    Label("Start Over", systemImage: "arrow.counterclockwise")
                }
                .help("Begin signing in again from the start")
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .help("Simpl keeps signing in behind your screens")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider()
            SignInPage(engine: engine)
                .overlay { LoginLayer(assist: assist, pageShown: true, startOver: false) }
        }
        .frame(minWidth: 720, idealWidth: 860, minHeight: 540, idealHeight: 680)
        .onChange(of: status.link) { _, _ in closeIfDone() }
        .onChange(of: assist.askStay) { _, _ in closeIfDone() }
    }

    /// Signed in, and nothing left to answer: away, the app's screens reading their fresh answers.
    private func closeIfDone() {
        if status.link == .on && !assist.askStay { dismiss() }
    }
}

/// The web view, in the sign-in's sheet while it is up; back underneath the app's screens as the sheet goes.
private struct SignInPage: NSViewRepresentable {
    let engine: Engine

    func makeNSView(context: Context) -> SignInSlot {
        let v = SignInSlot()
        v.owner = engine
        v.hold(engine.web.webView)
        engine.signInSheetShown(true)
        return v
    }

    func updateNSView(_ nsView: SignInSlot, context: Context) {}

    static func dismantleNSView(_ nsView: SignInSlot, coordinator: ()) {
        guard let e = nsView.owner else { return }
        if e.web.webView.superview === nsView { e.hostView.take(e.web.webView) }
        e.signInSheetShown(false)
    }
}

final class SignInSlot: NSView {
    weak var owner: Engine?

    func hold(_ webView: WKWebView) {
        webView.removeFromSuperview()
        webView.frame = bounds
        webView.autoresizingMask = [.width, .height]
        addSubview(webView)
    }
}
