import Foundation

/// What's New in Simpl for Mac (1.3.3): the Mac app's own notes, not the web extension's — what changed in each version
/// of this app, newest first. A note is a kind (new | improved | fixed), a title of two to five plain words (22
/// characters at most) and a short plain line (60 at most), as the web's notes are written (content/app/whatsnew-notes.js).
/// Every release adds its entry here; the newest must be the app's own version.
///
/// After an update, the versions since the one last seen are shown once (when the sheet is really up they are marked
/// seen); a first run sees none (its setup comes instead). Help ▸ What's New shows them all.
///
/// (M16) What a student sees: a few highlights — five at most, new before improved before fixed, the newest first —
/// from the versions since the one last seen (Help ▸ What's New: from the newest versions), and every version's notes
/// behind See All Changes. A note for developers (`developer: true`: developer tools, the test channel) is left out of
/// both unless developer mode is on; a version with nothing else is left out whole.
enum MacWhatsNew {
    static let releases: [Release] = [
        Release(version: "1.4.20", date: "2026-12-24", notes: [
            ReleaseNote(kind: "new", title: "New Term, New Courses", body: "When your courses change, pick the ones you take now."),
        ]),
        Release(version: "1.4.19", date: "2026-12-18", notes: [
            ReleaseNote(kind: "fixed", title: "Submitting a Quiz", body: "Simpl no longer quits after you submit a quiz."),
            ReleaseNote(kind: "improved", title: "Quizzes Side by Side", body: "Each quiz opens in a tab of its own, never in another's."),
        ]),
        Release(version: "1.4.18", date: "2026-12-17", notes: [
            ReleaseNote(kind: "fixed", title: "Formulas Shown Once", body: "Numbers and formulas in quizzes no longer show twice."),
        ]),
        Release(version: "1.4.17", date: "2026-12-17", notes: [
            ReleaseNote(kind: "fixed", title: "Loading Spinner", body: "The spinner sits in the middle of its button."),
        ]),
        Release(version: "1.4.16", date: "2026-12-17", notes: [
            ReleaseNote(kind: "improved", title: "Loading Spinner", body: "Refresh turns into a quick spinner while things load."),
        ]),
        Release(version: "1.4.15", date: "2026-12-17", notes: [
            ReleaseNote(kind: "new", title: "Practice This Quiz", body: "Answer a quiz again, each question checked as you go."),
            ReleaseNote(kind: "improved", title: "Loading on Refresh", body: "The Refresh arrow turns whenever something is loading."),
            ReleaseNote(kind: "improved", title: "Knewton Alta", body: "Full topic names, and a cleaner Simpl Look switch."),
        ]),
        Release(version: "1.4.14", date: "2026-12-17", notes: [
            ReleaseNote(kind: "new", title: "Quiz Flashcards", body: "Study a quiz's feedback as flashcards. Nothing is saved."),
        ]),
        Release(version: "1.4.13", date: "2026-12-17", notes: [
            ReleaseNote(kind: "improved", title: "Tool Tabs Come Back", body: "Alta and Macmillan tabs come back after a restart."),
        ]),
        Release(version: "1.4.12", date: "2026-12-17", notes: [
            ReleaseNote(kind: "improved", title: "Loading on Reload", body: "The reload arrow turns in purple, faster, while things load."),
        ]),
        Release(version: "1.4.11", date: "2026-12-12", notes: [
            ReleaseNote(kind: "fixed", title: "Scroll While Selecting", body: "Drag a selection past the edge and the page scrolls with it."),
        ]),
        Release(version: "1.4.10", date: "2026-12-11", notes: [
            ReleaseNote(kind: "new", title: "See Your Update Finish", body: "While Simpl updates, a small window shows its progress and tells you when Simpl is up to date."),
        ]),
        Release(version: "1.4.9", date: "2026-12-11", notes: [
            ReleaseNote(kind: "new", title: "⌘-Click for a Background Tab", body: "⌘-click anything to open it in a tab behind the one you’re on."),
            ReleaseNote(kind: "improved", title: "Files Open Right Away", body: "A file’s tab opens at the click, its progress in the tab bar."),
            ReleaseNote(kind: "improved", title: "Tabs Hold Still as You Close", body: "Tabs keep their width a moment, so you can close several in a row."),
            ReleaseNote(kind: "fixed", title: "⌘W Closes a Tab", body: "⌘W closes tabs and no longer hides Simpl."),
        ]),
        Release(version: "1.4.8", date: "2026-12-11", notes: [
            ReleaseNote(kind: "new", title: "Tab Shortcuts, as in Safari", body: "⌃Tab switches tabs, and ⇧⌘T reopens the last one closed."),
        ]),
        Release(version: "1.4.7", date: "2026-12-11", notes: [
            ReleaseNote(kind: "fixed", title: "Pieces Under the Tab", body: "An assignment’s tabs float just below its tab, not over the bar."),
        ]),
        Release(version: "1.4.6", date: "2026-12-11", notes: [
            ReleaseNote(kind: "improved", title: "Floating Tab Pieces", body: "An assignment’s tabs float under it, fading until you point at it."),
            ReleaseNote(kind: "fixed", title: "Each Tool in Its Own Tab", body: "Opening a tool no longer replaces one already open."),
        ]),
        Release(version: "1.4.5", date: "2026-12-11", notes: [
            ReleaseNote(kind: "new", title: "Tabs Inside an Assignment", body: "Its rubric, feedback and tools sit in a bar under its tab."),
            ReleaseNote(kind: "improved", title: "Back Where You Were", body: "Closing a tab returns to the tab you opened it from."),
        ]),
        Release(version: "1.4.4", date: "2026-12-11", notes: [
            ReleaseNote(kind: "new", title: "Signs In Behind the Scenes", body: "Your screens open at once while Simpl signs you in."),
            ReleaseNote(kind: "new", title: "Right Where You Left Off", body: "After a restart or update, your screen and tabs come back."),
        ]),
        Release(version: "1.4.3", date: "2026-12-11", notes: [
            ReleaseNote(kind: "new", title: "Everything in Tabs", body: "Assignments, discussions and pages open in new tabs."),
            ReleaseNote(kind: "improved", title: "Grouped Tabs", body: "Feedback and rubrics sit right after their assignment."),
            ReleaseNote(kind: "improved", title: "Popups, as Before", body: "What’s New, History and Help open on top again."),
        ]),
        Release(version: "1.4.2", date: "2026-12-11", notes: [
            ReleaseNote(kind: "new", title: "Files Open in Tabs", body: "A file from class opens in a tab, ready to download."),
            ReleaseNote(kind: "improved", title: "Feedback in a Tab", body: "Feedback on your work opens as a tab, with its files."),
        ]),
        Release(version: "1.4.1", date: "2026-12-11", notes: [
            ReleaseNote(kind: "new", title: "Tabs, as in Safari", body: "Tools, quizzes and links open in tabs in the window."),
            ReleaseNote(kind: "new", title: "A Tools Menu", body: "Every tool is a click away in the menu bar."),
            ReleaseNote(kind: "improved", title: "Spotlight-Style Search", body: "⌘K opens search in the middle, as on macOS."),
            ReleaseNote(kind: "improved", title: "A Tidier Menu Bar", body: "Menus sorted by what Simpl does, with ⌘3 for Courses."),
        ]),
        Release(version: "1.4.0", date: "2026-12-11", notes: [
            ReleaseNote(kind: "improved", title: "No Training Courses", body: "Setup leaves out courses with “training” in the name."),
            ReleaseNote(kind: "fixed", title: "GPA History, Kept Safe", body: "Recording today’s GPA never replaces the days before."),
            ReleaseNote(kind: "new", title: "Canary Updates", body: "Developer ▸ Updates can get canary builds first.", developer: true),
            ReleaseNote(kind: "new", title: "Developer Mode in the Menu", body: "Simpl ▸ Developer Mode turns it on or off.", developer: true),
        ]),
        Release(version: "1.3.239", date: "2026-12-10", notes: [
            ReleaseNote(kind: "improved", title: "Slide the Scale", body: "Set grading cutoffs on a bar you slide, as on the web."),
        ]),
        Release(version: "1.3.238", date: "2026-12-10", notes: [
            ReleaseNote(kind: "fixed", title: "GPA Trend Recorded", body: "Grades keeps a day of your GPA history, for its trend."),
            ReleaseNote(kind: "fixed", title: "Your Classes, Kept", body: "Setup starts from the classes you chose before."),
        ]),
        Release(version: "1.3.237", date: "2026-12-10", notes: [
            ReleaseNote(kind: "fixed", title: "Periodic Table, Steady", body: "The table no longer freezes Simpl in a narrow window."),
        ]),
        Release(version: "1.3.236", date: "2026-12-09", notes: [
            ReleaseNote(kind: "improved", title: "Cleaner Course Bar", body: "Grades’ course bar shows names and scores, no rings."),
            ReleaseNote(kind: "fixed", title: "Grade Cards Line Up", body: "The grade card keeps to its column, What-If at its foot."),
        ]),
        Release(version: "1.3.235", date: "2026-12-09", notes: [
            ReleaseNote(kind: "fixed", title: "One Simpl at a Time", body: "An update no longer leaves a second Simpl open."),
        ]),
        Release(version: "1.3.234", date: "2026-12-09", notes: [
            ReleaseNote(kind: "fixed", title: "Stays Signed In", body: "Your Canvas sign-in is kept between launches again."),
        ]),
        Release(version: "1.3.233", date: "2026-12-09", notes: [
            ReleaseNote(kind: "fixed", title: "Stays Signed In", body: "Canvas keeps you signed in when Simpl updates."),
            ReleaseNote(kind: "new", title: "End Repeat", body: "A repeating plan can stop on a day you pick."),
            ReleaseNote(kind: "fixed", title: "Letters Match Canvas", body: "A course’s letter follows Canvas’s own scale."),
        ]),
        Release(version: "1.3.232", date: "2026-12-09", notes: [
            ReleaseNote(kind: "new", title: "Sidebar Rail", body: "Collapse the sidebar to icons; point at it to open it."),
            ReleaseNote(kind: "improved", title: "Grades, All in View", body: "Each course’s grades show right under the course bar."),
            ReleaseNote(kind: "new", title: "Grading Scales", body: "Your course’s own scale is used; set the cutoffs yourself."),
            ReleaseNote(kind: "fixed", title: "Stays Signed In", body: "Updating Simpl no longer signs you out of Canvas."),
            ReleaseNote(kind: "improved", title: "Canvas Settings", body: "Your Canvas settings are in the ⋯ menu by your name."),
        ]),
        Release(version: "1.3.231", date: "2026-12-08", notes: [
            ReleaseNote(kind: "improved", title: "Grades, Simpler", body: "Your courses sit in one bar; pick one to see it all."),
            ReleaseNote(kind: "fixed", title: "Inbox Mailboxes", body: "The mailbox showing reads clearly in every theme."),
        ]),
        Release(version: "1.3.230", date: "2026-12-08", notes: [
            ReleaseNote(kind: "fixed", title: "Quiz Answers Fixed", body: "Feedback shows equations and number answers as Canvas does."),
        ]),
        Release(version: "1.3.229", date: "2026-12-08", notes: [
            ReleaseNote(kind: "new", title: "Message Drafts", body: "Save Draft in New Message; finish it later in Inbox ▸ Drafts."),
        ]),
        Release(version: "1.3.228", date: "2026-12-08", notes: [
            ReleaseNote(kind: "new", title: "Open in Browser", body: "A globe beside Open Tool opens the tool in your browser."),
        ]),
        Release(version: "1.3.227", date: "2026-12-07", notes: [
            ReleaseNote(kind: "fixed", title: "No-Going-Back Quizzes", body: "Quizzes and surveys that lock each question now open."),
        ]),
        Release(version: "1.3.226", date: "2026-12-05", notes: [
            ReleaseNote(kind: "new", title: "Beta Updates", body: "Choose whether to get betas in Settings ▸ Updates."),
            ReleaseNote(kind: "fixed", title: "People in New Message", body: "Everyone found shows under To, with their role and courses."),
        ]),
        Release(version: "1.3.225", date: "2026-12-05", notes: [
            ReleaseNote(kind: "fixed", title: "What-If Like Canvas", body: "What-If works out your grade exactly as Canvas does."),
        ]),
        Release(version: "1.3.224", date: "2026-11-25", notes: [
            ReleaseNote(kind: "fixed", title: "Square Dashboard Tiles", body: "The Dashboard's counters stay square in a narrow window, their names and numbers lined up."),
            ReleaseNote(kind: "fixed", title: "Rubric Levels Stay Open", body: "Opening a rubric level's whole words no longer closes the app."),
        ]),
        Release(version: "1.3.223", date: "2026-11-24", notes: [
            ReleaseNote(kind: "fixed", title: "Whole Rubric Levels", body: "Click More on a rubric level to read all of what it asks."),
        ]),
        Release(version: "1.3.222", date: "2026-11-23", notes: [
            ReleaseNote(kind: "new", title: "Tool Bubbles", body: "External Tools are bubbles in each tool's own logo and colour."),
        ]),
        Release(version: "1.3.221", date: "2026-11-14", notes: [
            ReleaseNote(kind: "improved", title: "Out of Beta", body: "Every change since 1.3.207, now for every Mac."),
        ]),
        Release(version: "1.3.220", date: "2026-11-12", notes: [
            ReleaseNote(kind: "improved", title: "Glass Download", body: "A file's Download button is blue Liquid Glass, off the edge."),
        ]),
        Release(version: "1.3.219", date: "2026-11-12", notes: [
            ReleaseNote(kind: "improved", title: "Download Stands Out", body: "Download is its own big blue button in a file's preview."),
        ]),
        Release(version: "1.3.218", date: "2026-11-10", notes: [
            ReleaseNote(kind: "improved", title: "Better Scaling", body: "Grades chart and cards keep their shape in small windows."),
        ]),
        Release(version: "1.3.217", date: "2026-11-10", notes: [
            ReleaseNote(kind: "fixed", title: "Counter Names Whole", body: "A long counter name shrinks instead of breaking a word."),
        ]),
        Release(version: "1.3.216", date: "2026-11-10", notes: [
            ReleaseNote(kind: "improved", title: "Dashboard Fits Smaller", body: "Two columns and six counters on a smaller window too."),
        ]),
        Release(version: "1.3.215", date: "2026-11-03", notes: [
            ReleaseNote(kind: "new", title: "More Details", body: "Extra assignment info sits in a panel under the due date."),
        ]),
        Release(version: "1.3.214", date: "2026-11-02", notes: [
            ReleaseNote(kind: "improved", title: "Whole Questions", body: "Exported questions include the parts you scroll to see."),
            ReleaseNote(kind: "improved", title: "Question on the Glass", body: "Macmillan's question box is the glass itself now."),
        ]),
        Release(version: "1.3.213", date: "2026-11-01", notes: [
            ReleaseNote(kind: "new", title: "Export Questions", body: "Macmillan, ALEKS and Alta questions saved as pictures."),
            ReleaseNote(kind: "new", title: "Every Question at Once", body: "In Macmillan, every question goes into one zip in Downloads."),
        ]),
        Release(version: "1.3.212", date: "2026-11-01", notes: [
            ReleaseNote(kind: "improved", title: "One Kind of Popup", body: "Every popup has the same header, its × at the top right."),
            ReleaseNote(kind: "improved", title: "A Calendar That Fits", body: "Narrow months show dots, and To Do keeps each course."),
            ReleaseNote(kind: "improved", title: "Easier to Read", body: "Each counter its own colour, and plainer words throughout."),
            ReleaseNote(kind: "fixed", title: "Every Grade in View", body: "The What-If bar no longer hides the last grades."),
        ]),
        Release(version: "1.3.211", date: "2026-11-01", notes: [
            ReleaseNote(kind: "new", title: "Community Tools", body: "Add tools other students made from Simpl Community."),
            ReleaseNote(kind: "new", title: "Try One Before Adding", body: "Each tool works right in the browser, then add it."),
            ReleaseNote(kind: "improved", title: "Yours, Even Offline", body: "Added tools keep your numbers and need no connection."),
            ReleaseNote(kind: "fixed", title: "Tests Stay Open", body: "Updates wait while Alta, ALEKS or Macmillan is open."),
            ReleaseNote(kind: "fixed", title: "Steadier Calendar Sync", body: "Google and Outlook no longer get duplicate events."),
        ]),
        Release(version: "1.3.210", date: "2026-11-01", notes: [
            ReleaseNote(kind: "improved", title: "Where Updates Come From", body: "Developer tools say which feed this Mac updates from.", developer: true),
        ]),
        Release(version: "1.3.209", date: "2026-11-01", notes: [
            ReleaseNote(kind: "new", title: "Test Builds", body: "Developer tools can join a test channel for early builds.", developer: true),
        ]),
        Release(version: "1.3.208", date: "2026-11-01", notes: [
            ReleaseNote(kind: "new", title: "Share Your Theme", body: "Send your theme to Simpl Community from Appearance."),
        ]),
        Release(version: "1.3.207", date: "2026-10-31", notes: [
            ReleaseNote(kind: "fixed", title: "Never Stuck Updating", body: "Every Mac gets the newest version, betas included."),
            ReleaseNote(kind: "new", title: "A Day, Then Updated", body: "An update waiting a day is put in 30 minutes later."),
            ReleaseNote(kind: "improved", title: "Quizzes Come First", body: "No update ever restarts Simpl during a quiz."),
        ]),
        Release(version: "1.3.206", date: "2026-10-30", notes: [
            ReleaseNote(kind: "improved", title: "Questions on Glass", body: "Macmillan and ALEKS questions on glass, dark in Dark Mode."),
        ]),
        Release(version: "1.3.205", date: "2026-10-30", notes: [
            ReleaseNote(kind: "improved", title: "One Big List", body: "A tool's popup is bigger and lists all its work in order."),
        ]),
        Release(version: "1.3.204", date: "2026-10-30", notes: [
            ReleaseNote(kind: "improved", title: "List or Activity", body: "The Dashboard shows a list by day or recent activity."),
            ReleaseNote(kind: "improved", title: "Tool Lists in a Popup", body: "Choosing a tool opens its list in a popup over the page."),
            ReleaseNote(kind: "fixed", title: "No Surprise Reopening", body: "Updates wait while Simpl is closed and never jump in front."),
        ]),
        Release(version: "1.3.203", date: "2026-10-30", notes: [
            ReleaseNote(kind: "new", title: "Modules, in the Popup", body: "Macmillan and ALEKS module items open in their popup."),
        ]),
        Release(version: "1.3.202", date: "2026-10-30", notes: [
            ReleaseNote(kind: "new", title: "A Start Page, as Alta", body: "Macmillan homework opens on a start page with Start."),
            ReleaseNote(kind: "improved", title: "Smoother Questions", body: "Moving between Macmillan questions animates like a quiz."),
            ReleaseNote(kind: "improved", title: "A Better Tool List", body: "A tool's list shows what's next, to do, and done."),
            ReleaseNote(kind: "fixed", title: "No More Load Button", body: "Tools that ask to load in a new window just open."),
        ]),
        Release(version: "1.3.201", date: "2026-10-30", notes: [
            ReleaseNote(kind: "fixed", title: "Homework in Its Popup", body: "Macmillan and ALEKS homework now opens in its own popup."),
        ]),
        Release(version: "1.3.200", date: "2026-10-30", notes: [
            ReleaseNote(kind: "new", title: "Questions on Glass", body: "Macmillan and ALEKS questions now sit on Liquid Glass."),
        ]),
        Release(version: "1.3.199", date: "2026-10-30", notes: [
            ReleaseNote(kind: "new", title: "Homework, Like Alta", body: "Macmillan and ALEKS open in a glass popup, as Alta does."),
        ]),
        Release(version: "1.3.198", date: "2026-10-30", notes: [
            ReleaseNote(kind: "new", title: "ALEKS, Simpler", body: "ALEKS homework gets a cleaner look. Simpl Look turns it off."),
        ]),
        Release(version: "1.3.197", date: "2026-10-30", notes: [
            ReleaseNote(kind: "new", title: "Macmillan, Simpler", body: "Macmillan homework gets a cleaner look. Simpl Look turns it off."),
        ]),
        Release(version: "1.3.196", date: "2026-10-30", notes: [
            ReleaseNote(kind: "new", title: "Record a Tool's Page", body: "Developers can record a tool's page as it changes.", developer: true),
        ]),
        Release(version: "1.3.195", date: "2026-10-29", notes: [
            ReleaseNote(kind: "new", title: "Drag to Unplan", body: "Drag a plan onto To Do to take it off the calendar."),
        ]),
        Release(version: "1.3.194", date: "2026-10-29", notes: [
            ReleaseNote(kind: "improved", title: "Faster Updates", body: "Simpl looks for a new version every 30 seconds."),
        ]),
        Release(version: "1.3.193", date: "2026-10-29", notes: [
            ReleaseNote(kind: "improved", title: "This Week's Betas", body: "Everything from the betas since 1.3.162, for everyone."),
            ReleaseNote(kind: "fixed", title: "Download Button", body: "The file preview's Download sits neatly inside its bar."),
        ]),
        Release(version: "1.3.192", date: "2026-10-29", notes: [
            ReleaseNote(kind: "improved", title: "Silent Everywhere", body: "Silent mode stays on across the app, with quiet colour."),
        ]),
        Release(version: "1.3.191", date: "2026-10-29", notes: [
            ReleaseNote(kind: "new", title: "Preview Files First", body: "Files open in a preview; download only what you keep."),
        ]),
        Release(version: "1.3.190", date: "2026-10-29", notes: [
            ReleaseNote(kind: "new", title: "Silent Mode", body: "Only what's next, in big type on black. Strike items out."),
        ]),
        Release(version: "1.3.189", date: "2026-10-28", notes: [
            ReleaseNote(kind: "new", title: "Simulate an Update", body: "Developer tools can replay an update from any older version.", developer: true),
        ]),
        Release(version: "1.3.188", date: "2026-10-27", notes: [
            ReleaseNote(kind: "improved", title: "Sidebar Like the Web", body: "Courses sit under All Courses, each in its own colour."),
        ]),
        Release(version: "1.3.187", date: "2026-10-27", notes: [
            ReleaseNote(kind: "fixed", title: "Preview Buttons Fixed", body: "Pressing a button on a preview now does what it says."),
        ]),
        Release(version: "1.3.186", date: "2026-10-27", notes: [
            ReleaseNote(kind: "improved", title: "Choose Calendars Here", body: "Calendars shows every calendar; Sync just connects them."),
        ]),
        Release(version: "1.3.185", date: "2026-10-27", notes: [
            ReleaseNote(kind: "fixed", title: "Steady Plan Dragging", body: "Plans glide across days under your finger, no flicker."),
        ]),
        Release(version: "1.3.184", date: "2026-10-27", notes: [
            ReleaseNote(kind: "new", title: "Calendar Accounts", body: "Sync Apple Calendar both ways, right from Sync."),
        ]),
        Release(version: "1.3.183", date: "2026-10-26", notes: [
            ReleaseNote(kind: "fixed", title: "First Alta Question", body: "The first question after Start no longer stays blank."),
        ]),
        Release(version: "1.3.182", date: "2026-10-26", notes: [
            ReleaseNote(kind: "new", title: "To Do Meets Calendar", body: "Your tasks and your week, together in one tab."),
            ReleaseNote(kind: "fixed", title: "Readable Plan Editor", body: "The plan editor reads clearly in every theme colour."),
        ]),
        Release(version: "1.3.181", date: "2026-10-26", notes: [
            ReleaseNote(kind: "fixed", title: "Steady Plan Resizing", body: "Resizing a plan on the week no longer flickers or jumps."),
        ]),
        Release(version: "1.3.180", date: "2026-10-26", notes: [
            ReleaseNote(kind: "fixed", title: "Events End on Time", body: "Classes on the week show from start to end, not as a dot."),
        ]),
        Release(version: "1.3.179", date: "2026-10-26", notes: [
            ReleaseNote(kind: "improved", title: "Photo Options First", body: "Click a card or the sidebar for its options, then Upload."),
        ]),
        Release(version: "1.3.178", date: "2026-10-26", notes: [
            ReleaseNote(kind: "improved", title: "Alta's Own Pop-ups", body: "Alta's pop-ups show just as Alta draws them."),
            ReleaseNote(kind: "fixed", title: "Tool Lists Steadier", body: "A tool's list no longer stops the app as tools load."),
        ]),
        Release(version: "1.3.177", date: "2026-10-26", notes: [
            ReleaseNote(kind: "new", title: "Colour Each Card", body: "Give any card or the sidebar a colour of its own."),
        ]),
        Release(version: "1.3.176", date: "2026-10-26", notes: [
            ReleaseNote(kind: "improved", title: "Events at Their Length", body: "On the week, items are as long as they last, side by side."),
            ReleaseNote(kind: "improved", title: "Smoother Plan Dragging", body: "A plan follows the pointer as you drag it, then settles."),
        ]),
        Release(version: "1.3.175", date: "2026-10-26", notes: [
            ReleaseNote(kind: "fixed", title: "Alta Opens Every Time", body: "Alta's question no longer sits behind its loading cards."),
        ]),
        Release(version: "1.3.174", date: "2026-10-26", notes: [
            ReleaseNote(kind: "new", title: "Click a Card to Upload", body: "In Appearance, click any card or the sidebar for a photo."),
            ReleaseNote(kind: "improved", title: "Controls Round Photos", body: "Zoom, Ink and Done sit around the photo you're placing."),
        ]),
        Release(version: "1.3.173", date: "2026-10-26", notes: [
            ReleaseNote(kind: "new", title: "Simpl Community", body: "Wear themes other students made, from Appearance."),
        ]),
        Release(version: "1.3.172", date: "2026-10-26", notes: [
            ReleaseNote(kind: "new", title: "Edit Your Plans", body: "Click a plan to rename it, repeat it, colour it and more."),
            ReleaseNote(kind: "new", title: "Stretch a Plan", body: "Drag a plan's foot to make it longer or shorter."),
            ReleaseNote(kind: "new", title: "Group Your Tasks", body: "Drop a task or a plan onto a plan to work on them together."),
            ReleaseNote(kind: "improved", title: "Buttons Grow a Name", body: "A calendar button widens to show its name as you point."),
        ]),
        Release(version: "1.3.171", date: "2026-10-26", notes: [
            ReleaseNote(kind: "improved", title: "Agenda's Own Month", body: "In Agenda, the month for picking days sits on the left."),
            ReleaseNote(kind: "improved", title: "Buttons Say Their Name", body: "Rest the pointer on a calendar button to see its name."),
            ReleaseNote(kind: "improved", title: "Find Appointment Icon", body: "Find Appointment has its own icon, unlike Calendars."),
            ReleaseNote(kind: "improved", title: "A Plain Tick", body: "Handed-in work shows a simple tick, not a badge."),
        ]),
        Release(version: "1.3.170", date: "2026-10-26", notes: [
            ReleaseNote(kind: "new", title: "To Do & Calendar", body: "To Do lives beside the month, the week and the agenda."),
            ReleaseNote(kind: "new", title: "Drag Work Onto a Day", body: "Drop a task on a day to plan it at its first free time."),
            ReleaseNote(kind: "improved", title: "Five or Seven Days", body: "Press Week again to pick five days or seven."),
            ReleaseNote(kind: "improved", title: "The Whole Day", body: "Pinch the week to see more or less of the day."),
            ReleaseNote(kind: "improved", title: "Quicker Previews", body: "Click anywhere outside a preview to close it, fast."),
            ReleaseNote(kind: "improved", title: "Browser Switch", body: "Alta’s Browser is now a switch, still called Browser."),
        ]),
        Release(version: "1.3.169", date: "2026-10-25", notes: [
            ReleaseNote(kind: "new", title: "Plan From To Do", body: "To Do sits beside the week: drag work onto a time."),
            ReleaseNote(kind: "new", title: "Your Simpl Calendar", body: "Your work and plans in Apple, Google or Outlook."),
            ReleaseNote(kind: "improved", title: "Sealed and Private", body: "Only your private link can open your Simpl calendar."),
        ]),
        Release(version: "1.3.168", date: "2026-10-25", notes: [
            ReleaseNote(kind: "fixed", title: "Move Your Photo", body: "Drag and pinch a photo on its card to place it again."),
        ]),
        Release(version: "1.3.167", date: "2026-10-25", notes: [
            ReleaseNote(kind: "new", title: "Drag Plans to Move", body: "On the week, drag a plan to another time or day."),
            ReleaseNote(kind: "improved", title: "Week by the Hour", body: "Plans and your events show as long as they last."),
            ReleaseNote(kind: "improved", title: "Calmer Time Picker", body: "Plan times are grouped by day, the day said once."),
        ]),
        Release(version: "1.3.166", date: "2026-10-25", notes: [
            ReleaseNote(kind: "new", title: "Place Your Photo", body: "A photo opens on its card: drag, zoom and set it there."),
            ReleaseNote(kind: "improved", title: "Solid Photo Borders", body: "Words on a photo with Ink off have a solid white edge."),
        ]),
        Release(version: "1.3.165", date: "2026-10-25", notes: [
            ReleaseNote(kind: "new", title: "Calendar Sync", body: "Your work in Apple, Google or Outlook, and theirs in Simpl."),
            ReleaseNote(kind: "new", title: "Pull to Plan", body: "Pull work to the right to plan a free time for it."),
        ]),
        Release(version: "1.3.164", date: "2026-10-25", notes: [
            ReleaseNote(kind: "new", title: "Photos Without Ink", body: "Ink off shows a photo as it is, its words bordered in white."),
        ]),
        Release(version: "1.3.163", date: "2026-10-25", notes: [
            ReleaseNote(kind: "improved", title: "Macmillan, Steadier", body: "Macmillan opens as its own page in the tool window."),
        ]),
        Release(version: "1.3.162", date: "2026-10-23", notes: [
            ReleaseNote(kind: "improved", title: "Quiet Updates", body: "Updates in the background no longer pull Simpl to the front."),
        ]),
        Release(version: "1.3.161", date: "2026-10-23", notes: [
            ReleaseNote(kind: "improved", title: "Quiet Updates", body: "Updates in the background no longer pull Simpl to the front."),
        ]),
        Release(version: "1.3.160", date: "2026-10-23", notes: [
            ReleaseNote(kind: "improved", title: "This Week's Betas", body: "Everything from the betas since 1.3.150, for everyone."),
        ]),
        Release(version: "1.3.159", date: "2026-10-23", notes: [
            ReleaseNote(kind: "improved", title: "Tab in Menu Bar Type", body: "New Window's tab uses the menu bar's own font and size."),
        ]),
        Release(version: "1.3.158", date: "2026-10-23", notes: [
            ReleaseNote(kind: "improved", title: "Wider New Window Tab", body: "In full screen the tab grows into the room it has."),
        ]),
        Release(version: "1.3.157", date: "2026-10-23", notes: [
            ReleaseNote(kind: "improved", title: "New Window Opens Simpl", body: "It opens another Simpl window; the popup stays put."),
            ReleaseNote(kind: "fixed", title: "New Window in View", body: "In full screen the window buttons no longer cover it."),
        ]),
        Release(version: "1.3.156", date: "2026-10-23", notes: [
            ReleaseNote(kind: "improved", title: "Smoother Search", body: "The search glides in and out; its list eases as it grows."),
            ReleaseNote(kind: "fixed", title: "One Click to Search", body: "Clicking the search bar opens the big search, nothing else."),
        ]),
        Release(version: "1.3.155", date: "2026-10-23", notes: [
            ReleaseNote(kind: "new", title: "New Window", body: "With a popup up, New Window makes it a window of its own."),
        ]),
        Release(version: "1.3.154", date: "2026-10-23", notes: [
            ReleaseNote(kind: "fixed", title: "Search Bar Is Back", body: "The toolbar's search bar returns, wide; it opens the search."),
        ]),
        Release(version: "1.3.153", date: "2026-10-23", notes: [
            ReleaseNote(kind: "new", title: "Menu Bar Tab", body: "In full screen, a black tab drops with the menu bar."),
        ]),
        Release(version: "1.3.152", date: "2026-10-23", notes: [
            ReleaseNote(kind: "improved", title: "Search, Like the Web", body: "A big search over the window: kinds, commands, results."),
            ReleaseNote(kind: "improved", title: "Pick the Assignment", body: "/open on a tool lists its assignments to choose from."),
        ]),
        Release(version: "1.3.151", date: "2026-10-22", notes: [
            ReleaseNote(kind: "new", title: "Find Appointment", body: "Office hours and sign-ups: reserve a time from Calendar."),
            ReleaseNote(kind: "new", title: "Give Back a Time", body: "Right-click a reserved time on the calendar to free it."),
        ]),
        Release(version: "1.3.150", date: "2026-10-21", notes: [
            ReleaseNote(kind: "improved", title: "This Week's Betas", body: "Everything from the betas since 1.3.142, for everyone."),
        ]),
        Release(version: "1.3.149", date: "2026-10-21", notes: [
            ReleaseNote(kind: "fixed", title: "Colour Kept on Close", body: "Clicking out of the colour wheel keeps your colour."),
        ]),
        Release(version: "1.3.148", date: "2026-10-21", notes: [
            ReleaseNote(kind: "improved", title: "Smoother Colour Wheel", body: "The wheel follows your drag; the colour is kept as you go."),
            ReleaseNote(kind: "improved", title: "Hex Code in the Wheel", body: "The colour's code sits in the middle, where Done was."),
        ]),
        Release(version: "1.3.147", date: "2026-10-21", notes: [
            ReleaseNote(kind: "new", title: "Pick the List's Days", body: "Choose the days the list shows, beside it."),
            ReleaseNote(kind: "improved", title: "Week by the Hour", body: "The week shows each day over its hours, at any width."),
            ReleaseNote(kind: "improved", title: "A Tidier Month", body: "Shorter weeks; the day sits beside it sooner."),
        ]),
        Release(version: "1.3.146", date: "2026-10-21", notes: [
            ReleaseNote(kind: "fixed", title: "Adding a Second File", body: "Adding files one after another no longer quits."),
            ReleaseNote(kind: "new", title: "Crash Log", body: "Developer mode keeps each crash and what led to it.", developer: true),
        ]),
        Release(version: "1.3.145", date: "2026-10-21", notes: [
            ReleaseNote(kind: "fixed", title: "Several Files at Once", body: "Adding more than one file to Hand In no longer quits."),
            ReleaseNote(kind: "fixed", title: "PDF Previews Scroll", body: "A PDF's preview scrolls through its pages again."),
        ]),
        Release(version: "1.3.144", date: "2026-10-20", notes: [
            ReleaseNote(kind: "improved", title: "Submit as ZIP", body: "Two or more files: Submit as ZIP sits beside Submit."),
        ]),
        Release(version: "1.3.143", date: "2026-10-20", notes: [
            ReleaseNote(kind: "new", title: "Hand In as a .zip", body: "Hand in a folder, or several files, as one .zip."),
        ]),
        Release(version: "1.3.142", date: "2026-10-20", notes: [
            ReleaseNote(kind: "improved", title: "Simpl Sidebar Logo", body: "The sidebar's top shows Simpl's logo, as on the web."),
        ]),
        Release(version: "1.3.141", date: "2026-10-20", notes: [
            ReleaseNote(kind: "fixed", title: "Readable Instructions", body: "Dim text in instructions brightens in dark mode."),
        ]),
        Release(version: "1.3.140", date: "2026-10-20", notes: [
            ReleaseNote(kind: "improved", title: "Tidier Skyline", body: "Four windows across each tower; the rest hide."),
        ]),
        Release(version: "1.3.139", date: "2026-10-20", notes: [
            ReleaseNote(kind: "improved", title: "Macmillan Browser", body: "Browser sits in the popup's top bar, as in Alta."),
        ]),
        Release(version: "1.3.138", date: "2026-10-20", notes: [
            ReleaseNote(kind: "improved", title: "The Real Logo", body: "The icon is now drawn from the official artwork."),
        ]),
        Release(version: "1.3.137", date: "2026-10-20", notes: [
            ReleaseNote(kind: "new", title: "A New Look", body: "Simpl has a new icon: a bold S with a blue dot."),
        ]),
        Release(version: "1.3.136", date: "2026-10-19", notes: [
            ReleaseNote(kind: "new", title: "Instant Search", body: "Results show under the search field as you type."),
        ]),
        Release(version: "1.3.135", date: "2026-10-19", notes: [
            ReleaseNote(kind: "improved", title: "Element Pages", body: "Click an element to open its page at once."),
            ReleaseNote(kind: "improved", title: "Atoms in the Table", body: "Each element's page turns its atom in 3D."),
        ]),
        Release(version: "1.3.134", date: "2026-10-19", notes: [
            ReleaseNote(kind: "fixed", title: "Developer Logs", body: "Logs shows Simpl's own lines again.", developer: true),
        ]),
        Release(version: "1.3.133", date: "2026-10-19", notes: [
            ReleaseNote(kind: "fixed", title: "Alta Graphs Show", body: "A question's Desmos graph shows instead of a blank box."),
        ]),
        Release(version: "1.3.132", date: "2026-10-19", notes: [
            ReleaseNote(kind: "improved", title: "Sun and Moon Switch", body: "Alta's Light/Dark switch carries its sun and moon."),
        ]),
        Release(version: "1.3.131", date: "2026-10-19", notes: [
            ReleaseNote(kind: "improved", title: "Alta Controls on Top", body: "Light/Dark is a switch, beside Browser in the top bar."),
        ]),
        Release(version: "1.3.130", date: "2026-10-19", notes: [
            ReleaseNote(kind: "fixed", title: "Periodic Table Hover", body: "Hovering an element shows that element."),
            ReleaseNote(kind: "fixed", title: "Hand In Preview", body: "A file's preview opens large and scrolls."),
        ]),
        Release(version: "1.3.129", date: "2026-10-19", notes: [
            ReleaseNote(kind: "improved", title: "Cleaner Quiz Tiles", body: "Question numbers drop their tick and flag marks."),
        ]),
        Release(version: "1.3.128", date: "2026-10-19", notes: [
            ReleaseNote(kind: "improved", title: "Pick Your Courses", body: "Setup starts with no courses ticked."),
        ]),
        Release(version: "1.3.127", date: "2026-10-19", notes: [
            ReleaseNote(kind: "improved", title: "Mini Focus Timer", body: "The timer's pin opens a slide-to-set mini timer."),
        ]),
        Release(version: "1.3.126", date: "2026-10-19", notes: [
            ReleaseNote(kind: "fixed", title: "Final Score", body: "A finished Macmillan assignment shows its score."),
        ]),
        Release(version: "1.3.125", date: "2026-10-19", notes: [
            ReleaseNote(kind: "fixed", title: "Math Keyboard", body: "Macmillan's math keyboard sits under the answer."),
        ]),
        Release(version: "1.3.124", date: "2026-10-19", notes: [
            ReleaseNote(kind: "improved", title: "Solved!", body: "A new card when you solve a Macmillan question."),
        ]),
        Release(version: "1.3.123", date: "2026-10-19", notes: [
            ReleaseNote(kind: "improved", title: "Macmillan Pop-ups", body: "Pop-ups like You solved it are native cards."),
        ]),
        Release(version: "1.3.122", date: "2026-10-19", notes: [
            ReleaseNote(kind: "improved", title: "Picture Windows", body: "Macmillan pictures open in their own window."),
        ]),
        Release(version: "1.3.121", date: "2026-10-19", notes: [
            ReleaseNote(kind: "fixed", title: "Macmillan Previews", body: "Pictures are small previews that always fit."),
        ]),
        Release(version: "1.3.120", date: "2026-10-19", notes: [
            ReleaseNote(kind: "improved", title: "Macmillan Pictures", body: "Tap a picture to enlarge it; units sit by their box."),
        ]),
        Release(version: "1.3.119", date: "2026-10-19", notes: [
            ReleaseNote(kind: "improved", title: "Macmillan on Glass", body: "Real glass panel, diagrams at right, widgets readable."),
        ]),
        Release(version: "1.3.118", date: "2026-10-19", notes: [
            ReleaseNote(kind: "improved", title: "Your Work First", body: "An assignment shows your work and comments up top."),
        ]),
        Release(version: "1.3.117", date: "2026-10-18", notes: [
            ReleaseNote(kind: "fixed", title: "Macmillan Polished", body: "One glass panel, Alta-style Correct, readable fields."),
        ]),
        Release(version: "1.3.116", date: "2026-10-18", notes: [
            ReleaseNote(kind: "fixed", title: "Macmillan on Glass", body: "Full width, the diagram back, and dark mode."),
        ]),
        Release(version: "1.3.115", date: "2026-10-18", notes: [
            ReleaseNote(kind: "fixed", title: "Macmillan Fixed", body: "Its list, score and settings fill in; the page fits."),
        ]),
        Release(version: "1.3.114", date: "2026-10-18", notes: [
            ReleaseNote(kind: "new", title: "Macmillan Redesigned", body: "Questions, score and Submit in Simpl's own layout."),
        ]),
        Release(version: "1.3.113", date: "2026-10-18", notes: [
            ReleaseNote(kind: "new", title: "Appearance Mode", body: "⋯ ▸ Appearance: style Simpl right on the window."),
            ReleaseNote(kind: "new", title: "Photos in Place", body: "Add a photo to the sidebar or any card from its button."),
            ReleaseNote(kind: "new", title: "Course Colours", body: "Pick each course's colour from the Appearance bar."),
        ]),
        Release(version: "1.3.112", date: "2026-10-18", notes: [
            ReleaseNote(kind: "new", title: "GeoGebra Calculator", body: "The Calculator is GeoGebra: graphs, CAS, 3D and more."),
            ReleaseNote(kind: "improved", title: "Scientific in the Pin", body: "The pinned Calculator is GeoGebra's scientific one."),
        ]),
        Release(version: "1.3.111", date: "2026-10-18", notes: [
            ReleaseNote(kind: "new", title: "Step-by-Step Solver", body: "Equations, factoring, calculus and more, with every step."),
            ReleaseNote(kind: "new", title: "Graphs and Keypad", body: "Graph any answer; build problems on the maths keypad."),
        ]),
        Release(version: "1.3.110", date: "2026-10-18", notes: [
            ReleaseNote(kind: "new", title: "Element at a Glance", body: "Press an element for a small window with its key facts."),
            ReleaseNote(kind: "improved", title: "Easier-to-Read Colours", body: "The table's coloured words and squares read clearly."),
            ReleaseNote(kind: "improved", title: "Precise Atomic Masses", body: "Every atomic mass as precisely as it is known."),
        ]),
        Release(version: "1.3.109", date: "2026-10-18", notes: [
            ReleaseNote(kind: "new", title: "Developer Tools", body: "Logs, system use and stats, for those who know the way in.", developer: true),
            ReleaseNote(kind: "improved", title: "Critical Fixes Sooner", body: "Simpl looks for a critical update every minute."),
        ]),
        Release(version: "1.3.108", date: "2026-10-17", notes: [
            ReleaseNote(kind: "improved", title: "No Doubled Buttons", body: "A course's home shows only what its sidebar doesn't."),
        ]),
        Release(version: "1.3.107", date: "2026-10-17", notes: [
            ReleaseNote(kind: "improved", title: "Front Page First", body: "A course leads with its front page, its news just above."),
            ReleaseNote(kind: "improved", title: "Every Link a Button", body: "A course's tools and links are buttons on its home."),
            ReleaseNote(kind: "improved", title: "Course Up Top", body: "A course chosen moves to the top of the sidebar."),
        ]),
        Release(version: "1.3.106", date: "2026-10-17", notes: [
            ReleaseNote(kind: "improved", title: "Alta Even Faster", body: "Knewton Alta opens faster again, and uses less battery."),
        ]),
        Release(version: "1.3.105", date: "2026-10-17", notes: [
            ReleaseNote(kind: "fixed", title: "Feedback Loads", body: "A stalled feedback viewer reopens, or offers the file."),
        ]),
        Release(version: "1.3.104", date: "2026-10-16", notes: [
            ReleaseNote(kind: "fixed", title: "Tools Open at Once", body: "Open Tool loads the tool, not Canvas's Load button."),
        ]),
        Release(version: "1.3.103", date: "2026-10-16", notes: [
            ReleaseNote(kind: "fixed", title: "Files Open Again", body: "Files linked in instructions open in Quick Look again."),
            ReleaseNote(kind: "fixed", title: "Alta Maths Drawn Whole", body: "Brackets and roots show right away, no Light or Dark needed."),
        ]),
        Release(version: "1.3.102", date: "2026-10-16", notes: [
            ReleaseNote(kind: "fixed", title: "Back to Dashboard", body: "Pressing a sidebar item again takes you back to it."),
            ReleaseNote(kind: "improved", title: "Critical Updates", body: "Simpl checks for critical updates every 5 minutes."),
        ]),
        Release(version: "1.3.101", date: "2026-10-16", notes: [
            ReleaseNote(kind: "improved", title: "Faster Alta", body: "Knewton Alta assignments open noticeably faster."),
        ]),
        Release(version: "1.3.100", date: "2026-10-16", notes: [
            ReleaseNote(kind: "fixed", title: "Alta Verdict", body: "Correct shows only once Alta says so."),
        ]),
        Release(version: "1.3.99", date: "2026-10-15", notes: [
            ReleaseNote(kind: "new", title: "Alta Verdict", body: "Correct or Incorrect shows beside Continue."),
        ]),
        Release(version: "1.3.98", date: "2026-10-15", notes: [
            ReleaseNote(kind: "improved", title: "Larger Alta Graphs", body: "A question's graph is drawn twice as large."),
        ]),
        Release(version: "1.3.97", date: "2026-10-15", notes: [
            ReleaseNote(kind: "fixed", title: "Module Files Open", body: "A module's file opens in Quick Look, as in Files."),
            ReleaseNote(kind: "improved", title: "Rubric Ring", body: "One band of colour; each level sits at its points."),
            ReleaseNote(kind: "improved", title: "Popup Pins", body: "On a popup the pinned tools share one small bar."),
        ]),
        Release(version: "1.3.96", date: "2026-10-15", notes: [
            ReleaseNote(kind: "fixed", title: "Study Planner", body: "A piece due sooner now goes first on a shared deadline day."),
        ]),
        Release(version: "1.3.95", date: "2026-10-15", notes: [
            ReleaseNote(kind: "new", title: "Verb Conjugations", body: "Conjugate verbs in five languages, every main tense."),
        ]),
        Release(version: "1.3.94", date: "2026-10-15", notes: [
            ReleaseNote(kind: "new", title: "Solutions & pH", body: "Molarity, dilution, pH and titration curves."),
        ]),
        Release(version: "1.3.93", date: "2026-10-15", notes: [
            ReleaseNote(kind: "new", title: "Molar Mass & Yields", body: "Molar mass, moles, limiting reagent and percent yield."),
            ReleaseNote(kind: "new", title: "Gas Laws", body: "PV = nRT and the combined law, with a piston drawn."),
        ]),
        Release(version: "1.3.92", date: "2026-10-15", notes: [
            ReleaseNote(kind: "new", title: "Compress Files", body: "Shrink pictures and PDFs to fit an upload box."),
            ReleaseNote(kind: "new", title: "Study Planner", body: "Study blocks planned from your due dates."),
        ]),
        Release(version: "1.3.91", date: "2026-10-15", notes: [
            ReleaseNote(kind: "new", title: "Word Counter", body: "Words, characters and reading time for an essay."),
            ReleaseNote(kind: "new", title: "Statistics", body: "Mean, SD, regression, the normal and t, t-tests."),
            ReleaseNote(kind: "new", title: "Matrix Calculator", body: "Determinant, inverse, solve, RREF and eigenvalues."),
        ]),
        Release(version: "1.3.90", date: "2026-10-15", notes: [
            ReleaseNote(kind: "new", title: "Motion & Projectiles", body: "1D motion from any three values, and a projectile's path."),
            ReleaseNote(kind: "new", title: "Vectors", body: "Add, dot, cross and draw up to six vectors."),
            ReleaseNote(kind: "new", title: "Circuit Builder", body: "Build a DC circuit and read every part's V, I and P."),
        ]),
        Release(version: "1.3.89", date: "2026-10-15", notes: [
            ReleaseNote(kind: "new", title: "Equation Balancer", body: "Balance any chemical equation, with an atom count."),
        ]),
        Release(version: "1.3.88", date: "2026-10-15", notes: [
            ReleaseNote(kind: "improved", title: "Element Pages Too", body: "An element's page keeps Search and Tour up top as well."),
        ]),
        Release(version: "1.3.87", date: "2026-10-15", notes: [
            ReleaseNote(kind: "improved", title: "Tidier Periodic Table", body: "Search and Tour sit up beside Unpin, in the header."),
        ]),
        Release(version: "1.3.86", date: "2026-10-15", notes: [
            ReleaseNote(kind: "improved", title: "Always Up to Date", body: "Updates now always install automatically."),
            ReleaseNote(kind: "improved", title: "Earlier Versions Stay", body: "A version you put back stays until a newer one is out."),
        ]),
        Release(version: "1.3.85", date: "2026-10-15", notes: [
            ReleaseNote(kind: "fixed", title: "Unread Stays Unread", body: "Messages that arrive while you are away stay unread."),
            ReleaseNote(kind: "improved", title: "Live Behind History", body: "Screens keep updating while History or Help is open."),
            ReleaseNote(kind: "improved", title: "Quieter Live Updates", body: "No checks while your Mac is locked or asleep."),
        ]),
        Release(version: "1.3.84", date: "2026-10-15", notes: [
            ReleaseNote(kind: "new", title: "Dark Mode for Alta", body: "Pick Light or Dark for Knewton Alta, above Objectives."),
            ReleaseNote(kind: "new", title: "Alta in the Browser", body: "Show Browser puts Knewton Alta's own page on the right."),
            ReleaseNote(kind: "fixed", title: "Alta Pop-ups in Full", body: "Knewton Alta's pop-ups show all their words and maths."),
        ]),
        Release(version: "1.3.83", date: "2026-10-15", notes: [
            ReleaseNote(kind: "improved", title: "Open Pins Full Screen", body: "A pin's panel button now opens its tool full screen."),
            ReleaseNote(kind: "improved", title: "Pins Keep Your Work", body: "Your graph, numbers or search carry over to the full tool."),
        ]),
        Release(version: "1.3.82", date: "2026-10-15", notes: [
            ReleaseNote(kind: "fixed", title: "Popups in the Middle", body: "What's New and other popups open in the window's middle."),
            ReleaseNote(kind: "fixed", title: "Steadier Tool Lists", body: "A tool's list of assignments no longer makes Simpl quit."),
        ]),
        Release(version: "1.3.81", date: "2026-10-15", notes: [
            ReleaseNote(kind: "improved", title: "Cleaner Counter Cards", body: "No coloured border; just each card's own colour."),
        ]),
        Release(version: "1.3.80", date: "2026-10-15", notes: [
            ReleaseNote(kind: "improved", title: "Dashboard Cards Back", body: "Cards grow into their lists again, each in its colour."),
            ReleaseNote(kind: "improved", title: "Wider Tool Popups", body: "Tools span the whole window; drag an edge to resize."),
            ReleaseNote(kind: "new", title: "Chemistry Tools", body: "Periodic Table, Lewis, Molecule Builder, Atoms & Orbitals."),
            ReleaseNote(kind: "new", title: "Live Updates", body: "Open screens check for new work every minute."),
            ReleaseNote(kind: "new", title: "More from Canvas", body: "History, Help and your school's own tools in the sidebar."),
            ReleaseNote(kind: "improved", title: "Models Fill the View", body: "3D models are framed to fill their view, labels nearby."),
        ]),
        Release(version: "1.3.79", date: "2026-10-14", notes: [
            ReleaseNote(kind: "improved", title: "Tools in popups", body: "Tools open over your work and never block the app."),
            ReleaseNote(kind: "improved", title: "Biology tools, fixed", body: "Controls in sight, models full size, colours right away."),
            ReleaseNote(kind: "improved", title: "Counters as before", body: "Square, coloured counters and the old panels are back."),
            ReleaseNote(kind: "improved", title: "Every pin that fits", body: "The toolbar shows all your pinned tools that have room."),
            ReleaseNote(kind: "fixed", title: "Panels you can move", body: "Pulled-out panels drag again; tool pages open light."),
            ReleaseNote(kind: "fixed", title: "Tools by provider", body: "External tools grouped by their site, like Macmillan."),
        ]),
        Release(version: "1.3.78", date: "2026-10-14", notes: [
            ReleaseNote(kind: "new", title: "A biology toolkit", body: "Ten new tools, from a 3D cell to genetic crosses."),
            ReleaseNote(kind: "new", title: "Send from Phone", body: "Scan a code to hand in photos; nothing leaves your Wi-Fi."),
            ReleaseNote(kind: "new", title: "Attach files to mail", body: "Add a file to a new message or a reply in the Inbox."),
            ReleaseNote(kind: "improved", title: "Clearer screens", body: "Grades, dates and courses read one way everywhere."),
            ReleaseNote(kind: "improved", title: "Counters in one row", body: "The Dashboard's six counters sit in one row on wide windows."),
            ReleaseNote(kind: "improved", title: "Smoother pages", body: "Pages open faster and the Dashboard stays ready."),
        ]),
        Release(version: "1.3.77", date: "2026-10-13", notes: [
            ReleaseNote(kind: "new", title: "Every place it's used", body: "Press a tool like Knewton Alta to choose which one to open."),
            ReleaseNote(kind: "improved", title: "External Tools, tidied", body: "No gaps between cards, and long course names fit."),
        ]),
        Release(version: "1.3.76", date: "2026-10-12", notes: [
            ReleaseNote(kind: "new", title: "Your data, encrypted", body: "Cards and pages are encrypted; the key is in your Keychain."),
            ReleaseNote(kind: "new", title: "Electron cloud model", body: "A Cloud view: dots show where electrons are likely to be."),
            ReleaseNote(kind: "new", title: "One subshell at a time", body: "Pick a subshell such as 3d; the rest of the atom goes grey."),
            ReleaseNote(kind: "improved", title: "Smoother moments", body: "Errors, signing in and finishing a set or the tour glide."),
            ReleaseNote(kind: "fixed", title: "Files in replies", body: "A reply's attached files show under it, even with no words."),
        ]),
        Release(version: "1.3.75", date: "2026-10-12", notes: [
            ReleaseNote(kind: "improved", title: "Molecules face you", body: "Chains and rings in the 3D builder lie across the view."),
        ]),
        Release(version: "1.3.74", date: "2026-10-12", notes: [
            ReleaseNote(kind: "fixed", title: "True molecule shapes", body: "CO₂ is straight and water bends to 104.5° in the 3D builder."),
            ReleaseNote(kind: "fixed", title: "Polarity put right", body: "CO₂, BF₃, SF₆, XeF₄ and nitrate now show as nonpolar."),
        ]),
        Release(version: "1.3.73", date: "2026-10-12", notes: [
            ReleaseNote(kind: "new", title: "Tools over popups", body: "Your pinned tools sit on a quiz or Alta popup's own bar."),
            ReleaseNote(kind: "new", title: "Pull a tool out", body: "Drag a pin's panel by its grip: it floats where you put it."),
            ReleaseNote(kind: "improved", title: "Files to Downloads", body: "A file you open or download lands in your Downloads folder."),
        ]),
        Release(version: "1.3.72", date: "2026-10-11", notes: [
            ReleaseNote(kind: "improved", title: "Updates you can trust", body: "Critical fixes now reach every Mac as soon as they're out."),
        ]),
        Release(version: "1.3.71", date: "2026-10-11", notes: [
            ReleaseNote(kind: "improved", title: "For everyone now", body: "Everything from the 1.3.66–1.3.70 betas, now for everyone."),
        ]),
        Release(version: "1.3.70", date: "2026-10-11", notes: [
            ReleaseNote(kind: "improved", title: "Graphs, small to start", body: "Click a graph to open it large in a window you can move."),
            ReleaseNote(kind: "improved", title: "Dark graphs", body: "Graphs are dark in dark mode; the sun button lightens them."),
            ReleaseNote(kind: "fixed", title: "No more Alta flashes", body: "Alta's loading screens stay hidden behind the skeleton."),
            ReleaseNote(kind: "improved", title: "Softer button haze", body: "The glow behind the quiz buttons no longer has edges."),
        ]),
        Release(version: "1.3.69", date: "2026-10-11", notes: [
            ReleaseNote(kind: "new", title: "More than one window", body: "File ▸ New Window, or right-click a sidebar item."),
            ReleaseNote(kind: "new", title: "Grade breakdown bar", body: "Weighted courses show each group's share of your grade."),
        ]),
        Release(version: "1.3.68", date: "2026-10-11", notes: [
            ReleaseNote(kind: "fixed", title: "Readable Alta graphs", body: "In dark mode, graphs sit on a white card of their own."),
            ReleaseNote(kind: "improved", title: "Loading, not flashing", body: "A skeleton shows until Alta's question is fully drawn."),
        ]),
        Release(version: "1.3.67", date: "2026-10-11", notes: [
            ReleaseNote(kind: "new", title: "External Tools", body: "Every tool your courses use, in one list in the sidebar."),
        ]),
        Release(version: "1.3.66", date: "2026-10-11", notes: [
            ReleaseNote(kind: "new", title: "Macmillan Learning", body: "Macmillan assignments open in their own popup."),
        ]),
        Release(version: "1.3.65", date: "2026-10-11", notes: [
            ReleaseNote(kind: "improved", title: "A faster table", body: "The table, its builders and its pages do far less work."),
        ]),
        Release(version: "1.3.64", date: "2026-10-11", notes: [
            ReleaseNote(kind: "new", title: "Search results", body: "The table's search lists what it finds; click to open."),
            ReleaseNote(kind: "improved", title: "A calmer tour", body: "Each step is ticked off, with a pause before the next."),
        ]),
        Release(version: "1.3.63", date: "2026-10-11", notes: [
            ReleaseNote(kind: "fixed", title: "Minus buttons work", body: "The Lewis builder's − buttons take every press."),
        ]),
        Release(version: "1.3.62", date: "2026-10-11", notes: [
            ReleaseNote(kind: "new", title: "Interactive tour", body: "Each step asks for one thing and moves on once done."),
            ReleaseNote(kind: "improved", title: "Search in the header", body: "Pages and a glass search button sit at the top."),
            ReleaseNote(kind: "improved", title: "Tidier dashboard cards", body: "Narrower when open; a click anywhere closes them."),
            ReleaseNote(kind: "fixed", title: "Graphs drawn properly", body: "Alta's graphs keep their own colours in dark mode."),
            ReleaseNote(kind: "fixed", title: "Smoother Alta loading", body: "Alta stays out of sight between questions until ready."),
        ]),
        Release(version: "1.3.61", date: "2026-10-11", notes: [
            ReleaseNote(kind: "improved", title: "A real guided tour", body: "The tour lights each control it explains, step by step."),
        ]),
        Release(version: "1.3.60", date: "2026-10-11", notes: [
            ReleaseNote(kind: "fixed", title: "No more flashing", body: "Alta's page stays hidden until its question is ready."),
            ReleaseNote(kind: "improved", title: "Narrower questions", body: "Alta's question and answer sit in a centred column."),
            ReleaseNote(kind: "fixed", title: "Every objective named", body: "The rail lists every objective from the start screen."),
        ]),
        Release(version: "1.3.59", date: "2026-10-11", notes: [
            ReleaseNote(kind: "new", title: "Alta start screen", body: "Objectives and a clear Start, on Liquid Glass."),
            ReleaseNote(kind: "new", title: "A quick tour", body: "A short tour of the table and its builders."),
            ReleaseNote(kind: "improved", title: "Spin control", body: "Turn on or off at the viewer's corner; pauses while held."),
            ReleaseNote(kind: "fixed", title: "Cleaner 3D models", body: "A clean selection ring; labels hide behind nearer atoms."),
            ReleaseNote(kind: "fixed", title: "Even Alta panels", body: "Alta's question and answer panels share one width."),
        ]),
        Release(version: "1.3.58", date: "2026-10-11", notes: [
            ReleaseNote(kind: "fixed", title: "Tidy builder controls", body: "The builders' left column fits its space, nothing cut off."),
            ReleaseNote(kind: "improved", title: "3D models turn", body: "A 3D molecule turns slowly from the start."),
            ReleaseNote(kind: "improved", title: "Atoms in two columns", body: "The atoms round the centre in a compact grid."),
        ]),
        Release(version: "1.3.57", date: "2026-10-11", notes: [
            ReleaseNote(kind: "fixed", title: "Even element facts", body: "Every fact box one size; the atom's card its own height."),
            ReleaseNote(kind: "fixed", title: "Orbitals in view", body: "Orbitals fit the view and open on the subshell filling."),
            ReleaseNote(kind: "improved", title: "Lewis drawings sized", body: "Small molecules drawn larger, shaped as on paper."),
        ]),
        Release(version: "1.3.56", date: "2026-10-11", notes: [
            ReleaseNote(kind: "fixed", title: "Tidier element pages", body: "The atom and its electrons side by side, facts below."),
        ]),
        Release(version: "1.3.55", date: "2026-10-11", notes: [
            ReleaseNote(kind: "improved", title: "Presets in a menu", body: "Lewis and 3D presets sit in one tidy grouped menu."),
            ReleaseNote(kind: "improved", title: "Easier atom picking", body: "Pick the central atom from a menu, group by group."),
            ReleaseNote(kind: "fixed", title: "Readable ion charges", body: "An ion's charge, like Na⁺'s, is drawn full size."),
        ]),
        Release(version: "1.3.54", date: "2026-10-11", notes: [
            ReleaseNote(kind: "new", title: "Draw any molecule", body: "Chains, rings and pairs: draw it, the bonds sort out."),
            ReleaseNote(kind: "new", title: "Resonance and radicals", body: "Every resonance structure, odd electrons, ions."),
            ReleaseNote(kind: "improved", title: "Glass table controls", body: "Kinds and colour views as glass; trends always on."),
            ReleaseNote(kind: "fixed", title: "Cleaner Alta pop-ups", body: "An Alta pop-up's picture leaves out its buttons."),
        ]),
        Release(version: "1.3.53", date: "2026-10-11", notes: [
            ReleaseNote(kind: "improved", title: "Question and answer", body: "Alta's question and answer on glass panels of their own."),
            ReleaseNote(kind: "improved", title: "Every Alta button", body: "Alta's buttons, whatever they say, as the app's own."),
        ]),
        Release(version: "1.3.52", date: "2026-10-11", notes: [
            ReleaseNote(kind: "new", title: "Colour the table by…", body: "Electronegativity, radius and more, with trends."),
            ReleaseNote(kind: "new", title: "Element pages", body: "Press an element: its 3D atom, orbitals and facts."),
            ReleaseNote(kind: "new", title: "Lewis structures", body: "Pick atoms; see bonds, lone pairs and its shape."),
            ReleaseNote(kind: "new", title: "3D molecule builder", body: "Build a molecule and turn it; VSEPR shapes it."),
        ]),
        Release(version: "1.3.51", date: "2026-10-11", notes: [
            ReleaseNote(kind: "improved", title: "Alta pop-ups, on the Mac", body: "Alta's pop-ups open as Mac sheets, drawn whole."),
        ]),
        Release(version: "1.3.50", date: "2026-10-11", notes: [
            ReleaseNote(kind: "improved", title: "Dark glass for Alta", body: "In dark mode, Alta's question is light on dark glass."),
        ]),
        Release(version: "1.3.49", date: "2026-10-11", notes: [
            ReleaseNote(kind: "new", title: "Questions on glass", body: "Alta's own question, laid on Liquid Glass."),
        ]),
        Release(version: "1.3.48", date: "2026-10-11", notes: [
            ReleaseNote(kind: "fixed", title: "Lessons stay focused", body: "More Instruction's lesson shows without Alta's header."),
        ]),
        Release(version: "1.3.47", date: "2026-10-11", notes: [
            ReleaseNote(kind: "new", title: "Just the question", body: "Alta shows only its question, else its page as is."),
            ReleaseNote(kind: "new", title: "Error Logs", body: "When Alta's page isn't recognised, see why."),
        ]),
        Release(version: "1.3.46", date: "2026-10-11", notes: [
            ReleaseNote(kind: "new", title: "Save Page Code", body: "Save all of Alta's page code to a text file."),
        ]),
        Release(version: "1.3.45", date: "2026-10-11", notes: [
            ReleaseNote(kind: "improved", title: "Alta, as Alta draws it", body: "Alta's page as it is, with objectives and mastery."),
        ]),
        Release(version: "1.3.44", date: "2026-10-11", notes: [
            ReleaseNote(kind: "fixed", title: "Try Again stays put", body: "A wrong answer offers Try Again, not Alta's page."),
        ]),
        Release(version: "1.3.43", date: "2026-10-11", notes: [
            ReleaseNote(kind: "new", title: "Questions on glass", body: "Alta's questions sit on Liquid Glass."),
        ]),
        Release(version: "1.3.42", date: "2026-10-11", notes: [
            ReleaseNote(kind: "fixed", title: "Alta's top stays away", body: "Alta's title and objective card stay hidden."),
        ]),
        Release(version: "1.3.41", date: "2026-10-11", notes: [
            ReleaseNote(kind: "fixed", title: "Alta's top stays away", body: "Alta's title and objective card stay hidden."),
        ]),
        Release(version: "1.3.40", date: "2026-10-11", notes: [
            ReleaseNote(kind: "fixed", title: "No gap above questions", body: "Alta's question sits at the top, no empty band."),
        ]),
        Release(version: "1.3.39", date: "2026-10-11", notes: [
            ReleaseNote(kind: "fixed", title: "Right on a retry", body: "A right second attempt shows as right."),
        ]),
        Release(version: "1.3.38", date: "2026-10-11", notes: [
            ReleaseNote(kind: "fixed", title: "Alta's question, in full", body: "Alta's question card shows whole, every time."),
        ]),
        Release(version: "1.3.37", date: "2026-10-10", notes: [
            ReleaseNote(kind: "improved", title: "Lesson, then question", body: "A lesson shows with its question right under it."),
            ReleaseNote(kind: "improved", title: "Alta's notices", body: "Alta's notices show briefly, then go away."),
        ]),
        Release(version: "1.3.36", date: "2026-10-10", notes: [
            ReleaseNote(kind: "fixed", title: "Videos in Alta lessons", body: "Lesson videos show as Alta draws them."),
            ReleaseNote(kind: "fixed", title: "No Check on lessons", body: "A lesson's bar offers Continue, never Check."),
        ]),
        Release(version: "1.3.35", date: "2026-10-10", notes: [
            ReleaseNote(kind: "fixed", title: "View Instruction stays", body: "Alta's lesson stays on screen until you go back."),
        ]),
        Release(version: "1.3.34", date: "2026-10-10", notes: [
            ReleaseNote(kind: "fixed", title: "Question after a lesson", body: "After a lesson, the question shows in full."),
        ]),
        Release(version: "1.3.33", date: "2026-10-10", notes: [
            ReleaseNote(kind: "fixed", title: "View Instruction", body: "View Instruction shows the lesson, and stays."),
        ]),
        Release(version: "1.3.32", date: "2026-10-10", notes: [
            ReleaseNote(kind: "new", title: "Every quiz attempt", body: "A quiz lists each attempt with its score."),
            ReleaseNote(kind: "fixed", title: "Quiz grades on cards", body: "A graded quiz's card shows its score everywhere."),
        ]),
        Release(version: "1.3.31", date: "2026-10-10", notes: [
            ReleaseNote(kind: "improved", title: "Lesson, then question", body: "After a lesson, its question shows on its own."),
            ReleaseNote(kind: "new", title: "View Instruction", body: "See the lesson again from the bar, then go back."),
        ]),
        Release(version: "1.3.30", date: "2026-10-10", notes: [
            ReleaseNote(kind: "fixed", title: "Alta lesson maths", body: "Lesson maths loads quickly and sets out right."),
            ReleaseNote(kind: "fixed", title: "Continue on lessons", body: "Lessons show Continue, ready once you've read it."),
        ]),
        Release(version: "1.3.29", date: "2026-10-10", notes: [
            ReleaseNote(kind: "fixed", title: "Maths in Alta lessons", body: "Alta lessons' maths shows as it should."),
            ReleaseNote(kind: "fixed", title: "Continue in lessons", body: "Lessons offer Continue, not a greyed-out Check."),
        ]),
        Release(version: "1.3.28", date: "2026-10-10", notes: [
            ReleaseNote(kind: "new", title: "Alta lessons in place", body: "More Instruction's lessons show in the popup."),
            ReleaseNote(kind: "fixed", title: "Steadier card previews", body: "Card previews no longer jump as they update."),
        ]),
        Release(version: "1.3.26", date: "2026-10-10", notes: [
            ReleaseNote(kind: "fixed", title: "Alta's pop-ups", body: "Alta's Having trouble? pop-up shows clearly."),
        ]),
        Release(version: "1.3.25", date: "2026-10-10", notes: [
            ReleaseNote(kind: "fixed", title: "Alta scrolls freely", body: "Alta's question no longer jumps back to the top."),
            ReleaseNote(kind: "fixed", title: "Alta's maths keypad", body: "Alta's keypad looks as Alta draws it, in dark mode."),
            ReleaseNote(kind: "improved", title: "More Instruction", body: "More Instruction sits beside Check, bottom right."),
        ]),
        Release(version: "1.3.23", date: "2026-10-10", notes: [
            ReleaseNote(kind: "new", title: "Alta's own answer box", body: "Answer in Alta's own box, in Simpl's colours."),
            ReleaseNote(kind: "fixed", title: "Alta objective names", body: "Objective names and estimates match Alta's."),
        ]),
        Release(version: "1.3.22", date: "2026-10-10", notes: [
            ReleaseNote(kind: "fixed", title: "Alta questions in full", body: "Alta's own questions show their words and Check."),
            ReleaseNote(kind: "fixed", title: "More drawn questions", body: "More maths questions are drawn by the popup."),
        ]),
        Release(version: "1.3.21", date: "2026-10-10", notes: [
            ReleaseNote(kind: "new", title: "Every Alta question", body: "Any question type now shows in the popup, on its own."),
            ReleaseNote(kind: "fixed", title: "Mastery moves", body: "Mastery and objectives update as you answer."),
            ReleaseNote(kind: "new", title: "Full-page screenshot", body: "Save Alta's whole page as one picture to send."),
        ]),
        Release(version: "1.3.20", date: "2026-10-10", notes: [
            ReleaseNote(kind: "new", title: "Maths answers in Alta", body: "Type maths answers in the popup, like -14/9."),
            ReleaseNote(kind: "fixed", title: "No Alta pop-ups", body: "Alta's welcome pop-ups are dismissed for you."),
        ]),
        Release(version: "1.3.19", date: "2026-10-10", notes: [
            ReleaseNote(kind: "fixed", title: "Alta start screen", body: "Alta's objectives and Start show in the popup again."),
        ]),
        Release(version: "1.3.18", date: "2026-10-10", notes: [
            ReleaseNote(kind: "improved", title: "Alta start screen", body: "Alta opens on its objectives, with a Start button."),
        ]),
        Release(version: "1.3.17", date: "2026-10-10", notes: [
            ReleaseNote(kind: "new", title: "Alta as a quiz", body: "Open Tool on Alta opens a quiz with objectives and mastery."),
            ReleaseNote(kind: "new", title: "Beta updates", body: "Settings ▸ Updates can now get beta versions early."),
        ]),
        Release(version: "1.3.16", date: "2026-10-10", notes: [
            ReleaseNote(kind: "improved", title: "Counters open in place", body: "A counter's list opens over its own card, not a corner."),
        ]),
        Release(version: "1.3.15", date: "2026-10-10", notes: [
            ReleaseNote(kind: "fixed", title: "Tidier action buttons", body: "Side-by-side buttons line up and never cut off words."),
            ReleaseNote(kind: "improved", title: "Simpler web windows", body: "The Cookies button is gone from web windows."),
        ]),
        Release(version: "1.3.14", date: "2026-10-10", notes: [
            ReleaseNote(kind: "improved", title: "Links open in Simpl", body: "Other sites open in a Simpl window, not your browser."),
            ReleaseNote(kind: "fixed", title: "Course files open", body: "A file Brightspace won't download opens in its viewer."),
        ]),
        Release(version: "1.3.13", date: "2026-10-10", notes: [
            ReleaseNote(kind: "new", title: "Move to Applications", body: "Opened from Downloads, Simpl offers to move itself."),
        ]),
        Release(version: "1.3.12", date: "2026-10-10", notes: [
            ReleaseNote(kind: "fixed", title: "Finished quizzes", body: "A Brightspace quiz you finished shows as done."),
            ReleaseNote(kind: "fixed", title: "Brightspace To Do", body: "To Do lists your Brightspace work again."),
            ReleaseNote(kind: "fixed", title: "Course files open", body: "A file Brightspace won't download opens in its viewer."),
        ]),
        Release(version: "1.3.11", date: "2026-10-09", notes: [
            ReleaseNote(kind: "fixed", title: "A tidier file viewer", body: "The viewer's empty toolbar row folds away."),
            ReleaseNote(kind: "fixed", title: "Box plot labels", body: "The class plot's labels are clear on any card."),
        ]),
        Release(version: "1.3.10", date: "2026-10-09", notes: [
            ReleaseNote(kind: "new", title: "How the class did", body: "A box plot of the class's scores, with yours on it."),
            ReleaseNote(kind: "improved", title: "Your work, then again", body: "See Feedback or View Submission beside Hand In Again."),
            ReleaseNote(kind: "improved", title: "A Mac-like viewer", body: "Canvas's file viewer wears the Mac's look in Feedback."),
        ]),
        Release(version: "1.3.9", date: "2026-10-09", notes: [
            ReleaseNote(kind: "fixed", title: "Complete grades", body: "A complete grade shows a tick in its ring, not a word."),
            ReleaseNote(kind: "fixed", title: "Quiz drop-downs", body: "An unanswered drop-down says Select, never an answer."),
            ReleaseNote(kind: "improved", title: "Results as tiles", body: "A quiz's results show their questions as tiles too."),
        ]),
        Release(version: "1.3.8", date: "2026-10-09", notes: [
            ReleaseNote(kind: "improved", title: "Locked work opens", body: "Open locked items to see why and when they open."),
            ReleaseNote(kind: "new", title: "Feedback in a popup", body: "See your file with your teacher's marks and comments."),
            ReleaseNote(kind: "new", title: "Your school on top", body: "Your school's logo and name head the sidebar."),
            ReleaseNote(kind: "improved", title: "Side column stays put", body: "An assignment's side column stays as you scroll."),
            ReleaseNote(kind: "improved", title: "Question numbers", body: "A neat card of numbered tiles; a click goes there."),
            ReleaseNote(kind: "improved", title: "Preview opens itself", body: "A file added to Hand In shows its preview at once."),
            ReleaseNote(kind: "fixed", title: "Tool work isn't closed", body: "A tool's assignment no longer says it is closed."),
        ]),
        Release(version: "1.3.7", date: "2026-10-09", notes: [
            ReleaseNote(kind: "new", title: "Previous and Next", body: "Step through a course's work, pages and posts."),
            ReleaseNote(kind: "improved", title: "A roomier quiz", body: "Quizzes open wide, with more space round each answer."),
            ReleaseNote(kind: "fixed", title: "Question numbers", body: "One click on a number goes to that question."),
        ]),
        Release(version: "1.3.6", date: "2026-10-09", notes: [
            ReleaseNote(kind: "fixed", title: "Module check marks", body: "A module is ticked only once all its work is done."),
        ]),
        Release(version: "1.3.5", date: "2026-10-09", notes: [
            ReleaseNote(kind: "improved", title: "Quizzes you've taken", body: "See Feedback, and New Attempt while one is left."),
            ReleaseNote(kind: "improved", title: "Elements in the pin", body: "Click an element to see its card, right in the pin."),
        ]),
        Release(version: "1.3.4", date: "2026-10-09", notes: [
            ReleaseNote(kind: "improved", title: "A tour to the end", body: "The tour runs to its last step, as on the web."),
        ]),
        Release(version: "1.3.3", date: "2026-10-09", notes: [
            ReleaseNote(kind: "new", title: "Notes for the Mac", body: "What's New lists what changed in this app alone."),
            ReleaseNote(kind: "improved", title: "Inked photos", body: "Your photos are drawn in two soft tones, as on the web."),
        ]),
        Release(version: "1.3.2", date: "2026-10-09", notes: [
            ReleaseNote(kind: "new", title: "Refresh button", body: "Reload any screen from the toolbar, or press ⌘R."),
            ReleaseNote(kind: "improved", title: "Colour picker redone", body: "The custom colour wheel opens right in Settings."),
            ReleaseNote(kind: "improved", title: "Preview in Hand In", body: "A file's preview opens beside the form, in the sheet."),
        ]),
        Release(version: "1.3.1", date: "2026-10-09", notes: [
            ReleaseNote(kind: "new", title: "Your own photos", body: "Put a photo behind the sidebar and each Dashboard card."),
            ReleaseNote(kind: "new", title: "Move and zoom photos", body: "Drag a photo to place it; pinch or slide to zoom."),
            ReleaseNote(kind: "new", title: "Any colour you like", body: "Pick a custom colour on the colour wheel."),
            ReleaseNote(kind: "improved", title: "Colour everywhere", body: "The sidebar, card icons and titles take your colour."),
            ReleaseNote(kind: "improved", title: "A cleaner Dashboard", body: "The Courses card is gone from the List view."),
            ReleaseNote(kind: "fixed", title: "Sidebar after themes", body: "Changing the theme no longer moves the sidebar."),
        ]),
        Release(version: "1.3", date: "2026-10-09", notes: [
            ReleaseNote(kind: "new", title: "Themes for the Mac", body: "Settings ▸ Appearance: the web's themes, on the Mac."),
            ReleaseNote(kind: "new", title: "Nicknames step", body: "Setup asks for course nicknames on a page of its own."),
            ReleaseNote(kind: "new", title: "Preview before Hand In", body: "Click a chosen file to see it before you submit."),
            ReleaseNote(kind: "improved", title: "Resize the window", body: "Screens fit a narrow window; the sidebar folds away."),
            ReleaseNote(kind: "improved", title: "Show Completed", body: "To Do's completed work, shown or hidden in one click."),
            ReleaseNote(kind: "improved", title: "Drop box opens Finder", body: "Click Hand In's drop area to choose files."),
        ]),
        Release(version: "1.2.20", date: "2026-10-09", notes: [
            ReleaseNote(kind: "improved", title: "Previews under rows", body: "A quick look opens just under the row you clicked."),
        ]),
        Release(version: "1.2.19", date: "2026-10-09", notes: [
            ReleaseNote(kind: "improved", title: "Hourly updates", body: "Updates install within the hour, never mid-quiz."),
        ]),
        Release(version: "1.2.18", date: "2026-10-09", notes: [
            ReleaseNote(kind: "fixed", title: "Overdue count", body: "Dismissing overdue work lowers the count at once."),
        ]),
        Release(version: "1.2.17", date: "2026-10-09", notes: [
            ReleaseNote(kind: "new", title: "Your grading scale", body: "Set each letter's cutoff to match your instructor."),
        ]),
        Release(version: "1.2.16", date: "2026-10-09", notes: [
            ReleaseNote(kind: "improved", title: "Tool windows", body: "Pinned tools and a dark page in external tools."),
            ReleaseNote(kind: "improved", title: "Smoother previews", body: "Previews open in place, with a clear Close."),
            ReleaseNote(kind: "improved", title: "Lighter on your Mac", body: "Simpl uses less memory and power in the background."),
        ]),
        Release(version: "1.2.12", date: "2026-10-09", notes: [
            ReleaseNote(kind: "improved", title: "Faster card numbers", body: "Overdue and Graded show up right away."),
        ]),
        Release(version: "1.2.11", date: "2026-10-09", notes: [
            ReleaseNote(kind: "new", title: "Dismiss overdue work", body: "Dismiss several overdue items in a row."),
        ]),
        Release(version: "1.2.10", date: "2026-10-09", notes: [
            ReleaseNote(kind: "improved", title: "Work opens in course", body: "An assignment opens inside its course."),
        ]),
        Release(version: "1.2.6", date: "2026-10-09", notes: [
            ReleaseNote(kind: "new", title: "Check your school", body: "See your school's sign-in page before you sign in."),
        ]),
        Release(version: "1.2.5", date: "2026-10-09", notes: [
            ReleaseNote(kind: "new", title: "Brightspace schools", body: "Find Brightspace schools in the school search."),
        ]),
        Release(version: "1.2.4", date: "2026-10-09", notes: [
            ReleaseNote(kind: "improved", title: "Reset erases all", body: "Reset signs out, erases your data and restarts Simpl."),
        ]),
        Release(version: "1.2.3", date: "2026-10-09", notes: [
            ReleaseNote(kind: "new", title: "Rubric ring", body: "Rubrics open on the ring, as on the web."),
            ReleaseNote(kind: "new", title: "Quick looks", body: "Click a row to preview the work without opening it."),
        ]),
        Release(version: "1.2.1", date: "2026-10-08", notes: [
            ReleaseNote(kind: "improved", title: "A new tour", body: "A short tour of Simpl the first time you open it."),
        ]),
        Release(version: "1.2", date: "2026-10-08", notes: [
            ReleaseNote(kind: "new", title: "Updates by themselves", body: "Simpl keeps itself up to date."),
            ReleaseNote(kind: "improved", title: "Opens faster", body: "Screens open on what they showed last time."),
        ]),
    ]

    private static let seenKey = "macWhatsNewSeen"
    static var current: String { (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0" }

    /// (M16) The most highlights shown before See All Changes.
    static let highlightsMost = 5

    /// (M16) Developer mode is on (Shell/Developer.swift's DevMode keeps it under this key): notes for developers show.
    static var forDevelopers: Bool { UserDefaults.standard.bool(forKey: "SimplDeveloperMode") }

    /// Every version's notes a student sees — the developers' too in developer mode (See All Changes).
    static var all: WhatsNewData { WhatsNewData(version: current, releases: shown(releases)) }

    /// (M16) What Help ▸ What's New opens on: the newest versions, until they hold three notes a student sees.
    static var recent: WhatsNewData {
        var picked: [Release] = []
        for r in shown(releases).filter({ !Updater.isNewer($0.version, than: current) }) {
            picked.append(r)
            if picked.reduce(0, { $0 + $1.notes.count }) >= 3 { break }
        }
        return WhatsNewData(version: current, releases: picked)
    }

    /// After an update, the versions since the one last seen (nil: nothing to show — (M16) nor when they hold only notes
    /// for developers). Never seen before: this version's own notes alone — an update from a version that showed the
    /// web's notes.
    static func due() -> WhatsNewData? {
        let newer = shown(since(UserDefaults.standard.string(forKey: seenKey)))
        return newer.isEmpty ? nil : WhatsNewData(version: current, releases: newer)
    }

    /// (M16) `list` as a student sees it: notes for developers left out (unless `developers`), and a version left with
    /// none left out whole.
    static func shown(_ list: [Release], developers: Bool = forDevelopers) -> [Release] {
        guard !developers else { return list }
        return list.compactMap { r in
            var r = r
            r.notes = r.notes.filter { $0.developer != true }
            return r.notes.isEmpty ? nil : r
        }
    }

    /// (M16) The highlights of `list` (newest first, as `releases` is): five at most — every new thing first, then what
    /// was improved, then what was fixed, each kind newest first.
    static func highlights(_ list: [Release]) -> [ReleaseNote] {
        func rank(_ kind: String) -> Int { ["new", "improved", "fixed"].firstIndex(of: kind) ?? 3 }
        let notes = list.enumerated().flatMap { v, r in r.notes.enumerated().map { (v: v, i: $0.offset, note: $0.element) } }
        return notes.sorted { a, b in
            (rank(a.note.kind), a.v, a.i) < (rank(b.note.kind), b.v, b.i)
        }.prefix(highlightsMost).map(\.note)
    }

    /// (M16) How many notes for developers the versions from `oldest` to `newest` hold that a student is not shown.
    static func leftOut(from oldest: String, to newest: String) -> Int {
        guard !forDevelopers else { return 0 }
        return releases.filter { !Updater.isNewer(oldest, than: $0.version) && !Updater.isNewer($0.version, than: newest) }
            .reduce(0) { $0 + $1.notes.filter { $0.developer == true }.count }
    }

    /// The versions an update from `seen` to `version` brings, newest first (none seen before: that version's own alone).
    static func since(_ seen: String?, to version: String = current) -> [Release] {
        releases.filter { r in
            seen.map { Updater.isNewer(r.version, than: $0) } ?? (r.version == version)
        }.filter { !Updater.isNewer($0.version, than: version) }
    }

    /// (1.3.189) The versions before this one, newest first: what Developer ▸ Updates can play an update from.
    static var older: [String] { releases.map(\.version).filter { Updater.isNewer(current, than: $0) } }

    /// This version's notes seen (the sheet was up, or the first run's setup made them moot).
    static func markSeen() {
        UserDefaults.standard.set(current, forKey: seenKey)
    }

    /// (1.3.189) As if `from` was the version here before this one (an update played through).
    static func pretend(from: String) {
        UserDefaults.standard.set(from, forKey: seenKey)
    }
}
