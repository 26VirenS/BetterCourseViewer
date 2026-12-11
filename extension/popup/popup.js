/* Toolbar popup: skin + appearance switches, enable-on-this-site. Before the guided setup has run
 * it is nothing but a Set up button, which asks for the site (from the click) and opens the setup
 * over the Canvas page in the current tab. */
(async function () {
  const BCV = self.BCV;
  const api = BCV.api;
  try {
    document.getElementById('version').textContent = `v${api.runtime.getManifest().version}`;
  } catch {
    /* ignore */
  }
  const S = BCV.settings;
  const $ = (id) => document.getElementById(id);

  // Promise-only messaging (Safari rejects callback arguments on these APIs).
  const send = (msg) => new Promise((resolve) => {
    try {
      const p = api.runtime.sendMessage(msg);
      if (p && typeof p.then === 'function') p.then(resolve, () => resolve(null));
      else resolve(p ?? null);
    } catch {
      resolve(null);
    }
  });

  const setupDone = async () => {
    try {
      const flag = await api.storage.local.get('setup:done');
      return !!(flag && flag['setup:done']); // written only by the setup card's last step
    } catch {
      return true; // storage unreadable: never hide the switches over it
    }
  };

  let settings = await S.get();
  const bind = () => {
    $('skin').checked = S.lookOn(settings); // (a turn-off for a while whose time has come reads as on)
    $('darkMode').value = settings.appearance.darkMode;
    $('sidebar').value = settings.appearance.sidebar === 'one' ? 'one' : 'two'; // (not chosen yet: two, as the pages draw it)
    $('awayRefresh').checked = !!settings.appearance.awayRefresh;
  };
  bind();
  // Saving is not enough on its own: a content script cannot count on hearing a storage change (in
  // Safari it often never fires for one written here), so the background is asked to hand the new
  // settings to the open tabs. Without this the look switch left the page it was pressed for
  // exactly as it was until it was reloaded by hand.
  const push = () => api.runtime.sendMessage({ type: 'pushSettings' }).catch(() => {});
  const saveAppearance = async (patch) => { await S.update(patch); await push(); };
  // the saved look, for every page: off here is the lock on the switch at the top right of a page
  $('skin').addEventListener('change', (e) => saveAppearance(S.lookPatch(e.target.checked))); // (off here is until turned on again)
  $('darkMode').addEventListener('change', (e) => saveAppearance({ appearance: { darkMode: e.target.value } }));
  $('sidebar').addEventListener('change', (e) => saveAppearance({ appearance: { sidebar: e.target.value } }));
  $('awayRefresh').addEventListener('change', (e) => saveAppearance({ appearance: { awayRefresh: e.target.checked } }));
  S.onChange((s) => {
    settings = s;
    bind();
  });

  const openOptions = (e) => {
    e?.preventDefault();
    send({ type: 'openOptions' });
    window.close();
  };
  $('open-settings').addEventListener('click', openOptions);
  $('foot-settings').addEventListener('click', openOptions);

  // (2.99.158) Updates: this version, its channel and how the last check went — the Mac app's word on them, where there
  // is one (its Updater: background.js appUpdates) — What's New, and Check for Updates (the app reads its feed)
  const version = (() => { try { return api.runtime.getManifest().version; } catch { return ''; } })();
  const at = (t) => (t ? new Date(t * 1000).toLocaleTimeString(undefined, { hour: 'numeric', minute: '2-digit' }) : '');
  const paintUpd = (r) => {
    const u = r?.update || null;
    $('upd-title').textContent = `Version ${version}`;
    $('upd-beta').hidden = !u?.beta;
    $('check-upd').hidden = !r?.app;
    const sub = !r?.app ? 'Updates install by themselves.'
      : !u ? 'Open the Simpl Courses app once to check.'
      : u.state === 'checking' ? 'Checking…'
      : u.state === 'available' ? `Version ${u.available}${u.availableBeta ? ' beta' : ''} is ready.`
      : u.state === 'downloading' ? `Downloading… ${Math.round((u.progress || 0) * 100)}%`
      : u.state === 'installing' ? 'Installing…'
      : u.state === 'failed' ? (u.message || 'The last check did not go through.')
      : u.checked ? `Up to date · checked ${at(u.checked)}` : 'Up to date.';
    $('upd-sub').textContent = sub;
    $('check-upd').textContent = u?.state === 'available' ? 'Update Now' : 'Check for Updates';
  };
  paintUpd(null);
  send({ type: 'appUpdates' }).then(paintUpd);
  $('check-upd').addEventListener('click', async () => {
    $('check-upd').disabled = true;
    $('upd-sub').textContent = 'Checking…';
    await send({ type: 'checkAppUpdates' });
    window.close(); // (the app's window comes up with what it found)
  });
  $('whats-new').addEventListener('click', async () => {
    // What's new over a Canvas page: this tab when it is one Simpl runs on, else the school last used, in a new tab
    let where = null;
    try {
      const [t] = await api.tabs.query({ active: true, currentWindow: true });
      const u = t?.url ? new URL(t.url) : null;
      if (u && /^https?:$/.test(u.protocol) && (S.builtInHost?.(u.hostname) || (settings.domains || []).includes(u.origin))) where = { tab: t, url: u };
    } catch { /* none */ }
    if (where) {
      where.url.searchParams.set('bcv', 'whatsnew');
      await api.tabs.update(where.tab.id, { url: where.url.href }).catch(() => {});
    } else {
      const last = (await api.storage.local.get('site:last').catch(() => ({})))?.['site:last'];
      const host = last?.host || (settings.domains || [])[0]?.replace(/^https?:\/\//, '') || '';
      if (host) await api.tabs.create({ url: `https://${host}/?bcv=whatsnew` }).catch(() => {});
    }
    window.close();
  });

  // which tab are we on?
  let tab = null;
  try {
    const tabs = await api.tabs.query({ active: true, currentWindow: true });
    tab = tabs?.[0] || null;
  } catch {
    /* ignore */
  }
  const url = tab?.url ? new URL(tab.url) : null;
  const onWeb = !!url && /^https?:$/.test(url.protocol);
  const origin = onWeb ? url.origin : '';
  const builtIn = onWeb && !!self.BCV?.settings?.builtInHost(url.hostname);
  // a site on the list is not a site allowed: the Mac app can add one, and Safari still has to be
  // asked for it here, from a press — so the browser's own word is taken first, the list as a fallback
  const saved = onWeb && (settings.domains || []).includes(origin);
  let granted = builtIn;
  if (onWeb && !granted) {
    try {
      granted = await api.permissions.contains({ origins: [`${origin}/*`] });
    } catch {
      granted = saved;
    }
  }

  /** Permission for this site (from the click), its scripts registered, then the setup over the page. */
  const askSite = async (msg, next) => {
    if (!granted) {
      msg.textContent = 'Asking for permission…';
      // Chrome closes this popup when its permission dialog opens, so the background finishes the
      // job from this note once the permission lands (see continuePending in background.js). The
      // note is written without waiting on purpose: permissions.request() has to be called while
      // the press is still the browser's idea of a user gesture, and awaiting anything first loses
      // it — Safari then refuses with "Must be called during a user gesture".
      api.storage.local.set({ 'setup:pending': { origin, tabId: tab?.id ?? null, next, at: Date.now() } }).catch(() => {});
      let ok = false;
      try {
        ok = await api.permissions.request({ origins: [`${origin}/*`] });
      } catch (e) {
        await api.storage.local.remove('setup:pending').catch(() => {});
        msg.textContent = `Permission request failed: ${e?.message || e}`;
        return false;
      }
      await api.storage.local.remove('setup:pending').catch(() => {}); // still here: this popup finishes it
      if (!ok) {
        msg.textContent = 'Permission was not granted. Simpl Courses can only run on a site you allow.';
        return false;
      }
      granted = true;
    }
    if (!builtIn) {
      const r = await send({ type: 'registerDomain', origin });
      if (r && r.ok === false) {
        msg.textContent = r.message || 'Could not enable this site.';
        return false;
      }
    }
    return true;
  };
  /** Does this tab answer like Canvas, signed in? Only a definite "no" stops the setup. */
  const canvasHere = async (msg) => {
    msg.textContent = 'Checking Canvas…';
    let r;
    try {
      r = await fetch(`${origin}/api/v1/users/self`, { credentials: 'include', headers: { Accept: 'application/json' } });
    } catch {
      return true; // unreachable from here (Safari keeps some fetches to the page): let the page decide
    }
    if (r.status === 401 || r.status === 403) {
      msg.textContent = 'Sign in to Canvas on this tab first, then press Set up again.';
      return false;
    }
    if (!r.ok) {
      msg.textContent = 'This does not look like a Canvas page. Open your Canvas courses page and try again.';
      return false;
    }
    try {
      JSON.parse((await r.text()).replace(/^while\(1\);/, ''));
    } catch {
      msg.textContent = 'This does not look like a Canvas page. Open your Canvas courses page and try again.';
      return false;
    }
    return true;
  };
  /** The guided setup over the Canvas page in this tab (the interface on), else the page that says how. */
  const openSetup = async (msg) => {
    msg.hidden = false;
    if (!onWeb) {
      msg.textContent = 'Open your Canvas courses page first, then press Set up.';
      return;
    }
    if (!(await askSite(msg, 'setup'))) return;
    if (!(await canvasHere(msg))) return;
    msg.textContent = 'Opening the setup…';
    await S.update(S.lookPatch(true));
    try {
      await api.tabs.update(tab.id, { url: `${origin}/?bcv=setup` });
    } catch {
      msg.textContent = 'The tab could not be opened. Add ?bcv=setup to your Canvas address to start.';
      return;
    }
    setTimeout(() => window.close(), 300);
  };
  $('start-setup').addEventListener('click', () => openSetup($('setup-msg')));
  $('foot-setup').addEventListener('click', async (e) => {
    e.preventDefault();
    if (onWeb && granted) {
      await openSetup($('foot-msg'));
      return;
    }
    try {
      await api.tabs.create({ url: api.runtime.getURL('setup/setup.html') });
    } catch {
      /* ignore */
    }
    window.close();
  });

  const status = $('status');
  // Until the guided setup has been finished the popup shows nothing but the
  // Set up button.
  if (!(await setupDone())) {
    document.body.classList.add('is-fresh');
    status.textContent = onWeb ? `Not set up yet · ${url.hostname}` : 'Not set up yet';
    $('setup-card').hidden = false;
    $('setup-hint').textContent = onWeb ? (granted ? 'Already allowed on this site: Set up runs right here, over this page.' : 'Set up asks to run on this site, then continues here.') : 'Open your Canvas courses page first.';
    return;
  }


  // (2.99.141) Allow on every site: the one press that lets Simpl's bar follow a tool to its own site.
  // A page cannot ask the browser for that — only this panel can — so a Canvas page about to open its
  // first tool points here (content/app/exttool.js's card); the button is here whenever every site has
  // not been allowed, and first, marked, while that page is waiting on it.
  const offerAll = async () => {
    let all = true;
    try { all = await api.permissions.contains({ origins: ['*://*/*'] }); } catch { all = true; } // (a browser that cannot say: nothing to offer)
    if (all) return;
    let asked = null;
    try { asked = (await api.storage.local.get('allsites:ask'))['allsites:ask'] || null; } catch { /* not marked, then */ }
    const fresh = !!asked && Date.now() - (asked.at || 0) < 30 * 60 * 1000;
    $('allsites-card').hidden = false;
    $('allsites-card').classList.toggle('is-asked', fresh);
    $('allsites-asked').hidden = !fresh;
  };
  $('allow-all').addEventListener('click', async () => {
    const msg = $('allsites-msg');
    msg.textContent = 'Asking for permission…';
    // straight from the press, nothing awaited first: Safari takes the request only while the press is
    // still a user gesture. Chrome closes this panel as its dialog opens: the background finishes from
    // the browser's word (continuePending), and the page's card sees it and opens the tool.
    let ok = false;
    try {
      ok = await api.permissions.request({ origins: ['*://*/*'] });
    } catch (e) {
      msg.textContent = `The browser did not ask (${e?.message || e}).`;
      return;
    }
    if (!ok) {
      msg.textContent = 'Not allowed. Tools still open, without Simpl’s bar on their own sites.';
      return;
    }
    await send({ type: 'allSitesAllowed' });
    $('allow-all').disabled = true;
    msg.textContent = 'Allowed. Simpl’s bar follows your tools to any site now.';
    setTimeout(() => window.close(), 1200);
  });

  if (!onWeb) {
    status.textContent = 'Open a Canvas page to use it.';
    await offerAll();
    return;
  }
  // A tool's own tab (opened from the interface, the bar over it). Where the browser has not let the
  // extension onto the tool's site, nothing of ours runs there and the bar is gone with the pinned
  // tools; the one thing that brings them back is the site being allowed — from a press here.
  const toolHere = (await send({ type: 'toolTabOf', tabId: tab?.id }))?.tool || null;
  if (!toolHere) await offerAll(); // (a tool's own tab has its own every-site press, in its card)
  if (toolHere) {
    status.textContent = `A tool’s tab · ${toolHere.title || url.hostname}`;
    if (granted) {
      if (toolHere.barOff) send({ type: 'toolSite', origin, tabId: tab.id }); // allowed since, and no bar yet: put it in now
      return;
    }
    $('tool-card').hidden = false;
    $('tool-host').textContent = url.hostname;
    $('tool-host2').textContent = url.hostname;
    // the two presses: this site alone, or every site — for a tool that moves between sites (a sign-in
    // through another, an app on another address), so the bar follows wherever it goes, for good
    const keep = async (all) => {
      const msg = $('tool-msg');
      msg.textContent = 'Asking for permission…';
      // Chrome closes this popup when its permission dialog opens: the background finishes from this
      // note (continuePending). Written without waiting, and nothing awaited before the request —
      // Safari only takes it while the press is still a user gesture.
      api.storage.local.set({ 'tool:pending': { origin, tabId: tab?.id ?? null, at: Date.now(), all } }).catch(() => {});
      let ok = false;
      try {
        ok = await api.permissions.request({ origins: [all ? '*://*/*' : `${origin}/*`] });
      } catch (e) {
        await api.storage.local.remove('tool:pending').catch(() => {});
        msg.textContent = `Permission request failed: ${e?.message || e}`;
        return;
      }
      await api.storage.local.remove('tool:pending').catch(() => {}); // still here: this popup finishes it
      if (!ok) {
        msg.textContent = all ? 'Not allowed. Simpl’s bar stays off on sites it has not been allowed on.' : 'Not allowed. Simpl’s bar stays off on this site.';
        return;
      }
      const r = await send({ type: 'toolSite', origin, tabId: tab.id, all });
      msg.textContent = r?.ok ? (all ? 'Done. The bar follows the tool to any site now.' : 'Done. The bar is back over the page.') : `Allowed, but the bar could not be put in${r?.message ? `: ${r.message}` : '. Reload the page.'}`;
      if (r?.ok) setTimeout(() => window.close(), 900);
    };
    $('tool-site').addEventListener('click', () => keep(false));
    $('tool-all').addEventListener('click', () => keep(true));
    return;
  }
  // (2.99.116) A school tool's site this build names (McGraw Hill, Knewton Alta, Macmillan …) and not a tool's tab: the bar
  // goes over a tool's tab there, never the interface, so there is nothing here to turn on (or to register).
  if (self.BCV?.settings?.toolHost(url.hostname)) {
    status.textContent = granted ? `Simpl’s bar is allowed on ${url.hostname}` : `Open this tool from Simpl for its bar`;
    return;
  }
  if (granted) {
    status.textContent = `On for ${url.hostname}`;
    // Self-heal: a saved custom site re-registers its scripts from the
    // current build every time the popup opens (cheap, idempotent).
    if (!builtIn) {
      const r = await send({ type: 'registerDomain', origin });
      if (r && r.ok === false) status.textContent = `Saved for ${url.hostname}, but: ${r.message}`;
    }
    return;
  }
  status.textContent = `Not enabled on ${url.hostname}`;
  $('enable-card').hidden = false;
  $('enable-host').textContent = url.hostname;
  $('enable-site').addEventListener('click', async () => {
    const msg = $('enable-msg');
    if (!(await askSite(msg, 'reload'))) return;
    msg.textContent = 'Enabled. Reloading the page…';
    try {
      await api.tabs.reload(tab.id);
    } catch {
      /* ignore */
    }
    setTimeout(() => window.close(), 600);
  });
})();
