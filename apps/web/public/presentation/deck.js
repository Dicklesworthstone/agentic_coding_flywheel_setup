/* Deck behavior: moving between sheets, the chrome around them, and the small
   simulations on individual sheets. The canvas lives in scene.js, the math in logic.js. */
(function () {
  'use strict';
  const FW = window.FW;
  const Scene = window.FWScene || { set() {}, push() {}, refresh() {} };
  const $ = (s, r) => (r || document).querySelector(s);
  const $$ = (s, r) => Array.prototype.slice.call((r || document).querySelectorAll(s));
  const root = document.documentElement;
  const app = $('#app'), deck = $('#deck'), notes = $('#notes');
  const slides = $$('.slide', deck);
  const total = slides.length;
  const mqReduce = window.matchMedia('(prefers-reduced-motion: reduce)');
  const mqNarrow = window.matchMedia('(max-width: 999.98px), (max-aspect-ratio: 6/5)');
  const pad = n => String(n).padStart(2, '0');
  const fmt = n => Math.round(n).toLocaleString('en-US');
  const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const clamp = i => Math.max(0, Math.min(total - 1, i));
  const partOf = s => 'Part ' + s.dataset.part + ' · ' + s.dataset.partname;
  let cur = -1, want = null, resizing = false;

  function load(key) { try { return window.localStorage.getItem(key); } catch { return null; } }
  function save(key, val) { try { window.localStorage.setItem(key, val); } catch { /* storage is off in this view */ } }

  let toastT = 0;
  function toast(msg) {
    const t = $('#toast');
    t.textContent = msg;
    t.classList.add('on');
    clearTimeout(toastT);
    toastT = setTimeout(() => t.classList.remove('on'), 2600);
  }

  /* ---- theme: follows the system; T switches between blueprint and drafting paper --- */
  function setTheme(t) {
    root.setAttribute('data-theme', t);
    Scene.refresh();
  }
  function toggleTheme() {
    const sysDark = window.matchMedia('(prefers-color-scheme: dark)').matches;
    const now = root.getAttribute('data-theme') || (sysDark ? 'dark' : 'light');
    const next = now === 'dark' ? 'light' : 'dark';
    setTheme(next);
    save('fw-theme', next);
    toast(next === 'dark' ? 'Blueprint' : 'Drafting paper');
  }
  (function () {
    let t = null;
    try { t = new URLSearchParams(window.location.search).get('theme'); } catch { t = null; }
    if (t !== 'dark' && t !== 'light') t = load('fw-theme');
    if (t === 'dark' || t === 'light') setTheme(t);
  })();

  /* ---- sheets, rail, index ------------------------------------------------------------ */
  const ticks = [];
  (function () {
    const rail = $('#rail'), grid = $('#ix-grid');
    let group = null, row = null, lastPart = null;
    slides.forEach((s, i) => {
      s.setAttribute('role', 'group');
      s.setAttribute('aria-roledescription', 'slide');
      s.setAttribute('aria-label', 'Sheet ' + (i + 1) + ' of ' + total + ': ' + s.dataset.title);
      if (s.dataset.part !== lastPart) {
        lastPart = s.dataset.part;
        group = document.createElement('div');
        group.className = 'rail-g';
        group.dataset.part = s.dataset.part;
        rail.appendChild(group);
        const sec = document.createElement('section');
        sec.className = 'ix-part';
        sec.innerHTML = '<h3>' + esc(partOf(s)) + '</h3>';
        row = document.createElement('div');
        row.className = 'ix-row';
        sec.appendChild(row);
        grid.appendChild(sec);
      }
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'tick';
      b.title = pad(i + 1) + '  ' + s.dataset.title;
      b.setAttribute('aria-label', 'Sheet ' + (i + 1) + ': ' + s.dataset.title);
      b.addEventListener('click', () => go(i));
      group.appendChild(b);
      group.style.setProperty('--n', group.children.length);
      ticks.push(b);
      const c = document.createElement('button');
      c.type = 'button';
      c.className = 'ix';
      c.innerHTML = '<span class="ix-n">' + pad(i + 1) + '</span><span class="ix-t">' + esc(s.dataset.title) + '</span>';
      c.addEventListener('click', () => { closeOverlay(); go(i, true); });
      row.appendChild(c);
    });
  })();
  const ixCards = $$('.ix');

  /* ---- arriving at a sheet -------------------------------------------------------------
     When you move with the keys, the buttons or the rail, the blocks of the sheet you are
     going to follow it in, a beat apart. Dragging the deck by hand plays nothing, and at
     rest every block is in place, so a sheet never waits on a script to be readable. */
  const RV = '.cover-text > *, .sheet.cover > .stage, .hd > *, .col > *, .tiles > .tile, .chartbox, .calc, .sim, .dag, .bead, ' +
    '.sheet > table, .walls > *, .g3 > .pane, .sheet > .q, .sheet > .foot, .sheet > .fine, .stagewrap, .body > .stage, ' +
    '.flowrow, .cards, .body.g2 > p, .stack > .layer, .body > .prompt, .pgrid > .prompt, .catalog';
  slides.forEach(s => {
    const all = $$(RV, s), kept = all.filter(el => !all.some(o => o !== el && o.contains(el)));
    const layers = kept.filter(el => el.classList.contains('layer'));
    kept.forEach((el, k) => {
      // the stack of projects builds from the bedrock up
      const at = layers.indexOf(el), n = at < 0 ? k : kept.indexOf(layers[layers.length - 1 - at]);
      el.classList.add('rv');
      el.style.setProperty('--rd', (70 + Math.min(n, 12) * 46) + 'ms');
    });
  });
  const enterT = new Map(), counting = new Map();
  function countUp(s) {
    $$('.num', s).forEach(el => {
      const node = el.firstChild;
      if (!node || node.nodeType !== 3) return;
      const was = counting.get(el);
      if (was) cancelAnimationFrame(was.raf);
      const full = was ? was.full : node.nodeValue;
      const m = full.match(/^(\s*)([\d,]*\.?\d+)([\s\S]*)$/);
      if (!m) return;
      const target = parseFloat(m[2].replace(/,/g, '')), dec = (m[2].split('.')[1] || '').length;
      const st = { full: full, raf: 0 }, t0 = performance.now() + 360, dur = 950;
      counting.set(el, st);
      const show = v => { node.nodeValue = m[1] + (dec ? v.toFixed(dec) : fmt(v)) + m[3]; };
      show(0);
      (function tick(now) {
        const p = Math.min(1, Math.max(0, (now - t0) / dur));
        if (p >= 1) { node.nodeValue = full; counting.delete(el); return; }
        show(target * (1 - Math.pow(1 - p, 3)));
        st.raf = requestAnimationFrame(tick);
      })(performance.now());
    });
  }
  function playEnter(i, dir) {
    if (mqReduce.matches || i === cur) return;
    const s = slides[i];
    s.classList.remove('enter');
    s.style.setProperty('--dx', String(dir));
    s.style.setProperty('--dy', dir ? '0' : '1');
    void s.offsetWidth;
    s.classList.add('enter');
    clearTimeout(enterT.get(s));
    enterT.set(s, setTimeout(() => s.classList.remove('enter'), 1600));
    countUp(s);
  }

  /* ---- the lamp: one pool of light on the paper that leans toward the pointer --------- */
  (function () {
    const lamp = $('.lamp');
    if (!lamp) return;
    const HOME = [0.3, 0.26];
    let tx = HOME[0], ty = HOME[1], x = tx, y = ty, raf = 0, w = 1, h = 1;
    const place = () => { lamp.style.transform = 'translate3d(' + (x * w).toFixed(1) + 'px,' + (y * h).toFixed(1) + 'px,0) scale(2.5)'; };
    function tick() {
      raf = 0;
      x += (tx - x) * 0.07;
      y += (ty - y) * 0.07;
      place();
      if (Math.abs(tx - x) + Math.abs(ty - y) > 0.002) raf = requestAnimationFrame(tick);
    }
    function aim(nx, ny) {
      tx = nx; ty = ny;
      if (!raf) raf = requestAnimationFrame(tick);
    }
    function size() { w = app.clientWidth; h = app.clientHeight; place(); }
    window.addEventListener('resize', size);
    if (window.ResizeObserver) new ResizeObserver(size).observe(app);
    size();
    app.addEventListener('pointermove', e => {
      if (e.pointerType !== 'mouse' || mqReduce.matches) return;
      const r = app.getBoundingClientRect();
      aim((e.clientX - r.left) / r.width, (e.clientY - r.top) / r.height);
    }, { passive: true });
    app.addEventListener('pointerleave', () => { if (!mqReduce.matches) aim(HOME[0], HOME[1]); });
  })();

  function setHash(name) {
    try { window.history.replaceState(null, '', '#' + name); } catch { /* sandboxed: the address stays put */ }
  }
  function fromHash() {
    const h = (window.location.hash || '').replace(/^#/, '');
    return slides.findIndex(s => s.dataset.name === h);
  }
  function fillNotes() {
    if (cur < 0) return;
    const s = slides[cur], n = $('.notes', s);
    $('#notes .label').textContent = 'Speaker notes, sheet ' + pad(cur + 1) + ': ' + s.dataset.title;
    $('#notes-body').innerHTML = n ? n.innerHTML : '';
    notes.scrollTop = 0;
  }
  function setCur(i) {
    if (i === cur) return;
    const before = cur, s = slides[i];
    cur = i;
    $('#tb-part').textContent = partOf(s);
    $('#tb-sheet').textContent = 'Sheet ' + pad(i + 1) + ' of ' + total;
    ticks.forEach((t, k) => {
      t.setAttribute('aria-current', k === i ? 'true' : 'false');
      t.classList.toggle('past', k < i);
    });
    ixCards.forEach((c, k) => c.setAttribute('aria-current', k === i ? 'true' : 'false'));
    $('#btn-prev').setAttribute('aria-disabled', String(i === 0));
    $('#btn-next').setAttribute('aria-disabled', String(i === total - 1));
    if (before >= 0 || window.location.hash) setHash(s.dataset.name);
    if (!notes.hidden) fillNotes();
    if (before >= 0 && slides[before].dataset.name === 'graph') stopReplay();
    Scene.set(s, before < 0 ? 0 : i > before ? 1 : -1);
  }
  let stallT = 0;
  function go(i, instant) {
    i = clamp(i);
    const from = want == null ? cur : want;
    playEnter(i, instant ? 0 : i > from ? 1 : -1);
    want = i;
    const left = slides[i].offsetLeft;
    clearTimeout(stallT);
    if (instant || mqReduce.matches) {
      deck.scrollLeft = left;
      setCur(i);
      want = null;
    } else {
      const start = deck.scrollLeft;
      deck.scrollTo({ left: left, behavior: 'smooth' });
      // A smooth scroll can be dropped: WebKit ignores one asked for before its first paint.
      // If the deck has not moved at all by then, go to the sheet at once.
      stallT = setTimeout(() => {
        if (want !== i || left === start || deck.scrollLeft !== start) return;
        deck.scrollLeft = left;
        setCur(i);
        want = null;
      }, 400);
    }
  }
  const stepBy = d => go((want == null ? cur : want) + d);

  let scrollQueued = false, endT = 0;
  function sync() {
    if (resizing) return;
    const w = deck.clientWidth || 1;
    setCur(clamp(Math.round(deck.scrollLeft / w)));
  }
  deck.addEventListener('scroll', () => {
    if (!scrollQueued) {
      scrollQueued = true;
      requestAnimationFrame(() => { scrollQueued = false; sync(); });
    }
    clearTimeout(endT);
    endT = setTimeout(() => { want = null; sync(); }, 170);
  }, { passive: true });

  // Keep the sheet in place when the deck changes size. Setting the position cancels a
  // scroll that is under way, so a move in progress is finished here instead of lost.
  let resizeT = 0;
  function hold() {
    if (cur < 0) return;
    resizing = true;
    deck.scrollLeft = slides[want == null ? cur : want].offsetLeft;
    clearTimeout(resizeT);
    resizeT = setTimeout(() => {
      resizing = false;
      sync();
      if (want === cur) want = null;
    }, 180);
  }
  if (window.ResizeObserver) new ResizeObserver(hold).observe(deck);
  window.addEventListener('resize', hold);

  /* ---- notes, overlays, full screen ------------------------------------------------- */
  function toggleNotes(force) {
    const show = typeof force === 'boolean' ? force : notes.hidden;
    notes.hidden = !show;
    $('#btn-notes').setAttribute('aria-pressed', String(show));
    if (show) fillNotes();
    save('fw-notes', show ? '1' : '0');
  }
  let openOv = null, lastFocus = null;
  function closeOverlay() {
    if (!openOv) return;
    openOv.hidden = true;
    openOv = null;
    app.inert = false;
    notes.inert = false;
    if (lastFocus && lastFocus.focus) lastFocus.focus();
  }
  function openOverlay(id) {
    const was = openOv && openOv.id;
    closeOverlay();
    if (was === id) return;
    const ov = $('#' + id);
    lastFocus = document.activeElement;
    ov.hidden = false;
    openOv = ov;
    app.inert = true;
    notes.inert = true;
    const first = (id === 'index' && $('.ix[aria-current="true"]', ov)) || $('button', ov);
    if (first) first.focus();
  }
  function fullscreen() {
    const sorry = () => toast('Full screen is not available in this view.');
    try {
      if (document.fullscreenElement) { document.exitFullscreen(); return; }
      if (!root.requestFullscreen) { sorry(); return; }
      const p = root.requestFullscreen();
      if (p && p.catch) p.catch(sorry);
    } catch { sorry(); }
  }

  $('#btn-index').addEventListener('click', () => openOverlay('index'));
  $('#btn-help').addEventListener('click', () => openOverlay('help'));
  $('#btn-notes').addEventListener('click', () => toggleNotes());
  $('#btn-theme').addEventListener('click', toggleTheme);
  $('#btn-full').addEventListener('click', fullscreen);
  $('#btn-prev').addEventListener('click', () => stepBy(-1));
  $('#btn-next').addEventListener('click', () => stepBy(1));
  $$('[data-close]').forEach(b => b.addEventListener('click', closeOverlay));

  document.addEventListener('keydown', e => {
    if (e.defaultPrevented || e.metaKey || e.ctrlKey || e.altKey) return;
    if (openOv) {
      if (e.key === 'Escape' || (e.key.toLowerCase() === 'o' && openOv.id === 'index') || (e.key === '?' && openOv.id === 'help')) {
        e.preventDefault();
        closeOverlay();
      }
      return;
    }
    const t = e.target, tag = t && t.tagName;
    const typing = tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || (t && t.isContentEditable);
    const onControl = tag === 'BUTTON' || tag === 'A' || (t && t.getAttribute && t.getAttribute('role') === 'button');
    let used = true;
    switch (e.key) {
      case 'ArrowRight': if (typing) return; stepBy(1); break;
      case 'ArrowLeft': if (typing) return; stepBy(-1); break;
      case 'PageDown': stepBy(1); break;
      case 'PageUp': stepBy(-1); break;
      case ' ': if (typing || onControl) return; stepBy(e.shiftKey ? -1 : 1); break;
      case 'Home': if (typing) return; go(0); break;
      case 'End': if (typing) return; go(total - 1); break;
      case 'o': case 'O': openOverlay('index'); break;
      case '?': openOverlay('help'); break;
      case 'n': case 'N': toggleNotes(); break;
      case 't': case 'T': toggleTheme(); break;
      case 'f': case 'F': fullscreen(); break;
      case 'p': case 'P': Scene.push(); break;
      case 'Escape': if (!notes.hidden) toggleNotes(false); else used = false; break;
      default: used = false;
    }
    if (used) e.preventDefault();
  });
  window.addEventListener('hashchange', () => {
    const i = fromHash();
    if (i >= 0 && i !== cur) go(i, true);
  });

  /* ---- push the flywheel ---------------------------------------------------------------- */
  $$('.stage[data-push]').forEach(el => {
    el.addEventListener('click', () => Scene.push());
    el.addEventListener('keydown', e => {
      if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); e.stopPropagation(); Scene.push(); }
    });
  });

  /* ---- copy buttons ----------------------------------------------------------------------- */
  $$('.copy').forEach(b => {
    b.addEventListener('click', () => {
      const pre = document.getElementById(b.dataset.copy);
      if (!pre) return;
      const done = () => { b.textContent = 'Copied'; setTimeout(() => { b.textContent = 'Copy'; }, 1600); };
      const fail = () => {
        try {
          const range = document.createRange();
          range.selectNodeContents(pre);
          const sel = window.getSelection();
          sel.removeAllRanges();
          sel.addRange(range);
        } catch { /* selection is unavailable */ }
        toast('Copying is blocked in this view. The prompt is selected, so press Ctrl or Cmd with C.');
      };
      try { navigator.clipboard.writeText(pre.textContent.trim()).then(done, fail); } catch { fail(); }
    });
  });

  /* ---- sheet 5: the walls, as tabs ---------------------------------------------------- */
  (function () {
    const list = $('.wall-list');
    if (!list) return;
    const tabs = $$('.wall', list), panels = $$('.wall-panel');
    // A panel fades in only after someone has picked a tab, never when the page loads.
    const used = () => list.parentNode.classList.add('used');
    function select(i, focus) {
      tabs.forEach((t, k) => {
        t.setAttribute('aria-selected', String(k === i));
        t.tabIndex = k === i ? 0 : -1;
        panels[k].hidden = k !== i;
      });
      if (focus) tabs[i].focus();
    }
    tabs.forEach((t, i) => {
      t.id = 'wall-tab-' + i;
      t.setAttribute('aria-controls', 'wall-panel-' + i);
      panels[i].id = 'wall-panel-' + i;
      panels[i].setAttribute('role', 'tabpanel');
      panels[i].setAttribute('aria-labelledby', t.id);
      t.addEventListener('click', () => { used(); select(i, false); });
    });
    list.addEventListener('keydown', e => {
      const i = tabs.indexOf(document.activeElement);
      if (i < 0) return;
      let j = -1;
      if (e.key === 'ArrowDown') j = (i + 1) % tabs.length;
      else if (e.key === 'ArrowUp') j = (i + tabs.length - 1) % tabs.length;
      else if (e.key === 'Home') j = 0;
      else if (e.key === 'End') j = tabs.length - 1;
      if (j < 0) return;
      e.preventDefault();
      e.stopPropagation();
      used();
      select(j, true);
    });
    select(0, false);
  })();

  /* ---- sheet 6: how much fits in one context window ---------------------------------- */
  (function () {
    const box = $('#calc');
    if (!box || !FW) return;
    const EXP = [1, 2, 5, 10, 20, 50, 100, 200, 500, 1000];
    const range = $('#calc-exp'), planBtns = $$('[data-plan]', box);
    let plan = 5000;
    const tok = n => n >= 1e6 ? (n / 1e6).toFixed(n < 1e7 && n % 1e6 ? 1 : 0) + 'M' : Math.round(n / 1e3) + 'K';
    const one = n => (Math.abs(n - Math.round(n)) < 0.05 ? String(Math.round(n)) : n.toFixed(1));
    const pct = f => (f * 100 < 10 ? one(f * 100) : String(Math.round(f * 100))) + '%';
    function render() {
      const exp = EXP[+range.value], c = FW.calc(plan, exp), MAXB = 42;
      $('#calc-exp-out').textContent = fmt(exp);
      range.setAttribute('aria-valuetext', fmt(exp) + ' lines of code per line of plan');
      $('#cw-plan').style.width = Math.max(2, c.planFrac * 100) + '%';
      $('#cw-plan-v').textContent = tok(c.planTok) + ' tokens, ' + pct(c.planFrac) + ' of one window';
      const full = Math.floor(c.windows + 1e-9), frac = c.windows - full;
      let h = '';
      for (let k = 0; k < Math.min(full, MAXB); k++) h += '<i></i>';
      if (full < MAXB && frac > 0.004) h += '<i class="part" style="--f:' + Math.max(4, frac * 100).toFixed(1) + '%"></i>';
      if (full > MAXB) h += '<span class="more">and ' + fmt(full - MAXB) + ' more</span>';
      $('#cw-wins').innerHTML = h;
      const wins = c.windows >= 10 ? fmt(c.windows) : one(c.windows);
      $('#cw-code-v').textContent = tok(c.codeTok) + ' tokens, ' + (c.windows < 1 ? pct(c.windows) + ' of one window' : wins + ' full windows');
      const free = pct(1 - c.planFrac);
      let s = 'A model reads the whole ' + fmt(plan) + '-line plan in one pass and keeps ' + free + ' of its window free for thinking. ';
      if (c.windows >= 1.5) s += 'The ' + fmt(c.codeLines) + ' lines of code it turns into would fill ' + wins + ' windows, so no single pass can see all of it.';
      else if (c.windows >= 0.5) s += 'The ' + fmt(c.codeLines) + ' lines of code it turns into take about one whole window, with no room left to think.';
      else s += 'At this size the ' + fmt(c.codeLines) + ' lines of code fit in the same window too, and detailed planning buys less.';
      $('#calc-out').textContent = s;
    }
    planBtns.forEach(b => b.addEventListener('click', () => {
      plan = +b.dataset.plan;
      planBtns.forEach(x => x.setAttribute('aria-pressed', String(x === b)));
      render();
    }));
    range.addEventListener('input', render);
    render();
  })();

  /* ---- sheet 8: blend everything, or let a judge pick ten --------------------------- */
  let drawJudge = () => {};
  (function () {
    const box = $('#judge');
    if (!box || !FW) return;
    const on = { A: true, B: true, C: true, W: true };
    let seed = 62;
    const r0 = n => Math.round(n);
    drawJudge = function () {
      const narrow = mqNarrow.matches;
      const Wd = narrow ? 360 : 640, gut = narrow ? 10 : 150, rowH = narrow ? 50 : 35, top = 36, right = 14;
      const rows = FW.MODELS, bottom = top + rows.length * rowH, Hd = bottom + 36;
      const res = FW.judge(seed, on);
      const x = q => gut + (Wd - gut - right) * q / 100;
      let s = '<svg viewBox="0 0 ' + Wd + ' ' + Hd + '" role="img" aria-label="Ideas from each contributor by quality. Filled dots are the ten the arbiter picked.">';
      [0, 25, 50, 75, 100].forEach(v => {
        s += '<line class="jv-grid" x1="' + x(v) + '" y1="' + top + '" x2="' + x(v) + '" y2="' + bottom + '"/>';
        s += '<text class="jv-tick" x="' + x(v) + '" y="' + (bottom + 15) + '" text-anchor="middle">' + v + '</text>';
      });
      s += '<text class="jv-tick" x="' + x(50) + '" y="' + (Hd - 5) + '" text-anchor="middle">idea quality, an invented scale</text>';
      rows.forEach((m, ri) => {
        const live = m.id === 'A' || on[m.id], cy = top + ri * rowH + rowH / 2 + (narrow ? 7 : 0);
        s += '<g class="jv-row' + (live ? '' : ' off') + '">';
        s += narrow
          ? '<text class="jv-name" x="' + gut + '" y="' + (top + ri * rowH + 13) + '">' + esc(m.name) + '</text>'
          : '<text class="jv-name" x="' + (gut - 14) + '" y="' + (cy + 4.5) + '" text-anchor="end">' + esc(m.name) + '</text>';
        const lanes = [-1e9, -1e9, -1e9], off = [0, -9, 9];
        res.ideas.filter(d => d.m === m.id).sort((a, b) => a.q - b.q).forEach(d => {
          const px = x(d.q);
          let ln = lanes.findIndex(v => px - v >= 11);
          if (ln < 0) ln = lanes.indexOf(Math.min.apply(null, lanes));
          lanes[ln] = px;
          s += '<circle class="jv-dot' + (d.picked ? ' on' : '') + '" cx="' + px.toFixed(1) + '" cy="' + (cy + off[ln]) + '" r="5.2"><title>' +
            esc(m.name) + ': quality ' + d.q + (d.picked ? ', picked by the arbiter' : live ? ', not picked' : ', switched off') + '</title></circle>';
        });
        s += '</g>';
      });
      const xb = x(res.blend), xj = x(res.judged), endJ = xj > Wd - 140;
      s += '<line class="jv-blend" x1="' + xb + '" y1="' + (top - 8) + '" x2="' + xb + '" y2="' + bottom + '"/>';
      s += '<text class="jv-lbl" x="' + (xb - 6) + '" y="' + (top - 10) + '" text-anchor="end">blend ' + r0(res.blend) + '</text>';
      s += '<line class="jv-judge" x1="' + xj + '" y1="' + (top - 22) + '" x2="' + xj + '" y2="' + bottom + '"/>';
      s += '<text class="jv-lbl" x="' + (endJ ? xj - 6 : xj + 6) + '" y="' + (top - 24) + '" text-anchor="' + (endJ ? 'end' : 'start') + '">arbiter’s ten ' + r0(res.judged) + '</text>';
      s += '</svg>';
      $('#judge-svg').innerHTML = s;

      const alt = FW.judge(seed, { A: true, B: on.B, C: on.C, W: !on.W });
      const b = r0(res.blend), j = r0(res.judged), b2 = r0(alt.blend), j2 = r0(alt.judged), nw = res.byModel.W || 0;
      let t;
      if (on.W) {
        t = 'With the weak model in, blending everything scores ' + b + '. The arbiter’s ten score ' + j +
          (nw ? ', and ' + nw + ' of the ten came from the weak model. ' : ', and none of them came from the weak model. ') +
          'Take it out and the blend rises to ' + b2 + ', while the arbiter’s ten ' + (j2 < j ? 'drop to ' + j2 : 'stay at ' + j) + '.';
      } else {
        t = 'Without the weak model, blending scores ' + b + ' and the arbiter’s ten score ' + j + '. ' +
          'Add it and the blend falls to ' + b2 + ', while the arbiter’s ten ' + (j2 > j ? 'rise to ' + j2 : 'stay at ' + j) + '.';
      }
      $('#judge-out').textContent = t;
    };
    $$('[data-m]', box).forEach(c => c.addEventListener('click', () => {
      const m = c.dataset.m;
      on[m] = !on[m];
      c.setAttribute('aria-pressed', String(on[m]));
      drawJudge();
    }));
    $('#judge-redraw').addEventListener('click', () => { seed = seed * 31 % 9973 + 1; drawJudge(); });
    drawJudge();
  })();

  /* ---- sheet 11: which bead next ------------------------------------------------------ */
  let drawDag = () => {}, stopReplay = () => {};
  (function () {
    const box = $('#dag');
    if (!box || !FW) return;
    const tickEl = $('#dag-tick'), nBtns = $$('[data-n]', box);
    const label = { prio: 'By priority label', unb: 'By what unblocks the most' };
    let agents = 3, timer = 0;
    const node = id => $('.dg-node[data-id="' + id + '"]', box);
    function mark(id, state, tick) {
      const g = node(id);
      if (!g) return;
      g.setAttribute('class', 'dg-node' + (state ? ' ' + state : ''));
      const t = $('.dg-t[data-t="' + id + '"]', box);
      if (t) t.textContent = tick ? 't' + tick : '';
    }
    function rest() {
      FW.DAG.forEach(n => mark(n.id, '', 0));
      $$('tr[data-pol]', box).forEach(r => r.classList.remove('on'));
      tickEl.textContent = FW.DAG.length + ' tasks, ' + agents + ' agents';
    }
    stopReplay = function () { clearTimeout(timer); timer = 0; };
    function fill() {
      ['prio', 'unb'].forEach(p => {
        const r = FW.schedule(agents, p);
        $('#r-' + p + '-t').textContent = r.ticks.length;
        $('#r-' + p + '-i').textContent = r.idle;
      });
    }
    function replay(pol) {
      stopReplay();
      rest();
      const r = FW.schedule(agents, pol), T = r.ticks.length;
      $$('tr[data-pol]', box).forEach(row => row.classList.toggle('on', row.dataset.pol === pol));
      const finish = () => { tickEl.textContent = label[pol] + ': done in ' + T + ' ticks'; };
      if (mqReduce.matches) {
        r.ticks.forEach((ids, k) => ids.forEach(id => mark(id, 'done', k + 1)));
        finish();
        return;
      }
      let k = 0;
      (function next() {
        if (k >= T) { finish(); return; }
        const ids = r.ticks[k], idle = agents - ids.length;
        ids.forEach(id => mark(id, 'run', 0));
        tickEl.textContent = 'Tick ' + (k + 1) + ' of ' + T + (idle ? ', ' + idle + ' idle' : '');
        timer = setTimeout(() => {
          ids.forEach(id => mark(id, 'done', k + 1));
          k++;
          timer = setTimeout(next, 170);
        }, 520);
      })();
    }
    drawDag = function () {
      stopReplay();
      const narrow = mqNarrow.matches, down = FW.downstream();
      const Wd = narrow ? 360 : 700, Hd = narrow ? 246 : 252;
      const nw = narrow ? 38 : 54, nh = narrow ? 24 : 30, br = narrow ? 7 : 8;
      const xs = narrow ? [25, 74, 123, 180, 236, 288, 336] : [44, 136, 228, 340, 450, 554, 652];
      const ax = narrow ? [28, 88, 148, 208, 268, 328] : [44, 136, 228, 320, 412, 504];
      const mid = narrow ? 94 : 88, dy = 40, ay = Hd - nh / 2 - 16;
      const P = {
        c1: [xs[0], mid], c2: [xs[1], mid], c3: [xs[2], mid],
        d1: [xs[3], mid - 1.5 * dy], d2: [xs[3], mid - 0.5 * dy], d3: [xs[3], mid + 0.5 * dy], d4: [xs[3], mid + 1.5 * dy],
        e1: [xs[4], mid - dy], e2: [xs[4], mid + dy], f1: [xs[5], mid], g1: [xs[6], mid]
      };
      ['a1', 'a2', 'a3', 'a4', 'a5', 'a6'].forEach((id, k) => { P[id] = [ax[k], ay]; });
      let s = '<svg viewBox="0 0 ' + Wd + ' ' + Hd + '" role="img" aria-label="Seventeen tasks. Three chores labeled P3 form a chain, eight tasks wait behind the chain, and six tasks are independent.">';
      s += '<defs><marker id="dg-ar" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto"><path class="dg-arrow" d="M0 0L8 4L0 8z"/></marker></defs>';
      FW.DAG.forEach(n => n.deps.forEach(d => {
        s += '<line class="dg-edge" marker-end="url(#dg-ar)" x1="' + (P[d][0] + nw / 2) + '" y1="' + P[d][1] + '" x2="' + (P[n.id][0] - nw / 2 - 2) + '" y2="' + P[n.id][1] + '"/>';
      }));
      FW.DAG.forEach(n => {
        const x = P[n.id][0], y = P[n.id][1];
        s += '<g class="dg-node" data-id="' + n.id + '"><title>Priority P' + n.p + ', ' + down[n.id] + ' tasks waiting behind it</title>' +
          '<rect x="' + (x - nw / 2) + '" y="' + (y - nh / 2) + '" width="' + nw + '" height="' + nh + '"/><text x="' + x + '" y="' + (y + 0.5) + '">P' + n.p + '</text></g>';
        if (down[n.id]) {
          s += '<g class="dg-badge"><circle cx="' + (x + nw / 2 - 1) + '" cy="' + (y - nh / 2 - 1) + '" r="' + br + '"/><text x="' + (x + nw / 2 - 1) + '" y="' + (y - nh / 2 - 0.5) + '">' + down[n.id] + '</text></g>';
        }
        s += '<text class="dg-t" data-t="' + n.id + '" x="' + x + '" y="' + (y + nh / 2 + 11) + '"></text>';
      });
      s += '<text class="dg-cap" x="' + (xs[0] - nw / 2) + '" y="' + (mid + nh / 2 + 27) + '">' + (narrow ? '3 chores' : 'three chores, labeled P3') + '</text>';
      s += '<text class="dg-cap" x="' + (ax[0] - nw / 2) + '" y="' + (ay - nh / 2 - 9) + '">six independent tasks</text>';
      s += '</svg>';
      $('#dag-svg').innerHTML = s;
      rest();
      fill();
    };
    nBtns.forEach(b => b.addEventListener('click', () => {
      agents = +b.dataset.n;
      nBtns.forEach(x => x.setAttribute('aria-pressed', String(x === b)));
      stopReplay();
      rest();
      fill();
    }));
    $$('[data-run]', box).forEach(b => b.addEventListener('click', () => replay(b.dataset.run)));
    drawDag();
  })();

  const onNarrow = () => { drawJudge(); drawDag(); };
  if (mqNarrow.addEventListener) mqNarrow.addEventListener('change', onNarrow);

  /* ---- start ---------------------------------------------------------------------------- */
  (function () {
    const i = Math.max(0, fromHash());
    deck.scrollLeft = slides[i].offsetLeft;
    setCur(i);
  })();
  // After the first sheet is set: the notes panel reads the current sheet.
  if (load('fw-notes') === '1') toggleNotes(true);
})();
