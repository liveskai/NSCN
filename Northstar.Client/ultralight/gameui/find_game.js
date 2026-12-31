// Find Game page. All state comes from ui/menu_find_game.nut as one "state" event; the page only sends what was pressed.
(function () {
  'use strict';
  const $ = id => document.getElementById(id);
  const nscn = window.nscn || { on() {}, send() {} };
  const MARK = '<svg class="tri" viewBox="0 0 10 10"><path fill="currentColor" d="M10 0v10H0z"/></svg>' +
    '<svg class="key" viewBox="0 0 14 14"><path fill="currentColor" d="M2 6h10v7H2z"/><path fill="none" stroke="currentColor" stroke-width="1.8" d="M4.2 6V4a2.8 2.8 0 0 1 5.6 0v2"/></svg>' +
    '<svg class="tick" viewBox="0 0 14 14" fill="none" stroke="currentColor" stroke-width="2.6"><path d="M2 7.5l3.5 3.5L12 3.5"/></svg>';
  const CROSS = '<svg viewBox="0 0 12 12" stroke="currentColor" stroke-width="2"><path d="M2 2l8 8M10 2l-8 8"/></svg>';
  // Shown when a mode has no art, or its texture is not loaded.
  const GLYPH = '<svg width="38%" height="38%" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.2"><path d="M12 7a5 5 0 1 0 0 10a5 5 0 1 0 0-10M12 3v5M12 16v5M3 12h5M16 12h5"/></svg>';

  const ART_X = { ps: 0.02, aitdm: 0.04, ctf: 0.4 }; // where the subject of the wide mode art is
  const SCENE_MS = 7000;

  let S = null;       // last state
  let modes = [];     // cards, difficulty variants folded into one
  let mix = null;     // the card that holds the official modes that can be searched together, on the first tab
  let sub = '';       // the mode pointed at inside that card
  let cardsOf = '';
  let cat = 'all', focus = '', solo = '', nav = null, pad = false, hadPad = false;
  const variant = {}; // group -> chosen mode name

  const el = (tag, cls, html) => {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (html) e.innerHTML = html;
    return e;
  };
  const text = (e, t) => { if (e && e.textContent !== t) e.textContent = t; };
  const fill = (s, v) => s.replace('%s1', v);

  // The game's text without its colour codes and bullet marks.
  const plain = raw => String(raw).replace(/\^(?:[0-9A-Fa-f]{8})?/g, '').replace(/`[0-9]/g, '').trim().replace(/^\*+\s*/, '').replace(/\s*\*+\s*/g, ' / ');

  // Short badge shown when a mode icon or art texture is unavailable (e.g. software rendering).
  function abbrOf(m) {
    const raw = plain(m.abbr || '');
    if (raw) return raw.slice(0, 6);
    const t = plain(m.title || m.name || '');
    if (/[^\x00-\x7f]/.test(t)) return t.slice(0, 4);
    const words = t.split(/[\s_-]+/).filter(Boolean);
    if (words.length >= 2) return words.map(w => w[0]).join('').slice(0, 4).toUpperCase();
    return t.slice(0, 4).toUpperCase();
  }

  // "Players: 6v6" lines of a game description become facts, the rest is the description.
  function describe(raw) {
    const facts = [], rest = [];
    const lines = String(raw).split('\n');
    lines.forEach(line => {
      const coloured = /\^[0-9A-Fa-f]{8}/.test(line) || /`[0-9]/.test(line);
      const s = plain(line);
      if (!s) return;
      const m = /^([^:：.。]{1,28})[:：]\s*(.{1,40})$/.exec(s);
      if (m && (coloured || lines.length > 1)) facts.push([m[1].trim(), m[2].trim()]);
      else rest.push(s);
    });
    return { facts, desc: rest.join(' ') };
  }

  function build() {
    const groups = {};
    modes = [];
    S.modes.forEach(m => {
      Object.assign(m, describe(m.desc));
      if (m.group && m.solo) {
        const g = groups[m.group];
        if (g) { g.variants.push(m); return; }
        groups[m.group] = m;
        m.variants = [m];
      }
      modes.push(m);
    });
    const members = modes.filter(m => !m.solo && m.cat === 'pvp');
    mix = members.length > 1 ? {
      name: '*mix', title: S.mix.title, art: S.mix.art, cat: 'pvp', team: '', members, facts: [], desc: describe(S.mix.desc).desc,
      scenes: members.map(m => m.scenes[0]).filter(x => x),
    } : null;
    if (!mix || !members.some(m => m.name === sub)) sub = '';
  }
  const current = m => (m.variants && m.variants.find(v => v.name === variant[m.group])) || m;
  const find = name => mix && name === mix.name ? mix : modes.find(m => m.name === name);
  const pointed = card => card.members && sub ? find(sub) : current(card); // whose maps are in the background
  const usable = m => m.checked && !m.locked;

  // ---- game textures: "url|aspect,left,top,right,bottom" ----
  // zoom hides the soft edges of the mode art; x is the part to keep in view, 0 left to 1 right
  function setFallback(box, fallback) {
    box.textContent = '';
    box.classList.add('fallback');
    if (fallback === null) return;
    if (fallback) {
      const s = el('span', 'abbr');
      s.textContent = fallback;
      box.appendChild(s);
    } else box.innerHTML = GLYPH;
  }
  function picture(box, spec, w, h, zoom = 1, x = 0.5, fallback = '') {
    box.textContent = '';
    box.classList.remove('fallback');
    if (!spec || typeof spec !== 'string') { setFallback(box, fallback); return; }
    const sep = spec.indexOf('|');
    if (sep <= 0) { setFallback(box, fallback); return; }
    const url = spec.slice(0, sep);
    const parts = spec.slice(sep + 1).split(',').map(Number);
    if (parts.length < 5 || parts.some(n => !Number.isFinite(n))) { setFallback(box, fallback); return; }
    const [aspect, l, t, r, b] = parts;
    if (!(aspect > 0) || !(w > 0) || !(h > 0)) { setFallback(box, fallback); return; }
    // cover the box with the untrimmed picture, then place the trimmed texture inside it
    let pw = 100, ph = 100;
    if (aspect > w / h) pw = 100 * aspect / (w / h); else ph = 100 * (w / h) / aspect;
    pw *= zoom; ph *= zoom;
    const img = new Image();
    img.style.left = ((100 - pw) * x + pw * l) + '%';
    img.style.top = ((100 - ph) / 2 + ph * t) + '%';
    img.style.width = pw * (1 - l - r) + '%';
    img.style.height = ph * (1 - t - b) + '%';
    let tries = 0;
    img.onerror = () => { // textures are handed over a few per frame, so one can arrive after the page asks for it
      if (!img.isConnected) return;
      if (++tries > 20) { setFallback(box, fallback); return; }
      setTimeout(() => { if (!img.isConnected) return; img.removeAttribute('src'); img.src = url; }, 50 * tries);
    };
    img.src = url;
    box.appendChild(img);
  }

  // The background walks through the maps of the shown mode.
  let artOf = null, scene = 0, sceneOf = '', visible = false;
  function showScene(m) {
    if (sceneOf !== m.name) { sceneOf = m.name; scene = 0; }
    if (m.scenes.length) showArt(m.scenes[scene % m.scenes.length], 1);
    else showArt(m.art, 1.2);
  }
  setInterval(() => {
    const card = S && visible && find(focus), m = card && pointed(card);
    if (m && m.scenes.length > 1) { scene++; showScene(m); }
  }, SCENE_MS);

  function showArt(spec, zoom) {
    if (spec === artOf) return;
    artOf = spec;
    const box = $('art'), next = el('div', 'pic');
    picture(next, spec, 104, 58.5, zoom, 0.5, null);
    const old = Array.from(box.children);
    box.appendChild(next);
    requestAnimationFrame(() => requestAnimationFrame(() => {
      next.classList.add('on');
      old.forEach(o => { o.classList.remove('on'); });
      setTimeout(() => old.forEach(o => o.remove()), 340);
    }));
  }

  // ---- drawing ----
  const isOn = m => m.solo ? solo === m.name && !current(m).locked : !solo && (m.members ? m.members.some(usable) : usable(m));
  const queued = () => {
    if (solo) {
      const s = find(solo);
      return s && !current(s).locked ? [s] : [];
    }
    return modes.filter(m => !m.solo && m.checked && !m.locked);
  };

  function drawTabs() {
    const box = $('tabs'), T = S.text;
    box.textContent = '';
    const cats = S.cats.filter(c => modes.some(m => m.cat === c.id));
    if (!cats.some(c => c.id === cat)) cat = 'all';
    [{ id: 'all', name: T.all }].concat(cats).forEach(c => {
      const b = el('button', c.id === cat ? 'on' : '');
      b.dataset.nav = 'tab:' + c.id;
      b.textContent = c.name;
      b.onclick = () => { setCat(c.id); };
      box.appendChild(b);
    });
  }
  function setCat(id) {
    if (id === cat) return;
    cat = id;
    sound('focus');
    drawTabs();
    drawCards();
    $('cards').scrollLeft = 0;
    const first = shown()[0];
    if (first) look(first.name);
    drawDock();
    markNav();
  }
  const shown = () => cat !== 'all' ? modes.filter(m => m.cat === cat) : mix ? [mix].concat(modes.filter(m => !mix.members.includes(m))) : modes;
  const tabMixable = () => cat === 'all' ? [] : shown().filter(m => !m.solo && !m.locked);

  function drawCards() {
    const box = $('cards'), left = box.scrollLeft;
    box.textContent = '';
    shown().forEach(m => {
      const b = el('button', 'card' + (m.members ? ' wide' : ''));
      b.dataset.nav = 'card:' + m.name;
      b.dataset.name = m.name;
      const pic = el('div', 'pic');
      if (m.members) picture(pic, m.art, 41.2, 17, 1, 0.5, abbrOf(m));
      else picture(pic, m.art, 20, 17, 1.14, m.name in ART_X ? ART_X[m.name] : 0.5, abbrOf(m));
      b.appendChild(pic);
      b.appendChild(el('div', 'shade'));
      const tag = m.doubleXP ? S.text.doubleXP : m.isNew ? S.text.isNew : '';
      if (tag) { const t = el('span', 'tag'); t.textContent = tag; b.appendChild(t); }
      b.appendChild(el('div', 'frame'));
      b.appendChild(el('span', 'mark', MARK));
      const txt = el('div', 'txt'), n = el('b'), i = el('i');
      n.textContent = m.title;
      i.textContent = m.note || m.team;
      txt.appendChild(n); txt.appendChild(i);
      b.appendChild(txt);
      b.onmouseenter = () => { if (!pad) look(m.name); };
      b.onclick = () => press(find(m.name));
      box.appendChild(b);
    });
    box.scrollLeft = left;
    drawMarks();
  }
  function drawMarks() {
    document.querySelectorAll('.card').forEach(b => {
      const m = find(b.dataset.name);
      b.classList.toggle('on', isOn(m));
      b.classList.toggle('kept', !m.solo && !!solo && (m.members ? m.members.some(usable) : usable(m)));
      if (m.members) text(b.querySelector('i'), fill(S.text.mix, m.members.filter(usable).length + ' / ' + m.members.length));
      b.classList.toggle('locked', !!current(m).locked);
      b.classList.toggle('look', m.name === focus);
    });
  }

  function drawHero() {
    const T = S.text, card = find(focus);
    if (!card) return;
    const m = current(card);
    text($('name'), card.members || m.variant ? card.title : m.title);
    drawMembers(card);
    $('name').className = card.title.length > (/[^\x00-\x7f]/.test(card.title) ? 9 : 17) ? 'long' : '';
    const list = factsOf(m);
    if (m.tickets >= 0) list.push(['', fill(T.tickets, m.tickets)]);
    drawFacts($('facts'), list);
    text($('desc'), m.desc);
    text($('lock'), plain(m.lockText || ''));
    const vs = $('variants');
    vs.textContent = '';
    if (card.variants && card.variants.length > 1) card.variants.forEach(v => {
      const b = el('button', (v === m ? 'on' : '') + (v.locked ? ' locked' : ''));
      b.dataset.nav = 'variant:' + v.name;
      b.textContent = v.variant || v.title;
      b.onclick = () => {
        variant[card.group] = v.name;
        if (v.locked) {
          if (solo === card.name) solo = '';
          sound('denied');
        } else {
          solo = card.name;
          sound('click');
        }
        draw();
      };
      vs.appendChild(b);
    });
    showScene(pointed(card));
  }
  function factsOf(m) {
    const list = m.facts.length ? m.facts.slice() : m.team ? [['', m.team]] : [];
    if (m.searching >= 0) list.push(['', fill(S.text.searching, m.searching)]);
    return list;
  }
  function drawFacts(box, list) {
    box.textContent = '';
    list.forEach(([k, v]) => {
      const s = el('span');
      if (k) { const e = el('em'); e.textContent = k; s.appendChild(e); }
      s.appendChild(document.createTextNode(v));
      box.appendChild(s);
    });
  }

  // Icons are only rebuilt when the list changes: replacing the one under the mouse would point at it again.
  let membersOf = '';
  function drawMembers(card) {
    const box = $('members'), list = card.members || [], now = JSON.stringify(list.map(m => [m.name, m.icon, m.abbr, m.title]));
    $('hero').className = card.members ? 'group' : '';
    if (now !== membersOf) {
      membersOf = now;
      box.textContent = '';
      list.forEach(m => {
        const b = el('button', '', MARK);
        b.dataset.nav = 'member:' + m.name;
        b.dataset.member = m.name;
        b.title = m.title;
        const icon = el('div', 'pic');
        picture(icon, m.icon, 1, 1, 1, 0.5, abbrOf(m));
        b.insertBefore(icon, b.firstChild);
        b.onmouseenter = () => { if (!pad) point(m.name); };
        b.onclick = () => { sub = m.name; press(find(m.name), true); };
        box.appendChild(b);
      });
    }
    Array.from(box.children).forEach(b => {
      const m = find(b.dataset.member);
      b.className = m.locked ? 'locked' : usable(m) ? (solo ? 'kept' : 'on') : '';
    });
    drawTip(card);
  }
  // The box over the icon that is pointed at.
  function drawTip(card) {
    const m = card.members && sub ? find(sub) : null, tip = $('tip');
    tip.className = m ? '' : 'off';
    if (!m) return;
    text($('tipName'), m.title);
    drawFacts($('tipFacts'), factsOf(m));
    text($('tipText'), m.desc);
    text($('tipLock'), plain(m.lockText || ''));
    const btn = Array.from($('members').children).find(b => b.dataset.member === sub);
    if (!btn) { tip.className = 'off'; return; }
    const at = btn.getBoundingClientRect();
    tip.style.left = Math.max(0, Math.min(at.left, window.innerWidth - tip.offsetWidth - at.width)) + 'px';
  }
  function point(name) {
    if (sub === name) return;
    sub = name;
    sound('focus');
    drawHero();
  }

  function drawDock() {
    const T = S.text, q = queued(), chips = $('chips');
    text($('queueTitle'), T.queue);
    chips.textContent = '';
    let list = q;
    const inMix = mix ? q.filter(m => mix.members.includes(m)) : [];
    if (inMix.length > 3) { // too many to list next to the start button; the card shows which
      list = q.filter(m => !inMix.includes(m));
      const b = el('button');
      b.dataset.nav = 'chip:*mix';
      b.textContent = mix.title + '(' + inMix.length + ')';
      b.onclick = () => {
        if (pad) nav = 'card:' + mix.name;
        setCat('all');
        look(mix.name);
        markNav();
        reveal(navEl());
      };
      chips.appendChild(b);
    }
    list.forEach(m => {
      const b = el('button', '', CROSS);
      b.dataset.nav = 'chip:' + m.name;
      b.insertBefore(document.createTextNode(m.title), b.firstChild);
      b.onclick = () => {
        if (current(m).locked || !pad) { press(m); return; }
        if (m.solo) {
          press(m);
          const firstChip = $('chips').querySelector('[data-nav]');
          nav = firstChip ? firstChip.dataset.nav : ($('all').style.display !== 'none' ? 'all' : 'go');
          markNav();
          reveal(navEl());
          return;
        }
        const chipBtns = Array.from($('chips').querySelectorAll('[data-nav]'));
        const idx = chipBtns.indexOf(b);
        const next = chipBtns[idx + 1] || chipBtns[idx - 1];
        nav = next ? next.dataset.nav : ($('all').style.display !== 'none' ? 'all' : 'go');
        press(m);
        markNav();
        reveal(navEl());
      };
      chips.appendChild(b);
    });
    if (!q.length) chips.textContent = T.empty;
    const free = tabMixable();
    const showAll = free.length > 1;
    const allSelected = showAll && !solo && free.every(m => m.checked);
    $('all').style.display = showAll ? '' : 'none';
    text($('all'), allSelected ? T.clear : T.selectAll);
    const one = solo && q.length && current(q[0]);
    const goLabel = S.invite ? T.invite : solo === 'private_match' ? T.create : T.start;
    $('go').className = q.length ? '' : 'none';
    text($('goText'), goLabel);
    text($('goSub'), !q.length ? T.pickOne : one ? q[0].title + (one !== q[0] || one.variant ? ' - ' + (one.variant || one.title) : '') :
      q.length === 1 ? q[0].title : fill(T.mix, q.length));
    const hints = $('hints');
    hints.style.display = S.pad ? '' : 'none';
    hints.textContent = '';
    if (S.pad) {
      const items = [['A', T.hintPick], ['X', goLabel]];
      if (showAll) items.push(['Y', allSelected ? T.clear : T.selectAll]);
      items.push(['LB / RB', T.hintTabs], ['B', T.back]);
      items.forEach(([k, v]) => {
        const s = el('span'), b = el('b');
        b.textContent = k;
        s.appendChild(b); s.appendChild(document.createTextNode(v));
        hints.appendChild(s);
      });
    }
  }
  function draw() { drawMarks(); drawHero(); drawDock(); markNav(); }

  // ---- actions ----
  const sound = name => nscn.send('sound', name);
  function look(name) {
    if (focus === name) return;
    focus = name;
    sub = '';
    sound('focus');
    drawMarks(); drawHero();
  }
  function press(m, inside) {
    if (!inside) {
      if (focus !== m.name) sub = '';
      focus = m.name;
    }
    if (m.members) { // back to the mix; with nothing ticked, tick everything; on mouse, clicking an active mix unticks it
      const free = m.members.filter(x => !x.locked), none = !free.some(x => x.checked);
      if (!free.length) { sound('denied'); draw(); return; }
      const wasSolo = !!solo;
      solo = '';
      if (none) {
        sound('click');
        free.forEach(x => nscn.send('toggle', x.name));
      } else if (pad) {
        sound(wasSolo ? 'click' : 'focus');
        nav = 'member:' + free[0].name;
        sub = free[0].name;
      } else {
        sound('click');
        if (!wasSolo) free.filter(x => x.checked).forEach(x => nscn.send('toggle', x.name));
      }
      draw();
      if (pad && !none) { reveal(navEl()); drawTip(m); }
      return;
    }
    if (current(m).locked) { sound('denied'); draw(); return; }
    sound('click');
    if (m.solo) solo = solo === m.name ? '' : m.name;
    else if (solo) { // back to the mix: keep what was ticked and add this one
      solo = '';
      if (!m.checked) nscn.send('toggle', m.name);
    } else nscn.send('toggle', m.name);
    draw();
  }
  function toggleAll() {
    const free = tabMixable();
    if (free.length <= 1) return;
    const allSelected = !solo && free.every(m => m.checked);
    solo = '';
    if (allSelected) free.filter(m => m.checked).forEach(m => nscn.send('toggle', m.name));
    else free.filter(m => !m.checked).forEach(m => nscn.send('toggle', m.name));
    sound('click');
    draw();
  }
  function go() {
    const q = queued();
    if (!q.length) { sound('denied'); return; }
    if (solo) {
      const m = current(q[0]);
      if (m.locked) { sound('denied'); return; }
      nscn.send('solo', m.name);
    } else nscn.send('start', '');
  }
  $('members').onmouseleave = () => { if (!pad && sub) { sub = ''; drawHero(); } };
  $('all').onclick = toggleAll;
  $('go').onclick = go;
  $('back').onclick = () => nscn.send('back', '');
  $('cards').addEventListener('wheel', e => {
    if (!e.deltaX) { $('cards').scrollLeft += e.deltaY; e.preventDefault(); }
  }, { passive: false });

  // ---- controller and arrow keys: move to the nearest button in that direction ----
  const navs = () => Array.from(document.querySelectorAll('[data-nav]')).filter(e => e.offsetWidth);
  const navEl = () => navs().find(e => e.dataset.nav === nav);
  function markNav() {
    document.body.classList.toggle('pad', pad);
    document.querySelectorAll('.nav').forEach(e => e.classList.remove('nav'));
    if (!pad) return;
    let e = navEl();
    if (!e) { nav = 'card:' + focus; e = navEl() || $('go'); nav = e.dataset.nav; }
    e.classList.add('nav');
  }
  function reveal(e) {
    if (!e) return;
    for (const boxId of ['chips', 'members', 'tabs']) {
      const box = $(boxId);
      if (box && box.contains(e)) {
        const r = e.getBoundingClientRect(), br = box.getBoundingClientRect(), padX = 12;
        if (r.left < br.left + padX) box.scrollLeft += r.left - br.left - padX;
        else if (r.right > br.right - padX) box.scrollLeft += r.right - br.right + padX;
        return;
      }
    }
    const box = $('cards');
    if (box && box.contains(e)) {
      const r = e.getBoundingClientRect(), edge = r.width * 0.45;
      if (r.left < edge) box.scrollLeft += r.left - edge;
      else if (r.right > window.innerWidth - edge) box.scrollLeft += r.right - window.innerWidth + edge;
    }
  }
  function move(dx, dy) {
    pad = true;
    const cur = navEl();
    if (!cur) { markNav(); return; }
    const scrollBoxes = ['chips', 'members', 'tabs'].map(id => $(id)).filter(Boolean);
    let best = null;
    if (dx) {
      for (const box of scrollBoxes) {
        if (box.contains(cur)) {
          const sib = dx > 0 ? cur.nextElementSibling : cur.previousElementSibling;
          if (sib && sib.dataset && sib.dataset.nav && sib.offsetWidth) {
            best = sib;
            break;
          }
        }
      }
    }
    if (!best) {
      const a = cur.getBoundingClientRect(), ax = (a.left + a.right) / 2, ay = (a.top + a.bottom) / 2;
      let bestD = 1e9;
      navs().forEach(e => {
        if (e === cur) return;
        const r = e.getBoundingClientRect();
        let left = r.left, right = r.right;
        for (const box of scrollBoxes) {
          if (box.contains(e)) {
            if (dx && box.contains(cur)) return; // reached end of this scroll strip; exit it instead of wrapping/jumping inside
            const br = box.getBoundingClientRect();
            if (r.right <= br.left + 1 || r.left >= br.right - 1) return;
            left = Math.max(left, br.left);
            right = Math.min(right, br.right);
          }
        }
        const x = (left + right) / 2 - ax, y = (r.top + r.bottom) / 2 - ay;
        const along = dx ? x * dx : (dy > 0 ? r.top - a.bottom : a.top - r.bottom) + 1;
        if (along <= 0) return;
        if (dx && (r.bottom <= a.top || r.top >= a.bottom)) return; // sideways stays in the row
        const d = dx ? along : along * 4 + Math.abs(x);
        if (d < bestD) { bestD = d; best = e; }
      });
      // down from the hero or tabs lands on the shown card, not on whatever is below
      const shownCard = navs().find(e => e.dataset.nav === 'card:' + focus);
      if (!dx && shownCard && best && best.dataset.name && !cur.dataset.name) best = shownCard;
    }
    if (!best) return;
    nav = best.dataset.nav;
    if (best.dataset.name) {
      look(best.dataset.name);
      reveal(best);
    } else if (best.dataset.member) {
      reveal(best);
      point(best.dataset.member);
    } else {
      sound('focus');
      reveal(best);
    }
    if (!best.dataset.member && sub) { sub = ''; drawHero(); }
    markNav();
  }
  function tab(step) {
    const ids = Array.from($('tabs').children).map(b => b.dataset.nav.slice(4));
    setCat(ids[(ids.indexOf(cat) + step + ids.length) % ids.length]);
  }
  const keys = {
    left: () => move(-1, 0), right: () => move(1, 0), up: () => move(0, -1), down: () => move(0, 1),
    accept: () => { const e = pad && navEl(); if (e) e.click(); else { pad = true; markNav(); } },
    start: go, all: toggleAll, prev: () => tab(-1), next: () => tab(1),
  };
  // Scrolling under a resting mouse also sends mousemove, so look for a real change of position.
  let mouse = '';
  document.addEventListener('mousemove', e => {
    const at = e.screenX + ',' + e.screenY + ',' + e.clientX + ',' + e.clientY, moved = mouse && at !== mouse;
    mouse = at;
    if (pad && moved) {
      pad = false;
      if (sub && (!e.target || !e.target.closest || !e.target.closest('#members'))) {
        sub = '';
        if (S) drawHero();
      }
      markNav();
    }
  });

  // ---- messages from the menu script ----
  nscn.on('state', s => {
    S = s;
    build();
    if (solo && (!find(solo) || current(find(solo)).locked)) solo = '';
    if (!find(focus)) focus = (mix || modes.find(m => m.name === s.first) || modes[0] || {}).name || '';
    if (s.pad && !hadPad) pad = true;
    hadPad = s.pad;
    text($('title'), s.title);
    text($('back'), s.text.back);
    text($('searching'), s.total >= 0 ? fill(s.text.total, s.total) : '');
    // Ticks, locks and counts change often: only rebuild the cards when the list itself changed.
    const now = JSON.stringify([S.mix.title, S.mix.art].concat(S.modes.map(m => [m.name, m.title, m.abbr, m.art, m.cat, m.note, m.team, m.isNew, m.doubleXP, m.solo, m.group, m.variant])));
    if (now !== cardsOf) { cardsOf = now; drawTabs(); drawCards(); }
    draw();
    const card = visible && !opened && navs().find(e => e.dataset.nav === 'card:' + focus);
    if (card) { opened = true; reveal(card); }
  });
  let opened = false;
  nscn.on('show', on => {
    visible = on.show;
    $('app').className = on.show ? '' : 'off';
    const card = on.show && !opened && navs().find(e => e.dataset.nav === 'card:' + focus);
    if (card) { opened = true; reveal(card); }
  });
  nscn.on('key', k => { if (S && keys[k.key]) keys[k.key](); });
  nscn.on('nscn:escape', () => nscn.send('back', ''));
  nscn.send('ready', '');
})();
