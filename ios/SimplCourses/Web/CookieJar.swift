import Foundation
import Security
#if os(iOS)
import UIKit
#else
import AppKit
#endif
import WebKit

/// Keeps the Canvas session across launches. WebKit holds cookies that carry no expiry date (Canvas's
/// session cookie is one) in memory only, so a launch after the app had been killed came back at the
/// login page. The jar mirrors the web view's cookies into the Keychain whenever they change and when
/// the app leaves the foreground, and puts them back into the cookie store before the first page loads.
/// Signing out empties it. On a Mac, the login Keychain's, the same way. (Mac) An early 1.3.76 build kept the jar
/// inside Simpl instead (Application Support ▸ Simpl ▸ cookies.bin, sealed by its vault,
/// mac/Simpl/Support/Vault.swift): found there, it is put back into the Keychain once and the file deleted.
final class CookieJar: NSObject, WKHTTPCookieStoreObserver {
    static let shared = CookieJar()
    private let service = "com.simplcourses.ios.cookies"
    private let account = "canvas"
    private weak var watched: WKHTTPCookieStore?
    private var pending: DispatchWorkItem?

    private struct Stored: Codable {
        var name: String
        var value: String
        var domain: String
        var path: String
        var expires: Double?
        var secure: Bool
        var httpOnly: Bool
        var sameSite: String?
    }

    /// Mirror this store from now on.
    func watch(_ store: WKHTTPCookieStore) {
        guard watched !== store else { return }
        watched = store
        store.add(self)
        #if os(iOS)
        NotificationCenter.default.addObserver(self, selector: #selector(appWillResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        #else
        // (a Mac app leaves the front, or quits: the session is written down either way)
        NotificationCenter.default.addObserver(self, selector: #selector(appWillResignActive), name: NSApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appWillResignActive), name: NSApplication.willTerminateNotification, object: nil)
        #endif
    }

    func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save(from: cookieStore) }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work) // a login sets several at once
    }

    @objc private func appWillResignActive() {
        pending?.cancel()
        if let store = watched { save(from: store) }
    }

    func save(from store: WKHTTPCookieStore, then done: (() -> Void)? = nil) {
        store.getAllCookies { [weak self] cookies in
            defer { done?() }
            guard let self = self else { return }
            #if os(macOS)
            self.keepInWebKit(cookies, in: store)
            #endif
            let now = Date()
            let list = cookies
                .filter { $0.expiresDate.map { $0 > now } ?? true }
                .map { Stored(name: $0.name, value: $0.value, domain: $0.domain, path: $0.path, expires: $0.expiresDate?.timeIntervalSince1970, secure: $0.isSecure, httpOnly: $0.isHTTPOnly, sameSite: $0.sameSitePolicy?.rawValue) }
            guard let data = try? JSONEncoder().encode(list) else { return }
            self.write(data)
        }
    }

    /// (Mac 1.3.232) The session written down before the app quits — an update's restart included — and only then
    /// done: the willTerminate save asked WebKit for its cookies and the app was gone before WebKit answered, so the
    /// newest session never reached the Keychain and an update came back at the sign-in page. Done at once with no
    /// web view watched; never later than a second and a half.
    func saveBeforeQuit(then done: @escaping () -> Void) {
        pending?.cancel()
        guard let store = watched else { done(); return }
        let once = RunOnce(done)
        save(from: store) { DispatchQueue.main.async { once.run() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { once.run() }
    }

    #if os(macOS)
    /// (Mac 1.3.233) The session kept by WebKit too: a cookie that ends with the app (Canvas's session, the school's sign-in
    /// and Duo's) set again with a date a month off, so WebKit's own store on disk keeps it across a quit and an update's
    /// restart — whatever became of the Keychain's copy. Canvas still ends a session when it says; Sign Out erases them
    /// all (AppSession.signOut).
    private func keepInWebKit(_ cookies: [HTTPCookie], in store: WKHTTPCookieStore) {
        let until = Date().addingTimeInterval(30 * 24 * 3600)
        for c in cookies where c.expiresDate == nil {
            var props = c.properties ?? [:]
            props[.expires] = until
            props.removeValue(forKey: .discard)
            props.removeValue(forKey: .maximumAge)
            if let kept = HTTPCookie(properties: props) { store.setCookie(kept) }
        }
    }
    #endif

    /// Puts the saved cookies into the store, then calls back (on the main queue).
    func restore(into store: WKHTTPCookieStore, completion: @escaping () -> Void) {
        guard let data = read(), let list = try? JSONDecoder().decode([Stored].self, from: data), !list.isEmpty else {
            completion()
            return
        }
        let now = Date()
        let group = DispatchGroup()
        for s in list {
            if let t = s.expires, Date(timeIntervalSince1970: t) <= now { continue }
            var props: [HTTPCookiePropertyKey: Any] = [.name: s.name, .value: s.value, .domain: s.domain, .path: s.path]
            if let t = s.expires { props[.expires] = Date(timeIntervalSince1970: t) }
            if s.secure { props[.secure] = "TRUE" }
            if s.httpOnly { props[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
            if let p = s.sameSite { props[.sameSitePolicy] = HTTPCookieStringPolicy(rawValue: p) }
            guard let cookie = HTTPCookie(properties: props) else { continue }
            group.enter()
            store.setCookie(cookie) { group.leave() }
        }
        group.notify(queue: .main, execute: completion)
    }

    /// The saved cookies, as cookies: what the background check (Native/Activity.swift) reads Canvas with while
    /// no web view is up. Expired ones are left out.
    func cookies() -> [HTTPCookie] {
        guard let data = read(), let list = try? JSONDecoder().decode([Stored].self, from: data) else { return [] }
        let now = Date()
        return list.compactMap { s in
            if let t = s.expires, Date(timeIntervalSince1970: t) <= now { return nil }
            var props: [HTTPCookiePropertyKey: Any] = [.name: s.name, .value: s.value, .domain: s.domain, .path: s.path]
            if let t = s.expires { props[.expires] = Date(timeIntervalSince1970: t) }
            if s.secure { props[.secure] = "TRUE" }
            return HTTPCookie(properties: props)
        }
    }

    func clear() {
        pending?.cancel()
        #if os(macOS)
        try? FileManager.default.removeItem(at: CookieJar.oldFile) // (one not yet put back: emptied too, never put back)
        #endif
        SecItemDelete(query() as CFDictionary)
    }

    // MARK: - Keychain

    private func query() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    private func write(_ data: Data) {
        #if os(macOS)
        _ = CookieJar.movedBack
        #endif
        // (Mac 1.3.232) updated in place first: an item another build of the app made may refuse a delete and then
        // the add after it (a duplicate), which kept the old session and lost every newer one
        let found = SecItemUpdate(query() as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if found == errSecSuccess { return }
        var q = query()
        if found != errSecItemNotFound { SecItemDelete(q as CFDictionary) }
        q[kSecValueData as String] = data
        #if os(iOS)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        #endif
        SecItemAdd(q as CFDictionary, nil)
    }

    private func read() -> Data? {
        #if os(macOS)
        _ = CookieJar.movedBack
        #endif
        var q = query()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    #if os(macOS)
    /// (Mac) Where an early 1.3.76 build kept the jar instead of the Keychain: a file of Simpl's own, sealed by its
    /// vault.
    private static var oldFile: URL { Vault.folder.appendingPathComponent("cookies.bin") }

    /// (Mac) That file's jar put back into the Keychain, once a launch at most, and the file deleted (Vault.moveBack).
    /// One kept in the Keychain already is the one kept.
    private static let movedBack: Void = {
        Vault.moveBack(from: CookieJar.oldFile, purpose: "cookies") { data in
            var q = CookieJar.shared.query()
            q[kSecValueData as String] = data
            let status = SecItemAdd(q as CFDictionary, nil)
            return status == errSecSuccess || status == errSecDuplicateItem
        }
    }()
    #endif
}

/// A callback run the first time it is asked, and never again (on the main queue).
private final class RunOnce {
    private var work: (() -> Void)?
    init(_ work: @escaping () -> Void) { self.work = work }
    func run() {
        let w = work
        work = nil
        w?()
    }
}
