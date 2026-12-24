/* Data layer for the redesigned interface. Every number on screen traces
 * back to a Canvas API response field loaded here; nothing is estimated.
 * Loaders cache in extension storage (see lib/canvas-api.js) so screens
 * paint from cache and refresh in the background. */
(function () {
  const BCV = (self.BCV = self.BCV || {});
  const C = BCV.canvas;
  const U = BCV.ui;
  const IC = BCV.IC;
  const api = BCV.api;
  const MIN = 60e3;
  // (2.99.35) Every read the apps' screens are built from takes `maxAge` (ms) beside force and refresh: an answer
  // older than that is read from Canvas again, whatever its lifetime here, and the age goes on to the reads it is
  // built from. The apps check the screen on show against Canvas once a minute with it (native-app.js call); without
  // it nothing changes. Who is signed in (me), the course colours and the school's help links are not read again for
  // it: the first two change only by the student's own hand here (which forgets them at once), the last hardly ever.
  // What a course holds (its record, tabs, pages, files, people, groups…) is kept 10 minutes at most.

  /** Canvas's page ENV. Content scripts cannot see page globals, so it is
   *  parsed out of the inline <script> Canvas emits in the document head. */
  let envCache = null;
  function env() {
    if (envCache) return envCache;
    if (BCV.lms?.d2l && BCV.d2l) return (envCache = BCV.d2l.env()); // (Brightspace's page says who is signed in: lib/d2l-api.js)
    envCache = {};
    try {
      for (const s of document.querySelectorAll('script:not([src])')) {
        const text = s.textContent || '';
        const idx = text.search(/\bENV\s*=\s*\{/);
        if (idx < 0) continue;
        const start = text.indexOf('{', idx);
        let depth = 0, inStr = false, esc = false, end = -1;
        for (let i = start; i < text.length; i++) {
          const ch = text[i];
          if (inStr) {
            if (esc) esc = false;
            else if (ch === '\\') esc = true;
            else if (ch === '"') inStr = false;
          } else if (ch === '"') inStr = true;
          else if (ch === '{') depth++;
          else if (ch === '}' && --depth === 0) {
            end = i;
            break;
          }
        }
        if (end > start) {
          envCache = JSON.parse(text.slice(start, end + 1));
          break;
        }
      }
    } catch {
      envCache = {};
    }
    return envCache;
  }

  // ---- local per-site preferences (things Canvas has no API for) ---------------
  // ---- the student's own metadata for this site (priorities, views, goals…) --------------------
  // One object in storage.local, shared by every tab on the site. A write reads the object again
  // first and changes only its own key, and a change made in another tab replaces this tab's copy
  // — so a tab that has sat open for a while never puts a stale object back over what was set in
  // another (the priorities on To Do were the usual casualty).
  // Within a tab the writes go one at a time, each read-then-write against storage, and a write
  // shows in this tab's copy the moment it is asked for (a read right after it sees it), so two
  // quick writes never lose each other's key either.
  const prefKey = `prefs:${location.host}`;
  let prefsCache = null;
  const pending = []; // writes asked for but not in storage yet: laid over whatever storage says
  const readPrefs = async () => {
    try {
      const r = await api.storage.local.get(prefKey);
      return r[prefKey] && typeof r[prefKey] === 'object' ? { ...r[prefKey] } : {};
    } catch {
      return {};
    }
  };
  const applyOp = (p, op) => {
    if (op.fn) p[op.key] = op.fn(p[op.key]); // (2.99.164: worked out from what storage holds as it is written)
    else if ('value' in op) p[op.key] = op.value;
    else {
      const cur = p[op.key] && typeof p[op.key] === 'object' ? { ...p[op.key] } : {};
      for (const [k, v] of Object.entries(op.patch)) { if (v === null || v === undefined) delete cur[k]; else cur[k] = v; }
      p[op.key] = cur;
    }
    return p;
  };
  const withPending = (p) => pending.reduce((acc, op) => applyOp(acc, op), { ...p });
  async function prefs() {
    if (!prefsCache) prefsCache = withPending(await readPrefs());
    return prefsCache;
  }
  async function pref(key, fallback = null) {
    const p = await prefs();
    return p[key] === undefined ? fallback : p[key];
  }
  /** A pref as this tab already holds it, without waiting (undefined → `fallback`, as is one not read yet): for a
   *  placeholder drawn before the screen's own read lands (gpa.js skeleton). */
  const prefNow = (key, fallback = null) => (prefsCache && prefsCache[key] !== undefined ? prefsCache[key] : fallback);
  let writing = Promise.resolve();
  function write(op) {
    pending.push(op);
    if (prefsCache) prefsCache = applyOp({ ...prefsCache }, op);
    const done = writing.then(async () => {
      const p = applyOp(await readPrefs(), op); // the latest object in storage, this change on it
      try {
        await api.storage.local.set({ [prefKey]: p });
      } catch {
        /* ignore */
      }
      pending.splice(pending.indexOf(op), 1);
      prefsCache = withPending(p);
      return p[op.key];
    });
    writing = done.catch(() => {});
    return done;
  }
  /** Writes one key. */
  const setPref = (key, value) => write({ key, value });
  /** Changes some entries of an object-valued pref (a null entry deletes), and resolves to the
   *  whole object as it is now — for maps that several tabs edit, such as the To Do priorities. */
  const mergePref = (key, patch) => write({ key, patch: patch || {} });
  /** (2.99.164) A pref worked out from what storage holds the moment it is written — never from a copy read before —
   *  and resolves to it: a list added to here and elsewhere (the GPA history) is never put back shorter. `fn` is given
   *  the stored value and returns the next; it may run more than once (laid over a newer read), so it must be pure. */
  const updatePref = (key, fn) => write({ key, fn });
  try {
    api.storage.onChanged.addListener((changes, area) => {
      if (area !== 'local' || !changes[prefKey]) return;
      const next = changes[prefKey].newValue;
      prefsCache = withPending(next && typeof next === 'object' ? next : {});
    });
  } catch {
    /* no change events here: each write still reads the latest object first */
  }

  // ---- user + site --------------------------------------------------------------
  function me({ force = false, refresh = false } = {}) {
    return C.cached('me', 60 * MIN, async () => {
      try {
        // the user record, and the profile beside it: the e-mail and the login are only on the profile
        const [u, p] = await Promise.all([C.get('/api/v1/users/self'), C.get('/api/v1/users/self/profile').catch(() => null)]);
        return { id: String(u.id), name: u.name || u.short_name, shortName: u.short_name || u.name, avatar: u.avatar_url || p?.avatar_url || null, pronouns: u.pronouns || p?.pronouns || null, email: p?.primary_email || u.email || null, loginId: p?.login_id || u.login_id || null, calendarFeed: p?.calendar?.ics || null }; // (2.99.107: the feed Calendar → Sync offers to calendar apps)
      } catch {
        const e = env();
        const cu = e.current_user || {};
        return { id: String(e.current_user_id || ''), name: cu.display_name || 'Account', shortName: cu.display_name || 'Account', avatar: cu.avatar_image_url || null, pronouns: null, email: null, loginId: null, calendarFeed: null };
      }
    }, { force, refresh });
  }

  function account() {
    return C.cached('account', 24 * 60 * MIN, async () => {
      const id = env().DOMAIN_ROOT_ACCOUNT_ID;
      if (!id) return null;
      try {
        const a = await C.get(`/api/v1/accounts/${id}`);
        return a?.name ? { id: String(a.id), name: a.name } : null;
      } catch {
        return null;
      }
    });
  }

  // ---- courses ------------------------------------------------------------------------
  /** The user's course colours, exactly as Canvas paints its dashboard cards. Every Canvas
   *  page already carries them (ENV.PREFERENCES.custom_colors); the API confirms them. */
  function colors({ force = false, refresh = false } = {}) {
    return C.cached('colors', 60 * MIN, async () => {
      const fromPage = env().PREFERENCES?.custom_colors || {};
      try {
        const r = await C.get('/api/v1/users/self/colors');
        return { ...fromPage, ...(r?.custom_colors || {}) };
      } catch {
        return fromPage;
      }
    }, { force, refresh });
  }

  const COURSE_INCLUDE = ['term', 'favorites', 'total_scores', 'teachers', 'sections', 'course_image'];
  function rawCourses({ force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached('courses:all', 15 * MIN, () =>
      C.get('/api/v1/courses', {
        params: { per_page: 100, include: COURSE_INCLUDE },
        all: true,
        maxPages: 5,
      }), { force, refresh, maxAge });
  }
  /** The courses Canvas lists under Past Enrollments. Canvas's course list never hands back an
   *  enrollment that has been concluded — one a school concludes for each student as they finish
   *  (an on-demand course), or a course the school closed — and asking it for completed ones only
   *  filters the current list. So they are found from the student's own enrollments
   *  (state[]=completed: concluded by date or by hand), and each course the list did not already
   *  bring is asked for by its id; Canvas lets a past student read a concluded course. Its answer
   *  carries no enrollment for a concluded one, so the enrollment found is put on it (completed,
   *  with its grades). A course closed to the student by its dates refuses, and is left out, as
   *  Canvas's own All Courses leaves it out. Only All Courses asks (courses({ past: true })), so
   *  no other screen pays for the requests. */
  const DONE_MAX = 50;
  function doneCourses({ force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached('courses:done', 10 * MIN, async () => {
      const [enrs, list] = await Promise.all([
        C.get('/api/v1/users/self/enrollments', { params: { per_page: 100, state: ['completed'] }, all: true, maxPages: 5 }).catch(() => []),
        rawCourses({ maxAge }).catch(() => []),
      ]);
      const have = new Set((list || []).filter((c) => !c.access_restricted_by_date).map((c) => String(c.id)));
      const byCourse = new Map(); // course id → the enrollment that ended there
      for (const e of enrs || []) {
        const id = String(e.course_id || '');
        if (id && !have.has(id) && !byCourse.has(id)) byCourse.set(id, e);
      }
      const got = await Promise.all([...byCourse.keys()].slice(0, DONE_MAX).map((id) => C.get(`/api/v1/courses/${id}`, { params: { include: COURSE_INCLUDE } }).catch(() => null)));
      return got.filter((c) => c?.id && !c.access_restricted_by_date).map((c) => {
        const e = byCourse.get(String(c.id)) || {};
        const g = e.grades || {};
        const ended = { type: e.type, role: e.role, enrollment_state: 'completed', computed_current_score: g.current_score ?? null, computed_current_grade: g.current_grade ?? null, computed_final_score: g.final_score ?? null, computed_final_grade: g.final_grade ?? null };
        return { ...c, enrollments: [ended, ...(c.enrollments || [])] };
      });
    }, { force, refresh, maxAge });
  }

  function cards({ force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached('cards', 5 * MIN, () => C.get('/api/v1/dashboard/dashboard_cards'), { force, refresh, maxAge });
  }

  const now = () => new Date();
  const isoDay = (d) => U.startOfDay(d).toISOString().replace(/\.\d{3}Z$/, 'Z');
  // Canvas answers these when one of the contexts in a request is off-limits
  const REFUSED = new Set([401, 403, 404]);
  function courseState(c, t = now()) {
    const term = c.term || {};
    const enr = (c.enrollments || [])[0] || {};
    // a course's own dates govern only when it says so (restrict_enrollments_to_course_dates); the
    // term's otherwise — and a term that has ended is a past course, whatever the course's own say
    const own = c.restrict_enrollments_to_course_dates === true;
    const start = U.parse((own && c.start_at) || term.start_at);
    const end = U.parse((own && c.end_at) || term.end_at);
    if (c.workflow_state === 'completed' || enr.enrollment_state === 'completed' || (end && end < t)) return 'past';
    if (enr.enrollment_state === 'invited' || enr.enrollment_state === 'creation_pending' || (start && start > t)) return 'future';
    return 'current';
  }

  /** All courses, decorated with colour, palette, favourite flag and state. Decorated once per
   *  answer: the same list, colours and mode give the same objects back (every screen asks for
   *  the courses, some several times a draw, and each ask used to build the whole set anew).
   *  `past` adds the concluded enrollments (All Courses' Past). A course closed to the student by
   *  its dates comes back as a bare id ({ id, access_restricted_by_date }): no name, no term, and
   *  it cannot be opened. Canvas's own All Courses leaves those out, and so does this list. */
  const coursesMemo = { false: null, true: null }; // per `past`: { list, done, cols, dark, out }
  async function courses({ force = false, refresh = false, maxAge = 0, past = false } = {}) {
    past = !!past;
    // (2.99.35) the concluded courses at ten minutes' age at least: they do not change, and an app's live check of All
    // Courses (an age of a minute) read every one of them again — up to 50 requests — each minute
    const [list, done, cols, dark] = await Promise.all([rawCourses({ force, refresh, maxAge }), past ? doneCourses({ force, refresh, maxAge: maxAge > 0 ? Math.max(maxAge, 10 * MIN) : 0 }) : null, colors({ force, refresh }), Promise.resolve(BCV.early?.isDark?.() ?? false)]);
    const memo = coursesMemo[past];
    const quiet = !!BCV.quietColors; // (2.99.128: Silent mode — the courses' colours go quiet, U.quiet)
    if (memo && memo.list === list && memo.done === done && memo.cols === cols && memo.dark === dark && memo.quiet === quiet) return memo.out;
    const seen = new Set();
    const out = [];
    let fallbackIdx = 0;
    for (const c of [...(list || []), ...(done || [])]) {
      const id = String(c.id);
      if (seen.has(id) || c.access_restricted_by_date) continue;
      seen.add(id);
      const enr = (c.enrollments || [])[0] || {};
      let color = cols[`course_${id}`];
      if (!color) color = U.FALLBACK_COLORS[fallbackIdx++ % U.FALLBACK_COLORS.length];
      if (quiet) color = U.quiet(color);
      out.push({
        id,
        raw: c,
        name: c.name || c.course_code || `Course ${id}`,
        originalName: c.original_name || c.name,
        nickname: c.original_name ? c.name : null,
        code: c.course_code || c.name,
        term: c.term?.name || '',
        termId: c.term?.id ? String(c.term.id) : null,
        termStart: c.term?.start_at || null, // (the term's dates, for the course header)
        termEnd: c.term?.end_at || null,
        favorite: !!c.is_favorite,
        state: courseState(c),
        role: roleLabel(enr.type || enr.role),
        score: enr.computed_current_score ?? null,
        grade: enr.computed_current_grade ?? null,
        finalScore: enr.computed_final_score ?? null, // (ungraded work counted as zero: what the term would end on today)
        finalGrade: enr.computed_final_grade ?? null,
        hideFinal: !!c.hide_final_grades, // (the teacher withholds the total: Canvas sends no current score then)
        teachers: (c.teachers || []).map((t) => t.display_name).filter(Boolean),
        sections: (c.sections || []).map((s) => s.name).filter(Boolean),
        image: c.image_download_url || null,
        defaultView: c.default_view || 'wiki',
        weighted: !!c.apply_assignment_group_weights,
        gradingStandardId: c.grading_standard_id !== null && c.grading_standard_id !== undefined ? String(c.grading_standard_id) : null, // (2.99.158: the course's own grading scheme, where its teacher set one)
        color,
        palette: U.palette(color, dark),
        url: `/courses/${id}`,
      });
    }
    coursesMemo[past] = { list, done, cols, dark, quiet, out };
    return out;
  }
  function roleLabel(type) {
    const t = String(type || '').toLowerCase();
    if (t.includes('teacher')) return 'Teacher';
    if (t.includes('ta')) return 'TA';
    if (t.includes('designer')) return 'Designer';
    if (t.includes('observer')) return 'Observer';
    return 'Student';
  }

  /** (2.99.164) A training course ("Canvas Student Training", "Title IX Training"): never chosen for the student — left
   *  out of Select all, of the courses shown while nothing is starred, and of what is starred along with a first star.
   *  One the student stars is theirs, and shows. */
  const isTraining = (c) => !!c && /training/i.test([c.name, c.originalName, c.code].filter(Boolean).join(' '));
  /** Leaves the training courses out of a list Simpl chose — unless that would leave none. */
  const lessTraining = (list) => { const kept = (list || []).filter((c) => !isTraining(c)); return kept.length ? kept : (list || []); };

  /** Favourite courses in dashboard order (falls back to all current courses). (2.99.164) While nothing is starred —
   *  Canvas then shows every current course — the training courses are left out. */
  async function favorites({ force = false, refresh = false, maxAge = 0 } = {}) {
    const [all, cardList] = await Promise.all([courses({ force, refresh, maxAge }), cards({ force, refresh, maxAge }).catch(() => [])]);
    const byId = new Map(all.map((c) => [c.id, c]));
    const starred = all.some((c) => c.favorite);
    const order = (cardList || []).map((k) => String(k.id));
    const favs = order.map((id) => byId.get(id)).filter(Boolean).map((c) => {
      const k = (cardList || []).find((x) => String(x.id) === c.id) || {};
      return { ...c, favorite: true, shortName: k.shortName || c.name, subtitle: k.subtitle || c.sections[0] || '', cardTerm: k.term || c.term, links: k.links || [] };
    });
    if (favs.length) return starred ? favs : lessTraining(favs);
    return lessTraining(all.filter((c) => c.state === 'current').map((c) => ({ ...c, shortName: c.name, subtitle: c.sections[0] || '', cardTerm: c.term, links: [] })));
  }

  async function setFavorite(courseId, on) {
    if (on) {
      // Until you star something, Canvas shows every current course on the dashboard.
      // Starring the first one would leave it alone up there, so star what is shown too.
      const all = await courses().catch(() => []);
      if (all.length && !all.some((c) => c.favorite)) {
        const shown = await cards().catch(() => []);
        const byId = new Map(all.map((c) => [String(c.id), c]));
        for (const k of shown || []) if (String(k.id) !== String(courseId) && !isTraining(byId.get(String(k.id)) || k)) await C.post(`/api/v1/users/self/favorites/courses/${k.id}`, {}).catch(() => {});
      }
      await C.post(`/api/v1/users/self/favorites/courses/${courseId}`, {});
    } else {
      // with nothing starred, Canvas shows every current course and none is a favourite to
      // delete: taking one off the dashboard means starring all the others, so the rest stay
      const all = await courses().catch(() => []);
      if (all.length && !all.some((c) => c.favorite)) {
        const shown = await cards().catch(() => []);
        const byId = new Map(all.map((c) => [String(c.id), c]));
        for (const k of shown || []) if (String(k.id) !== String(courseId) && !isTraining(byId.get(String(k.id)) || k)) await C.post(`/api/v1/users/self/favorites/courses/${k.id}`, {}).catch(() => {});
      } else await C.del(`/api/v1/users/self/favorites/courses/${courseId}`);
    }
    await Promise.all([C.invalidate('courses:all'), C.invalidate('cards')]);
  }

  /** (2.99.152) The current courses starred exactly as chosen: each one given starred, every other current course not —
   *  as Canvas's own Customize Dashboard leaves them. (setFavorite, for one star at a time, stars what is shown with it
   *  when nothing was starred yet, so a set chosen one by one from there came out as every course.) Past courses' stars
   *  are left as they are. None chosen leaves none starred: Canvas then shows every current course, as for a student
   *  who never chose. */
  async function setFavorites(ids) {
    const on = new Set((ids || []).map(String));
    const all = (await courses({ force: true }).catch(() => [])).filter((c) => c.state === 'current');
    for (const c of all) {
      if (on.has(String(c.id))) await C.post(`/api/v1/users/self/favorites/courses/${c.id}`, {}).catch(() => {});
      else await C.del(`/api/v1/users/self/favorites/courses/${c.id}`).catch(() => {}); // (not starred: Canvas says so, and nothing changes)
    }
    await Promise.all([C.invalidate('courses:all'), C.invalidate('cards')]);
  }

  // ---- (2.99.169) a new term: the current courses changed since the student last chose theirs ----------------------------
  // The school's current courses, as they stood when the student last chose theirs (the setup, Choose Courses), are kept
  // per school. When the current courses differ — a course added (a new term begun), one gone (a term ended) — termCheck
  // says so, with each one's name, and every app asks the student to choose their courses again, from none ticked. A
  // training course comes and goes without asking (the setup never ticks one); the first look after this update keeps
  // today's courses and asks nothing.
  const termKey = () => `courses:seen:${location.host}`;
  const termNow = (all) => {
    const current = (all || []).filter((c) => c.state === 'current');
    const training = (c) => isTraining(c) && !current.every((x) => isTraining(x));
    return current.filter((c) => !training(c)).map((c) => ({ id: String(c.id), label: c.nickname || c.name || c.code || 'Course' }));
  };
  /** Today's current courses kept as the ones chosen from (a setup finished, the courses chosen). */
  async function termSeen(all = null) {
    const list = termNow(all || await courses({ force: true }));
    await api.storage.local.set({ [termKey()]: list });
    return list;
  }
  /** Whether the current courses changed since they were last chosen: { changed, added, removed } (names), and addedIds
   *  (the added ones', for a chooser to mark them new). `since`, for the screenshot suites: the courses to compare against
   *  in place of the ones kept. Asks nothing before a setup is finished (the first run's setup asks anyway). */
  async function termCheck({ since = null, done = true } = {}) {
    const none = { changed: false, added: [], removed: [], addedIds: [] };
    if (!done) return none;
    const all = await courses({ force: true }).catch(() => null);
    if (!all) return none;
    const now = termNow(all);
    let kept = Array.isArray(since) ? since : null;
    if (!kept) { try { kept = (await api.storage.local.get(termKey()))?.[termKey()]; } catch { kept = null; } }
    if (!Array.isArray(kept)) { await termSeen(all).catch(() => {}); return none; }
    const idOf = (c) => String(c?.id ?? c);
    const was = new Set(kept.map(idOf));
    const is = new Set(now.map((c) => c.id));
    const fresh = now.filter((c) => !was.has(c.id));
    const removed = kept.filter((c) => !is.has(idOf(c))).map((c) => (c && c.label) || all.find((x) => String(x.id) === idOf(c))?.name || 'A course');
    return { changed: fresh.length > 0 || removed.length > 0, added: fresh.map((c) => c.label), removed, addedIds: fresh.map((c) => c.id) };
  }

  /** A course nickname, Canvas's own: every course list then carries it as the name (the real
   *  name stays as original_name). An empty name removes it. */
  async function setNickname(courseId, name) {
    const nick = String(name || '').trim();
    if (nick) await C.put(`/api/v1/users/self/course_nicknames/${courseId}`, { nickname: nick });
    else await C.del(`/api/v1/users/self/course_nicknames/${courseId}`);
    await Promise.all([C.invalidate('courses:all'), C.invalidate('cards'), C.invalidate(`course:${courseId}`)]);
  }

  /** Term to show under the site name: the term shared by most favourite courses. */
  async function currentTerm({ maxAge = 0 } = {}) {
    const favs = await favorites({ maxAge }).catch(() => []);
    const counts = new Map();
    for (const c of favs) if (c.term) counts.set(c.term, (counts.get(c.term) || 0) + 1);
    let best = '';
    let n = 0;
    for (const [t, k] of counts) if (k > n) { best = t; n = k; }
    return best;
  }

  // ---- dashboard view (stored on the Canvas user) -------------------------------------
  // (2.99.132) the List or Recent activity: Canvas's Card View, or a Cards kept from before, opens the List
  const VIEW_MAP = { cards: 'list', planner: 'list', activity: 'activity' };
  const VIEW_BACK = { list: 'planner', activity: 'activity' };
  async function dashboardView() {
    const e = env();
    const fromEnv = e.PREFERENCES?.dashboard_view;
    if (fromEnv && VIEW_MAP[fromEnv]) return VIEW_MAP[fromEnv];
    const local = await pref('dashboardView');
    if (local) return local === 'activity' ? 'activity' : 'list';
    try {
      const r = await C.get('/dashboard/view');
      if (r?.dashboard_view && VIEW_MAP[r.dashboard_view]) return VIEW_MAP[r.dashboard_view];
    } catch {
      /* not every Canvas exposes it */
    }
    return 'list';
  }
  async function setDashboardView(view) {
    await setPref('dashboardView', view);
    try {
      await C.put('/dashboard/view', { dashboard_view: VIEW_BACK[view] || 'planner' });
      if (env().PREFERENCES) env().PREFERENCES.dashboard_view = VIEW_BACK[view];
    } catch {
      /* stored locally anyway */
    }
  }

  // ---- planner / to do ---------------------------------------------------------------------
  function isoDays(n) {
    return U.addDays(U.startOfDay(now()), n).toISOString();
  }
  function rawPlanner(days = 21, { force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached(`planner:${days}`, 1.5 * MIN, () => // (what is due changes under a tab left open: short-lived)
      C.get('/api/v1/planner/items', { params: { start_date: isoDays(-14), end_date: isoDays(days), per_page: 100 }, all: true, maxPages: 5 }), { force, refresh, maxAge }); // (two weeks back: what is overdue, on To Do and in Notifications alike)
  }

  /** Normalise a planner item: what it is, whether it is actually due, and its state. */
  function classify(item, courseMap = null) {
    const type = item.plannable_type;
    const p = item.plannable || {};
    let kind = 'Assignment', icon = IC.doc, isDue = true;
    if (type === 'quiz') { kind = 'Quiz'; icon = IC.bolt; }
    else if (type === 'discussion_topic') {
      const graded = !!(p.assignment_id || p.due_at || (item.submissions && typeof item.submissions === 'object'));
      kind = graded ? 'Discussion · graded' : 'Discussion';
      icon = IC.disc;
      isDue = graded;
    } else if (type === 'wiki_page') { kind = 'Page'; icon = IC.page; isDue = false; }
    else if (type === 'calendar_event') { kind = 'Event'; icon = IC.cal; isDue = false; }
    else if (type === 'planner_note') { kind = 'My task'; icon = IC.task; isDue = false; } // a task the student added (a Canvas planner note)
    else if (type === 'announcement') { kind = 'Announcement'; icon = IC.bell; isDue = false; }
    else if (type === 'assessment_request') { kind = 'Peer review'; icon = IC.people; }
    else if (type === 'assignment') { isDue = !!(p.due_at || item.plannable_date); }
    const subs = item.submissions && typeof item.submissions === 'object' ? item.submissions : {};
    const date = U.parse(p.due_at || p.todo_date || p.start_at || item.plannable_date);
    const courseId = item.course_id ? String(item.course_id) : null;
    const course = courseId && courseMap ? courseMap.get(courseId) : null;
    const custom = type === 'planner_note';
    return {
      id: `${type}:${item.plannable_id}`, // stable: what priority and other student metadata key on
      raw: item,
      type,
      kind,
      icon,
      isDue,
      date,
      custom, // not a course: excluded from every course count, and the only rows that can be deleted
      title: p.title || p.name || 'Untitled',
      points: p.points_possible ?? null,
      courseId,
      courseName: course?.name || item.context_name || (custom ? 'My task' : ''),
      course,
      submitted: !!(subs.submitted || subs.graded),
      graded: !!subs.graded,
      missing: !!subs.missing,
      late: !!subs.late,
      excused: !!subs.excused,
      feedback: !!subs.has_feedback, // (the teacher wrote back: a comment, a rubric)
      newActivity: !!item.new_activity, // (something happened since you last looked, as Canvas's own list marks it)
      redo: !!subs.redo_request,
      complete: !!item.planner_override?.marked_complete,
      dismissed: !!item.planner_override?.dismissed,
      url: item.html_url || (custom ? '/#todo' : courseId ? `/courses/${courseId}` : '/'),
    };
  }

  /** A task of the student's own: a Canvas planner note (mockup 12), so it lives in the same
   *  planner list as everything else and on every device. `todoDate` is an ISO datetime or null
   *  (a task the student left undated stays undated — nothing invents a due date). */
  async function createNote({ title, todoDate = null, courseId = null }) {
    const body = { title, todo_date: todoDate, course_id: courseId || undefined };
    const note = await C.post('/api/v1/planner_notes', body);
    await invalidatePlanner();
    return note;
  }
  async function deleteNote(id) {
    await C.del(`/api/v1/planner_notes/${encodeURIComponent(id)}`);
    await invalidatePlanner();
  }
  /** Several notes in one go — a repeating task is one note per occurrence, so each can be ticked
   *  off on its own and every device sees them — sent three at a time, the planner read again once
   *  after the last. `onEach(done, total)` follows the progress. A refusal part-way stops the rest;
   *  the notes already written stay (the caller reads the list again and shows them). */
  async function createNotes(list, { onEach = null } = {}) {
    const out = [];
    const queue = list.slice();
    let failed = null;
    const worker = async () => {
      while (queue.length && !failed) {
        const { title, todoDate = null, courseId = null } = queue.shift();
        try {
          out.push(await C.post('/api/v1/planner_notes', { title, todo_date: todoDate, course_id: courseId || undefined }));
        } catch (e) { failed = failed || e; return; }
        onEach?.(out.length, list.length);
      }
    };
    await Promise.all(Array.from({ length: Math.min(3, list.length) }, worker));
    await invalidatePlanner();
    if (failed) throw failed;
    return out;
  }
  async function deleteNotes(ids) {
    const queue = ids.slice();
    let failed = null;
    const worker = async () => {
      while (queue.length && !failed) {
        const id = queue.shift();
        try { await C.del(`/api/v1/planner_notes/${encodeURIComponent(id)}`); } catch (e) { failed = failed || e; return; }
      }
    };
    await Promise.all(Array.from({ length: Math.min(3, ids.length) }, worker));
    await invalidatePlanner();
    if (failed) throw failed;
  }
  /** How a task of your own can repeat (the composer's Repeat menu), and the days a repeat lands on. */
  const REPEATS = [
    { key: 'day', label: 'Every day', short: 'daily' },
    { key: 'week', label: 'Every week', short: 'weekly' },
    { key: '2weeks', label: 'Every 2 weeks', short: 'every 2 weeks' },
    { key: 'month', label: 'Every month', short: 'monthly' },
  ];
  const MAX_REPEATS = 60; // (a daily task over eight weeks; more than that is not a to-do list)
  /** The days from `start` to `until` (both inclusive, whole days) a repeat of `key` lands on, at
   *  most MAX_REPEATS of them. A monthly task keeps its day of the month, held to the last day of
   *  a shorter month (the 31st repeats on Feb 28, not Mar 3). */
  function repeatDates(start, until, key) {
    const s = U.startOfDay(U.parse(start) || now());
    const e = U.startOfDay(U.parse(until) || s);
    const out = [];
    for (let n = 0; out.length < MAX_REPEATS; n += 1) {
      let d;
      if (key === 'month') {
        d = new Date(s.getFullYear(), s.getMonth() + n, 1);
        d.setDate(Math.min(s.getDate(), new Date(d.getFullYear(), d.getMonth() + 1, 0).getDate()));
      } else d = U.addDays(s, n * (key === 'day' ? 1 : key === 'week' ? 7 : 14));
      if (d > e) break;
      out.push(d);
    }
    return out;
  }

  async function planner({ force = false, refresh = false, days = 21, maxAge = 0 } = {}) {
    const [items, cs] = await Promise.all([rawPlanner(days, { force, refresh, maxAge }), courses({ maxAge }).catch(() => [])]);
    const map = new Map(cs.map((c) => [c.id, c]));
    return (items || []).map((it) => sent(classify(it, map))).filter((it) => it.date);
  }

  /** The student's own planner items — tasks added here or in Canvas's planner, and personal
   *  events — over a long span (three months back, a year on): a task of your own is not bound to
   *  the seven-day window, so one dated last week or next month is still read. Two reads: the
   *  planner under the user's own context code (a handful of items: tasks without a course,
   *  personal events), and the planner notes list, which also holds the tasks given a course —
   *  those live under the course's context, which the first read never sees. A note the first read
   *  did not carry is shaped like a planner item, its override (done, dismissed) looked up in the
   *  student's own list of overrides. */
  async function rawUserPlanner({ force = false, refresh = false, maxAge = 0 } = {}) {
    const u = await me(); // (for the user's id alone, which never changes: not read again for maxAge)
    return C.cached('planner:mine', 3 * MIN, async () => {
      const params = { start_date: isoDays(-90), end_date: isoDays(365), per_page: 100 };
      const [items, notes] = await Promise.all([
        C.get('/api/v1/planner/items', { params: { ...params, 'context_codes[]': [`user_${u.id}`] }, all: true, maxPages: 3 }),
        C.get('/api/v1/planner_notes', { params, all: true, maxPages: 3 }).catch(() => []),
      ]);
      const out = Array.isArray(items) ? items.slice() : [];
      const seen = new Set(out.filter((it) => it.plannable_type === 'planner_note').map((it) => String(it.plannable_id)));
      const extra = (Array.isArray(notes) ? notes : []).filter((n) => n && n.id !== undefined && n.id !== null && n.todo_date && n.workflow_state !== 'deleted' && !seen.has(String(n.id)));
      if (extra.length) {
        const ovs = await plannerOverrides({ force, maxAge }).catch(() => []);
        const ovByNote = new Map((Array.isArray(ovs) ? ovs : []).filter((o) => o && o.plannable_type === 'planner_note').map((o) => [String(o.plannable_id), o]));
        for (const n of extra) {
          out.push({
            context_type: n.course_id ? 'Course' : null, course_id: n.course_id ? String(n.course_id) : null, context_name: null,
            plannable_id: n.id, plannable_type: 'planner_note', plannable_date: n.todo_date,
            plannable: { id: n.id, title: n.title, todo_date: n.todo_date, details: n.details || '' },
            planner_override: ovByNote.get(String(n.id)) || null, submissions: false, html_url: null,
          });
        }
      }
      return out;
    }, { force, refresh, maxAge });
  }
  /** Everything on the To Do list, including items already completed, submitted or dismissed
   *  (the screen decides what to show): course work from today through the next 7 days, and every
   *  task of the student's own whatever its date — a task is theirs until they tick it off or
   *  delete it, so one from yesterday or one for next month stays on the list. */
  async function todoWindow(opts = {}) {
    const [items, mineRaw, cs] = await Promise.all([planner(opts), rawUserPlanner(opts).catch(() => []), courses({ maxAge: opts.maxAge || 0 }).catch(() => [])]);
    const map = new Map(cs.map((c) => [c.id, c])); // (a task given a course wears that course: its name, its colour)
    const t = now();
    const start = U.startOfDay(t);
    const end = U.addDays(start, 8);
    const inWindow = (it) => it.date >= start && it.date < end;
    // past due with nothing handed in stays on the list until it is done or dismissed, as Canvas's
    // own To Do keeps it (the planner is read from a week back for it)
    const overdueOpen = (it) => it.isDue && it.date < start && !it.submitted && !it.complete && !it.dismissed && !it.excused;
    const seen = new Set(items.map((it) => it.id));
    const mine = (mineRaw || []).map((it) => sent(classify(it, map))).filter((it) => it.date && it.custom && !seen.has(it.id));
    return [...items.filter((it) => it.type !== 'announcement' && (it.custom || inWindow(it) || overdueOpen(it))), ...mine].sort((a, b) => a.date - b.date);
  }
  /** Items still open on the To Do list: not done, not dismissed, not handed in, not excused. */
  async function todo(opts = {}) {
    return (await todoWindow(opts)).filter((it) => !it.complete && !it.dismissed && !it.submitted && !it.excused);
  }

  // (2.99.114) a change on its way to Canvas, item id → the override's fields: a list read meanwhile (a screen
  // drawn again while a tick is still being sent) wears it, rather than the cached list from before the tick
  const sending = new Map();
  function sent(it) {
    const p = sending.get(it.id);
    if (!p) return it;
    return { ...it, ...('marked_complete' in p && { complete: !!p.marked_complete }), ...('dismissed' in p && { dismissed: !!p.dismissed }) };
  }
  async function override(item, patch) {
    const ov = item.raw.planner_override;
    const mark = { ...sending.get(item.id), ...patch };
    sending.set(item.id, mark);
    let result;
    try {
      if (ov?.id) result = await C.put(`/api/v1/planner/overrides/${ov.id}`, patch);
      else {
        try {
          result = await C.post('/api/v1/planner/overrides', { plannable_type: item.type, plannable_id: item.raw.plannable_id, ...patch });
        } catch (e) {
          // Canvas keeps one override per item and refuses a second (one written before — undone, or from
          // another device — the item did not carry): it is looked up and changed instead
          const list = await plannerOverrides({ force: true }).catch(() => []);
          const had = (Array.isArray(list) ? list : []).find((o) => o && String(o.plannable_type) === String(item.type) && String(o.plannable_id) === String(item.raw.plannable_id));
          if (!had?.id) throw e;
          result = await C.put(`/api/v1/planner/overrides/${had.id}`, patch);
        }
      }
      item.raw.planner_override = result && result.id ? result : { ...(ov || {}), ...patch };
      item.complete = !!item.raw.planner_override.marked_complete;
      item.dismissed = !!item.raw.planner_override.dismissed;
      await invalidatePlanner();
    } finally {
      if (sending.get(item.id) === mark) sending.delete(item.id); // (a later change to the same item, still on its way, stays)
    }
    return result;
  }
  const setComplete = (item, complete) => override(item, { marked_complete: complete });
  const dismiss = (item) => override(item, { dismissed: true });
  const restore = (item) => override(item, { dismissed: false, marked_complete: false });
  async function invalidatePlanner() {
    await C.invalidatePrefix('planner:'); // (the windows, the student's own tasks, the overrides, and the calendar's ranges)
  }
  /** Every planner override of the student's (marked complete, dismissed), whatever the item's date:
   *  what the Overdue card reads for late work, which comes from the course's assignments rather
   *  than the planner window and so carries no override of its own. */
  async function plannerOverrides({ force = false, maxAge = 0 } = {}) {
    return C.cached('planner:overrides', 3 * MIN, () => C.get('/api/v1/planner/overrides', { params: { per_page: 100 }, all: true, maxPages: 5 }), { force, maxAge });
  }

  // ---- activity + counts ------------------------------------------------------------------
  function activity({ force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached('activity', 3 * MIN, () => C.get('/api/v1/users/self/activity_stream', { params: { per_page: 40, only_active_courses: true } }), { force, refresh, maxAge });
  }
  function activitySummary({ force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached('activity:summary', 3 * MIN, () => C.get('/api/v1/users/self/activity_stream/summary', { params: { only_active_courses: true } }), { force, refresh, maxAge });
  }
  /** Announcements across the current courses (the Announcements API), newest
   *  first, each with its read state. Canvas refuses the whole request when one
   *  course is off-limits, so a refused chunk is retried one course at a time. */
  /** Canvas's own recently-visited list (what the History tray shows). */
  function history({ force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached('history', 2 * MIN, () => C.get('/api/v1/users/self/history', { params: { per_page: 40 } }), { force, refresh, maxAge });
  }
  /** The account's help links (the Help tray reads the same list). */
  function helpLinks({ force = false, refresh = false } = {}) {
    return C.cached('helplinks', 60 * MIN, () => C.get('/help_links'), { force, refresh });
  }
  function announcementsFeed({ force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached('annfeed', 3 * MIN, async () => {
      const cs = (await courses({ maxAge })).filter((c) => c.state === 'current');
      if (!cs.length) return [];
      const params = { start_date: isoDay(U.addDays(now(), -60)), end_date: isoDay(U.addDays(now(), 2)), active_only: true, per_page: 50 };
      const fetchCodes = (codes) => C.get('/api/v1/announcements', { params: { ...params, 'context_codes[]': codes }, all: true, maxPages: 3 });
      const out = [];
      // every ten-course chunk at once, and on a refusal every course of that chunk at once — the
      // same shape as the calendar: one round trip rather than one per chunk or per course
      const chunks = [];
      for (let i = 0; i < cs.length; i += 10) chunks.push(cs.slice(i, i + 10).map((c) => `course_${c.id}`));
      await Promise.all(chunks.map(async (codes) => {
        try {
          out.push(...((await fetchCodes(codes)) || []));
        } catch (err) {
          if (!REFUSED.has(err.status)) throw err;
          await Promise.all(codes.map(async (code) => {
            try {
              out.push(...((await fetchCodes([code])) || []));
            } catch (err2) {
              if (!REFUSED.has(err2.status)) throw err2;
            }
          }));
        }
      }));
      return out.sort((a, b) => (U.parse(b.posted_at) || 0) - (U.parse(a.posted_at) || 0));
    }, { force, refresh, maxAge });
  }
  // ---- notifications: what needs attention, from what Canvas already reports ----------------
  const NOTIF_STATE = 'notifState'; // { read: { id: true }, gone: { id: true } }, local: Canvas cannot mark these
  const stripHtml = (html) => String(html || '').replace(/<[^>]+>/g, ' ').replace(/&nbsp;/g, ' ').replace(/\s+/g, ' ').trim();
  const localDay = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
  const pastText = (date, t) => {
    const hrs = Math.max(1, Math.round((t - date) / 3600e3));
    return hrs < 24 ? `${U.plural(hrs, 'hour')} past` : `${U.plural(Math.round(hrs / 24), 'day')} past`;
  };
  async function notifState() {
    const st = (await pref(NOTIF_STATE)) || {};
    return { read: st.read && typeof st.read === 'object' ? st.read : {}, gone: st.gone && typeof st.gone === 'object' ? st.gone : {} };
  }
  /** Saves the read and dismissed marks — only for alerts still in the feed when `liveIds` is
   *  given, so the maps do not grow for the life of the account. */
  async function setNotifState(next, liveIds = null) {
    const keep = (m) => (liveIds ? Object.fromEntries(Object.entries(m || {}).filter(([id]) => liveIds.has(id))) : (m || {}));
    await setPref(NOTIF_STATE, { read: keep(next.read), gone: keep(next.gone) });
  }
  /** Overdue and Due soon from the planner (due items with nothing submitted: the last 14 days, the
   *  next 48 hours); Graded and Feedback from Submission items in the activity stream (a score, a
   *  comment); Messages and Discussions from its unread Conversation and DiscussionTopic items (a
   *  new message, new replies); Announcements from the unread ones; System from Canvas's
   *  notification messages and the local grade snapshot. Each carries the URL Canvas gave it. */
  async function notifications({ force = false, refresh = false, maxAge = 0 } = {}) {
    const t = now();
    const [items, stream, anns, cs, snaps] = await Promise.all([
      planner({ force, refresh, maxAge }).catch(() => []),
      activity({ force, refresh, maxAge }).catch(() => []),
      announcementsFeed({ force, refresh, maxAge }).catch(() => []),
      courses({ maxAge }).catch(() => []),
      pref('gpaSnapshots').catch(() => null),
    ]);
    const byId = new Map(cs.map((c) => [c.id, c]));
    const courseOf = (id) => (id === null || id === undefined ? null : byId.get(String(id))) || null;
    const label = (c) => c?.shortName || c?.name || ''; // (the course list carries no nickname field: its name is the label)
    const H = 3600e3;
    const out = [];
    for (const it of items || []) {
      if (!it.isDue || it.submitted || it.complete || it.dismissed || it.excused || !it.date) continue;
      const ms = it.date - t;
      const pts = it.points !== null && it.points !== undefined ? ` · ${it.points} pts` : '';
      // (2.99.33) `parts`: the facts one by one, for the apps' shorter line (native-app.js notifications)
      const base = { title: it.title, courseId: it.courseId, course: label(it.course) || it.courseName || '', color: it.course?.color || null, when: it.date, whenText: `Due ${U.fmtAt(it.date)}`, url: it.url, action: it.type === 'quiz' ? 'Start quiz' : 'Submit now', parts: { kind: it.kind, points: it.points ?? null, missing: !!it.missing, quiz: it.type === 'quiz' } };
      if (ms < 0 && ms > -14 * 24 * H) out.push({ ...base, id: `planner:${it.id}`, cat: 'overdue', note: `${it.missing ? 'Marked missing' : 'Nothing submitted'} · ${pastText(it.date, t)}${pts}` });
      else if (ms >= 0 && ms < 48 * H) out.push({ ...base, id: `planner:${it.id}`, cat: 'soon', note: `${it.kind}${pts} · ${it.type === 'quiz' ? 'not started' : 'no submission'}` });
    }
    for (const a of stream || []) {
      const when = U.parse(a.updated_at || a.created_at);
      const c = courseOf(a.course_id);
      const base = { courseId: c?.id || (a.course_id ? String(a.course_id) : null), course: label(c) || a.context_name || '', color: c?.color || null, when, url: a.html_url || (a.course_id ? `/courses/${a.course_id}` : '/') };
      if (a.type === 'Submission') {
        // a score the teacher has not posted yet is not a grade to announce (posted_at null; absent means posted)
        const posted = a.posted_at === undefined || a.posted_at !== null;
        const scored = posted && ((a.score !== undefined && a.score !== null) || (a.grade !== undefined && a.grade !== null && a.grade !== ''));
        const comments = Array.isArray(a.submission_comments) ? a.submission_comments.filter((x) => x && x.comment) : [];
        const name = a.assignment?.name || String(a.title || 'Submission').replace(/\s+graded\b.*$/i, '');
        const possible = a.assignment?.points_possible;
        if (scored) out.push({ ...base, id: `stream:${a.id}`, cat: 'graded', title: `${name} graded`, note: `${a.score ?? a.grade}${possible !== undefined && possible !== null ? ` / ${possible}` : ''}${a.grade && a.score !== undefined && a.score !== null && String(a.grade) !== String(a.score) ? ` · ${a.grade}` : ''}`, action: 'See grades', parts: { score: a.score ?? null, possible: possible ?? null, grade: a.grade ?? null } });
        if (comments.length) {
          const last = comments[comments.length - 1];
          out.push({ ...base, id: `stream:${a.id}:comment`, cat: 'feedback', when: U.parse(last.created_at) || when, title: `${last.author_name || 'Your instructor'} left a comment on ${name}`, note: `“${stripHtml(last.comment).slice(0, 140)}”`, action: 'Read comment' });
        }
      } else if (a.type === 'Message') {
        // Canvas's own notification: its category is always said (Due Date, Grading, Course Content…), then its words
        out.push({ ...base, id: `stream:${a.id}`, cat: 'system', title: a.title || a.notification_category || 'Notification', note: [a.notification_category, stripHtml(a.message).slice(0, 140)].filter(Boolean).join(' · '), action: 'Open' });
      } else if (a.type === 'Conversation' && a.read_state === false) {
        // a message in the Inbox not read yet: the subject, and how it starts
        const preview = stripHtml(a.message).slice(0, 140);
        out.push({ ...base, id: `stream:${a.id}`, cat: 'message', title: a.title || 'New message', note: preview ? `“${preview}”` : `${U.plural(a.participant_count || 2, 'person')} in the conversation`, action: 'Read', url: a.conversation_id ? `/conversations?id=${a.conversation_id}` : (a.html_url || '/conversations') });
      } else if (a.type === 'DiscussionTopic' && a.read_state === false) {
        // a discussion with something new in it: how many replies it has grown to
        const n = a.total_root_discussion_entries;
        out.push({ ...base, id: `stream:${a.id}`, cat: 'discuss', title: a.title || 'Discussion', note: [n !== undefined && n !== null ? U.plural(n, 'reply', 'replies') : '', stripHtml(a.message).slice(0, 100)].filter(Boolean).join(' · '), action: 'Open' });
      }
    }
    for (const an of anns || []) {
      if (an.read_state && an.read_state !== 'unread') continue;
      const cid = String(an.context_code || '').replace(/^course_/, '') || (an.course_id ? String(an.course_id) : '');
      const c = courseOf(cid);
      out.push({ id: `ann:${an.id}`, cat: 'announce', title: an.title || 'Announcement', courseId: c?.id || cid || null, course: label(c) || an.context_name || '', color: c?.color || null, when: U.parse(an.posted_at || an.created_at), note: an.author?.display_name ? `From ${an.author.display_name}` : 'Announcement', action: 'Read', url: an.html_url || (cid ? `/courses/${cid}/announcements/${an.id}` : '/') });
    }
    if (Array.isArray(snaps) && snaps.length) {
      const last = snaps[snaps.length - 1];
      if (last?.date === localDay(t)) out.push({ id: `local:snapshot:${last.date}`, cat: 'system', title: 'Grade snapshot recorded', courseId: null, course: 'Simpl Courses', color: '#8e8e93', when: U.startOfDay(t), whenText: 'Today', note: `${U.plural(snaps.length, 'day')} of history stored locally`, action: 'See trend', url: '/grades' });
    }
    // by kind, then within a kind: due soon soonest first, everything else newest first (a comparator
    // that returned 0 across kinds was no order at all, and the engine was free to shuffle a kind's items)
    const RANK = { overdue: 0, soon: 1, graded: 2, feedback: 3, message: 4, discuss: 5, announce: 6, system: 7 };
    const dir = (n) => (n.cat === 'soon' ? 1 : -1);
    return out.sort((a, b) => ((RANK[a.cat] ?? 9) - (RANK[b.cat] ?? 9)) || dir(a) * ((a.when?.getTime() || 0) - (b.when?.getTime() || 0)));
  }
  /** The badge on the sidebar: alerts neither read nor dismissed. */
  async function notifUnread(opts = {}) {
    const [feed, st] = await Promise.all([notifications(opts), notifState()]);
    return feed.filter((n) => !st.gone[n.id] && !st.read[n.id]).length;
  }

  /** Stream items opened from here. Canvas has no API to mark a stream item
   *  read, so the blue dots are also cleared locally once an item is opened. */
  async function streamSeen() {
    return new Set(((await pref('seenStream')) || []).map(String));
  }
  async function markStreamSeen(id) {
    const list = ((await pref('seenStream')) || []).map(String).filter((x) => x !== String(id));
    list.push(String(id));
    await setPref('seenStream', list.slice(-400));
  }
  /** A course colour, saved to the user's Canvas colours (the same ones Canvas uses). */
  async function setColor(courseId, hex) {
    await C.put(`/api/v1/users/self/colors/course_${courseId}`, { hexcode: hex });
    await C.invalidate('colors');
  }
  function unreadCount({ force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached('unread', 2 * MIN, async () => {
      try {
        const r = await C.get('/api/v1/conversations/unread_count');
        return Number(r?.unread_count) || 0;
      } catch {
        return 0;
      }
    }, { force, refresh, maxAge });
  }

  // ---- groups ---------------------------------------------------------------------------------
  function groups({ force = false, refresh = false, maxAge = 0 } = {}) {
    // the biggest pages Canvas gives: a student's groups run back through every course they took, and each page is a round trip of its own
    return C.cached('groups', 15 * MIN, () => C.get('/api/v1/users/self/groups', { params: { per_page: 100, include: ['group_category'] }, all: true, maxPages: 3 }), { force, refresh, maxAge });
  }

  // ---- calendar -------------------------------------------------------------------------------
  /** Calendars Canvas has already refused on this page (a concluded course, a restricted section).
   *  Asking for them again only costs a round trip and gets the same answer. */
  const knownRefused = new Set();
  async function calendarContexts({ maxAge = 0 } = {}) {
    const [u, cs, gs] = await Promise.all([me(), courses({ maxAge }), groups({ maxAge }).catch(() => [])]);
    const list = [{ code: `user_${u.id}`, name: u.name, color: '#0a84ff', kind: 'user' }];
    for (const c of cs) if (c.state !== 'past') list.push({ code: `course_${c.id}`, name: c.name, color: c.color, kind: 'course', courseId: c.id, favorite: !!c.favorite });
    for (const g of gs || []) list.push({ code: `group_${g.id}`, name: g.name, color: '#6b5f7a', kind: 'group' });
    return list;
  }
  /** The calendars that are the user's own: the favourite courses — the one course list every
   *  screen follows — or, until one is starred, every current course. Everything else (the
   *  personal calendar, courses not starred, groups) is an "other" calendar. */
  function ownContexts(all) {
    const courses = all.filter((c) => c.kind === 'course');
    const favs = courses.filter((c) => c.favorite);
    return favs.length ? favs : courses;
  }
  /** Which calendars to show: our own saved choice, else the user's own calendars (at most
   *  Canvas's ten). A stale saved list falls back too, so the calendar is never blank for lack
   *  of a pick. The other calendars are off until turned on. */
  async function selectedContexts(all) {
    const codes = new Set(all.map((c) => c.code));
    const stored = await pref('calendarContexts');
    if (Array.isArray(stored) && stored.length) {
      const kept = stored.filter((c) => codes.has(c));
      if (kept.length) return kept;
    }
    return ownContexts(all).slice(0, 10).map((c) => c.code);
  }
  async function setSelectedContexts(codes) {
    await setPref('calendarContexts', codes);
  }
  /** Events for a date range and a set of context codes. Canvas takes at most
   *  ten codes per request and refuses the whole request when one of them is
   *  off-limits (a concluded or restricted course), so a chunk that fails is
   *  retried one context at a time and the refused codes are reported back
   *  rather than blanking the calendar. Returns { events, refused }. */
  function calendarEvents(start, end, codes, { force = false, refresh = false, maxAge = 0 } = {}) {
    const s = isoDay(start);
    const e = isoDay(U.addDays(U.startOfDay(end), 1));
    const key = `cal:${s.slice(0, 10)}:${e.slice(0, 10)}:${codes.join(',')}`;
    return C.cached(key, 5 * MIN, async () => {
      if (force || refresh) knownRefused.clear(); // asked afresh: give every calendar another go
      const events = [];
      // a calendar already known to be off-limits is not asked again: the first month pays for
      // finding out, the rest of the session does not
      const refused = codes.filter((c) => knownRefused.has(c));
      const live = codes.filter((c) => !knownRefused.has(c));
      const seen = new Set();
      const add = (list) => {
        for (const ev of list || []) {
          const k = String(ev.id);
          if (seen.has(k)) continue;
          seen.add(k);
          events.push(ev);
        }
      };
      const fetchCodes = async (chunk) => {
        const params = { start_date: s, end_date: e, 'context_codes[]': chunk, per_page: 100 };
        const [ev, as] = await Promise.all([
          C.get('/api/v1/calendar_events', { params: { ...params, type: 'event' }, all: true, maxPages: 5 }),
          C.get('/api/v1/calendar_events', { params: { ...params, type: 'assignment' }, all: true, maxPages: 5 }),
        ]);
        return [...(ev || []), ...(as || [])];
      };
      const chunks = [];
      for (let i = 0; i < live.length; i += 10) chunks.push(live.slice(i, i + 10));
      await Promise.all(chunks.map(async (chunk) => {
        try {
          add(await fetchCodes(chunk));
        } catch (err) {
          if (!REFUSED.has(err.status)) throw err;
          if (chunk.length === 1) {
            refused.push(chunk[0]);
            knownRefused.add(chunk[0]);
            return;
          }
          // One calendar in the chunk is off-limits and Canvas refuses the lot, so each is asked
          // for on its own — all at once, not one after another: this is the difference between
          // one round trip and ten of them on a slow connection.
          await Promise.all(chunk.map(async (code) => {
            try {
              add(await fetchCodes([code]));
            } catch (err2) {
              if (!REFUSED.has(err2.status)) throw err2;
              refused.push(code);
              knownRefused.add(code);
            }
          }));
        }
      }));
      return { events, refused };
    }, { force, refresh, maxAge });
  }
  /** Planner items for any range: the calendar's stand-in when Canvas will
   *  not answer calendar_events at all (the dashboard reads the same API). */
  function plannerRange(start, end, { force = false, refresh = false } = {}) {
    const s = isoDay(start);
    const e = isoDay(U.addDays(U.startOfDay(end), 1));
    return C.cached(`planner:range:${s.slice(0, 10)}:${e.slice(0, 10)}`, 5 * MIN, async () => {
      const [items, cs] = await Promise.all([
        C.get('/api/v1/planner/items', { params: { start_date: s, end_date: e, per_page: 100 }, all: true, maxPages: 8 }),
        courses().catch(() => []),
      ]);
      const map = new Map(cs.map((c) => [c.id, c]));
      return (items || []).map((it) => classify(it, map)).filter((it) => it.date);
    }, { force, refresh }).then((list) => list.map(sent));
  }

  // ---- appointments (Canvas's Scheduler) ------------------------------------------------------
  /** The appointment groups the student can sign up for — office hours, conferences, any set of
   *  times a teacher opened — each with its times, how many places each has left, and the times
   *  this student already holds (child_events and reserved_times). Kept only briefly: a place can
   *  be taken by someone else at any moment, so the sheet asks again each time it opens. */
  function appointmentGroups({ force = false, refresh = false } = {}) {
    return C.cached('appointments', 2 * MIN, () =>
      C.get('/api/v1/appointment_groups', { params: { scope: 'reservable', include: ['appointments', 'child_events', 'participant_count', 'reserved_times'], include_past_appointments: false, per_page: 50 }, all: true, maxPages: 3 }), { force, refresh });
  }
  /** Reserve a time (a calendar event of an appointment group). Canvas answers with the
   *  reservation: an event of the student's own, on the course's calendar. */
  async function reserveAppointment(slotId, { comments = '' } = {}) {
    const r = await C.post(`/api/v1/calendar_events/${slotId}/reservations`, comments ? { comments } : {});
    await invalidateAppointments();
    return r;
  }
  /** Give a time back: the reservation is the student's own event, deleted. */
  async function cancelReservation(reservationId, { reason = '' } = {}) {
    const r = await C.del(`/api/v1/calendar_events/${reservationId}`, reason ? { params: { cancel_reason: reason } } : undefined);
    await invalidateAppointments();
    return r;
  }
  /** After a reservation either way: the groups and every month read so far (the reservation is
   *  an event on the calendar) are asked for afresh. */
  async function invalidateAppointments() {
    await Promise.all([C.invalidate('appointments'), C.invalidatePrefix('cal:')]);
  }

  // ---- inbox ----------------------------------------------------------------------------------
  function conversations({ scope = 'inbox', filter = null, force = false, refresh = false } = {}) {
    const params = { per_page: 50 };
    if (scope && scope !== 'inbox') params.scope = scope;
    if (filter) params['filter[]'] = filter;
    return C.cached(`conv:${scope}:${filter || ''}`, 2 * MIN, async () => {
      const r = await C.get('/api/v1/conversations', { params });
      return Array.isArray(r) ? r : (r?.conversations || []);
    }, { force, refresh });
  }
  /** One conversation. `keepUnread`: read without Canvas marking it read (it does for a plain read) — an app's live
   *  check, which marks it read itself only while the student is there (native-app.js conversation). */
  function conversation(id, { force = true, refresh = false, keepUnread = false } = {}) {
    return C.cached(`conv:${id}`, MIN, () => C.get(`/api/v1/conversations/${id}`, keepUnread ? { params: { auto_mark_as_read: false } } : undefined), { force, refresh });
  }
  async function invalidateInbox() {
    await C.invalidatePrefix('conv:');
    await C.invalidate('unread');
  }
  async function markRead(id) {
    await C.put(`/api/v1/conversations/${id}`, { conversation: { workflow_state: 'read' } });
    await invalidateInbox();
  }
  async function setStarred(id, starred) {
    await C.put(`/api/v1/conversations/${id}`, { conversation: { starred } });
    await invalidateInbox();
  }
  async function replyTo(id, body, attachmentIds = []) {
    const r = await C.post(`/api/v1/conversations/${id}/add_message`, { body, ...(attachmentIds?.length ? { attachment_ids: attachmentIds.map(String) } : {}) });
    await invalidateInbox();
    return r;
  }
  async function compose({ recipients, subject, body, contextCode, attachmentIds = [] }) {
    const payload = { recipients, subject, body, group_conversation: recipients.length > 1 };
    if (contextCode) payload.context_code = contextCode;
    if (attachmentIds?.length) payload.attachment_ids = attachmentIds.map(String);
    const r = await C.post('/api/v1/conversations', payload);
    await invalidateInbox();
    return r;
  }
  function searchRecipients(q, context) {
    const params = { search: q, per_page: 20 };
    if (context) params.context = context;
    return C.get('/api/v1/search/recipients', { params });
  }

  // ---- course -------------------------------------------------------------------------------------
  async function course(id, { force = false, refresh = false, maxAge = 0 } = {}) {
    const list = await courses({ force, refresh, maxAge });
    const found = list.find((c) => c.id === String(id));
    if (found) return found;
    const c = await C.cached(`course:${id}`, 10 * MIN, () => C.get(`/api/v1/courses/${id}`, { params: { include: ['term', 'teachers', 'total_scores', 'sections', 'course_image'] } }), { force, refresh, maxAge });
    const cols = await colors();
    const color = BCV.quietColors ? U.quiet(cols[`course_${id}`] || U.FALLBACK_COLORS[0]) : cols[`course_${id}`] || U.FALLBACK_COLORS[0];
    const enr = (c.enrollments || [])[0] || {};
    return {
      id: String(c.id), raw: c, name: c.name, originalName: c.original_name || c.name, nickname: c.original_name ? c.name : null, code: c.course_code, term: c.term?.name || '', favorite: !!c.is_favorite,
      state: courseState(c), role: roleLabel(enr.type), score: enr.computed_current_score ?? null, grade: enr.computed_current_grade ?? null, teachers: (c.teachers || []).map((t) => t.display_name),
      sections: (c.sections || []).map((s) => s.name), image: c.image_download_url || null, defaultView: c.default_view || 'wiki', weighted: !!c.apply_assignment_group_weights, gradingStandardId: c.grading_standard_id !== null && c.grading_standard_id !== undefined ? String(c.grading_standard_id) : null,
      color, palette: U.palette(color, BCV.early?.isDark?.() ?? false), url: `/courses/${id}`,
    };
  }
  // `kind` is 'courses' or 'groups': the same endpoints exist under both.
  function tabs(id, { force = false, refresh = false, kind = 'courses', maxAge = 0 } = {}) {
    return C.cached(`tabs:${kind}:${id}`, 10 * MIN, () => C.get(`/api/v1/${kind}/${id}/tabs`), { force, refresh, maxAge });
  }
  function frontPage(id, { force = false, refresh = false, kind = 'courses', maxAge = 0 } = {}) {
    return C.cached(`front:${kind}:${id}`, 10 * MIN, () => C.get(`/api/v1/${kind}/${id}/front_page`).catch(() => null), { force, refresh, maxAge });
  }
  /** One group, shaped like a course so the course tab builders can draw it.
   *
   *  The group's own call is the only one waited on. Its course is worth showing — the colour, the
   *  term and a link back — but /api/v1/courses is the slowest call the app makes, and a group that
   *  waited for it would sit blank for as long as the course list takes. So the course is folded in
   *  if the list is already here, and otherwise arrives on `withCourse`, which the screen can take
   *  up after it has drawn. */
  async function group(id, { force = false, refresh = false, maxAge = 0 } = {}) {
    // (the members count comes with the group; the members themselves are the People tab's, not carried on every open)
    const g = await C.cached(`group:${id}`, 10 * MIN, () => C.get(`/api/v1/groups/${id}`, { params: { include: ['group_category'] } }), { force, refresh, maxAge });
    const shape = (course) => ({
      id: String(g.id), raw: g, name: g.name, originalName: g.name, nickname: null, code: g.name, term: course?.term || (g.context_type === 'Account' ? 'Account group' : ''), favorite: false,
      state: course?.state || 'current', role: 'Member', score: null, grade: null, teachers: [], sections: [], image: g.avatar_url || null, defaultView: 'feed', weighted: false,
      color: course?.color || '#5856d6', palette: U.palette(course?.color || '#5856d6', BCV.early?.isDark?.() ?? false),
      url: `/groups/${id}`, kind: 'groups', course, membersCount: g.members_count ?? null, description: g.description || '',
    });
    const find = (cs) => (g.course_id ? (cs || []).find((c) => c.id === String(g.course_id)) || null : null);
    // both of the calls courses() is built from, or it would still wait on the one that is missing
    const here = C.ready('courses:all') && C.ready('colors') ? await courses().catch(() => []) : null;
    const out = shape(find(here));
    // a group with no course of its own is already whole; so is one drawn from a list we had
    out.withCourse = here || !g.course_id ? Promise.resolve(null) : courses().catch(() => []).then((cs) => find(cs));
    return out;
  }
  function syllabus(id, { force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached(`syllabus:${id}`, 10 * MIN, () => C.get(`/api/v1/courses/${id}`, { params: { include: ['syllabus_body'] } }).then((c) => c?.syllabus_body || ''), { force, refresh, maxAge });
  }
  function courseTodo(id, { force = false, refresh = false } = {}) {
    return C.cached(`ctodo:${id}`, 3 * MIN, () => C.get(`/api/v1/courses/${id}/todo`, { params: { per_page: 20 } }).catch(() => []), { force, refresh });
  }
  async function ignoreTodo(item, courseId) {
    const url = item.ignore || item.ignore_permanently;
    if (!url) return;
    const path = url.replace(/^https?:\/\/[^/]+/, '');
    await C.del(path);
    await C.invalidate(`ctodo:${courseId}`);
  }
  function courseStream(id, { force = false, refresh = false, kind = 'courses' } = {}) {
    return C.cached(`cstream:${kind}:${id}`, 3 * MIN, () => C.get(`/api/v1/${kind}/${id}/activity_stream`, { params: { per_page: 40 } }), { force, refresh });
  }
  function assignments(id, { force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached(`assignments:${id}`, 3 * MIN, async () => {
      const list = await C.get(`/api/v1/courses/${id}/assignments`, { params: { per_page: 100, include: ['submission', 'all_dates'], order_by: 'due_at' }, all: true, maxPages: 4 });
      keep(id, { list: Array.isArray(list) ? list.map(liteAssignment) : null });
      return list;
    }, { force, refresh, maxAge });
  }
  function assignment(id, aid, { force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached(`assignment:${id}:${aid}`, 5 * MIN, () =>
      C.get(`/api/v1/courses/${id}/assignments/${aid}`, { params: { include: ['submission', 'score_statistics', 'can_submit'] } }), { force, refresh, maxAge });
  }
  function submission(id, aid, { force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached(`submission:${id}:${aid}`, 5 * MIN, () =>
      // submission_history carries per-question points for quiz attempts (the feedback screen reads it); (2.99.139)
      // submission_html_comments: a comment written in SpeedGrader's rich editor as its HTML, links and all (richComments)
      C.get(`/api/v1/courses/${id}/assignments/${aid}/submissions/self`, { params: { include: ['submission_comments', 'rubric_assessment', 'submission_history', 'submission_html_comments'] } }).then(richComments).catch(() => null), { force, refresh, maxAge });
  }
  // (2.99.139) A teacher's comment written in SpeedGrader's rich editor is HTML. Without include[]=submission_html_comments
  // Canvas sends it stripped to its words — a link's words with nowhere to go (Nokogiri's text, lib/api/v1/submission_comment.rb);
  // with it, the HTML itself. Each such comment keeps its HTML as `comment_html` (drawn, links and all, by U.commentBody) and
  // its words, line breaks kept, as `comment`, as every other reader of a comment has always had it (a row's line, a
  // notification, the apps' engine). A plain comment — the most of them — is left as it came.
  const RICH_TAG = /<(p|br|a|div|span|strong|em|b|i|u|s|ul|ol|li|h[1-6]|blockquote|img|pre|code|sub|sup|table)\b[^>]*>/i;
  function commentWords(html) {
    try {
      const root = new DOMParser().parseFromString(`<div>${html}</div>`, 'text/html').body.firstElementChild;
      root.querySelectorAll('script,style,noscript,template').forEach((n) => n.remove());
      root.querySelectorAll('br').forEach((n) => n.replaceWith('\n'));
      root.querySelectorAll('p,div,li,h1,h2,h3,h4,h5,h6,blockquote,pre,tr').forEach((n) => n.append('\n'));
      return root.textContent.replace(/\u00a0/g, ' ').replace(/[ \t]+\n/g, '\n').replace(/\n{3,}/g, '\n\n').trim();
    } catch { return String(html).replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim(); }
  }
  function richComments(sub) {
    for (const cm of sub?.submission_comments || []) {
      if (!cm || cm.comment_html) continue;
      const raw = typeof cm.comment === 'string' ? cm.comment : '';
      const html = cm.html_comment || (RICH_TAG.test(raw) ? raw : ''); // (html_comment: Brightspace's feedback, lib/d2l-api.js)
      if (!html) continue;
      cm.comment_html = html;
      cm.comment = commentWords(html);
    }
    return sub;
  }
  function assignmentGroups(id, { force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached(`agroups:${id}`, 10 * MIN, async () => {
      const groups = await C.get(`/api/v1/courses/${id}/assignment_groups`, { params: { per_page: 50, include: ['assignments', 'submission', 'score_statistics'], exclude_assignment_submission_types: ['wiki_page'] }, all: true, maxPages: 3 }); // (score_statistics: the class's mean, high and low on each marked assignment)
      if (Array.isArray(groups)) keep(id, { weights: Object.fromEntries(groups.map((g) => [String(g.id), Number(g.group_weight) || 0])) });
      return groups;
    }, { force, refresh, maxAge });
  }
  // ---- standards (2.99.151) ---------------------------------------------------------------------------
  // A course graded on standards (standards-based grading) marks each piece of work — an exam above all — against the
  // course's outcomes, each on a mastery scale (4 Exceeds, 3 Meets, 2 Near, …), and Canvas keeps the student's level on
  // each as the work is marked: its Learning Mastery. Read the way Canvas's own Grades page reads it (the student's own
  // rollups, and the results behind them with the work that gave each), and given back as one list: null for a course
  // with no outcomes, or one whose results are not shown to students.
  /** Canvas's own colours for its default mastery scale, by a level's place against mastery: above it, at it, then
   *  one, two and more below. A scale that names its own colours is shown in them. */
  const MASTERY_HUES = ['#127A1B', '#0B874B', '#C98A00', '#E35A0C', '#E0061F'];
  function levelOf(ratings, score) {
    if (score === null || score === undefined || !Number.isFinite(Number(score)) || !ratings.length) return null;
    const n = Number(score);
    const i = ratings.findIndex((r) => n >= r.points);
    return ratings[i >= 0 ? i : ratings.length - 1];
  }
  function standards(id, { force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached(`standards:${id}`, 10 * MIN, async () => {
      if (BCV.lms?.kind === 'd2l') return null; // (Brightspace keeps no such thing in Canvas's shape)
      const u = await me().catch(() => null);
      if (!u?.id) return null;
      const [roll, res] = await Promise.all([
        C.get(`/api/v1/courses/${id}/outcome_rollups`, { params: { user_ids: [u.id], include: ['outcomes', 'outcome_paths'], per_page: 100 } }).catch(() => null),
        C.get(`/api/v1/courses/${id}/outcome_results`, { params: { user_ids: [u.id], include: ['alignments'], per_page: 100 } }).catch(() => null),
      ]);
      const outcomes = Array.isArray(roll?.linked?.outcomes) ? roll.linked.outcomes : [];
      if (!outcomes.length) return null;
      const scores = new Map();
      for (const r of roll.rollups || []) for (const sc of r.scores || []) if (sc?.links?.outcome !== undefined) scores.set(String(sc.links.outcome), sc);
      const paths = new Map((roll.linked.outcome_paths || []).map((p) => [String(p.id), (p.parts || []).map((x) => x.name).filter(Boolean)]));
      const aligned = new Map((res?.linked?.alignments || []).map((al) => [String(al.id), al]));
      const byOutcome = new Map();
      for (const r of res?.outcome_results || []) {
        const oid = String(r.links?.learning_outcome ?? '');
        if (!oid || r.hidden) continue;
        const key = String(r.links?.alignment || r.links?.assignment || '');
        const al = aligned.get(key);
        const aid = /^assignment_(\d+)$/.exec(key)?.[1] || /\/assignments\/(\d+)/.exec(al?.html_url || '')?.[1] || null;
        if (!byOutcome.has(oid)) byOutcome.set(oid, []);
        byOutcome.get(oid).push({ assignmentId: aid, name: al?.name || 'Assessed work', url: al?.html_url || (aid ? `/courses/${id}/assignments/${aid}` : null), score: r.score ?? null, possible: r.possible ?? null, at: r.submitted_or_assessed_at || null, hidePoints: !!r.hide_points });
      }
      const list = outcomes.map((o) => {
        const oid = String(o.id);
        const possible = Number(o.points_possible) || 0;
        const mastery = Number(o.mastery_points) || 0;
        const ratings = (Array.isArray(o.ratings) ? o.ratings : []).map((r) => ({ points: Number(r.points) || 0, description: String(r.description || '').trim(), color: /^#?[0-9a-f]{6}$/i.test(r.color || '') ? `#${String(r.color).replace('#', '')}` : null }))
          .sort((x, y) => y.points - x.points);
        // each level's colour: the scale's own, else Canvas's default for its place against mastery
        const below = ratings.filter((r) => r.points < mastery);
        for (const r of ratings) if (!r.color) r.color = MASTERY_HUES[r.points > mastery ? 0 : r.points >= mastery ? 1 : Math.min(MASTERY_HUES.length - 1, 2 + below.indexOf(r))];
        const sc = scores.get(oid);
        const score = sc && sc.score !== null && sc.score !== undefined && Number.isFinite(Number(sc.score)) ? Number(sc.score) : null;
        const level = levelOf(ratings, score);
        const results = (byOutcome.get(oid) || []).map((x) => ({ ...x, level: levelOf(ratings, x.score), met: x.score === null ? null : Number(x.score) >= mastery }))
          .sort((x, y) => (U.parse(y.at)?.getTime() || 0) - (U.parse(x.at)?.getTime() || 0));
        // what it is part of: its groups under the course's own (the root, the course's name), without its own name
        let path = (paths.get(oid) || []).slice(1);
        if (path.length && [o.title, o.display_name].includes(path[path.length - 1])) path = path.slice(0, -1);
        return {
          id: oid, title: String(o.display_name || o.title || 'Standard').trim(), fullTitle: String(o.title || '').trim(), group: path.join(' › '),
          description: BCV.utils.htmlToText(o.description || '', 400), possible, mastery, ratings, score, level,
          met: score === null ? null : score >= mastery, count: Number(sc?.count) || results.length, hidePoints: !!sc?.hide_points || results.some((x) => x.hidePoints),
          latest: sc?.submitted_at || results[0]?.at || null, results,
        };
      });
      const assessed = list.filter((x) => x.score !== null);
      return { list, assessed: assessed.length, met: assessed.filter((x) => x.met).length };
    }, { force, refresh, maxAge });
  }
  /** (2.99.158) A course's own grading scheme, as its teacher set it in Canvas: [{ name, value }] — each letter and the share
   *  of 1 it starts at, highest first — or null (none to be read: Brightspace, or a scheme the student cannot see). */
  function gradingScheme(courseId, standardId, { force = false, maxAge = 0 } = {}) {
    if (!standardId) return Promise.resolve(null);
    return C.cached(`gradingScheme:${courseId}:${standardId}`, 60 * MIN, async () => {
      if (BCV.lms?.kind === 'd2l') return null;
      let std = await C.get(`/api/v1/courses/${courseId}/grading_standards/${standardId}`).catch(() => null);
      if (!Array.isArray(std?.grading_scheme)) { // (the one asked for by its id, else found among the course's)
        const all = await C.get(`/api/v1/courses/${courseId}/grading_standards`, { params: { per_page: 100 } }).catch(() => null);
        std = Array.isArray(all) ? all.find((x) => String(x?.id) === String(standardId)) : null;
      }
      const rows = Array.isArray(std?.grading_scheme) ? std.grading_scheme.filter((r) => r && r.name !== undefined && r.value !== undefined).map((r) => ({ name: String(r.name), value: Number(r.value) })) : null;
      return rows && rows.length ? rows : null;
    }, { force, maxAge });
  }
  /** The standards one piece of work was marked against (an exam's, on its own page): each with the level it gave. */
  async function standardsOf(courseId, assignmentId, opts = {}) {
    const all = await standards(courseId, opts).catch(() => null);
    if (!all) return [];
    const out = [];
    for (const sd of all.list) for (const r of sd.results) if (r.assignmentId && String(r.assignmentId) === String(assignmentId)) out.push({ standard: sd, result: r });
    return out;
  }
  /** (2.99.138) One assignment group on its own — its name, share of the grade and rules — for an assignment's More Details
   *  (the whole list, with every assignment in it, is a slow answer to wait on for one line). */
  function assignmentGroup(id, gid, { force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached(`agroup:${id}:${gid}`, 10 * MIN, () => C.get(`/api/v1/courses/${id}/assignment_groups/${gid}`).catch(() => null), { force, refresh, maxAge });
  }
  // ---- kept between page loads (2.98.92) ------------------------------------------------------------------
  // The Dashboard's grades skyline, Overdue and Graded this week all wait on every favourite course's assignments,
  // which Canvas is slow to send, and the per-page memo starts empty on every page load. So each course's last
  // answer is kept in storage.local — on this device only, for this site and this user, cut down to the fields those
  // read (no descriptions, rubrics or comments) — to draw from at once, and replaced the moment Canvas answers again.
  // A course's group weights are kept beside it (a weighted course's skyline reads them).
  const keptKey = `kept:assignments:${location.host}`;
  const KEPT_MAX = 16; // (courses; the oldest go first)
  const KEPT_AGE = 14 * 24 * 60 * MIN; // (older than two weeks is not worth drawing from)
  const keptUser = () => String(env().current_user_id || '');
  function liteAssignment(a) {
    const s = a.submission;
    return {
      id: a.id, name: a.name, due_at: a.due_at ?? null, lock_at: a.lock_at ?? null, points_possible: a.points_possible ?? null, grading_type: a.grading_type,
      omit_from_final_grade: !!a.omit_from_final_grade, published: a.published, assignment_group_id: a.assignment_group_id, html_url: a.html_url,
      submission_types: a.submission_types, quiz_id: a.quiz_id, is_quiz_assignment: a.is_quiz_assignment, locked_for_user: !!a.locked_for_user,
      discussion_topic: a.discussion_topic?.id ? { id: a.discussion_topic.id } : undefined,
      submission: s ? { score: s.score ?? null, grade: s.grade ?? null, workflow_state: s.workflow_state, posted_at: s.posted_at, excused: !!s.excused, submitted_at: s.submitted_at ?? null, graded_at: s.graded_at ?? null, late: !!s.late, missing: !!s.missing } : null,
    };
  }
  let keptRead = null; // (one read per page load, kept up to date by this page's own writes)
  const keepQueue = new Map();
  let keepTimer = 0, keepChain = Promise.resolve();
  function keep(courseId, part) {
    if (!api?.storage?.local) return;
    keepQueue.set(String(courseId), { ...(keepQueue.get(String(courseId)) || {}), ...part });
    if (!keepTimer) keepTimer = setTimeout(flushKept, 120); // (the courses that answer together go in one write)
  }
  function flushKept() {
    clearTimeout(keepTimer); keepTimer = 0;
    if (!keepQueue.size) return;
    const batch = [...keepQueue]; keepQueue.clear();
    keepChain = keepChain.then(async () => { // (one write after another: each reads what the last one wrote)
      try {
        const all = (await api.storage.local.get(keptKey))[keptKey] || {};
        const uid = keptUser(), at = Date.now();
        let changed = false;
        for (const [cid, p] of batch) {
          const was = all[cid]?.uid === uid ? all[cid] : null;
          // (the same answer again is not written: only refreshed once a day, so it does not age out)
          if (was && at - (was.at || 0) < 24 * 60 * MIN && Object.keys(p).every((k) => JSON.stringify(p[k]) === JSON.stringify(was[k]))) continue;
          all[cid] = { ...(was || {}), ...p, uid, at };
          changed = true;
        }
        if (!changed) return;
        const ids = Object.keys(all).sort((x, y) => (all[y].at || 0) - (all[x].at || 0));
        for (const cid of ids.slice(KEPT_MAX)) delete all[cid];
        await api.storage.local.set({ [keptKey]: all });
        keptRead = Promise.resolve(all);
      } catch { /* (nothing kept: the next page asks Canvas, as before) */ }
    });
  }
  addEventListener('pagehide', flushKept); // (an answer that lands as the page is left is still kept)
  /** What was kept for these courses: Map courseId → { list, weights } (only this user's, and not too old). */
  async function keptAssignments() {
    if (!keptRead) keptRead = (async () => {
      try { return (await api.storage.local.get(keptKey))[keptKey] || {}; } catch { return {}; }
    })();
    const all = await keptRead, uid = keptUser(), now = Date.now();
    return new Map(Object.entries(all).filter(([, v]) => v && v.uid === uid && now - (v.at || 0) < KEPT_AGE).map(([cid, v]) => [cid, { list: Array.isArray(v.list) ? v.list : null, weights: v.weights && typeof v.weights === 'object' ? v.weights : null }]));
  }
  // ---- what a page opens with, kept between page loads (2.99.33) ---------------------------------------
  // The same idea as the assignments above, for the lists the first screen of a page draws from: who you
  // are, the course list with its colours, cards and current totals, what is due and what you added
  // yourself, the announcements' titles, the unread count, your groups, and the courses opened last
  // (their tabs, front page, modules and to do). Kept in storage.local on this device only — this site
  // and this user, at most a week old — without the long texts no screen reads before Canvas has
  // answered again (the bodies of announcements, groups and planner items). lib/canvas-api.js hands a
  // kept answer out (or one of these lapsed in the memo) and asks Canvas for it again in the same
  // breath; the app draws the screen again in place when the two differ. The Grades screens never draw
  // from it: they ask with maxAge, which nothing kept meets. Not in the apps: their own screens ask
  // through native-app.js, which takes Canvas's answers as they come (keptFormOf says no there).
  const answersKey = `kept:answers:${location.host}`;
  const ANSWERS_AGE = 7 * 24 * 60 * MIN;
  const ANSWERS_MAX = 768 * 1024; // (bytes, all of it: the courses opened longest ago go first)
  const without = (fields) => (list) => (Array.isArray(list) ? list.map((x) => { if (!x || typeof x !== 'object') return x; const o = { ...x }; for (const f of fields) delete o[f]; return o; }) : list);
  const plainPlanner = (list) => (Array.isArray(list) ? list.map((it) => (it?.plannable && typeof it.plannable === 'object' ? { ...it, plannable: without(['details', 'description', 'message'])([it.plannable])[0] } : it)) : list);
  /** [the keys, the form kept (null: as Canvas gave it), how many of each kind at most — a kind being the key without its
   *  course's id, so 8 is eight courses' tabs and eight courses' front pages]. */
  const KEEP = [
    [/^(me|account|colors|courses:all|cards|planner:overrides|unread)$/, null, 1],
    [/^planner:(21|mine)$/, plainPlanner, 2],
    [/^annfeed$/, without(['message']), 1],
    [/^groups$/, without(['description']), 1],
    [/^(tabs:courses|front:courses):\d+$/, null, 8],
    [/^(modules|ctodo):\d+$/, null, 8],
  ];
  const keepRule = (key) => KEEP.find(([re]) => re.test(key)) || null;
  const keepable = () => !self.BCVBridge?.native && !!api?.storage?.local && window.self === window.top;
  /** The form an answer is kept in, or undefined when it is not one that is kept (nor, in the apps, any). */
  function keptFormOf(key, value) {
    if (!keepable()) return undefined;
    const rule = keepRule(key);
    if (!rule || value === undefined) return undefined;
    return rule[1] ? rule[1](value) : value;
  }
  let answersRead = null; // (one read per page load, kept up to date by this page's own writes)
  const readAnswers = () => { if (!answersRead) answersRead = api.storage.local.get(answersKey).then((r) => r?.[answersKey] || null).catch(() => null); return answersRead; };
  const answersQueue = new Map(); // key → { value, at }: answered since the last write
  let answersDrop = null; // key → whether a write since the last write made it stale
  let answersTimer = 0, answersChain = Promise.resolve();
  function keepAnswer(key, value) {
    if (!keepable()) return;
    const form = keptFormOf(key, value);
    if (form === undefined) return;
    answersQueue.set(key, { value: form, at: Date.now() });
    if (!answersTimer) answersTimer = setTimeout(flushAnswers, 1500); // (a screen's answers land together: one write for them)
  }
  /** A write invalidated these keys (lib/canvas-api.js): what is kept of them goes too, so the next page never opens on
   *  what the student has just changed (a task ticked off, a course starred). Canvas's next answer is kept again. */
  function dropAnswers(which) {
    if (!keepable()) return;
    const was = answersDrop;
    answersDrop = was ? (k) => was(k) || which(k) : which;
    for (const k of [...answersQueue.keys()]) if (which(k)) answersQueue.delete(k);
    if (!answersTimer) answersTimer = setTimeout(flushAnswers, 1500);
  }
  function flushAnswers() {
    clearTimeout(answersTimer); answersTimer = 0;
    const drop = answersDrop; answersDrop = null;
    if (!answersQueue.size && !drop) return;
    const batch = [...answersQueue]; answersQueue.clear();
    answersChain = answersChain.then(async () => {
      try {
        const uid = keptUser();
        if (!uid) return;
        const had = await readAnswers();
        const entries = had?.uid === uid && had.entries && typeof had.entries === 'object' ? { ...had.entries } : {};
        let changed = false;
        if (drop) for (const k of Object.keys(entries)) if (drop(k) && !batch.some(([b]) => b === k)) { delete entries[k]; changed = true; }
        for (const [key, e] of batch) {
          const was = entries[key];
          // (the same answer again is not written: only refreshed once a day, so it does not age out)
          if (was && e.at - (was.at || 0) < 24 * 60 * MIN && JSON.stringify(was.value) === JSON.stringify(e.value)) continue;
          entries[key] = e;
          changed = true;
        }
        if (!changed) return;
        // each kind to its own count, the newest kept; then the whole to its size, the oldest course's going first
        const now = Date.now();
        for (const [key, e] of Object.entries(entries)) if (!keepRule(key) || now - (e?.at || 0) > ANSWERS_AGE) delete entries[key];
        const kinds = new Map(); // kind → its keys
        for (const k of Object.keys(entries)) { const kind = k.replace(/:\d+$/, ''); kinds.set(kind, [...(kinds.get(kind) || []), k]); }
        for (const keys of kinds.values()) {
          keys.sort((a, b) => entries[b].at - entries[a].at);
          for (const k of keys.slice(keepRule(keys[0])[2])) delete entries[k];
        }
        let size = JSON.stringify(entries).length;
        const byAge = Object.keys(entries).filter((k) => keepRule(k)?.[2] > 2).sort((a, b) => entries[a].at - entries[b].at);
        while (size > ANSWERS_MAX && byAge.length) { const k = byAge.shift(); size -= JSON.stringify(entries[k]).length; delete entries[k]; }
        if (size > ANSWERS_MAX) return; // (the lists themselves past the size: not kept rather than kept in part)
        const record = { uid, entries };
        await api.storage.local.set({ [answersKey]: record });
        answersRead = Promise.resolve(record);
      } catch { /* (nothing kept: the next page asks Canvas, as before) */ }
    });
  }
  addEventListener('pagehide', flushAnswers); // (answers that land as the page is left are still kept)
  C.keepWith({ form: keptFormOf, answered: keepAnswer, dropped: dropAnswers });
  /** Puts what was kept for this user into the memo, for the first screen to draw from (the app calls it as the page boots). Returns how many answers. */
  async function restoreKept() {
    if (!keepable()) return 0;
    const had = await readAnswers();
    const uid = keptUser();
    if (!uid || !had || had.uid !== uid || !had.entries) return 0;
    const now = Date.now();
    const fresh = Object.fromEntries(Object.entries(had.entries).filter(([key, e]) => keepRule(key) && e && now - (e.at || 0) < ANSWERS_AGE));
    C.seed(fresh);
    return Object.keys(fresh).length;
  }
  /** Everything kept between page loads for this site, gone (signing out). */
  async function forgetKept() {
    answersQueue.clear(); keepQueue.clear(); answersDrop = null;
    clearTimeout(answersTimer); answersTimer = 0;
    answersRead = Promise.resolve(null); keptRead = Promise.resolve({});
    try { await api.storage.local.remove([answersKey, keptKey]); } catch { /* nothing to forget */ }
  }

  // ---- grades change behind the page's back ------------------------------------------------------
  // A grade lands in Canvas while this page keeps what it read: a tool (an LTI plugin marking work
  // in its own frame), a teacher elsewhere. Every screen that shows a score forgets its answers here,
  // so the next draw asks again — on the way back from a tool's page or frame, and on returning to
  // the tab after a while away (app.js). And a grades screen never draws from an answer older than
  // `freshness.grades`, whatever the memo's TTL (a test winds it down to 0).
  const freshness = { grades: 30e3 };
  async function invalidateGrades() {
    await Promise.all([
      C.invalidate('courses:all'), C.invalidate('cards'), C.invalidatePrefix('course:'),
      C.invalidatePrefix('assignments:'), C.invalidatePrefix('agroups:'), C.invalidatePrefix('standards:'), C.invalidatePrefix('assignment:'), C.invalidatePrefix('submission:'),
      C.invalidate('activity'), C.invalidate('activity:summary'), invalidatePlanner(),
    ]);
  }
  // ---- handing work in ------------------------------------------------------------------------
  /** Tools the instructor enabled for handing work in (Box, Office 365, …): Canvas draws one
   *  tab per tool with a homework_submission placement; the submit screen draws one row. */
  function homeworkTools(id, { force = false, refresh = false } = {}) {
    return C.cached(`hwtools:${id}`, 10 * MIN, () =>
      C.get(`/api/v1/courses/${id}/external_tools`, { params: { placement: 'homework_submission', include_parents: true, per_page: 50 }, all: true, maxPages: 2 }), { force, refresh });
  }
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const attachmentId = (o) => o?.id ?? o?.attachment?.id ?? o?.attachment_id ?? null;
  const progressFileId = (p) => p?.results?.id ?? p?.results?.attachment_id ?? p?.results?.attachment?.id ?? null;
  const preflightPath = (cid, aid) => `/api/v1/courses/${cid}/assignments/${aid}/submissions/self/files`;

  /** Canvas's three-step upload for a submission file: preflight for the storage URL,
   *  POST the bytes there (progress reaches the row), then confirm when storage
   *  answers with a location instead of the file. Returns the file id. */
  async function uploadSubmissionFile(cid, aid, file, onProgress) {
    return uploadFileTo(preflightPath(cid, aid), {}, file, onProgress);
  }
  /** (2.99.33) A file for an Inbox message or a reply: uploaded to the student's own "conversation attachments" folder,
   *  where Canvas's own Inbox puts one, by the same three steps. Returns the file id, which the message then names. */
  async function uploadMessageFile(file, onProgress) {
    return uploadFileTo('/api/v1/users/self/files', { parent_folder_path: 'conversation attachments' }, file, onProgress);
  }
  /** The three steps of a Canvas upload, to the preflight at `path` (with `extra` beside the file's own fields). */
  async function uploadFileTo(path, extra, file, onProgress) {
    const pre = await C.post(path, { name: file.name, size: file.size, content_type: file.type || undefined, ...extra, on_duplicate: 'rename' });
    if (!pre?.upload_url) throw new Error(`${BCV.lms.name} did not return an upload URL`);
    const form = new FormData();
    for (const [k, v] of Object.entries(pre.upload_params || {})) form.append(k, v);
    form.append(pre.file_param || 'file', file, file.name); // the file must be the last field
    let done = await C.upload(pre.upload_url, form, { onProgress });
    // inst-fs (and S3 without a redirect) answer with the confirm URL; Canvas's own storage with the file
    if (done?.location) done = await C.get(done.location);
    const id = attachmentId(done);
    if (!id) throw new Error('the upload did not finish');
    return String(id);
  }

  /** A file a tool handed back (Box, Office 365, …): Canvas fetches it from the tool's URL
   *  itself and reports through a Progress; poll until the file exists. Returns the file id. */
  async function uploadSubmissionFileFromUrl(cid, aid, { url, name, contentType }) {
    const pre = await C.post(preflightPath(cid, aid), { url, name: name || undefined, content_type: contentType || undefined, on_duplicate: 'rename' });
    const deadline = Date.now() + 90e3;
    if (pre?.progress?.id) {
      let p = pre.progress;
      while (p.workflow_state !== 'completed') {
        if (p.workflow_state === 'failed') throw new Error(p.message || 'Canvas could not fetch the file from the tool');
        if (Date.now() > deadline) throw new Error('Canvas is still fetching the file from the tool — try again in a moment');
        await sleep(1000);
        p = await C.get(`/api/v1/progress/${p.id}`);
      }
      const id = progressFileId(p) || attachmentId(pre);
      if (!id) throw new Error('Canvas did not say which file it saved');
      return String(id);
    }
    if (pre?.status_url && pre.upload_status) { // older Canvas: the file exists already, poll until it is ready
      let s = pre;
      while (s.upload_status === 'pending') {
        if (Date.now() > deadline) throw new Error('Canvas is still fetching the file from the tool — try again in a moment');
        await sleep(1000);
        s = await C.get(pre.status_url);
      }
      if (s.upload_status === 'errored') throw new Error(s.message || 'Canvas could not fetch the file from the tool');
      return String(attachmentId(s) || pre.id);
    }
    const id = attachmentId(pre);
    if (!id) throw new Error('Canvas did not accept the file');
    return String(id);
  }

  /** Hand the work in: one POST with exactly what Canvas's own form sends. */
  async function submitAssignment(cid, aid, { type, fileIds = [], body = '', url = '', comment = '' }) {
    const submission = { submission_type: type };
    if (type === 'online_upload') submission.file_ids = fileIds;
    else if (type === 'online_text_entry') submission.body = body;
    else submission.url = url; // online_url and basic_lti_launch
    const payload = { submission };
    if (comment) payload.comment = { text_comment: comment };
    const result = await C.post(`/api/v1/courses/${cid}/assignments/${aid}/submissions`, payload);
    await invalidateAssignment(cid, aid);
    return result;
  }
  /** A comment on your own submission — the same thread the instructor's feedback comes back on.
   *  Canvas files a comment against an attempt, so it is named: unpinned, feedback on a first draft
   *  and on the final hand-in end up in the same thread. */
  async function commentOnSubmission(cid, aid, text, attempt = null) {
    const body = String(text || '').trim();
    if (!body) throw new Error('Nothing to send.');
    const comment = { text_comment: body };
    if (attempt) comment.attempt = attempt;
    const result = await C.put(`/api/v1/courses/${cid}/assignments/${aid}/submissions/self`, { comment });
    await invalidateAssignment(cid, aid);
    return result;
  }
  async function invalidateAssignment(cid, aid) {
    await Promise.all([C.invalidate(`assignment:${cid}:${aid}`), C.invalidate(`submission:${cid}:${aid}`), C.invalidate(`assignments:${cid}`), C.invalidate(`agroups:${cid}`), C.invalidate(`ctodo:${cid}`), invalidatePlanner()]);
  }

  /** Submitted ÷ total assignments for the progress bars. */
  async function progress(id, { maxAge = 0 } = {}) {
    try {
      // what can be handed in and is not excused: paper, in-class and ungraded items would keep the bar from ever filling
      const list = (await assignments(id, { maxAge }) || []).filter((a) => a.published !== false && !a.submission?.excused && !(a.submission_types || []).some((t) => ['none', 'on_paper', 'not_graded'].includes(t)));
      const total = list.length;
      const done = list.filter((a) => ['submitted', 'graded', 'pending_review'].includes(a.submission?.workflow_state) && (a.submission?.submitted_at || a.submission?.workflow_state === 'graded')).length;
      return { done, total };
    } catch {
      return { done: 0, total: 0 };
    }
  }
  function announcements(id, { force = false, refresh = false, kind = 'courses', maxAge = 0 } = {}) {
    return C.cached(`ann:${kind}:${id}`, 5 * MIN, () =>
      C.get(`/api/v1/${kind}/${id}/discussion_topics`, { params: { only_announcements: true, per_page: 50, include: ['sections'] }, all: true, maxPages: 2 }), { force, refresh, maxAge }); // (sections: which sections a section-only post went to)
  }
  function discussions(id, { force = false, refresh = false, kind = 'courses', maxAge = 0 } = {}) {
    return C.cached(`disc:${kind}:${id}`, 5 * MIN, () =>
      C.get(`/api/v1/${kind}/${id}/discussion_topics`, { params: { per_page: 50, order_by: 'recent_activity', include: ['all_dates'] }, all: true, maxPages: 3 }), { force, refresh, maxAge });
  }
  function discussion(id, tid, { force = false, refresh = false, kind = 'courses', maxAge = 0 } = {}) {
    return C.cached(`disc:${kind}:${id}:${tid}`, 3 * MIN, () => C.get(`/api/v1/${kind}/${id}/discussion_topics/${tid}`, { params: { include: ['all_dates'] } }), { force, refresh, maxAge });
  }
  function discussionView(id, tid, { force = true, refresh = false, kind = 'courses', maxAge = 0 } = {}) {
    return C.cached(`discview:${kind}:${id}:${tid}`, MIN, () => C.get(`/api/v1/${kind}/${id}/discussion_topics/${tid}/view`).catch(() => null), { force, refresh, maxAge });
  }
  async function postEntry(id, tid, message, parentId = null, { kind = 'courses' } = {}) {
    const r = parentId
      ? await C.post(`/api/v1/${kind}/${id}/discussion_topics/${tid}/entries/${parentId}/replies`, { message })
      : await C.post(`/api/v1/${kind}/${id}/discussion_topics/${tid}/entries`, { message });
    await Promise.all([C.invalidate(`discview:${kind}:${id}:${tid}`), C.invalidate(`disc:${kind}:${id}`), C.invalidate(`disc:${kind}:${id}:${tid}`)]);
    return r;
  }
  async function markTopicRead(id, tid, { kind = 'courses' } = {}) {
    try {
      await C.put(`/api/v1/${kind}/${id}/discussion_topics/${tid}/read_all`, {});
      await Promise.all([C.invalidate(`disc:${kind}:${id}`), C.invalidate(`ann:${kind}:${id}`), C.invalidate('annfeed'), C.invalidate('activity'), C.invalidate('activity:summary'), C.invalidate(`cstream:${kind}:${id}`)]);
    } catch {
      /* ignore */
    }
  }
  function people(id, { force = false, refresh = false, kind = 'courses', maxAge = 0 } = {}) {
    return C.cached(`people:${kind}:${id}`, 10 * MIN, () =>
      C.get(`/api/v1/${kind}/${id}/users`, { params: { per_page: 100, include: kind === 'groups' ? ['avatar_url'] : ['enrollments', 'avatar_url', 'pronouns'], sort: 'username' }, all: true, maxPages: 5 }), { force, refresh, maxAge });
  }
  function sections(id, { force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached(`sections:${id}`, 10 * MIN, () => C.get(`/api/v1/courses/${id}/sections`, { params: { per_page: 100 } }).catch(() => []), { force, refresh, maxAge });
  }
  function courseGroups(id, { force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached(`cgroups:${id}`, 10 * MIN, () => C.get(`/api/v1/courses/${id}/groups`, { params: { per_page: 100, include: ['group_category'] } }).catch(() => []), { force, refresh, maxAge });
  }
  function pages(id, { force = false, refresh = false, kind = 'courses', maxAge = 0 } = {}) {
    return C.cached(`pages:${kind}:${id}`, 10 * MIN, () =>
      C.get(`/api/v1/${kind}/${id}/pages`, { params: { per_page: 100, sort: 'title', published: true }, all: true, maxPages: 3 }), { force, refresh, maxAge });
  }
  function page(id, slug, { force = false, refresh = false, kind = 'courses', maxAge = 0 } = {}) {
    return C.cached(`page:${kind}:${id}:${slug}`, 10 * MIN, () => C.get(`/api/v1/${kind}/${id}/pages/${encodeURIComponent(slug)}`), { force, refresh, maxAge });
  }
  /** A course's files as one list, the most recently changed first (the search box's index, 2.98.65): as
   *  many as three pages of a hundred hold; past that the list is cut short and the search asks Canvas. */
  const COURSE_FILES_MAX = 300;
  function courseFiles(id, { force = false, refresh = false } = {}) {
    return C.cached(`cfiles:${id}`, 10 * MIN, () => C.get(`/api/v1/courses/${id}/files`, { params: { per_page: 100, sort: 'updated_at', order: 'desc' }, all: true, maxPages: COURSE_FILES_MAX / 100 }), { force, refresh });
  }
  function rootFolder(id, { force = false, refresh = false, kind = 'courses', maxAge = 0 } = {}) {
    return C.cached(`folder:root:${kind}:${id}`, 10 * MIN, () => C.get(`/api/v1/${kind}/${id}/folders/root`), { force, refresh, maxAge });
  }
  function folderContents(folderId, { force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached(`folder:${folderId}`, 10 * MIN, async () => {
      const [folders, files] = await Promise.all([
        C.get(`/api/v1/folders/${folderId}/folders`, { params: { per_page: 100 }, all: true, maxPages: 2 }).catch(() => []),
        C.get(`/api/v1/folders/${folderId}/files`, { params: { per_page: 100, include: ['user'] }, all: true, maxPages: 3 }).catch(() => []),
      ]);
      return { folders: folders || [], files: files || [] };
    }, { force, refresh, maxAge });
  }
  function folderByPath(id, path, { force = false, refresh = false, kind = 'courses' } = {}) {
    return C.cached(`folder:path:${kind}:${id}:${path}`, 10 * MIN, () =>
      C.get(`/api/v1/${kind}/${id}/folders/by_path/${path.split('/').map(encodeURIComponent).join('/')}`), { force, refresh });
  }
  function file(fileId, { force = false, refresh = false } = {}) {
    return C.cached(`file:${fileId}`, 10 * MIN, () => C.get(`/api/v1/files/${fileId}`), { force, refresh });
  }
  function quizzes(id, { force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached(`quizzes:${id}`, 10 * MIN, () => C.get(`/api/v1/courses/${id}/quizzes`, { params: { per_page: 100 }, all: true, maxPages: 3 }), { force, refresh, maxAge });
  }
  function quiz(id, qid, { force = false, refresh = false } = {}) {
    return C.cached(`quiz:${id}:${qid}`, 5 * MIN, () => C.get(`/api/v1/courses/${id}/quizzes/${qid}`), { force, refresh });
  }
  function quizSubmissions(id, qid, { force = false, refresh = false } = {}) {
    return C.cached(`quizsubs:${id}:${qid}`, 3 * MIN, () => C.get(`/api/v1/courses/${id}/quizzes/${qid}/submissions`).then((r) => r?.quiz_submissions || []).catch(() => []), { force, refresh });
  }
  /** Quiz attempt API: everything the quiz screen needs, uncached. */
  /** Attempts used and allowed for a quiz, from its submissions: Canvas returns the latest
   *  submission whose `attempt` counts all so far (an open one counts once it is finished);
   *  `extra_attempts` on it are ones the instructor granted. allowed null = unlimited. */
  function quizAttemptLimit(q, subs) {
    const list = subs || [];
    const used = list.reduce((m, s) => Math.max(m, s.workflow_state === 'untaken' ? Math.max(0, (Number(s.attempt) || 1) - 1) : (Number(s.attempt) || 0)), 0);
    const extra = list.reduce((m, s) => Math.max(m, Number(s.extra_attempts) || 0), 0);
    const allowed = q && Number(q.allowed_attempts) > 0 ? Number(q.allowed_attempts) + extra : null;
    return { used, allowed, left: allowed === null ? null : Math.max(0, allowed - used), open: list.some((s) => s.workflow_state === 'untaken') };
  }

  // (2.99.153) Canvas puts a stand-in where an answer has no plain words — an answer that is only rich content (an
  // equation, a picture) reads "No answer text provided.", and a number answer "answer_text". Neither is the answer, and
  // the screens show words before rich content: so they are taken off here, where every quiz's questions are read, and
  // what shows is the answer itself (its equation, or its number and margin).
  const STAND_IN = /^\s*(no answer text provided\.?|answer_text)\s*$/i;
  const cleanQuestion = (q) => (q && Array.isArray(q.answers)
    ? { ...q, answers: q.answers.map((a) => (a && typeof a.text === 'string' && STAND_IN.test(a.text) ? { ...a, text: '' } : a)) }
    : q);
  const quizApi = {
    /** Start an attempt, or return the open one. */
    async start(courseId, quizId, accessCode) {
      const existing = await C.get(`/api/v1/courses/${courseId}/quizzes/${quizId}/submissions`).then((r) => r?.quiz_submissions || []).catch(() => []);
      const open = existing.find((s) => s.workflow_state === 'untaken');
      if (open) return open;
      // Never open an attempt past the quiz's limit: Canvas returns one submission per user whose
      // `attempt` is the count so far, plus any extra attempts the instructor granted.
      const q = await quiz(courseId, quizId).catch(() => null);
      const limit = quizAttemptLimit(q, existing);
      if (limit.allowed !== null && limit.used >= limit.allowed) throw new Error(`No attempts left — this quiz allows ${U.plural(limit.allowed, 'attempt')}.`);
      const body = {};
      if (accessCode) body.access_code = accessCode;
      const r = await C.post(`/api/v1/courses/${courseId}/quizzes/${quizId}/submissions`, body);
      const sub = (r?.quiz_submissions || [])[0];
      if (!sub) throw new Error('Canvas did not start an attempt.');
      await C.invalidate(`quizsubs:${courseId}:${quizId}`);
      return sub;
    },
    /** The attempt's questions, merged with their full text and answers. A quiz set to one question at
     *  a time refuses this listing ("Cannot receive one question at a time questions in the API"); for
     *  a finished attempt its question set is still readable from the quiz's own questions endpoint,
     *  scoped to that attempt (once the results are visible), without the answers — those come from
     *  the graded history the caller holds. */
    async questions(sub, { courseId = null, quizId = null } = {}) {
      try {
        const r = await C.get(`/api/v1/quiz_submissions/${sub.id}/questions`, { params: { include: ['quiz_question'] } });
        const full = new Map((r?.quiz_questions || []).map((q) => [String(q.id), q]));
        return (r?.quiz_submission_questions || []).map((q) => cleanQuestion({ ...(full.get(String(q.id)) || {}), ...q, id: String(q.id) }))
          .sort((a, b) => (a.position || 0) - (b.position || 0));
      } catch (e) {
        if (!courseId || !/one question at a time/i.test(e.message || '')) throw e;
        const qs = await C.get(`/api/v1/courses/${courseId}/quizzes/${quizId || sub.quiz_id}/questions`, { params: { quiz_submission_id: sub.id, quiz_submission_attempt: sub.attempt, per_page: 50 }, all: true, maxPages: 4 });
        return (Array.isArray(qs) ? qs : []).map((q) => cleanQuestion({ ...q, id: String(q.id), answer: null, flagged: false }))
          .sort((a, b) => (a.position || 0) - (b.position || 0));
      }
    },
    /** The questions one finished attempt was given — its own draw from any question group, as it was then —
     *  readable once that attempt's results are visible (Import answers matches them to today's by content). */
    async attemptQuestions(courseId, quizId, sub, attempt) {
      const qs = await C.get(`/api/v1/courses/${courseId}/quizzes/${quizId || sub.quiz_id}/questions`, { params: { quiz_submission_id: sub.id, quiz_submission_attempt: attempt, per_page: 50 }, all: true, maxPages: 4 });
      return Array.isArray(qs) ? qs.map(cleanQuestion) : [];
    },
    // (a quiz with an access code wants it on every call about the attempt, not only at the start)
    answer(sub, questionId, answer, accessCode) {
      return C.post(`/api/v1/quiz_submissions/${sub.id}/questions`, { attempt: sub.attempt, validation_token: sub.validation_token, ...(accessCode ? { access_code: accessCode } : {}), quiz_questions: [{ id: questionId, answer }] });
    },
    /** Several answers in one save: Canvas rewrites the attempt's whole record on each save, so answers
     *  sent side by side can overwrite each other; one request keeps them together. */
    answerMany(sub, items, accessCode) {
      return C.post(`/api/v1/quiz_submissions/${sub.id}/questions`, { attempt: sub.attempt, validation_token: sub.validation_token, ...(accessCode ? { access_code: accessCode } : {}), quiz_questions: items.map(({ id, answer }) => ({ id, answer })) });
    },
    /** A file for a file-upload question: Canvas's quiz file upload (the student's own quiz files; the
     *  same three steps a submission's file takes). Returns the attachment id the answer names. */
    async uploadFile(courseId, quizId, file, onProgress) {
      const pre = await C.post(`/api/v1/courses/${courseId}/quizzes/${quizId}/quiz_submissions/self/files`, { name: file.name, size: file.size, content_type: file.type || undefined, on_duplicate: 'rename' });
      if (!pre?.upload_url) throw new Error('Canvas did not return an upload URL');
      const form = new FormData();
      for (const [k, v] of Object.entries(pre.upload_params || {})) form.append(k, v);
      form.append(pre.file_param || 'file', file, file.name); // the file must be the last field
      let done = await C.upload(pre.upload_url, form, { onProgress });
      if (done?.location) done = await C.get(done.location);
      const id = attachmentId(done);
      if (!id) throw new Error('the upload did not finish');
      return String(id);
    },
    flag(sub, questionId, on, accessCode) {
      return C.put(`/api/v1/quiz_submissions/${sub.id}/questions/${questionId}/${on ? 'flag' : 'unflag'}`, { attempt: sub.attempt, validation_token: sub.validation_token, ...(accessCode ? { access_code: accessCode } : {}) });
    },
    time(courseId, quizId, sub) {
      return C.get(`/api/v1/courses/${courseId}/quizzes/${quizId}/submissions/${sub.id}/time`);
    },
    async complete(courseId, quizId, sub, accessCode) {
      const body = { attempt: sub.attempt, validation_token: sub.validation_token };
      if (accessCode) body.access_code = accessCode;
      const r = await C.post(`/api/v1/courses/${courseId}/quizzes/${quizId}/submissions/${sub.id}/complete`, body);
      await Promise.all([C.invalidate(`quizsubs:${courseId}:${quizId}`), C.invalidate(`quiz:${courseId}:${quizId}`), invalidatePlanner()]);
      return (r?.quiz_submissions || [])[0] || r;
    },
  };

  function modules(id, { force = false, refresh = false, maxAge = 0 } = {}) {
    return C.cached(`modules:${id}`, 10 * MIN, () =>
      C.get(`/api/v1/courses/${id}/modules`, { params: { per_page: 50, include: ['items', 'content_details'] }, all: true, maxPages: 4 }), { force, refresh, maxAge });
  }
  /** The module item an assignment (or page, quiz…) is, with its completion requirement. Canvas's
   *  own module_item_sequence first (what its page reads for "Mark as done"). Where that names no
   *  item, or an item without its requirement — a live Canvas answers either way, and a graded
   *  discussion or a quiz sits in its module as the topic or the quiz, not as its assignment — the
   *  modules themselves are read, and the item found there by its id (the sequence's, or the
   *  module_item_id Canvas puts in a link from the Modules page), by what it holds (the assignment,
   *  its quiz, its topic), or by its link. Null when the item is in no module, or Canvas does not
   *  answer. */
  async function moduleItemFor(id, type, assetId, { force = false, asset = null, itemId = null } = {}) {
    const fromSeq = await C.cached(`modseq:${id}:${type}:${assetId}`, 2 * MIN, () =>
      C.get(`/api/v1/courses/${id}/module_item_sequence`, { params: { asset_type: type, asset_id: assetId } })
        .then((r) => (r?.items || [])[0]?.current || null).catch(() => null), { force });
    if (fromSeq?.completion_requirement && (!itemId || String(fromSeq.id) === String(itemId))) return fromSeq;
    let mods = null;
    try { mods = await modules(id, { force }); } catch { return fromSeq; }
    const flat = (mods || []).flatMap((m) => (m.items || []).map((it) => ({ ...it, module_id: it.module_id || m.id })));
    const kinds = { Assignment: 'assignments', Quiz: 'quizzes', Page: 'pages', Discussion: 'discussion_topics', File: 'files' };
    const keys = [[type, String(assetId)]];
    if (asset?.quiz_id) keys.push(['Quiz', String(asset.quiz_id)]);
    if (asset?.discussion_topic?.id) keys.push(['Discussion', String(asset.discussion_topic.id)]);
    const links = keys.map(([t, k]) => new RegExp(`/${kinds[t] || t}/${k.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}(?:[/?#]|$)`));
    const holds = (it) => keys.some(([t, k]) => it.type === t && (String(it.content_id) === k || (t === 'Page' && it.page_url === k))) || links.some((re) => re.test(it.html_url || '')); // a Page item carries its url, not a content id
    const same = (it, other) => other != null && String(it.id) === String(other);
    const cands = flat.filter((it) => same(it, itemId) || same(it, fromSeq?.id) || holds(it));
    const best = cands.find((it) => same(it, itemId)) || cands.find((it) => it.completion_requirement?.type === 'must_mark_done') || cands.find((it) => it.completion_requirement) || cands[0];
    if (!best) return fromSeq;
    return { ...(fromSeq || {}), ...best, module_id: best.module_id || fromSeq?.module_id };
  }
  /** Mark a module item done, or take that back: the same call Canvas's own "Mark as done" makes.
   *  The item's module and the sequence it came from are read again afterwards, so every screen
   *  that counts completed items sees it. */
  async function markItemDone(id, mid, iid, done, { type = 'Assignment', assetId = null } = {}) {
    if (done) await C.put(`/api/v1/courses/${id}/modules/${mid}/items/${iid}/done`, {});
    else await C.del(`/api/v1/courses/${id}/modules/${mid}/items/${iid}/done`);
    await Promise.all([C.invalidate(`modules:${id}`), assetId ? C.invalidate(`modseq:${id}:${type}:${assetId}`) : null, invalidatePlanner()]);
  }
  /** The assignments either side of one, in the order the Assignments tab lists them: by due date,
   *  the undated last, and by name between equals. From the groups already loaded for the tab. */
  function assignmentNeighbours(groups, aid) {
    const t = (a) => U.parse(a.due_at);
    const list = (groups || []).flatMap((g) => g.assignments || []).filter((a) => a.published !== false)
      .sort((x, y) => ((t(x) || Infinity) - (t(y) || Infinity)) || String(x.name || '').localeCompare(String(y.name || '')));
    const i = list.findIndex((a) => String(a.id) === String(aid));
    return i < 0 ? { prev: null, next: null } : { prev: list[i - 1] || null, next: list[i + 1] || null };
  }

  /** (2.99.17) The items either side of any item, as { prev, next } of { name, href }. Opened from Modules (`viaModules`),
   *  or of a kind with no list of its own, the order is the course's own path: Canvas's module_item_sequence (the hrefs
   *  carry the module item on, so Next keeps walking the modules). Otherwise the order its own tab lists it in —
   *  assignments by due date; quizzes by due date; discussions pinned first, then by latest activity; announcements newest
   *  first; pages the front page first, then by title — falling back to the modules where the list has nothing. */
  async function itemNeighbours(id, type, assetId, { viaModules = false, itemId = null, kind = 'courses', courseUrl = `/courses/${id}` } = {}) {
    const none = { prev: null, next: null };
    const around = (list, key) => { const i = list.findIndex((x) => String(key(x)) === String(assetId)); return i < 0 ? null : { prev: list[i - 1] || null, next: list[i + 1] || null }; };
    const fromModules = async () => {
      if (kind !== 'courses') return none;
      const seq = await C.cached(`modseqnav:${id}:${type}:${assetId}:${itemId || ''}`, 2 * MIN, () =>
        C.get(`/api/v1/courses/${id}/module_item_sequence`, { params: { asset_type: type, asset_id: assetId } }).catch(() => null));
      const items = seq?.items || [];
      const it = items.find((x) => itemId && String(x.current?.id) === String(itemId)) || items[0];
      const href = (m) => {
        if (!m) return null;
        const base = { Assignment: `assignments/${m.content_id}`, Quiz: `quizzes/${m.content_id}`, Discussion: `discussion_topics/${m.content_id}`, Page: m.page_url ? `pages/${m.page_url}` : null, File: `files/${m.content_id}` }[m.type];
        if (base) return `${courseUrl}/${base}?module_item_id=${m.id}`;
        // (a page item Canvas sends without its page_url, or a kind of item named only by its link: the link, still in the module)
        const path = m.html_url ? String(m.html_url).replace(/^https?:\/\/[^/]+/, '') : '';
        return /^\/(courses|groups)\/[^/]+\/(pages|assignments|quizzes|discussion_topics|files)\//.test(path) && !/[?&]module_item_id=/.test(path) ? `${path}${path.includes('?') ? '&' : '?'}module_item_id=${m.id}` : (m.html_url || null);
      };
      const one = (m) => (m && href(m) ? { name: m.title || 'Untitled', href: href(m) } : null);
      return it ? { prev: one(it.prev), next: one(it.next) } : none;
    };
    if (viaModules) { const m = await fromModules(); if (m.prev || m.next) return m; }
    let own = null;
    const t = (v) => U.parse(v)?.getTime() || Infinity;
    try {
      if (type === 'Assignment') {
        const n = assignmentNeighbours(await assignmentGroups(id), assetId);
        own = { prev: n.prev && { name: n.prev.name, href: `${courseUrl}/assignments/${n.prev.id}` }, next: n.next && { name: n.next.name, href: `${courseUrl}/assignments/${n.next.id}` } };
      } else if (type === 'Quiz') {
        const list = ((await quizzes(id)) || []).filter((q) => q.published !== false).sort((x, y) => (t(x.due_at) - t(y.due_at)) || String(x.title).localeCompare(String(y.title)));
        const n = around(list, (q) => q.id);
        own = n && { prev: n.prev && { name: n.prev.title, href: `${courseUrl}/quizzes/${n.prev.id}` }, next: n.next && { name: n.next.title, href: `${courseUrl}/quizzes/${n.next.id}` } };
      } else if (type === 'Discussion' || type === 'Announcement') {
        const list = ((await (type === 'Announcement' ? announcements(id, { kind }) : discussions(id, { kind }))) || []);
        const when = (d) => Math.max(...[d.last_reply_at, d.posted_at, d.created_at].map((s) => U.parse(s)?.getTime() || 0));
        const ordered = type === 'Announcement' ? list : [...list.filter((d) => d.pinned), ...list.filter((d) => !d.pinned && !d.locked).sort((a, z) => when(z) - when(a)), ...list.filter((d) => !d.pinned && d.locked).sort((a, z) => when(z) - when(a))];
        const n = around(ordered, (d) => d.id);
        const path = type === 'Announcement' ? 'announcements' : 'discussion_topics';
        own = n && { prev: n.prev && { name: n.prev.title, href: `${courseUrl}/${path}/${n.prev.id}` }, next: n.next && { name: n.next.title, href: `${courseUrl}/${path}/${n.next.id}` } };
      } else if (type === 'Page') {
        const list = [...((await pages(id, { kind })) || [])].sort((x, y) => (y.front_page ? 1 : 0) - (x.front_page ? 1 : 0) || String(x.title).localeCompare(String(y.title)));
        const n = around(list, (p) => p.url);
        own = n && { prev: n.prev && { name: n.prev.title, href: `${courseUrl}/pages/${n.prev.url}` }, next: n.next && { name: n.next.title, href: `${courseUrl}/pages/${n.next.url}` } };
      }
    } catch { own = null; }
    if (own && (own.prev || own.next)) return own;
    return viaModules ? none : fromModules();
  }

  // ---- grades model -------------------------------------------------------------------------------
  /** Build the grade picture: one ring per group that has graded, counted work. `added`: what-if
   *  assignments made up in the page ({ id, groupId, name, possible }, their scores in whatIf by id),
   *  counted in their group like any scored work there (its weight, its drop rules) while the what-if
   *  is on; never on Canvas, never saved. */
  /** `ownWeights` (2.98.59): the student's own percent per group, from the syllabus — when given,
   *  the course is weighted by them (whatever Canvas carries) and the total is worked out here
   *  rather than read from Canvas, which knows nothing of them. */
  function gradeModel(groupsRaw, courseInfo, whatIf, whatIfOn, dark, added = [], { ownWeights = null } = {}) {
    const own = ownWeights && typeof ownWeights === 'object' && Object.keys(ownWeights).length ? ownWeights : null;
    const weighted = !!courseInfo.weighted || !!own;
    // (2.99.154) A Canvas course is worked out by Canvas's own grade calculator's rules — the ones its Grades page's
    // What-If runs in the browser (AssignmentGroupGradeCalculator, CourseGradeCalculator): a score Canvas shows counts
    // whatever the submission's state (work handed in again keeps its grade), points on a 0-point assignment are extra
    // credit, "not graded" work never counts, the drops are its own, and a weighted total is scaled up only while the
    // weights come to less than 100%. Brightspace keeps its own reading, as before.
    const canvasCalc = !BCV.lms?.d2l;
    const rows = [];
    const groups = (groupsRaw || []).map((g) => ({ id: String(g.id), name: g.name, weight: own ? (Number(own[String(g.id)]) || 0) : (Number(g.group_weight) || 0), position: g.position, rules: g.rules || {}, assignments: g.assignments || [] }));
    for (const g of groups) {
      for (const a of g.assignments) {
        if (a.published === false) continue;
        const s = a.submission || {};
        const scoreShown = s.score !== null && s.score !== undefined && s.score !== '';
        const graded = canvasCalc
          ? scoreShown && s.workflow_state !== 'pending_review' && !s.excused && s.posted_at !== null // (a quiz still to be marked by hand, or a mark held back, is not a grade yet)
          : s.workflow_state === 'graded' && scoreShown && !s.excused && s.posted_at !== null; // (a mark the teacher holds back is not a grade yet)
        const notGraded = canvasCalc && Array.isArray(a.submission_types) && a.submission_types.length === 1 && a.submission_types[0] === 'not_graded';
        const key = String(a.id);
        const raw = whatIf?.[key];
        const hypNum = whatIfOn && raw !== undefined && raw !== '' ? Number(raw) : NaN;
        const hyp = Number.isFinite(hypNum) ? hypNum : null; // ("." or "1.2.3" typed: no score, not NaN through every ring)
        const cleared = whatIfOn && (raw === '' || (raw !== undefined && !Number.isFinite(hypNum)));
        const effective = hyp !== null ? hyp : (cleared ? null : (graded ? Number(s.score) : null));
        let badgeText = '';
        if (a.omit_from_final_grade) badgeText = 'Not counted toward final grade';
        else if (s.excused) badgeText = 'Excused';
        else if (s.missing) badgeText = 'Missing';
        else if (s.late) badgeText = 'Late';
        rows.push({
          id: key, name: a.name, group: g.name, groupId: g.id, possible: Number(a.points_possible) || 0, earned: graded ? Number(s.score) : null,
          counted: !a.omit_from_final_grade && !s.excused && !notGraded, due: a.due_at, submitted: s.submitted_at, badge: badgeText, gradingType: a.grading_type,
          grade: graded && s.grade !== null && s.grade !== undefined && a.grading_type && a.grading_type !== 'points' ? String(s.grade) : null, // (a letter, pass/fail, percent: the grade as Canvas names it)
          stats: graded && a.score_statistics ? a.score_statistics : null, // (the class's mean, high and low)
          hypothetical: hyp !== null && (!graded || hyp !== Number(s.score)), effective, url: a.html_url, graded,
        });
      }
      if (!whatIfOn) continue;
      for (const [order, x] of (added || []).entries()) {
        if (String(x.groupId) !== g.id) continue;
        const raw = whatIf?.[x.id];
        const n = raw !== undefined && raw !== '' ? Number(raw) : NaN;
        const hyp = Number.isFinite(n) ? n : null;
        rows.push({
          id: String(x.id), name: x.name, group: g.name, groupId: g.id, possible: Number(x.possible) || 0, earned: null, counted: true, due: null, submitted: null, badge: '',
          gradingType: 'points', grade: null, stats: null, hypothetical: hyp !== null, effective: hyp, url: null, graded: false, added: true, order,
        });
      }
    }
    // (what-if assignments first, the newest on top, where the student just added it; then by due date)
    rows.sort((a, b) => (a.added || b.added ? (Number(!!b.added) - Number(!!a.added)) || (b.order - a.order) : (U.parse(a.due)?.getTime() || Infinity) - (U.parse(b.due)?.getTime() || Infinity)));
    // Groups that carry weight come first (in Canvas's order), then the 0% ones.
    const ordered = [...groups].sort((a, b) => (weighted ? Number(b.weight > 0) - Number(a.weight > 0) : 0) || (a.position || 0) - (b.position || 0));
    const GROUP_COLORS = ['#0a84ff', '#5856d6', '#ff2d55', '#ff9500', '#30b0c7', '#af52de', '#ff6b22', '#c8901c'];
    // A group's rules (drop the lowest N, the highest N, never drop these) are applied the way
    // Canvas applies them: the lowest N dropped are the ones whose going leaves the group its best
    // grade, the highest N the ones whose going leaves it its worst — with the never-drop ones held
    // and counted (Kane & Kane's "Dropping Lowest Grades", which Canvas's grade calculator follows).
    // With equal points that is the lowest (highest) fractions; with points that differ it is not:
    // of 8/10, 0/1 and 50/100 Canvas drops the 50/100 (72.7%), not the 0/1 (52.7%). Without this a
    // group with a dropped zero read too low.
    const applyRules = (items, rules) => {
      const dropLow = Math.max(0, Number(rules?.drop_lowest) || 0);
      const dropHigh = Math.max(0, Number(rules?.drop_highest) || 0);
      if (!dropLow && !dropHigh) return { kept: items, dropped: [] };
      const never = new Set((rules?.never_drop || []).map(String));
      const held = items.filter((r) => never.has(String(r.id)));
      const frac = (r) => r.effective / r.possible;
      /** n of `list` kept, with `held` beside them: the set whose grade is best (or worst) — Dinkelbach's steps from the
       *  set the fractions pick, each the n with the most (least) over the grade of the last, until it holds. */
      const keep = (list, n, best) => {
        if (n >= list.length) return list;
        const pick = (by) => [...list].sort((a, b) => (best ? by(b) - by(a) : by(a) - by(b))).slice(0, n);
        let kept = pick(frac);
        for (let i = 0; i < 50 && !BCV.lms?.d2l; i++) { // (Brightspace's own drops, by fraction, as before)
          const all = [...held, ...kept];
          const q = all.reduce((s, r) => s + r.effective, 0) / (all.reduce((s, r) => s + r.possible, 0) || 1);
          const next = pick((r) => r.effective - q * r.possible);
          if (next.every((r) => kept.includes(r))) break;
          kept = next;
        }
        return kept;
      };
      const cands = items.filter((r) => !never.has(String(r.id)));
      const lowKept = keep(cands, cands.length - Math.min(dropLow, Math.max(0, cands.length - 1)), true);
      const kept = dropHigh ? keep(lowKept, lowKept.length - Math.min(dropHigh, Math.max(0, lowKept.length - 1)), false) : lowKept;
      const dropped = cands.filter((r) => !kept.includes(r));
      return { kept: items.filter((r) => !dropped.includes(r)), dropped };
    };
    // (2.99.154) Canvas's own drops, step for step as its grade calculator makes them (dropAssignments): never-drop work
    // held and counted; the lowest N then the highest N, each found by bisecting for the grade q at which the work kept
    // scores nothing over it (Kane & Kane); work with no points at all, by its score alone. Ties go by assignment id.
    const canvasDrops = (items, rules) => {
      let dropLow = Number(rules?.drop_lowest) || 0;
      let dropHigh = Number(rules?.drop_highest) || 0;
      if (!(dropLow || dropHigh)) return { kept: items, dropped: [] };
      const never = new Set((rules?.never_drop || []).map(String));
      const cannot = items.filter((r) => never.has(String(r.id)));
      const droppable = items.filter((r) => !never.has(String(r.id)));
      if (!droppable.length) return { kept: items, dropped: [] };
      dropLow = Math.min(dropLow, droppable.length - 1);
      dropHigh = dropLow + dropHigh >= droppable.length ? 0 : dropHigh;
      const keepHighest = droppable.length - dropLow;
      const keepLowest = keepHighest - dropHigh;
      const sum = (list, f) => list.reduce((s, x) => s + f(x), 0);
      const byId = (a, b) => (Number(a.id) - Number(b.id)) || (String(a.id) < String(b.id) ? -1 : String(a.id) > String(b.id) ? 1 : 0);
      let kept;
      if (droppable.some((r) => r.possible > 0)) {
        const maxTotal = Math.max(...droppable.map((r) => r.possible));
        const keepHelper = (subs, initialKeep, desc) => {
          const keepCount = Math.max(1, initialKeep);
          if (subs.length <= keepCount) return subs;
          const all = [...subs, ...cannot];
          const unpointed = all.filter((r) => r.possible === 0);
          const pointed = all.filter((r) => r.possible !== 0);
          const grades = pointed.map((r) => r.effective / r.possible).sort(); // (as Canvas sorts them: as text)
          if (!grades.length) return [...subs].sort((a, b) => (desc ? b.effective - a.effective : a.effective - b.effective) || byId(a, b)).slice(0, keepCount);
          let qHigh = unpointed.length
            ? (Math.max(sum(pointed, (r) => r.possible), sum(pointed, (r) => r.effective)) + sum(unpointed, (r) => r.effective)) / sum(pointed, (r) => r.possible)
            : Math.max(...grades);
          let qLow = grades[0];
          let qMid = (qLow + qHigh) / 2;
          const bigF = (q) => {
            const rated = subs.map((r) => [r.effective - q * r.possible, r]).sort(([x, a], [y, b]) => (desc ? y - x : x - y) || byId(a, b));
            const top = rated.slice(0, keepCount);
            return [sum(top, ([x]) => x) + sum(cannot, (r) => r.effective - q * r.possible), top.map(([, r]) => r)];
          };
          let [x, keep] = bigF(qMid);
          const threshold = 1 / (2 * keepCount * maxTotal ** 2);
          while (qHigh - qLow >= threshold) {
            if (x < 0) qHigh = qMid;
            else qLow = qMid;
            qMid = (qLow + qHigh) / 2;
            if (qMid === qHigh || qMid === qLow) break;
            [x, keep] = bigF(qMid);
          }
          return keep;
        };
        kept = keepHelper(keepHelper(droppable, keepHighest, true), keepLowest, false);
      } else {
        const sorted = [...droppable].sort((a, b) => a.effective - b.effective);
        kept = sorted.slice(Math.max(0, sorted.length - keepHighest)).slice(0, keepLowest);
      }
      const keptAll = new Set([...kept, ...cannot]);
      const dropped = items.filter((r) => !keptAll.has(r));
      return { kept: items.filter((r) => keptAll.has(r)), dropped };
    };
    const groupStats = ordered.map((g, i) => {
      // (Canvas: a 0-point assignment's points are extra credit, counted in its group's score)
      const scoredItems = rows.filter((r) => r.groupId === g.id && r.counted && (canvasCalc || r.possible > 0) && r.effective !== null);
      const { kept: items, dropped } = canvasCalc ? canvasDrops(scoredItems, g.rules) : applyRules(scoredItems, g.rules);
      for (const r of dropped) r.dropped = true;
      const omitted = rows.filter((r) => r.groupId === g.id && !r.counted).map((r) => r.name);
      const earned = items.reduce((s, r) => s + r.effective, 0);
      const possible = items.reduce((s, r) => s + r.possible, 0);
      return {
        ...g, color: GROUP_COLORS[i % GROUP_COLORS.length], graded: items.length > 0 && possible > 0, earned, possible, omitted, dropped: dropped.map((r) => r.name),
        // (2.99.33) a whole percent, half up on the decimal figure (87 of 120 is 72.5: 73, where Math.round read 72.4999…)
        pct: possible > 0 ? roundHalfUp((earned / possible) * 100, 0) : null, hypothetical: items.some((r) => r.hypothetical), zero: weighted && g.weight === 0,
        exact: possible > 0 ? (earned / possible) * 100 : null, // (the unrounded figure: what a weighted total is worked out from, as Canvas works it out)
      };
    });
    const scored = groupStats.filter((g) => g.graded);
    const round1 = (x) => roundHalfUp(x, 1); // (one decimal, as Canvas shows a total: 89.5 is not 90)
    let total = null;
    let note = '';
    if (weighted && canvasCalc) {
      // (Canvas: each group with points to count adds its fraction times its weight; the sum is scaled up to 100 only
      // while those weights come to less — weights over 100% are extra credit, never divided back down — and rounded to
      // two places, as Canvas keeps a score, before the one place shown)
      const full = scored.reduce((s, g) => s + g.weight, 0);
      const sum = scored.reduce((s, g) => s + (g.earned ? (g.earned / g.possible) * g.weight : 0), 0);
      total = full > 0 ? round1(roundHalfUp(full < 100 ? (sum * 100) / full : sum, 2)) : null;
      note = full > 0 ? (own ? 'Weighted by your own weights, across the groups with graded work.' : 'Weighted across the groups that have graded work.') : 'No weighted group has graded work yet.';
    } else if (weighted) {
      const denom = scored.reduce((s, g) => s + g.weight, 0);
      total = denom > 0 ? round1(scored.reduce((s, g) => s + g.weight * g.exact, 0) / denom) : null; // (each group's own fraction, never its whole percent: two groups at 2/3 are 66.7%, not 67%)
      note = denom > 0 ? (own ? 'Weighted by your own weights, across the groups with graded work.' : 'Weighted across the groups that have graded work.') : 'No weighted group has graded work yet.';
    } else {
      // (Canvas: every group's points, extra credit in a group with nothing else to count included)
      const from = canvasCalc ? groupStats : scored;
      const earned = from.reduce((s, g) => s + g.earned, 0);
      const possible = from.reduce((s, g) => s + g.possible, 0);
      total = possible > 0 ? round1(canvasCalc ? roundHalfUp((earned / possible) * 100, 2) : (earned / possible) * 100) : null;
      note = possible > 0 ? `${fmtPts(earned)} / ${fmtPts(possible)} pts, graded work only.` : 'Nothing graded yet.';
    }
    if (whatIfOn) note = `What-if ${note.charAt(0).toLowerCase()}${note.slice(1)}`;
    const canvasTotal = courseInfo.score !== null && courseInfo.score !== undefined ? round1(Number(courseInfo.score)) : null;
    if (!whatIfOn && own) {
      // (your own weights: the total is this one, never Canvas's, which weighs the groups its own way)
      note = total === null ? 'Nothing graded yet.' : `Weighted by your own weights, not your instructor’s${canvasTotal !== null ? ` — ${BCV.lms.name} shows ${fmtPts(canvasTotal)}%` : ''}.`;
    } else if (!whatIfOn && canvasTotal !== null) {
      total = canvasTotal;
      // (2.99.145: the letter is the big one beside the total now, not said again here — the Mac's and the iPhone's words)
      note = `${BCV.lms.name}’s total, ${weighted ? 'weighted across the groups with graded work' : 'from graded work only'}.`;
    } else if (!whatIfOn && courseInfo.hideFinal) {
      note = `${total === null ? 'Nothing graded yet. ' : ''}${BCV.lms.name} hides the total for this course${total === null ? '' : ': this one is worked out from the graded work'}.`;
    }
    // what the term would end on today, with every ungraded piece counted as zero (Canvas's "final" score; not comparable under your own weights)
    const finalScore = !whatIfOn && !own && courseInfo.finalScore !== null && courseInfo.finalScore !== undefined && !courseInfo.hideFinal ? round1(Number(courseInfo.finalScore)) : null;
    const gray = dark ? ['#8e8e93', '#7c7c82', '#6b6b71', '#5a5a60', '#96969c'] : ['#8e8e93', '#a0a0a6', '#b0b0b6', '#78787e', '#c0c0c6'];
    const colorOf = (i, color) => (whatIfOn ? gray[Math.min(i, gray.length - 1)] : color);
    // rings: outer = total, then one per group with graded work (five at most; the rest are listed, not ringed)
    const radii = [72, 56, 40, 24, 10];
    const widths = [12, 12, 12, 11, 7];
    const ringSrc = [{ id: null, pct: total, color: '#34c759', zero: false }].concat(scored.map((g) => ({ id: g.id, pct: g.pct, color: g.color, zero: g.zero })));
    const rings = ringSrc.slice(0, radii.length).map((r, i) => {
      const rad = radii[i];
      const c = 2 * Math.PI * rad;
      const pct = r.pct === null ? 0 : Math.min(r.pct, 100);
      const filled = (pct / 100) * c;
      const col = colorOf(i, r.color);
      const patternId = `bcv-stipple-${courseInfo.id}-${i}`;
      return {
        id: r.id, r: rad, w: widths[i], color: col, zero: r.zero, patternId, // (id: the group the ring is; null for the total)
        track: dark ? 'rgba(255,255,255,.1)' : 'rgba(120,120,128,.16)',
        dash: `${filled.toFixed(1)} ${(c - filled).toFixed(1)}`,
        cap: pct > 0 ? 'round' : 'butt', arc: pct > 0 ? (r.zero ? `url(#${patternId})` : col) : 'transparent',
      };
    });
    const weightText = (g) => (weighted ? (g.weight === 0 ? 'not weighted' : `${g.weight}% of grade`) : 'by points');
    const legend = scored.map((g, i) => {
      const ringed = i + 1 < radii.length;
      const bits = [`${fmtPts(g.earned)} / ${fmtPts(g.possible)} pts`];
      if (g.hypothetical) bits.push('includes what-if');
      if (g.omitted.length === 1) bits.push(`${g.omitted[0]} excluded`);
      else if (g.omitted.length > 1) bits.push(`${g.omitted.length} not counted`);
      if (g.dropped?.length) bits.push(g.dropped.length === 1 ? `${g.dropped[0]} dropped` : `${g.dropped.length} lowest dropped`);
      else if (g.rules?.drop_lowest) bits.push(`${BCV.lms.name} drops lowest ${g.rules.drop_lowest}`);
      // (2.99.143: a group past the fifth ring is simply not ringed — "legend only" said so in words nobody reads that way)
      return { id: g.id, label: g.name, detail: bits.join(' · '), weightText: weightText(g), value: g.pct === null ? '—' : `${g.pct}%`, pct: g.pct, weight: g.weight, color: colorOf(i + 1, g.color), ringed, zero: g.zero };
    });
    const ungraded = groupStats.filter((g) => !g.graded).map((g) => ({ id: g.id, name: g.name, weightText: weighted ? `${g.weight}%` : '' }));
    const bearing = groupStats.filter((g) => g.weight > 0);
    const weightBar = weighted ? bearing.map((g) => ({ id: g.id, name: g.name, weight: g.weight, graded: g.graded, color: g.graded ? (whatIfOn ? gray[0] : g.color) : null, scoreLabel: g.graded ? `${g.pct}%` : 'ungraded' })) : [];
    const zeros = weighted ? groupStats.filter((g) => g.weight === 0) : [];
    const listNames = (arr) => (arr.length <= 1 ? arr.join('') : `${arr.slice(0, -1).join(', ')} and ${arr[arr.length - 1]}`);
    const one = zeros.length === 1;
    const weightNote = zeros.length
      ? `${listNames(zeros.map((g) => g.name))} ${one ? 'carries' : 'carry'} 0% weight — ${zeros.some((g) => g.graded) ? (one ? 'it shows as a ring but never moves' : 'they show as rings but never move') : (one ? 'it never moves' : 'they never move')} the total.`
      : '';
    return {
      rows, total, weighted, own: !!own, rings, legend, ungraded, weightBar, weightNote,
      stipples: rings.filter((r) => r.zero).map((r) => ({ id: r.patternId, color: r.color })),
      center: { label: whatIfOn ? 'What-if total' : 'Total', value: total === null ? '—' : `${fmtPts(total)}%`, color: whatIfOn ? gray[0] : '#34c759', note, final: finalScore !== null && (total === null || finalScore !== total) ? `Final so far ${fmtPts(finalScore)}%${courseInfo.finalGrade ? ` · ${courseInfo.finalGrade}` : ''} — ungraded work counted as zero` : '' },
      weightSum: bearing.reduce((s, g) => s + g.weight, 0),
      weights: groups.map((g) => ({ name: g.name, pct: weighted ? `${g.weight}%` : '—', zero: weighted && g.weight === 0 })),
    };
  }
  function fmtPts(n) {
    // (2.99.33) half up on the decimal figure, as every number the apps show: 4.35 is 4.4, never the 4.3 toFixed reads
    // in the binary 4.34999…
    return Number.isInteger(n) ? String(n) : (roundHalfUp(n, 1) ?? Number(n)).toFixed(1).replace(/\.0$/, '');
  }
  /** (2.99.33) Decimal half-up rounding, whatever the binary double holds: 3.425 (held as 3.42499…) → 3.43, 81.25 →
   *  81.3, 72.5 → 73; a negative figure rounds the same way from zero (−2.5 → −3). Every figure Simpl shows goes
   *  through this (native-app.js: pctFmt, gpaFmt), so the Mac, Windows and the iPhone read one number the same. */
  function roundHalfUp(v, places = 0) {
    const n = Number(v);
    if (v === null || v === undefined || v === '' || !Number.isFinite(n)) return null;
    const m = 10 ** places;
    const x = Math.abs(n) * m;
    const r = Math.floor(x + 0.5 + 1e-9 * Math.max(1, x)) / m;
    return n < 0 ? -r : r;
  }
  /** Where a planner item stands (a To Do row, the Dashboard's list, the phone's), in the same words
   *  workStatus() uses for an assignment: [{ word, kind }] — the state first (Excused, Graded,
   *  Submitted, Late, Missing), then what is new (Feedback, Redo, New). Nothing for plain open work
   *  that is not yet due: the row's date says that. */
  function workFlags(it) {
    const out = [];
    if (!it || it.custom) return out;
    if (it.excused) out.push({ word: 'Excused', kind: 'muted' });
    else if (it.graded) out.push({ word: 'Graded', kind: 'good' });
    else if (it.submitted) out.push({ word: it.late ? 'Submitted late' : 'Submitted', kind: it.late ? 'warn' : 'good' });
    else if (it.missing) out.push({ word: 'Missing', kind: 'bad' });
    else if (it.late) out.push({ word: 'Late', kind: 'warn' });
    else if (it.isDue && it.date && it.date < now()) out.push({ word: 'Missing', kind: 'bad' });
    if (it.redo) out.push({ word: 'Redo asked', kind: 'warn' });
    else if (it.feedback) out.push({ word: 'Feedback', kind: 'info' });
    if (it.newActivity && !it.feedback) out.push({ word: 'New', kind: 'info' });
    return out;
  }
  /** Where a piece of work stands, in the words every screen and the search hub use, from its
   *  assignment and its submission: { word, kind, graded } — kind is '' | 'good' | 'warn' | 'bad' |
   *  'muted' for a badge's colour. A score counts only once the teacher has posted it (posted_at
   *  null means held back, as Canvas's own pages read it); a letter, pass/fail or percent grade is
   *  the grade itself rather than points; a lock window says Opens or Closed; past due with nothing
   *  in is Missing, as Canvas's own lists say. */
  function workStatus(a, s = a?.submission) {
    const sub = s && typeof s === 'object' ? s : {};
    const now = Date.now();
    const scored = sub.workflow_state === 'graded' && sub.score !== null && sub.score !== undefined && sub.posted_at !== null;
    const types = a?.submission_types || [];
    const gradeText = () => {
      const t = a?.grading_type;
      if (sub.grade !== null && sub.grade !== undefined && t && t !== 'points') return String(sub.grade); // letter, pass/fail, complete/incomplete, GPA scale, percent
      return `${fmtPts(sub.score)}${a?.points_possible !== null && a?.points_possible !== undefined ? `/${fmtPts(a.points_possible)}` : ''}`;
    };
    if (sub.excused) return { word: 'Excused', kind: 'muted' };
    if (scored) return { word: `${gradeText()}${sub.late ? ' · late' : ''}`, kind: 'good', graded: true, late: !!sub.late };
    if (sub.submitted_at || sub.workflow_state === 'submitted' || sub.workflow_state === 'pending_review') return sub.late ? { word: 'Submitted late', kind: 'warn' } : { word: 'Submitted', kind: 'good' };
    if (sub.missing) return { word: 'Missing', kind: 'bad' };
    if (a?.unlock_at && U.parse(a.unlock_at) > now) return { word: `Opens ${U.whenShort(U.parse(a.unlock_at))}`, kind: 'muted' };
    if (a?.lock_at && U.parse(a.lock_at) < now) return { word: 'Closed', kind: 'muted' };
    if (types.includes('not_graded')) return { word: 'Not graded', kind: 'muted' };
    if (types.includes('on_paper')) return { word: 'On paper', kind: 'muted' };
    if (types.includes('none')) return { word: 'Nothing to hand in', kind: 'muted' };
    if (a?.due_at && U.parse(a.due_at) < now) return { word: 'Missing', kind: 'bad' };
    return { word: 'Not submitted', kind: '' };
  }

  BCV.store = {
    keptAssignments, // (2.98.92)
    restoreKept, forgetKept, // (2.99.33)
    env, pref, prefNow, setPref, mergePref, updatePref, isTraining, me, account, colors, courses, favorites, cards, setFavorite, setFavorites, termSeen, termCheck, setNickname, currentTerm, dashboardView, setDashboardView, freshness, invalidateGrades,
    planner, classify, todo, todoWindow, setComplete, dismiss, restore, invalidatePlanner, plannerOverrides, createNote, createNotes, deleteNote, deleteNotes, REPEATS, repeatDates, activity, activitySummary, unreadCount, groups, group, workStatus, workFlags,
    announcementsFeed, streamSeen, markStreamSeen, setColor, history, helpLinks,
    calendarContexts, ownContexts, selectedContexts, setSelectedContexts, calendarEvents, plannerRange, appointmentGroups, reserveAppointment, cancelReservation,
    conversations, conversation, markRead, setStarred, replyTo, compose, searchRecipients, invalidateInbox,
    course, tabs, frontPage, syllabus, courseTodo, ignoreTodo, courseStream, assignments, assignment, submission, assignmentGroups, assignmentGroup, standards, standardsOf, gradingScheme, progress,
    announcements, discussions, discussion, discussionView, postEntry, markTopicRead, people, sections, courseGroups, pages, page,
    rootFolder, folderContents, folderByPath, file, courseFiles, COURSE_FILES_MAX, quizzes, quiz, quizSubmissions, quizApi, modules, moduleItemFor, markItemDone, assignmentNeighbours, itemNeighbours, gradeModel, fmtPts, roundHalfUp,
    notifications, notifState, setNotifState, notifUnread,
    homeworkTools, uploadSubmissionFile, uploadSubmissionFileFromUrl, uploadMessageFile, submitAssignment, commentOnSubmission, invalidateAssignment, quizAttemptLimit,
  };
})();
