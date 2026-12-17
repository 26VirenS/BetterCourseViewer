#!/usr/bin/env node
// A fake Canvas for local testing: Canvas-like HTML pages plus the REST
// endpoints the redesigned interface reads. Dates are relative to "now" so
// the dashboard always has something due today.
// Usage: node scripts/dev/mock-canvas.mjs [port] [sim-port]
//   (the second port is where a module's external link points: a site of somebody else's, which the
//   smoke suite serves beside the mock)
import { MACMILLAN_HUB_HTML, MACMILLAN_SAC_HTML } from './mock-macmillan.mjs';
import { ALEKS_LEARN_HTML } from './mock-aleks.mjs';
import http from 'node:http';
import { renameNames } from './site-names.mjs';
import { communityMock } from './mock-community.mjs'; // (2.99.106: Simpl Community, as simplcourses.com has it)
import { feedMock } from './mock-feed.mjs'; // (2.99.110: Simpl's own calendar feed, as simplcourses.com has it)
// (2.99.135: Hand in from your phone's sealed relay and the phone's page, as simplcourses.com has them — loaded only where
//  this Node has node:sqlite, which its store's SQL runs on: without it the extension shows its old code, as it would offline)
const { handinMock = null, isHandinPath = () => false } = await import('./mock-handin.mjs').catch(() => ({}));

const port = Number(process.argv[2] || process.env.PORT || 8787);
const simPort = Number(process.argv[3] || process.env.SIM_PORT || 8791);
const now = new Date();
const H = 3600e3;
const D = 24 * H;
const at = (dayOffset, hour = 23, minute = 59) => {
  const d = new Date(now);
  d.setDate(d.getDate() + dayOffset);
  d.setHours(hour, minute, 0, 0);
  return d.toISOString();
};
const ago = (ms) => new Date(now.getTime() - ms).toISOString();
const past = (iso) => (iso && new Date(iso) > now && new Date(iso) - now < 24 * 3600e3 ? ago(3600e3) : iso);
// a day as Canvas names an all-day event's day (all_day_date), local to the maker
const ymd = (dayOffset) => { const d = new Date(now); d.setDate(d.getDate() + dayOffset); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`; };
// (2.99.107) a calendar file's times: an instant in UTC, a day as written
const icsTime = (iso) => new Date(iso).toISOString().replace(/[-:]/g, '').replace(/\.\d{3}/, '');
const icsDay = (dayOffset) => ymd(dayOffset).replace(/-/g, '');
const icsEsc = (s) => String(s).replace(/[\\;,]/g, (c) => `\\${c}`).replace(/\n/g, '\\n');
function canvasFeedIcs() {
  const lines = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Instructure//Canvas//EN', 'X-WR-CALNAME:Sam Student Calendar (Canvas)'];
  for (const c of courses) for (const a of allAssignments(c.id)) {
    if (!a.due_at) continue;
    lines.push('BEGIN:VEVENT', `UID:event-assignment-${a.id}`, `DTSTAMP:${icsTime(now.toISOString())}`, `DTSTART:${icsTime(a.due_at)}`, `DTEND:${icsTime(a.due_at)}`, `SUMMARY:${icsEsc(`${a.name} [${c.course_code || c.name}]`)}`, `URL:${a.html_url}`, 'END:VEVENT');
  }
  return [...lines, 'END:VCALENDAR', ''].join('\r\n');
}
function personalIcs() {
  return [
    'BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Google Inc//Google Calendar 70.9054//EN', 'X-WR-CALNAME:Sam\'s calendar', 'X-WR-TIMEZONE:UTC',
    'BEGIN:VEVENT', 'UID:shift@mock', `DTSTART:${icsTime(at(1, 16, 0))}`, `DTEND:${icsTime(at(1, 20, 0))}`, 'RRULE:FREQ=WEEKLY;COUNT=3', 'SUMMARY:Shift at the library', 'LOCATION:Kolligian Library', 'END:VEVENT',
    'BEGIN:VEVENT', 'UID:gym@mock', `DTSTART:${icsTime(at(1, 9, 0))}`, `DTEND:${icsTime(at(1, 10, 0))}`, 'TRANSP:TRANSPARENT', 'SUMMARY:Gym (maybe)', 'END:VEVENT',
    'BEGIN:VEVENT', 'UID:trip@mock', `DTSTART;VALUE=DATE:${icsDay(3)}`, `DTEND;VALUE=DATE:${icsDay(5)}`, 'SUMMARY:Trip home', 'END:VEVENT',
    'BEGIN:VEVENT', 'UID:lunch@mock', `DTSTART:${icsTime(at(2, 12, 0))}`, `DTEND:${icsTime(at(2, 13, 0))}`, 'STATUS:CANCELLED', 'SUMMARY:Cancelled lunch', 'END:VEVENT',
    'END:VCALENDAR', '',
  ].join('\r\n');
}
// (2.99.124) Calendar → Sync → Sign In with iCloud: an iCloud account over CalDAV (/__mock/caldav/, its Apple ID
// sam@icloud.com and the app-specific password mock-app-pass): its principal, its calendar home, two calendars (Home with a
// dentist's appointment, Work with a lab meeting) and a reminders list, the events asked for a span, and the calendar Simpl
// makes there (MKCALENDAR) with an event of Simpl's in a file each (PUT, DELETE). /__mock/caldav/__state: what it holds.
const caldav = { calendars: new Map(), objects: new Map() };
{
  const C = '/__mock/caldav/1/calendars/';
  caldav.calendars.set(`${C}home/`, { name: 'Home', color: '#AF52DEFF' });
  caldav.calendars.set(`${C}work/`, { name: 'Work', color: '#34C759FF' });
  caldav.calendars.set(`${C}todo/`, { name: 'Reminders', color: '#FF9500FF', comps: ['VTODO'] });
  const ev = (uid, title, start, end) => ['BEGIN:VCALENDAR', 'VERSION:2.0', 'BEGIN:VEVENT', `UID:${uid}`, `DTSTART:${icsTime(start)}`, `DTEND:${icsTime(end)}`, `SUMMARY:${title}`, 'END:VEVENT', 'END:VCALENDAR', ''].join('\r\n');
  caldav.objects.set(`${C}home/dentist.ics`, ev('dentist@icloud', 'Dentist appointment', at(2, 11, 0), at(2, 12, 0)));
  caldav.objects.set(`${C}work/lab.ics`, ev('lab@icloud', 'Lab meeting', at(2, 14, 0), at(2, 15, 0)));
}
function caldavMock(req, res, url) {
  let raw = '';
  req.on('data', (c) => (raw += c));
  req.on('end', () => {
    const p = url.pathname;
    const send = (code, text = '', type = 'application/xml; charset=utf-8') => { res.writeHead(code, { 'content-type': type }); res.end(text); };
    if (p === '/__mock/caldav/__state') return send(200, JSON.stringify({ calendars: [...caldav.calendars].map(([href, c]) => ({ href, ...c })), objects: [...caldav.objects].map(([href, t]) => ({ href, title: /SUMMARY:(.*)/.exec(t)?.[1]?.trim() || '' })) }), 'application/json');
    if (req.headers.authorization !== `Basic ${Buffer.from('sam@icloud.com:mock-app-pass').toString('base64')}`) return send(401, 'Unauthorized', 'text/plain');
    const ms = (rows) => `<?xml version="1.0" encoding="UTF-8"?><d:multistatus xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav" xmlns:a="http://apple.com/ns/ical/">${rows.join('')}</d:multistatus>`;
    const cal = (href, c) => `<d:response><d:href>${href}</d:href><d:propstat><d:prop><d:resourcetype><d:collection/><c:calendar/></d:resourcetype><d:displayname>${c.name}</d:displayname><a:calendar-color>${c.color}</a:calendar-color><c:supported-calendar-component-set>${(c.comps || ['VEVENT']).map((x) => `<c:comp name="${x}"/>`).join('')}</c:supported-calendar-component-set></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>`;
    const xmlText = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;');
    if (req.method === 'PROPFIND' && p === '/__mock/caldav/') return send(207, ms(['<d:response><d:href>/__mock/caldav/</d:href><d:propstat><d:prop><d:current-user-principal><d:href>/__mock/caldav/1/principal/</d:href></d:current-user-principal></d:prop></d:propstat></d:response>']));
    if (req.method === 'PROPFIND' && p === '/__mock/caldav/1/principal/') return send(207, ms(['<d:response><d:href>/__mock/caldav/1/principal/</d:href><d:propstat><d:prop><c:calendar-home-set><d:href>/__mock/caldav/1/calendars/</d:href></c:calendar-home-set></d:prop></d:propstat></d:response>']));
    if (req.method === 'PROPFIND' && p === '/__mock/caldav/1/calendars/') return send(207, ms([`<d:response><d:href>${p}</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>`, ...[...caldav.calendars].map(([href, c]) => cal(href, c))]));
    if (req.method === 'PROPFIND' && caldav.calendars.has(p)) return send(207, ms([cal(p, caldav.calendars.get(p))]));
    if (req.method === 'MKCALENDAR') { if (caldav.calendars.has(p)) return send(405); caldav.calendars.set(p, { name: /displayname>([^<]*)</.exec(raw)?.[1] || '', color: '#0A84FFFF' }); return send(201); }
    if (req.method === 'REPORT' && caldav.calendars.has(p)) return send(207, ms([...caldav.objects].filter(([href]) => href.startsWith(p)).map(([href, t]) => `<d:response><d:href>${href}</d:href><d:propstat><d:prop><c:calendar-data>${xmlText(t)}</c:calendar-data></d:prop></d:propstat></d:response>`)));
    if (req.method === 'PUT') { if (!caldav.calendars.has(p.replace(/[^/]+$/, ''))) return send(409); const had = caldav.objects.has(p); caldav.objects.set(p, raw); return send(had ? 204 : 201); }
    if (req.method === 'DELETE') return send(caldav.objects.delete(p) ? 204 : 404);
    return send(404);
  });
}
// the session's CSRF token, as Canvas keeps it: in the _csrf_token cookie, URL-encoded (base64 has + / =)
const CSRF = 'mock+csrf/token=';

// ---- courses ----------------------------------------------------------------------
const term = { id: '1', name: 'Fall 2026', start_at: ago(20 * D), end_at: at(100) };
const courses = [
  { id: '101', name: 'F26-MATH 021 20', code: 'MATH-021-20', color: '#34c759', score: 92.4, grade: 'A-', lettered: false, teacher: 'Yue Lei', section: 'Lecture-20', weighted: true, default_view: 'wiki' },
  { id: '102', name: 'F26-PHYS 008 01', code: 'PHYS-008-01', color: '#30b0c7', score: 81, grade: 'B-', lettered: false, teacher: 'Dana Okafor', section: 'Lecture-01', weighted: false, default_view: 'modules' },
  { id: '103', name: 'F26-PHYS 008HL 01/PHYS 008L 01', code: 'PHYS-008HL', color: '#ff2d55', score: null, grade: null, teacher: 'Dana Okafor', section: 'Section 01', weighted: false, default_view: 'wiki' },
  { id: '104', name: 'F26-SPRK 010 103', code: 'SPRK-010-103', color: '#ff9500', score: 88, grade: 'B+', teacher: 'Ana Ruiz', section: 'Section 103', weighted: false, default_view: 'syllabus' },
  { id: '105', name: 'F26-WRI 010 20', code: 'WRI-010-20', color: '#c8901c', score: 95, grade: 'A', teacher: 'Marcus Bell', section: 'Section 20', weighted: false, default_view: 'assignments' },
  { id: '106', name: 'F26-CHEM 002 01', code: 'CHEM-002-01', color: '#af52de', score: null, grade: null, teacher: 'Lin Zhao', section: 'Lecture-01', favorite: false },
  { id: '201', name: 'Academic Success Resource Site (2026-27)', code: 'ASRS', color: '#1e7a37', score: null, grade: null, teacher: 'Student Success', section: 'All', favorite: false, term: { id: '9', name: 'Collaboration team' } },
  { id: '202', name: 'Placement Exam: Chemistry', code: 'PLACE-CHEM', color: '#5856d6', score: null, grade: null, teacher: 'Placement Office', section: 'All', favorite: false, term: { id: '9', name: 'Collaboration team' } },
  { id: '301', name: 'S26-CSE 022 01', code: 'CSE-022-01', color: '#0a84ff', score: 97, grade: 'A', teacher: 'Priya Nair', section: 'Lecture-01', favorite: false, past: true, term: { id: '0', name: 'Spring 2026', start_at: ago(220 * D), end_at: ago(100 * D) } },
  // an enrollment Canvas has concluded (an on-demand course, concluded for the student when they finish): Canvas's course
  // list never brings it, asked for completed ones or not; only the student's own enrollments (state[]=completed) name it
  { id: '302', name: 'F25-BIO 002 01', code: 'BIO-002-01', color: '#64d2ff', score: 89, grade: 'B+', teacher: 'Rosa Diaz', section: 'Lecture-01', favorite: false, past: true, concluded: true, term: { id: '-1', name: 'Fall 2025' } },
  // closed to students once its dates passed: Canvas answers with the id alone ({ id, access_restricted_by_date }), in both lists
  { id: '303', name: 'S25-HIST 017 01', code: 'HIST-017-01', color: '#ff6482', score: null, grade: null, teacher: 'Owen Park', section: 'Section 01', favorite: false, past: true, restricted: true, term: { id: '-2', name: 'Spring 2025', start_at: ago(580 * D), end_at: ago(460 * D) } },
];
const favorites = new Set(['101', '102', '103', '104', '105']);
const nicknames = new Map(); // course id → the student's nickname; Canvas then serves it as the name, the real one as original_name
const courseById = (id) => courses.find((c) => c.id === String(id));
const fullCourse = (c) => ({
  id: c.id, name: nicknames.get(c.id) || c.name, course_code: c.code, original_name: nicknames.has(c.id) ? c.name : undefined, term: c.term || term, is_favorite: favorites.has(c.id), default_view: c.default_view || 'wiki',
  workflow_state: c.past ? 'completed' : 'available', start_at: null, end_at: null, apply_assignment_group_weights: !!c.weighted, hide_final_grades: c.id === '103',
  grading_standard_id: c.id === '105' ? 7 : null, // (2.99.158: WRI 010 grades on a scheme of its teacher's — Canvas's familiar one, A from 94) // (PHYS 008HL: the teacher hides the total, so Canvas sends no score for it)
  enrollments: [{ type: 'student', role: 'StudentEnrollment', enrollment_state: c.past ? 'completed' : 'active', computed_current_score: c.score, computed_current_grade: c.lettered === false ? null : c.grade, computed_final_score: c.score }], // (2.99.159: a course with no letters turned on has none from Canvas — MATH and PHYS here, so they letter on the standard scale; SPRK, its letters on, Canvas's default)
  teachers: [{ id: `t${c.id}`, display_name: c.teacher }], sections: [{ id: `s${c.id}`, name: c.section }], image_download_url: null,
});

// ---- assignments per course --------------------------------------------------------
// [id, name, group, possible, earned, dueOffsetDays, dueHour, submittedOffset|null, extra]
const A = {
  101: [
    ['1090', 'Knewton Alta: Limits Practice', 'Coursework (Knewton Alta)', 10, null, 9, 23.98, null, { tool: 'https://tool.example.com/launch' }],
    ['1001', 'Lec01-PreQuiz', 'Effort', 16, 13, -13, 10.5, -14, { quiz: true }],
    ['1002', 'Lec02-PreQuiz', 'Effort', 17, 11, -10, 10.5, -12, { quiz: true }],
    ['1003', 'Dis00', 'Collaboration', 10, 10, -7, 23.98, null, {}],
    ['1004', 'Qz00', 'Discussion Quizzes', 10, 10, -7, 23.98, null, { quiz: true }],
    ['1005', 'Skills_Check', 'Discussion Quizzes', 14, 8, -7, 23.98, null, { quiz: true, omit: true }],
    ['1006', 'Functions and Their Representations', 'Effort', 30, 30, -6, 23.98, -12, { held: true }],
    ['1007', 'Lec05-PreQuiz', 'Effort', 19, 19, -1, 10.5, -2, { quiz: true }],
    ['1008', 'Transformation of Functions and Sinusoidal Functions', 'Effort', 30, 0, -1, 23.98, 0, { late: true }],
    ['1009', 'Dis01', 'Collaboration', 10, null, 0, 23.98, null, { rubric: true }],
    ['1010', 'Qz01', 'Discussion Quizzes', 10, null, 0, 23.98, null, { quiz: true }],
    ['1011', 'Lec06-PreQuiz', 'Effort', 17, null, 1, 10.5, null, { quiz: true }],
    ['1012', 'Composition of Functions', 'Effort', 30, null, 1, 23.98, null, {}],
    ['1013', 'project01', 'Collaboration', 20, null, 3, 23.98, null, {}],
    ['1014', 'Lec07-PreQuiz', 'Effort', 20, null, 4, 10.5, null, { quiz: true }],
    ['1015', 'Midterm 1', 'Midterms', 100, null, 15, 10.5, null, {}],
    ['1016', 'Midterm 2', 'Midterms', 100, null, 43, 10.5, null, {}],
    ['1017', 'Final Exam', 'Final', 200, null, 92, 11.5, null, {}],
  ],
  102: [
    ['2001', 'Lab 1 report', 'Labs', 20, 18, -7, 23.98, -8, {}],
    ['2002', 'W2 HW', 'Homework', 15, null, -1, 23.98, null, {}],
    ['2018', 'Lab safety check', 'Homework', 10, 10, 6, 12, -10, { gradedDay: -9 }], // graded early: due next week, already marked
    ['2019', 'Lec08-PreQuiz', 'Homework', 20, null, 8, 10.5, null, { quiz: true, code: 'PHYS8' }], // a restricted quiz: an access code the student is not told
    ['2020', 'EXTRA POINTS 1', 'Homework', 2, null, 10, 12.5, null, { quiz: true, survey: 'graded_survey' }], // a graded survey: points for taking part
    ['2022', 'Lec09-PreQuiz', 'Homework', 20, null, 9, 10.5, null, { quiz: true, code: 'PHYS9', codeHidden: true }], // an access code Canvas does not even announce
    ['2003', 'Lab 2', 'Labs', 20, null, 2, 23.98, null, {}],
    ['2004', 'W3 HW', 'Homework', 15, null, 6, 23.98, null, { description: `<p>Work the set on <a href="http://localhost:${simPort}/sim?from=webassign">WebAssign</a>, then upload your written solutions here. The <a href="/courses/102/files/f21">formula sheet</a> is in Files.</p>` }], // (a site the instructions send you to — on the suite's own second origin — and a same-site file link, which is no tool)
  ],
  103: [
    ['3001', 'Prelab 2', 'Prelabs', 15, 15, -4, 23.98, -5, { gradedNow: true }], // (graded a minute ago: whatever the weekday, something is graded this week)
    ['3002', 'Prelab 3', 'Prelabs', 15, null, 3, 23.98, null, {}],
  ],
  104: [
    ['4001', 'Week 1 reflection', 'Assignments', 10, 10, -6, 23.98, -7, { rubric: true }],
    // the mockup's example: file or text or link, four file types, open for a week, unlimited attempts
    ['4002', 'Week 2 Post Class Assignment: GC articles', 'Assignments', 10, null, 0, 23.98, null, { types: ['online_upload', 'online_text_entry', 'online_url'], ext: ['pdf', 'docx', 'png', 'jpg'], window: true, attempts: -1, peer: 2, turnitin: true, description: '<p>Submit the Grand Challenge you chose with an explanation of why it matters, plus three scientific papers or news articles in APA or MLA format. See the <a class="instructure_file_link" title="Course Syllabus.pdf" href="/courses/101/files/f1?wrap=1">citation guide</a> before you start.</p><p><span style="color: #2d3b45;">Bring the printed rubric to lab — the TA marks it in person.</span></p>' }],
    ['4003', 'Knewton Alta: Unit 2', 'Assignments', 20, null, 5, 23.98, null, { tool: 'https://tool.example.com/launch' }],
    // (Mac 1.3.77, Windows 0.2.8) more of Alta's units, for External Tools' list of every place a tool is used (outside
    // the next seven days, so the Dashboard's counts stay as they were)
    ['4010', 'Knewton Alta: Unit 1', 'Assignments', 20, 18, -9, 23.98, -9, { tool: 'https://tool.example.com/launch' }],
    ['4011', 'Knewton Alta: Unit 3', 'Assignments', 20, null, 12, 23.98, null, { tool: 'https://tool.example.com/launch' }],
    ['4012', 'Knewton Alta: Unit 4', 'Assignments', 20, null, 19, 23.98, null, { tool: 'https://tool.example.com/launch' }],
  ],
  105: [
    ['5001', 'Journal #1', 'Journals', 5, 5, -6, 23.98, -6, { gradingType: 'pass_fail' }], // (marked complete/incomplete: the grade is the word, not the points)
    // (2.99.138) instructions with what no page here draws: a map embedded the old way, and an old media comment
    ['5002', 'Research Day Activity: Choosing a Field Site', 'Activities', 5, null, 0, 23.98, null, { description: '<p>Pick a field site from the map and say in a paragraph why it suits your question.</p><object data="/courses/105/files/f52/field-sites.pdf" type="application/pdf" width="600" height="400"></object><p><a class="instructure_inline_media_comment video_comment" id="media_comment_m-5002" href="/media_objects/m-5002">this is a media comment</a></p>' }],
    ['5003', 'Journal #2', 'Journals', 5, null, 1, 23.98, null, { discussion: '7503' }], // a graded discussion, in its module as the topic (with a must_mark_done requirement)
  ],
  // (Mac 1.3.79, Windows 0.3.1) Macmillan Learning's homework as a school sets it up: each assignment a launch of the one
  // tool on its own host, titled by its week first ("W2: …", "W2 HW: …"), some with the tool's id and one without —
  // External Tools lists them as one tool, Macmillan Learning, not a tool a week. Due after the planner's three weeks, so
  // the Dashboard, To Do and their counts stay as they were.
  106: [
    ['6001', 'W2: Atoms and Elements', 'Homework', 10, null, 23, 23.98, null, { tool: 'https://lmslink.bfwpub.com/lms/launch?item=w2-atoms', toolId: 31 }],
    ['6002', 'W2 HW: Measurement', 'Homework', 15, null, 24, 23.98, null, { tool: 'https://lmslink.bfwpub.com/lms/launch?item=w2-hw' }],
    ['6003', 'W2: Ions and Molecules', 'Homework', 10, null, 25, 23.98, null, { tool: 'https://lmslink.bfwpub.com/lms/launch?item=w2-ions', toolId: 31 }],
    ['6004', 'W7 Homework: Thermochemistry', 'Homework', 15, null, 30, 23.98, null, { tool: 'https://lmslink.bfwpub.com/lms/launch?item=w7-hw', toolId: 31 }],
  ],
  201: [], 202: [], 301: [['9001', 'Final project', 'Projects', 100, 97, -110, 23.98, -111, {}]],
};
const GROUPS = { 101: [['Discussion Quizzes', 18], ['Midterms', 57], ['Final', 25], ['Effort', 0], ['Collaboration', 0], ['Coursework (Knewton Alta)', 0]] };
const rubric = [
  // a criterion written as rich text, the way Canvas's rubric editor stores one, and long enough that
  // it has to be clamped
  { id: 'c1', description: 'Correctness', long_description: '<p>&bull; Every answer is correct<br/>&bull; Units on each one<br/>&bull; Working shown for every step, in the order it was done, with the reasoning written out so a marker can follow it without having to guess at anything</p>', points: 6, ratings: [{ id: 'r1', description: 'Full marks', points: 6, long_description: 'Every answer is right, with its units and sensible significant figures, and every step of the working is shown in the order it was done, each with a line saying why it follows from the one before, so the marker never has to guess how an answer was reached.' }, { id: 'r2', description: 'Partial', points: 3 }, { id: 'r2b', description: 'No marks', points: 0 }] },
  { id: 'c2', description: 'Work shown', long_description: 'Steps are legible and complete.', points: 4, ratings: [{ id: 'r3', description: 'Full marks', points: 4 }, { id: 'r4', description: 'Partial', points: 2 }, { id: 'r4b', description: 'No marks', points: 0 }] },
];
const scoreOverrides = new Map(); // assignment id → a score that landed after the seed (POST /__mock/score)
function assignmentObj(courseId, row) {
  const [id, name, group, possible, seeded, dueDay, dueHour, subDay, extra] = row;
  const earned = scoreOverrides.has(String(id)) ? scoreOverrides.get(String(id)) : seeded;
  const c = courseById(courseId);
  const groups = GROUPS[courseId] || Object.keys(groupNames(courseId)).map((g) => [g, 0]); // (2.99.138: the same list assignmentGroups numbers, so each assignment names its own group — it named the first for every one)
  const gIdx = groups.findIndex(([g]) => g === group);
  const due = at(dueDay, Math.floor(dueHour), Math.round((dueHour % 1) * 60));
  const submitted = subDay !== null || (earned !== null && !extra.noSub); // (noSub: marked with nothing ever handed in — a tool's score sent back, a teacher's entry — as Canvas then reports it: graded, no submitted_at, missing)
  const submission = {
    id: `s${id}`, assignment_id: id, user_id: '7', workflow_state: earned !== null ? 'graded' : submitted ? 'submitted' : 'unsubmitted', score: earned, grade: earned === null ? null : extra.gradingType === 'pass_fail' ? (earned > 0 ? 'complete' : 'incomplete') : String(earned),
    // (a time of day today later than now is put an hour back: run after midnight, "today at 8:00" was still to come, and
    // a grade or hand-in from the future dropped out of every "recently" list)
    submitted_at: past(subDay !== null ? at(subDay, 15, 52) : (earned !== null && !extra.noSub ? at(dueDay - 1, 16, 1) : null)), graded_at: earned !== null ? (extra.gradedNow ? ago(60e3) : past(at(extra.gradedDay ?? dueDay, 8, 0))) : null,
    // Canvas posts a grade separately from marking it; one assignment here is marked but held back
    posted_at: earned !== null ? (extra.held || (mockConfig.held || []).includes(String(id)) ? null : at(dueDay, 8, 5)) : null, // (POST /__mock/config {"held": ["1001"]} holds one back for a test: a quiz Canvas calls muted)
    late: !!extra.late, missing: !submitted && new Date(due) < now, excused: !!extra.excused || !!(mockConfig.excused || []).includes(String(id)), attempt: submitted ? 1 : null, // (POST /__mock/config {"excused": ["4002"]} excuses an assignment for a test)
    // a late hand-in Canvas docked (its late policy), and extra attempts a teacher granted on one assignment
    points_deducted: extra.late ? 3 : undefined, seconds_late: extra.late ? 2 * 86400 + 600 : 0, extra_attempts: id === '2004' ? 1 : undefined,
    // 4001 is the worked example for the submission sheet: two attempts, and comments filed against
    // each of them, so the thread shown has to be the selected attempt's rather than all of them
    submission_comments: id === '4001'
      ? [{ author_id: `t${courseId}`, author_name: c.teacher, created_at: at(dueDay - 2, 9, 0), attempt: 1, comment: 'This is only a first pass — attach the working before the deadline and I will mark it.' }, { author_id: `t${courseId}`, author_name: c.teacher, created_at: at(dueDay + 1, 9, 0), attempt: 2, comment: 'Nice work on the derivative questions. Watch the difference between an instantaneous reading and an interval total — that cost you question 2.' }, { author_id: '7', author_name: 'Sam Student', created_at: at(dueDay + 1, 10, 0), attempt: 2, comment: 'Thanks, I see it now.' }]
      : extra.rubric ? [] : id === '1001'
        // (2.99.139) the teacher's comment written in SpeedGrader's rich editor, a link in it: Canvas sends it stripped to its
        // words unless asked for include[]=submission_html_comments (the handler below), as Canvas's own API does
        ? [{ author_id: `t${courseId}`, author_name: c.teacher, created_at: at(dueDay + 1, 9, 0), comment: 'Nice work on the derivative questions. Watch the difference between an instantaneous reading and an interval total — that cost you question 2. The rates review sheet walks through it.', _html: '<p>Nice work on the derivative questions. Watch the difference between an instantaneous reading and an interval total — that cost you question 2. The <a href="https://example.com/rates-review" target="_blank">rates review sheet</a> walks through it.</p>' }, { author_id: '7', author_name: 'Sam Student', created_at: at(dueDay + 1, 10, 0), comment: 'Thanks, I see it now.' }]
        : (earned !== null && id === '1002' ? [{ author_id: `t${courseId}`, author_name: c.teacher, created_at: at(dueDay + 1, 9, 0), attempt: 2, comment: 'Check the domain restrictions in question 3 — the rest was solid.' }, { author_id: `t${courseId}`, author_name: c.teacher, created_at: at(dueDay + 1, 9, 5), attempt: 2, comment: '', media_comment: { media_id: 'm-1002', media_type: 'audio', content_type: 'audio/mp4', display_name: 'Voice note on question 3', url: '/media_objects/m-1002/audio.mp4' } }] : []), // (a voice note: a comment with no words of its own)
    rubric_assessment: extra.rubric && earned !== null ? { c1: { points: 4, rating_id: 'r2', comments: 'Sign error in part b.' }, c2: { points: 4, rating_id: 'r3' } } : undefined,
    // quiz assignments: Canvas keeps each attempt's per-question grading in submission_history
    submission_history: extra.quiz ? (quizSubs.get(String(Number(id) + 8000)) || []).filter((s) => s.workflow_state === 'complete').map((s) => ({ attempt: s.attempt, score: s.score, submission_data: quizQuestionBank(s.quiz_id).map((q) => ({ question_id: q.id, correct: flagOf(q, s.state[q.id]?.answer), points: gradeQuestion(q, s.state[q.id]?.answer) ? q.points_possible : 0, ...histFields(q, s.state[q.id]?.answer) })) }))
      // everything else keeps what was handed in, attempt by attempt
      : (submitted ? [
        { attempt: 1, submitted_at: at(dueDay - 3, 14, 20), submission_type: 'online_text_entry', score: null, late: false, body: `<p>First pass at <strong>${name}</strong>. I will attach the working before the deadline.</p>` },
        { attempt: 2, submitted_at: subDay !== null ? at(subDay, 15, 52) : at(dueDay - 1, 16, 1), submission_type: 'online_upload', score: earned, late: !!extra.late, attachments: [{ id: `f${id}`, display_name: `${name.replace(/[^\w]+/g, '-')}.pdf`, filename: `${name}.pdf`, 'content-type': 'application/pdf', size: 148231, url: `/files/f${id}/download?download_frd=1` }] },
      ] : undefined),
    submission_type: submitted ? (extra.quiz ? 'online_quiz' : 'online_upload') : null,
    attachments: submitted && !extra.quiz ? [{ id: `f${id}`, display_name: `${name.replace(/[^\w]+/g, '-')}.pdf`, filename: `${name}.pdf`, 'content-type': 'application/pdf', size: 148231, url: `/files/f${id}/download?download_frd=1`, preview_url: `/mock-docviewer/f${id}` }] : undefined, // (preview_url: Canvas's DocViewer for it, stood in for below)
  };
  return {
    id, name, description: extra.description || `<p>Complete <strong>${name}</strong> as described in lecture. Show all work and submit a single PDF.</p><ul><li>Use the chain rule where appropriate.</li><li>Label each step.</li></ul>${extra.rubric ? '<p>See the rubric for how points are awarded.</p>' : ''}`,
    due_at: due, lock_at: extra.lockAt !== undefined ? at(extra.lockAt, 23, 59) : extra.window ? at(dueDay, 23, 59) : null, unlock_at: extra.window ? at(dueDay - 7, 0, 0) : null, points_possible: possible, grading_type: extra.gradingType || 'points', published: true, html_url: `/courses/${courseId}/assignments/${id}`,
    // the class's numbers on a marked assignment (include[]=score_statistics): what Canvas's own grade page shows as mean, high and low
    score_statistics: earned !== null ? { mean: Math.round(possible * 0.78 * 10) / 10, min: Math.round(possible * 0.4), max: possible, median: Math.round(possible * 0.8 * 10) / 10, lower_q: Math.round(possible * 0.65 * 10) / 10, upper_q: Math.round(possible * 0.92 * 10) / 10 } : undefined,
    submission_types: extra.quiz ? ['online_quiz'] : extra.tool ? ['external_tool'] : extra.types || ['online_upload', 'online_text_entry'], is_quiz_assignment: !!extra.quiz, quiz_id: extra.quiz ? String(Number(id) + 8000) : undefined,
    allowed_extensions: mockConfig.ext?.[id] || extra.ext || [], locked_for_user: extra.lockAt !== undefined && extra.lockAt < 0, lock_explanation: extra.lockAt !== undefined && extra.lockAt < 0 ? `This assignment was locked ${at(extra.lockAt, 23, 59)}.` : undefined, // (POST /__mock/config {"ext": {"4002": ["pdf"]}} narrows an assignment's types for a test; lockAt: a lock date in days, closed once past)
    quiz_access_code: extra.code || null, quiz_ip_filter: extra.ip || null, quiz_lockdown: !!extra.lockdown, quiz_survey: extra.survey || null, quiz_code_hidden: !!extra.codeHidden, // (the mock's own notes: what the quiz built from this is restricted by)
    // (toolId: the tool's own id, as Canvas gives it with the launch — content_id — when it knows the tool)
    external_tool_tag_attributes: extra.tool ? { url: extra.tool, new_tab: false, resource_link_id: 'rl1', ...(extra.toolId ? { content_type: 'ContextExternalTool', content_id: extra.toolId } : {}) } : undefined,
    can_submit: extra.tool ? false : undefined, // (as Canvas says it of a tool's assignment: handed in through the tool, never its form)
    discussion_topic: extra.discussion ? { id: extra.discussion, title: name, html_url: `/courses/${courseId}/discussion_topics/${extra.discussion}` } : undefined, // a graded discussion: the assignment behind a topic
    // (2.99.138) what the More Details panel says: peer reviews (how many, when they are handed out) and a similarity check
    peer_reviews: !!extra.peer, peer_review_count: extra.peer || 0, peer_reviews_assign_at: extra.peer ? at(dueDay + 1, 9, 0) : null, turnitin_enabled: !!extra.turnitin,
    assignment_group_id: `g${courseId}-${Math.max(gIdx, 0)}`, omit_from_final_grade: !!extra.omit, allowed_attempts: extra.attempts ?? 2, rubric: extra.rubric ? rubric : undefined, rubric_settings: extra.rubric ? { title: 'Dis01 rubric' } : undefined,
    // POST /__mock/config {"ltiAttempts": ["4003"]}: a tool assignment handed in twice through the tool (New Quizzes'
    // shape), each attempt's url the tool's own launch point, which only a launch through Canvas can open
    submission: apiSubmissions.get(id) || ((mockConfig.ltiAttempts || []).includes(String(id)) ? ltiSubmission(id, submission, possible) : submission), // a submission made through the API replaces the seeded one
  };
}
function groupNames(courseId) {
  const out = {};
  for (const r of A[courseId] || []) out[r[2]] = true;
  return out;
}
function assignmentGroups(courseId) {
  const defs = GROUPS[courseId] || Object.keys(groupNames(courseId)).map((g) => [g, 0]);
  return defs.map(([name, weight], i) => ({ id: `g${courseId}-${i}`, name, position: i + 1, group_weight: weight, rules: {}, assignments: (A[courseId] || []).filter((r) => r[2] === name).map((r) => assignmentObj(courseId, r)) }));
}
// three more past-due assignments in PHYS, for a test (POST /__mock/config {"overdueExtras": true}): one marked
// 20/20 with nothing ever handed in (a tool sent the score back: graded, no submitted_at, Canvas's missing flag
// still up), one never handed in and locked since, one handed in two days late and still waiting on a grade
// (submitted, no score, Canvas's late flag) — none is overdue work the student can do anything about
const OVERDUE_EXTRAS = [
  ['2090', 'Lab 0 tool check', 'Labs', 20, 20, -10, 23.98, null, { tool: 'https://tool.example.com/lab0', noSub: true }],
  ['2091', 'W1 warm-up', 'Homework', 5, null, -12, 23.98, null, { lockAt: -5 }],
  ['2092', 'Journal 3 draft', 'Homework', 10, null, -3, 23.98, -1, { late: true }],
];
const allAssignments = (courseId) => [...(A[courseId] || []), ...(mockConfig.overdueExtras && courseId === '102' ? OVERDUE_EXTRAS : [])].map((r) => assignmentObj(courseId, r));
const apiSubmissions = new Map(); // assignment id -> the submission made through the API

// ---- planner ------------------------------------------------------------------------------
const overrides = new Map();
const notes = []; // planner notes the student created through the API (mockup 12)
let noteSeq = 0;
function plannerItems() {
  const items = [];
  for (const n of notes) {
    items.push({ context_type: n.course_id ? 'Course' : null, course_id: n.course_id || null, context_name: n.course_id ? courses.find((c) => c.id === n.course_id)?.name || null : null, plannable_id: n.id, plannable_type: 'planner_note', plannable_date: n.todo_date, plannable: { id: n.id, title: n.title, todo_date: n.todo_date, details: n.details || '' }, planner_override: overrides.get(`planner_note:${n.id}`) || null, submissions: false, html_url: null });
  }
  for (const c of courses) {
    if (c.past) continue;
    for (const a of allAssignments(c.id)) {
      const due = new Date(a.due_at);
      if (due < new Date(now.getTime() - 7 * D) || due > new Date(now.getTime() + 21 * D)) continue;
      const key = `${a.is_quiz_assignment ? 'quiz' : 'assignment'}:${a.is_quiz_assignment ? a.quiz_id : a.id}`;
      items.push({
        context_type: 'Course', course_id: c.id, context_name: c.name, plannable_id: a.is_quiz_assignment ? a.quiz_id : a.id, plannable_type: a.is_quiz_assignment ? 'quiz' : 'assignment', plannable_date: a.due_at,
        plannable: { id: a.id, title: a.name, due_at: a.due_at, points_possible: a.points_possible }, planner_override: overrides.get(key) || null,
        // the flags Canvas's planner carries: missing (past due, nothing in), late, excused, graded, feedback (a comment on it), and new activity on one item
        submissions: { submitted: !!a.submission.submitted_at, graded: a.submission.workflow_state === 'graded', missing: !a.submission.submitted_at && due < now, late: a.submission.late, excused: !!a.submission.excused, needs_grading: false, has_feedback: (a.submission.submission_comments || []).length > 0 },
        new_activity: a.id === '1012',
        html_url: a.html_url,
      });
    }
  }
  // graded discussion, ungraded discussion (to-do date), page and event
  items.push({ context_type: 'Course', course_id: '101', context_name: 'F26-MATH 021 20', plannable_id: '7001', plannable_type: 'discussion_topic', plannable_date: at(5, 23, 59), plannable: { id: '7001', title: 'Discussion Quiz for this week', assignment_id: '7001a', due_at: at(5, 23, 59), points_possible: 5 }, planner_override: overrides.get('discussion_topic:7001') || null, submissions: { submitted: false, graded: false }, html_url: '/courses/101/discussion_topics/7001' });
  items.push({ context_type: 'Course', course_id: '102', context_name: 'F26-PHYS 008 01', plannable_id: '7002', plannable_type: 'discussion_topic', plannable_date: at(1, 9, 0), plannable: { id: '7002', title: 'Intro thread: say hello (ungraded)', todo_date: at(1, 9, 0) }, planner_override: overrides.get('discussion_topic:7002') || null, submissions: false, html_url: '/courses/102/discussion_topics/7002' });
  items.push({ context_type: 'Course', course_id: '101', context_name: 'F26-MATH 021 20', plannable_id: 'p1', plannable_type: 'wiki_page', plannable_date: at(2, 8, 0), plannable: { id: 'p1', title: 'Read: Chapter 4 notes', todo_date: at(2, 8, 0) }, planner_override: null, submissions: false, html_url: '/courses/101/pages/chapter-4-notes' });
  items.push({ context_type: 'Course', course_id: '202', context_name: 'Placement Exam: Chemistry', plannable_id: 'e1', plannable_type: 'calendar_event', plannable_date: at(6, 23, 59), plannable: { id: 'e1', title: 'Chemistry placement closes', start_at: at(6, 23, 59) }, planner_override: null, submissions: false, html_url: '/calendar?event_id=e1' });
  return items.sort((x, y) => new Date(x.plannable_date) - new Date(y.plannable_date));
}

// ---- discussions, announcements, pages, files, quizzes, modules, people --------------------
const discussions = {
  101: [
    { id: '7001', title: 'Discussion Quiz for this week', posted_at: ago(2 * D), last_reply_at: ago(20 * H), unread_count: 1, discussion_subentry_count: 1, read_state: 'unread', assignment: { id: '7001a', points_possible: 5, due_at: at(5, 23, 59) }, lock_at: at(6, 23, 59), message: '<p>Post one question you still have about continuity, then reply to a classmate.</p>' },
    { id: '7003', title: 'Is there any discussion happening this week?', posted_at: ago(3 * D), last_reply_at: ago(18 * H), unread_count: 23, discussion_subentry_count: 23, read_state: 'unread', message: '<p>Is there a discussion section this week or is it cancelled?</p>' },
    { id: '7004', title: 'Discussion and Quiz', posted_at: ago(4 * D), last_reply_at: ago(2 * D), unread_count: 0, discussion_subentry_count: 1, read_state: 'read', message: '<p>Where do I find the quiz for Dis01?</p>' },
    { id: '7005', title: 'Knewton Alta Lecture Discrepancy (Continuity, Symmetry, and One to One Functions)', posted_at: ago(5 * D), last_reply_at: ago(3 * D), unread_count: 0, discussion_subentry_count: 1, read_state: 'read', message: '<p>The Knewton section on symmetry uses a different definition than lecture.</p>', pinned: false },
  ],
  102: [{ id: '7002', title: 'Intro thread: say hello (ungraded)', posted_at: ago(6 * D), last_reply_at: ago(D), unread_count: 4, discussion_subentry_count: 12, read_state: 'unread', todo_date: at(1, 9, 0), message: '<p>Say hello and tell us why you are taking physics.</p>' }],
};
const announcements = {
  101: [
    { id: '8001', title: 'Prerequisite Skills Test', posted_at: ago(6 * D), read_state: 'unread', author: { display_name: 'Yue Lei' }, discussion_subentry_count: 3, unread_count: 1, message: '<p>Good morning everyone, the results from the Skills_Check test have been posted. Please review them before Friday.</p>' }, // (three comments under it, one unread)
    { id: '8002', title: 'Awesome opportunity for first-year students', posted_at: ago(15 * D), read_state: 'unread', author: { display_name: 'Yue Lei' }, message: '<p>Good morning everyone, I just learned about a wonderful opportunity for first-year students interested in research.</p>' },
    { id: '8003', title: 'Important: University Store Inclusive ACCESS Instructions', posted_at: ago(15 * D + 2 * H), read_state: 'read', author: { display_name: 'Campus Store' }, message: '<p>Dear students, at your instructor\'s request this course is participating in Inclusive ACCESS.</p>' },
    { id: '8004', title: 'Welcome to MATH 021', posted_at: ago(18 * D), read_state: 'read', author: { display_name: 'Yue Lei' }, message: '<p>Please read the Course Syllabus before our first lecture.</p>' },
  ],
  104: [{ id: '8005', title: 'Field site sign-ups', posted_at: ago(D), read_state: 'unread', author: { display_name: 'Ana Ruiz' }, message: '<p>Sign up for a field site by Friday.</p>' }],
};
const topicFull = (courseId, id) => {
  const t = [...(discussions[courseId] || []), ...(announcements[courseId] || [])].find((x) => x.id === String(id));
  // (as Canvas: a topic says whether it is an announcement — opened at its discussion_topics address, it is one all the same)
  const isAnn = (announcements[courseId] || []).includes(t);
  return t ? { ...t, html_url: `/courses/${courseId}/discussion_topics/${t.id}`, is_announcement: isAnn, locked: false, require_initial_post: !!t.require_initial_post, attachments: [] } : null;
};
const entries = new Map();
const viewFor = (topicId) => ({
  participants: [{ id: '8', display_name: 'Alan Aguilar', avatar_image_url: null }, { id: '9', display_name: 'Wail Ahmed', avatar_image_url: null }, { id: '7', display_name: 'Sam Student', avatar_image_url: null }],
  view: [{ id: 'e1', user_id: '8', created_at: ago(20 * H), message: '<p>Factory work pulled children out of the home, which changed who raised them.</p>', replies: [{ id: 'e2', user_id: '9', created_at: ago(10 * H), message: '<p>Agreed, and schooling laws followed.</p>', replies: [] }, { id: 'e3', user_id: '8', created_at: ago(6 * H), message: '', attachment: { id: 'att9', display_name: 'W8 Discussion Worksheet - More Newton’s Laws.pdf', filename: 'w8-worksheet.pdf', 'content-type': 'application/pdf', size: 184320, url: '/files/att9/download?download_frd=1' }, replies: [] }] }, ...(entries.get(topicId) || [])],
});
const pages = {
  101: [
    { url: 'course-information', title: 'Course Information', front_page: true, created_at: ago(18 * D), updated_at: ago(15 * D), last_edited_by: { display_name: 'Yue Lei' }, body: '<p><strong>Ask any question:</strong> use the <a href="/courses/101/discussion_topics">Discussions</a> page — please do not use “Ask your instructor a question.”</p><p><strong>Please read</strong> the <a href="/courses/101/files/f1">Course Syllabus</a> in Files → Course Information for all course policies, structure, materials and exam dates. A tentative schedule of lecture topics is in <a href="/courses/101/files/f2">Lecture schedule</a>.</p><p>Slides and worksheets used in lectures and discussion sections are under <a href="/courses/101/files">Files</a>. The textbook is a free online book on OpenStax, <em>Calculus Volume 1</em>. See <a href="https://example.edu/store">Knewton Alta</a> for access.</p><div style=\"background-color: #f0f0f0; padding: 16px;\"><h2>Welcome</h2><p class=\"bcv-t-onlight\">Read the syllabus before Module 1.</p></div>' },
    { url: 'chapter-4-notes', title: 'Chapter 4 notes', front_page: false, created_at: ago(5 * D), updated_at: ago(2 * D), last_edited_by: { display_name: 'Yue Lei' }, body: '<h2>Continuity</h2><p>A function is continuous at a point when the limit equals the value.</p><ul><li>Removable discontinuity</li><li>Jump discontinuity</li></ul><p>The video below walks through a jump. <iframe style="width: 320px; height: 240px; display: inline-block;" title="Video player for jump.mp4" data-media-type="video" src="/media_objects_iframe/m-jump?type=video" allowfullscreen="allowfullscreen" allow="fullscreen" data-media-id="m-jump"></iframe></p>' }, // (a video as Canvas's editor writes it: an iframe sized in its style, inline in the paragraph)
  ],
  // a front page built like a program's template: a row of dark buttons along the top (styled by the school's
  // stylesheet, which writes its rules for Canvas's rich-content wrapper, .user_content) and a second row on
  // Canvas's own grid with Canvas's primary buttons; then a plain link in the text
  103: [{ url: 'lab-safety', title: 'Lab safety', front_page: true, created_at: ago(20 * D), updated_at: ago(19 * D), body: '<div class="scout-nav"><a class="scout-btn" href="/courses/103/pages/lab-safety">About Your Course</a><a class="scout-btn" href="/courses/103/pages/lab-safety">Meet Your Teacher</a><a class="scout-btn" href="/courses/103/pages/lab-safety">Calendar</a><a class="scout-btn" href="/courses/103/pages/lab-safety">Pacing Guide</a></div><div class="grid-row"><div class="col-xs-6"><a class="btn btn-primary" href="/courses/103/pages/lab-safety">Student Support</a></div><div class="col-xs-6"><a class="btn btn-primary" href="/courses/103/pages/lab-safety">Tech Support</a></div></div><p>Goggles on at all times. Read the <a class="bcv-t-plainlink" href="/courses/103/files">lab manual</a> first.</p><div class="scout-about"><h3 class="scout-about__title">About Me</h3><p class="bcv-t-aboutp">Hello, I am Ms. Okafor. Understanding how the universe works is a lifelong curiosity for me.</p></div>' }],
};
const folders = {
  'r101': { id: 'r101', name: 'course files', full_name: 'course files', context_id: '101', parent_folder_id: null, updated_at: ago(15 * D) },
  'f101a': { id: 'f101a', name: 'Course Information', full_name: 'course files/Course Information', context_id: '101', parent_folder_id: 'r101', updated_at: ago(15 * D) },
  'f101b': { id: 'f101b', name: 'Discussion Worksheets', full_name: 'course files/Discussion Worksheets', context_id: '101', parent_folder_id: 'r101', updated_at: ago(3 * D) },
  'f101c': { id: 'f101c', name: 'Group Projects', full_name: 'course files/Group Projects', context_id: '101', parent_folder_id: 'r101', updated_at: ago(9 * D), created_at: ago(9 * D) },
};
const files = {
  r101: [
    { id: 'f2', display_name: 'math21-F26 planned lecture schedule.xlsx', filename: 'schedule.xlsx', 'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', size: 49152, updated_at: ago(15 * D), url: '/files/f2/download' },
    { id: 'f1', display_name: 'Course Syllabus.pdf', filename: 'syllabus.pdf', 'content-type': 'application/pdf', size: 217088, updated_at: ago(18 * D), url: '/files/f1/download' },
    { id: 'f5', display_name: 'Lecture 3 whiteboard.png', filename: 'whiteboard.png', 'content-type': 'image/png', size: 302011, updated_at: ago(12 * D), url: '/files/f5/download?download_frd=1&verifier=abc', thumbnail_url: '/images/thumbnails/f5/abc' },
    { id: 'f6', display_name: 'reading-list.txt', filename: 'reading-list.txt', 'content-type': 'text/plain', size: 412, updated_at: ago(11 * D), url: '/files/f6/download?download_frd=1&verifier=def' },
  ],
  f101a: [{ id: 'f3', display_name: 'Resources_Policy.pdf', filename: 'Resources_Policy.pdf', 'content-type': 'application/pdf', size: 130000, updated_at: ago(16 * D), url: '/files/f3/download' }],
  f101b: [{ id: 'f4', display_name: 'Dis01 worksheet.pdf', filename: 'dis01.pdf', 'content-type': 'application/pdf', size: 80000, updated_at: ago(3 * D), url: '/files/f4/download' }],
  f101c: [],
};
const quizzes = (courseId) => allAssignments(courseId).filter((a) => a.is_quiz_assignment).map((a, i) => ({ id: a.quiz_id, title: a.name, due_at: a.due_at, points_possible: a.points_possible, question_count: (mockConfig.richQuestions ? 7 : 4) + (mockConfig.moreTypes ? 2 : 0) + (mockConfig.typedBlanks ? 1 : 0), quiz_type: a.quiz_survey || (a.name === 'Skills_Check' ? 'practice_quiz' : 'assignment'), time_limit: 20, allowed_attempts: mockConfig.richQuestions ? 5 : 1, description: `<p>${a.name}: four questions on the pre-lecture reading.</p>`, html_url: `/courses/${courseId}/quizzes/${a.quiz_id}`, locked_for_user: false, assignment_id: a.id, one_question_at_a_time: a.name === 'Lec07-PreQuiz', cant_go_back: a.name === 'Lec07-PreQuiz', hide_results: null, show_correct_answers: true, shuffle_answers: false, has_access_code: !!a.quiz_access_code && !a.quiz_code_hidden, ip_filter: a.quiz_ip_filter || null, require_lockdown_browser: !!a.quiz_lockdown }));

// ---- quiz attempts (stateful, like Canvas's quiz submission API) --------------------------
// quiz 9001 was taken once: q1 right, q2 wrong (17.68 m), q3 right, q4 right = 13 of 16
const quizSubs = new Map([['9001', [{ id: 'qs1', quiz_id: '9001', attempt: 1, score: 13, kept_score: 13, started_at: at(-14, 15, 30), finished_at: at(-14, 15, 52), workflow_state: 'complete', validation_token: 'tok-1', state: { 90011: { answer: 900111 }, 90012: { answer: 900124 }, 90013: { answer: [900131, 900133] }, 90014: { answer: 3.15 }, 90015: { answer: [{ answer_id: 900151, match_id: 0 }, { answer_id: 900152, match_id: 902 }] }, 90016: { answer: { rate: 900161, what: 900163 } }, 90017: { answer: '<p>Pros:&nbsp;</p>\n<ul>\n<li>Ability to work together</li>\n<li>Divide and conquer assignments/group work&nbsp;</li>\n<li>Ideate together &amp; create better ideas.&nbsp;</li>\n</ul>\n<p>Cons</p>\n<ul>\n<li>Unreliable group mates cause a more stressful workload</li>\n<li>Have to set times to meet up outside of class&nbsp;</li>\n</ul>' } } }]]]); // (the essay, the way Canvas's editor keeps one, counts only when the rich set is on)
const quizQuestionBank = (quizId) => {
  const mc = (n, text, opts, extra = {}) => ({ id: `${quizId}${n}`, position: n, question_name: `Question ${n}`, question_type: 'multiple_choice_question', question_text: `<p>${text}</p>`, points_possible: 4, answers: opts.map((t, i) => ({ id: Number(`${quizId}${n}${i + 1}`), text: t, html: '', weight: i === 0 ? 100 : 0 })), ...extra });
  return [
    // instructor feedback the way Canvas stores it: neutral (always), or one comment per outcome; equations are Canvas's own images
    mc(1, 'What is the velocity at t = 5?', ['-3.15 m/s', '-2 m/s', '0 m/s', '1.37 m/s', 'None of the above'], { neutral_comments_html: '<p><img class="equation_image" title="v(5)=\\frac{dx}{dt}=0" src="/equation_images/v(5)%3D%5Cfrac%7Bdx%7D%7Bdt%7D%3D0" alt="v(5)=\\frac{dx}{dt}=0"> The position curve is flat at t = 5, so the slope — and the velocity — is zero.</p>' }),
    // (quizMedia, test-only: question 2 as Canvas's editor writes one with a video and a table in it)
    mc(2, mockConfig.quizMedia ? 'The video below shows the cart\'s run.</p><p><iframe style="width: 320px; height: 240px; display: inline-block;" title="Video player for cart.mp4" data-media-type="video" src="/media_objects_iframe/m-cart?type=video" allowfullscreen="allowfullscreen" allow="fullscreen" data-media-id="m-cart"></iframe></p><table border="1" style="border-collapse: collapse;"><tbody><tr><th>t (s)</th><th>x (m)</th></tr><tr><td>0</td><td>1.2</td></tr><tr><td>5</td><td>18.9</td></tr></tbody></table><p>What is the displacement between t = 0 and t = 5?' : 'What is the displacement between t = 0 and t = 5?', ['-3.15 m', '-2 m', '0 m', '17.68 m', 'None of the above'], { correct_comments_html: '<p>Area under the velocity curve over the first five seconds.</p>', incorrect_comments_html: '<p>17.68 m is the position reading at t = 5, not the change. Displacement is the area under the velocity curve over the interval.</p>' }),
    // answers that are nothing but a formula: Canvas leaves answer_text empty and holds the equation
    // as its own image, with the LaTeX on the tag (question 3 of the real quiz this mirrors)
    { id: `${quizId}3`, position: 3, question_name: 'Question 3', question_type: 'multiple_answers_question', question_text: '<p>Which of these are vector quantities, such as <img class=\"equation_image\" title=\"\\vec{v}\" src=\"/equation_images/%5Cvec%7Bv%7D\" alt=\"LaTeX: \\vec{v}\" data-equation-content=\"\\vec{v}\"><span class=\"hidden-readable\"><math xmlns=\"http://www.w3.org/1998/Math/MathML\"><mover><mi>v</mi><mo stretchy=\"false\">→</mo></mover></math></span>?</p>', points_possible: 4, answers: [{ id: Number(`${quizId}31`), text: '', html: '<p><img class=\"equation_image\" title=\"\\vec{v}\" src=\"/equation_images/%5Cvec%7Bv%7D\" alt=\"LaTeX: \\vec{v}\" data-equation-content=\"\\vec{v}\"><span class=\"hidden-readable\"><math xmlns=\"http://www.w3.org/1998/Math/MathML\"><mover><mi>v</mi><mo stretchy=\"false\">→</mo></mover></math></span></p>', weight: 100 }, { id: Number(`${quizId}32`), text: 'Speed', html: '', weight: 0 }, { id: Number(`${quizId}33`), text: '', html: '<p><img class=\"equation_image\" title=\"\\vec{a}=\\frac{d\\vec{v}}{dt}\" src=\"/equation_images/%5Cvec%7Ba%7D\" alt=\"LaTeX: \\vec{a}=\\frac{d\\vec{v}}{dt}\" data-equation-content=\"\\vec{a}=\\frac{d\\vec{v}}{dt}\"><span class=\"hidden-readable\"><math xmlns=\"http://www.w3.org/1998/Math/MathML\"><mover><mi>a</mi><mo stretchy=\"false\">→</mo></mover><mo>=</mo><mfrac><mrow><mi>d</mi><mover><mi>v</mi><mo stretchy=\"false\">→</mo></mover></mrow><mrow><mi>d</mi><mi>t</mi></mrow></mfrac></math></span></p>', weight: 100 }] },
    // Canvas's own shapes for these: matching carries its right-hand list in `matches`, and the blank
    // kinds tag every answer with the blank it belongs to. Test-only, so every other count stands.
    ...(mockConfig.richQuestions ? [{ id: `${quizId}5`, position: 5, question_name: 'Question 5', question_type: 'matching_question', question_text: '<p>Match each reading to what it measures.</p>', points_possible: 3,
      answers: [
        { id: Number(`${quizId}51`), text: '9.8', match_id: 0 }, // (0 on purpose: the id that is falsy, which the sending used to turn back into a string)
        { id: Number(`${quizId}52`), text: '3.0 × 10⁸', match_id: 902 },
        { id: Number(`${quizId}53`), text: '6.67 × 10⁻¹¹', match_id: 903 },
      ],
      matches: [{ match_id: 0, text: 'Acceleration due to gravity' }, { match_id: 902, text: 'Speed of light' }, { match_id: 903, text: 'Gravitational constant' }] },
    { id: `${quizId}6`, position: 6, question_name: 'Question 6', question_type: 'multiple_dropdowns_question', question_text: '<p>Velocity is the [rate] of [what] with respect to time.</p>', points_possible: 2,
      answers: [
        { id: Number(`${quizId}61`), text: 'rate of change', blank_id: 'rate', weight: 100 },
        { id: Number(`${quizId}62`), text: 'total amount', blank_id: 'rate', weight: 0 },
        { id: Number(`${quizId}63`), text: 'position', blank_id: 'what', weight: 100 },
        { id: Number(`${quizId}64`), text: 'mass', blank_id: 'what', weight: 0 },
      ] },
    // an essay: Canvas keeps the answer as the editor's HTML (paragraphs, lists), which is what comes back
    { id: `${quizId}7`, position: 7, question_name: 'Question 7', question_type: 'essay_question', question_text: '<p>What are the pros and cons of group work?</p>', points_possible: 2, answers: [] }] : []),
    // (typedBlanks, test-only; 2.99.149, SR-MWITRPSK-SFHL) blanks typed into, as a real one was written: its answers
    // listed word2's first (Canvas lists a blank each in that order, the sentence's own the other way round), and none of
    // them handed to the student (censor)
    ...(mockConfig.typedBlanks ? [{ id: `${quizId}20`, position: 20, question_name: 'Question 20', question_type: 'fill_in_multiple_blanks_question', question_text: '<p>Faint edges sharpen as neurons in your [word1] begin to fire. This is [word2] in your visual cortex filling in missing edges.</p>', points_possible: 0.5,
      answers: [
        { id: Number(`${quizId}201`), text: 'v2', blank_id: 'word2', weight: 100 },
        { id: Number(`${quizId}202`), text: 'V2', blank_id: 'word2', weight: 100 },
        { id: Number(`${quizId}203`), text: 'V1', blank_id: 'word1', weight: 100 },
        { id: Number(`${quizId}204`), text: 'primary visual cortex', blank_id: 'word1', weight: 100 },
      ] }] : []),
    // (moreTypes, test-only) a formula question — its variables already put in the text for this student, as Canvas does — and a file to hand in
    ...(mockConfig.moreTypes ? [
      { id: `${quizId}8`, position: 8, question_name: 'Question 8', question_type: 'calculated_question', question_text: '<p>A cart travels 12 m in 4 s. What is its speed in m/s?</p>', points_possible: 2, answer_tolerance: 0.05, formula_decimal_places: 1, variables: [{ name: 'd', min: 10, max: 20, scale: 0 }, { name: 't', min: 2, max: 5, scale: 0 }], formulas: [{ formula: 'd/t' }], answers: [{ id: Number(`${quizId}81`), variables: [{ name: 'd', value: 12 }, { name: 't', value: 4 }], answer: 3 }] },
      { id: `${quizId}9`, position: 9, question_name: 'Question 9', question_type: 'file_upload_question', question_text: '<p>Upload your lab sheet.</p>', points_possible: 2, answers: [] },
    ] : []),
    { id: `${quizId}4`, position: 4, question_name: 'Question 4', question_type: 'numerical_question', question_text: '<p>At what time (in seconds) is the object momentarily at rest? See the <a href="/courses/101/pages/chapter-4-notes">chapter 4 notes</a>.</p>', points_possible: 5, answers: [{ id: Number(`${quizId}41`), text: '3.15', weight: 100, exact: 3.15 }], neutral_comments: 'Only one root in the interval: v(t) = 0 at t = 3.15 s.' },
  ];
};
const gradeQuestion = (q, a) => {
  if (a === null || a === undefined || a === '') return false;
  if (q.question_type === 'essay_question') return String(a).replace(/<[^>]+>/g, '').trim().length > 0; // (anything written earns the points here)
  if (q.question_type === 'numerical_question') return Number(a) === q.answers[0].exact;
  if (q.question_type === 'calculated_question') return Math.abs(Number(a) - q.answers[0].answer) <= (q.answer_tolerance || 0);
  if (q.question_type === 'file_upload_question') return false; // (marked by hand: nothing earned until then)
  // matching: every left-hand value set against the match it was written with
  if (q.question_type === 'matching_question') {
    const want = new Map(q.answers.map((x) => [String(x.id), String(x.match_id)]));
    const got = new Map((Array.isArray(a) ? a : []).map((p2) => [String(p2.answer_id), String(p2.match_id)]));
    return want.size === got.size && [...want].every(([k, v]) => got.get(k) === v);
  }
  // a blank each: the option Canvas weights 100 for that blank, or the text it holds
  if (q.question_type === 'multiple_dropdowns_question' || q.question_type === 'fill_in_multiple_blanks_question') {
    const blanks = [...new Set(q.answers.map((x) => x.blank_id))];
    const held = a && typeof a === 'object' && !Array.isArray(a) ? a : {};
    return blanks.every((b) => {
      const right = q.answers.filter((x) => x.blank_id === b && x.weight === 100);
      return right.some((x) => String(held[b]) === String(q.question_type === 'multiple_dropdowns_question' ? x.id : x.text));
    });
  }
  const right = q.answers.filter((x) => x.weight === 100).map((x) => String(x.id)).sort();
  const picked = (Array.isArray(a) ? a : [a]).map(String).sort();
  return picked.join() === right.join();
};
const pubSub = ({ state, read, ...s }) => s;
// the student's answer the way Canvas's graded history records it (answer_id / answer_<id> flags / text)
const histFields = (q, a) => {
  // matching: answer_<id> holds the match each left-hand value was set to ('' where none); the blank
  // kinds: answer_for_<blank> the value (a dropdown's answer id), and answer_id_for_<blank> a dropdown's id
  if (q.question_type === 'matching_question') {
    const got = new Map((Array.isArray(a) ? a : []).map((p2) => [String(p2.answer_id), p2.match_id]));
    return Object.fromEntries(q.answers.map((x) => [`answer_${x.id}`, got.has(String(x.id)) && got.get(String(x.id)) !== null ? String(got.get(String(x.id))) : '']));
  }
  if (BLANK_KINDS.has(q.question_type)) {
    const held = a && typeof a === 'object' && !Array.isArray(a) ? a : {};
    const drops = q.question_type === 'multiple_dropdowns_question';
    return Object.fromEntries([...new Set(q.answers.map((x) => x.blank_id))].flatMap((bl) => [[`answer_for_${bl}`, held[bl] === undefined || held[bl] === null ? '' : String(held[bl])], ...(drops ? [[`answer_id_for_${bl}`, held[bl] === undefined || held[bl] === null ? null : Number(held[bl])]] : [])]));
  }
  if (a === null || a === undefined || a === '') return {};
  if (q.question_type === 'multiple_answers_question') return Object.fromEntries((Array.isArray(a) ? a : [a]).map((id) => [`answer_${id}`, '1']));
  if (q.question_type === 'numerical_question' || q.question_type === 'calculated_question') return { text: String(a) };
  if (q.question_type === 'file_upload_question') return { attachment_ids: (Array.isArray(a) ? a : [a]).map(String) };
  return { answer_id: a, text: String(a) };
};
const findSub = (id) => [...quizSubs.values()].flat().find((s) => s.id === id) || null;
// the access code an attempt's quiz wants, if any (the config can change it under a running attempt); refused the way Canvas refuses
const codeOf = (s) => (s && s.course_id ? (mockConfig.quizCode?.[s.quiz_id] || allAssignments(s.course_id).find((x) => x.quiz_id === s.quiz_id)?.quiz_access_code || null) : null);
const codeRefused = (s, body) => { const need = codeOf(s); return need && (body || {}).access_code !== need ? { __status: 403, errors: [{ message: 'invalid access code' }] } : null; };
// ---- the kinds with a blank each, the way Canvas serves them -----------------------------------
// Canvas does not hand these over as the teacher wrote them. The field is rendered into the
// sentence, where the blank is, both in its own page and in the question the API gives back — and
// the field is NOT named after the blank: the name carries a hash of it (Canvas uses MD5; any hash
// does here, the point being that the name is not the blank). So the only thing that says which
// blank a dropdown belongs to is the set of answers it offers, which is what the interface reads.
const BLANK_KINDS = new Set(['multiple_dropdowns_question', 'fill_in_multiple_blanks_question']);
// (2.99.149) Canvas's own: md5("dropdown,<blank>,instructure-key") (canvas-lms AssessmentQuestion.variable_id). MD5 written out
// (RFC 1321) rather than node:crypto's, as the test school runs this mock in the iPhone app (make-test-school.mjs).
const md5 = (() => {
  const K = Array.from({ length: 64 }, (_, i) => Math.floor(Math.abs(Math.sin(i + 1)) * 2 ** 32) | 0);
  const S = [7, 12, 17, 22, 5, 9, 14, 20, 4, 11, 16, 23, 6, 10, 15, 21];
  return (str) => {
    const bytes = new TextEncoder().encode(str);
    const n = ((bytes.length + 8) >>> 6) + 1;
    const w = new Int32Array(n * 16);
    for (let i = 0; i < bytes.length; i++) w[i >> 2] |= bytes[i] << ((i % 4) * 8);
    w[bytes.length >> 2] |= 0x80 << ((bytes.length % 4) * 8);
    w[n * 16 - 2] = bytes.length * 8;
    let a0 = 0x67452301, b0 = 0xefcdab89 | 0, c0 = 0x98badcfe | 0, d0 = 0x10325476;
    for (let blk = 0; blk < w.length; blk += 16) {
      let a = a0, b = b0, c = c0, d = d0;
      for (let i = 0; i < 64; i++) {
        let f, g;
        if (i < 16) { f = (b & c) | (~b & d); g = i; } else if (i < 32) { f = (d & b) | (~d & c); g = (5 * i + 1) % 16; } else if (i < 48) { f = b ^ c ^ d; g = (3 * i + 5) % 16; } else { f = c ^ (b | ~d); g = (7 * i) % 16; }
        const x = (a + f + K[i] + w[blk + g]) | 0;
        const sh = S[(i >> 4) * 4 + (i % 4)];
        a = d; d = c; c = b;
        b = (b + ((x << sh) | (x >>> (32 - sh)))) | 0;
      }
      a0 = (a0 + a) | 0; b0 = (b0 + b) | 0; c0 = (c0 + c) | 0; d0 = (d0 + d) | 0;
    }
    return [a0, b0, c0, d0].map((v) => [0, 8, 16, 24].map((k) => ((v >>> k) & 0xff).toString(16).padStart(2, '0')).join('')).join('');
  };
})();
const blankTag = (b) => md5(`dropdown,${b},instructure-key`);
const blankFields = (q, held = {}) => {
  if (!BLANK_KINDS.has(q.question_type)) return q.question_text;
  const drops = q.question_type === 'multiple_dropdowns_question';
  return q.question_text.replace(/\[([^\]\s]+)\]/g, (m, b) => {
    const mine = q.answers.filter((a) => String(a.blank_id) === b);
    if (!mine.length) return m;
    const name = `question_${q.id}_${blankTag(b)}`;
    return drops
      ? `<select class="question_input" name="${name}"><option value="">[ Select ]</option>${mine.map((a) => `<option value="${a.id}"${String(held[b]) === String(a.id) ? ' selected' : ''}>${a.text}</option>`).join('')}</select>`
      : `<input type="text" class="question_input" name="${name}" value="${held[b] ?? ''}" />`;
  });
};
/** A blank answer keyed by the hashed name back to the blank it fills, the way Canvas reads its own form. */
const unhash = (q, answer) => {
  if (!BLANK_KINDS.has(q?.question_type) || !answer || typeof answer !== 'object' || Array.isArray(answer)) return answer;
  const byTag = new Map([...new Set(q.answers.map((a) => a.blank_id))].map((b) => [blankTag(b), b]));
  return Object.fromEntries(Object.entries(answer).map(([k, v]) => [byTag.get(k) || k, v]));
};
/** An answer as Canvas's questions endpoint hands it back (AnswerSerializers#deserialize, full: true):
 *  a matching answer lists every left-hand value, its ids as strings and a null match where none is
 *  picked yet; a blank kind lists every blank, null where it is empty. Only what was picked is kept. */
// (a finished attempt's matching and blank answers come back from this endpoint as rows and blanks
// with nothing in them: the graded history is where they are — as a real attempt showed)
const canvasAnswer = (q, a) => {
  if (q.question_type === 'matching_question') {
    const got = new Map((Array.isArray(a) ? a : []).map((p2) => [String(p2.answer_id), p2.match_id]));
    return q.answers.map((x) => ({ answer_id: String(x.id), match_id: got.get(String(x.id)) === undefined || got.get(String(x.id)) === null ? null : String(got.get(String(x.id))) }));
  }
  if (BLANK_KINDS.has(q.question_type)) {
    const held = a && typeof a === 'object' && !Array.isArray(a) ? a : {};
    return Object.fromEntries([...new Set(q.answers.map((x) => x.blank_id))].map((b) => [b, held[b] === undefined || held[b] === null || held[b] === '' ? null : String(held[b])]));
  }
  return a ?? null;
};
// what Canvas's question API hands a student (Api::V1::QuizQuestion#censor) — always, a finished attempt
// included: no points, no answer weights, no comments; answers only for the kinds that need them to be
// answered, each only its id, words and blank. The rest is on its results page (historyPage).
const CENSOR_KEEP = new Set(['id', 'position', 'quiz_group_id', 'quiz_id', 'assessment_question_id', 'question_name', 'question_type', 'question_text', 'answers', 'matches', 'formulas', 'variables', 'answer_tolerance', 'formula_decimal_places']);
const CENSOR_ANSWERS = new Set(['multiple_choice_question', 'true_false_question', 'multiple_answers_question', 'matching_question', 'multiple_dropdowns_question', 'calculated_question']);
const censor = (q) => {
  const out = Object.fromEntries(Object.entries(q).filter(([k]) => CENSOR_KEEP.has(k)));
  if (!CENSOR_ANSWERS.has(q.question_type)) delete out.answers;
  else out.answers = (q.answers || []).map((a) => Object.fromEntries(Object.entries(a).filter(([k]) => ['id', 'text', 'html', 'blank_id', 'variables'].includes(k))));
  return out;
};
// test-only (staleFlag): the right/wrong flag Canvas kept from before a regrade — every answer flagged
// wrong, its points as graded (a right one's full)
const flagOf = (q, answer) => (mockConfig.staleFlag ? false : gradeQuestion(q, answer));
const subQuestions = (s) => {
  const done = s.workflow_state === 'complete';
  const bank = quizQuestionBank(s.quiz_id);
  return {
    // like Canvas: `correct`, answer weights and the question comments only appear once the attempt is complete
    quiz_submission_questions: bank.map((q) => ({ id: q.id, position: q.position, flagged: !!s.state[q.id]?.flagged, answer: canvasAnswer(q, done && (q.question_type === 'matching_question' || BLANK_KINDS.has(q.question_type)) ? null : s.state[q.id]?.answer), ...(done ? { correct: flagOf(q, s.state[q.id]?.answer) } : {}) })),
    quiz_questions: bank.map((q) => ({ ...censor(q), question_text: blankFields(q) })), // (the fields rendered in, with nothing picked: Canvas's own page sets those with a script of its own)
  };
};
const modules = {
  102: [
    { id: 'm1', name: 'Week 1: Kinematics', state: 'completed', position: 1, items: [{ id: 'i1', type: 'Page', title: 'Big picture', html_url: '/courses/102/pages/big-picture', completion_requirement: { type: 'must_view', completed: true } }, { id: 'i2', type: 'Assignment', title: 'Lab 1 report', html_url: '/courses/102/assignments/2001', content_details: { due_at: at(-7, 23, 59), points_possible: 20 }, completion_requirement: { type: 'must_submit', completed: true } }] },
    { id: 'm2', name: 'Week 2: Forces', state: 'started', position: 2, require_sequential_progress: true, items: [{ id: 'i3', type: 'SubHeader', title: 'Before class' }, { id: 'i4', type: 'Page', title: 'Newton’s laws', html_url: '/courses/102/pages/newtons-laws', indent: 1, completion_requirement: { type: 'must_view', completed: true } }, { id: 'i5', type: 'Assignment', title: 'W2 HW', html_url: '/courses/102/assignments/2002', indent: 1, content_details: { due_at: at(-1, 23, 59), points_possible: 15 }, completion_requirement: { type: 'must_submit', completed: false } }, { id: 'i6', type: 'ExternalUrl', title: 'PhET simulation', external_url: `http://localhost:${simPort}/sim`, html_url: `http://localhost:${simPort}/sim` /* a site of somebody else's, on an origin of its own: the suite answers for it */ }, { id: 'i8', type: 'ExternalTool', title: 'Mastering Physics', external_url: 'https://session.masteringphysics.com/lti/launch', html_url: '/courses/102/modules/items/i8' /* a publisher's tool placed in the module, on the publisher's own address: Canvas launches it */ }] },
    { id: 'm3', name: 'Week 3: Energy', state: 'locked', position: 3, unlock_at: at(5, 8, 0), prerequisite_module_ids: ['m2'], items: [] }, // (locked behind Week 2, as Canvas says it)
    // built last, due first: the one module whose course order and date order disagree
    { id: 'm4', name: 'Week 0: Orientation', state: 'completed', position: 4, items: [{ id: 'i7', type: 'Assignment', title: 'Safety quiz', html_url: '/courses/102/assignments/2001', content_details: { due_at: at(-21, 23, 59), points_possible: 5 } }] },
  ],
  101: [{ id: 'm11', name: 'Unit 1: Functions', state: 'started', position: 1, items: [{ id: 'i11', type: 'Page', title: 'Course Information', html_url: '/courses/101/pages/course-information' }, { id: 'i14', type: 'Page', page_url: 'chapter-4-notes', title: 'Chapter 4 notes', html_url: '/courses/101/pages/chapter-4-notes', completion_requirement: { type: 'must_mark_done', completed: false } },{ id: 'i12', type: 'Quiz', title: 'Lec06-PreQuiz', html_url: '/courses/101/quizzes/9011', content_details: { due_at: at(1, 10, 30), points_possible: 17 }, completion_requirement: { type: 'min_score', min_score: 12, completed: false } },
    // an assignment with nothing to hand in: the module asks for a mark instead, as Canvas's "Mark as done"
    { id: 'i13', type: 'Assignment', content_id: '1003', title: 'Dis00', html_url: '/courses/101/assignments/1003', completion_requirement: { type: 'must_mark_done', completed: false } },
    // (modules-file) a worksheet under its own sub-heading, as Canvas lists a module's files: the Mac and Windows open it by its id, as the Files screen does
    { id: 'i15', type: 'SubHeader', title: 'Worksheets' }, { id: 'i16', type: 'File', content_id: 'f4', title: 'Dis01 worksheet.pdf', html_url: '/courses/101/files/f4', indent: 1, content_details: { locked_for_user: false } }] }],
  // a graded discussion sits in its module as the topic, not as its assignment: the sequence asked for
  // the assignment names nothing, as Canvas's does, and the item is found through the modules instead
  105: [{ id: 'm51', name: 'Journals', state: 'started', position: 1, items: [{ id: 'i51', type: 'Discussion', content_id: '7503', title: 'Journal #2', html_url: '/courses/105/discussion_topics/7503', completion_requirement: { type: 'must_mark_done', completed: false } }] }],
  // (Mac 1.3.79, Windows 0.3.1) Macmillan Learning placed in a module too: the same tool (content_id 31) as CHEM's assignments
  106: [{ id: 'm61', name: 'Week 7: Thermochemistry', state: 'unlocked', position: 1, items: [{ id: 'i61', type: 'ExternalTool', content_id: 31, title: 'W7 Pre-lecture: Enthalpy', external_url: 'https://lmslink.bfwpub.com/lms/launch?item=w7-pre', html_url: '/courses/106/modules/items/i61' }] }],
};
/** Canvas's module_item_sequence: the module item an asset is, and the items either side of it. */
function moduleItemSequence(courseId, assetType, assetId) {
  const flat = (modules[courseId] || []).flatMap((mod) => (mod.items || []).filter((it) => it.type !== 'SubHeader').map((it) => ({ ...it, module_id: mod.id })));
  // (asked for a module item itself, asset_type=ModuleItem, as Canvas answers it: the item, by its own id)
  const re = new RegExp(`/${{ Assignment: 'assignments', Quiz: 'quizzes', Page: 'pages', Discussion: 'discussion_topics', File: 'files' }[assetType] || assetType}/${assetId}$`);
  const i = assetType === 'ModuleItem' ? flat.findIndex((it) => String(it.id) === String(assetId)) : flat.findIndex((it) => it.type === assetType && re.test(it.html_url || ''));
  if (i < 0) return { items: [], modules: [] };
  // test-only: a live Canvas can answer the sequence with the items bare of their completion requirement
  const bare = (it) => { if (!it || !mockConfig.bareSequence) return it || null; const { completion_requirement, ...rest } = it; return rest; };
  return { items: [{ prev: bare(flat[i - 1]), current: bare(flat[i]), next: bare(flat[i + 1]) }], modules: (modules[courseId] || []).map((m) => ({ id: m.id, name: m.name })) };
}
const setItemDone = (courseId, mid, iid, done) => {
  const it = (modules[courseId] || []).find((m) => m.id === mid)?.items.find((x) => x.id === iid);
  if (!it || it.completion_requirement?.type !== 'must_mark_done') return null;
  it.completion_requirement.completed = done;
  return { ...it, module_id: mid };
};
const people = (courseId) => [
  ['u1', 'Victor Adinna', null, 'Discussion-32D · Lecture-30', 'StudentEnrollment'], ['u2', 'Alan Aguilar', 'He/Him/His', 'Discussion-24D · Lecture-20', 'StudentEnrollment'], ['u3', 'Wail Ahmed', null, 'Discussion-22D · Lecture-20', 'StudentEnrollment'],
  ['u4', 'Alejandro Alarcon', 'He/Him/His', 'Discussion-32D · Lecture-30', 'StudentEnrollment'], ['u5', 'alyssa/landon alvarado', 'She/They', 'Discussion-33D · Lecture-30', 'StudentEnrollment'], ['u6', 'Salvador Alvarez Madriz', null, 'Discussion-21D · Lecture-20', 'StudentEnrollment'],
  [`t${courseId}`, courseById(courseId).teacher, null, 'Lecture-20 · Lecture-30', 'TeacherEnrollment'],
].map(([id, name, pronouns, secs, type]) => ({ id, name, sortable_name: name, pronouns, avatar_url: null, enrollments: secs.split(' · ').map((s, i) => ({ type, course_section_id: `sec-${courseId}-${s}`, enrollment_state: 'active', id: `${id}-${i}` })) }));
const sections = (courseId) => [...new Set(people(courseId).flatMap((u) => u.enrollments.map((e) => e.course_section_id)))].map((id) => ({ id, name: id.replace(`sec-${courseId}-`, '') }));

// ---- inbox ----------------------------------------------------------------------------------
const conversations = [
  // like Canvas's list: message_count, and `properties` naming what the messages carry (attachments, media_objects)
  { id: 'c1', subject: 'No submission for Acknowledge the UC Merced Student Attestation', workflow_state: 'unread', last_message: 'Hello Bobcat! You are receiving this message because our records show no submission yet.', last_message_at: ago(9 * D), starred: false, message_count: 1, properties: ['attachments'], context_name: 'Academic Success Resource Site (2026-27)', context_code: 'course_201', participants: [{ id: '20', name: 'Halley Smith' }, { id: '7', name: 'Sam Student' }], messages: [{ id: 'm1', author_id: '20', created_at: ago(9 * D), body: 'Hello Bobcat!\n\nYou are receiving this message because our records show no submission for the Student Attestation. Please complete it by Friday.', attachments: [{ id: 'att1', display_name: 'Attestation instructions.pdf', filename: 'attestation.pdf', 'content-type': 'application/pdf', size: 20480, url: '/files/att1/download?download_frd=1' }] }] },
  // the teacher's answer carries a voice note and the student's question forwarded along with it
  { id: 'c2', subject: 'Office hours this week', workflow_state: 'read', last_message: 'Office hours move to Thursday 2–4pm this week only.', last_message_at: ago(2 * D), starred: true, message_count: 2, properties: ['media_objects'], context_name: 'F26-MATH 021 20', context_code: 'course_101', participants: [{ id: 't101', name: 'Yue Lei' }, { id: '7', name: 'Sam Student' }], messages: [
    { id: 'm2', author_id: 't101', created_at: ago(2 * D), body: 'Office hours move to Thursday 2–4pm this week only.', media_comment: { media_id: 'm-c2', media_type: 'audio', content_type: 'audio/mp4', display_name: 'Voice note on office hours', url: '/media_objects/m-c2/audio.mp4' }, forwarded_messages: [{ id: 'fm1', author_id: '7', created_at: ago(3 * D), body: 'Would Thursday work for office hours this week? I have a lab on Wednesday.' }] },
    { id: 'm2a', author_id: '7', created_at: ago(3 * D), body: 'Would Thursday work for office hours this week? I have a lab on Wednesday.' },
  ] },
];

// ---- HTML pages -------------------------------------------------------------------------------
// Canvas's flash banners, on a page asked for with ?mockflash=1 (set for the one answer that draws it, below): an error
// already in the jQuery holder as the page arrives — the way Canvas's front end puts up a notice the page brought —
// and, a moment after the page has loaded, its planner's alert under the Dashboard as InstUI draws one: the holder
// made at the end of <body> and pinned over everything, the alert drawn into its box a beat after the box arrives,
// and its words read out through the live region (FlashAlert.jsx).
let flashNow = false;
const FLASH_ERROR = "Oops! The last request didn't work out.";
const FLASH_PLANNER = 'Nothing planned today. Selecting most recent item.';
const flashScript = () => `<script>setTimeout(function () {
  var holder = document.getElementById('flashalert_message_holder');
  if (!holder) { holder = document.createElement('div'); holder.id = 'flashalert_message_holder'; holder.className = 'clickthrough-container'; holder.setAttribute('style', 'position: fixed; top: 0; left: 0; width: 100%; z-index: 100000;'); document.body.appendChild(holder); }
  var box = document.createElement('div');
  box.setAttribute('style', 'max-width:57em;margin:1rem auto;pointer-events:all');
  holder.appendChild(box);
  setTimeout(function () {
    box.innerHTML = '<div class="css-1x2y3z-view-alert" style="display:flex;background:#fff;border:2px solid #0374b5;border-radius:4px;box-shadow:0 2px 6px rgba(0,0,0,.25);font:16px/1.4 sans-serif;color:#2d3b45"><div class="css-4a5b6c-alert__icon" style="display:flex;align-items:center;padding:0 14px;background:#0374b5;color:#fff"><svg name="IconInfoBorderless" viewBox="0 0 1920 1920" width="20" height="20" fill="currentColor"><path d="M1040 800v800H880V800zM960 400a80 80 0 110 160 80 80 0 010-160z"/></svg></div><div class="css-7d8e9f-alert__content" style="flex:1;padding:12px 16px"><p style="margin:0 -5px">${FLASH_PLANNER}</p></div><button type="button" style="border:0;background:none;padding:0 14px;font-size:20px;cursor:pointer"><span style="position:absolute;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0)">Close</span>&times;</button></div>';
    var sr = document.getElementById('flash_screenreader_holder');
    if (sr) { var said = document.createElement('div'); said.textContent = '${FLASH_PLANNER}'; sr.appendChild(said); }
  }, 40);
}, 1200);</script>`;
function page({ title, path = '', courseId, body }) {
  // like Canvas, the page's ENV carries the dashboard view the user last saved
  const env = { current_user_id: '7', current_user: { display_name: 'Sam Student', avatar_image_url: null }, COURSE_ID: courseId || null, context_asset_string: courseId ? `course_${courseId}` : 'user_7', TIMEZONE: 'America/Los_Angeles', DOMAIN_ROOT_ACCOUNT_ID: '1', PREFERENCES: { dashboard_view: dashboardView, custom_colors: Object.fromEntries(courses.map((c) => [`course_${c.id}`, c.color])) } };
  return `<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>${title}</title>
<meta name="viewport" content="width=device-width, initial-scale=1">
<link rel="apple-touch-icon" href="data:image/svg+xml;utf8,${encodeURIComponent('<svg xmlns=\'http://www.w3.org/2000/svg\' viewBox=\'0 0 180 180\'><rect width=\'180\' height=\'180\' fill=\'#0b2b52\'/><path d=\'M30 140V40l60 60 60-60v100h-30V95l-30 30-30-30v45z\' fill=\'#f0b429\'/></svg>')}">
<link rel="icon" href="/dist/images/favicon-abc123.ico">
<script>INST = {"environment":"development"}; ENV = ${JSON.stringify(env)}; BRANDS = {};</script>
<style>
  :root{--ic-brand-global-nav-bgd:#0b2b52;--ic-brand-header-image:url("data:image/svg+xml;utf8,${encodeURIComponent('<svg xmlns=\'http://www.w3.org/2000/svg\' viewBox=\'0 0 40 40\'><path d=\'M6 32V8l14 14L34 8v24h-7V22l-7 7-7-7v10z\' fill=\'#f0b429\'/></svg>')}")}
  body{margin:0;font-family:-apple-system,BlinkMacSystemFont,sans-serif;color:#2d3b45;background:#fff}
  .ic-app-header__logomark{display:block;height:60px;background:var(--ic-brand-header-image) center/contain no-repeat}
  #header{position:fixed;left:0;top:0;bottom:0;width:84px;background:#394B58;color:#fff}
  #menu{list-style:none;margin:0;padding:0}.ic-app-header__menu-list-link{display:block;padding:12px 4px;color:#fff;text-decoration:none;font-size:11px;text-align:center}
  .ic-Layout-wrapper{margin-left:84px}#main{display:flex}#not_right_side{flex:1;padding:0 24px}#right-side-wrapper{width:300px;padding:24px}
  .btn{padding:6px 12px;border:1px solid #c7cdd1;background:#f5f5f5;border-radius:3px}
  /* Canvas's link colour, its primary button and its grid (flexboxgrid's .grid-row and .col-xs-N) */
  a{color:#0374b5}.btn-primary{display:block;background:#0b2b52;border-color:#0b2b52;color:#fff;text-align:center}
  .grid-row{display:flex;flex-wrap:wrap;margin:0 -12px}.col-xs-6{box-sizing:border-box;flex:0 0 50%;max-width:50%;padding:0 12px}
  /* a school's stylesheet, scoped to Canvas's rich-content wrapper as such sheets are */
  .user_content .scout-nav{display:flex;gap:12px;margin:0 0 16px}
  /* and a band it paints dark, its words given dark ink by the same sheet (on Canvas a light card sat between them) */
  .user_content .scout-about{background:#0b1f2e;padding:16px 20px;border-radius:12px}.user_content .scout-about p{color:#1f2a33}.user_content .scout-about__title{color:#5a1f1f}.user_content .scout-btn{flex:1;padding:14px 8px;background:#1f2a33;color:#fff;border:1px solid #fff;border-radius:8px;text-align:center;font-weight:600}
  /* Canvas's own field styles, weightier than one class: a white box with a border and a focus shadow (the search box's input showed one inside its pill) */
  input[type="text"],input[type="search"]{background:#fff;border:1px solid #c7cdd1;border-radius:3px;padding:6px 8px;box-shadow:inset 0 1px 1px rgba(0,0,0,.075);height:38px;margin:0 0 6px}
  input[type="text"]:focus,input[type="search"]:focus{border-color:#0374b5;box-shadow:0 0 0 2px #0374b5;outline:none}
  /* Canvas's flash banners: a white bar at the top of the window, its kind's colour in a tile with the icon */
  #flash_message_holder{position:fixed;top:0;left:0;right:0;z-index:100000;margin:0;padding:0;list-style:none}
  #flash_message_holder li{display:flex;align-items:center;max-width:57em;margin:16px auto 0;background:#fff;border:2px solid #e0061f;border-radius:4px;box-shadow:0 2px 6px rgba(0,0,0,.25);font-size:16px}
  .ic-flash__icon{align-self:stretch;display:flex;align-items:center;padding:0 14px;margin-right:14px;background:#e0061f;color:#fff}.ic-flash-error .close_link{margin-left:auto;border:0;background:none;padding:12px 14px}.icon-warning::before{content:"!";font-weight:700}.icon-x::before{content:"\\00d7";font-size:18px}
  #flash_screenreader_holder{position:absolute;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0)}
</style></head>
<body>
<div id="flash_message_holder">${flashNow ? `<li class="ic-flash-error"><div class="ic-flash__icon" aria-hidden="true"><i class="icon-warning"></i></div>${FLASH_ERROR}<button type="button" class="Button Button--icon-action close_link" aria-label="Close"><i class="icon-x" aria-hidden="true"></i></button></li>` : ''}</div>
<div id="flash_screenreader_holder" role="alert" aria-live="assertive" aria-relevant="additions text" class="screenreader-only">${flashNow ? FLASH_ERROR : ''}</div>
<div id="application" class="ic-app">
<header id="header" class="ic-app-header no-print"><div class="ic-app-header__logomark-container"><a href="/" class="ic-app-header__logomark"></a></div><ul id="menu"><li class="menu-item"><a id="global_nav_dashboard_link" href="/" class="ic-app-header__menu-list-link"><span class="menu-item__text">Dashboard</span></a></li><li class="menu-item"><a id="global_nav_courses_link" href="/courses" class="ic-app-header__menu-list-link"><span class="menu-item__text">Courses</span></a></li><li class="menu-item"><a id="global_nav_calendar_link" href="/calendar" class="ic-app-header__menu-list-link"><span class="menu-item__text">Calendar</span></a></li><li class="menu-item"><button id="global_nav_history_link" class="ic-app-header__menu-list-link" type="button"><span class="menu-item__text">History</span></button></li><li class="menu-item ic-app-header__menu-list-item"><a class="ic-app-header__menu-list-link" href="/accounts/1/external_tools/77?launch_type=global_navigation"><img class="ic-icon-svg ic-icon-svg--lti" src="/images/tool-icon.svg" alt=""><span class="menu-item__text">My Materials</span></a></li><li class="menu-item"><a id="global_nav_help_link" href="#" class="ic-app-header__menu-list-link"><span class="menu-item__text">Help</span></a></li></ul></header>
<div id="wrapper" class="ic-Layout-wrapper">
  <div id="main" class="ic-Layout-columns">
    <div id="not_right_side" class="ic-app-main-content"><div id="content" class="ic-Layout-contentMain">${body}</div></div>
    <aside id="right-side-wrapper"><div id="right-side"><h2>To Do</h2><p>Canvas's own sidebar</p></div></aside>
  </div>
  <footer id="footer">Canvas footer</footer>
</div></div>${flashNow ? flashScript() : ''}</body></html>`;
}
const htmlPages = {
  '/': () => page({ title: 'Dashboard', body: '<h1 class="ic-Dashboard-header__title">Dashboard</h1><div id="dashboard">stock dashboard</div>' }),
  '/courses/101/external_tools/9': () => page({ title: 'Resources & Policy', courseId: '101', body: '<h2>Resources & Policy</h2><iframe id="tool_content" src="/courses/101/external_tools/retrieve?url=x" width="600" height="300" title="Tool"></iframe>' }),
  // a widget's file at an address (the importer's "An address" pane fetches it through the background)
  '/dev/widget.html': () => `<!doctype html>\n<meta name="simpl-widget" content='{"name":"Fetched widget","note":"Came from an address.","icon":"globe","size":"S"}'>\n<p id="hi">Hello from an address.</p>\n<script>simpl.ready(function (t) { document.getElementById('hi').textContent = 'Hello from an address, ' + (t.dark ? 'dark' : 'light') + '.'; });</script>`,
  '/profile': () => page({ title: 'User Profile', body: '<h1>Sam Student</h1><p class="profile">Profile page rendered by Canvas.</p>' }),
  // (Windows 0.3.1) a tool whose page has a dark look of its own and frames another site's page with one too (127.0.0.1
  // is another site to the web view: a frame in a process of its own), its script reading the colour scheme once as it
  // starts — opened by a sessionless launch of tool 19, for Windows' picture that both come out in light in a dark app
  '/mock-tool-framed': () => `<!DOCTYPE html><html><head><meta charset="utf-8"><title>Framed tool</title><style>:root{color-scheme:light dark}body{font-family:sans-serif;padding:24px;background:#fff;color:#111}@media (prefers-color-scheme: dark){body{background:#111;color:#eee}}</style></head><body><h2 id="mock-tool-framed">Framed tool (its page dark in dark mode)</h2><iframe id="tool_frame" title="The tool's frame" src="http://127.0.0.1:${port}/mock-tool-frame" width="640" height="200" style="border:1px solid #888"></iframe></body></html>`,
  '/mock-tool-frame': () => `<!DOCTYPE html><html><head><meta charset="utf-8"><title>The tool's frame</title><style>:root{color-scheme:light dark}body{font-family:sans-serif;padding:16px;background:#fff;color:#111}@media (prefers-color-scheme: dark){body{background:#111;color:#eee}}</style></head><body><h3>The tool's frame, on another site (dark in dark mode)</h3><p id="start"></p><script>document.getElementById('start').textContent = 'As it started, this frame read the colour scheme: ' + (matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light');</script></body></html>`,
  // the tool a sessionless launch opens: its own page, at the top level
  // (Mac 1.3.104 / Windows 0.3.24) Canvas's page for a tool it opens in a new window: its launch form aimed at a new window, behind a button
  '/courses/101/external_tools/20': () => page({ title: 'Smartwork: CH05HW (Part 2)', courseId: '101', body: '<h2>Smartwork: CH05HW (Part 2)</h2><p>This tool needs to be loaded in a new window</p><form id="tool_form" action="/mock-tool-newwindow" method="GET" target="_blank" class="new_tab_form"><input type="hidden" name="launch" value="lti13"><div class="load_tab"><button type="submit" class="btn">Load Smartwork: CH05HW (Part 2) in a new window</button></div></form>' }),
  '/mock-tool-newwindow': () => `<!DOCTYPE html><html><head><meta charset="utf-8"><title>Smartwork</title></head><body style="margin:0;font-family:-apple-system,'Segoe UI',sans-serif;background:#f3f1f8"><header style="background:#4b2e83;color:#fff;padding:14px 24px;font-weight:600">Smartwork · CH05HW (Part 2)</header><main style="padding:24px"><h2 id="mock-tool-newwindow" style="margin-top:0">Smartwork (the tool's own page)</h2><p>Opened from Canvas's launch form, in the same window.</p><section style="background:#fff;border:1px solid #d8d2e6;border-radius:8px;padding:18px;max-width:640px"><p style="margin-top:0"><b>Question 1 of 12</b> · 0.42 points</p><p>How many moles of O<sub>2</sub> are needed to burn 2.0 mol of CH<sub>4</sub> completely?</p><input style="padding:6px;border:1px solid #9a8fb5;border-radius:4px" placeholder="mol"> <button style="background:#4b2e83;color:#fff;border:0;border-radius:4px;padding:7px 14px">Check answer</button></section></main></body></html>`,
  '/mock-tool': () => `<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Resources & Policy</title></head><body style="font-family:-apple-system,sans-serif;padding:24px"><h2 id="mock-tool">Resources &amp; Policy (the tool's own page)</h2><p>Opened by a sessionless launch, at the top level: no Canvas frame around it.</p><button onclick="alert('The tool says hello')">Say hello</button></body></html>`,
  '/accounts/1/external_tools/77': () => page({ title: 'My Materials', body: '<h2 id="account-tool">My Materials (an account-level tool, launched by Canvas)</h2><iframe id="tool_content" title="My Materials" src="/courses/104/external_tools/t1/resource_selection"></iframe>' }),
  // a homework-submission tool's own picker, framed by the assignment page exactly as Canvas frames it;
  // when a file is chosen the return page posts externalContentReady to the window that framed it
  '/courses/104/external_tools/t1/resource_selection': () => `<!DOCTYPE html><html><head><meta charset="utf-8"><title>Box</title></head><body style="font-family:sans-serif;padding:24px"><h2 id="tool-title">Box picker (the tool's own page)</h2><p>The tool owns everything here. Choosing a file hands it back to the assignment page.</p><button id="pick" onclick="window.parent.postMessage({ subject: 'externalContentReady', service: 'external_tool_dialog', contents: [{ '@type': 'FileItem', url: 'http://localhost:${port}/files/box1/download', text: 'GC-articles-Sharma.pdf', mediaType: 'application/pdf' }] }, '*')">Use GC-articles-Sharma.pdf</button>
<p>Some tools want a window of their own.</p>
<button id="popout" onclick="window.bcvOpened = window.open('http://localhost:${port}/tool-window', '_blank')">Continue in a new window</button>
<a id="popout-link" href="http://localhost:${port}/tool-window" target="_blank">Or as a link</a></body></html>`,
  '/tool-window': () => `<!DOCTYPE html><html><head><meta charset="utf-8"><title>The tool's own window</title></head><body style="font-family:sans-serif;padding:24px"><h2 id="tool-window">The window the tool asked for</h2></body></html>`,
  '/courses/101/discussion_topics/new': () => page({ title: 'New Discussion Topic', courseId: '101', body: '<h1>New Discussion Topic</h1><form id="edit_discussion_form"><label for="discussion-title">Topic Title</label><input id="discussion-title" type="text" /><div class="tox-tinymce" role="application">Topic content</div><label><input type="checkbox" /> Participants must respond to the topic before viewing other replies</label><label><input type="checkbox" /> Allow liking</label><button type="submit" class="btn btn-primary">Save</button></form>' }),
  '/courses/101/quizzes/9011/take': () => page({ title: 'Lec06-PreQuiz', courseId: '101', body: '<h1>Lec06-PreQuiz</h1><form id="submit_quiz_form"><p>Question 1 of 4</p><label><input type="radio" name="q1"> A</label> <label><input type="radio" name="q1"> B</label><p><button type="button" class="btn">Submit Quiz</button></p></form>' }),
};

// ---- Canvas's own quiz-taking page -----------------------------------------------------------
// Rendered the way Canvas renders it (take_quiz.html.erb, the display_question / multi_answer /
// single_answer partials, the question list of the right column): the form with its classes and
// hidden fields, one question per page when the quiz says so, the Next/Previous buttons carrying
// the record_answer action, and — when going back is off — the first unread question whatever the
// URL asks for. The extension reads one-question-at-a-time quizzes from here, since the API refuses
// to list their questions.
const answeredQ = (s, q) => { const a = s.state[q.id]?.answer; if (a === null || a === undefined || a === '') return false; if (Array.isArray(a)) return !!a.length; if (typeof a === 'object') return !!Object.keys(a).length; return true; };
const takeQuestionHtml = (q, s) => {
  const st = s.state[q.id] || {};
  const a = st.answer;
  const label = (ans) => `<div class="answer_label" id="question_${q.id}_answer_${ans.id}_label">${ans.html || ans.text}</div>`;
  let answers;
  if (q.question_type === 'multiple_answers_question') answers = `<fieldset><legend class="screenreader-only">Group of answer choices</legend>${q.answers.map((ans) => `<div class="answer"><label class="answer_row user_content"><span class="answer_input"><input type="hidden" name="question_${q.id}_answer_${ans.id}" value="0"/><input type="checkbox" class="question_input" name="question_${q.id}_answer_${ans.id}" value="1" id="question_${q.id}_answer_${ans.id}"${(Array.isArray(a) ? a : []).map(String).includes(String(ans.id)) ? ' checked' : ''} aria-labelledby="question_${q.id}_answer_${ans.id}_label" /></span>${label(ans)}</label></div>`).join('')}</fieldset>`;
  else if (q.question_type === 'numerical_question') answers = `<div class="form-control numerical-question-holder"><input type="text" name="question_${q.id}" value="${a ?? ''}" class="form-control__input question_input numerical_question_input" autocomplete="off" aria-label="Numerical answer" /></div>`;
  else if (q.question_type === 'essay_question') answers = `<div class="form-control textarea-question-holder"><textarea name="question_${q.id}" class="question_input" autocomplete="off">${a ?? ''}</textarea></div>`;
  else if (q.question_type === 'short_answer_question') answers = `<div class="form-control text-box-question-holder"><input type="text" name="question_${q.id}" value="${a ?? ''}" class="question_input" autocomplete="off" /></div>`;
  else if (q.question_type === 'matching_question') answers = `<div class="answers_wrapper">${q.answers.map((ans) => {
    const on = (Array.isArray(a) ? a : []).find((p2) => String(p2.answer_id) === String(ans.id));
    return `<div class="answer"><div class="answer_match"><div class="answer_match_left">${ans.text}</div><div class="answer_match_right"><select class="question_input" name="question_${q.id}_answer_${ans.id}" aria-label="Match"><option value="">[ Choose ]</option>${(q.matches || []).map((m) => `<option value="${m.match_id}"${on && String(on.match_id) === String(m.match_id) ? ' selected' : ''}>${m.text}</option>`).join('')}</select></div></div></div>`;
  }).join('')}</div>`;
  else if (BLANK_KINDS.has(q.question_type)) answers = ''; // (the fields are written into the sentence instead — see blankFields)
  else answers = `<fieldset><legend class="screenreader-only">Group of answer choices</legend>${q.answers.map((ans) => `<div class="answer"><label class="answer_row user_content"><span class="answer_input"><input type="radio" class="question_input" name="question_${q.id}" value="${ans.id}" id="question_${q.id}_answer_${ans.id}"${String(a) === String(ans.id) ? ' checked' : ''} aria-labelledby="question_${q.id}_answer_${ans.id}_label" /></span>${label(ans)}</label></div>`).join('')}</fieldset>`;
  return `<div role="region" aria-label="Question" class="quiz_sortable question_holder"><div style="display: block; height: 1px; overflow: hidden;">&nbsp;</div><a name="question_${q.id}"></a><div class="display_question question ${q.question_type}${st.flagged ? ' marked' : ''}" id="question_${q.id}"><a href="#" class="flag_question" role="checkbox" aria-checked="${st.flagged ? 'true' : 'false'}"><span class="screenreader-only">Flag question: ${q.question_name}</span></a><div class="header"><span class="name question_name" role="heading" aria-level="2">${q.question_name}</span><span class="question_points_holder"><span class="points question_points">${q.points_possible}</span> pts</span></div><div style="display: none;"><span class="question_type">${q.question_type}</span><span class="answer_selection_type"></span></div><div class="text"><div class="original_question_text" style="display: none;"><textarea disabled style="display: none;" name="question_text" class="textarea_question_text">${q.question_text.replace(/</g, '&lt;')}</textarea></div><div id="question_${q.id}_question_text" class="question_text user_content">${blankFields(q, a && typeof a === 'object' && !Array.isArray(a) ? a : {})}</div><div class="answers">${answers}</div><div class="after_answers"></div></div><div class="clear"></div></div></div>`;
};
// ---- Canvas's results page for an attempt (quizzes/:id/history) ----------------------------------
// What the questions API keeps from a student is here, in the markup of display_question and
// display_answer: each question's "points / possible", the answers marked correct_answer or
// wrong_answer (only where the quiz shows correct answers: unspecified_answer otherwise), the match
// a wrong matching row should have had, and the comment for how the question went.
const escHtml = (t) => String(t ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
function historyQuestion(q, s, show) {
  const a = s.state[q.id]?.answer;
  const ok = gradeQuestion(q, a);
  const pts = ok ? q.points_possible : 0;
  const cls = (picked, right) => [picked ? 'selected_answer' : '', show ? (right ? 'correct_answer' : picked ? 'wrong_answer' : '') : 'unspecified_answer'].filter(Boolean).join(' ');
  const hiddenBits = (ans) => `<div style="display: none;"><span class="numerical_answer_type">${ans.numerical_answer_type || 'exact_answer'}</span><span class="blank_id">${ans.blank_id || 'none'}</span><span class="question_id">${q.id}</span><span class="id">${ans.id}</span><span class="match_id"></span></div>`;
  const option = (ans, picked, blank = '') => `<div class="answer answer_for_${blank} ${cls(picked, ans.weight === 100)}" id="answer_${ans.id}" title="${escHtml(ans.text)}."><span class='hidden id'>${ans.id}</span><div class="select_answer answer_type"><input id="answer-${ans.id}" type="radio" ${picked ? 'checked' : ''} class="question_input" disabled />&nbsp;<label for="answer-${ans.id}"><div class="answer_text"${ans.html ? ' style="display: none;"' : ''}>${escHtml(ans.text)}</div><div class="answer_html">${ans.html || ''}</div></label></div>${hiddenBits(ans)}<div class="clear"></div></div>`;
  let answers = '';
  if (q.question_type === 'matching_question') {
    const got = new Map((Array.isArray(a) ? a : []).map((p2) => [String(p2.answer_id), p2.match_id]));
    answers = q.answers.map((ans) => {
      const mid = got.get(String(ans.id));
      const right = mid !== undefined && mid !== null && String(mid) === String(ans.match_id);
      const mine = q.matches.find((m) => String(m.match_id) === String(mid))?.text || '';
      const truth = q.matches.find((m) => String(m.match_id) === String(ans.match_id))?.text || '';
      return `<div class="answer answer_for_ selected_answer ${show ? (right ? 'correct_answer' : 'wrong_answer') : 'unspecified_answer'}" id="answer_${ans.id}"><span class='hidden id'>${ans.id}</span><div class="answer_match matching_answer answer_type"><div class="answer_match_left">${escHtml(ans.text)}</div><div class="answer_match_middle">&nbsp;</div><div class="answer_match_right"><select class="question_input" readonly="readonly"><option value="" selected>${escHtml(mine)}</option></select></div><div class="clear"></div></div>${hiddenBits(ans)}<div class="clear"></div></div>${show && !right ? `<div class="answer full-opacity"><div class="answer_match matching_answer answer_type"><div class="answer_match_left">&nbsp;</div><div class="answer_match_left_html"></div><div class="answer_match_middle">&nbsp;</div><div class="answer_match_right"><div class='answer correct_answer'><div class='answer_text'>${escHtml(truth)}</div></div></div><div class="clear"></div></div></div>` : ''}<div class="clear"></div>`;
    }).join('');
  } else if (BLANK_KINDS.has(q.question_type)) {
    const held = a && typeof a === 'object' && !Array.isArray(a) ? a : {};
    answers = [...new Set(q.answers.map((x) => x.blank_id))].map((b, i) => `<div class="answer_group"><b class="answer-group-heading">Answer ${i + 1}:</b>${q.answers.filter((x) => x.blank_id === b).map((ans) => option(ans, String(held[b]) === String(ans.id), b)).join('')}</div>`).join('');
  } else if (q.question_type === 'essay_question') {
    answers = `<div>Your Answer:<div class="user_content quiz_response_text">${a || ''}</div></div>`;
  } else if (q.question_type === 'numerical_question') {
    // the answer given, then (where correct answers show) the accepted values — a number's own spans, no words
    answers = `<div><div class='answer selected_answer ${show ? (ok ? 'correct_answer' : 'wrong_answer') : ''}'><div class="answer_type short_answer"><input type="text" disabled value="${escHtml(a ?? '')}"/></div></div></div>${show ? `<div class="answers_wrapper">${q.answers.map((ans) => `<div class="answer answer_for_ ${ans.weight === 100 ? 'correct_answer' : ''}" id="answer_${ans.id}"><span class='hidden id'>${ans.id}</span><div class="select_answer answer_type" style="display: none;"><label><div class="answer_text"></div><div class="answer_html"></div></label></div>${hiddenBits(ans)}<div class="numerical_exact_answer answer_type"><span class="answer_exact">${ans.exact}</span> (with margin <span class="answer_error_margin">${ans.margin || 0}</span>)</div><div class="clear"></div></div>`).join('')}</div>` : ''}`;
  } else {
    const picked = new Set((Array.isArray(a) ? a : a === null || a === undefined ? [] : [a]).map(String));
    answers = `<div class="answers_wrapper">${q.answers.map((ans) => option(ans, picked.has(String(ans.id)))).join('')}</div>`;
  }
  const html = (k) => (q[`${k}_html`] ? q[`${k}_html`] : escHtml(q[k] || ''));
  const said = [ok && (q.correct_comments_html || q.correct_comments) ? `<p class="correct_comments">${html('correct_comments')}</p>` : '', !ok && (q.incorrect_comments_html || q.incorrect_comments) ? `<p class="incorrect_comments">${html('incorrect_comments')}</p>` : '', q.neutral_comments_html || q.neutral_comments ? `<p class="neutral_comments">${html('neutral_comments')}</p>` : ''].join('');
  return `<div role="region" aria-label="Question" class="quiz_sortable question_holder"><a name="question_${q.id}"></a><div class="display_question question ${q.question_type} ${ok && show ? 'correct' : ''} ${ok ? '' : 'incorrect'}" id="question_${q.id}"><div class="header"><span class="name question_name" role="heading" aria-level="2">${q.question_name}</span><span class="question_points_holder"><div class="user_points">${pts}<span class="points question_points"> / ${q.points_possible}</span> pts</div></span></div><div class="text"><div id="question_${q.id}_question_text" class="question_text user_content">${q.question_text}</div><div class="answers">${answers}</div><div class="after_answers"></div></div>${said ? `<div class="quiz_comment">${said}</div>` : ''}<div class="clear"></div></div></div>`;
}
/** The page for an attempt, an earlier one by its version (here, its attempt number). Asked for plainly
 *  it opens where Canvas's QuizzesController#history does: on the current attempt, or — while one is in
 *  progress — on the first finished one; every finished attempt listed as a link, the one shown selected.
 *  Nothing when there is nothing to show (the quiz page instead, as Canvas redirects). */
function historyPage(courseId, quizId, subId, version) {
  const q = quizzes(courseId).find((x) => x.id === quizId);
  const all = quizSubs.get(quizId) || [];
  const done = all.filter((x) => x.workflow_state === 'complete');
  if (!q || !done.length || mockConfig.quizHistory === false) return null;
  const s = version ? done.find((x) => String(x.attempt) === String(version)) : all[all.length - 1].workflow_state === 'untaken' ? done[0] : done[done.length - 1];
  if (!s || (subId && !all.some((x) => x.id === subId))) return null;
  const versions = `<ul id="quiz_versions">${done.map((x) => `<li class="quiz_version ${x === s ? 'selected' : ''}"><a class="no-hover" href="?version=${x.attempt}">Attempt ${x.attempt}: ${x.score}</a></li>`).join('')}</ul>`;
  const body = `<div id="quiz_versions_holder">${versions}</div><div id="questions" class="show_correct_answers">${quizQuestionBank(quizId).map((x) => historyQuestion(x, s, q.show_correct_answers !== false)).join('')}</div>`;
  return page({ title: `${q.title}: History`, courseId, body });
}
function takePage(courseId, quizId, questionId) {
  const q = quizzes(courseId).find((x) => x.id === quizId);
  const s = (quizSubs.get(quizId) || []).find((x) => x.workflow_state === 'untaken');
  if (!q || !s) return null;
  const bank = quizQuestionBank(quizId);
  s.read ||= {};
  let current = null;
  if (q.cant_go_back) current = bank.find((x) => !s.read[x.id]) || bank[bank.length - 1];
  else if (questionId) current = bank.find((x) => x.id === questionId) || null;
  else current = bank[0];
  if (!current) return null;
  const shown = q.one_question_at_a_time ? [current] : bank;
  const idx = bank.indexOf(current);
  const next = q.one_question_at_a_time ? bank[idx + 1] || null : null;
  const prev = q.one_question_at_a_time && !q.cant_go_back && idx > 0 ? bank[idx - 1] : null;
  const qPath = (x) => `/courses/${courseId}/quizzes/${quizId}/take/questions/${x.id}`;
  const action = (nextPath) => `/courses/${courseId}/quizzes/${quizId}/submissions/${s.id}/record_answer?user_id=7&next_question_path=${encodeURIComponent(nextPath)}`;
  const submitAction = `/courses/${courseId}/quizzes/${quizId}/submissions?user_id=7`;
  const classes = [q.one_question_at_a_time ? 'one_question_at_a_time' : 'all_questions', q.cant_go_back ? 'cant_go_back' : '', !next || !q.one_question_at_a_time ? 'last_page' : ''].filter(Boolean).join(' ');
  const icon = (x) => `<i class="placeholder ${answeredQ(s, x) ? 'icon-check' : 'icon-question'}"><span class="screenreader-only icon-text">${answeredQ(s, x) ? 'Answered' : "Haven't Answered Yet"}</span></i>`;
  const list = bank.map((x, i) => `<li id="list_question_${x.id}" class="list_question${answeredQ(s, x) ? ' answered' : ''}${s.state[x.id]?.flagged ? ' marked' : ''}${i <= idx ? ' seen' : ''}${q.one_question_at_a_time && x.id === current.id ? ' current_question' : ''}">${
    !q.one_question_at_a_time ? `<a class="jump_to_question_link" href="#question_${x.id}">${icon(x)}${x.question_name}<span class="screenreader-only marked-status"></span></a>`
      : q.cant_go_back ? `<span>${icon(x)}${x.question_name}<span class="screenreader-only marked-status"></span><span>` : `<a class="no-warning" href="${qPath(x)}">${icon(x)}${x.question_name}<span class="screenreader-only marked-status"></span></a>`}</li>`).join('');
  const body = `<h3 class="loading" style="display:none">Loading...</h3><div class="loaded"><header class="quiz-header"><h1>${q.title}</h1>Started: ${s.started_at}<h2>Quiz Instructions</h2><div id="quiz-instructions" class="user_content">${q.description}</div></header>
<form id="submit_quiz_form" class="${classes}" method="post" action="${next ? action(qPath(next)) : submitAction}"><div id="questions" class="assessing"><input type="hidden" name="attempt" value="${s.attempt}"/><input type="hidden" name="validation_token" value="${s.validation_token}"/><div style="display: none;" id="quiz_urls"><a href="/courses/${courseId}/quizzes/${quizId}/submissions/backup?user_id=7" class="backup_quiz_submission_url">&nbsp;</a><span class="started_at">${s.started_at}</span><span class="end_at">${s.end_at || ''}</span><span class="time_limit">${q.time_limit || ''}</span><span class="time_left">${s.end_at ? Math.round((new Date(s.end_at) - Date.now()) / 1000) : ''}</span></div>${shown.map((x) => takeQuestionHtml(x, s)).join('')}<div class="button-container clearfix">${prev ? `<button type="submit" class="Button submit_button previous-question" data-action="${action(qPath(prev))}" aria-label="Previous Question" disabled><i class="icon-mini-arrow-left"></i>Previous</button>` : ''}${next ? `<input type="hidden" name="last_question_id" id="last_question_id" value="${current.id}" /><button type="submit" class="Button submit_button  next-question" data-action="${action(qPath(next))}" aria-label="Next Question" disabled>Next<i class="icon-mini-arrow-right"></i></button>` : ''}</div></div><div class="form-actions"><span id="last_saved_indicator">Not saved</span><button type="submit" class="btn submit_button quiz_submit btn-secondary" id="submit_quiz_button" data-action="${submitAction}">Submit Quiz</button></div></form></div>`;
  const right = `<div><h3 style="margin: 0px;">Questions</h3><ul id="question_list" style="max-height: 200px; overflow: auto;" class="${q.cant_go_back ? 'read_only' : ''}">${list}</ul><div id="quiz-time-elapsed"><span class="time_header">Time Running:</span><div class="time_running"></div></div></div>`;
  return page({ title: q.title, courseId, body: `${body}<div id="right-side-wrapper"><aside id="right-side" role="complementary">${right}</aside></div>` });
}
// Next/Previous the way Canvas's page posts them: the question is marked read, any answers on the form are
// kept (unless going back is off and the question was already read), and the browser is sent on to the next page
function recordAnswer(courseId, quizId, subId, raw) {
  const q = quizzes(courseId).find((x) => x.id === quizId);
  const s = findSub(subId);
  const p = new URLSearchParams(raw);
  if (!q || !s || s.workflow_state !== 'untaken' || p.get('validation_token') !== s.validation_token) return `/courses/${courseId}/quizzes/${quizId}`;
  s.read ||= {};
  const bank = quizQuestionBank(quizId);
  for (const [k, v] of p) {
    const m = k.match(/^question_(\d+)(?:_answer_(\d+))?$/);
    if (!m) continue;
    if (q.cant_go_back && s.read[m[1]]) continue;
    const cur = s.state[m[1]] || (s.state[m[1]] = {});
    if (m[2]) {
      const set = new Set((Array.isArray(cur.answer) ? cur.answer : []).map(String));
      if (v === '1') set.add(m[2]); else set.delete(m[2]);
      cur.answer = [...set].map(Number);
    } else cur.answer = v === '' ? null : (bank.find((x) => x.id === m[1])?.question_type === 'numerical_question' && /^-?\d+(\.\d+)?$/.test(v) ? Number(v) : v);
  }
  const last = p.get('last_question_id');
  if (last) s.read[last] = true;
  return p.get('next_question_path') || `/courses/${courseId}/quizzes/${quizId}/take`;
}

// ---- API routing ------------------------------------------------------------------------------
// (Mac 1.3.17) Alta's content answer for the mock assignment player, shaped as captured (Knewton_Alta_Skin_Dev_Reference),
// one question a step: a multiple choice, a fill-in-the-blanks, then a Desmos graph (which the app leaves to Alta's
// page). Three objectives, the second being worked on. The answer key and the student's ids are in it on purpose: the
// app must never read them.
let altaStep = 0;
let altaGain = 0; // (each checked answer moves the mastery on, as Alta's answer to it says — its content is not asked again)
const ALTA_QUESTIONS = [
  { lo: 'lo2', name: 'Graph piecewise functions', content: { type: 'mcq', response_id: 'r-mcq', stimulus: '<p>Which function is linear?</p>', options: [{ label: '$_f(x) = 3x + 2$_', value: '0' }, { label: '$_f(x) = x^2 - 1$_', value: '1' }, { label: '$_f(x) = 2^x$_', value: '2' }], correct_answer: { value: ['0'] }, validation: { valid_response: { value: ['0'] } } } },
  { lo: 'lo2', name: 'Graph piecewise functions', content: { type: 'clozetext', response_id: 'r-cloze', stimulus: '<p>Read the line $$y = 3x + 2$$</p>', template: '<p>Its slope is {{response}} and its y-intercept is {{response}}.</p>', validation: { valid_response: { value: ['3', '2'] } } } },
  { lo: 'lo1', name: 'Combine the product and quotient rules', content: { type: 'clozeformula', response_id: 'r-formula', stimulus: '<p>Let $_k(x) = \\frac{x^2 \\cdot f(x)}{2x+1}$_. Find $_k\'(1)$_, given that $$f(1) = -2,\\ f\'(1) = -2.$$</p>', template: "k'(1) = {{response}}", validation: { valid_response: { value: ['-14/9'] } } } },
  { lo: 'lo3', name: 'Use piecewise functions', content: { type: 'custom', custom_type: 'desmos_blank_graph_question', response_id: 'r-graph', js: 'https://questions-va.learnosity.com/x.js', stimulus: '<p>Plot $_f(x)$_ in the graphing window.</p>', correct_answer: { a: 3 }, success_condition: 'a=3' } },
];
function altaContent() {
  const q = ALTA_QUESTIONS[Math.min(altaStep, ALTA_QUESTIONS.length - 1)];
  const mastery = [0.62, 0.7, 0.78][Math.min(altaStep, 2)] + altaGain;
  return {
    assignmentId: 'a1',
    states: [{
      atom: { id: { sequenceId: `s${altaStep}`, atomId: `q${altaStep}`, variationId: 'v1' }, name: q.name, purpose: 'ASSESSES', dataType: 'LEARNOSITY_GENERIC_QUESTION', learningObjectiveId: q.lo,
        data: { question: '', content: q.content }, learningObjective: { description: q.name, estimatedQuestionsLow: 4, estimatedQuestionsHigh: 10 } },
      compoundInstance: { id: `ci${altaStep}`, sequenceOrdinal: 1, state: 'SHOWN', type: 'ASSESS', source: 'ASSIGNMENT', userId: 'student-secret-id', registrationId: 'reg-secret' },
    }],
    enrollment: {
      path: { name: 'Linear, Polynomial, and Piecewise Functions', type: 'ADAPTIVE', masteryThreshold: 100, started: true, ended: false,
        pathLearningObjectives: [{ learningObjectiveId: 'lo1', topicId: 't1', description: 'Identify linear functions' }, { learningObjectiveId: 'lo2', topicId: 't1' }, { learningObjectiveId: 'lo3', topicId: 't2' }] },
      startedAt: Date.now() - 2 * 864e5, completed: false,
      dueDate: { effectiveDueDate: Date.now() + 2 * 864e5, lateSubmissionEnabled: true },
      ltiEnrollment: { resultSourcedId: 'lti-secret', returnUrl: 'https://school.example/return' },
    },
    history: { sequences: [{ numCorrectResponses: 1, numIncorrectResponses: 0 }, { numCorrectResponses: 0, numIncorrectResponses: 1 }, { numCorrectResponses: 1, numIncorrectResponses: 0 }, { numCorrectResponses: 1, numIncorrectResponses: 0 }, { numCorrectResponses: 0, numIncorrectResponses: 0, numInstructional: 1 }] },
    analytics: altaAnalytics(mastery),
    stuckLo: null,
  };
}
function altaAnalytics(mastery) {
  return { percentComplete: Math.round(mastery * 100), statusAndProgress: { status: 'in_progress', progress: mastery, targets: [{ target_id: 'lref-lo1', progress: 1, status: 'complete' }, { target_id: 'lref-lo2', progress: Math.round((0.55 + altaStep * 0.1 + altaGain) * 100) / 100 }, { target_id: 'lref-lo3', progress: 0.3 }] } };
}
// the player's own script: the question drawn as Learnosity draws one, Check Answer marking it, Next Question asking for the next
const ALTA_PLAYER_JS = `
var key = null;
function draw(j) {
  var st = j.states.filter(function (s) { return s.atom.purpose === 'ASSESSES'; })[0] || j.states[0], c = st.atom.data.content; key = c.validation ? c.validation.valid_response.value : (c.correct_answer && c.correct_answer.value) || null;
  document.getElementById('objective').textContent = st.atom.learningObjective.description;
  meter(j.analytics);
  // (what it asks outside Learnosity's own box, as a school's Alta draws it)
  // (a question's own card: "Question" and what it asks — a graph's at length, as long as a lesson's words)
  var q = document.getElementById('q'), h = '<div class="alta-qhead">Question</div><div class="alta-stimulus">' + (c.stimulus || '') + (c.type === 'custom' ? '<p>' + 'Drag the green movable dot across the top part of the graphing window to define the x-coordinate that limits the domain. '.repeat(5) + '</p>' : '') + '</div><div class="alta-answer"><div class="learnosity-response question-' + c.response_id + ' lrn_' + c.type + '">';
  if (c.type === 'mcq') h += '<ul class="lrn-mcq-options">' + c.options.map(function (o, k) { return '<li class="lrn-mcq-option"><input type="radio" name="mcq" id="o' + k + '" value="' + o.value + '"><label for="o' + k + '" class="lrn-label">' + o.label.replace(/\\$_/g, '') + '</label></li>'; }).join('') + '</ul>';
  else if (c.type === 'clozetext') h += c.template.split('{{response}}').map(function (p, k, all) { return p + (k < all.length - 1 ? '<span class="lrn_cloze_response"><input type="text" class="lrn_cloze_input"></span>' : ''); }).join('');
  else if (c.type === 'clozeformula') h += c.template.split('{{response}}').map(function (p, k, all) { return p + (k < all.length - 1 ? '<span class="mq-editable-field mq-math-mode"><textarea></textarea><span class="mq-root-block"></span><span class="mq-selectable" style="position:absolute;clip:rect(1em,1em,1em,1em)">$\\\\frac{1}{2}$</span></span>' : ''); }).join('')
    + '<div class="lrn-formula-keyboard" style="background:#eef0f2;padding:10px;margin-top:10px;display:inline-grid;grid-template-columns:repeat(4,44px);gap:6px;border-radius:6px">' + ['7', '8', '9', '\u00f7', '4', '5', '6', '\u00d7'].map(function (k) { return '<button class="lrn-formula-keyboard-key" style="width:44px;height:44px;border-radius:50%;background:#fff;color:#333;border:1px solid #c9ced3">' + k + '</button>'; }).join('') + '</div>';
  else h += '<div id="graph" style="width:300px;height:300px;border:1px solid #ccc;display:grid;place-items:center;color:#2d70b3">Desmos graph</div>';
  q.innerHTML = h + '</div><div id="fb" class="alta-feedback" role="alert" hidden></div><button id="check">Check Answer</button><button id="next" hidden>Next Question</button><button id="report" class="lrn-feedback-button">Feedback</button><button id="instr">More Instruction</button></div>';
  // (More Instruction asks first, in a pop-up of its own, as Alta does: Having trouble? GO BACK / VIEW INSTRUCTION)
  document.getElementById('instr').onclick = function () {
    var d = document.createElement('div'); d.id = 'trouble'; d.setAttribute('role', 'dialog'); d.setAttribute('aria-modal', 'true');
    d.style.cssText = 'position:fixed;inset:10% 15%;background:#fff;padding:24px;border:1px solid #ccc';
    d.innerHTML = '<h2>Having trouble?</h2><p>We have instructional material for this objective.</p><button id="goback">GO BACK</button> <button id="view">VIEW INSTRUCTION</button>';
    document.body.appendChild(d);
    document.getElementById('goback').onclick = function () { d.remove(); };
    // (View Instruction: a lesson in the question's place — no question in it, only its words and Continue)
    document.getElementById('view').onclick = function () {
      fetch('/mock-alta/api/content?assignmentId=a1&lesson=1').then(function (r) { return r.json(); }).then(function (j) { window.__withLesson = j; });
      d.remove();
      // (as Alta does: the lesson above the question, which stays; on Continue the lesson stays above it)
      var q = document.getElementById('q'), lw = document.createElement('div'); lw.id = 'lessonwrap'; q.parentNode.insertBefore(lw, q); // (the question stays on the page under the lesson, as Alta keeps it)
      lw.innerHTML = '<div class="alta-lesson"><h3>Combine the Product and the Quotient Rule</h3><p>' + 'Now, let us look at a function that will require both the product rule and the quotient rule to differentiate. '.repeat(5) + '</p><p class="tex"><span class="MathJax_Preview">$$\\\\frac{d}{dx} x^2 = 2x$$</span></p></div><div class="lesson-actions"><button id="lfeedback" class="lrn-feedback-button">Feedback</button><button id="lcont">Continue</button></div>';
      // (Continue asks Alta for nothing: the question came with the lesson)
      document.getElementById('lcont').onclick = function () { var acts = lw.querySelector('.lesson-actions'); if (acts) acts.remove(); q.style.display = ''; if (window.__withLesson) draw(window.__withLesson); else load(); };
      // (its maths typeset a moment later, as MathJax 2 sets it: spans in MathJax's own fonts)
      // (its maths typeset a moment later, as MathJax 2 does: it measures its fonts in hidden helpers of its own in the
      // page first — hidden away by anyone else, it cannot, and sets the maths out wrong)
      ['MathJax_Hidden', 'MathJax_Font_Test'].forEach(function (id) { var h = document.createElement('div'); h.id = id; h.textContent = 'MathJax'; h.style.cssText = 'visibility:hidden;position:absolute;top:0;left:0'; document.body.appendChild(h); });
      window.MathJax = { Hub: { queue: { pending: 1, running: 0 } } };
      var lc = document.getElementById('lcont'); lc.disabled = true; // (read to the end first)
      setTimeout(function () { lc.disabled = false; }, 2500);
      setTimeout(function () {
        var t = document.querySelector('.tex'), ok = document.getElementById('MathJax_Font_Test').offsetWidth > 0;
        window.MathJax.Hub.queue.pending = 0;
        if (t) t.innerHTML = ok ? '<span class="mjx-chtml MathJax_CHTML"><span class="mjx-char MJXc-TeX-math-I" style="font-family: serif">x</span></span>' : '<span class="garbled">garbled</span>';
      }, 1500);
    };
  };
  document.getElementById('check').onclick = check;
  // (a graph's Check is greyed out until the graph is touched)
  if (c.type === 'custom') { document.getElementById('check').disabled = true; document.getElementById('graph').onclick = function () { document.getElementById('check').disabled = false; }; }
  document.getElementById('next').onclick = function () { fetch('/mock-alta/api/next', { method: 'POST' }).then(load); };
}
function check() {
  var given = [].slice.call(document.querySelectorAll('#q input:checked')).map(function (i) { return i.value; });
  if (!given.length) given = [].slice.call(document.querySelectorAll('#q input[type=text], #q .mq-editable-field textarea')).map(function (i) { return i.value.trim(); });
  var ok = key && JSON.stringify(given) === JSON.stringify(key);
  var r = document.querySelector('.learnosity-response'); r.classList.add(ok ? 'lrn_correct' : 'lrn_incorrect');
  var fb = document.getElementById('fb'); fb.hidden = false; fb.textContent = ok ? 'Correct! Nicely done.' : 'Incorrect. A linear function has the form f(x) = mx + b.';
  document.getElementById('check').hidden = true; document.getElementById('next').hidden = false;
  fetch('/mock-alta/api/answer', { method: 'POST' }).then(function (r) { return r.json(); }).then(function (j) { meter(j.analytics); });
}
function meter(a) {
  var b = document.getElementById('mbar'); b.setAttribute('aria-valuenow', a.percentComplete); b.firstChild.style.width = a.percentComplete + '%';
  document.getElementById('mpct').textContent = a.percentComplete + '%';
}
function load() { return fetch('/mock-alta/api/content?assignmentId=a1').then(function (r) { return r.json(); }).then(draw); }
load();
`;

const routes = [];
const on = (method, re, handler) => routes.push([method, re, handler]);
const json = (res, data, status = 200) => {
  // test-only: with cacheable on, API answers say they may be kept for ten minutes — the extension must not let the browser keep them
  const cache = mockConfig.cacheable && status === 200 ? { 'cache-control': 'public, max-age=600' } : {};
  res.writeHead(status, { 'content-type': 'application/json; charset=utf-8', ...cache });
  res.end('while(1);' + JSON.stringify(data));
};
const filterDates = (list, url, field) => {
  const s = url.searchParams.get('start_date'), e = url.searchParams.get('end_date');
  return list.filter((x) => (!s || new Date(x[field]) >= new Date(s)) && (!e || new Date(x[field]) <= new Date(e)));
};

on('GET', /^\/api\/v1\/users\/self$/, () => ({ id: '7', name: 'Sam Student', short_name: 'Sam', avatar_url: null, pronouns: 'they/them' }));
// the profile is where Canvas keeps the e-mail and the login (the user record carries neither)
on('GET', /^\/api\/v1\/users\/self\/profile$/, (url) => ({ id: '7', name: 'Sam Student', short_name: 'Sam', sortable_name: 'Student, Sam', primary_email: 'sstudent@ucmerced.edu', login_id: 'sstudent', pronouns: 'they/them', avatar_url: null, time_zone: 'America/Los_Angeles', locale: null, calendar: { ics: `${url.origin}/feeds/calendars/user_7mockfeed.ics` } })); // (2.99.107: the calendar feed Calendar → Sync hands to a calendar app)
on('GET', /^\/api\/v1\/accounts\/1$/, () => ({ id: '1', name: 'Example University' }));
let dashboardView = 'planner';
on('GET', /^\/dashboard\/view$/, () => ({ dashboard_view: dashboardView }));
on('PUT', /^\/dashboard\/view$/, (url, m, body) => { dashboardView = body.dashboard_view || dashboardView; return { dashboard_view: dashboardView }; });
// the list is Canvas's "currentish" one: never a concluded enrollment, and enrollment_state=completed only filters that
// same list (the ones whose dates have passed), so a concluded one is not in it either. A course closed by its dates is
// its id and the flag, nothing else, in both.
on('GET', /^\/api\/v1\/courses$/, (url) => {
  const done = url.searchParams.get('enrollment_state') === 'completed';
  return courses.filter((c) => !c.concluded && (!done || c.past)).map((c) => (c.restricted ? { id: c.id, access_restricted_by_date: true } : fullCourse(c)));
});
// the student's own enrollments: state[]=completed brings every one that has ended, by date or by hand (the
// enrollment_states table's state), a date-closed course's too; the course is only its id here, with the grades
on('GET', /^\/api\/v1\/users\/self\/enrollments$/, (url) => {
  const states = url.searchParams.getAll('state[]');
  const done = states.includes('completed');
  return courses.filter((c) => (done ? c.past : !c.past && (!states.length || states.includes('active')))).map((c) => ({
    id: `e${c.id}`, course_id: Number(c.id), type: 'StudentEnrollment', role: 'StudentEnrollment', enrollment_state: c.past ? (c.concluded ? 'completed' : 'active') : 'active',
    grades: { current_score: c.score, current_grade: c.lettered === false ? null : c.grade, final_score: c.score, final_grade: c.lettered === false ? null : c.grade, html_url: `/courses/${c.id}/grades/7` },
  }));
});
on('PUT', /^\/api\/v1\/users\/self\/course_nicknames\/(\w+)$/, (url, m, body) => { const c = courseById(m[1]); if (!c) return null; const nick = String(url.searchParams.get('nickname') ?? body.nickname ?? '').trim(); if (nick) nicknames.set(m[1], nick); else nicknames.delete(m[1]); return { course_id: m[1], name: c.name, nickname: nick || null }; });
on('DELETE', /^\/api\/v1\/users\/self\/course_nicknames\/(\w+)$/, (url, m) => { nicknames.delete(m[1]); return { course_id: m[1], nickname: null }; });
on('GET', /^\/api\/v1\/dashboard\/dashboard_cards$/, () => courses.filter((c) => favorites.has(c.id)).map((c) => ({ id: c.id, shortName: nicknames.get(c.id) || c.name, originalName: c.name, courseCode: c.code, href: `/courses/${c.id}`, term: 'Fall 2026', subtitle: c.section, links: [{ css_class: 'announcements', label: 'Announcements', path: `/courses/${c.id}/announcements` }, { css_class: 'assignments', label: 'Assignments', path: `/courses/${c.id}/assignments` }, { css_class: 'discussions', label: 'Discussions', path: `/courses/${c.id}/discussion_topics` }, { css_class: 'files', label: 'Files', path: `/courses/${c.id}/files` }] })));
on('GET', /^\/api\/v1\/users\/self\/colors$/, () => ({ custom_colors: Object.fromEntries(courses.map((c) => [`course_${c.id}`, c.color])) }));
on('POST', /^\/api\/v1\/users\/self\/favorites\/courses\/(\w+)$/, (url, m) => { favorites.add(m[1]); return { context_id: m[1], context_type: 'Course' }; });
const hoursAgo = (h) => new Date(Date.now() - h * 3600e3).toISOString();
on('GET', /^\/api\/v1\/users\/self\/history$/, () => [
  { asset_name: 'Composition of Functions', asset_readable_category: 'Assignment', asset_icon: 'icon-assignment', context_name: 'F26-MATH 021 20', visited_url: `http://localhost:${port}/courses/101/assignments/1002`, visited_at: hoursAgo(2) },
  { asset_name: 'Lec06-PreQuiz', asset_readable_category: 'Quiz', asset_icon: 'icon-quiz', context_name: 'F26-MATH 021 20', visited_url: '/courses/101/quizzes/9011', visited_at: hoursAgo(5) },
  { asset_name: 'Week 2 Post Class Assignment: GC articles', asset_readable_category: 'Assignment', asset_icon: 'icon-assignment', context_name: 'F26-SPRK 010 103', visited_url: '/courses/104/assignments/4002', visited_at: hoursAgo(30) },
]);
on('GET', /^\/help_links$/, () => [
  { id: 'search_the_canvas_guides', text: 'Search the Canvas Guides', subtext: 'Find answers to common questions', url: 'https://community.canvaslms.com/t5/Canvas/ct-p/canvas', type: 'default', available_to: ['user', 'student'] },
  { id: 'report_a_problem', text: 'Report a Problem', subtext: 'If Canvas misbehaves, tell us about it', url: '#create_ticket', type: 'default', available_to: ['user', 'student'] },
  { id: 'it_help', text: 'IT Help Desk', subtext: 'Campus technology support', url: 'https://it.example.edu/help', type: 'custom', available_to: ['student'] },
]);
on('DELETE', /^\/api\/v1\/users\/self\/favorites\/courses\/(\w+)$/, (url, m) => { favorites.delete(m[1]); return { context_id: m[1] }; });
on('GET', /^\/api\/v1\/planner\/items$/, (url) => {
  // like Canvas: context_codes[] narrows the answer to those contexts; the student's own items
  // (a note without a course, a personal event) live under user_<id>
  const codes = url.searchParams.getAll('context_codes[]');
  const items = codes.length ? plannerItems().filter((it) => codes.includes(it.course_id ? `course_${it.course_id}` : 'user_7')) : plannerItems();
  return filterDates(items, url, 'plannable_date');
});
on('GET', /^\/api\/v1\/planner_notes$/, (url) => filterDates(notes.slice(), url, 'todo_date')); // (like Canvas: start_date / end_date narrow it by todo_date)
on('POST', /^\/api\/v1\/planner_notes$/, (url, m, body) => { const n = { id: `note${++noteSeq}`, title: String(body.title || ''), todo_date: body.todo_date || null, course_id: body.course_id || null, details: body.details || '', workflow_state: 'active', user_id: 'self' }; notes.push(n); return n; });
on('DELETE', /^\/api\/v1\/planner_notes\/(\w+)$/, (url, m) => { const i = notes.findIndex((n) => n.id === m[1]); if (i < 0) return {}; const [n] = notes.splice(i, 1); return n; });
on('GET', /^\/api\/v1\/planner\/overrides$/, () => [...overrides.values()]);
on('POST', /^\/api\/v1\/planner\/overrides$/, (url, m, body) => {
  if (overrides.has(`${body.plannable_type}:${body.plannable_id}`)) return { __status: 400, errors: { plannable_id: [{ message: 'has already been taken' }] } }; // (Canvas keeps one override per item: a second is refused, whatever its flags)
  const ov = { id: `ov${overrides.size + 1}`, plannable_type: body.plannable_type, plannable_id: body.plannable_id, marked_complete: !!body.marked_complete, dismissed: !!body.dismissed };
  overrides.set(`${body.plannable_type}:${body.plannable_id}`, ov);
  return ov;
});
on('PUT', /^\/api\/v1\/planner\/overrides\/(\w+)$/, (url, m, body) => { for (const ov of overrides.values()) if (ov.id === m[1]) { Object.assign(ov, body); return ov; } return {}; });
on('GET', /^\/api\/v1\/users\/self\/activity_stream\/summary$/, () => [{ type: 'Announcement', unread_count: 3, count: 5 }, { type: 'Conversation', unread_count: 1, count: 2 }, { type: 'DiscussionTopic', unread_count: 4, count: 6 }]);
on('GET', /^\/api\/v1\/users\/self\/activity_stream$/, () => [
  { id: 'a1', type: 'Announcement', announcement_id: '8001', title: 'Prerequisite Skills Test', message: '<p>Good morning everyone, the results from the Skills_Check test have been posted…</p>', course_id: '101', context_type: 'Course', read_state: false, updated_at: ago(6 * D), html_url: '/courses/101/announcements/8001' },
  { id: 'a2', type: 'DiscussionTopic', discussion_topic_id: '7003', title: 'Is there any discussion happening this week?', message: '<p>Last post by Alan Aguilar.</p>', course_id: '101', context_type: 'Course', read_state: false, updated_at: ago(18 * H), total_root_discussion_entries: 23, html_url: '/courses/101/discussion_topics/7003' },
  { id: 'a3', type: 'Submission', title: 'Lec05-PreQuiz graded — 19 / 19', message: '<p>Effort group.</p>', course_id: '101', context_type: 'Course', read_state: true, updated_at: ago(D), html_url: '/courses/101/assignments/1007', assignment_id: '1007', score: 19, grade: '19', posted_at: ago(D), workflow_state: 'graded', assignment: { id: '1007', name: 'Lec05-PreQuiz', points_possible: 19 } },
  // marked but held back (posted_at null, like the assignment's own submission): the score is not news yet
  { id: 'a8', type: 'Submission', title: 'Functions and Their Representations', message: '', course_id: '101', context_type: 'Course', read_state: true, updated_at: ago(2 * D), html_url: '/courses/101/assignments/1006', assignment_id: '1006', score: 30, grade: '30', posted_at: null, workflow_state: 'graded', assignment: { id: '1006', name: 'Functions and Their Representations', points_possible: 30 } },
  { id: 'a6', type: 'Submission', title: 'Dis00', message: '', course_id: '101', context_type: 'Course', read_state: true, updated_at: ago(D + 2 * H), html_url: '/courses/101/assignments/1001', assignment_id: '1001', score: null, grade: null, assignment: { id: '1001', name: 'Dis00', points_possible: 10 }, submission_comments: [{ author_name: 'Joon', comment: 'Good use of interval notation here.', created_at: ago(D + 2 * H) }] },
  { id: 'a7', type: 'Message', title: 'Chemistry placement window closes Sep 16', message: '<p>One attempt remaining.</p>', notification_category: 'Due Date', course_id: '101', context_type: 'Course', read_state: true, updated_at: ago(3 * D), html_url: '/courses/101' },
  { id: 'a4', type: 'Conversation', title: 'No submission for Acknowledge the UC Merced Student Attestation', message: '<p>Hello Bobcat! You are receiving this message because our records show…</p>', conversation_id: 'c1', read_state: false, updated_at: ago(9 * D), html_url: '/conversations?id=c1' },
  { id: 'a5', type: 'Announcement', announcement_id: '8005', title: 'Field site sign-ups', message: '<p>Sign up for a field site by Friday.</p>', course_id: '104', context_type: 'Course', read_state: false, updated_at: ago(D), html_url: '/courses/104/announcements/8005' },
]);
// the Announcements API: every announcement across the given courses, with its read state
// Wikipedia's opensearch, standing in for the Search everything box (the background is pointed here by dev:wikiBase)
on('GET', /^\/w\/api\.php$/, (url) => { const q = url.searchParams.get('search') || ''; return [q, [`${q} (article)`, `Theory of ${q}`], ['An article.', 'A theory.'], [`https://en.wikipedia.org/wiki/${encodeURIComponent(q)}`, `https://en.wikipedia.org/wiki/Theory_of_${encodeURIComponent(q)}`]]; });
on('GET', /^\/api\/v1\/announcements$/, (url) => {
  const codes = url.searchParams.getAll('context_codes[]');
  const out = [];
  for (const [cid, list] of Object.entries(announcements)) if (codes.includes(`course_${cid}`)) for (const t of list) out.push({ ...t, context_code: `course_${cid}`, html_url: `/courses/${cid}/announcements/${t.id}` });
  return out.sort((a, b) => new Date(b.posted_at) - new Date(a.posted_at));
});
on('PUT', /^\/api\/v1\/users\/self\/colors\/course_(\w+)$/, (url, m, body) => { const c = courseById(m[1]); if (!c || !body.hexcode) return null; c.color = body.hexcode.startsWith('#') ? body.hexcode : `#${body.hexcode}`; return { hexcode: c.color }; });
on('GET', /^\/api\/v1\/conversations\/unread_count$/, () => ({ unread_count: String(conversations.filter((c) => c.workflow_state === 'unread').length) }));
on('GET', /^\/api\/v1\/conversations$/, (url) => { const scope = url.searchParams.get('scope'); const f = url.searchParams.getAll('filter[]')[0]; return conversations.filter((c) => (!scope || (scope === 'unread' ? c.workflow_state === 'unread' : scope === 'starred' ? c.starred : true)) && (!f || c.context_code === f)).map(({ messages, ...c }) => c); });
on('GET', /^\/api\/v1\/conversations\/(\w+)$/, (url, m) => conversations.find((c) => c.id === m[1]) || null);
on('PUT', /^\/api\/v1\/conversations\/(\w+)$/, (url, m, body) => { const c = conversations.find((x) => x.id === m[1]); if (c && body.conversation) Object.assign(c, body.conversation); return c; });
// a message's files: the ones uploaded to the student's own files (attachment_ids), as Canvas lists them on the message
const messageFiles = (body) => (Array.isArray(body.attachment_ids) ? body.attachment_ids : []).map((id) => storedFiles.get(String(id))).filter(Boolean);
on('POST', /^\/api\/v1\/conversations\/(\w+)\/add_message$/, (url, m, body) => { const c = conversations.find((x) => x.id === m[1]); c.messages.unshift({ id: `m${Date.now()}`, author_id: '7', created_at: new Date().toISOString(), body: body.body, attachments: messageFiles(body) }); c.last_message = body.body; c.last_message_at = new Date().toISOString(); c.message_count = c.messages.length; return c; });
on('POST', /^\/api\/v1\/conversations$/, (url, m, body) => { const c = { id: `c${conversations.length + 1}`, subject: body.subject || '(no subject)', workflow_state: 'read', last_message: body.body, last_message_at: new Date().toISOString(), starred: false, context_code: body.context_code, participants: [{ id: '7', name: 'Sam Student' }, ...(body.recipients || []).map((r) => ({ id: r, name: `User ${r}` }))], messages: [{ id: 'mx', author_id: '7', created_at: new Date().toISOString(), body: body.body, attachments: messageFiles(body) }] }; conversations.unshift(c); return [c]; });
// like Canvas: a person's row says which courses you share (common_courses, by course id); a course's how many people it reaches
// (2.99.155: made-up people more, so a search for "an" finds several)
on('GET', /^\/api\/v1\/search\/recipients$/, (url) => { const q = (url.searchParams.get('search') || '').toLowerCase(); return [{ id: 't101', name: 'Yue Lei', common_courses: { 101: ['TeacherEnrollment'] } }, { id: 'u2', name: 'Alan Aguilar', common_courses: { 101: ['StudentEnrollment'], 102: ['StudentEnrollment'] } }, { id: 'u31', name: 'Dana Whitfield', common_courses: { 101: ['StudentEnrollment'] } }, { id: 'u32', name: 'Hana Okafor', common_courses: { 102: ['StudentEnrollment'] } }, { id: 'u33', name: 'Jordan Alvarez', common_courses: { 101: ['TaEnrollment'] } }, { id: 'course_101', name: 'F26-MATH 021 20', user_count: 120, type: 'context' }].filter((r) => r.name.toLowerCase().includes(q)); });
const groupList = [{ id: '66729', name: 'Attestation Fall 2026 1', course_id: '201', members_count: 4, group_category: { name: 'Attestation' }, description: '<p>Complete the student attestation with your group.</p>', context_type: 'Course' }, { id: '66730', name: 'Study group B', course_id: '301', members_count: 5, context_type: 'Course' }];
on('GET', /^\/api\/v1\/users\/self\/groups$/, () => (mockConfig.groupsFail ? { __status: 500, errors: [{ message: 'groups are having a moment' }] } : groupList));
on('GET', /^\/api\/v1\/groups\/(\w+)\/tabs$/, (url, m) => [['home', 'Home', ''], ['announcements', 'Announcements', '/announcements'], ['pages', 'Pages', '/pages'], ['people', 'People', '/users'], ['discussions', 'Discussions', '/discussion_topics'], ['files', 'Files', '/files'], ['conferences', 'BigBlueButton', '/conferences'], ['collaborations', 'Collaborations', '/collaborations']].map(([id, label, seg], i) => ({ id, label, html_url: `/groups/${m[1]}${seg}`, type: 'internal', position: i + 1, visibility: 'public' })));
on('GET', /^\/api\/v1\/groups\/(\w+)\/activity_stream$/, (url, m) => [{ id: 'ga1', type: 'Announcement', title: 'Attestation due Friday', message: '<p>Please complete it by Friday.</p>', read_state: false, updated_at: ago(2 * D), html_url: `/groups/${m[1]}/announcements/8801` }]);
on('GET', /^\/api\/v1\/groups\/(\w+)\/front_page$/, () => ({ errors: [{ message: 'No front page' }] }));
on('GET', /^\/api\/v1\/groups\/(\w+)\/discussion_topics$/, (url, m) => (url.searchParams.get('only_announcements') === 'true' ? [{ id: '8801', title: 'Attestation due Friday', posted_at: ago(2 * D), read_state: 'unread', author: { display_name: 'Halley Smith' }, message: '<p>Please complete it by Friday.</p>' }] : [{ id: '8802', title: 'Introductions', posted_at: ago(3 * D), last_reply_at: ago(D), unread_count: 2, discussion_subentry_count: 3, read_state: 'unread', message: '<p>Say hi to your group.</p>' }]).map((t) => ({ ...t, html_url: `/groups/${m[1]}/discussion_topics/${t.id}` })));
on('GET', /^\/api\/v1\/groups\/(\w+)\/discussion_topics\/(\w+)\/view$/, () => viewFor('none'));
on('GET', /^\/api\/v1\/groups\/(\w+)\/discussion_topics\/(\w+)$/, (url, m) => ({ id: m[2], title: m[2] === '8801' ? 'Attestation due Friday' : 'Introductions', posted_at: ago(2 * D), author: { display_name: 'Halley Smith' }, message: '<p>Say hi to your group.</p>', html_url: `/groups/${m[1]}/discussion_topics/${m[2]}`, locked: false, attachments: [] }));
on('GET', /^\/api\/v1\/groups\/(\w+)\/users$/, () => [{ id: 'u2', name: 'Alan Aguilar', sortable_name: 'Aguilar, Alan', avatar_url: null }, { id: '7', name: 'Sam Student', sortable_name: 'Student, Sam', avatar_url: null }]);
on('GET', /^\/api\/v1\/groups\/(\w+)\/pages$/, () => [{ url: 'group-notes', title: 'Group notes', front_page: false, created_at: ago(5 * D), updated_at: ago(D) }]);
on('GET', /^\/api\/v1\/groups\/(\w+)\/pages\/([^/]+)$/, () => ({ url: 'group-notes', title: 'Group notes', body: '<p>Meeting Tuesday.</p>', created_at: ago(5 * D), updated_at: ago(D) }));
on('GET', /^\/api\/v1\/groups\/(\w+)\/folders\/root$/, (url, m) => ({ id: `rg${m[1]}`, name: 'group files', full_name: 'group files', context_id: m[1] }));
on('GET', /^\/api\/v1\/groups\/(\w+)$/, (url, m) => { const g = groupList.find((x) => x.id === m[1]); return g ? { ...g, avatar_url: null } : null; });
function ltiSubmission(id, base, possible) {
  const launch = (n) => `https://quiz-lti.example.com/lti/launch?participant_session_id=27536${n}&quiz_session_id=27772${n}`;
  const when = (d) => new Date(Date.now() - d * 86400000).toISOString();
  return {
    ...base, workflow_state: 'graded', submitted_at: when(1), graded_at: when(1), posted_at: when(1), attempt: 2, score: possible * 0.98, grade: String(possible * 0.98),
    submission_type: 'basic_lti_launch', url: launch(2), attachments: undefined, missing: false,
    submission_history: [
      { attempt: 1, submitted_at: when(3), submission_type: 'basic_lti_launch', url: launch(1), score: possible * 0.6, late: false },
      { attempt: 2, submitted_at: when(1), submission_type: 'basic_lti_launch', url: launch(2), score: possible * 0.98, late: false },
    ],
  };
}
// test-only switches: POST /__mock/config {"calendarFail": true} — cacheable: API answers carry a ten-minute max-age
const mockConfig = { calendarFail: false, cacheable: false, bareSequence: false };

// ---- a school's sign-in (--login, or POST /__mock/config {"login": true}) ----------------------------------------
// For the apps' sign-in pictures and tests: every page and API answer needs the session cookie the sign-in sets. Without
// it, pages go to /login/canvas — Canvas's own form — and the API answers 401. Any login with the password "demo" gets
// in; the login "slow" takes twelve seconds about it (the apps' "Logging you in"); "code" is sent on to a one-time code
// page first (a step the apps hand over to the student); any other password is refused with Canvas's words.
const loginMode = process.argv.includes('--login') || process.env.MOCK_LOGIN === '1';
const cookiesOf = (req) => Object.fromEntries((req.headers.cookie || '').split(';').map((p) => p.trim()).filter(Boolean).map((p) => { const i = p.indexOf('='); return i < 0 ? [p, ''] : [p.slice(0, i), p.slice(i + 1)]; }));
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
const loginCss = `body{margin:0;min-height:100vh;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;background:#394B58;display:flex;align-items:center;justify-content:center;color:#2d3b45}
.ic-Login{background:#fff;border-radius:6px;box-shadow:0 2px 12px rgba(0,0,0,.3);width:400px;max-width:92vw;padding:28px 32px 24px;box-sizing:border-box}
.ic-Login-header__logo{font-size:24px;font-weight:700;color:#0b2b52;margin:0 0 20px;text-align:center}
.ic-Label{display:block;font-size:14px;font-weight:600;margin:0 0 6px}
.ic-Input{width:100%;box-sizing:border-box;border:1px solid #c7cdd1;border-radius:3px;padding:8px 10px;font-size:16px;height:40px;margin:0 0 16px;box-shadow:inset 0 1px 1px rgba(0,0,0,.075)}
.ic-Input:focus{border-color:#0374b5;box-shadow:0 0 0 2px #0374b5;outline:none}
.ic-Login__actions{display:flex;align-items:center;justify-content:space-between;gap:12px}
.ic-Login__actions-left{font-size:13px;display:flex;flex-direction:column;gap:6px}
.ic-Login__forgot{color:#0374b5;text-decoration:none}
.Button--login{background:#0374b5;color:#fff;border:0;border-radius:3px;padding:10px 20px;font-size:16px;cursor:pointer}
.ic-flash-error{background:#fdf2f2;border:1px solid #e0061f;color:#8a0c1e;border-radius:3px;padding:10px 12px;margin:0 0 16px;font-size:14px}
.ic-Login__note{font-size:13px;color:#6b7780;margin:14px 0 0;text-align:center}`;
function loginPage({ error = '', user = '' } = {}) {
  return `<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>Log In to Canvas</title><meta name="viewport" content="width=device-width, initial-scale=1"><style>${loginCss}</style></head>
<body class="ic-Login-Body"><div class="ic-Login"><h1 class="ic-Login-header__logo">Mock University</h1>
${error ? `<div class="ic-flash-error" role="alert">${esc(error)}</div>` : ''}
<form id="login_form" action="/login/canvas" method="post" accept-charset="UTF-8">
<input type="hidden" name="authenticity_token" value="${esc(CSRF)}">
<label class="ic-Label" for="pseudonym_session_unique_id">Login</label>
<input type="text" name="pseudonym_session[unique_id]" id="pseudonym_session_unique_id" class="ic-Input" autocomplete="username" autocapitalize="none" value="${esc(user)}">
<label class="ic-Label" for="pseudonym_session_password">Password</label>
<input type="password" name="pseudonym_session[password]" id="pseudonym_session_password" class="ic-Input" autocomplete="current-password">
<div class="ic-Login__actions"><div class="ic-Login__actions-left"><label><input type="checkbox" name="pseudonym_session[remember_me]" id="pseudonym_session_remember_me" value="1"> Stay signed in</label><a class="ic-Login__forgot" href="#">Forgot Password?</a></div><button type="submit" class="Button Button--login">Log In</button></div>
</form><p class="ic-Login__note">A mock sign-in: any login with the password “demo”.</p></div></body></html>`;
}
function codePage() {
  return `<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>Verify it’s you</title><meta name="viewport" content="width=device-width, initial-scale=1"><style>${loginCss}</style></head>
<body><div class="ic-Login"><h1 class="ic-Login-header__logo">Mock University</h1><p style="font-size:15px;margin:0 0 16px">We sent a code to your phone. Enter it to finish signing in.</p>
<form id="code_form" action="/login/code" method="post" accept-charset="UTF-8">
<label class="ic-Label" for="code">Verification code</label>
<input type="text" name="code" id="code" class="ic-Input" inputmode="numeric" autocomplete="one-time-code" placeholder="123 456">
<div class="ic-Login__actions"><span></span><button type="submit" class="Button Button--login">Verify</button></div>
</form></div></body></html>`;
}
/** The sign-in's gate, when it is on: true when this request was answered by it. */
function signInGate(req, res, path, raw) {
  if (!(loginMode || mockConfig.login)) return false;
  const html = (status, body, headers = {}) => { res.writeHead(status, { 'content-type': 'text/html; charset=utf-8', ...headers }); res.end(body); return true; };
  const go = (location, headers = {}) => { res.writeHead(302, { location, ...headers }); res.end(); return true; };
  if (path === '/login/canvas') {
    if (req.method !== 'POST') return html(200, loginPage());
    const p = new URLSearchParams(raw);
    const user = p.get('pseudonym_session[unique_id]') || '';
    const pass = p.get('pseudonym_session[password]') || '';
    const answer = () => {
      if (pass !== 'demo') return html(200, loginPage({ error: 'Please verify your username or password and try again.', user }));
      if (user === 'code') return go('/login/code', { 'set-cookie': 'mock_pending=1; Path=/' });
      return go('/', { 'set-cookie': 'mock_session=1; Path=/' });
    };
    if (user === 'slow') setTimeout(answer, 12000); else answer();
    return true;
  }
  if (path === '/login/code') {
    if (req.method === 'POST') return go('/', { 'set-cookie': 'mock_session=1; Path=/' });
    return html(200, codePage());
  }
  if (cookiesOf(req).mock_session === '1') return false;
  if (path.startsWith('/api/')) { res.writeHead(401, { 'content-type': 'application/json; charset=utf-8' }); res.end(JSON.stringify({ status: 'unauthenticated', errors: [{ message: 'user authorization required' }] })); return true; }
  if (req.method === 'GET' && !path.startsWith('/dist/') && !path.startsWith('/images/') && !path.startsWith('/__mock/') && !path.startsWith('/feeds/')) return go('/login/canvas'); // (a calendar feed carries its own key, as Canvas's does)
  return false;
}
// ({"forgetSubmissions": true}: what was handed in and the quizzes begun since the start are forgotten — a picture taken
//  twice, in light and in dark, starts from the same place each time)
const seededQuizSubs = [...quizSubs].map(([k, v]) => [k, [...v]]);
on('POST', /^\/__mock\/config$/, (url, m, { forgetSubmissions, ...body }) => {
  if (forgetSubmissions) {
    apiSubmissions.clear();
    quizSubs.clear();
    for (const [k, v] of seededQuizSubs) quizSubs.set(k, [...v]);
  }
  return Object.assign(mockConfig, body);
});
// test-only: the last API request as it arrived (its headers say whether the extension asked for a fresh answer)
let lastApi = null;
on('GET', /^\/__mock\/last-api$/, () => lastApi);
// test-only: a grade lands from elsewhere (a tool's frame, a teacher) — an assignment's score, a course's total
on('POST', /^\/__mock\/score$/, (url, m, body) => {
  if (body.assignmentId != null) scoreOverrides.set(String(body.assignmentId), body.score);
  if (body.courseId != null && body.courseScore != null) { const c = courseById(body.courseId); if (c) c.score = body.courseScore; }
  return { ok: true };
});
// test-only: put an attempt back to untaken, so Canvas's own take page has something to show
on('POST', /^\/__mock\/reopen-quiz$/, (url, m, body) => {
  const s = (quizSubs.get(String(body.quizId)) || [])[0];
  if (!s) return { __status: 404, errors: [{ message: 'no attempt' }] };
  s.workflow_state = 'untaken';
  return { ok: true };
});
// ---- appointments (Canvas's Scheduler) ---------------------------------------------------------
// one appointment group open to MATH 021: six fifteen-minute times on each of two days, one student
// a time and one time a student. Another student holds one already; Sam holds none until the sheet
// reserves one. A reservation is a child event of its time: Sam's own, on the course's calendar.
const apptGroup = { id: 'ag1', title: 'Research Proposal Feedback Conferences (Online Option)', description: 'Fifteen minutes to go over your research proposal draft before it is due. Bring your outline.', location_name: 'Online (the Zoom link is in the course)', context_codes: ['course_101', 'course_40777'] }; // (attached to another section too, one the student is not in: like Canvas, its code is listed all the same)
const apptSlots = [];
for (const day of [2, 3]) for (let i = 0; i < 6; i++) { const m = 15 * (i + 1); apptSlots.push({ id: `slot${day}_${i}`, start_at: at(day, 11 + Math.floor(m / 60), m % 60), end_at: at(day, 11 + Math.floor((m + 15) / 60), (m + 15) % 60), taken: [] }); }
apptSlots[8].taken.push({ id: 'res_other', user: '9' }); // the third time of the second day, another student's
let resSeq = 0;
const apptChildJson = (s, t) => ({ id: t.id, title: apptGroup.title, description: `<p>${apptGroup.description}</p>`, location_name: apptGroup.location_name, start_at: s.start_at, end_at: s.end_at, all_day: false, context_code: `user_${t.user}`, effective_context_code: 'course_101', context_name: t.user === '7' ? 'Sam Student' : 'Another Student', type: 'event', appointment_group_id: apptGroup.id, appointment_group_url: `/api/v1/appointment_groups/${apptGroup.id}`, parent_event_id: s.id, user: { id: t.user, name: t.user === '7' ? 'Sam Student' : 'Another Student' }, workflow_state: 'active', html_url: `/calendar?event_id=${t.id}` });
const apptSlotJson = (s) => ({ id: s.id, title: apptGroup.title, start_at: s.start_at, end_at: s.end_at, all_day: false, context_code: `appointment_group_${apptGroup.id}`, effective_context_code: 'course_101', type: 'event', appointment_group_id: apptGroup.id, appointment_group_url: `/api/v1/appointment_groups/${apptGroup.id}`, participants_per_appointment: 1, available_slots: Math.max(0, 1 - s.taken.length), reserved: s.taken.some((t) => t.user === '7'), child_events_count: s.taken.length, child_events: s.taken.filter((t) => t.user === '7').map((t) => apptChildJson(s, t)), workflow_state: 'active', html_url: `/calendar?event_id=${s.id}` });
const ownReservations = () => apptSlots.flatMap((s) => s.taken.filter((t) => t.user === '7').map((t) => [s, t]));
on('GET', /^\/api\/v1\/appointment_groups$/, () => [{
  ...apptGroup, location_address: '', participants_per_appointment: 1, max_appointments_per_participant: 1, min_appointments_per_participant: 1, participant_type: 'User', participant_visibility: 'private',
  workflow_state: 'active', requiring_action: !ownReservations().length, appointments_count: apptSlots.length, appointments: apptSlots.map(apptSlotJson),
  reserved_times: ownReservations().map(([s, t]) => ({ id: t.id, start_at: s.start_at, end_at: s.end_at })), start_at: apptSlots[0].start_at, end_at: apptSlots[apptSlots.length - 1].end_at,
  url: `/api/v1/appointment_groups/${apptGroup.id}`, html_url: `/appointment_groups/${apptGroup.id}`, sub_context_codes: [],
}]);
on('POST', /^\/api\/v1\/calendar_events\/(\w+)\/reservations$/, (url, m) => {
  const s = apptSlots.find((x) => x.id === m[1]);
  if (!s) return { __status: 404, errors: [{ message: 'The specified resource does not exist.' }] };
  if (s.taken.length >= 1) return { __status: 400, errors: [{ message: 'Appointment is full' }] };
  if (ownReservations().length >= 1) return { __status: 400, errors: [{ message: 'You have already reserved the maximum number of appointments' }] };
  const t = { id: `res${++resSeq}`, user: '7' };
  s.taken.push(t);
  return apptChildJson(s, t);
});
on('DELETE', /^\/api\/v1\/calendar_events\/(\w+)$/, (url, m) => {
  const own = ownEvents.findIndex((x) => x.id === m[1]);
  if (own >= 0) { const [e] = ownEvents.splice(own, 1); return { ...ownJson(e), workflow_state: 'deleted' }; }
  for (const s of apptSlots) {
    const i = s.taken.findIndex((t) => t.id === m[1] && t.user === '7');
    if (i >= 0) { const [t] = s.taken.splice(i, 1); return { ...apptChildJson(s, t), workflow_state: 'deleted' }; }
  }
  return { __status: 404, errors: [{ message: 'The specified resource does not exist.' }] };
});
// (2.99.107) events on the student's own calendar, as Canvas keeps them: a plan sent out from Simpl (Calendar → Sync → Send plans) lands here
const ownEvents = [];
let ownSeq = 0;
const ownJson = (e) => ({ ...e, all_day: false, context_code: 'user_7', context_name: 'Sam Student', type: 'event', html_url: `/calendar?event_id=${e.id}` });
on('POST', /^\/api\/v1\/calendar_events$/, (url, m, body) => {
  const ce = body?.calendar_event || {};
  if (ce.context_code !== 'user_7') return { __status: 401, errors: [{ message: 'user not authorized to perform that action' }] };
  if (!ce.title || !ce.start_at) return { __status: 400, errors: [{ message: 'start_at and title are required' }] };
  const e = { id: `own${++ownSeq}`, title: String(ce.title), start_at: ce.start_at, end_at: ce.end_at || ce.start_at, description: ce.description || '' };
  ownEvents.push(e);
  return ownJson(e);
});
on('PUT', /^\/api\/v1\/calendar_events\/(own\d+)$/, (url, m, body) => {
  const e = ownEvents.find((x) => x.id === m[1]);
  if (!e) return { __status: 404, errors: [{ message: 'The specified resource does not exist.' }] };
  Object.assign(e, Object.fromEntries(Object.entries(body?.calendar_event || {}).filter(([k]) => ['title', 'start_at', 'end_at', 'description'].includes(k))));
  return ownJson(e);
});
on('GET', /^\/__mock\/own-events$/, () => ownEvents.map(ownJson));
on('GET', /^\/api\/v1\/calendar_events$/, (url) => {
  const codes = url.searchParams.getAll('context_codes[]');
  const type = url.searchParams.get('type') || 'event';
  if (mockConfig.calendarFail) return { __status: 500, errors: [{ message: 'calendar is having a moment' }] };
  // like Canvas: one off-limits context (a restricted course) refuses the whole request
  if (codes.includes('course_202')) return { __status: 401, errors: [{ message: 'user not authorized to perform that action' }] };
  let out = [];
  if (type === 'assignment') {
    for (const c of courses) if (codes.includes(`course_${c.id}`)) for (const a of allAssignments(c.id)) out.push({ id: `assignment_${a.id}`, title: a.name, start_at: a.due_at, end_at: a.due_at, all_day: false, context_code: `course_${c.id}`, context_name: c.name, type: 'assignment', html_url: a.html_url, assignment: { ...a, submission: a.submission } });
  } else {
    if (codes.includes('course_101')) { out.push({ id: 'ev1', title: 'Lec05 lecture', description: '<p>Composition of functions, <b>section 1.4</b>.</p>', location_name: 'COB2 140', location_address: '5200 N Lake Rd', start_at: at(-1, 10, 30), end_at: at(-1, 11, 45), all_day: false, context_code: 'course_101', context_name: 'F26-MATH 021 20', type: 'event', html_url: '/calendar?event_id=ev1' }); out.push({ id: 'ev2', title: 'Midterm 1 review', location_name: 'COB2 140', start_at: at(13, 10, 30), end_at: at(13, 11, 45), all_day: false, context_code: 'course_101', context_name: 'F26-MATH 021 20', type: 'event', html_url: '/calendar?event_id=ev2' }); }
    if (codes.includes('course_102')) out.push({ id: 'ev3', title: 'Week 2 lab', start_at: at(-2, 10, 30), end_at: at(-2, 13, 0), all_day: false, context_code: 'course_102', context_name: 'F26-PHYS 008 01', type: 'event', html_url: '/calendar?event_id=ev3' });
    if (codes.includes('course_104')) out.push({ id: 'ev5', title: 'SPRK 010 seminar', start_at: at(0, 15, 0), end_at: at(0, 16, 15), all_day: false, context_code: 'course_104', context_name: 'F26-SPRK 010 103', type: 'event', html_url: '/calendar?event_id=ev5' }); // a class today, on the calendar (never counted as work due)
    if (codes.includes('course_202')) out.push({ id: 'e1', title: 'Chemistry placement closes', start_at: at(6, 0, 0), end_at: at(6, 23, 59), all_day: true, all_day_date: ymd(6), context_code: 'course_202', context_name: 'Placement Exam: Chemistry', type: 'event', html_url: '/calendar?event_id=e1' });
    // an all-day event made in another time zone: its start_at is that zone's midnight (the evening before, here); the day it names is all_day_date
    if (codes.includes('course_101')) out.push({ id: 'ev6', title: 'Reading day', start_at: at(3, 20, 0), end_at: at(4, 19, 59), all_day: true, all_day_date: ymd(4), context_code: 'course_101', context_name: 'F26-MATH 021 20', type: 'event', html_url: '/calendar?event_id=ev6' });
    // like Canvas: a reservation is the student's own event, returned with the course it is for (effective_context_code) as well as with the personal calendar
    if (codes.includes('course_101') || codes.includes('user_7')) for (const [s2, t] of ownReservations()) out.push(apptChildJson(s2, t));
    if (codes.includes('user_7')) for (const e of ownEvents) out.push(ownJson(e));
    if (codes.includes('user_7')) out.push({ id: 'ev4', title: 'Dentist', start_at: at(2, 15, 0), end_at: at(2, 16, 0), all_day: false, context_code: 'user_7', context_name: 'Sam Student', type: 'event', html_url: '/calendar?event_id=ev4' });
  }
  return filterDates(out, url, 'start_at');
});
// (Mac 1.3.79, Windows 0.3.1: CHEM has Macmillan Learning's tool in its navigation too, under a name of the school's own)
on('GET', /^\/api\/v1\/courses\/(\w+)\/tabs$/, (url, m) => [['home', 'Home', ''], ['announcements', 'Announcements', '/announcements'], ['assignments', 'Assignments', '/assignments'], ['discussions', 'Discussions', '/discussion_topics'], ['grades', 'Grades', '/grades'], ['people', 'People', '/users'], ['pages', 'Pages', '/pages'], ['files', 'Files', '/files'], ['quizzes', 'Quizzes', '/quizzes'], ['modules', 'Modules', '/modules'], ['context_external_tool_9', 'Resources & Policy', '/external_tools/9'], ...(m[1] === '106' ? [['context_external_tool_31', 'Course Materials', '/external_tools/31']] : [])].map(([id, label, seg], i) => ({ id, label, html_url: `/courses/${m[1]}${seg}`, type: id.startsWith('context_external') ? 'external' : 'internal', position: i + 1, visibility: 'public' })));
on('GET', /^\/api\/v1\/courses\/(\w+)\/front_page$/, (url, m) => { const p = (pages[m[1]] || []).find((x) => x.front_page); return p ? { ...p, html_url: `/courses/${m[1]}/pages/${p.url}` } : { errors: [{ message: 'No front page' }] }; }, );
on('GET', /^\/api\/v1\/courses\/(\w+)\/todo$/, (url, m) => allAssignments(m[1]).filter((a) => !a.submission.submitted_at && new Date(a.due_at) > now).slice(0, 5).map((a) => ({ type: 'submitting', assignment: { id: a.id, name: a.name, due_at: a.due_at, html_url: a.html_url, points_possible: a.points_possible }, ignore: `/api/v1/users/self/todo/assignment_${a.id}/submitting?permanent=0`, ignore_permanently: `/api/v1/users/self/todo/assignment_${a.id}/submitting?permanent=1`, html_url: a.html_url, context_type: 'Course', course_id: m[1] })));
on('DELETE', /^\/api\/v1\/users\/self\/todo\//, () => ({ ok: true }));
on('GET', /^\/api\/v1\/courses\/(\w+)\/activity_stream$/, (url, m) => [{ id: 'ca1', type: 'Announcement', title: 'Prerequisite Skills Test', message: '<p>Results posted.</p>', course_id: m[1], read_state: false, updated_at: ago(6 * D), html_url: `/courses/${m[1]}/announcements/8001` }]);
// comments a student leaves on their own submission, kept for the life of the server
const ownComments = new Map();
on('GET', /^\/api\/v1\/courses\/(\w+)\/assignments\/(\w+)\/submissions\/self$/, (url, m) => {
  const sub = (allAssignments(m[1]).find((a) => a.id === m[2]) || {}).submission || null;
  const mine = ownComments.get(`${m[1]}:${m[2]}`) || [];
  if (!sub) return sub;
  // (2.99.139) a comment written in rich text comes as its HTML only with include[]=submission_html_comments; else its words
  const html = url.searchParams.getAll('include[]').includes('submission_html_comments');
  const comments = [...(sub.submission_comments || []), ...mine].map(({ _html, ...cm }) => (html && _html ? { ...cm, comment: _html } : cm));
  return { ...sub, submission_comments: comments };
});
on('PUT', /^\/api\/v1\/courses\/(\w+)\/assignments\/(\w+)\/submissions\/self$/, (url, m, body) => {
  const text = body?.comment?.text_comment;
  if (!text) return { error: 'no comment' };
  const key = `${m[1]}:${m[2]}`;
  const list = ownComments.get(key) || [];
  list.push({ id: `oc${list.length + 1}`, author_id: '7', author_name: 'Sam Student', created_at: new Date().toISOString(), attempt: body.comment.attempt ? Number(body.comment.attempt) : undefined, comment: String(text) });
  ownComments.set(key, list);
  return (allAssignments(m[1]).find((a) => a.id === m[2]) || {}).submission || {};
});
on('GET', /^\/api\/v1\/courses\/(\w+)\/assignments\/(\w+)$/, (url, m) => allAssignments(m[1]).find((a) => a.id === m[2]) || { __status: 404, errors: [{ message: 'The specified resource does not exist.' }] }); // (as Canvas answers for one that is not there)
on('GET', /^\/api\/v1\/courses\/(\w+)\/assignments$/, (url, m) => allAssignments(m[1]));
on('GET', /^\/api\/v1\/courses\/(\w+)\/assignment_groups$/, (url, m) => assignmentGroups(m[1]));
// (2.99.151) a course graded on standards — Canvas's outcomes, on its default mastery scale (POST /__mock/config
// {"standards": true}): PHYS 008's four, three of them marked on its two marked labs, one not yet; the student's own
// rollups (a level on each, as Canvas works it out) and the results behind them, with the work that gave each
const STD_SCALE = [{ points: 4, description: 'Exceeds Mastery' }, { points: 3, description: 'Meets Mastery' }, { points: 2, description: 'Near Mastery' }, { points: 1, description: 'Below Mastery' }, { points: 0, description: 'No Evidence' }];
const STANDARDS = {
  102: [
    { id: '901', title: 'PHYS.1 Describe motion in one dimension', display_name: 'Motion in one dimension', group: 'Mechanics', rollup: 3.65, results: [['2001', 3, 9], ['2018', 4, 9]] },
    { id: '902', title: 'PHYS.2 Apply Newton’s laws to a system', display_name: null, group: 'Mechanics', rollup: 2, results: [['2001', 2, 8]] },
    { id: '903', title: 'PHYS.3 Read and make graphs of motion', display_name: 'Graphs of motion', group: 'Skills', rollup: 4, results: [['2001', 4, 8]] },
    { id: '904', title: 'PHYS.4 Conservation of energy', display_name: 'Conservation of energy', group: 'Energy', rollup: null, results: [] },
  ],
};
const standardsOf = (courseId) => (mockConfig.standards ? STANDARDS[courseId] || [] : []);
// (2.99.158) a course's own grading scheme: WRI 010's, Canvas's familiar one (A from 94, D− from 61)
const SCHEME_7 = { id: 7, title: 'Writing 10 scale', context_type: 'Course', grading_scheme: [['A', 0.94], ['A-', 0.9], ['B+', 0.87], ['B', 0.84], ['B-', 0.8], ['C+', 0.77], ['C', 0.74], ['C-', 0.7], ['D+', 0.67], ['D', 0.64], ['D-', 0.61], ['F', 0]].map(([name, value]) => ({ name, value })) };
on('GET', /^\/api\/v1\/courses\/(\w+)\/grading_standards\/(\w+)$/, (url, m) => (m[1] === '105' && m[2] === '7' ? SCHEME_7 : { __status: 404, errors: [{ message: 'The specified resource does not exist.' }] }));
on('GET', /^\/api\/v1\/courses\/(\w+)\/grading_standards$/, (url, m) => (m[1] === '105' ? [SCHEME_7] : []));
on('GET', /^\/api\/v1\/courses\/(\w+)\/outcome_rollups$/, (url, m) => {
  const list = standardsOf(m[1]);
  return {
    rollups: [{ scores: list.filter((o) => o.rollup !== null).map((o) => ({ score: o.rollup, title: o.title, submitted_at: ago(o.results.length ? Math.min(...o.results.map((r) => r[2])) * D : D), count: o.results.length, hide_points: false, links: { outcome: o.id } })), links: { user: '7', section: 's102', status: 'active' } }],
    linked: {
      outcomes: list.map((o) => ({ id: Number(o.id), title: o.title, display_name: o.display_name, description: `<p>${o.title.replace(/^\S+ /, '')}, as the unit's exam asks it.</p>`, points_possible: 4, mastery_points: 3, ratings: STD_SCALE, calculation_method: 'decaying_average', calculation_int: 65 })),
      outcome_paths: list.map((o) => ({ id: Number(o.id), parts: [{ name: courseById(m[1])?.name || '' }, { name: o.group }, { name: o.title }] })),
    },
  };
});
on('GET', /^\/api\/v1\/courses\/(\w+)\/outcome_results$/, (url, m) => {
  const list = standardsOf(m[1]);
  const work = allAssignments(m[1]);
  const results = list.flatMap((o) => o.results.map(([aid, score, daysAgo], i) => ({ id: Number(`${o.id}${i}`), score, possible: 4, percent: score / 4, mastery: score >= 3, hide_points: false, hidden: false, submitted_or_assessed_at: ago(daysAgo * D), links: { user: '7', learning_outcome: o.id, alignment: `assignment_${aid}`, assignment: `assignment_${aid}` } })));
  const ids = [...new Set(results.map((r) => r.links.alignment))];
  return { outcome_results: results, linked: { alignments: ids.map((id) => { const a = work.find((x) => `assignment_${x.id}` === id); return { id, name: a?.name || id, html_url: `/courses/${m[1]}/assignments/${id.replace('assignment_', '')}` }; }) } };
});
// (2.99.138) one group on its own, without its assignments (an assignment's More Details: what it counts toward)
on('GET', /^\/api\/v1\/courses\/(\w+)\/assignment_groups\/([\w-]+)$/, (url, m) => { const g = assignmentGroups(m[1]).find((x) => String(x.id) === m[2]); if (!g) return null; const { assignments, ...rest } = g; return rest; });
on('GET', /^\/api\/v1\/courses\/(\w+)\/discussion_topics\/(\w+)\/view$/, (url, m) => viewFor(m[2]));
on('POST', /^\/api\/v1\/courses\/(\w+)\/discussion_topics\/(\w+)\/entries$/, (url, m, body) => { const e = { id: `e${Date.now()}`, user_id: '7', created_at: new Date().toISOString(), message: body.message, replies: [] }; entries.set(m[2], [...(entries.get(m[2]) || []), e]); return e; });
on('POST', /^\/api\/v1\/courses\/(\w+)\/discussion_topics\/(\w+)\/entries\/(\w+)\/replies$/, (url, m, body) => ({ id: `e${Date.now()}`, user_id: '7', created_at: new Date().toISOString(), message: body.message }));
on('PUT', /^\/api\/v1\/courses\/(\w+)\/discussion_topics\/(\w+)\/read_all$/, (url, m) => {
  for (const t of [...(announcements[m[1]] || []), ...(discussions[m[1]] || [])]) if (t.id === m[2]) { t.read_state = 'read'; t.unread_count = 0; }
  return { ok: true };
});
on('GET', /^\/api\/v1\/courses\/(\w+)\/discussion_topics\/(\w+)$/, (url, m) => topicFull(m[1], m[2]));
on('GET', /^\/api\/v1\/courses\/(\w+)\/discussion_topics$/, (url, m) => (url.searchParams.get('only_announcements') === 'true' ? (announcements[m[1]] || []) : (discussions[m[1]] || [])).map((t) => ({ ...t, html_url: `/courses/${m[1]}/discussion_topics/${t.id}` })));
on('GET', /^\/api\/v1\/courses\/(\w+)\/users$/, (url, m) => people(m[1]));
on('GET', /^\/api\/v1\/courses\/(\w+)\/sections$/, (url, m) => sections(m[1]));
on('GET', /^\/api\/v1\/courses\/(\w+)\/groups$/, (url, m) => (m[1] === '101' ? [{ id: 'cg1', name: 'Project group 3', members_count: 4, group_category: { name: 'project01' } }] : []));
on('GET', /^\/api\/v1\/courses\/(\w+)\/pages\/([^/]+)$/, (url, m) => (pages[m[1]] || []).find((p) => p.url === decodeURIComponent(m[2])) || null);
on('GET', /^\/api\/v1\/courses\/(\w+)\/pages$/, (url, m) => (pages[m[1]] || []).map(({ body, ...p }) => p));
on('GET', /^\/api\/v1\/courses\/(\w+)\/folders\/root$/, (url, m) => folders[`r${m[1]}`] || { id: `r${m[1]}`, name: 'course files', full_name: 'course files', context_id: m[1] });
on('GET', /^\/api\/v1\/courses\/(\w+)\/folders\/by_path\/(.+)$/, (url, m) => { const path = `course files/${decodeURIComponent(m[2])}`; const f = Object.values(folders).find((x) => x.full_name === path); return f ? [folders[`r${m[1]}`], f] : { errors: [{ message: 'not found' }] }; });
on('GET', /^\/api\/v1\/folders\/(\w+)\/folders$/, (url, m) => Object.values(folders).filter((f) => f.parent_folder_id === m[1]));
on('GET', /^\/api\/v1\/folders\/(\w+)\/files$/, (url, m) => files[m[1]] || []);
// A real PDF written by hand, for the file viewer (pdf.js draws it): pages of Helvetica text, a link on
// the first page (an address) and on the last (to page 1). The syllabus has three pages; any other PDF
// one, its name its title.
function pdfOf(title, pages) {
  const esc = (t) => t.replace(/[\\()]/g, (c) => `\\${c}`);
  const n = pages.length;
  const objs = ['<< /Type /Catalog /Pages 2 0 R >>', `<< /Type /Pages /Kids [${pages.map((_, i) => `${4 + i * 2} 0 R`).join(' ')}] /Count ${n} >>`, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>'];
  const linkUrl = 3 + n * 2 + 1, linkBack = linkUrl + 1;
  pages.forEach((lines, i) => {
    const body = [`BT /F1 22 Tf 72 720 Td (${esc(title)}) Tj ET`, ...lines.map((l, k) => `BT /F1 13 Tf 72 ${676 - k * 24} Td (${esc(l)}) Tj ET`), `BT /F1 10 Tf 72 40 Td (Page ${i + 1} of ${n}) Tj ET`].join('\n');
    const annots = [i === 0 ? `${linkUrl} 0 R` : null, i === n - 1 && n > 1 ? `${linkBack} 0 R` : null].filter(Boolean);
    objs.push(`<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 3 0 R >> >> /Contents ${5 + i * 2} 0 R${annots.length ? ` /Annots [${annots.join(' ')}]` : ''} >>`);
    objs.push(`<< /Length ${Buffer.byteLength(body, 'latin1')} >>\nstream\n${body}\nendstream`);
  });
  objs.push('<< /Type /Annot /Subtype /Link /Rect [72 650 340 668] /Border [0 0 0] /A << /S /URI /URI (https://example.com/syllabus) >> >>');
  objs.push(`<< /Type /Annot /Subtype /Link /Rect [72 34 200 52] /Border [0 0 0] /Dest [4 0 R /XYZ 0 792 0] >>`);
  let out = '%PDF-1.4\n';
  const offs = [];
  objs.forEach((o, i) => { offs.push(Buffer.byteLength(out, 'latin1')); out += `${i + 1} 0 obj\n${o}\nendobj\n`; });
  const xref = Buffer.byteLength(out, 'latin1');
  out += `xref\n0 ${objs.length + 1}\n0000000000 65535 f \n${offs.map((o) => `${String(o).padStart(10, '0')} 00000 n \n`).join('')}trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`;
  return Buffer.from(out, 'latin1');
}
const SYLLABUS = [
  ['Math 21 - Calculus of a Single Variable', 'Course website: example.com/syllabus', 'Instructor: Dr. Rivera, office hours Tuesday 2-4 PM', 'This syllabus describes grading, deadlines and policies.'],
  ['Grading', 'Homework 30%', 'Quizzes 20%', 'Midterm 20%', 'Final exam 30%', 'Late homework loses 10% per day.'],
  ['Schedule', 'Week 1: Limits', 'Week 2: Derivatives', 'Week 3: Applications of derivatives', 'The final exam is cumulative; this syllabus may change.'],
];
const pdfFile = (fid, name) => (fid === 'f1' ? pdfOf('Course Syllabus', SYLLABUS) : pdfOf(String(name || 'Document').replace(/\.pdf$/i, ''), [['This is the whole document.']]));

// a course's files as one list (the search box, /download and /convert), narrowed by search_term the way Canvas narrows it
on('GET', /^\/api\/v1\/courses\/(\w+)\/files$/, (url, m) => { const term = (url.searchParams.get('search_term') || '').toLowerCase(); return Object.values(folders).filter((f) => f.context_id === m[1]).flatMap((f) => files[f.id] || []).filter((f) => !term || `${f.display_name} ${f.filename}`.toLowerCase().includes(term)); });
// one file by id, as the File API gives it (folder_id, and a preview_url only where Canvadocs would provide one: none here)
on('GET', /^\/api\/v1\/files\/(\w+)$/, (url, m) => { for (const [fid, list] of Object.entries(files)) { const f = list.find((x) => x.id === m[1]); if (f) return { ...f, folder_id: fid, preview_url: null, mime_class: (f['content-type'] || '').split('/')[0] }; } return { __status: 404, errors: [{ message: 'not found' }] }; });
on('GET', /^\/api\/v1\/courses\/(\w+)\/quizzes\/(\w+)\/submissions$/, (url, m) => ({ quiz_submissions: (quizSubs.get(m[2]) || []).map(pubSub) }));
// (2.99.155) one question at a time with no going back: Canvas's API will not start the attempt, nor take its answers,
// flags or hand-in, as the real API refuses them — its own page does all of it (startTake, recordAnswer, submitTake)
const sealedQuiz = (courseId, quizId) => { const q = quizzes(courseId).find((x) => x.id === quizId); return !!(q?.one_question_at_a_time && q?.cant_go_back); };
const notSupported = () => ({ __status: 501, errors: [{ message: 'that type of quizzes is not supported yet' }] });
const sealedSub = (s) => !!(s?.course_id && sealedQuiz(s.course_id, s.quiz_id));
on('POST', /^\/api\/v1\/courses\/(\w+)\/quizzes\/(\w+)\/submissions$/, (url, m, body) => (sealedQuiz(m[1], m[2]) ? notSupported() : startAttempt(m[1], m[2], body)));
function startAttempt(courseId, quizId, body) {
  const m = [null, courseId, quizId];
  const list = quizSubs.get(m[2]) || [];
  const q = quizzes(m[1]).find((x) => x.id === m[2]);
  if (!q) return null;
  // a quiz with an access code refuses an attempt without it, the way Canvas does (403, "invalid access code")
  const asg = allAssignments(m[1]).find((x) => x.quiz_id === m[2]);
  if (asg?.quiz_access_code && (body || {}).access_code !== asg.quiz_access_code) return { __status: 403, errors: [{ message: 'invalid access code' }] };
  const s = { id: `qs${m[2]}-${list.length + 1}`, quiz_id: m[2], course_id: m[1], read: {}, user_id: '7', attempt: list.length + 1, started_at: new Date().toISOString(), end_at: q.time_limit ? new Date(Date.now() + q.time_limit * 60e3).toISOString() : null, finished_at: null, workflow_state: 'untaken', validation_token: `tok-${m[2]}-${list.length + 1}`, score: null, kept_score: null, state: {} };
  list.push(s);
  quizSubs.set(m[2], list);
  return { quiz_submissions: [pubSub(s)] };
}
// Canvas refuses the questions of a one-question-at-a-time quiz (its own page shows them), exactly as the real API does
const oneAtATime = (s) => !!(s.course_id && quizzes(s.course_id).find((q) => q.id === s.quiz_id)?.one_question_at_a_time);
on('GET', /^\/api\/v1\/quiz_submissions\/([\w-]+)\/questions$/, (url, m) => {
  const s = findSub(m[1]);
  if (!s) return null;
  if (oneAtATime(s)) return { __status: 400, errors: [{ message: 'Cannot receive one question at a time questions in the API' }] };
  return subQuestions(s);
});
/** A save to the attempt's record (an answer, a flag). Canvas reads the whole record, changes it and
 *  writes it back whole; test-only `saveRace` holds each save between that read and that write, as a
 *  busy server does, so two saves side by side lose the first one's change — as they do on Canvas. */
function backup(s, change) {
  if (!mockConfig.saveRace) { change(s.state); return subQuestions(s); }
  const read = structuredClone(s.state);
  change(read);
  return new Promise((done) => setTimeout(() => { s.state = read; done(subQuestions(s)); }, 150));
}
on('POST', /^\/api\/v1\/quiz_submissions\/([\w-]+)\/questions$/, (url, m, body) => {
  const s = findSub(m[1]);
  if (sealedSub(s)) return notSupported();
  if (!s || body.validation_token !== s.validation_token) return null;
  const refused = codeRefused(s, body);
  if (refused) return refused;
  // like Canvas: every answer is checked before any is kept, and one it refuses turns the whole request away
  const kept = [];
  for (const q of body.quiz_questions || []) {
    const asked = quizQuestionBank(s.quiz_id).find((x) => String(x.id) === String(q.id));
    // Canvas is strict about the shape of a matching answer and says so rather than saving it: a
    // pair's ids are whole numbers, and a string — an id of 0 sent as "0", a missing one sent as
    // "undefined" — is refused with exactly this message.
    const whole = (v) => typeof v === 'number' && Number.isInteger(v);
    if (asked?.question_type === 'matching_question' && Array.isArray(q.answer) && q.answer.some((p2) => !whole(p2?.match_id) || !whole(p2?.answer_id))) {
      return { __status: 400, errors: [{ message: 'match_id must be of type Integer' }] };
    }
    // a file answer names files the student uploaded to their quiz files; anything else is refused
    if (asked?.question_type === 'file_upload_question' && Array.isArray(q.answer) && q.answer.some((id) => !storedFiles.has(String(id)))) {
      return { __status: 400, errors: [{ message: 'invalid attachment' }] };
    }
    kept.push([String(q.id), unhash(asked, q.answer)]);
  }
  return backup(s, (state) => { for (const [id, answer] of kept) state[id] = { ...(state[id] || {}), answer }; });
});
on('PUT', /^\/api\/v1\/quiz_submissions\/([\w-]+)\/questions\/(\w+)\/(flag|unflag)$/, (url, m, body) => { const s = findSub(m[1]); if (!s) return null; if (sealedSub(s)) return notSupported(); const refused = codeRefused(s, body); if (refused) return refused; return backup(s, (state) => { state[m[2]] = { ...(state[m[2]] || {}), flagged: m[3] === 'flag' }; }); });
on('GET', /^\/api\/v1\/courses\/(\w+)\/quizzes\/(\w+)\/submissions\/([\w-]+)\/time$/, (url, m) => { const s = findSub(m[3]); return s ? { end_at: s.end_at, time_left: s.end_at ? Math.round((new Date(s.end_at) - Date.now()) / 1000) : null } : null; });
// test-only: an answer the attempt lost (a save written over by another, as Canvas's whole-record saves can be)
on('POST', /^\/__mock\/lose-answer$/, (url, m, body) => { const s = findSub(body.subId); if (!s) return { __status: 404, errors: [{ message: 'no attempt' }] }; if (s.state[body.questionId]) delete s.state[body.questionId].answer; return { ok: true }; });
on('POST', /^\/api\/v1\/courses\/(\w+)\/quizzes\/(\w+)\/submissions\/([\w-]+)\/complete$/, (url, m) => {
  const s = findSub(m[3]);
  if (!s) return null;
  if (sealedSub(s)) return notSupported();
  return completeAttempt(s);
});
function completeAttempt(s) {
  s.workflow_state = 'complete';
  s.finished_at = new Date().toISOString();
  s.score = quizQuestionBank(s.quiz_id).reduce((sum, q) => sum + (gradeQuestion(q, s.state[q.id]?.answer) ? q.points_possible : 0), 0);
  s.kept_score = s.score;
  return { quiz_submissions: [pubSub(s)] };
}
// the quiz's question set as one attempt saw it (Quiz Questions API): a student reads only a finished attempt whose results are visible
on('GET', /^\/api\/v1\/courses\/(\w+)\/quizzes\/(\w+)\/questions$/, (url, m) => {
  let s = url.searchParams.get('quiz_submission_id') ? findSub(url.searchParams.get('quiz_submission_id')) : null;
  const att = url.searchParams.get('quiz_submission_attempt'); // (Canvas keeps one submission a student and its attempts as versions: the attempt named is the one read)
  if (s && att && Number(att) !== Number(s.attempt)) s = (quizSubs.get(String(s.quiz_id)) || []).find((x) => Number(x.attempt) === Number(att)) || null;
  if (!s) return { __status: 401, errors: [{ message: 'user not authorized to perform that action' }] };
  if (s.workflow_state !== 'complete') return { __status: 401, errors: [{ message: 'Cannot view questions due to quiz settings' }] };
  // ({"reworded": ["90011"]}: that attempt was given a different question under the same id — a question group's draw)
  return quizQuestionBank(m[2]).map(censor).map((q) => ((mockConfig.reworded || []).includes(String(q.id)) ? { ...q, question_text: `<p>A different question drawn for this place: ${q.id}</p>` } : q));
});
// test-only: what the mock holds for an attempt (its read marks, answers and flags)
on('GET', /^\/__mock\/quizsub\/([\w-]+)$/, (url, m) => { const s = findSub(m[1]); return s ? { read: s.read || {}, answers: Object.fromEntries(Object.entries(s.state).map(([k, v]) => [k, v.answer ?? null])), flags: Object.fromEntries(Object.entries(s.state).map(([k, v]) => [k, !!v.flagged])) } : null; });
on('GET', /^\/api\/v1\/courses\/(\w+)\/quizzes\/(\w+)$/, (url, m) => quizzes(m[1]).find((q) => q.id === m[2]) || null);
on('GET', /^\/api\/v1\/courses\/(\w+)\/quizzes$/, (url, m) => quizzes(m[1]));
on('GET', /^\/api\/v1\/courses\/(\w+)\/modules$/, (url, m) => modules[m[1]] || []);
on('GET', /^\/api\/v1\/courses\/(\w+)\/module_item_sequence$/, (url, m) => moduleItemSequence(m[1], url.searchParams.get('asset_type'), url.searchParams.get('asset_id')));
on('PUT', /^\/api\/v1\/courses\/(\w+)\/modules\/(\w+)\/items\/(\w+)\/done$/, (url, m) => setItemDone(m[1], m[2], m[3], true));
on('DELETE', /^\/api\/v1\/courses\/(\w+)\/modules\/(\w+)\/items\/(\w+)\/done$/, (url, m) => setItemDone(m[1], m[2], m[3], false));

// ---- handing work in ------------------------------------------------------------------------
const pendingUploads = new Map(); // upload token -> preflight
const storedFiles = new Map(); // file id -> file json
const progresses = new Map();
let fileSeq = 0;
const homeworkTools = {
  104: [
    { id: 't1', name: 'Box', description: 'Pick a file from your Box drive', homework_submission: { enabled: true, text: 'Box', url: 'https://box.example.com/lti' } },
    { id: 't2', name: 'Office 365', description: 'Attach a Word or PowerPoint file', homework_submission: { enabled: true, text: 'Office 365', url: 'https://o365.example.com/lti' } },
  ],
};
// (Mac 1.3.106) With --alta-launch (or MOCK_ALTA_LAUNCH=1), a Knewton Alta launch goes as a real one does: the address
// Canvas hands over is a page of Canvas's own (not Alta's) whose form sends itself on to Alta — an LTI launch, POSTed —
// and Alta answers it by sending the browser on to the assignment's page: two pages on the way to Alta's, the first on
// Canvas's host. Without it (the apps' pictures, the iPhone app's test school), Alta's page is handed over itself.
const altaLaunchHops = process.argv.includes('--alta-launch') || process.env.MOCK_ALTA_LAUNCH === '1';
// (2.99.166) POST /__mock/config {"oneUseLaunch": true}: the launch goes through Canvas's page as it does with the hops,
// and is good for one load, as Canvas's is — loaded again, Canvas's "Cannot locate launch request" (SR-MXHWVI7G-GBUY)
let oneUseN = 0;
const oneUseSpent = new Set();
const altaLaunch = (course, path) => (altaLaunchHops || mockConfig.oneUseLaunch
  ? `http://localhost:${port}/courses/${course}/external_tools/sessionless_launch?verifier=${mockConfig.oneUseLaunch ? `once-${++oneUseN}` : 'mock-verifier'}&to=${encodeURIComponent(path)}`
  : `http://localhost:${port}${path}`);
// Canvas's sessionless launch: a one-time address the tool opens at the top level (the iPhone app's tool sheet)
on('GET', /^\/api\/v1\/courses\/(\w+)\/external_tools\/sessionless_launch$/, (url, m) => {
  const q = url.searchParams;
  const what = q.get('assignment_id') ? `assignment ${q.get('assignment_id')}` : q.get('module_item_id') ? `module item ${q.get('module_item_id')}` : q.get('id') ? `tool ${q.get('id')}` : 'a launch URL';
  // (Mac 1.3.17) Knewton Alta: Unit 2 launches the stand-in for Alta's assignment player
  if (['4003', '4010', '4011', '4012', '1090'].includes(q.get('assignment_id'))) return { id: '9', name: 'Knewton Alta', url: altaLaunch(m[1], '/mock-alta/learn/course/c1/assignment/a1') };
  // (Mac 1.3.66) a Macmillan Learning assignment, for its popup
  if (q.get('assignment_id') === '4005') return { id: '9', name: 'Macmillan Learning', url: `http://localhost:${port}/mock-macmillan/assignment/a1` };
  // (Mac 1.3.197, Windows 0.3.92) the same, opened on its first question already solved, for Simpl's look of it
  if (q.get('assignment_id') === '4006') return { id: '9', name: 'Macmillan Learning', url: `http://localhost:${port}/mock-macmillan/assignment/a1?state=answered` };
  // (Mac 1.3.203, Windows 0.3.99) CHEM's Macmillan pre-lecture placed in a module, for its popup from the course's Modules
  if (q.get('module_item_id') === 'i61') return { id: '31', name: 'Macmillan Learning', url: `http://localhost:${port}/mock-macmillan/assignment/a1` };
  // (Mac 1.3.198, Windows 0.3.93) an ALEKS assignment: its learning page, a wrong answer checked (?state=wrong)
  if (q.get('assignment_id') === '4007') return { id: '9', name: 'ALEKS', url: `http://localhost:${port}/mock-aleks/learn?state=wrong` };
  // (Mac 1.3.59) an Alta assignment that opens on its cover, for the popup's start screen
  if (q.get('assignment_id') === '4004') return { id: '9', name: 'Knewton Alta', url: altaLaunch(m[1], '/mock-alta/learn/course/c1/assignment/a4/cover') };
  // (Mac 1.3.104 / Windows 0.3.24) a tool Canvas will not launch this way (as Smartwork, an LTI 1.3 tool, at the owner's
  // school): the app opens Canvas's own page for it, whose launch waits behind "Load … in a new window"
  if (q.get('id') === '20') return { __status: 400, errors: [{ message: 'A sessionless launch is not supported for this tool' }] };
  // (Windows 0.3.1) a tool whose page frames another site's, both with a dark look of their own
  if (q.get('id') === '19') return { id: '19', name: 'Framed tool', url: `http://localhost:${port}/mock-tool-framed` };
  return { id: q.get('id') || '9', name: 'Resources & Policy', url: `http://localhost:${port}/mock-tool?for=${encodeURIComponent(what)}&course=${m[1]}` };
});
on('GET', /^\/api\/v1\/courses\/(\w+)\/external_tools$/, (url, m) => (url.searchParams.get('placement') === 'homework_submission' ? homeworkTools[m[1]] || [] : []));
on('POST', /^\/api\/v1\/courses\/(\w+)\/assignments\/(\w+)\/submissions\/self\/files$/, (url, m, body) => {
  const a = allAssignments(m[1]).find((x) => x.id === m[2]);
  if (!a) return null;
  if (body.url) { // upload via URL: Canvas fetches the file itself and reports through a Progress
    const id = `uf${++fileSeq}`;
    storedFiles.set(id, { id, display_name: body.name || 'file', filename: body.name || 'file', size: 421888, 'content-type': body.content_type || 'application/pdf', url: `/files/${id}/download`, from_url: body.url });
    progresses.set(`p${id}`, { id: `p${id}`, workflow_state: 'completed', tag: 'upload_via_url', results: { id } });
    return { progress: { id: `p${id}`, workflow_state: 'queued', tag: 'upload_via_url' } };
  }
  const token = `tok${++fileSeq}`;
  pendingUploads.set(token, { name: body.name, size: body.size, content_type: body.content_type });
  return { upload_url: `http://localhost:${port}/__upload/${token}`, upload_params: { key: `submissions/${token}`, acl: 'private', success_action_status: '201' }, file_param: 'file' };
});
// a file for a quiz's file-upload question: the student's own quiz files, the same preflight and storage step
on('POST', /^\/api\/v1\/courses\/(\w+)\/quizzes\/(\w+)\/quiz_submissions\/self\/files$/, (url, m, body) => {
  if (!quizzes(m[1]).some((q) => q.id === m[2])) return null;
  const token = `tok${++fileSeq}`;
  pendingUploads.set(token, { name: body.name, size: body.size, content_type: body.content_type });
  return { upload_url: `http://localhost:${port}/__upload/${token}`, upload_params: { key: `quiz_submissions/${token}`, acl: 'private', success_action_status: '201' }, file_param: 'file' };
});
// a file for an Inbox message or a reply: the student's own "conversation attachments" folder, the same preflight and storage step
on('POST', /^\/api\/v1\/users\/self\/files$/, (url, m, body) => {
  const token = `tok${++fileSeq}`;
  pendingUploads.set(token, { name: body.name, size: body.size, content_type: body.content_type, folder: body.parent_folder_path || '' });
  return { upload_url: `http://localhost:${port}/__upload/${token}`, upload_params: { key: `users/${token}`, acl: 'private', success_action_status: '201' }, file_param: 'file' };
});
// the storage step: a multipart POST with no CSRF token, like S3 or inst-fs; the file is the last field
on('POST', /^\/__upload\/(\w+)$/, (url, m, body, raw, bin) => {
  const pre = pendingUploads.get(m[1]);
  if (!pre) return null;
  const boundary = raw.slice(0, raw.indexOf('\r\n'));
  const part = raw.split(boundary).find((p) => /filename="/.test(p)) || '';
  const fname = (part.match(/filename="([^"]*)"/) || [])[1] || pre.name;
  const bytes = part.slice(part.indexOf('\r\n\r\n') + 4).replace(/\r\n$/, '');
  const id = `uf${++fileSeq}`;
  if (bin?.length) { // (2.99.135) the file's own bytes, kept for a suite to read back (GET /__mock/uploaded/<id>), a byte a character
    const b = bin.map((c) => c.toString('latin1')).join(''), bnd = b.slice(0, b.indexOf('\r\n'));
    const p2 = b.split(bnd).find((x) => /filename="/.test(x)) || '';
    uploadedBytes.set(id, p2.slice(p2.indexOf('\r\n\r\n') + 4).replace(/\r\n$/, ''));
  }
  storedFiles.set(id, { id, display_name: fname, filename: fname, size: bytes.length, 'content-type': pre.content_type || 'application/octet-stream', url: `/files/${id}/download` });
  pendingUploads.delete(m[1]);
  return storedFiles.get(id);
});
on('GET', /^\/api\/v1\/progress\/(\w+)$/, (url, m) => progresses.get(m[1]) || null);
const uploadedBytes = new Map();
on('GET', /^\/__mock\/uploaded\/(\w+)$/, (url, m) => (uploadedBytes.has(m[1]) ? { id: m[1], size: uploadedBytes.get(m[1]).length, latin1: uploadedBytes.get(m[1]) } : null));
on('POST', /^\/api\/v1\/courses\/(\w+)\/assignments\/(\w+)\/submissions$/, (url, m, body) => {
  const a = allAssignments(m[1]).find((x) => x.id === m[2]);
  if (!a) return null;
  const s = body.submission || {};
  const type = s.submission_type === 'basic_lti_launch' ? 'online_url' : s.submission_type;
  if (!a.submission_types.includes(type)) return { __status: 400, errors: [{ message: `this assignment does not accept ${s.submission_type}` }] };
  if (type === 'online_upload' && (!Array.isArray(s.file_ids) || !s.file_ids.length || !s.file_ids.every((id) => storedFiles.has(String(id))))) return { __status: 400, errors: [{ message: 'no such file' }] };
  if (type === 'online_upload' && a.allowed_extensions.length && !s.file_ids.every((id) => a.allowed_extensions.includes(String(storedFiles.get(String(id)).display_name).split('.').pop().toLowerCase()))) return { __status: 400, errors: [{ message: 'file type not allowed' }] };
  if (type === 'online_text_entry' && !s.body) return { __status: 400, errors: [{ message: 'body is required' }] };
  if (type === 'online_url' && !s.url) return { __status: 400, errors: [{ message: 'url is required' }] };
  if (a.allowed_attempts > 0 && (a.submission.attempt || 0) >= a.allowed_attempts) return { __status: 400, errors: [{ message: 'no attempts left' }] };
  const when = new Date();
  const sub = {
    ...a.submission, workflow_state: 'submitted', submitted_at: when.toISOString(), attempt: (a.submission.attempt || 0) + 1, submission_type: s.submission_type,
    body: s.body || null, url: s.url || null, attachments: (s.file_ids || []).map((id) => storedFiles.get(String(id))), late: when > new Date(a.due_at), score: null, grade: null, graded_at: null,
    submission_comments: [...(a.submission.submission_comments || []), ...(body.comment?.text_comment ? [{ author_name: 'Sam Student', created_at: when.toISOString(), comment: body.comment.text_comment }] : [])],
  };
  // Canvas keeps every attempt in submission_history; each hand-in adds its own
  sub.submission_history = [...(a.submission.submission_history || []).filter((x) => x && x.attempt), { attempt: sub.attempt, submitted_at: sub.submitted_at, submission_type: sub.submission_type, body: sub.body, url: sub.url, attachments: sub.attachments, score: null, late: sub.late }];
  apiSubmissions.set(a.id, sub);
  return sub;
});
on('GET', /^\/api\/v1\/courses\/(\w+)$/, (url, m) => { const c = courseById(m[1]); if (c?.restricted) return { id: c.id, access_restricted_by_date: true }; if (c?.concluded) return { ...fullCourse(c), enrollments: [] }; return c ? { ...fullCourse(c), syllabus_body: '<h2>Syllabus</h2><p>Lectures MWF 10:30. Midterm 1 in week 5, Midterm 2 in week 9, final in finals week. Late work loses 10% per day.</p>' } : null; });

// ---- a stand-in for CloudConvert (api.cloudconvert.com/v2), for the converter's cloud engine ---
// The key `cc-test-key` is the one that works. A job is one poll of "processing", then finished;
// a file whose name says "bad" fails the way the service fails one. /cc/__log lists what came up.
const CC_KEY = 'cc-test-key';
const ccJobs = new Map();
const ccLog = [];
const TINY_PDF = Buffer.from('%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj\n3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 200]>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF\n');
const ccJson = (res, data, status = 200) => { res.writeHead(status, { 'content-type': 'application/json' }); res.end(JSON.stringify(data)); }; // (plain JSON: no Canvas prefix on another host's answers)
function ccMock(req, res, path, raw) {
  const ok = (req.headers.authorization || '') === `Bearer ${CC_KEY}`;
  let m;
  if (path === '/cc/__log') return ccJson(res, ccLog);
  if (req.method === 'POST' && (m = path.match(/^\/cc\/upload\/(\w+)$/))) {
    const job = ccJobs.get(m[1]);
    if (!job) return ccJson(res, { message: 'No such upload.' }, 404);
    job.uploaded = raw.length;
    job.name = (raw.match(/filename="([^"]+)"/) || [])[1] || 'file';
    ccLog.push({ job: job.id, uploaded: raw.length, name: job.name, to: job.to });
    res.writeHead(201, { 'content-type': 'application/json' });
    return res.end('{}');
  }
  if (req.method === 'GET' && (m = path.match(/^\/cc\/files\/(\w+)\/(.+)$/))) {
    const job = ccJobs.get(m[1]);
    if (!job) return ccJson(res, { message: 'Gone.' }, 404);
    const isPdf = /\.pdf$/i.test(m[2]);
    const bytes = isPdf ? TINY_PDF : Buffer.from(`converted ${job.name} to ${job.to}\n`.repeat(40));
    res.writeHead(200, { 'content-type': isPdf ? 'application/pdf' : 'application/octet-stream', 'content-disposition': `attachment; filename="${m[2]}"`, 'content-length': bytes.length });
    return res.end(bytes);
  }
  if (!ok) return ccJson(res, { message: 'Unauthenticated.' }, 401);
  if (req.method === 'GET' && path === '/cc/v2/users/me') return ccJson(res, { data: { id: 1, username: 'sam', email: 'sam@example.edu', credits: 25 } });
  if (req.method === 'POST' && path === '/cc/v2/jobs') {
    let body = {};
    try { body = JSON.parse(raw); } catch { body = {}; }
    const conv = Object.values(body.tasks || {}).find((t) => t && t.operation === 'convert');
    const id = `job${ccJobs.size + 1}`;
    ccJobs.set(id, { id, to: conv?.output_format || 'pdf', polls: 0, uploaded: 0, name: '' });
    return ccJson(res, { data: { id, status: 'waiting', tasks: [{ id: `${id}-import`, name: 'import-1', operation: 'import/upload', status: 'waiting', result: { form: { url: `http://localhost:${port}/cc/upload/${id}`, parameters: { key: `up/${id}`, signature: 'x' } } } }] } }, 201);
  }
  if (req.method === 'GET' && (m = path.match(/^\/cc\/v2\/jobs\/(\w+)$/))) {
    const job = ccJobs.get(m[1]);
    if (!job) return ccJson(res, { message: 'Not found.' }, 404);
    job.polls++;
    if (job.polls < 2) return ccJson(res, { data: { id: job.id, status: 'processing', tasks: [] } });
    if (/bad/i.test(job.name)) return ccJson(res, { data: { id: job.id, status: 'error', tasks: [{ name: 'convert-1', operation: 'convert', status: 'error', code: 'INPUT_FILE_INVALID', message: 'The file could not be converted.' }] } });
    const out = `${job.name.replace(/\.[^.]+$/, '')}.${job.to}`;
    return ccJson(res, { data: { id: job.id, status: 'finished', tasks: [{ name: 'convert-1', operation: 'convert', status: 'finished' }, { name: 'export-1', operation: 'export/url', status: 'finished', result: { files: [{ filename: out, size: 1234, url: `http://localhost:${port}/cc/files/${job.id}/${out}` }] } }] } });
  }
  return ccJson(res, { message: 'Not found.' }, 404);
}

// POST /__mock/config {"siteNames": true}: every page and answer in text names the made-up school the website's pictures
// show (scripts/dev/site-names.mjs) — its courses, work and people — instead of the ones this mock was modelled on
const renaming = (res) => {
  const text = (type) => /json|text|javascript/.test(type);
  let type = '';
  const head = res.writeHead.bind(res);
  res.writeHead = (status, ...rest) => {
    const h = rest.find((x) => x && typeof x === 'object' && !Array.isArray(x));
    if (h) for (const k of Object.keys(h)) {
      if (k.toLowerCase() === 'content-type') type = String(h[k]);
      if (k.toLowerCase() === 'content-length' && text(type)) delete h[k]; // (the renamed body's length differs)
    }
    return head(status, ...rest);
  };
  const end = res.end.bind(res);
  // (every page and answer in text is sent as a string; a file's bytes are left alone)
  res.end = (body, ...rest) => end(typeof body === 'string' && text(type) ? renameNames(body) : body, ...rest);
};

const server = http.createServer((req, res) => {
  const url = new URL(req.url, `http://localhost:${port}`);
  if (communityMock && /^\/(api|__mock)\/community\//.test(url.pathname)) return void communityMock(req, res, url).catch((e) => { res.writeHead(500); res.end(String(e?.message || e)); }); // (bytes, not text: before the reading below)
  if (feedMock && /^\/(api\/feed|__mock\/feed)(\/|$)/.test(url.pathname)) return void feedMock(req, res, url).catch((e) => { res.writeHead(500); res.end(String(e?.message || e)); }); // (2.99.110: Simpl's calendar feed, its bytes sealed)
  if (handinMock && isHandinPath(url.pathname)) return void handinMock(req, res, url).catch((e) => { res.writeHead(500); res.end(String(e?.message || e)); }); // (2.99.135: Hand in from your phone, its files sealed)
  if (url.pathname.startsWith('/__mock/caldav/')) return void caldavMock(req, res, url); // (2.99.124: an iCloud account's calendars)
  if (mockConfig.siteNames) renaming(res);
  const path = url.pathname.replace(/\/+$/, '') || '/';
  let raw = '';
  const bin = []; // (the same bytes, as they came — a file's, for /__mock/uploaded; the test school's come as text and are not kept)
  req.on('data', (c) => { raw += c; if (typeof c !== 'string') bin.push(c); });
  req.on('end', async () => {
    let body = {};
    try {
      body = raw ? JSON.parse(raw) : {};
    } catch {
      body = {};
    }
    if (path.startsWith('/cc/')) return ccMock(req, res, path, raw); // (the conversion service, another host altogether)
    if (signInGate(req, res, path, raw)) return; // (a school's sign-in, when the mock is run with --login)
    // (Mac 1.3.17) a stand-in for a Knewton Alta assignment's player: Alta's shell (its header, Practice, the Current
    // objective card) round a question drawn as Learnosity draws one, and Alta's content answer — plain JSON, fetched by
    // the page as Alta's own is — with Check Answer and Next Question as Alta has them
    // (Mac 1.3.106) the launch's first page — Canvas's own, the LTI form sent on to Alta at once — and Alta's answer to it,
    // which sends the browser on to the assignment's page (only ever one of the mock's own Alta pages)
    if (req.method === 'GET' && /^\/courses\/\w+\/external_tools\/sessionless_launch$/.test(path) && (altaLaunchHops || /^once-/.test(url.searchParams.get('verifier') || ''))) {
      const verifier = url.searchParams.get('verifier') || '';
      if (/^once-/.test(verifier) && oneUseSpent.has(verifier)) { // (2.99.166: Canvas's answer, word for word, to a launch loaded twice)
        res.writeHead(404, { 'content-type': 'text/plain; charset=utf-8' });
        return res.end('Cannot locate launch request, please try again.');
      }
      oneUseSpent.add(verifier);
      const to = url.searchParams.get('to') || '';
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
      return res.end(`<!DOCTYPE html><html><head><meta charset="utf-8"><title>Canvas</title></head><body><form id="tool_form" action="/mock-alta/lti/launch" method="POST"><input type="hidden" name="lti_message_type" value="basic-lti-launch-request"><input type="hidden" name="target" value="${esc(to)}"><p>Loading Knewton Alta…</p></form><script>document.getElementById('tool_form').submit();</script></body></html>`);
    }
    if (path === '/mock-alta/lti/launch' && req.method === 'POST') {
      const to = new URLSearchParams(raw).get('target') || '';
      res.writeHead(303, { location: /^\/mock-alta\/[\w/.-]*$/.test(to) ? to : '/mock-alta/learn/course/c1/assignment/a1' });
      return res.end();
    }
    if (path === '/mock-alta/api/content') {
      // (Mac 1.3.106) half a second late, as Alta's own answer comes over the network
      await new Promise((r) => setTimeout(r, 500));
      // (with lesson=1: the lesson and its question in one answer, the lesson first — as View Instruction has Alta send them)
      const j = altaContent();
      if (url.searchParams.get('lesson') === '1') j.states.unshift({ atom: { id: { atomId: 'lesson1' }, name: 'Combine the product and quotient rules', purpose: 'INSTRUCTS', dataType: 'INSTRUCTIONAL_CONTENT', data: { question: '', content: { type: 'html', html: '<p>A lesson.</p>' } } }, compoundInstance: { id: 'cil', sequenceOrdinal: 1, type: 'INSTRUCT', source: 'ASSIGNMENT' } });
      res.writeHead(200, { 'content-type': 'application/json; charset=utf-8' }); return res.end(JSON.stringify(j));
    }
    if (path === '/mock-alta/api/next') { altaStep = Math.min(altaStep + 1, ALTA_QUESTIONS.length - 1); res.writeHead(204); return res.end(); }
    if (path === '/mock-alta/api/reset') { altaStep = 0; altaGain = 0; res.writeHead(204); return res.end(); }
    if (path === '/mock-alta/api/answer') {
      altaGain = Math.round((altaGain + 0.04) * 100) / 100;
      const mastery = [0.62, 0.7, 0.78][Math.min(altaStep, 2)] + altaGain;
      res.writeHead(200, { 'content-type': 'application/json; charset=utf-8' });
      return res.end(JSON.stringify({ result: 'recorded', analytics: altaAnalytics(mastery) }));
    }
    // the assignment's overview, where Alta opens: its objectives with their estimates (grouped under topics, as Alta
    // lists them), when it is due, Not started, and START — read by the page from an answer of its own
    if (path === '/mock-alta/api/assignment') {
      res.writeHead(200, { 'content-type': 'application/json; charset=utf-8' });
      return res.end(JSON.stringify({
        enrollment: { startedAt: null, completed: false, dueDate: { effectiveDueDate: Date.now() + 2 * 864e5, lateSubmissionEnabled: true }, ltiEnrollment: { resultSourcedId: 'lti-secret' },
          path: { name: 'Differentiation Rules 2', masteryThreshold: 100, topics: [
            { name: 'The Product and Quotient Rules', learningObjectives: [{ learningObjectiveId: 'lo1', description: 'Combine the product and quotient rules', estimatedQuestionsLow: 4, estimatedQuestionsHigh: 9 }] },
            { name: 'Derivatives of Trigonometric Functions', learningObjectives: [{ learningObjectiveId: 'lo2', description: 'Find the derivative of a sine or cosine function', estimatedQuestionsLow: 4, estimatedQuestionsHigh: 6 }] },
            { name: 'Derivatives of Exponential and Logarithmic Functions with Base e', learningObjectives: [{ learningObjectiveId: 'lo3', description: 'Find the derivative of a natural logarithmic function', estimatedQuestionsLow: 4, estimatedQuestionsHigh: 7 }] },
          ] } },
        analytics: { percentComplete: 0, statusAndProgress: { status: 'not_started', progress: 0 } },
      }));
    }
    // (Mac 1.3.47) Alta's learn page as it is really built (from a saved page's code, its class names only): the app bar,
    // the title and mastery row, the Current objective card, the encouragement banner, and in `.learn-flow-body` one
    // `section.compound__compound` — a card headed "Question" with what it asks, Learnosity's answer box and Alta's
    // Feedback / More Instruction / Submit — then Content attribution; MathJax's helpers and the chat at the foot.
    // window.mockLesson() puts a part headed "Instruction" above the question; window.mockDialog() opens a pop-up.
    // (Mac 1.3.83) window.mockWelcomeDialog(ms) opens Alta's "Knewton Alta" welcome pop-up as Material draws one — fading
    // in, a spinner until its body comes ms later: words in bold and italic, a list with a link, a formula as MathJax 2
    // sets one and one as KaTeX does, a picture that takes a moment to load and a drawing from the page's sprite sheet; an
    // ×, Back (greyed) and Next, whose second step says "You are all set" with Got it. mockVideoDialog(),
    // mockFrameDialog() and mockBareDialog() open pop-ups the app cannot draw as its own: a video, another site's frame,
    // nothing but a title. (Windows 0.3.5) window.mockRichDialog(ms) opens another, below. The page's ?sample= opens
    // them by itself for the apps' pictures (at the script's foot).
    if (path === '/mock-alta/tangent.svg') {
      await new Promise((r) => setTimeout(r, 400));
      res.writeHead(200, { 'content-type': 'image/svg+xml' });
      return res.end('<svg xmlns="http://www.w3.org/2000/svg" width="220" height="120" viewBox="0 0 220 120"><rect width="220" height="120" fill="#fff"/><path d="M10 110 Q 110 -50 210 110" fill="none" stroke="#1b8a9c" stroke-width="3"/><line x1="40" y1="20" x2="180" y2="20" stroke="#e8710a" stroke-width="2"/><circle cx="110" cy="30" r="5" fill="#e8710a"/></svg>');
    }
    if (path === '/mock-alta/learn/course/c1/assignment/a3') {
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
      return res.end(`<!DOCTYPE html><html><head><meta charset="utf-8"><title>Knewton Alta</title><style>
body{margin:0;font-family:Helvetica,Arial,sans-serif;background:#eef1f4}
.nav-app-bar__appBar___1FGyw{position:fixed;top:0;left:0;right:0;height:64px;background:#1d2a36}
.container{padding-top:80px;max-width:900px;margin:0 auto}
.theme__card___3E6YM{background:#fff;border-radius:8px;padding:24px;margin:16px 0}
.jss179{display:flex;gap:12px}.MuiCard-root{background:#fff;padding:12px;border-radius:6px}
.knewcons__knewcons___e3wUn{background:#2e7d32;color:#fff;padding:8px}
#MathJax_Hidden{visibility:hidden;position:absolute;top:0;left:0;width:0;height:0}
</style></head><body><div><div id="MathJax_Hidden">MathJax</div></div><div id="react-page"><div class="theme__layout___5MUsi">
<div class="knewcons__knewcons___e3wUn">Learning is about progress, not perfection. Keep trying!</div>
<div class="material-layout learn-page"><div class="material-layout__mainContentLinkContainer___27Bbq"><a id="skip-to-main" href="#main">Skip to main content</a></div>
<header class="theme__appBar___3pHuB nav-app-bar__appBar___1FGyw"><button aria-label="Course and help navigation links">≡</button></header>
<div class="container"><div id="app"><div><main id="main"><div class="main__mainInner___3DVrk"><div><div>
<div class="box__default___27jt2"><h1 class="heading__size-h1___1Z5Al">Differentiation Rules 2</h1><p>Mastery <span>83%</span></p>
<span class="MuiLinearProgress-root" role="progressbar" aria-label="mastery" aria-valuenow="83" aria-valuemax="100"><span class="MuiLinearProgress-bar"></span></span></div>
<div class="jss179"><div class="MuiPaper-root MuiCard-root"><div class="MuiCardContent-root"><p class="jss205">CURRENT OBJECTIVE</p><p class="jss204">Find the derivative of a natural logarithmic function</p></div></div></div>
<div class="page__child___2M9Bq"><div class="learn-flow-body__learnFlowBody___1btnE learn-flow-body">
<canvas class="confetti__canvasArea___eutJq confetti__fullscreen___3q63A" style="position:fixed;inset:0;pointer-events:none" width="10" height="10"></canvas>
<section class="compound compound__compound___Z4A7e" aria-label="Question" id="qsec"><div class="theme__card___3E6YM card__card___3beLn content-card__card___2AOs4">
<div class="compound-header__header___Plj5Q"><div class="compound-header__topLine___1aCHl"></div><h2 class="content-title__heading___1PTj4">Question</h2></div>
<div class="compound compound-body__container___2wdtm"><div class="compound-body__content___3FE-v"><p id="asks">Find the derivative of f(x) = (5x² + 5x⁻³) ln(x).</p></div></div>
<div><div><div><hr><div id="compound-prompt-1"><div class="question-header__container___2Z7CP"><p>Provide your answer below:</p></div></div><hr></div>
<div class="learnosity__container___BA5bj"><div class="learnosity__learnosity___32Ugf learnosity-2"><div class="atom__answer___2wNuF"><div>
<div id="2" class="lrn lrn_widget lrn_qr lrn_clozeformula lrn_clearfix"><div class="lrn_response_wrapper"><span class="mq-math-mode">f′(x)=</span>
<span class="lrn_math_editable mq-editable-field mq-math-mode"><span class="mq-textarea"><textarea id="answer"></textarea></span><span class="mq-root-block mq-empty"></span></span>
<div class="lrn-formula-keyboard"><button class="lrn_btn">7</button><button class="lrn_btn">8</button><button class="lrn_btn">9</button></div></div></div>
</div></div></div></div>
<div class="button-bar__container___H_Vc_"><button id="fb">Feedback</button><button id="more">More Instruction</button><button id="submit" class="theme__button___eBgiZ button__button-primary___3wyIF" disabled>Submit</button></div></div></div>
<button class="index__label___2iFff" id="attr">Content attribution<span>- Opens a dialog</span></button></section>
</div></div></div></div></div></main></div></div></div></div></div></div>
<iframe class="x-origin-frame" style="display:none" src="about:blank"></iframe>
<div id="embedded-messaging"><button id="embeddedMessagingConversationButton">Chat</button></div>
<div class="back-to-top-mount"><a href="#main">Back to Top</a></div>
<svg style="position:absolute;width:0;height:0" aria-hidden="true"><defs><symbol id="alta-bulb" viewBox="0 0 24 24"><circle cx="12" cy="10" r="6" fill="#f5b400"/><rect x="9" y="17" width="6" height="4" fill="#888"/></symbol></defs></svg>
<template id="welcome-1"><p>Alta picks each question for <i>you</i>, from what you have <b>mastered</b> so far.</p><ul><li>Answer the question on screen.</li><li>Stuck? <a href="#more-instruction">More Instruction</a> explains it.</li></ul><p>For example, <span class="MathJax_Preview">d/dx x^2</span><span class="MathJax" id="MathJax-Element-9-Frame" tabindex="0"><nobr><span class="math">d/dx x² = 2x</span></nobr></span><script type="math/tex" id="MathJax-Element-9">\\frac{d}{dx}x^2 = 2x</script> and <span class="katex"><span class="katex-mathml"><math><semantics><mrow><mi>f</mi></mrow><annotation encoding="application/x-tex">f'(x) = 2x</annotation></semantics></math></span><span class="katex-html" aria-hidden="true">f′(x) = 2x</span></span>.</p><p><img src="/mock-alta/tangent.svg" alt="A tangent line touching a curve" width="220" height="120"> <svg width="48" height="48" viewBox="0 0 24 24"><use href="#alta-bulb"></use></svg></p></template>
<template id="welcome-2"><h3>You are all set</h3><p>Your mastery fills as you answer questions correctly. It is saved as you go.</p></template>
<script>
window.mockLesson = function () { var q = document.getElementById('qsec'); var l = document.createElement('section'); l.className = 'compound compound__compound___Z4A7e'; l.id = 'lsec';
  l.innerHTML = '<div class="theme__card___3E6YM"><div class="compound-header__header___Plj5Q"><h2 class="content-title__heading___1PTj4">Instruction</h2></div><div class="compound-body__content___3FE-v"><p>' + 'The derivative of ln(x) is 1/x. '.repeat(20) + '</p></div></div>';
  q.parentElement.insertBefore(l, q); };
window.mockUnlesson = function () { var l = document.getElementById('lsec'); if (l) l.remove(); };
window.mockDialog = function () { var d = document.createElement('div'); d.className = 'MuiModal-root MuiDialog-root'; d.id = 'dlg'; d.setAttribute('role', 'presentation');
  d.innerHTML = '<div role="dialog" style="position:fixed;top:30%;left:30%;background:#fff;padding:20px">Having trouble?<button id="vi">VIEW INSTRUCTION</button></div>'; document.body.appendChild(d); };
window.mockWelcomeDialog = function (slow) {
  var d = document.createElement('div'); d.className = 'MuiModal-root MuiDialog-root'; d.id = 'rdlg'; d.setAttribute('role', 'presentation');
  d.innerHTML = '<div class="MuiBackdrop-root" aria-hidden="true" style="position:fixed;inset:0;background:rgba(0,0,0,.5)"></div><div class="MuiDialog-container" role="presentation" style="position:fixed;inset:0;display:flex;align-items:center;justify-content:center;opacity:0;transition:opacity .225s"><div class="MuiPaper-root MuiDialog-paper" role="dialog" aria-labelledby="rtitle" style="position:relative;background:#fff;border-radius:6px;width:560px;max-width:90vw"><h2 id="rtitle" style="margin:0;padding:18px 24px 8px;font-size:20px">Knewton Alta</h2><button id="rx" class="MuiIconButton-root" aria-label="close" style="position:absolute;top:10px;right:10px;border:0;background:none;font-size:20px">×</button><div id="rbody" class="MuiDialogContent-root" style="padding:0 24px 8px;min-height:60px"><div class="MuiCircularProgress-root" role="progressbar" style="width:28px;height:28px;border-radius:50%;border:3px solid #1b8a9c"></div></div><div class="MuiDialogActions-root" style="display:flex;justify-content:flex-end;gap:8px;padding:8px 16px 16px"><button id="rback" class="MuiButton-root MuiButton-text" disabled>Back</button><button id="rnext" class="MuiButton-root MuiButton-contained MuiButton-containedPrimary">Next</button></div></div></div>';
  document.body.appendChild(d);
  setTimeout(function () { d.querySelector('.MuiDialog-container').style.opacity = '1'; }, 30);
  var body = d.querySelector('#rbody'), next = d.querySelector('#rnext'), back = d.querySelector('#rback');
  var show = function (k) {
    body.innerHTML = ''; body.appendChild(document.getElementById('welcome-' + k).content.cloneNode(true));
    back.disabled = k === 1; next.textContent = k === 1 ? 'Next' : 'Got it';
    next.onclick = k === 1 ? function () { show(2); } : function () { d.remove(); };
  };
  back.onclick = function () { show(1); };
  d.querySelector('#rx').onclick = function () { d.remove(); };
  setTimeout(function () { show(1); }, slow || 0);
};
var plainDialog = function (id, label, inner) { var d = document.createElement('div'); d.id = id; d.setAttribute('role', 'dialog'); if (label) d.setAttribute('aria-label', label);
  d.style.cssText = 'position:fixed;top:15%;left:25%;width:480px;background:#fff;padding:20px;border:1px solid #ccc'; d.innerHTML = inner + '<button class="shut">Close</button>';
  document.body.appendChild(d); d.querySelector('.shut').onclick = function () { d.remove(); }; return d; };
window.mockVideoDialog = function () { plainDialog('vdlg', 'Watch this first', '<p>A short video on the chain rule.</p><video width="400" height="220" controls></video>'); };
window.mockFrameDialog = function () { plainDialog('fdlg', 'Chat with us', '<iframe src="http://127.0.0.1:${port}/mock-alta/chat" width="400" height="160" style="border:0"></iframe>'); };
window.mockBareDialog = function () { plainDialog('bdlg', '', '<h2>Are you still there?</h2>'); };
// (Windows 0.3.5) window.mockRichDialog(ms) opens a pop-up built as Alta's own are (Material's dialog: titled by its
// heading, its buttons in a row at its foot, put in capitals by a style), its body coming in that long after it opens —
// a spinner first — and rich: words in bold, a list, a formula of KaTeX's and one of MathJax's not drawn yet, a drawing,
// a picture and a link. Next shows its second step, Back the first; Not now and Got it close it.
window.mockRichDialog = function (slow) {
  var B = String.fromCharCode(92);
  var d = document.createElement('div'); d.className = 'MuiDialog-root MuiModal-root'; d.setAttribute('role', 'presentation'); d.id = 'rich';
  d.innerHTML = '<div class="MuiBackdrop-root" style="position:fixed;inset:0;background:rgba(0,0,0,.5)"></div>'
    + '<div class="MuiDialog-container" role="presentation" style="position:fixed;inset:0;display:flex;align-items:center;justify-content:center">'
    + '<div class="MuiPaper-root MuiDialog-paper" role="dialog" aria-labelledby="rich-title" style="background:#fff;border-radius:4px;width:560px;max-width:90vw;font:16px Helvetica,Arial,sans-serif;color:#1d2a36">'
    + '<h2 id="rich-title" class="MuiDialogTitle-root" style="margin:0;padding:16px 24px;font-size:20px;font-weight:500">Knewton Alta</h2>'
    + '<div id="rich-body" class="MuiDialogContent-root" style="padding:0 24px 8px"><span class="MuiCircularProgress-root" role="progressbar" style="display:inline-block;width:28px;height:28px;border-radius:50%;border:3px solid #1b8a9c"></span></div>'
    + '<div class="MuiDialogActions-root" style="display:flex;justify-content:flex-end;gap:8px;padding:8px 16px 16px"><button id="rich-no" class="MuiButton-root MuiButton-text" style="text-transform:uppercase">Not now</button>'
    + '<button id="rich-go" class="MuiButton-root MuiButton-contained MuiButton-containedPrimary" style="text-transform:uppercase;background:#1b8a9c;color:#fff;border:0;padding:6px 16px">Next</button></div></div></div>';
  document.body.appendChild(d);
  var body = document.getElementById('rich-body'), go = document.getElementById('rich-go'), no = document.getElementById('rich-no'), step = 0;
  var chart = '<svg xmlns="http://www.w3.org/2000/svg" width="200" height="80"><rect width="200" height="80" fill="#eef6f7"/><rect x="20" y="40" width="30" height="30" fill="#1b8a9c"/><rect x="85" y="25" width="30" height="45" fill="#1b8a9c"/><rect x="150" y="10" width="30" height="60" fill="#1b8a9c"/></svg>';
  var first = function () {
    step = 0; go.textContent = 'Next'; no.textContent = 'Not now';
    body.innerHTML = '<p>Your instructor turned on <b>adaptive practice</b> for this assignment. Here is what changes:</p>'
      + '<ul><li>Each question is chosen for you from what you have answered so far.</li>'
      + '<li>An objective is mastered once <span class="katex"><span class="katex-mathml"><math><semantics><mrow><mi>p</mi><mo>≥</mo><mn>0.9</mn></mrow><annotation encoding="application/x-tex">p ' + B + 'geq 0.9</annotation></semantics></math></span><span class="katex-html" aria-hidden="true">p ≥ 0.9</span></span> for it.</li>'
      + '<li>A wrong answer brings another way in, never a penalty.</li></ul>'
      + '<p><script type="math/tex; mode=display">' + B + 'frac{d}{dx}' + B + 'ln x = ' + B + 'frac{1}{x}</scr' + 'ipt></p>'
      + '<p><svg width="240" height="90" role="img" aria-label="Mastery rising over five questions"><rect width="240" height="90" fill="#f4f6f8"/><polyline points="10,80 60,66 110,50 160,34 230,12" fill="none" stroke="#1b8a9c" stroke-width="4"/></svg></p>'
      + '<p><img alt="Mastery by objective" width="200" height="80" src="data:image/svg+xml,' + encodeURIComponent(chart) + '"></p>'
      + '<p>Read <a href="/mock-alta/help/mastery">how mastery works</a> for more.</p>';
  };
  var second = function () {
    step = 1; go.textContent = 'Got it'; no.textContent = 'Back';
    body.innerHTML = '<p>That is all. Your mastery of each objective shows beside the question at any time.</p>';
  };
  go.onclick = function () { if (step === 0) second(); else d.remove(); };
  no.onclick = function () { if (step === 1) first(); else d.remove(); };
  setTimeout(first, slow || 0);
};
// (?sample=1, a picture run's: the rail's objectives and mastery from the player's own answer, as Alta's page reads it;
// ?sample=dialog also opens the rich pop-up, its body a second and a half late — Windows' pictures. (Mac 1.3.85)
// ?sample=welcome opens the welcome pop-up by itself, ?sample=video the video one — the Mac's pictures, which asked
// with ?dialog=rich and ?dialog=video before; the same parameter in both apps' runs.)
var sample = new URLSearchParams(location.search).get('sample'); // (not 'demo': the mock's password, which no log may name)
if (sample === '1' || sample === 'dialog' || sample === 'right' || sample === 'wrong') fetch('/mock-alta/api/content?assignmentId=a1');
if (sample === 'dialog') setTimeout(function () { window.mockRichDialog(1500); }, 900);
if (sample === 'welcome') setTimeout(function () { window.mockWelcomeDialog(1200); }, 800);
if (sample === 'video') setTimeout(function () { window.mockVideoDialog(); }, 800);
// (1.3.99) ?sample=right / ?sample=wrong: the question answered, as Alta leaves it after Check Answer — its verdict
// strip under the answer box, the green "Yes that's right. Keep it up!" or the red "Not quite…", and Next Question in
// Submit's place — for the apps' pictures of their verdict pill
window.mockVerdict = function (ok) {
  var old = document.getElementById('verdict'); if (old) old.remove();
  var bar = document.querySelector('.button-bar__container___H_Vc_'), strip = document.createElement('div');
  strip.id = 'verdict'; strip.className = 'feedback__banner___2Kq1x ' + (ok ? 'feedback__correct___1aZ3r' : 'feedback__incorrect___3bY7t'); strip.setAttribute('role', 'alert');
  strip.style.cssText = 'margin:16px 0 0;padding:12px 16px;border-radius:6px;font-weight:600;color:#fff;background:' + (ok ? '#2e7d32' : '#c62828');
  strip.textContent = ok ? "Yes that’s right. Keep it up!" : "Not quite. Try the next one.";
  bar.parentNode.insertBefore(strip, bar);
  var sub = document.getElementById('submit'); sub.hidden = true;
  if (!document.getElementById('nextq')) { var n = document.createElement('button'); n.id = 'nextq'; n.className = 'theme__button___eBgiZ button__button-primary___3wyIF'; n.textContent = 'Next Question'; bar.appendChild(n); }
};
if (sample === 'right' || sample === 'wrong') window.mockVerdict(sample === 'right');
</script></body></html>`);
    }
    // (1.3.19) an overview as a school's Alta may draw it: its objectives only as words on the page (no answer of Alta's
    // naming them), and START a link inside a web component of its own
    // (1.3.59) an assignment's cover as Alta draws it (built from a real page's structure, its words and ids made up):
    // a header with the name, Due Date, Status and Grade, a note, Start and Review Instruction; the objectives by topic
    if (path === '/mock-alta/learn/course/c1/assignment/a4/cover') {
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
      const lo = (name, pct) => `<li class="theme__listItem___8iNOO" data-bi="learning-objective-list-item"><span class="theme__item___HElyz"><div class="learning-objective-list-item__listItemContainer___1AXLG" data-test="lo-list-item"><div class="jss69" aria-label="${pct}% mastered" data-test="lo-master-indicator" role="img"><svg width="20" height="20"></svg></div><div><p class="learning-objective-list-item__description___c85Tg">${name}</p></div></div><span class="theme__right___3Ghe-"><a data-bi="related-instruction" href="#">i</a></span></span></li>`;
      return res.end(`<!DOCTYPE html><html><head><meta charset="utf-8"><title>Limits at a Point - Knewton</title><style>body{margin:0;font-family:Helvetica,Arial,sans-serif;background:#f4f6f8;color:#1d2a36}header.bar{height:56px;background:#00284e}main{max-width:900px;margin:0 auto;padding:24px}.cover{background:#23284a;color:#fff;padding:24px}.btn{display:inline-block;padding:12px 22px;background:#1b8a9c;color:#fff;text-decoration:none}</style></head><body><div id="react-page"><header class="theme__appBar___3pHuB bar"></header><div class="container"><div id="app"><main role="main"><div class="main__mainInner___3DVrk">
<div class="cover-header__assignmentHeader___2IB2m cover" data-test="cover-header" aria-live="assertive"><div class="header__heading___N6dBf"><div><h1 class="header__headerTitle___1dCMa">Limits at a Point</h1></div></div>
<div class="header-details__container___1OfQP">
<div class="header-details__subheadingContainer___3ZXIT"><div class="header-details__heading___3XhDU"><h2 class="header-details__headingText___1sjNm">Due Date</h2></div><div class="header-details__headingDetails___vXpUo"><div><p>Monday, Oct 12</p><p>11:59pm PDT</p></div></div></div>
<div class="header-details__subheadingContainer___3ZXIT"><div class="header-details__heading___3XhDU"><h2 class="header-details__headingText___1sjNm">Status</h2></div><div class="header-details__headingDetails___vXpUo"><p>Not started</p></div></div>
<div class="header-details__subheadingContainer___3ZXIT"><div class="header-details__heading___3XhDU"><h2 class="header-details__headingText___1sjNm">Grade</h2></div><div class="header-details__headingDetails___vXpUo"><div><p>No credit</p><button type="button">?</button></div><div><p>Last updated Oct 10 at 8:08pm</p></div></div></div>
</div>
<div><p>Complete by 11:59pm today to earn 100% additional credit.</p></div>
<div><a data-bi="cover-header-button" data-test="cover-header-button" href="/mock-alta/learn/course/c1/assignment/a3" class="btn button__button-primary___x"><span><svg width="10" height="10"></svg></span><span class="button__button-label-primary___13Gt6">Start</span></a> <a data-bi="review-instruction-btn" href="#review" class="btn"><span class="button__button-label-bordered-light___2pyS0">Review Instruction</span></a></div>
</div>
<div class="page__child___2M9Bq"><h2>Activity</h2><h3>No activity</h3><p>Activity will be displayed here once the assignment is started.</p></div>
<h2>Objectives</h2><div data-react-toolbox="card" class="theme__card___3E6YM topics__topics___3mF9m" data-test="topics-los">
<h3 class="heading__size-h5___XSw8y">The Limit of a Function</h3><p class="paragraph__size-small___1JqED">Estimated 6 - 12 questions</p><ul class="theme__list___2_jGx">${lo('Estimate a limit from a table', 0)}${lo('Estimate a limit from a graph', 40)}</ul><hr aria-hidden="true">
<h3 class="heading__size-h5___XSw8y">One-Sided Limits</h3><p class="paragraph__size-small___1JqED">Estimated 3 - 5 questions</p><ul class="theme__list___2_jGx">${lo('Find a one-sided limit', 100)}</ul></div>
</div></main></div></div></div></body></html>`);
    }
    if (/^\/mock-alta\/learn\/course\/\w+\/assignment\/a2$/.test(path)) {
      altaStep = 0; altaGain = 0;
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
      return res.end(`<!DOCTYPE html><html><head><meta charset="utf-8"><title>Knewton Alta</title></head><body><div style="background:#23284a;color:#fff;padding:24px 40px"><h1>Differentiation Rules 2</h1><div>DUE DATE</div><div>Monday, Oct 12</div><div>11:59pm PDT</div><div>STATUS</div><div>Not started</div><alta-start></alta-start></div><main style="padding:20px 40px"><h2>Activity</h2><p>No activity</p><h2>Objectives</h2><div><div>The Product and Quotient Rules</div><div><i>Estimated 4 - 9 questions</i></div><div>Combine the product and quotient rules</div></div><div><div>Derivatives of Trigonometric Functions</div><div><i>Estimated 4 - 6 questions</i></div><div>Find the derivative of a sine or cosine function</div></div></main><script>customElements.define('alta-start', class extends HTMLElement { connectedCallback() { var r = this.attachShadow({ mode: 'open' }); r.innerHTML = '<a href="#" id="go" style="display:inline-block;padding:14px 26px;background:#1b8a9c;color:#fff">START</a>'; r.getElementById('go').onclick = function (e) { e.preventDefault(); location.href = location.pathname.replace(/a2$/, 'a1') + '/practice'; }; } });</script></body></html>`);
    }
    if (/^\/mock-alta\/learn\/course\/\w+\/assignment\/\w+$/.test(path)) {
      altaStep = 0; altaGain = 0;
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
      return res.end(`<!DOCTYPE html><html><head><meta charset="utf-8"><title>Knewton Alta</title><style>body{margin:0;font-family:Helvetica,Arial,sans-serif;background:#f4f6f8;color:#1d2a36}.hero{background:#23284a;color:#fff;padding:24px 40px 40px}.hero h1{font-weight:400}button.start{background:#1b8a9c;color:#fff;border:0;padding:14px 26px;letter-spacing:.1em}</style></head><body><div class="hero"><b>Knewton Alta</b><h1 id="t">…</h1><div>STATUS <span>Not started</span></div><p><button class="start" id="start">START</button> <button>REVIEW INSTRUCTION</button></p></div><main style="padding:20px 40px"><h2>Activity</h2><p>No activity</p><h2>Objectives</h2><div id="objs"></div></main><script>fetch('/mock-alta/api/assignment').then(function(r){return r.json()}).then(function(j){document.getElementById('t').textContent=j.enrollment.path.name;document.getElementById('objs').innerHTML=j.enrollment.path.topics.map(function(t){return '<h3>'+t.name+'</h3>'+t.learningObjectives.map(function(o){return '<p>'+o.description+'</p>'}).join('')}).join('');});document.getElementById('start').onclick=function(){location.href=location.pathname+'/practice';};</script></body></html>`);
    }
    // (an inner page of Alta's with no question in it, as its chat widget is)
    // (Mac 1.3.66) a stand-in for a Macmillan Learning assignment — (Mac 1.3.114, Windows 0.3.32) laid out as Macmillan's
    // own is, its assessment player in a frame (scripts/dev/mock-macmillan.mjs)
    if (path === '/mock-macmillan/assignment/a1') {
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
      return res.end(MACMILLAN_HUB_HTML);
    }
    // (Mac 1.3.115) the hub's launch, posted into its frame (a GET here), lands on the player; a widget frame of the
    // player's own sits under /sac/ too, with nothing of the assessment on it
    if (path === '/mock-macmillan/launch') {
      const on = new URLSearchParams();
      if (url.searchParams.get('folded') === '1') on.set('folded', '1');
      if (/^[a-z]+$/.test(url.searchParams.get('state') || '')) on.set('state', url.searchParams.get('state'));
      res.writeHead(302, { location: `/mock-macmillan/sac/12778033${on.size ? `?${on}` : ''}` });
      return res.end();
    }
    if (path === '/mock-macmillan/sac/static/widget.html') {
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
      return res.end('<!DOCTYPE html><html><head><title>widget</title></head><body><div class="widget"></div></body></html>');
    }
    // (Mac 1.3.198, Windows 0.3.93) a stand-in for an ALEKS learning page (scripts/dev/mock-aleks.mjs)
    if (path === '/mock-aleks/learn') {
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
      return res.end(ALEKS_LEARN_HTML);
    }
    if (path === '/mock-macmillan/sac/12778033') {
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
      return res.end(MACMILLAN_SAC_HTML);
    }
    // (2.99.107) Calendar → Sync: Canvas's calendar feed (every course's work, as the profile's calendar.ics serves it), and a
    // calendar of the student's own to link, as Google serves a private address — a weekly shift, a maybe-gym marked free, two
    // whole days away, a cancelled lunch — with a missing one (404) and a sign-in page where a calendar should be
    if (/^\/feeds\/calendars\/user_\w+\.ics$/.test(path)) { res.writeHead(200, { 'content-type': 'text/calendar; charset=utf-8' }); return res.end(canvasFeedIcs()); }
    if (path === '/__mock/ics/personal.ics') { res.writeHead(200, { 'content-type': 'text/calendar; charset=utf-8' }); return res.end(personalIcs()); }
    if (path === '/__mock/ics/page.ics') { res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' }); return res.end('<!DOCTYPE html><html><body>Sign in to see this calendar</body></html>'); }
    if (path === '/__mock/ics/missing.ics') { res.writeHead(404, { 'content-type': 'text/plain' }); return res.end('Not found'); }
    if (path === '/mock-alta/chat') { res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' }); return res.end('<!DOCTYPE html><html><body><button>Chat</button></body></html>'); }
    if (path.startsWith('/mock-alta/')) {
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
      return res.end(`<!DOCTYPE html><html><head><meta charset="utf-8"><title>Practice</title><style>body{margin:0;font-family:Helvetica,Arial,sans-serif;background:#f4f6f8;color:#1d2a36}header{height:56px;display:flex;align-items:center;gap:14px;padding:0 20px;background:#00284e;color:#fff}header a{color:#fff}main{max-width:720px;margin:24px auto;padding:0 20px}.obj{background:#fff;border-radius:8px;padding:14px 18px;margin-bottom:16px;border:1px solid #d7dde3}#q{background:#fff;border-radius:8px;padding:18px;border:1px solid #d7dde3}.lrn-mcq-option{list-style:none;padding:10px 12px;border:1px solid #c9d1d9;border-radius:6px;margin:8px 0}.lrn_correct{outline:3px solid #2e7d32}.lrn_incorrect{outline:3px solid #c62828}#help{position:fixed;right:20px;bottom:20px;border-radius:24px;padding:12px 18px;background:#00284e;color:#fff;border:0}</style></head><body><header><a href="#">&#8592; MATH 021</a><b>Practice</b><span style="margin-left:auto">MASTERY <span id="mpct">0%</span></span><div id="mbar" role="progressbar" aria-label="Mastery" aria-valuenow="0" aria-valuemax="100" style="width:120px;height:8px;background:#335;border-radius:4px"><div style="height:8px;background:#5ce0c6;border-radius:4px;width:0"></div></div></header><main><div class="obj"><small>Current objective</small><div id="objective">…</div><p>Mastery of each objective in this assignment, with the questions it takes and how far along it is. Mastery of each objective in this assignment, with the questions it takes and how far along it is. Mastery of each objective in this assignment, with the questions it takes and how far along it is. Mastery of each objective in this assignment, with the questions it takes and how far along it is. Mastery of each objective in this assignment, with the questions it takes and how far along it is. </p></div><h2>Question</h2><div id="q"></div></main><button id="help">Help</button><iframe id="chat" src="/mock-alta/chat" style="position:fixed;left:0;bottom:0;width:60px;height:60px;border:0"></iframe><div id="welcome" role="dialog" aria-modal="true" style="position:fixed;inset:20% 25%;background:#fff;border:1px solid #ccc;padding:24px">Welcome to your adaptive assignment!<br><button id="gotit" style="margin-top:20px">GOT IT</button></div><script>document.getElementById('gotit').onclick=function(){document.getElementById('welcome').remove();};</script><script>${ALTA_PLAYER_JS}</script></body></html>`);
    }
    // like Canvas: every write needs the session's CSRF token, body or not (file storage is a separate
    // service and has none). The token lives in the _csrf_token cookie (URL-encoded), never in a meta tag.
    if (req.method !== 'GET' && !path.startsWith('/__mock/') && !path.startsWith('/__upload/') && path !== '/logout' && !path.endsWith('/record_answer') && req.headers['x-csrf-token'] !== CSRF) return json(res, { errors: [{ message: 'invalid authenticity token' }] }, 422);
    // a session that has ended: like Canvas, every API call answers 401 "unauthenticated" (the pages themselves are still served here, so the app boots and finds out)
    if (mockConfig.sessionLost && path.startsWith('/api/')) return json(res, { status: 'unauthenticated', errors: [{ message: 'user authorization required' }] }, 401);
    if (path.startsWith('/api/')) lastApi = { method: req.method, path, headers: req.headers };
    // POST /__mock/config {"apiDelay": {"/assignments$": 1500, "": 150}}: each API answer held this long, by the first pattern
    // its path matches — a slow Canvas, for measuring how soon a screen has what it waits on
    if (path.startsWith('/api/') && mockConfig.apiDelay) { const hit = Object.entries(mockConfig.apiDelay).find(([re]) => new RegExp(re).test(path)); if (hit) await new Promise((r) => setTimeout(r, Number(hit[1]) || 0)); }
    for (const [method, re, handler] of routes) {
      if (method !== req.method) continue;
      const m = path.match(re);
      if (!m) continue;
      const data = await handler(url, m, body, raw, bin); // (a handler may answer later: a save held, as a busy Canvas does)
      if (data === null) return json(res, { errors: [{ message: 'not found' }] }, 404);
      if (data && data.__status) return json(res, { errors: data.errors || [] }, data.__status);
      return json(res, data);
    }
    if (path.startsWith('/mock-docviewer/')) { // a stand-in for Canvas's DocViewer (an attachment's preview_url): the file's page with a teacher's mark on it
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
      return res.end(`<!DOCTYPE html><html><head><meta charset="utf-8"><title>DocViewer</title></head><body style="margin:0;background:#525659;font-family:Lato,Helvetica,sans-serif"><div id="dv-bar" style="position:sticky;top:0;z-index:2;background:#a5a9b2"><div id="dv-toolbar" style="display:flex;align-items:center;gap:6px;height:56px;padding:0 14px;background:#a5a9b2;font-family:Lato,Helvetica,sans-serif"><button style="border:0;background:none;padding:8px">&#x2913;</button><span style="border-left:1px dashed #555;height:30px"></span><span>Page</span><button style="border:0;background:none;padding:8px">&#x2039;</button><input value="1" style="width:40px;height:30px;border:0;background:#111;color:#fff;text-align:center"><button style="border:0;background:none;padding:8px">&#x203A;</button><span>of 2</span><span style="border-left:1px dashed #555;height:30px"></span><button style="border:0;background:none;padding:8px">&minus;</button><span style="text-transform:uppercase">Zoom</span><button style="border:0;background:none;padding:8px">+</button><span style="border-left:1px dashed #555;height:30px"></span><button aria-pressed="true" style="border:0;background:#111;color:#fff;padding:8px 14px">&#x2196;</button><button aria-pressed="false" style="border:0;background:none;padding:8px 14px">T</button><button aria-pressed="false" style="border:0;background:none;padding:8px 14px">&#x270E;</button></div><div id="dv-options" style="height:52px"></div></div><div style="margin:24px auto;width:520px;min-height:640px;background:#fff;padding:48px 56px;box-sizing:border-box;position:relative"><h2 style="margin:0 0 16px">Submitted work</h2><p style="color:#333;line-height:1.6">Three sources, APA. The argument opens with the problem and the evidence for it.</p><canvas id="dv-scan" width="408" height="200" style="display:block;width:408px;height:200px;margin-top:12px"></canvas><script>(function(){var c=document.getElementById("dv-scan").getContext("2d");c.fillStyle="#fafafa";c.fillRect(0,0,408,200);c.fillStyle="#d6d6d6";for(var y=14;y<200;y+=18)c.fillRect(0,y,y%54?408:300,7);})();</script><div id="docviewer-mark" style="position:absolute;right:-12px;top:120px;background:#ffe9a8;border:1px solid #e0b100;border-radius:6px;padding:10px 12px;width:180px;font-size:13px;color:#4a3b00">Good evidence — cite the second study too.</div></div></body></html>`);
    }
    if (path.startsWith('/api/') || path === '/dashboard/view') return json(res, { errors: [{ message: 'not found' }] }, 404);
    if (/^\/courses\/\w+\/external_tools\/retrieve/.test(path)) { // Canvas's launch of a tool (a course's, an assignment's, a module's): the tool's own page framed, here a line of text

      res.writeHead(200, { 'content-type': 'text/html' });
      return res.end('<html><body style="font-family:sans-serif;padding:20px">Embedded tool content</body></html>');
    }
    if (path.startsWith('/images/thumbnails/')) { // a picture's thumbnail, as Canvas keeps one for each image file (the Files grid afloat shows it)
      res.writeHead(200, { 'content-type': 'image/svg+xml' });
      return res.end('<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128"><rect width="128" height="128" fill="#f4f1e8"/><path d="M14 40h70M14 58h96M14 76h58" stroke="#2d6cdf" stroke-width="5" stroke-linecap="round"/><circle cx="96" cy="94" r="16" fill="none" stroke="#e5484d" stroke-width="5"/></svg>');
    }
    if (path === '/images/tool-icon.svg') { // the school's own tool's icon in Canvas's nav (My Materials): white, drawn for the dark nav as a tool's icon is
      res.writeHead(200, { 'content-type': 'image/svg+xml' });
      return res.end('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64"><g fill="none" stroke="#fff" stroke-width="4" stroke-linejoin="round"><path d="M8 12h12v40H8zM23 18h12v34H23z"/><path d="M38 21l11-3 9 33-11 3z"/></g></svg>');
    }
    if (path.startsWith('/files/') && !path.endsWith('/file_preview')) { // a file's bytes, as its content type says (an attachment, the way Canvas's download URL serves them)
      const fid = path.split('/')[2];
      const f = Object.values(files).flat().find((x) => x.id === fid);
      const type = f?.['content-type'] || 'application/pdf';
      if (type.startsWith('image/')) { res.writeHead(200, { 'content-type': 'image/svg+xml', 'content-disposition': 'attachment' }); return res.end('<svg xmlns="http://www.w3.org/2000/svg" width="640" height="360"><rect width="640" height="360" fill="#f4f1e8"/><text x="24" y="60" font-size="28" font-family="sans-serif">Lecture 3 whiteboard</text></svg>'); }
      if (type.startsWith('text/')) { res.writeHead(200, { 'content-type': 'text/plain; charset=utf-8', 'content-disposition': 'attachment' }); return res.end('Reading list\n- Chapter 3\n- Chapter 4, sections 1-2\n'); }
      res.writeHead(200, { 'content-type': type, 'content-disposition': 'attachment' });
      if (type === 'application/pdf') return res.end(pdfFile(fid, f?.display_name)); // a real PDF: the viewer draws it with pdf.js
      return res.end('%PDF-1.4 mock');
    }
    // Canvas's own preview of a file, made to be framed. A course context only resolves the course's
    // own files: a submission attachment is the student's, so asking for it under /courses/:id is
    // the 404 page, exactly as real Canvas answers.
    if (/^\/(courses|groups)\/\w+\/files\/\w+\/file_preview$/.test(path)) {
      const fid = path.split('/')[4];
      if (!Object.values(files).flat().some((x) => x.id === fid)) {
        res.writeHead(404, { 'content-type': 'text/html; charset=utf-8' });
        return res.end('<html><body><h1>Whoops... Looks like nothing is here!</h1><p>Page Not Found</p></body></html>');
      }
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
      return res.end('<html><body style="font-family:sans-serif;padding:20px"><div id="file_preview">Canvas file preview</div></body></html>');
    }
    if (/^\/files\/\w+\/file_preview$/.test(path)) { // the same preview with no context: any file the user can read
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
      return res.end('<html><body style="font-family:sans-serif;padding:20px"><div id="file_preview" data-bcv-scope="no-context">Canvas file preview</div></body></html>');
    }
    if (path.startsWith('/equation_images/')) {
      // Canvas does not typeset a formula itself: it hands the LaTeX to its equation service and
      // serves back what that returns — an SVG sized in points, at the service's own text size, so
      // the browser renders it a third larger again and a stacked formula comes back two lines tall.
      let tex = path.slice('/equation_images/'.length);
      try { tex = decodeURIComponent(tex); } catch { /* leave it as it came */ }
      const tall = /\\frac|\\lim|\\sum|\\int|\\sqrt/.test(tex);
      const [w, hh] = tall ? [58, 34] : [30, 12];
      res.writeHead(200, { 'content-type': 'image/svg+xml' });
      return res.end(`<svg xmlns="http://www.w3.org/2000/svg" width="${w}pt" height="${hh}pt" viewBox="0 0 ${w} ${hh}"><text x="0" y="${hh - 2}" font-size="9" font-family="serif">${tex.replace(/[<>&]/g, '')}</text></svg>`);
    }
    if (path.startsWith('/media_objects_iframe/')) { // Canvas's player for a video its editor put in: a page of its own, framed at the size the author gave
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
      return res.end('<!doctype html><html><body style="margin:0;background:#000"><video controls style="width:100%;height:100vh;display:block"></video></body></html>');
    }
    if (path === '/logout') { // Canvas's logout: a DELETE (a POST with _method=delete) carrying the session's token
      const params = new URLSearchParams(raw);
      if (req.method === 'POST' && params.get('_method') === 'delete' && params.get('authenticity_token') === CSRF) {
        res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
        return res.end('<html><body><h1>Logged out</h1><p>You are logged out.</p></body></html>');
      }
      res.writeHead(req.method === 'GET' ? 200 : 422, { 'content-type': 'text/html; charset=utf-8' });
      return res.end(req.method === 'GET' ? '<html><body><h1>Log out?</h1><form method="post"><button>Log out</button></form></body></html>' : '<html><body><h1>Page Error</h1><p>There was a problem with your last request.</p></body></html>');
    }
    const handler = htmlPages[path];
    let qm;
    const slow = (fn) => setTimeout(fn, mockConfig.quizPageDelay || 0); // test-only: a slow quiz page, to watch the progress fill
    if (req.method === 'GET' && (qm = path.match(/^\/courses\/(\w+)\/quizzes\/(\w+)\/take(?:\/questions\/(\w+))?$/)) && (!handler || (quizSubs.get(qm[2]) || []).some((x) => x.workflow_state === 'untaken'))) { // Canvas's own quiz-taking page (a fixed page of our own stands in only while no attempt is open)
      const [cid, quizId, qid] = [qm[1], qm[2], qm[3] || url.searchParams.get('question_id')];
      return slow(() => {
        const html = takePage(cid, quizId, qid);
        if (!html) { res.writeHead(302, { location: `/courses/${cid}/quizzes/${quizId}` }); return res.end(); } // no open attempt: back to the quiz page, as Canvas does
        res.writeHead(200, { 'content-type': 'text/html; charset=utf-8', 'set-cookie': `_csrf_token=${encodeURIComponent(CSRF)}; Path=/` });
        res.end(html);
      });
    }
    if (!handler && req.method === 'GET' && (qm = path.match(/^\/courses\/(\w+)\/quizzes\/(\w+)\/history$/))) { // Canvas's results page for an attempt
      const html = historyPage(qm[1], qm[2], url.searchParams.get('quiz_submission_id'), url.searchParams.get('version'));
      if (!html) { res.writeHead(302, { location: `/courses/${qm[1]}/quizzes/${qm[2]}` }); return res.end(); } // (no results to show: back to the quiz page, as Canvas does)
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
      return res.end(html);
    }
    if (req.method === 'POST' && (qm = path.match(/^\/courses\/(\w+)\/quizzes\/(\w+)\/take$/))) { // (2.99.155) Canvas's Take the Quiz: the attempt begun (or the open one kept), then its first page
      const [cid, quizId] = [qm[1], qm[2]];
      if (!(quizSubs.get(quizId) || []).some((x) => x.workflow_state === 'untaken')) startAttempt(cid, quizId, Object.fromEntries(new URLSearchParams(raw)));
      res.writeHead(302, { location: `/courses/${cid}/quizzes/${quizId}/take` });
      return res.end();
    }
    if (req.method === 'POST' && (qm = path.match(/^\/courses\/(\w+)\/quizzes\/(\w+)\/submissions$/))) { // (2.99.155) its Submit: the last answers kept, the attempt handed in
      const [cid, quizId] = [qm[1], qm[2]];
      const s = (quizSubs.get(quizId) || []).find((x) => x.workflow_state === 'untaken');
      if (s && new URLSearchParams(raw).get('validation_token') === s.validation_token) { recordAnswer(cid, quizId, s.id, raw); completeAttempt(s); }
      res.writeHead(302, { location: `/courses/${cid}/quizzes/${quizId}` });
      return res.end();
    }
    if (req.method === 'POST' && (qm = path.match(/^\/courses\/(\w+)\/quizzes\/(\w+)\/submissions\/([\w-]+)\/record_answer$/))) { // its Next / Previous
      const [cid, quizId, sid] = [qm[1], qm[2], qm[3]];
      return slow(() => { res.writeHead(302, { location: recordAnswer(cid, quizId, sid, raw) }); res.end(); });
    }
    res.writeHead(200, { 'content-type': 'text/html; charset=utf-8', 'set-cookie': `_csrf_token=${encodeURIComponent(CSRF)}; Path=/` });
    flashNow = url.searchParams.get('mockflash') === '1'; // (Canvas's banners up on this page: see flashScript)
    res.end(handler ? handler() : page({ title: path.split('/').pop() || 'Canvas', courseId: (path.match(/^\/courses\/(\d+)/) || [])[1], body: `<h1>${path}</h1><p>Mock page rendered by Canvas.</p>` }));
    flashNow = false;
  });
});

server.listen(port, () => console.log(`Mock Canvas listening on http://localhost:${port}`));
