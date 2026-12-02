import SwiftUI

/// What covers the web view while Simpl signs in (LoginAssist decides which): the app's own sign-in
/// form, when the school's page has a username and password the reader found; "Logging you in" while
/// details go into the page; and, once Canvas is reached, "Stay logged in?".
struct LoginLayer: View {
    @ObservedObject var assist: LoginAssist
    /// The web view is what is on screen (the app's own screens are not up over it).
    var pageShown = true
    /// (iPhone 1.9) Start Over over the school's page (the sign-in's sheet has its own, in its bar).
    var startOver = true
    /// (iPhone 1.9) Anything over the screen at all: the app signing in behind its own screens shows none of it there —
    /// the bar at the top says how it goes, and the sign-in's sheet shows it (TopStatusBar, SignInSheet).
    var covers = true
    /// (iPhone 1.9) "Stay logged in?" asked from here (not while the sign-in's sheet, which asks it, is up).
    var alerts = true

    var body: some View {
        ZStack {
            Color.clear.allowsHitTesting(false) // (always a view: "Stay logged in?" is asked from here, covers or not)
            if covers { cover }
        }
        .animation(.easeInOut(duration: 0.22), value: assist.phase)
        .animation(.spring(duration: 0.4, bounce: 0.15), value: assist.handoff)
        .animation(.easeOut(duration: 0.2), value: assist.onSchoolPage)
        .alert("Stay logged in?", isPresented: alerts ? $assist.askStay : .constant(false)) {
            Button("Not now", role: .cancel) { assist.stay(false) }
            Button("Stay logged in") { assist.stay(true) }
        } message: {
            Text("Simpl keeps your username and password on this iPhone only, locked in its Keychain, and signs you in when your school asks again. Two-step codes still come to you.")
        }
    }

    @ViewBuilder private var cover: some View {
        switch assist.phase {
        case .idle:
            if pageShown && assist.handoff {
                HandoffNote(restart: assist.restart) { assist.handoff = false }
                    .transition(.move(edge: .top).combined(with: .opacity))
            } else if pageShown && startOver && assist.onSchoolPage {
                StartOverButton(action: assist.restart)
                    .transition(.opacity)
            }
        case .working:
            LoggingInView(stage: assist.stage, lms: AppSession.lmsName(host: assist.canvasHost), showPage: { assist.showPage() }, restart: { assist.restart() })
                .transition(.opacity)
        case .capture(let host, let error):
            LoginForm(assist: assist, host: host, error: error)
                .transition(.opacity)
        }
    }
}

/// "Logging you in": a ring going round, over the whole screen, while the page underneath is filled
/// in and sent, with how far it has got under it (build 42) — and, after a while, "Show the page", for a sign-in that
/// wants something done by hand.
struct LoggingInView: View {
    var stage: LoginAssist.Stage = .school
    var lms = "Canvas"
    var showPage: () -> Void = {}
    var restart: () -> Void = {}
    @State private var turning = false
    @State private var offer = false

    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(Color.accentColor.opacity(0.16), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: 0.3)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(turning ? 360 : 0))
                    .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: turning)
            }
            .frame(width: 54, height: 54)
            VStack(spacing: 6) {
                Text("Logging you in")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(stageText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
                    .animation(.easeOut(duration: 0.2), value: stage)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            if offer {
                VStack(spacing: 8) {
                    Text("Something to do on your school’s page?")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button {
                        Haptics.tap()
                        showPage()
                    } label: {
                        Label("Show the Page", systemImage: "safari")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .glassButton()
                    .buttonBorderShape(.capsule)
                    Button("Start Over") {
                        Haptics.tap()
                        restart()
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.top, 4)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .onAppear { turning = true }
        .task {
            // (a sign-in that goes through by itself never shows it; one that waits, a two-step code, a page the
            // reader cannot see, gets a way to the page. Build 42: after 8 seconds, not 2.5 — offered sooner, Start Over
            // was pressed on sign-ins still going through, and the app seemed to need it)
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            withAnimation(.spring(duration: 0.45, bounce: 0.1)) { offer = true }
        }
    }

    private var stageText: String {
        switch stage {
        case .school: return "Reaching your school"
        case .sending: return "Checking your details"
        case .opening: return "Opening \(lms)"
        case .retrying: return "Something went wrong. Trying again…" // (build 64: begun again by itself)
        }
    }
}

/// Over the school's page in the middle of a sign-in: what to do there, and that Simpl carries on by itself.
struct HandoffNote: View {
    var restart: () -> Void = {}
    let close: () -> Void

    var body: some View {
        VStack {
            HStack(spacing: 12) {
                Image(systemName: "hand.point.up.left.fill")
                    .font(.title3)
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Finish signing in below").font(.subheadline.weight(.semibold))
                    Text("Simpl carries on once you’re through.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button {
                    Haptics.tap()
                    restart()
                } label: {
                    Image(systemName: "arrow.counterclockwise").font(.footnote.weight(.bold)).frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .accessibilityLabel("Start Over")
                Button(action: close) {
                    Image(systemName: "xmark").font(.footnote.weight(.bold)).frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Hide")
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .padding(.vertical, 10)
            .modifier(GlassCapsule())
            .padding(.horizontal, 12)
            .padding(.top, 4)
            Spacer()
        }
        .accessibilityElement(children: .contain)
    }
}

/// On the school's sign-in pages, top right: Start Over — the sign-in begun again from Canvas, for a page that has
/// gone wrong (a "Stale Request" after going back, a request that expired while the app was away).
struct StartOverButton: View {
    let action: () -> Void

    var body: some View {
        VStack {
            HStack {
                Spacer()
                Button {
                    Haptics.tap()
                    action()
                } label: {
                    Label("Start Over", systemImage: "arrow.counterclockwise")
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .modifier(GlassCapsule())
                .accessibilityHint("Begins signing in again from the start")
            }
            .padding(.horizontal, 12)
            .padding(.top, 4)
            Spacer()
        }
    }
}

/// A wrong password: the fields shake once, side to side (0.44s), as the phone's own passcode does. Under
/// Reduce Motion they stay still (the error haptic and the red words say it).
struct Shake: ViewModifier {
    let trigger: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, x in
                view.offset(x: x)
            } keyframes: { _ in
                KeyframeTrack {
                    LinearKeyframe(-8, duration: 0.06)
                    LinearKeyframe(8, duration: 0.08)
                    LinearKeyframe(-6, duration: 0.08)
                    LinearKeyframe(4, duration: 0.07)
                    SpringKeyframe(0, duration: 0.15)
                }
            }
        }
    }
}

/// Liquid Glass in a capsule on iOS 26, a material before it. `interactive`: the glass answers the finger as the
/// bar's own does — it gives under a press and stretches toward a drag, then springs back.
struct GlassCapsule: ViewModifier {
    var interactive = false

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: Capsule())
        } else {
            content.background(.regularMaterial, in: Capsule())
        }
    }
}

/// The app's own sign-in form over the school's page. What is typed goes into that page's own
/// username and password fields, and its own button is pressed; the address it goes to is shown.
/// (Build 77) Laid out as the school's own sign-in, plainly: its logo and name at the top (SchoolBrand, AppSession's
/// school name), the page's own word for the username ("UCMNetID"), Sign In at the bottom in the school's colour, and
/// "‹ Schools" back to the list. On a wide screen — the iPhone Duo unfolded, an iPad, an iPhone on its side — two pages
/// meeting at the fold: the school on the left, the form on the right.
struct LoginForm: View {
    @EnvironmentObject private var session: AppSession
    @ObservedObject var assist: LoginAssist
    let host: String
    let error: String?
    @StateObject private var brand = SchoolBrand()
    @Environment(\.colorScheme) private var scheme
    @State private var user = ""
    @State private var pass = ""
    @State private var showPass = false
    @State private var name: String?
    /// The whole window, in its own coordinates: its middle is where the Duo folds.
    @State private var window: CGRect = .zero
    @FocusState private var focus: Field?
    /// Counts the wrong passwords said here: each one shakes the fields once.
    @State private var shake = 0

    private enum Field { case user, pass }

    private var ready: Bool { !user.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !pass.isEmpty }

    var body: some View {
        GeometryReader { geo in
            let frame = geo.frame(in: .global)
            let fold = window.width > 0 ? window.midX : frame.midX
            if frame.width >= 640, fold - frame.minX >= 300, frame.maxX - fold >= 320 {
                pages(frame, fold: fold)
            } else {
                column
            }
        }
        .background {
            Color(uiColor: .systemGroupedBackground)
                .ignoresSafeArea()
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { window = $0 }
        }
        .onAppear {
            user = assist.prefillUser
            focus = user.isEmpty ? .user : .pass
            if error != nil { refused() }
        }
        .onChange(of: error) { if error != nil { refused() } }
        .task(id: assist.canvasHost) { await identify() }
    }

    // MARK: - Layouts

    /// One column (an iPhone, the Duo folded): the school, then the form; Sign In kept at the bottom, over the keyboard.
    private var column: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                schoolsButton
                header
                    .padding(.top, 28)
                    .padding(.horizontal, 4)
                fields
                    .padding(.top, 32)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 16)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            actions
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
                .background(Color(uiColor: .systemGroupedBackground).opacity(0.94))
        }
    }

    /// Two pages meeting at the fold: the school on the left, the form on the right (neither across the crease).
    private func pages(_ frame: CGRect, fold: CGFloat) -> some View {
        let left = min(max(fold - frame.minX, 300), frame.width - 320).rounded()
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                schoolsButton
                Spacer(minLength: 20)
                header
                    .frame(maxWidth: 440, alignment: .leading)
                    .padding(.leading, 16)
                Spacer(minLength: 20)
            }
            .padding(.leading, 16)
            .padding(.trailing, 24 + foldGutter)
            .padding(.top, 8)
            .padding(.bottom, 20)
            .frame(width: left, alignment: .leading)
            .frame(maxHeight: .infinity)
            ScrollView {
                VStack(spacing: 0) {
                    fields
                    actions
                        .padding(.top, 28)
                }
                .frame(maxWidth: 380)
                .padding(.leading, 20 + foldGutter)
                .padding(.trailing, 20)
                .frame(maxWidth: .infinity, minHeight: frame.height)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: frame.width - left)
        }
    }

    // MARK: - Parts

    /// Back to the list of schools (signed out, Settings and its Change school… are not there).
    private var schoolsButton: some View {
        Button {
            focus = nil
            Haptics.tap()
            session.changeSchool()
        } label: {
            Label("Schools", systemImage: "chevron.left")
        }
        .glassButton()
        .buttonBorderShape(.capsule)
        .accessibilityLabel("Choose another school")
    }

    /// The school's logo (as its Canvas shows it), its name, and what to sign in with.
    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let logo = brand.logo {
                BrandTile(image: logo, icon: brand.logoIsIcon, background: brand.tileColor)
                    .padding(.bottom, 16)
                    .transition(.opacity)
            }
            Text(title)
                .font(.largeTitle.bold())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeOut(duration: 0.25), value: brand.logo != nil)
    }

    /// The username and password, as a grouped list's rows, and under them where they go (or what the school said).
    private var fields: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 0) {
                TextField(userPrompt, text: $user)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .focused($focus, equals: .user)
                    .onSubmit { focus = .pass }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 50)
                Divider()
                    .padding(.leading, 16)
                HStack(spacing: 12) {
                    Group {
                        if showPass {
                            TextField("Password", text: $pass)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField("Password", text: $pass)
                        }
                    }
                    .textContentType(.password)
                    .submitLabel(.go)
                    .focused($focus, equals: .pass)
                    .onSubmit(signIn)
                    Button(showPass ? "Hide" : "Show") {
                        let typing = focus == .pass
                        showPass.toggle()
                        if typing { DispatchQueue.main.async { focus = .pass } }
                    }
                    .font(.subheadline)
                    .buttonStyle(.borderless)
                    .accessibilityLabel(showPass ? "Hide password" : "Show password")
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 50)
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .modifier(Shake(trigger: shake))
            Group {
                if let error {
                    Text(error).foregroundStyle(.red)
                } else {
                    Text("This goes into your school's own sign-in page at \(Text(host).fontWeight(.medium)). Simpl keeps it only if you choose Stay logged in.")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
    }

    /// Sign In, in the school's colour where it reads, and the way out to the page itself.
    private var actions: some View {
        VStack(spacing: 14) {
            Button(action: signIn) {
                Text("Sign In")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .glassProminentButton()
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(brand.buttonColor(dark: scheme == .dark) ?? .accentColor)
            .disabled(!ready)
            Button("Use the website instead") { assist.useWebsite() }
                .buttonStyle(.borderless)
        }
    }

    // MARK: - Words

    /// The school's name; before it is known, the site's.
    private var title: String { name ?? "Sign in to \(AppSession.lmsName(host: assist.canvasHost))" }

    /// "Sign in with your UCMNetID." — the page's own word for the username, when it is the school's own (not "Username").
    private var subtitle: String {
        let label = assist.userLabel
        let generic = label.range(of: #"^(user ?name|user|log ?in|e-?mail( address)?|user ?id|id|account|(user ?name|e-?mail) or (user ?name|e-?mail( address)?))$"#,
                                  options: [.regularExpression, .caseInsensitive]) != nil
        if !label.isEmpty && !generic { return "Sign in with your \(label)." }
        return name == nil ? "Use your school account." : "Sign in with your school account."
    }

    private var userPrompt: String { assist.userLabel.isEmpty ? "Username" : assist.userLabel }

    // MARK: - Doing

    /// The school's name (as picked, or looked up in the listings carried in the app) and, from its Canvas, its look.
    private func identify() async {
        let canvas = assist.canvasHost
        if TestSchool.isHost(canvas) { name = TestSchool.name; return }
        let h = session.host ?? canvas
        if let saved = AppSession.schoolName(host: h) {
            name = saved
        } else if let found = await SchoolSearch.name(for: h) {
            name = found
            AppSession.setSchoolName(found, host: h)
        }
        guard AppSession.lmsName(host: canvas) == "Canvas", canvas.contains("."), canvas != "127.0.0.1" else { return }
        await brand.load(host: canvas)
    }

    /// The school said no: an error tap under the finger and the fields shake.
    private func refused() {
        Haptics.error()
        Task {
            try? await Task.sleep(nanoseconds: 250_000_000) // (once the form has faded back in)
            shake += 1
        }
    }

    private func signIn() {
        guard ready else { return }
        focus = nil
        assist.submit(user: user.trimmingCharacters(in: .whitespacesAndNewlines), pass: pass)
        pass = ""
    }
}

// MARK: - The school's own look (build 77)

/// (Build 77) A school's own look, as its Canvas publishes it to anyone (GET /api/v1/brand_variables, no sign-in
/// needed): the logo in Canvas's corner on its own colour (or, failing that, its square icon), and its buttons' colour —
/// for the sign-in's heading and its Sign In button. Kept on the phone once read (the colours in the settings, the logo in
/// the caches) and read again once a launch.
@MainActor
final class SchoolBrand: ObservableObject {
    private struct Look: Codable {
        var button: String?
        var tile: String?
        var logo: String?
        var icon: String?
        var iconUsed: Bool?
    }

    @Published private(set) var logo: UIImage?
    /// The logo is the school's square icon (drawn edge to edge), not its wide logo (drawn on its colour).
    @Published private(set) var logoIsIcon = false
    @Published private var look: Look?
    /// The schools whose look has been read this launch.
    private static var read: Set<String> = []

    /// The colour Canvas draws the logo on.
    var tileColor: Color? { look?.tile.flatMap(SchoolBrand.rgb).map { Color(red: $0.r, green: $0.g, blue: $0.b) } }

    /// The school's button colour where white words read on it (3:1) and it stands apart from the page — in dark, not a
    /// navy that would sink into the black; nil for the app's own tint.
    func buttonColor(dark: Bool) -> Color? {
        guard let c = look?.button.flatMap(SchoolBrand.rgb) else { return nil }
        let l = SchoolBrand.luminance(c)
        let page = dark ? 0.0 : 0.887 // (systemGroupedBackground)
        guard 1.05 / (l + 0.05) >= 3, (max(l, page) + 0.05) / (min(l, page) + 0.05) >= 1.6 else { return nil }
        return Color(red: c.r, green: c.g, blue: c.b)
    }

    func load(host: String) async {
        let key = "schoolBrand:\(host)"
        if look == nil, let data = UserDefaults.standard.data(forKey: key), let saved = try? JSONDecoder().decode(Look.self, from: data) {
            look = saved
            if let file = SchoolBrand.file(host), let d = try? Data(contentsOf: file), let img = UIImage(data: d) {
                logo = img
                logoIsIcon = saved.iconUsed ?? false
            }
        }
        guard !SchoolBrand.read.contains(host) else { return }
        SchoolBrand.read.insert(host)
        guard let url = URL(string: "https://\(host)/api/v1/brand_variables"), let vars = await SchoolBrand.json(url) else { return }
        func value(_ k: String) -> String? { (vars[k] as? String).flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } }
        var fresh = Look(button: value("ic-brand-button--primary-bgd") ?? value("ic-brand-primary"),
                         tile: value("ic-brand-global-nav-logo-bgd") ?? value("ic-brand-global-nav-bgd"),
                         logo: value("ic-brand-header-image"),
                         icon: value("ic-brand-apple-touch-icon"))
        let base = URL(string: "https://\(host)/")
        for (path, icon) in [(fresh.logo, false), (fresh.icon, true)] {
            guard let path, let u = URL(string: path, relativeTo: base)?.absoluteURL, let got = await SchoolBrand.image(u) else { continue }
            fresh.iconUsed = icon
            if let file = SchoolBrand.file(host) { try? got.data.write(to: file, options: .atomic) }
            logo = got.image
            logoIsIcon = icon
            break
        }
        if let d = try? JSONEncoder().encode(fresh) { UserDefaults.standard.set(d, forKey: key) }
        look = fresh
    }

    private static func file(_ host: String) -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("school-logo-\(host)")
    }

    private static func json(_ url: URL) async -> [String: Any]? {
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let got = try? await URLSession.shared.data(for: req), (got.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return (try? JSONSerialization.jsonObject(with: got.0)) as? [String: Any]
    }

    /// A logo Canvas points at: https only, under 2 MB, a picture iOS can draw (not an SVG), at least 16 points.
    private static func image(_ url: URL) async -> (data: Data, image: UIImage)? {
        guard url.scheme == "https",
              let got = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 8)),
              (got.1 as? HTTPURLResponse)?.statusCode == 200, got.0.count < 2_000_000,
              let img = UIImage(data: got.0), img.size.width >= 16, img.size.height >= 16 else { return nil }
        return (got.0, img)
    }

    nonisolated static func rgb(_ hex: String) -> (r: Double, g: Double, b: Double)? {
        var s = hex.trimmingCharacters(in: .whitespaces)
        guard s.hasPrefix("#") else { return nil }
        s.removeFirst()
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return (Double((v >> 16) & 0xff) / 255, Double((v >> 8) & 0xff) / 255, Double(v & 0xff) / 255)
    }

    nonisolated static func luminance(_ c: (r: Double, g: Double, b: Double)) -> Double {
        func lin(_ x: Double) -> Double { x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }
}

/// (Build 77) The school's logo as its Canvas shows it: a wide logo on its own colour, or its square icon edge to edge.
private struct BrandTile: View {
    let image: UIImage
    let icon: Bool
    let background: Color?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        if icon {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 52, height: 52)
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                .accessibilityHidden(true)
        } else {
            let aspect = image.size.width / max(image.size.height, 1)
            let h: CGFloat = aspect > 1.4 ? 28 : 36
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: min(max(h * aspect, h), 200), height: h)
                .padding(.horizontal, 12)
                .frame(minWidth: 52, minHeight: 52)
                .background(background ?? Color(red: 0.22, green: 0.29, blue: 0.35), in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                .accessibilityHidden(true)
        }
    }
}
