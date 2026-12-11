/* Inbox: conversations list (with course + scope filters and search), a
 * reader with reply, and a compose form backed by the recipients search. */
(function () {
  const BCV = (self.BCV = self.BCV || {});
  const { h } = BCV.utils;
  const U = BCV.ui;
  const IC = BCV.IC;
  const store = BCV.store;

  const SCOPES = [['inbox', 'Inbox'], ['unread', 'Unread'], ['starred', 'Starred'], ['sent', 'Sent'], ['archived', 'Archived']];
  // (2.99.158) the mailboxes as the Mac's switcher draws them: a symbol each, the one shown with its name beside it
  const BOX_IC = {
    inbox: 'M3.5 13.5l2.4-7.2A2 2 0 017.8 5h8.4a2 2 0 011.9 1.3l2.4 7.2M3.5 13.5V17a2 2 0 002 2h13a2 2 0 002-2v-3.5M3.5 13.5h4.6l1.4 2.5h5l1.4-2.5h4.6',
    unread: 'M3.6 8.6A2.6 2.6 0 016.2 6h8.3M20.4 11v4.4a2.6 2.6 0 01-2.6 2.6H6.2a2.6 2.6 0 01-2.6-2.6V8.6M4.3 8.3l6.9 4.9c.5.4 1.1.4 1.6 0l3.2-2.3M19 3.5a2.5 2.5 0 110 5 2.5 2.5 0 010-5z',
    starred: 'M12 3.5l2.6 5.6 6.1.7-4.5 4.2 1.2 6-5.4-3-5.4 3 1.2-6L3.3 9.8l6.1-.7z',
    sent: 'M21 3L10 14M21 3l-7 18-4-7-7-4z',
    archived: 'M3.5 5h17v4h-17zM5 9v9.5A1.5 1.5 0 006.5 20h11a1.5 1.5 0 001.5-1.5V9M10 13h4',
  };
  const CLIP = 'M21.4 11.05l-9.19 9.19a6 6 0 01-8.49-8.49l9.19-9.19a4 4 0 015.66 5.66l-9.2 9.19a2 2 0 01-2.83-2.83l8.49-8.48'; // a paperclip: the conversation carries a file or a recording
  /** A recording left in a message (Canvas's media comment): the player, and the file itself for another one. */
  function mediaBlock(mc) {
    if (!mc || !mc.url) return null;
    const video = /^video/.test(mc.media_type || mc.content_type || '');
    return U.el('bcv-reader__media', [
      h(video ? 'video' : 'audio', { class: 'bcv-reader__player', controls: true, preload: 'none', src: mc.url }),
      h('a', { href: mc.url, target: '_blank', rel: 'noopener', class: 'bcv-chip', text: mc.display_name || (video ? 'Video comment' : 'Audio comment') }),
    ]);
  }

  async function render(ctx) {
    const { app } = ctx;
    const screen = U.el('bcv-screen bcv-screen--inbox');
    let scope = 'inbox';
    let courseFilter = null; // context code
    let query = '';
    let selectedId = ctx.route.params.get('id');
    // "Message" on a person (the search hub, a People row): the compose form, with them in To
    const toId = ctx.route.params.get('to');
    const toName = ctx.route.params.get('to_name') || '';
    let mode = toId ? 'compose' : selectedId ? 'read' : 'empty'; // empty | read | compose
    // (2.99.158) as the Mac's Inbox: no page heading — at the left, the mailboxes as symbols, the filter, the course and
    // New Message over the conversations; at the right, the one chosen, its reply bar at the foot
    const boxes = h('div', { class: 'bcv-mbox', role: 'tablist', 'aria-label': 'Mailboxes' });
    const drawBoxes = () => boxes.replaceChildren(...SCOPES.map(([k, l]) => h('button', {
      type: 'button', role: 'tab', class: `bcv-mbox__b ${scope === k ? 'is-on' : ''}`, 'aria-selected': String(scope === k), 'aria-label': l, title: l,
      onclick: () => { if (scope === k) return; scope = k; drawBoxes(); load(); },
    }, [U.svg(BOX_IC[k], { size: 16, stroke: 'currentColor', width: 1.8, fill: k === 'starred' && scope === k ? 'currentColor' : 'none' }), scope === k ? h('span', { class: 'bcv-mbox__l', text: l }) : null])));
    drawBoxes();
    const coursePill = h('button', { type: 'button', class: 'bcv-inbox__iconbtn bcv-inbox__course', title: 'All Courses', 'aria-label': 'Course: All Courses', onclick: (e) => courseMenu(e.currentTarget) }, U.svg(IC.filter, { size: 15, stroke: 'currentColor', width: 1.8 }));
    const composeBtn = h('button', { type: 'button', class: 'bcv-inbox__iconbtn bcv-inbox__compose', title: 'New Message', 'aria-label': 'New Message', onclick: () => { mode = 'compose'; drawReader(); } }, U.svg(IC.compose, { size: 15, stroke: 'currentColor', width: 1.8 }));
    const listCol = U.el('bcv-inbox__list');
    const reader = U.el('bcv-inbox__reader');
    const side = U.el('bcv-inbox__side', [
      U.el('bcv-inbox__top', [boxes, composeBtn]),
      U.el('bcv-inbox__find', [U.search('Filter conversations', (q) => { query = q.toLowerCase(); drawList(); }, 'bcv-inbox__filter'), coursePill]),
      listCol,
    ]);
    screen.append(U.el('bcv-inbox2', [side, reader]));
    listCol.append(U.loading());
    const courses = await store.courses().catch(() => []);
    const courseMap = new Map(courses.map((c) => [c.id, c]));
    const dark = app.isDark();
    const courseOfCode = (code) => (code && /^course_/.test(code) ? courseMap.get(code.slice(7)) : null) || null;
    /** The course a conversation belongs to, as a pill in its colour (Canvas's context_name when the course is not one of yours). */
    const courseTag = (c) => {
      const course = courseOfCode(c.context_code);
      const name = course?.name || c.context_name;
      if (!name) return null;
      void dark;
      // (2.99.158) the course as the Mac's rows say it: a dot of its colour and its name
      return h('div', { class: 'bcv-msg__cline' }, [h('span', { class: 'bcv-msg__cdot', style: { background: course?.color || '#8e8e93' } }), h('span', { class: 'bcv-msg__course bcv-ellip', text: name })]);
    };
    const hasFiles = (c) => (c.properties || []).some((p) => p === 'attachments' || p === 'media_objects');
    let convs = null;

    function courseMenu(anchor) {
      U.menu(anchor, [{ label: 'All Courses', active: !courseFilter, onSelect: () => setCourse(null) }, ...courses.filter((c) => c.state !== 'past').map((c) => ({ label: c.name, sub: c.term, color: c.color, active: courseFilter === `course_${c.id}`, onSelect: () => setCourse(`course_${c.id}`, c.name) }))]);
    }
    function setCourse(code, name) {
      courseFilter = code;
      coursePill.title = name || 'All Courses';
      coursePill.setAttribute('aria-label', `Course: ${name || 'All Courses'}`);
      coursePill.classList.toggle('is-on', !!code);
      load();
    }

    let loadSeq = 0; // (a scope switched twice: the list asked for last is the one painted)
    async function load({ force = false } = {}) {
      const seq = ++loadSeq;
      const got = await store.conversations({ scope, filter: courseFilter, force }).catch(() => null);
      if (!ctx.alive() || seq !== loadSeq) return;
      convs = got;
      drawList();
      drawReader();
    }

    // who a conversation is with: everyone in it but yourself
    const me = String(store.env?.()?.current_user_id || '');
    const names = (c) => (c.participants || []).filter((p) => !me || String(p.id) !== me).map((p) => p.name).join(', ') || (c.participants || []).map((p) => p.name).join(', ');

    function drawList() {
      if (!convs) {
        listCol.replaceChildren(U.errorBox('Your inbox could not be loaded.'));
        return;
      }
      const list = convs.filter((c) => !query || `${c.subject || ''} ${names(c)} ${c.last_message || ''}`.toLowerCase().includes(query));
      if (!list.length) {
        listCol.replaceChildren(U.text('bcv-inbox__none', query ? 'No messages match your filter.' : 'No messages here.'));
        return;
      }
      // (2.99.47) one list, as the Mac's mailbox: each row says its own date, so no day headings between them
      listCol.replaceChildren(U.el('bcv-inbox__mail', list.map(convRow)));
    }

    /** (2.99.47) The sender's photo, or, where Canvas has none, their initials on a colour of their own (the same name, the
     *  same colour), as the Mac's mailbox draws them. */
    function face(url, name) {
      const real = url && !/avatar-50|no_pic|dotted_pic|messages\/avatar-/.test(url);
      if (real) return U.avatar(url, name, 38);
      const words = String(name).split(/[\s,]+/).filter(Boolean);
      const initials = ((words[0]?.[0] || '') + (words.length > 1 ? words[words.length - 1][0] : '')).toUpperCase() || '?';
      const HUES = ['#34c759', '#ff3b30', '#0a84ff', '#ff9500', '#af52de', '#30b0c7', '#5856d6', '#ff2d55'];
      let n = 0;
      for (const ch of String(name)) n = (n * 31 + ch.charCodeAt(0)) >>> 0;
      return h('span', { class: 'bcv-tile--38 bcv-msg__face', style: { background: HUES[n % HUES.length] }, 'aria-hidden': 'true', text: initials });
    }
    function convRow(c) {
      const unread = c.workflow_state === 'unread';
      const starBtn = h('button', { type: 'button', class: `bcv-ccard__star bcv-msg__star ${c.starred ? 'is-on' : ''}`, style: { flex: 'none' }, title: c.starred ? 'Unstar' : 'Star', 'aria-label': c.starred ? 'Unstar' : 'Star', onclick: async (e) => {
        e.stopPropagation();
        try {
          await store.setStarred(c.id, !c.starred);
          c.starred = !c.starred;
          drawList();
        } catch (err) {
          U.toast(`Could not update: ${err.message}`, { error: true });
        }
      } }, c.starred ? U.svg(IC.star, { size: 16, fill: '#ff9500' }) : U.svg(IC.star, { size: 16, stroke: 'var(--bcv-ink3)', width: 1.7, cap: 'butt' }));
      // who, how many messages, a paperclip when one carries a file or a recording, and when the
      // last one came (a time today, a weekday this week, else the date)
      return U.row([
        U.dot(unread ? '#0a84ff' : 'transparent', 'bcv-dot--9 bcv-msg__dot'),
        face(c.avatar_url, names(c) || 'Conversation'), // (2.99.47) who it is with, as the Mac's rows show them
        U.el('bcv-row__body', [
          U.el('bcv-row__head', [
            U.text('bcv-msg__from bcv-ellip', names(c) || 'Conversation', 'span'),
            c.message_count > 1 ? h('span', { class: 'bcv-msg__count', title: U.plural(c.message_count, 'message'), text: String(c.message_count) }) : null,
            hasFiles(c) ? h('span', { class: 'bcv-msg__clip', title: 'Has an attachment' }, U.svg(CLIP, { size: 12, stroke: 'var(--bcv-ink3)', width: 2 })) : null,
            starBtn, // (2.99.158: by the date, as the Mac's — shown when starred, or under the pointer)
            U.text('bcv-row__when', U.whenShort(c.last_message_at), 'span'),
          ]),
          U.text('bcv-msg__subject bcv-pretty', c.subject || '(no subject)'),
          U.text('bcv-msg__preview bcv-pretty', (c.last_message || '').replace(/\s+/g, ' ').slice(0, 140)),
          courseTag(c),
        ]),
      ], { mod: `bcv-row--p15 bcv-row--top ${String(c.id) === String(selectedId) ? 'is-selected' : ''}`, onClick: () => open(c) });
    }

    async function open(c) {
      selectedId = String(c.id);
      mode = 'read';
      history.replaceState(BCV.app?.navState?.(false) || { bcv: true }, '', `/conversations?id=${c.id}`);
      drawList();
      drawReader();
      if (c.workflow_state === 'unread') {
        c.workflow_state = 'read';
        store.markRead(c.id).then(() => app.refreshCounts()).catch(() => {});
      }
    }

    async function drawReader() {
      if (mode === 'compose') {
        reader.replaceChildren(composeForm());
        return;
      }
      if (mode !== 'read' || !selectedId) {
        reader.className = 'bcv-inbox__reader bcv-inbox__reader--empty';
        reader.replaceChildren(U.text('bcv-inbox__empty-title', 'No conversation selected'), U.text('bcv-inbox__empty-sub', 'Pick a message on the left to read it, or compose a new one to a course, teacher, or classmate.'));
        return;
      }
      reader.className = 'bcv-inbox__reader bcv-reader';
      reader.replaceChildren(U.loading());
      const wanted = selectedId; // (two rows pressed in a row: the one pressed last is the one read)
      const conv = await store.conversation(selectedId).catch(() => null);
      if (!ctx.alive() || mode !== 'read' || selectedId !== wanted) return;
      if (!conv) {
        reader.replaceChildren(U.errorBox('This conversation could not be loaded.'));
        return;
      }
      const pmap = new Map((conv.participants || []).map((p) => [String(p.id), p]));
      const course = conv.context_code?.startsWith('course_') ? courseMap.get(conv.context_code.slice(7)) : null;
      // (2.99.158) the reply bar at the pane's foot, as the Mac's: one line that grows as it is written, Send beside it
      const others = (conv.participants || []).filter((p) => !me || String(p.id) !== me);
      const replyBox = h('textarea', { class: 'bcv-textarea bcv-replybar__in', placeholder: `Reply to ${others[0]?.name || 'everyone'}${others.length > 1 ? ` and ${U.plural(others.length - 1, 'other')}` : ''}`, rows: 1, 'aria-label': 'Reply',
        oninput: () => { replyBox.style.height = 'auto'; replyBox.style.height = `${Math.min(160, replyBox.scrollHeight)}px`; },
        onkeydown: (e) => { if (e.key === 'Enter' && (e.metaKey || e.ctrlKey)) { e.preventDefault(); sendBtn.click(); } } });
      const sendBtn = U.btn('Send', { kind: 'primary', icon: IC.send, iconColor: '#fff', onClick: async () => {
        const text = replyBox.value.trim();
        if (!text) return;
        sendBtn.disabled = true;
        try {
          await store.replyTo(conv.id, text);
          replyBox.value = '';
          U.toast('Reply sent');
          load({ force: true });
        } catch (e) {
          U.toast(`Could not send: ${e.message}`, { error: true });
        } finally {
          sendBtn.disabled = false;
        }
      } });
      reader.classList.add('is-loaded'); // (the conversation fades in over the loading rows, rather than snapping in: app.css)
      reader.replaceChildren(
        // (2.99.158) as the Mac's: the subject large, its star at the right, who it is with and its course under it
        U.el('bcv-reader__head', [
          h('div', { style: { flex: '1', minWidth: '0' } }, [
            U.text('bcv-reader__subject bcv-pretty', conv.subject || '(no subject)'),
            U.el('bcv-reader__meta', [
              h('div', { class: 'bcv-reader__mline' }, [U.svg(IC.people, { size: 14, stroke: 'currentColor', width: 1.7 }), h('span', { class: 'bcv-ellip', text: (others.length ? others : conv.participants || []).map((p) => p.name).join(', ') })]),
              conv.context_name || course?.name ? h('div', { class: 'bcv-reader__mline' }, [U.svg(IC.book, { size: 14, stroke: 'currentColor', width: 1.7 }), h('span', { class: 'bcv-ellip', text: conv.context_name || course?.name })]) : null,
            ]),
          ]),
          h('button', { type: 'button', class: `bcv-reader__star ${conv.starred ? 'is-on' : ''}`, title: conv.starred ? 'Unstar' : 'Star', 'aria-label': conv.starred ? 'Unstar' : 'Star', onclick: async (e) => {
            const btn = e.currentTarget;
            const on = !btn.classList.contains('is-on');
            try {
              await store.setStarred(conv.id, on);
              btn.classList.toggle('is-on', on);
              btn.title = on ? 'Unstar' : 'Star';
              const row = (convs || []).find((x) => String(x.id) === String(conv.id));
              if (row) { row.starred = on; drawList(); }
            } catch (err) { U.toast(`Could not update: ${err.message}`, { error: true }); }
          } }, U.svg(IC.star, { size: 17, stroke: 'currentColor', width: 1.7 })),
        ]),
        U.el('bcv-reader__msgs', (conv.messages || []).map((m) => {
          const author = pmap.get(String(m.author_id));
          const nameOf = (id) => pmap.get(String(id))?.name || 'Unknown';
          return U.el('bcv-reader__msg', [
            face(author?.avatar_url, author?.name || 'Unknown'),
            h('div', { style: { flex: '1', minWidth: '0' } }, [
              U.el('bcv-row__head', [U.text('bcv-reader__author', author?.name || 'Unknown', 'span'), h('span', { class: 'bcv-ml-auto' }), U.text('bcv-reader__date', U.fmtAtUpper(m.created_at), 'span')]),
              m.body ? U.text('bcv-reader__body', m.body) : null,
              mediaBlock(m.media_comment), // a recording left instead of (or as well as) words
              ...(m.attachments || []).map((att) => h('a', { href: att.url, target: '_blank', rel: 'noopener', class: 'bcv-chip', style: { marginTop: '8px' }, text: att.display_name || att.filename })),
              // a message forwarded along with this one: quoted under it, with its own author and time
              ...(m.forwarded_messages || []).map((f) => U.el('bcv-reader__fwd', [
                U.el('bcv-row__head', [U.text('bcv-reader__author', `Forwarded · ${nameOf(f.author_id)}`, 'span'), U.text('bcv-reader__date', U.fmtAtUpper(f.created_at), 'span')]),
                f.body ? U.text('bcv-reader__body', f.body) : null,
                mediaBlock(f.media_comment),
                ...(f.attachments || []).map((att) => h('a', { href: att.url, target: '_blank', rel: 'noopener', class: 'bcv-chip', style: { marginTop: '8px' }, text: att.display_name || att.filename })),
              ])),
            ]),
          ]);
        })),
        U.el('bcv-reader__reply bcv-replybar', [replyBox, sendBtn]),
      );
    }

    function composeForm() {
      let recipients = toId ? [{ id: String(toId), name: toName || 'Recipient' }] : [];
      let contextCode = courseFilter;
      const chipsWrap = U.el('bcv-recips');
      const input = h('input', { type: 'text', placeholder: 'Type a name…', 'aria-label': 'To' });
      // a menu's look, not its class: closeMenus() (Escape, another menu) removes every .bcv-menu, and this box has to stay for the next search
      const results = U.el('bcv-menu bcv-recips__results', null, { style: { display: 'none', position: 'absolute', left: '0', right: '0', top: '100%', marginTop: '4px' }, dataset: { keep: '1' } });
      const anchor = U.el('bcv-anchor', [chipsWrap, results]);
      const courseSel = h('select', { class: 'bcv-select' }, [h('option', { value: '', text: 'No course (direct message)' }), ...courses.filter((c) => c.state !== 'past').map((c) => h('option', { value: `course_${c.id}`, text: c.name, selected: contextCode === `course_${c.id}` || null }))]);
      courseSel.addEventListener('change', () => { contextCode = courseSel.value || null; });
      const subject = h('input', { class: 'bcv-input', type: 'text', placeholder: 'Subject' });
      const bodyBox = h('textarea', { class: 'bcv-textarea', placeholder: 'Message', rows: 6 });
      let timer = null;
      const drawChips = () => {
        chipsWrap.replaceChildren(...recipients.map((r) => h('span', { class: 'bcv-recip' }, [r.name, h('button', { type: 'button', 'aria-label': `Remove ${r.name}`, onclick: () => { recipients = recipients.filter((x) => x !== r); drawChips(); } }, U.svg(IC.close, { size: 10, stroke: 'var(--bcv-ink3)', width: 2.2 }))])), input);
      };
      input.addEventListener('input', () => {
        clearTimeout(timer);
        const q = input.value.trim();
        if (!q) {
          results.style.display = 'none';
          return;
        }
        timer = setTimeout(async () => {
          const found = await store.searchRecipients(q, contextCode).catch(() => []);
          if (input.value.trim() !== q) return; // (typed on since: a shorter search's answer is not the list)
          // a person's row says which of your courses you share (Canvas's common_courses); a course
          // or a group's, how many people it reaches
          const shared = (r) => Object.keys(r.common_courses || {}).map((id) => courseMap.get(String(id))?.name).filter(Boolean).join(', ');
          results.replaceChildren(...(found || []).slice(0, 12).map((r) => h('button', { type: 'button', class: 'bcv-menu__item', onclick: () => {
            if (!recipients.some((x) => x.id === String(r.id))) recipients.push({ id: String(r.id), name: r.name });
            input.value = '';
            results.style.display = 'none';
            drawChips();
            input.focus();
          } }, [h('span', { class: 'bcv-ellip', text: r.name }), r.user_count ? U.text('bcv-menu__sub', `${r.user_count} people`, 'span') : shared(r) ? U.text('bcv-menu__sub bcv-ellip', shared(r), 'span') : null])));
          results.style.display = found?.length ? '' : 'none';
        }, 250);
      });
      drawChips();
      const sendBtn = U.btn('Send', { kind: 'primary', icon: IC.send, iconColor: '#fff', onClick: async () => {
        if (!recipients.length) return U.toast('Add at least one recipient.', { error: true });
        if (!bodyBox.value.trim()) return U.toast('Write a message first.', { error: true });
        sendBtn.disabled = true;
        try {
          await store.compose({ recipients: recipients.map((r) => r.id), subject: subject.value.trim(), body: bodyBox.value.trim(), contextCode });
          U.toast('Message sent');
          mode = 'empty';
          load({ force: true });
        } catch (e) {
          U.toast(`Could not send: ${e.message}`, { error: true });
          sendBtn.disabled = false;
        }
      } });
      return U.el('bcv-compose', [
        U.el('bcv-row__head', [U.text('bcv-compose__title', 'New message'), h('span', { class: 'bcv-ml-auto' }), U.iconbtn(IC.close, { title: 'Cancel', onClick: () => { mode = selectedId ? 'read' : 'empty'; drawReader(); } })]),
        U.el('bcv-field', [U.text('bcv-field__label', 'To'), anchor]),
        U.el('bcv-field', [U.text('bcv-field__label', 'Course'), courseSel]),
        U.el('bcv-field', [U.text('bcv-field__label', 'Subject'), subject]),
        U.el('bcv-field', [U.text('bcv-field__label', 'Message'), bodyBox]),
        h('div', { style: { display: 'flex', justifyContent: 'flex-end', gap: '8px' } }, [U.btn('Cancel', { onClick: () => { mode = selectedId ? 'read' : 'empty'; drawReader(); } }), sendBtn]),
      ]);
    }


    await load();
    return screen;
  }

  /** What the screen asks for first (the course list for the pill, the inbox itself), so a press
   *  on Inbox lands from the memo. */
  const prefetch = () => Promise.all([store.courses().catch(() => {}), store.conversations().catch(() => {})]);

  BCV.screens.inbox = { render, prefetch };
})();
