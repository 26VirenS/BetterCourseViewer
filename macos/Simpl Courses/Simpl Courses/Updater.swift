//
//  Updater.swift
//  Simpl Courses
//
//  Keeps the app up to date on its own. Every two hours (and at launch when the last check is older
//  than that, and on Check now) it reads the
//  feed on simplcourses.com — one small JSON file naming the newest version, where its zip is and
//  the zip's SHA-256 — and when that version is newer than this one, at once (2.99.35: always —
//  there is no setting to turn that off) downloads the zip, checks the hash, unpacks it, checks
//  the app inside is Simpl Courses and signed, puts it in this copy's place (this copy goes to the
//  Trash) and relaunches. Only a version put back (the Developer section's rollback) holds one
//  back: a version found no newer than the one it replaced waits for Update now
//  (`rolledBackFrom`). State goes to the settings window through `onChange`.
//

import Foundation
import AppKit
import CoreServices
import CryptoKit

struct UpdateError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

final class Updater {

    struct Release {
        let version: String
        let url: URL
        let sha256: String?
        let notes: String?
        let size: Int?
    }

    enum State {
        case idle
        case checking
        case upToDate(Date)
        case available(Release)
        case downloading(Double)
        case installing
        case failed(String, Date)
    }

    static let shared = Updater()

    private let releaseFeedURL: URL = {
        let s = (Bundle.main.object(forInfoDictionaryKey: "SimplUpdateFeed") as? String) ?? ""
        return URL(string: s.isEmpty || s.hasPrefix("$(") ? "https://simplcourses.com/app/latest.json" : s)!
    }()
    /// (2.99.38) The beta feed, beside the usual one: the newest version published, a beta or not — so a Mac on betas also
    /// moves on to a release newer than its beta.
    private var betaFeedURL: URL {
        releaseFeedURL.deletingLastPathComponent().appendingPathComponent("latest-beta.json")
    }
    /// (2.99.166) The canary feed: the newest version published of all, a canary too.
    private var canaryFeedURL: URL {
        releaseFeedURL.deletingLastPathComponent().appendingPathComponent("latest-canary.json")
    }
    /// (2.99.38) The feed read: the beta one while Get beta updates is on; (2.99.166) the canary one while Get canary
    /// updates is.
    var feedURL: URL { canary ? canaryFeedURL : beta ? betaFeedURL : releaseFeedURL }
    private static let canaryKey = "SimplCanaryUpdates"
    /// (2.99.166) Get canary updates (Settings ▸ Developer only): the canary feed read from now on, at once — builds before
    /// the betas, which may not work. Turned off, the app stays on the canary it has until a newer version comes on the
    /// feed it reads then (a version is never taken back by this switch).
    var canary: Bool {
        get { UserDefaults.standard.bool(forKey: Self.canaryKey) }
        set {
            guard newValue != canary else { return }
            UserDefaults.standard.set(newValue, forKey: Self.canaryKey)
            publish()
            if case .available = state { state = .idle }
            check()
        }
    }
    private static let betaKey = "SimplBetaUpdates"
    /// (2.99.38) Get beta updates: the beta feed read from now on, at once. Turned off, the app stays on the beta it has
    /// until a release newer than it (a version is never taken back by this switch).
    var beta: Bool {
        get { UserDefaults.standard.bool(forKey: Self.betaKey) }
        set {
            guard newValue != beta else { return }
            UserDefaults.standard.set(newValue, forKey: Self.betaKey)
            publish()
            if case .available = state { state = .idle } // (what the other feed found is not this one's to offer)
            check()
        }
    }
    let interval: TimeInterval = 2 * 3600 // (four times a day: a check is one small request, and an update rarely waits on the hour)
    private let lastKey = "lastUpdateCheck" // when the feed was last read, kept across launches: a relaunch inside the two hours does not read it again
    let currentVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    private(set) var state: State = .idle { didSet { onChange?(state); publish() } }
    /// (2.99.158) The updates as they stand, left in the store both targets share, for the toolbar popup.
    private let sharedStore = SharedStore()
    func publish() {
        let r = report.filter { !($0.value is NSNull) }
        sharedStore.update(bump: false) { $0.appUpdate = r }
    }
    /// (2.99.38) Whether the version the feed last named is a beta (the beta feed says so).
    private(set) var foundBeta = false
    private(set) var lastCheck: Date?
    var onChange: ((State) -> Void)?
    private var timer: Timer?
    private var progressObservation: NSKeyValueObservation?
    /// (2.99.104) The install under way was asked for (Update now, a version put back), not one that came by itself.
    private var asked = false

    /// (2.99.35) The version a version put back (the Developer section's rollback) replaced, while this copy is older
    /// than it: the app stays on this one, and a version found up to that one is offered (Update now) but never
    /// installed by itself — or the next check would bring it straight back. A version newer than it installs by
    /// itself as usual, and Update now ends the hold. Nil when nothing is held.
    private(set) var rolledBackFrom: String?
    private static let rolledBackKey = "SimplRolledBackFrom"
    /// (before 2.99.35) Install updates by themselves' switch, gone: only written now for a version from before 2.99.35
    /// put back, which still reads it (`rollback`).
    private static let oldAutomaticKey = "autoUpdate"

    private init() {
        let defaults = UserDefaults.standard
        // (2.99.35) updates always install themselves: a Mac that had Install updates by themselves off has it on
        // again, its old switch forgotten
        defaults.removeObject(forKey: Self.oldAutomaticKey)
        if let from = defaults.string(forKey: Self.rolledBackKey) {
            if Self.isNewer(from, than: currentVersion) {
                rolledBackFrom = from
            } else {
                defaults.removeObject(forKey: Self.rolledBackKey) // (this copy is that version or newer: nothing left to hold)
            }
        }
    }

    func start() {
        publish() // (2.99.158: the popup knows this version and its channel from the first launch)
        let last = UserDefaults.standard.double(forKey: lastKey)
        let since = Date().timeIntervalSince1970 - last
        if last > 0, since >= 0, since < interval {
            lastCheck = Date(timeIntervalSince1970: last) // (checked within the last two hours: the next check when they are up)
            schedule(after: interval - since)
        } else {
            check()
            schedule(after: interval)
        }
    }

    /// The next check after `delay`, and every two hours from then on.
    private func schedule(after delay: TimeInterval) {
        timer?.invalidate()
        let t = Timer.scheduledTimer(withTimeInterval: max(60, delay), repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.check()
            self.schedule(after: self.interval)
        }
        t.tolerance = 300
        timer = t
    }

    /// The feed, read afresh: never the cache, so an update is seen the hour it is published.
    func check() {
        switch state {
        case .checking, .downloading, .installing: return
        default: break
        }
        state = .checking
        var request = URLRequest(url: feedURL)
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.timeoutInterval = 20
        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.lastCheck = Date()
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: self.lastKey)
                // (2.99.35) a version put back meanwhile is under way (rollback, started while this check was out): not
                // undone by what the check found — the newest downloaded beside it, or the window saying up to date
                guard case .checking = self.state else { return }
                guard error == nil, let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let version = json["version"] as? String,
                      let urlString = json["url"] as? String, let url = URL(string: urlString) else {
                    self.state = .failed(error?.localizedDescription ?? "The update feed could not be read.", Date())
                    return
                }
                // (2.99.38) what the feed read named, beta or not, as the window says it
                self.foundBeta = json["beta"] as? Bool ?? false
                if Updater.isNewer(version, than: self.currentVersion) {
                    let release = Release(version: version, url: url, sha256: json["sha256"] as? String, notes: json["notes"] as? String, size: json["size"] as? Int)
                    self.state = .available(release)
                    if !self.waitsForUpdateNow(release) { self.asked = false; self.begin() }
                } else {
                    self.state = .upToDate(Date())
                }
            }
        }.resume()
    }

    /// 2.44.0 is newer than 2.43.1; a missing part counts as 0.
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0
            let q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    /// Update now: the version found, installed now (the app quits and opens again on it). (2.99.35) It ends a version
    /// put back's hold, too: updates install themselves again from here on.
    func install() {
        guard case .available = state else { return }
        endHold()
        asked = true
        begin()
    }

    /// (2.99.35) A version found that a version put back holds back: no newer than the one it replaced.
    func waitsForUpdateNow(_ release: Release) -> Bool {
        guard let from = rolledBackFrom else { return false }
        return !Self.isNewer(release.version, than: from)
    }

    /// (2.99.35) The version a version put back now would hold back to: the one this copy replaces, or the one held
    /// already when that is newer (two steps back still keep the newest away).
    var holdAfterRollback: String {
        if let from = rolledBackFrom, Self.isNewer(from, than: currentVersion) { return from }
        return currentVersion
    }

    private func endHold() {
        rolledBackFrom = nil
        UserDefaults.standard.removeObject(forKey: Self.rolledBackKey)
    }

    /// The version found (or the one a rollback names): downloaded, checked and put in this copy's place.
    private func begin() {
        guard case .available(let release) = state else { return }
        state = .downloading(0)
        let task = URLSession.shared.downloadTask(with: release.url) { [weak self] tempURL, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 200
            // the download is gone once this closure returns: keep it
            var kept: URL?
            if let tempURL = tempURL {
                let dest = FileManager.default.temporaryDirectory.appendingPathComponent("SimplCourses-\(release.version).zip")
                try? FileManager.default.removeItem(at: dest)
                if (try? FileManager.default.moveItem(at: tempURL, to: dest)) != nil { kept = dest }
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.progressObservation = nil
                guard error == nil, let zip = kept else {
                    self.state = .failed(error?.localizedDescription ?? "The update could not be downloaded.", Date())
                    return
                }
                // an error page in the zip's place (a release that is not public, a wrong address) is not a mismatch: say what came back
                guard status == 200 else {
                    try? FileManager.default.removeItem(at: zip)
                    self.state = .failed("The download address answered \(status) \(HTTPURLResponse.localizedString(forStatusCode: status)) instead of the app.", Date())
                    return
                }
                self.state = .installing
                do {
                    try self.finish(zip: zip, release: release)
                } catch {
                    try? FileManager.default.removeItem(at: zip)
                    self.state = .failed(error.localizedDescription, Date())
                }
            }
        }
        progressObservation = task.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            let fraction = progress.fractionCompleted
            DispatchQueue.main.async {
                guard let self = self else { return }
                if case .downloading = self.state { self.state = .downloading(fraction) }
            }
        }
        task.resume()
    }

    /// The zip checked, unpacked and put in this copy's place, then the new copy launched as this one quits.
    private func finish(zip: URL, release: Release) throws {
        let data = try Data(contentsOf: zip)
        guard data.count > 4, data[data.startIndex] == 0x50, data[data.startIndex + 1] == 0x4B else { // "PK": a zip
            throw UpdateError("The download is not a zip (a web page in its place, most likely), so it was not installed.")
        }
        if let expected = release.sha256?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !expected.isEmpty {
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest == expected else { throw UpdateError("The download did not match the published checksum, so it was not installed.") }
        }
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("SimplCoursesUpdate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work); try? FileManager.default.removeItem(at: zip) }
        // ditto keeps a bundle whole (its resource forks, its signature) where a plain unzip may not
        guard Shell.run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path]) == 0 else { throw UpdateError("The download could not be unpacked.") }
        let items = try FileManager.default.contentsOfDirectory(at: work, includingPropertiesForKeys: nil)
        guard let newApp = items.first(where: { $0.pathExtension == "app" }) else { throw UpdateError("The download held no app.") }
        guard let newBundle = Bundle(url: newApp), newBundle.bundleIdentifier == Bundle.main.bundleIdentifier else { throw UpdateError("The download is not Simpl Courses.") }
        guard Shell.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path]) == 0 else { throw UpdateError("The download's signature did not check out, so it was not installed.") }
        let current = Placement.originalURL // (the app as the user sees it, not a temporary copy macOS made)
        var target = current
        if Placement.isTranslocated || !FileManager.default.isWritableFile(atPath: current.deletingLastPathComponent().path) {
            // this copy cannot be replaced where it is (a temporary copy macOS made of an app opened from Downloads, or a
            // folder that cannot be written): the new one goes to the Applications folder, and this one to the Trash
            target = try Placement.applicationsFolder().appendingPathComponent(current.lastPathComponent)
        }
        let inPlace = target.standardizedFileURL.path == current.standardizedFileURL.path
        var trashed: NSURL?
        if FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.trashItem(at: target, resultingItemURL: &trashed) // this copy, or an older one in Applications
        }
        do {
            try FileManager.default.moveItem(at: newApp, to: target)
        } catch {
            if let back = trashed as URL? { try? FileManager.default.moveItem(at: back, to: target) } // what was there, back
            throw error
        }
        if !inPlace { try? FileManager.default.trashItem(at: current, resultingItemURL: nil) } // (a temporary copy cannot be trashed: it stays)
        Shell.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", target.path]) // (no quarantine mark: macOS runs it in place, where Safari sees it)
        _ = LSRegisterURL(target as CFURL, true)
        Placement.relaunch(target, quietly: !asked) // the new copy opens once this one has quit (2.99.104: one that came by itself, out of sight)
    }

    /// The versions published, newest first, each with its Mac zip: for the Developer section's rollback. A release
    /// without a Mac zip is left out. (2.99.133) Every one of them: the site's list of all the app's versions
    /// (/app/safari-versions.json, written by scripts/publish-site.sh) — one small file — or, when it cannot be read,
    /// GitHub's releases a hundred to a page, up to ten pages. Until 2.99.132 only the first 40 of GitHub's releases were
    /// read, and with the Mac app's and Windows' releases among them only the last few versions were offered.
    func releases(_ completion: @escaping ([[String: Any]]) -> Void) {
        fetchJSON(URL(string: "https://simplcourses.com/app/safari-versions.json")!, github: false) { json in
            let listed = ((json as? [String: Any])?["versions"] as? [[String: Any]]) ?? []
            let fromSite = Self.newestFirst(listed.compactMap { Self.siteVersion($0) })
            if !fromSite.isEmpty {
                completion(fromSite)
                return
            }
            self.githubReleases(page: 1, found: []) { all in completion(Self.newestFirst(all)) }
        }
    }

    /// Where every version's zip is published: a version listed anywhere else is not offered.
    private static let releaseDownloads = "https://github.com/26VirenS/BetterCourseViewer/releases/download/"

    /// One version from the site's list, as the Developer section takes it.
    private static func siteVersion(_ r: [String: Any]) -> [String: Any]? {
        guard let version = r["version"] as? String, !version.isEmpty,
              let url = r["url"] as? String, url.hasPrefix(releaseDownloads) else { return nil }
        var d: [String: Any] = ["version": version, "url": url]
        if let s = r["size"] as? Int { d["size"] = s }
        if let p = r["published"] as? String { d["published"] = p }
        if let h = r["sha256"] as? String, !h.isEmpty { d["sha256"] = h }
        if let b = r["beta"] as? Bool { d["beta"] = b }
        return d
    }

    /// Newest first, each version once.
    private static func newestFirst(_ list: [[String: Any]]) -> [[String: Any]] {
        var seen = Set<String>()
        let once = list.filter { seen.insert(($0["version"] as? String) ?? "").inserted }
        return once.sorted { isNewer(($0["version"] as? String) ?? "", than: ($1["version"] as? String) ?? "") }
    }

    /// A JSON file read, handed back on the main queue (as every answer here is); nil when it could not be.
    private func fetchJSON(_ url: URL, github: Bool, _ done: @escaping (Any?) -> Void) {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.timeoutInterval = 20
        if github { request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept") }
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            DispatchQueue.main.async {
                guard ok, let data = data else { done(nil); return }
                done(try? JSONSerialization.jsonObject(with: data))
            }
        }.resume()
    }

    /// GitHub's releases, page after page (the site's list could not be read): every one with the app's zip.
    private func githubReleases(page: Int, found: [[String: Any]], _ done: @escaping ([[String: Any]]) -> Void) {
        let url = URL(string: "https://api.github.com/repos/26VirenS/BetterCourseViewer/releases?per_page=100&page=\(page)")!
        fetchJSON(url, github: true) { json in
            let list = (json as? [[String: Any]]) ?? []
            var out = found
            for r in list {
                guard let tag = r["tag_name"] as? String, let assets = r["assets"] as? [[String: Any]] else { continue }
                let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                guard let asset = assets.first(where: { ($0["name"] as? String) == "Simpl-Courses-Mac-\(version).zip" }),
                      let zip = asset["browser_download_url"] as? String else { continue }
                var d: [String: Any] = ["version": version, "url": zip]
                if let s = asset["size"] as? Int { d["size"] = s }
                if let p = r["published_at"] as? String { d["published"] = p }
                if let digest = asset["digest"] as? String, digest.hasPrefix("sha256:") { d["sha256"] = String(digest.dropFirst(7)) }
                if let b = r["prerelease"] as? Bool { d["beta"] = b }
                out.append(d)
            }
            if list.count == 100 && page < 10 {
                self.githubReleases(page: page + 1, found: out, done)
            } else {
                done(out)
            }
        }
    }

    /// The Developer section's rollback: the version named, put in this copy's place — the same
    /// download, checks and relaunch as an update. (2.99.35) The hold is kept first (`rolledBackFrom`,
    /// read by the version put back as it opens), or the next check would put the newest straight
    /// back: the app stays on the version put back until a version newer than the one it replaced
    /// comes out or Update now is pressed.
    func rollback(to version: String, url: URL, sha256: String?) {
        switch state {
        case .downloading, .installing: return
        default: break
        }
        let defaults = UserDefaults.standard
        defaults.set(holdAfterRollback, forKey: Self.rolledBackKey)
        // (a version from before 2.99.35 knows no hold, only the old switch: off, it stays too; this version and later
        // ones forget it as they open)
        defaults.set(false, forKey: Self.oldAutomaticKey)
        state = .available(Release(version: version, url: url, sha256: (sha256 ?? "").isEmpty ? nil : sha256, notes: nil, size: nil))
        asked = true
        begin()
    }

    /// The state as the settings window shows it. (2.99.35) `rolledBackFrom` while a version put back is held, `hold`
    /// the version a rollback now would hold back to, and `waits` when the version found waits for Update now.
    var report: [String: Any] {
        var d: [String: Any] = ["version": currentVersion, "feed": feedURL.absoluteString, "hold": holdAfterRollback, "checked": lastCheck?.timeIntervalSince1970 ?? 0, "beta": beta, "canary": canary]
        if let from = rolledBackFrom { d["rolledBackFrom"] = from }
        switch state {
        case .idle: d["state"] = "idle"
        case .checking: d["state"] = "checking"
        case .upToDate: d["state"] = "upToDate"
        case .available(let r):
            d["state"] = "available"
            d["available"] = r.version
            d["availableBeta"] = foundBeta
            d["waits"] = waitsForUpdateNow(r)
            if let n = r.notes { d["notes"] = n }
            if let s = r.size { d["size"] = s }
        case .downloading(let p):
            d["state"] = "downloading"
            d["progress"] = p
        case .installing: d["state"] = "installing"
        case .failed(let m, _):
            d["state"] = "failed"
            d["message"] = m
        }
        return d
    }
}
