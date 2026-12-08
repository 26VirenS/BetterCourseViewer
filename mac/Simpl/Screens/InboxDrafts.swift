import AppKit
import SwiftUI

// MARK: - Drafts of new messages

/// (1.3.229) A new message put away to finish later: who it is to, its course, its subject, its words, and the files
/// already uploaded for it (in the student's "conversation attachments" folder in Canvas, so they go with it as they
/// are). Canvas keeps no drafts of its own: these stay on this Mac, sealed as the app's other saved data is (Vault).
struct MessageDraft: Codable, Identifiable, Equatable {
    var id: String
    /// The school whose Inbox it was written in.
    var host: String
    var people: [Recipient]
    /// The course it is about: Canvas's context code, its name and colour as New Message showed them.
    var course: String?
    var courseName: String?
    var courseColor: String?
    var subject: String
    var body: String
    var files: [DraftFile]
    var saved: Date

    /// Who it is to, as a row's name line says it.
    var to: String {
        if people.isEmpty { return "No Recipients" }
        let names = people.map(\.name)
        return names.count > 2 ? "\(names[0]), \(names[1]) and \(names.count - 2) more" : names.joined(separator: ", ")
    }

    var title: String {
        let s = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? "No Subject" : s
    }

    /// When it was saved, as the Inbox's rows say when: the time today, else the day.
    var when: String {
        let cal = Calendar.current
        if cal.isDateInToday(saved) { return saved.formatted(date: .omitted, time: .shortened) }
        if cal.isDateInYesterday(saved) { return "Yesterday" }
        return saved.formatted(.dateTime.month(.abbreviated).day())
    }
}

/// A file uploaded for a draft, as its chip in New Message shows it again.
struct DraftFile: Codable, Equatable {
    var name: String
    var sizeText: String
    var fileId: String
}

/// (1.3.229) The drafts of new messages kept on this Mac (Application Support ▸ Simpl ▸ message-drafts.json, sealed),
/// each school's apart. Signing out erases that school's: nothing of an account's is left for whoever signs in next.
/// (The screenshot suite: -SimplDraftsSample YES shows two drafts made up for it, and nothing is read or written.)
@MainActor
final class MessageDrafts: ObservableObject {
    static let shared = MessageDrafts()

    @Published private(set) var all: [MessageDraft] = []
    private let sample = UserDefaults.standard.bool(forKey: "SimplDraftsSample")

    private var file: URL { Vault.folder.appendingPathComponent("message-drafts.json") }

    private init() {
        if sample {
            all = Self.samples()
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let saved = Vault.read(from: file, purpose: "message-drafts"), let list = try? decoder.decode([MessageDraft].self, from: saved.data) {
            all = list
            if saved.legacy { write() }
        }
    }

    /// A school's drafts, the newest first.
    func drafts(_ host: String) -> [MessageDraft] {
        all.filter { sample || $0.host == host }.sorted { $0.saved > $1.saved }
    }

    func draft(_ id: String) -> MessageDraft? { all.first { $0.id == id } }

    /// Saved anew (a draft opened again and saved takes its own place, at the top).
    func save(_ d: MessageDraft) {
        withAnimation(Motion.snappy) {
            all.removeAll { $0.id == d.id }
            all.append(d)
        }
        write()
        NSLog("[Simpl] draft saved (%ld people, %ld files)", d.people.count, d.files.count)
    }

    func delete(_ id: String) {
        guard all.contains(where: { $0.id == id }) else { return }
        withAnimation(Motion.snappy) { all.removeAll { $0.id == id } }
        write()
        NSLog("[Simpl] draft deleted")
    }

    /// A school signed out of: its drafts erased.
    func forget(_ host: String) {
        guard !sample, all.contains(where: { $0.host == host }) else { return }
        all.removeAll { $0.host == host }
        write()
    }

    private func write() {
        guard !sample else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(all) else { return }
        Vault.write(data, to: file, purpose: "message-drafts")
    }

    private static func samples() -> [MessageDraft] {
        let now = Date()
        return [
            MessageDraft(id: "sample-1", host: "", people: [Recipient(id: "u_9001", name: "Dana Reyes", sub: "Teacher")],
                         course: "course_101", courseName: "MATH 140: Calculus I", courseColor: "#22A447",
                         subject: "Question about Problem Set 6",
                         body: "Hi Professor Reyes,\n\nFor number 4, should the final answer stay in terms of π, or should it be rounded to two places? The worked example in class rounded, but the",
                         files: [], saved: now.addingTimeInterval(-25 * 60)),
            MessageDraft(id: "sample-2", host: "", people: [Recipient(id: "u_9002", name: "Alex Kim", sub: "TA")],
                         course: "course_103", courseName: "PHYS 120L: Mechanics Lab", courseColor: "#D6264A",
                         subject: "Lab 5 report",
                         body: "Hi Alex, I was out sick Thursday and missed the pendulum lab. Is there a time this week I could make it up?",
                         files: [DraftFile(name: "Doctor's note.pdf", sizeText: "184 KB", fileId: "sample-file")],
                         saved: now.addingTimeInterval(-2 * 86_400)),
        ]
    }
}

// MARK: - The Drafts mailbox

/// A draft in the Drafts list, drawn as a conversation is: a picture of who it is to, their names, "Draft" in red and
/// when it was saved; the subject, its first words, its course in its colour.
struct DraftRowView: View {
    let draft: MessageDraft
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        let chosen = prominence == .increased
        HStack(alignment: .top, spacing: 10) {
            InboxAvatar(name: draft.people.first?.name ?? "?", size: 38)
                .padding(.leading, 19) // (where a conversation's unread dot and its gap are)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(draft.to)
                        .font(.sBody.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if !draft.files.isEmpty {
                        Image(systemName: "paperclip")
                            .font(.sCallout)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Has an attachment")
                    }
                    Label("Draft", systemImage: "pencil")
                        .labelStyle(.titleAndIcon)
                        .font(.sCallout.weight(.semibold))
                        .foregroundStyle(chosen ? Color.white : Color.red)
                        .fixedSize()
                    Text(draft.when)
                        .font(.sCallout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                Text(draft.title)
                    .font(.sBody)
                    .lineLimit(1)
                let words = draft.body.trimmingCharacters(in: .whitespacesAndNewlines)
                if !words.isEmpty {
                    Text(words.replacingOccurrences(of: "\n", with: " "))
                        .font(.sCallout)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                if let c = draft.courseName, !c.isEmpty {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(chosen ? Color.white.opacity(0.85) : (draft.courseColor.map { Color(hex: $0) } ?? Color.secondary.opacity(0.5)))
                            .frame(width: 7, height: 7)
                        Text(c)
                            .font(.sFootnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.top, 1)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

/// A draft chosen in the list, read beside it: its subject, who it is to, its course, its words and files, when it was
/// saved; at its foot, in glass, Delete Draft and Continue Writing (which opens it in New Message).
struct DraftReader: View {
    let draft: MessageDraft
    let delete: () -> Void
    let resume: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(draft.title)
                    .font(.sTitle2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 12)
                fact("person.2", "To \(draft.to)")
                if let c = draft.courseName, !c.isEmpty {
                    fact("book.closed", c)
                }
                Divider()
                    .padding(.vertical, 16)
                let words = draft.body.trimmingCharacters(in: .whitespacesAndNewlines)
                Text(words.isEmpty ? "Nothing written yet." : draft.body)
                    .font(.sBody)
                    .foregroundStyle(words.isEmpty ? .secondary : .primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if !draft.files.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(draft.files, id: \.fileId) { f in
                            Label {
                                HStack(spacing: 8) {
                                    Text(f.name)
                                    Text(f.sizeText)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "doc")
                            }
                            .font(.sCallout)
                        }
                    }
                    .padding(.top, 14)
                }
                Text(savedLine)
                    .font(.sFootnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 18)
            }
            .padding(.horizontal, 32)
            .padding(.top, 24)
            .padding(.bottom, 90)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button(role: .destructive, action: delete) {
                    Label("Delete Draft", systemImage: "trash")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.red)
                .padding(.leading, 14)
                .help("Delete this draft")
                Spacer()
                Button(action: resume) {
                    Label("Continue Writing", systemImage: "pencil")
                }
                .glassButton(prominent: true)
                .help("Open it in New Message")
            }
            .controlSize(.large)
            .padding(5)
            .glassCapsule()
            .padding(.horizontal, 32)
            .padding(.bottom, 14)
        }
        .background(PageGround())
    }

    /// When it was saved, and where: on this Mac (Canvas has none of it).
    private var savedLine: String {
        if Calendar.current.isDateInToday(draft.saved) {
            return "Saved on this Mac at \(draft.saved.formatted(date: .omitted, time: .shortened))"
        }
        return "Saved on this Mac on \(draft.saved.formatted(date: .abbreviated, time: .shortened))"
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.sBody)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .padding(.vertical, 3)
    }
}
