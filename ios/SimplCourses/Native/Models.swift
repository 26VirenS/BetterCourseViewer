import Foundation

// What the page's engine answers (extension/content/app/native-app.js), one shape per call. Every field
// the app does not strictly need is optional, so a page a version apart still decodes.

struct WorkFlag: Codable, Hashable {
    var word: String
    var kind: String?
}

struct Person: Codable, Hashable {
    var name: String
    var email: String?
    var pronouns: String?
    var initials: String?
    var avatar: String?
}

struct Snapshot: Codable {
    var me: Person?
    var notifUnread: Int?
    var inboxUnread: Int?
    var dark: Bool?
    var site: String?
    var host: String?
    var version: String?
    var setupDone: Bool?
    /// The school's site: "canvas" or "d2l" (Brightspace, 2.99.22).
    var lms: String?
    /// (Mac 1.3.8) The school's logo, as the web's sidebar shows it.
    var logo: SchoolLogo?
    /// (Mac 1.3.170) What is open on To Do over the next seven days, for To Do & Calendar's row.
    var todoOpen: Int?
}

/// A school's logo: its address, whether it is a square mark (else a wide one, drawn whole on `bg`, the nav's colour).
struct SchoolLogo: Codable, Hashable {
    var url: String
    var square: Bool?
    var bg: String?
}

struct WorkRow: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var sub: String?
    var course: String?
    var color: String?
    var date: String?
    var time: String?
    var done: Bool
    var flag: WorkFlag?
    var url: String?
    var custom: Bool?
    // To Do's own
    var courseName: String?
    var meta: String?
    var when: String?
    var pri: Int?
    var priShort: String?
    var type: String?
    var series: Int?
    /// (2.99.33) Today's facts one by one, for the Dashboard's one row design: its kind ("Assignment", "Quiz", "My
    /// task") and its points ("10 pts", "1 pt", "").
    var kind: String?
    var pts: String?
    /// (2.99.107) The time it is planned for, pulled to (content/app/plan.js): "Planned Tue 4:00 PM".
    var plan: WorkPlan?
    /// (Mac 1.3.170) To Do beside the calendar (native-app.js `todo` panel): when it is due in words ("Due Fri 11:59 PM",
    /// "Was due …"), whether that is past, and whether it was dismissed (shown with what is done, to be restored).
    var dueText: String?
    var late: Bool?
    var dismissed: Bool?
}

/// (2.99.107) A piece of work's plan: when, for how long, and the words its pill says.
struct WorkPlan: Codable, Hashable {
    var at: String
    var mins: Int
    var past: Bool?
    var words: String
}

/// (2.99.107) Calendar → Sync as native-app.js `calSync` reads it: Simpl's own calendar for a calendar app (2.99.110, in
/// place of Canvas's feed and Send plans) and the student's own calendars linked by their private address.
struct SyncData: Codable {
    var simpl: SimplFeed
    var links: [SyncLink]
}

/// (2.99.110) Simpl's own calendar as native-app.js `feedState` (`feedOn`, `feedOff`, `feedSend`) says it: whether it is
/// on, its private link as each calendar app takes it, when it was last sent and how many events it held, or why not
/// (`problem`: an answer's own `error` would be taken for the call failing).
struct SimplFeed: Codable, Equatable {
    var on: Bool
    var link: String?
    var apple: String?
    var google: String?
    var office: String?
    var outlook: String?
    var sent: String?
    var count: Int
    var problem: String

    static let off = SimplFeed(on: false, link: nil, apple: nil, google: nil, office: nil, outlook: nil, sent: nil, count: 0, problem: "")
}

struct SyncLink: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var color: String?
    var on: Bool
    var read: String?
    var count: Int
    var error: String
}

/// (2.99.107) The free times a piece of work could be planned in (native-app.js `planSlots`).
struct PlanSlots: Codable {
    var title: String?
    var mins: Int?
    var lengths: [Int]?
    var planned: String?
    var due: String?
    var dueWords: String?
    var slots: [PlanSlot]?
    var error: String?
}

struct PlanSlot: Codable, Hashable, Identifiable {
    var at: String
    var day: String
    var time: String
    var id: String { at }
}

struct Counter: Codable, Identifiable, Hashable {
    var key: String
    var label: String
    var value: Int?
    var tone: String?
    var pending: Bool?
    /// The line under the number ("35 points total", "announcements · 2 courses"): the Mac's Dashboard shows it (Mac 1.2).
    var note: String?
    var id: String { key }
    /// (2.99.33) The name that says exactly what it counts ("Announcements", "Graded this week") and its line ("3 unread ·
    /// 2 courses"), for a tile with room for it; `label` and `note` fit any tile.
    var fullLabel: String?
    var fullNote: String?
}

struct TodayList: Codable {
    var heading: String
    var note: String?
    var rows: [WorkRow]
    var empty: String?
}

struct LoadRow: Codable, Identifiable, Hashable {
    var id: String
    var code: String
    var color: String?
    var done: Int
    var total: Int
    /// (2.99.33) "2 / 9 handed in".
    var text: String?
}

struct Today: Codable {
    var dateLine: String?
    var me: Person?
    var notifUnread: Int?
    var counters: [Counter]
    var list: TodayList
    var load: [LoadRow]?
    var idle: Int?
    var hasCourses: Bool?
    /// (2.99.33) The week's load's caption: "Handed in this week".
    var loadCaption: String?
}

struct TodayCounts: Codable {
    var overdue: Int?
    var graded: Int?
    /// The lines under Overdue's and Graded's numbers (Mac 1.2): Graded's with its short name ("this week · 19 / 49
    /// points"), and (2.99.33) with its full name "Graded this week" ("19 / 49 points").
    var overdueNote: String?
    var gradedNote: String?
    var gradedFullNote: String?
}

struct SheetRow: Codable, Identifiable, Hashable {
    var title: String
    var sub: String?
    var color: String?
    var url: String?
    var quiet: Bool?
    var key: String?
    var clearable: Bool?
    var id: String { (key ?? "") + "|" + (url ?? "") + "|" + title }
    /// (2.99.33) `sub`'s facts one by one, for an app that lays them out in columns: the course (the sidebar's name, ""
    /// for none), its kind, `detail` beside the course ("10 pts", "Missing · 15 pts", "19 / 19"), `when` on the right
    /// ("11:59 PM", "Wed 10:30 AM", "Oct 12") and the ISO `date`.
    var course: String?
    var kind: String?
    var detail: String?
    var when: String?
    var date: String?
}

struct SheetSection: Codable, Identifiable, Hashable {
    var title: String
    var quiet: Bool?
    var rows: [SheetRow]
    var id: String { title + "\(rows.count)" }
}

struct ItemsSheetData: Codable {
    var title: String
    var note: String?
    var empty: String?
    var sections: [SheetSection]
}

struct CourseRow: Codable, Identifiable, Hashable {
    var id: String
    var code: String
    var name: String?
    var nickname: String?
    var original: String?
    var color: String?
    var score: Double?
    var scoreText: String
    /// (2.99.33) Why there is no score ("No grade yet", "Hidden by instructor"; "" with one), for the ring's tooltip.
    var scoreWhy: String?
    var unread: Int?
    var url: String
    /// (Mac 1.2.1, allCourses) In the sidebar — the setup's choice — or not; and its term.
    var chosen: Bool?
    var term: String?
    /// (2.99.33) The course's other name only when it says something its label does not ("" otherwise), its term and
    /// first teacher ("Fall 2026 · Yue Lei"), and its unread count in words ("2 unread announcements").
    var altName: String?
    var detail: String?
    var unreadLabel: String?
}

struct CoursesData: Codable {
    var sub: String?
    var rows: [CourseRow]
    var hidden: String?
    var empty: String?
}

struct CourseProgress: Codable, Hashable {
    var done: Int
    var total: Int
}

struct TodoSection: Codable, Identifiable, Hashable {
    var title: String
    var note: String?
    var rows: [WorkRow]
    var id: String { title }
}

struct NamedColor: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var color: String?
}

struct RepeatChoice: Codable, Identifiable, Hashable {
    var key: String
    var label: String
    var id: String { key }
}

struct TodoData: Codable {
    var sub: String?
    var pct: Int
    var done: Int
    var total: Int
    /// (2.99.33) What is left and what is late, as numbers and in words ("17 left", "1 of 18 done", "1 overdue"; "" when
    /// nothing is overdue), for the progress card's big figure.
    var left: Int?
    var overdue: Int?
    var leftText: String?
    var doneText: String?
    var overdueText: String?
    var group: String
    var showDone: Bool
    var sections: [TodoSection]
    /// (Mac 1.3.170) The panel's small summary beside the calendar: its most pressing line ("1 overdue", "3 due today",
    /// "5 to do", "All done") and its tone ("over", "done" or ""), and how many were dismissed (Show Completed's count).
    var sumText: String?
    var sumTone: String?
    var dismissedN: Int?
    var empty: String?
    var courses: [NamedColor]?
    var repeats: [RepeatChoice]?
}

struct GradeCategory: Codable, Hashable, Identifiable {
    var label: String
    var weight: String?
    var value: String?
    var pct: Double?
    var color: String?
    var id: String { label }
}

struct GradeRow: Codable, Identifiable, Hashable {
    var id: String
    var code: String
    var name: String?
    var color: String?
    var url: String?
    var pct: Double?
    var pctText: String
    /// (2.99.33) Why there is no score ("Hidden by instructor", "No grade yet"; "" with one), whether the instructor
    /// hides the total, and the course's first teacher.
    var why: String?
    var hidden: Bool?
    var teacher: String?
    var letter: String?
    var points: Double?
    var graded: Int
    var total: Int
    var own: Bool?
    var target: String?
    var cats: [GradeCategory]
    /// (Mac 1.2.17) The course's grading scale (its instructor's, where the student entered it), and whether it is theirs.
    var scale: [ScaleStep]?
    var ownScale: Bool?
    /// (2.99.158) Where the scale comes from ("own", "course" — its scheme in Canvas, "usual", "standard"), that in words,
    /// and what the student's own cutoffs give way to ("course", "usual", "standard").
    var scaleFrom: String?
    var scaleWords: String?
    var scaleBack: String?
    /// (2.99.33) The course's other name only when it says something new (""), and "7 of 18 graded · 1 not posted yet".
    var altName: String?
    var gradedText: String?
}

struct ScaleStep: Codable, Hashable {
    var letter: String
    var min: Double
    var points: Double
}

struct GradeItem: Codable, Identifiable, Hashable {
    var course: String
    var color: String?
    var name: String
    var band: String
    var pct: Double
    var pctText: String
    var score: String
    var url: String?
    var id: String { (url ?? "") + name + course }
}

struct TrendPoint: Codable, Hashable {
    var date: String
    var gpa: Double
    /// (2.99.33) The day's GPA and date as every app writes them, for the chart's readout ("3.43", "Oct 12").
    var gpaText: String?
    var dateText: String?
}

struct GradesData: Codable {
    var term: String?
    var gpa: Double?
    var goal: Double
    /// (2.99.33) The GPA shown as a number (3.43: half up; nil with none), the goal as it is shown ("4.00"), the shown
    /// GPA's gap to it (−0.57) and that gap in words ("0.57 below goal", "+0.12 above goal", "On your goal"; "" with no
    /// GPA), and what the GPA is made of ("From 4 courses, each counting equally. … total is hidden by the instructor.").
    var gpaShown: Double?
    var goalText: String?
    var goalGap: Double?
    var goalLine: String?
    var gpaNote: String?
    var scale: [ScaleStep]
    var rows: [GradeRow]
    var items: [GradeItem]
    var counts: [String: Int]?
    var trend: [TrendPoint]?
    var minY: Double?
    var maxY: Double?
    /// (2.99.33) The GPA as it is shown: "3.43" (half up), "–" with none.
    var gpaText: String?
}

struct CalEvent: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var date: String?
    var day: String
    var allDay: Bool?
    var time: String?
    var kind: String?
    var done: Bool?
    var missing: Bool?
    var excused: Bool?
    var sub: String?
    var color: String?
    var url: String?
    /// (2.99.33) Struck through only when it is work handed in or excused; past once its due time, or the event's end,
    /// has gone by (greyed, never struck: a lecture that is over is not cancelled).
    var struck: Bool?
    var past: Bool?
    /// (2.99.95) A time reserved off Find Appointment: its reservation, which Give Back hands to Canvas.
    var reservationId: String?
    /// (2.99.107) "plan" for a time set aside for a piece of work (planId: the work's), "linked" for an event of a calendar
    /// linked in Sync; nil for Canvas's own. A timed one's end.
    var layer: String?
    var planId: String?
    var end: String?
    /// (Mac 1.3.172) A plan's time this block is (a repeating plan's each), whether it repeats, and how many tasks its
    /// group holds (1 for a plan alone).
    var occurs: String?
    var repeats: Bool?
    var tasks: Int?
}

/// (2.99.95) Find Appointment: Canvas's Scheduler as native-app.js `appointments` reads it — the classes with something to
/// sign up for, and each group with the time held and its times by day.
struct AppointmentsData: Codable {
    var groups: [AppointmentGroup]
    var classes: [AppointmentClass]
    var error: String?
}

struct AppointmentClass: Codable, Identifiable, Hashable {
    var code: String
    var name: String
    var color: String?
    var id: String { code }
}

struct AppointmentGroup: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var description: String?
    var location: String?
    var codes: [String]
    var course: String?
    var color: String?
    var minutes: Int?
    var max: Int?
    var groupSignup: Bool?
    var url: String?
    var full: Bool?
    var mine: [AppointmentHeld]
    var days: [AppointmentDay]
}

struct AppointmentHeld: Codable, Identifiable, Hashable {
    var id: String
    var reservationId: String?
    var when: String
}

struct AppointmentDay: Codable, Identifiable, Hashable {
    var key: String
    var label: String
    var sub: String
    var held: Bool?
    var open: Int?
    var slots: [AppointmentSlot]
    var id: String { key }
}

struct AppointmentSlot: Codable, Identifiable, Hashable {
    var id: String
    var time: String
    var start: String?
    var reserved: Bool
    var open: Bool
    var reservationId: String?
}

/// (2.99.95) An action's answer with Canvas's own words when it would not.
struct ActReply: Codable {
    var ok: Bool?
    var error: String?
}

struct CalendarChoice: Codable, Identifiable, Hashable {
    var code: String
    var name: String
    var color: String?
    var on: Bool
    var own: Bool?
    var id: String { code }
}

struct CalendarData: Codable {
    var events: [CalEvent]
    var calendars: [CalendarChoice]
    var notice: String?
    var error: String?
}

struct NotifRow: Codable, Identifiable, Hashable {
    var id: String
    var cat: String
    var catLabel: String
    var title: String
    var sub: String?
    var read: Bool
    var url: String?
    var color: String?
}

struct NotifDay: Codable, Identifiable, Hashable {
    var title: String
    var rows: [NotifRow]
    var id: String { title }
}

struct NotifCat: Codable, Identifiable, Hashable {
    var key: String
    var label: String
    var count: Int
    var id: String { key }
}

struct NotificationsData: Codable {
    var total: Int
    var unread: Int
    var days: [NotifDay]
    var cats: [NotifCat]
    var cleared: Int?
}

struct SearchRow: Codable, Identifiable, Hashable {
    var title: String
    var sub: String?
    var url: String
    var color: String?
    var external: Bool?
    var kind: String?
    var id: String { url + title }
}

struct SearchGroup: Codable, Identifiable, Hashable {
    var title: String
    var rows: [SearchRow]
    var id: String { title }
}

struct SearchData: Codable {
    var groups: [SearchGroup]
}

struct ReleaseNote: Codable, Hashable {
    var kind: String
    var title: String
    var body: String?
    /// (Mac, M16) A note for developers (developer tools, the test channel): left out of what students see — unless
    /// developer mode is on. Off (nil) by default.
    var developer: Bool?
}

struct Release: Codable, Identifiable, Hashable {
    var version: String
    var date: String?
    var notes: [ReleaseNote]
    var id: String { version }
    /// (2.99.33) The day as every date is written: "Oct 12" (the year only when it is not this one).
    var dateText: String?
}

struct WhatsNewData: Codable {
    var version: String?
    var releases: [Release]
}

/// (Mac 1.4.20, iPhone build 89) The school's current courses since the student last chose theirs (`termCheck`): the
/// names of the ones added (a new term begun) and gone (a term ended), and the added ones' ids (marked New).
struct TermChange: Decodable, Equatable {
    var changed: Bool
    var added: [String]
    var removed: [String]
    var addedIds: [String]?
}

struct OK: Codable {
    var ok: Bool?
    var done: Bool?
    var overdue: Int?
    var dark: Bool?
    var view: String?
}

/// A screen of the web interface pushed on a native stack, or a native screen pushed by name.
/// A context (`ctx`) is "courses/<id>" or "groups/<id>": the screens a course and a group share.
enum Route: Hashable {
    case web(url: String, title: String)
    case notifications
    case calendar
    case course(id: String)
    case group(id: String)
    case groups
    case section(ctx: String, kind: String)
    case topic(ctx: String, id: String)
    case assignment(course: String, id: String)
    case page(ctx: String, slug: String)
    case folder(ctx: String, id: String, name: String)
    case inbox
    case conversation(id: String)
}

/// The tab bar: four tabs and Search (iOS shows five at most before it folds the rest into More; the
/// Calendar is pushed from Today and To Do instead, 1.1).
enum AppTab: String, Hashable, CaseIterable {
    case today, courses, todo, grades, search
}
