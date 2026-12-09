import Foundation

// What the page's engine answers for a course, a group and the Inbox (native-app.js, 1.2). As in
// Models.swift, anything the screens can do without is optional, so a page a version apart decodes.

struct Status: Codable, Hashable {
    var word: String
    var kind: String?
}

/// A piece of work in a list (an assignment, a quiz, a dated item of the syllabus).
struct ARow: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var kind: String?
    var sub: String?
    var status: Status?
    var url: String
}

struct SectionLink: Codable, Identifiable, Hashable {
    var kind: String
    var label: String
    var id: String { kind }
}

struct MoreLink: Codable, Identifiable, Hashable {
    var label: String
    var url: String
    var external: Bool?
    var tool: String?
    var id: String { url }
}

/// An announcement or a discussion in a list.
struct PostRow: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var author: String?
    var avatar: String?
    var when: String?
    /// (2.99.33) On Brightspace the forum the topic is in ("Weekly Discussions"; `author` then ""), "" on Canvas.
    var forum: String?
    var preview: String?
    var unread: Bool?
    var unreadCount: Int?
    var replies: Int?
    var graded: Bool?
    var url: String
}

struct FrontPage: Codable, Hashable {
    var title: String
    var excerpt: String?
    var slug: String?
}

struct HomeData: Codable {
    var ctx: String
    var kind: String
    var title: String
    var name: String?
    var sub: String?
    var color: String?
    var teachers: String?
    var score: Double?
    var scoreText: String?
    var letter: String?
    var sections: [SectionLink]
    var more: [MoreLink]?
    var open: [ARow]
    var openCount: Int?
    var done: [ARow]?
    var announcements: [PostRow]
    var front: FrontPage?
    var html: String?
}

struct PostListData: Codable {
    var title: String
    var context: String?
    var color: String?
    var rows: [PostRow]
    var empty: String?
}

struct PostSection: Codable, Identifiable, Hashable {
    var title: String
    var rows: [PostRow]
    var id: String { title }
}

struct DiscussionsData: Codable {
    var title: String
    var context: String?
    var color: String?
    var sections: [PostSection]
    var empty: String?
}

struct Attachment: Codable, Identifiable, Hashable {
    var name: String
    var url: String
    /// (Mac 1.3.8) Canvas's viewer for it (DocViewer: the teacher's marks on it), where Canvas has one.
    var preview: String?
    var id: String { url }
}

/// A reply in a discussion, in reading order, with how deep in its thread it sits.
struct Entry: Codable, Identifiable, Hashable {
    var id: String
    var author: String
    var avatar: String?
    var when: String?
    var text: String
    var html: String?
    var rich: Bool?
    var depth: Int
    var parent: String?
    var deleted: Bool?
    /// (Mac 1.3.76, iPhone 1.7.5) The files the reply came with.
    var attachments: [Attachment]?
}

struct TopicData: Codable {
    var id: String
    var title: String
    var context: String?
    var color: String?
    var author: String?
    var avatar: String?
    var when: String?
    /// (2.99.33) On Brightspace the forum the topic is in ("Weekly Discussions"; `author` then ""), "" on Canvas.
    var forum: String?
    var html: String
    var announcement: Bool?
    var graded: String?
    var assignmentUrl: String?
    var attachments: [Attachment]?
    var locked: Bool?
    var canReply: Bool?
    var needFirst: Bool?
    var lockText: String?
    var entries: [Entry]
    var count: Int?
}

struct ModuleItem: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var type: String
    var indent: Int?
    var url: String?
    var file: Bool?
    var external: Bool?
    var header: Bool?
    var requirement: String?
    var done: Bool?
    var markable: Bool?
    var locked: Bool?
    var lockText: String?
    var sub: String?
    /// (Mac 1.3.203) A tool item's host, the one it launches on: Macmillan Learning's and ALEKS's open in their popup.
    var toolHost: String?
}

struct ModuleData: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var locked: Bool?
    var lockText: String?
    var state: String?
    var done: Bool?
    var progress: String?
    var items: [ModuleItem]
}

struct ModulesData: Codable {
    var title: String
    var context: String?
    var color: String?
    var modules: [ModuleData]
    var empty: String?
}

struct ASection: Codable, Identifiable, Hashable {
    var title: String
    var rows: [ARow]
    var id: String { title }
}

struct AssignmentsData: Codable {
    var title: String
    var context: String?
    var color: String?
    var sections: [ASection]
    var empty: String?
}

struct GradeInfo: Codable, Hashable {
    var text: String
    var score: Double?
    var possible: Double?
    var pct: Double?
    var letter: String?
    var late: String?
    /// (2.99.33) The percentage as every app shows it ("81.3%": half up, one decimal), the whole percent of that shown
    /// figure for a ring (81), the letter's band for its colour ("A"…"F"; nil for pass/fail), and the score and letter
    /// as one chip ("13/16 · B−").
    var pctText: String?
    var pctWhole: Int?
    var band: String?
    var chip: String?
}

struct RubricRating: Codable, Hashable {
    var text: String
    var pts: String?
    var got: Bool?
    /// The level's points as a number, and its own longer description (the Mac's rubric ring).
    var value: Double?
    var long: String?
}

struct RubricRow: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var pts: String?
    var comment: String?
    var ratings: [RubricRating]
    /// What the criterion is worth and was given, its long description, and the marker's note as written (the Mac's
    /// rubric ring).
    var worth: Double?
    var score: Double?
    var desc: String?
    var note: String?
    /// (2.99.33) The points given differ from the picked level's (Canvas allows it), and the mark's badge in words
    /// ("Your mark · 4 pts" when adjusted or no level was picked, "Your mark", "" when not marked).
    var adjusted: Bool?
    var markText: String?
}

struct CommentRow: Codable, Identifiable, Hashable {
    var id: String
    var author: String
    var avatar: String?
    var when: String?
    var text: String
    var attempt: Int?
    var attachments: [Attachment]?
}

struct SubmissionInfo: Codable, Hashable {
    var files: [Attachment]?
    var url: String?
    var text: String?
    /// (Mac 1.3.8) The submission's own page in Canvas: its viewer and comments together.
    var viewer: String?
}

/// How the class did on a piece of work: the five numbers of a box plot, the mean, your own score, out of what.
struct ClassStats: Codable, Hashable {
    var min: Double?
    var lowerQ: Double?
    var median: Double?
    var upperQ: Double?
    var max: Double?
    var mean: Double?
    var mine: Double?
    var possible: Double?
}

struct AssignmentData: Codable {
    var id: String
    var course: String
    var title: String
    var context: String?
    var color: String?
    var kind: String?
    var points: String?
    var due: String?
    /// (2.99.33) "Due Oct 13 at 11:59 PM" ("" with no due date), and the facts in one line for a one-column page ("Due
    /// Sep 30 at 10:30 AM · 16 pts · 1 of 2 attempts used").
    var dueLine: String?
    var factsLine: String?
    var available: String?
    var typesText: String?
    var html: String
    var status: Status?
    var grade: GradeInfo?
    var held: Bool?
    var stats: String?
    /// (Mac 1.3.10) The class's scores as numbers: the box plot.
    var classStats: ClassStats?
    var submitted: String?
    var attemptsText: String?
    var submission: SubmissionInfo?
    var types: [String]
    var allowed: [String]?
    var canSubmit: Bool
    var why: String?
    var resubmit: Bool?
    var quizUrl: String?
    var quizId: String?
    var toolUrl: String?
    /// (Mac 1.3.17) The site the assignment's tool opens (www.knewtonalta.com: the Alta popup).
    var toolHost: String?
    /// (Mac 1.3.17) The tool is Knewton Alta.
    var alta: Bool?
    /// (Mac 1.3.66) A Macmillan Learning assignment (Achieve, Sapling, LaunchPad).
    var macmillan: Bool?
    /// (Mac 1.3.201) An ALEKS assignment.
    var aleks: Bool?
    var ltiQuiz: Bool?
    var discussionUrl: String?
    var canvasUrl: String?
    var comments: [CommentRow]
    var rubric: [RubricRow]
    var rubricTitle: String?
    var rubricScore: String?
    /// (2.99.138, Mac 1.3.215) The More Details panel under the facts: what Canvas says of the assignment that the page
    /// shows nowhere else (courseDetail.extraFacts).
    var extras: [ExtraFact]?
}

/// (2.99.138, Mac 1.3.215) One row of an assignment's More Details: `kind` picks its icon ("group", "peer", "files",
/// "embed"…), `label` and `value` its words ("Counts Toward", "Homework · 20% of your grade"), and `url`, when there is
/// one, where it leads (a path on the school's site, or another site's address).
struct ExtraFact: Codable, Hashable {
    var kind: String
    var label: String
    var value: String
    var url: String?
}

struct PageRow: Codable, Identifiable, Hashable {
    var slug: String
    var title: String
    var sub: String?
    var id: String { slug }
}

struct PagesData: Codable {
    var title: String
    var context: String?
    var color: String?
    var rows: [PageRow]
    var empty: String?
}

struct PageData: Codable {
    var title: String
    var context: String?
    var color: String?
    var slug: String?
    var html: String
    var lockText: String?
    var edited: String?
}

struct FolderRow: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var sub: String?
    var locked: Bool?
}

struct FileRow: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var sub: String?
    var url: String?
    var mime: String?
    var kind: String?
    var locked: Bool?
    /// (2.99.33) What it is in one word, from one vocabulary: PDF, Image, Spreadsheet, Slides, Document, Text, Video,
    /// Audio, Archive, Web page, File.
    var typeText: String?
}

struct FilesData: Codable {
    var title: String
    var context: String?
    var color: String?
    var folders: [FolderRow]
    var files: [FileRow]
    var empty: String?
}

struct PersonRow: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var pronouns: String?
    var avatar: String?
}

struct PeopleSection: Codable, Identifiable, Hashable {
    var title: String
    var rows: [PersonRow]
    var id: String { title }
}

struct PeopleData: Codable {
    var title: String
    var context: String?
    var color: String?
    var sections: [PeopleSection]
    var empty: String?
}

/// A list of work with an optional text above it (Quizzes; the Syllabus with its dated work).
struct RowsData: Codable {
    var title: String
    var context: String?
    var color: String?
    var rows: [ARow]
    var empty: String?
    var html: String?
}

struct CGRow: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var groupId: String
    var possible: Double
    var earned: Double?
    var effective: Double?
    var hypothetical: Bool?
    var added: Bool?
    var badge: String?
    var dropped: Bool?
    var grade: String?
    var counted: Bool?
    var dueText: String?
    var due: String?
    var url: String?
    var scoreText: String
}

struct CGGroup: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var weightText: String?
    var value: String?
    var pct: Double?
    var detail: String?
    var color: String?
    /// (Mac 1.3.69) Its share of the grade, in percent, in a weighted course (nil: it carries none, or the course is by points).
    var weight: Double?
    var graded: Bool?
}

struct CourseGradesData: Codable {
    var id: String
    var code: String
    var name: String?
    var color: String?
    var total: Double?
    var totalText: String
    var letter: String?
    var note: String?
    var final: String?
    var whatIf: Bool
    var weighted: Bool?
    var target: String?
    var scale: [ScaleStep]
    /// (2.99.158) As GradeRow's: where the scale comes from, in words, and what the student's own cutoffs give way to.
    var scaleFrom: String?
    var scaleWords: String?
    var scaleBack: String?
    var groups: [CGGroup]
    var rows: [CGRow]
    var gpa: Double?
    var gpaIf: Double?
    /// (2.99.33) The course's other name only when it says something new (""); how far Simpl's own reading of the scores
    /// is from the LMS's total, while What-If is on ("Simpl’s own estimate differs from Canvas’s total by 7.6 points.";
    /// "" when they agree); the term GPA now and with what-if as they are shown ("3.43"; "" with none); and how much is
    /// graded, the Grades overview's own count ("7 of 18 graded · 1 not posted yet").
    var altName: String?
    var estimateNote: String?
    var gpaText: String?
    var gpaIfText: String?
    var graded: Int?
    var totalItems: Int?
    var gradedText: String?
}

struct GroupRow: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var sub: String?
    var color: String?
    var past: Bool?
    /// (2.99.33) The group's course by its name ("Academic Success Resource Site (2026-27)", as its home names it), and
    /// its code only when that says something new ("ASRS"; "" otherwise), for a tooltip.
    var course: String?
    var courseCode: String?
}

struct GroupsData: Codable {
    var current: [GroupRow]
    var past: [GroupRow]
    var empty: String?
}

struct ConvRow: Codable, Identifiable, Hashable {
    var id: String
    var subject: String
    var who: String
    var preview: String?
    var when: String?
    var unread: Bool?
    var starred: Bool?
    var count: Int?
    var context: String?
    var attachment: Bool?
}

struct InboxData: Codable {
    var scope: String
    var rows: [ConvRow]
    var empty: String?
}

struct Message: Codable, Identifiable, Hashable {
    var id: String
    var author: String
    var avatar: String?
    var mine: Bool
    var when: String?
    var body: String
    /// (2.99.164) What the message quotes under its own words (a reply from a mail app carries the message it answers):
    /// folded away under the bubble until asked for.
    var quoted: String?
    var attachments: [Attachment]?
}

struct ConversationData: Codable {
    var id: String
    var subject: String
    var context: String?
    var people: String?
    var starred: Bool?
    var messages: [Message]
}

struct Recipient: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var sub: String?
}

struct RecipientsData: Codable {
    var rows: [Recipient]
}

struct ComposeContext: Codable, Identifiable, Hashable {
    var code: String
    var name: String
    var color: String?
    var id: String { code }
}

struct ComposeContextsData: Codable {
    var rows: [ComposeContext]
}
