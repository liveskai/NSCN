(function () {
  'use strict';

  const SVG_NS = 'http://www.w3.org/2000/svg';
  const corners = [0, 1, 2, 3, 4].map((i) => ({
    lane: document.getElementById('corner-' + i),
    notices: document.querySelector('#corner-' + i + ' .slot-notices'),
    netgraph: document.querySelector('#corner-' + i + ' .slot-netgraph'),
    ime: document.querySelector('#corner-' + i + ' .slot-ime'),
  }));
  const demoHud = document.getElementById('demo-hud');
  const imeFloating = document.getElementById('ime-floating');


  function el(tag, className, text) {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined && text !== null) node.textContent = String(text);
    return node;
  }

  function svgEl(tag, attrs) {
    const node = document.createElementNS(SVG_NS, tag);
    if (attrs) {
      for (const k in attrs) node.setAttribute(k, String(attrs[k]));
    }
    return node;
  }

  function easeOutCubic(t) {
    const u = Math.max(0, Math.min(1, t));
    return 1 - Math.pow(1 - u, 3);
  }

  // =========================================================================
  // Notices Layer
  // =========================================================================

  let activeNoticeCorner = -1;
  let activeNoticeScaleQ = -1;
  let noticeSeq = 0;
  const noticeNodes = new Map();

  function buildNoticeIcon(card) {
    const svg = svgEl('svg', { viewBox: '0 0 24 24', fill: 'none' });
    if (card.busy) {
      svg.appendChild(svgEl('circle', {
        cx: 12, cy: 12, r: 9,
        stroke: 'rgba(255,255,255,0.12)', 'stroke-width': 2.2,
      }));
      const arc = svgEl('path', {
        d: 'M12 3 A9 9 0 0 1 21 12',
        stroke: 'var(--accent)', 'stroke-width': 2.4, 'stroke-linecap': 'round',
        class: 'notice-spinner',
      });
      svg.appendChild(arc);
      return svg;
    }

    if (card.waiting) {
      const rem = typeof card.remaining === 'number' ? Math.max(0, Math.min(1, card.remaining)) : 1;
      const circ = 2 * Math.PI * 9;
      svg.appendChild(svgEl('circle', {
        cx: 12, cy: 12, r: 9,
        stroke: 'rgba(255,255,255,0.14)', 'stroke-width': 2.1,
      }));
      svg.appendChild(svgEl('circle', {
        cx: 12, cy: 12, r: 9,
        stroke: 'var(--accent)', 'stroke-width': 2.2,
        'stroke-dasharray': circ.toFixed(2),
        'stroke-dashoffset': (circ * (1 - rem)).toFixed(2),
        transform: 'rotate(-90 12 12)',
      }));
      svg.appendChild(svgEl('rect', { x: 9.2, y: 8.5, width: 2, height: 7, rx: 0.8, fill: 'var(--accent)' }));
      svg.appendChild(svgEl('rect', { x: 12.8, y: 8.5, width: 2, height: 7, rx: 0.8, fill: 'var(--accent)' }));
      return svg;
    }

    svg.appendChild(svgEl('circle', {
      cx: 12, cy: 12, r: 9.5,
      fill: 'var(--accent)', 'fill-opacity': '0.16',
      stroke: 'var(--accent)', 'stroke-width': 1.6,
    }));

    if (card.kind === 'success') {
      svg.appendChild(svgEl('path', {
        d: 'M7.5 12.3 L10.6 15.4 L16.7 8.8',
        stroke: 'var(--accent)', 'stroke-width': 2.2, 'stroke-linecap': 'round', 'stroke-linejoin': 'round',
      }));
    } else if (card.kind === 'warning') {
      svg.appendChild(svgEl('line', {
        x1: 12, y1: 7.4, x2: 12, y2: 13.2,
        stroke: 'var(--accent)', 'stroke-width': 2.2, 'stroke-linecap': 'round',
      }));
      svg.appendChild(svgEl('circle', { cx: 12, cy: 16.4, r: 1.25, fill: 'var(--accent)' }));
    } else if (card.kind === 'error') {
      svg.appendChild(svgEl('path', {
        d: 'M8.8 8.8 L15.2 15.2 M15.2 8.8 L8.8 15.2',
        stroke: 'var(--accent)', 'stroke-width': 2.2, 'stroke-linecap': 'round',
      }));
    } else {
      svg.appendChild(svgEl('circle', { cx: 12, cy: 8.1, r: 1.25, fill: 'var(--accent)' }));
      svg.appendChild(svgEl('line', {
        x1: 12, y1: 11.2, x2: 12, y2: 16.4,
        stroke: 'var(--accent)', 'stroke-width': 2.2, 'stroke-linecap': 'round',
      }));
    }
    return svg;
  }

  function clearAllNotices() {
    for (const c of corners) c.notices.textContent = '';
    noticeNodes.clear();
    activeNoticeCorner = -1;
    activeNoticeScaleQ = -1;
  }

  function updateNotices(notices) {
    if (!notices || !Array.isArray(notices.cards) || notices.cards.length === 0) {
      if (noticeNodes.size > 0) clearAllNotices();
      return;
    }

    const cornerIdx = Math.max(0, Math.min(4, notices.corner | 0));
    const slot = corners[cornerIdx].notices;
    if (activeNoticeCorner !== cornerIdx) {
      clearAllNotices();
      activeNoticeCorner = cornerIdx;
    }

    const scale = Math.max(0.5, Math.min(3.0, Number(notices.scale) || 1.0));
    const scaleQ = Math.round(scale * 1000);
    if (activeNoticeScaleQ !== scaleQ) {
      slot.style.setProperty('--nscale', (scaleQ / 1000).toFixed(3));
      activeNoticeScaleQ = scaleQ;
    }

    const seq = ++noticeSeq;
    for (let idx = 0; idx < notices.cards.length; ++idx) {
      const card = notices.cards[idx];
      const id = card.id;
      let entry = noticeNodes.get(id);
      if (!entry) {
        const root = el('div', 'notice-card');
        const strip = el('div', 'notice-strip');
        const inner = el('div', 'notice-inner');
        const iconBox = el('div', 'notice-icon');
        const content = el('div', 'notice-content');
        const header = el('div', 'notice-header');
        const title = el('div', 'notice-title');
        const repeat = el('div', 'notice-repeat hidden');
        const body = el('div', 'notice-body');
        const barTrack = el('div', 'notice-bar-track hidden');
        const barFill = el('div', 'notice-bar-fill');
        const barSweep = el('div', 'notice-bar-sweep hidden');

        header.appendChild(title);
        header.appendChild(repeat);
        content.appendChild(header);
        content.appendChild(body);
        inner.appendChild(iconBox);
        inner.appendChild(content);
        barTrack.appendChild(barFill);
        barTrack.appendChild(barSweep);
        root.appendChild(strip);
        root.appendChild(inner);
        root.appendChild(barTrack);

        entry = {
          root, iconBox, header, title, repeat, body, barTrack, barFill, barSweep,
          iconKey: '',
          kindClass: 'notice-card',
          alphaQ: -1,
          txQ: NaN,
          tyQ: NaN,
          bumped: false,
          hasTitle: true,
          titleText: '',
          repeatVal: 0,
          hasBody: true,
          bodyText: '',
          barMode: 0,
          barScaleQ: -1,
          seenSeq: seq,
        };
        noticeNodes.set(id, entry);
      } else {
        entry.seenSeq = seq;
      }

      const kindClass = 'notice-card kind-' + (card.kind || 'info') + (card.persistent ? ' persistent' : '');
      if (entry.kindClass !== kindClass) {
        entry.root.className = kindClass;
        entry.kindClass = kindClass;
      }

      // Slide + fade animation from NoticeHub enter/exit progress
      const enterT = easeOutCubic(typeof card.enter === 'number' ? card.enter : 1);
      const exitT = Math.max(0, Math.min(1, typeof card.exit === 'number' ? card.exit : 0));
      const alpha = enterT * (1 - exitT);
      let tx = 0, ty = 0;
      const slideDist = (1 - enterT) * 28 * scale;
      if (cornerIdx === 0 || cornerIdx === 2) tx = -slideDist;
      else if (cornerIdx === 1 || cornerIdx === 3) tx = slideDist;
      else ty = -slideDist;

      const alphaQ = Math.round(alpha * 1000);
      if (entry.alphaQ !== alphaQ) {
        entry.root.style.opacity = (alphaQ / 1000).toFixed(3);
        entry.alphaQ = alphaQ;
      }
      const txQ = Math.round(tx * 10);
      const tyQ = Math.round(ty * 10);
      if (entry.txQ !== txQ || entry.tyQ !== tyQ) {
        entry.root.style.transform = (txQ === 0 && tyQ === 0)
          ? 'none'
          : ('translate(' + (txQ / 10).toFixed(1) + 'px,' + (tyQ / 10).toFixed(1) + 'px)');
        entry.txQ = txQ;
        entry.tyQ = tyQ;
      }
      const bumped = card.bump > 0.01;
      if (entry.bumped !== bumped) {
        entry.root.style.borderColor = bumped ? 'var(--accent)' : '';
        entry.bumped = bumped;
      }

      const remKey = card.waiting && typeof card.remaining === 'number' ? Math.round(card.remaining * 30) : 0;
      const iconKey = card.kind + '|' + (card.busy ? 1 : 0) + '|' + (card.waiting ? 1 : 0) + '|' + remKey;
      if (entry.iconKey !== iconKey) {
        entry.iconKey = iconKey;
        entry.iconBox.textContent = '';
        entry.iconBox.appendChild(buildNoticeIcon(card));
      }

      const hasTitle = Boolean(card.title);
      if (entry.hasTitle !== hasTitle) {
        entry.header.classList.toggle('hidden', !hasTitle);
        entry.hasTitle = hasTitle;
      }
      if (hasTitle) {
        const titleStr = String(card.title);
        if (entry.titleText !== titleStr) {
          entry.title.textContent = titleStr;
          entry.titleText = titleStr;
        }
        const repVal = card.repeat > 1 ? Math.min(99, card.repeat | 0) : 0;
        if (entry.repeatVal !== repVal) {
          if (repVal > 0) {
            entry.repeat.textContent = '\u00d7' + repVal;
            if (entry.repeatVal === 0) entry.repeat.classList.remove('hidden');
          } else {
            entry.repeat.classList.add('hidden');
          }
          entry.repeatVal = repVal;
        }
      }

      const bodyStr = card.body ? String(card.body) : '';
      const hasBody = bodyStr.length > 0;
      if (entry.bodyText !== bodyStr) {
        entry.body.textContent = bodyStr;
        entry.bodyText = bodyStr;
      }
      if (entry.hasBody !== hasBody) {
        entry.body.classList.toggle('hidden', !hasBody);
        entry.hasBody = hasBody;
      }

      const barMode = (card.busy && typeof card.remaining !== 'number')
        ? 1
        : (typeof card.remaining === 'number' ? 2 : 0);
      if (entry.barMode !== barMode) {
        if (barMode === 1) {
          entry.barTrack.classList.remove('hidden');
          entry.barFill.classList.add('hidden');
          entry.barSweep.classList.remove('hidden');
        } else if (barMode === 2) {
          entry.barTrack.classList.remove('hidden');
          entry.barSweep.classList.add('hidden');
          entry.barFill.classList.remove('hidden');
        } else {
          entry.barTrack.classList.add('hidden');
        }
        entry.barMode = barMode;
      }
      if (barMode === 2) {
        const barScaleQ = Math.round(Math.max(0, Math.min(1, card.remaining)) * 1000);
        if (entry.barScaleQ !== barScaleQ) {
          entry.barFill.style.transform = 'scaleX(' + (barScaleQ / 1000).toFixed(3) + ')';
          entry.barScaleQ = barScaleQ;
        }
      }

      // Avoid re-appending an already-ordered card (re-inserting into the DOM resets
      // WebKit CSS @keyframes animations like the connecting spinner and sweep bar).
      if (entry.root.parentNode !== slot) {
        slot.appendChild(entry.root);
      } else if (slot.children[idx] !== entry.root) {
        slot.insertBefore(entry.root, slot.children[idx] || null);
      }
    }

    for (const [id, entry] of noticeNodes) {
      if (entry.seenSeq !== seq) {
        if (entry.root.parentNode) entry.root.parentNode.removeChild(entry.root);
        noticeNodes.delete(id);
      }
    }
  }

  // =========================================================================
  // NetGraph & Performance Layer (persistent DOM + batched canvas fills)
  // =========================================================================

  let activeNgCorner = -1;
  let ngView = null;
  const ngCanvases = { net: document.createElement('canvas'), frames: document.createElement('canvas') };

  function makeCellRef(label, initialClass) {
    const cell = el('span', 'ng-cell');
    cell.appendChild(el('span', 'ng-lbl', label));
    const valEl = el('span', initialClass || 'ng-val', '');
    cell.appendChild(valEl);
    return { cell, el: valEl, text: '', cls: initialClass || 'ng-val' };
  }

  function setRef(ref, text, cls) {
    if (!ref) return;
    const s = String(text);
    if (ref.text !== s) {
      ref.el.textContent = s;
      ref.text = s;
    }
    if (cls && ref.cls !== cls) {
      ref.el.className = cls;
      ref.cls = cls;
    }
  }

  // One graph for the whole connection, like Source's net_graph. Every column is 50 ms.
  //   bars up / down   received / sent traffic on one scale
  //   lines            ping and longest frame, both in ms on one scale
  //   red column       lost datagrams (short one below: average loss on the way to the server)
  //   ticks on top     prediction errors, strip at the bottom: the world clock is catching up
  const NG_COLORS = {
    received: 'rgba(104,168,104,0.80)',
    copies: 'rgba(196,170,80,0.85)',
    sent: 'rgba(92,136,196,0.85)',
    ping: '#ffffff',
    frame: '#58c8d8',
    loss: 'rgba(224,56,48,0.85)',
    error: '#e078e0',
    clock: '#f09030',
    slow: '#f0b838',
    hitch: '#f04840',
  };

  function niceScale(value, steps) {
    for (const s of steps) if (value <= s) return s;
    return steps[steps.length - 1];
  }

  function startGraph(canvas, width, height) {
    if (canvas.width !== width || canvas.height !== height) {
      canvas.width = width;
      canvas.height = height;
      canvas.style.width = width + 'px';
      canvas.style.height = height + 'px';
    }
    const ctx = canvas.getContext('2d');
    ctx.clearRect(0, 0, width, height);
    return ctx;
  }

  function drawScale(ctx, fontPx, width, left, right) {
    ctx.font = Math.max(8, Math.round(fontPx * 0.8)) + 'px Consolas, monospace';
    ctx.textBaseline = 'top';
    ctx.fillStyle = 'rgba(255,255,255,0.6)';
    ctx.textAlign = 'left';
    ctx.fillText(left, 2, 1);
    ctx.textAlign = 'right';
    ctx.fillText(right, width - 2, 1);
  }

  function fillRects(ctx, color, p) {
    ctx.fillStyle = color;
    ctx.beginPath();
    for (let j = 0; j < p.length; j += 4) ctx.rect(p[j], p[j + 1], p[j + 2], p[j + 3]);
    ctx.fill();
  }

  // The longest frame of every 50 ms. Yellow and red are 1.5 and 3 times the average.
  function drawFrameGraph(width, height, fontPx, perf) {
    const ctx = startGraph(ngCanvases.frames, width, height);
    const peaks = perf.peaks || [];
    const columns = perf.columns || 120;
    const mean = perf.meanMs || 1;
    const top = niceScale(Math.max(2.5 * mean, 1), [2, 5, 10, 20, 50, 100, 200, 500, 1000]);
    const bars = { frame: [], slow: [], hitch: [] };
    peaks.forEach((ms, i) => {
      const x0 = Math.round(width * (columns - peaks.length + i) / columns);
      const x1 = Math.round(width * (columns - peaks.length + i + 1) / columns);
      const h = Math.max(1, Math.round(height * Math.min(ms / top, 1)));
      bars[ms > 3 * mean ? 'hitch' : (ms > 1.5 * mean ? 'slow' : 'frame')].push(x0, height - h, x1 - x0, h);
    });
    ctx.globalAlpha = 0.8;
    for (const name of ['frame', 'slow', 'hitch']) fillRects(ctx, NG_COLORS[name], bars[name]);
    ctx.globalAlpha = 1;
    drawScale(ctx, fontPx, width, '', top + 'ms');
  }

  function drawNetGraph(width, height, fontPx, net) {
    const ctx = startGraph(ngCanvases.net, width, height);
    const colW = Math.max(1, Math.round(fontPx / 6));
    const rows = (net.history || []).slice(-Math.floor(width / colW));
    const base = Math.round(height * 0.74); // received above, sent below
    const below = height - base - 1;

    let received = 1, sent = 1, slowest = 1;
    for (const r of rows) {
      received = Math.max(received, r[5] + r[6] + r[7] + r[8]);
      sent = Math.max(sent, r[0] + r[1] + r[2] + r[3]);
      slowest = Math.max(slowest, r[11] || 0, r[12] || 0);
    }
    // The bars leave room for the lines.
    const kbpsPerPx = Math.max(received / (base * 0.8), sent / below, 0.5);
    const msTop = niceScale(slowest * 1.1, [50, 100, 200, 500, 1000, 2000]);

    const paths = {};
    const rect = (color, x, y, w, h) => {
      if (h > 0) (paths[color] || (paths[color] = [])).push(x, y, w, h);
    };
    const x0 = width - rows.length * colW;
    rows.forEach((r, i) => {
      const x = x0 + i * colW;
      const down = Math.round((r[5] + r[7] + r[8]) / kbpsPerPx);
      const downCopies = Math.round(r[6] / kbpsPerPx);
      const up = Math.round((r[0] + r[2] + r[3]) / kbpsPerPx);
      const upCopies = Math.round(r[1] / kbpsPerPx);
      rect('received', x, base - down, colW, down);
      rect('copies', x, base - down - downCopies, colW, downCopies);
      rect('sent', x, base + 1, colW, up);
      rect('copies', x, base + 1 + up, colW, upCopies);
      if (r[15] > 0 || r[10] > 0) rect('loss', x, 0, colW, base);
      if (r[4] >= 0.005) rect('loss', x, base + 1, colW, Math.max(2, Math.round(below * Math.min(r[4] * 4, 1)))); // a 5 s average
      if (r[13] > 0.03125) rect('error', x, 0, colW, Math.round(Math.min(3 + r[13] * 2, base / 2)));
      if (Math.abs(r[14] - 1) >= 0.03) rect('clock', x, height - 2, colW, 2);
    });

    ctx.fillStyle = 'rgba(255,255,255,0.22)';
    ctx.fillRect(0, base, width, 1);
    for (const name of ['received', 'sent', 'copies', 'loss', 'error', 'clock']) {
      if (paths[name]) fillRects(ctx, NG_COLORS[name], paths[name]);
    }

    ctx.lineWidth = Math.max(1, Math.round(fontPx / 12));
    for (const [name, field] of [['frame', 12], ['ping', 11]]) {
      ctx.strokeStyle = NG_COLORS[name];
      ctx.beginPath();
      let drawing = false;
      rows.forEach((r, i) => {
        if (!(r[field] > 0)) {
          drawing = false;
          return;
        }
        const x = x0 + i * colW + colW / 2;
        const y = Math.max(1, base - base * Math.min(r[field] / msTop, 1)) - 0.5;
        if (drawing) ctx.lineTo(x, y);
        else ctx.moveTo(x, y);
        drawing = true;
      });
      ctx.stroke();
    }

    drawScale(ctx, fontPx, width, Math.round(base * kbpsPerPx) + 'k', msTop + 'ms');
  }

  // What each style shows, from top to bottom: rows of values and graphs. A graph is [name, height]; everything is in units
  // of the font size. Rows with a frame or connection value are left out while there is none.
  const NG_FRAME_ROW = ['fps', 'low', 'frame'];
  const NG_LINK_ROW = ['ping', 'jitter', 'loss'];
  const NG_LINE = { line: true, items: [['ping', 'down', 'up', 'loss']] };
  const NG_STYLES = [
    NG_LINE,
    { width: 25, items: [NG_LINK_ROW, { net: 2.6 }, ['down', 'up', 'updates']] },
    { width: 25, items: [NG_LINK_ROW, { net: 5.5 }, ['down', 'downPackets', 'recovered'], ['up', 'upPackets', 'dropped']] },
    NG_LINE,
    { width: 25, items: [NG_FRAME_ROW, { frames: 2.6 }, NG_LINK_ROW] },
    { width: 25, items: [NG_FRAME_ROW, ['deviation', 'tick', 'commands'], { frames: 2.6 }, NG_LINK_ROW, { net: 4 },
      ['down', 'downPackets', 'recovered'], ['up', 'upPackets', 'dropped']] },
    { width: 25, items: [NG_FRAME_ROW, { frames: 2.6, offline: true }, NG_LINK_ROW, { net: 5.5 }, ['down', 'downPackets', 'error'], ['up', 'upPackets', 'commands'],
      ['tick', 'behind', 'clock']] },
  ];

  // name: [label, which part of the state it needs, color of its part of the graph]
  const NG_CELLS = {
    fps: ['fps', 'perf'],
    low: ['1%', 'perf'],
    frame: ['frame', 'perf', 'frame'],
    deviation: ['dev', 'perf'],
    ping: ['ping', 'net', 'ping'],
    jitter: ['\u00b1', 'net'],
    loss: ['loss', 'net', 'loss'],
    down: ['in', 'net', 'received'],
    downPackets: ['', 'net'],
    up: ['out', 'net', 'sent'],
    upPackets: ['', 'net'],
    updates: ['pkt', 'net'],
    recovered: ['fixed', 'net', 'copies'],
    dropped: ['drop', 'net', 'loss'],
    tick: ['tick', 'net'],
    commands: ['cmd', 'net'],
    error: ['err', 'net', 'error'],
    behind: ['lerp', 'net'],
    clock: ['clock', 'net', 'clock'],
  };

  function clearNetGraph() {
    for (const c of corners) c.netgraph.textContent = '';
    activeNgCorner = -1;
    ngView = null;
  }

  function buildNetGraphView(slot, ng, style, layoutKey) {
    slot.textContent = '';
    const layout = NG_STYLES[style];
    const panel = el('div', 'ng-panel' + (layout.line ? ' ng-line' : ''));
    const refs = {};
    const graphs = [];
    for (const item of layout.items) {
      if (Array.isArray(item)) {
        const names = item.filter((name) => ng[NG_CELLS[name][1]]);
        if (names.length === 0) continue;
        const row = el('div', 'ng-row');
        for (const name of names) {
          const [label, , color] = NG_CELLS[name];
          // Labels have the color of their part of the graph, so it needs no legend.
          refs[name] = makeCellRef(label);
          if (color) refs[name].cell.firstChild.style.color = NG_COLORS[color];
          row.appendChild(refs[name].cell);
        }
        panel.appendChild(row);
      } else if (item.net && ng.net) {
        ngCanvases.net.className = 'ng-canvas';
        panel.appendChild(ngCanvases.net);
        graphs.push((now, fontPx) => drawNetGraph(Math.round(fontPx * layout.width), Math.round(fontPx * item.net), fontPx, now.net));
      } else if (item.frames && ng.perf && !(item.offline && ng.net)) {
        ngCanvases.frames.className = 'ng-canvas';
        panel.appendChild(ngCanvases.frames);
        graphs.push((now, fontPx) => drawFrameGraph(Math.round(fontPx * layout.width), Math.round(fontPx * item.frames), fontPx, now.perf));
      }
    }
    slot.appendChild(panel);
    return { layoutKey, line: !!layout.line, panel, fontPx: -1, lastEpoch: -1, refs, graphs };
  }

  function setNetGraphValues(ng, refs, line) {
    const p = ng.perf, n = ng.net, c = ng.commands, e = ng.prediction;
    const level = (i) => (i === 2 ? 'ng-bad' : (i === 1 ? 'ng-warn' : 'ng-val'));
    if (p) {
      setRef(refs.fps, Math.round(p.fps));
      setRef(refs.low, Math.round(p.lowFps));
      setRef(refs.frame, p.meanMs.toFixed(1) + '/' + p.peakMs.toFixed(1) + 'ms');
      setRef(refs.deviation, p.deviationMs.toFixed(2) + 'ms');
    }
    if (!n) return;
    // A single line has no columns: keep its values equally wide, so that it does not jump around.
    const pad = (text, width) => (line ? text.padStart(width, ' ') : text);
    if (n.measured) {
      setRef(refs.ping, pad(Math.round(n.rttMs) + 'ms', 5), level(n.rttLevel));
      setRef(refs.jitter, Math.round(n.jitterMs) + 'ms');
      setRef(refs.loss, pad(n.lossIn.toFixed(1) + '/' + n.lossOut.toFixed(1) + '%', 8), level(n.lossMaxLevel));
    } else {
      setRef(refs.ping, n.state === 'established' ? '...' : n.state, 'ng-warn');
      setRef(refs.jitter, '-');
      setRef(refs.loss, pad('-', 8), 'ng-val');
    }
    setRef(refs.down, pad(n.downText.trim(), 5));
    setRef(refs.downPackets, Math.round(n.packetsDown) + '/s');
    setRef(refs.up, pad(n.upText.trim(), 5));
    setRef(refs.upPackets, Math.round(n.packetsUp) + '/s');
    setRef(refs.updates, Math.round(n.packetsDown) + '/' + Math.round(n.packetsUp));
    setRef(refs.recovered, Math.round(n.recovered) + '/s');
    setRef(refs.dropped, Math.round(n.skipped) + '/s', n.skipped > 0 ? 'ng-bad' : 'ng-val');
    setRef(refs.commands, c ? Math.round(c.commands) + '/s' : '-');
    setRef(refs.tick, c && c.tickHz > 0 ? Math.round(c.tickHz) : '-');
    if (e) {
      setRef(refs.error, e.corrections5s > 0 ? e.corrections5s + ' ' + e.peakUnits5s.toFixed(1) + 'u' : '0', level(e.level));
      setRef(refs.behind, Math.round(e.behindMs) + 'ms');
      const rate = Math.round(e.clockRate * 100);
      setRef(refs.clock, rate + '%', Math.abs(rate - 100) >= 3 ? 'ng-warn' : 'ng-val');
    } else {
      setRef(refs.error, '-', 'ng-val');
      setRef(refs.behind, '-');
      setRef(refs.clock, '-', 'ng-val');
    }
  }

  function updateNetGraph(ng) {
    if (!ng) {
      if (activeNgCorner !== -1) clearNetGraph();
      return;
    }

    const cornerIdx = Math.max(0, Math.min(3, ng.corner | 0));
    if (activeNgCorner !== cornerIdx) clearNetGraph();
    activeNgCorner = cornerIdx;

    const style = Math.max(0, Math.min(NG_STYLES.length - 1, ng.style | 0));
    const fontPx = Math.max(9, ng.fontPx | 0);
    const layoutKey = cornerIdx + '|' + style + '|' + (ng.perf ? 1 : 0) + '|' + (ng.net ? 1 : 0);
    if (!ngView || ngView.layoutKey !== layoutKey) {
      ngView = buildNetGraphView(corners[cornerIdx].netgraph, ng, style, layoutKey);
    } else if (ng.epoch !== undefined && ngView.lastEpoch === ng.epoch && ngView.fontPx === fontPx) {
      return;
    }
    if (ngView.fontPx !== fontPx) {
      ngView.panel.style.setProperty('--ng-px', fontPx + 'px');
      ngView.fontPx = fontPx;
    }
    ngView.lastEpoch = (ng.epoch !== undefined) ? ng.epoch : -1;
    setNetGraphValues(ng, ngView.refs, ngView.line);
    for (const draw of ngView.graphs) draw(ng, fontPx);
  }

  // =========================================================================
  // Demo Spectator HUD
  // =========================================================================

  let demoVisible = false;
  let demoLabel = '';
  let demoFontPx = -1;

  function updateDemo(demo) {
    if (!demo || !demo.label) {
      if (demoVisible) {
        demoHud.classList.add('hidden');
        demoVisible = false;
      }
      return;
    }
    const fontPx = Math.max(12, demo.fontPx | 0);
    if (demoFontPx !== fontPx) {
      demoHud.style.fontSize = fontPx + 'px';
      demoFontPx = fontPx;
    }
    if (demoLabel !== demo.label) {
      demoHud.textContent = demo.label;
      demoLabel = demo.label;
    }
    if (!demoVisible) {
      demoHud.classList.remove('hidden');
      demoVisible = true;
    }
  }

  // =========================================================================
  // IME Composition & Candidate Popup
  // =========================================================================

  let activeImeCorner = -1;
  let imeVisible = false;
  let imePanel = null;
  let imeBoxW = 200;
  let imeBoxH = 64;
  let imeLast = {
    scaleQ: -1,
    alphaQ: -1,
    modeBadge: '',
    compText: '',
    cursor: -1,
    targetStart: -1,
    targetEnd: -1,
    pageIndex: -1,
    pageCount: -1,
    selectedIndex: -1,
    candidates: [],
    anchorMode: '',
    anchorCorner: -1,
    anchorX: NaN,
    anchorBy0: NaN,
    anchorBy1: NaN,
    dispW: -1,
    dispH: -1,
    floatX: NaN,
    floatY: NaN,
    cornerTyQ: NaN,
  };

  function clearIme() {
    if (!imeVisible) return;
    imeFloating.classList.add('hidden');
    imeFloating.textContent = '';
    if (activeImeCorner >= 0) {
      corners[activeImeCorner].ime.textContent = '';
      activeImeCorner = -1;
    }
    imePanel = null;
    imeVisible = false;
    imeLast.scaleQ = -1;
    imeLast.alphaQ = -1;
    imeLast.anchorMode = '';
    imeLast.anchorCorner = -1;
    imeLast.candidates = [];
    imeLast.floatX = NaN;
    imeLast.floatY = NaN;
    imeLast.cornerTyQ = NaN;
  }

  function buildCompElement(compText, cursor, targetStart, targetEnd) {
    const comp = el('div', 'ime-comp');
    const text = compText || '';
    const len = text.length;
    const cPos = Math.max(0, Math.min(len, cursor | 0));
    const u0 = Math.max(0, Math.min(len, targetStart | 0));
    const u1 = Math.max(u0, Math.min(len, targetEnd | 0));

    // Split text at [0, u0, u1, len] and insert caret at cPos cleanly using textContent only.
    const cuts = Array.from(new Set([0, u0, u1, cPos, len])).sort((a, b) => a - b);
    for (let i = 0; i < cuts.length; ++i) {
      const pos = cuts[i];
      if (pos === cPos) comp.appendChild(el('span', 'ime-caret'));
      if (i + 1 < cuts.length) {
        const next = cuts[i + 1];
        if (next > pos) {
          const seg = text.slice(pos, next);
          const inTarget = (pos >= u0 && next <= u1 && u1 > u0);
          comp.appendChild(el('span', inTarget ? 'ime-target' : '', seg));
        }
      }
    }
    return comp;
  }

  function candsEqual(a, b) {
    if (a.length !== b.length) return false;
    for (let i = 0; i < a.length; ++i) {
      if (a[i] !== b[i]) return false;
    }
    return true;
  }

  function updateIme(ime, display) {
    if (!ime || ime.alpha <= 0.01) {
      clearIme();
      return;
    }

    const scale = Math.max(0.5, Math.min(2.5, Number(ime.scale) || 1.0));
    const scaleQ = Math.round(scale * 1000);
    const alpha = Math.max(0, Math.min(1, Number(ime.alpha) || 1.0));
    const alphaQ = Math.round(alpha * 1000);
    const modeBadge = ime.modeBadge || 'IME';
    const compText = ime.compText || '';
    const cursor = ime.cursor | 0;
    const targetStart = ime.targetStart | 0;
    const targetEnd = ime.targetEnd | 0;
    const pageIndex = ime.pageIndex | 0;
    const pageCount = ime.pageCount | 0;
    const selectedIndex = ime.selectedIndex | 0;
    const cands = Array.isArray(ime.candidates) ? ime.candidates : [];

    const anchor = ime.anchor || { mode: 'fallback' };
    const anchorMode = anchor.mode || 'fallback';
    const anchorCorner = anchorMode === 'corner' ? Math.max(0, Math.min(4, anchor.corner | 0)) : -1;
    const anchorX = anchor.x || 0;
    const anchorBy0 = anchor.by0 || 0;
    const anchorBy1 = anchor.by1 || 0;
    const dispW = (display && display.w) ? display.w : window.innerWidth;
    const dispH = (display && display.h) ? display.h : window.innerHeight;

    const contentChanged =
      !imeVisible || !imePanel ||
      imeLast.scaleQ !== scaleQ ||
      imeLast.modeBadge !== modeBadge ||
      imeLast.compText !== compText ||
      imeLast.cursor !== cursor ||
      imeLast.targetStart !== targetStart ||
      imeLast.targetEnd !== targetEnd ||
      imeLast.pageIndex !== pageIndex ||
      imeLast.pageCount !== pageCount ||
      imeLast.selectedIndex !== selectedIndex ||
      imeLast.anchorMode !== anchorMode ||
      imeLast.anchorCorner !== anchorCorner ||
      !candsEqual(imeLast.candidates, cands);

    const posOrAlphaChanged =
      contentChanged ||
      imeLast.alphaQ !== alphaQ ||
      imeLast.anchorX !== anchorX ||
      imeLast.anchorBy0 !== anchorBy0 ||
      imeLast.anchorBy1 !== anchorBy1 ||
      imeLast.dispW !== dispW ||
      imeLast.dispH !== dispH;

    if (!posOrAlphaChanged) {
      return;
    }

    if (contentChanged) {
      const panel = el('div', 'ime-panel');
      panel.style.setProperty('--iscale', (scaleQ / 1000).toFixed(3));
      panel.style.opacity = (alphaQ / 1000).toFixed(3);

      const top = el('div', 'ime-top');
      top.appendChild(el('span', 'ime-badge', modeBadge));
      top.appendChild(buildCompElement(compText, cursor, targetStart, targetEnd));
      if (pageCount > 1) {
        top.appendChild(el('span', 'ime-page', (pageIndex + 1) + '/' + pageCount));
      }
      panel.appendChild(top);

      if (cands.length > 0) {
        panel.appendChild(el('div', 'ime-divider'));
        const list = el('div', 'ime-cands');
        for (let i = 0; i < cands.length; ++i) {
          const item = el('span', 'ime-cand' + (i === selectedIndex ? ' selected' : ''));
          item.appendChild(el('span', 'ime-cand-idx', String(i + 1)));
          item.appendChild(el('span', 'ime-cand-txt', cands[i]));
          list.appendChild(item);
        }
        panel.appendChild(list);
      }

      if (anchorMode === 'corner') {
        imeFloating.classList.add('hidden');
        imeFloating.textContent = '';
        if (activeImeCorner !== -1 && activeImeCorner !== anchorCorner) {
          corners[activeImeCorner].ime.textContent = '';
        }
        activeImeCorner = anchorCorner;
        const slot = corners[anchorCorner].ime;
        slot.textContent = '';
        slot.appendChild(panel);
      } else {
        if (activeImeCorner >= 0) {
          corners[activeImeCorner].ime.textContent = '';
          activeImeCorner = -1;
        }
        imeFloating.textContent = '';
        imeFloating.appendChild(panel);
        imeFloating.classList.remove('hidden');

        // Measure only when composition/candidates/scale/mode actually changed.
        const rect = panel.getBoundingClientRect();
        imeBoxW = rect.width || 200;
        imeBoxH = rect.height || 64;
      }

      imePanel = panel;
      imeVisible = true;
      imeLast.scaleQ = scaleQ;
      imeLast.modeBadge = modeBadge;
      imeLast.compText = compText;
      imeLast.cursor = cursor;
      imeLast.targetStart = targetStart;
      imeLast.targetEnd = targetEnd;
      imeLast.pageIndex = pageIndex;
      imeLast.pageCount = pageCount;
      imeLast.selectedIndex = selectedIndex;
      imeLast.candidates = cands.slice();
      imeLast.anchorMode = anchorMode;
      imeLast.anchorCorner = anchorCorner;
      imeLast.floatX = NaN;
      imeLast.floatY = NaN;
      imeLast.cornerTyQ = NaN;
    } else if (imeLast.alphaQ !== alphaQ) {
      imePanel.style.opacity = (alphaQ / 1000).toFixed(3);
    }

    imeLast.alphaQ = alphaQ;
    imeLast.anchorX = anchorX;
    imeLast.anchorBy0 = anchorBy0;
    imeLast.anchorBy1 = anchorBy1;
    imeLast.dispW = dispW;
    imeLast.dispH = dispH;

    if (anchorMode === 'corner') {
      const tyQ = Math.round((1 - alpha) * 6 * scale * 10);
      if (imeLast.cornerTyQ !== tyQ) {
        imePanel.style.transform = tyQ === 0 ? 'none' : ('translate(0,' + (tyQ / 10).toFixed(1) + 'px)');
        imeLast.cornerTyQ = tyQ;
      }
      return;
    }

    const margin = Math.round(16 * scale);
    const gap = Math.round(6 * scale);

    let x = margin;
    let y = dispH - imeBoxH - margin;
    if (anchorMode === 'focus' || anchorMode === 'caret') {
      x = anchorX || margin;
      const belowY = anchorBy1 + gap;
      const aboveY = anchorBy0 - imeBoxH - gap;
      if (belowY + imeBoxH + margin <= dispH) y = belowY;
      else if (aboveY >= margin) y = aboveY;
      else y = ((dispH - anchorBy1) >= anchorBy0) ? belowY : aboveY;
    }

    x = Math.max(margin, Math.min(Math.max(margin, dispW - imeBoxW - margin), x));
    y = Math.max(margin, Math.min(Math.max(margin, dispH - imeBoxH - margin), y));
    y += (1 - alpha) * 6 * scale;
    const rx = Math.round(x);
    const ry = Math.round(y);
    if (imeLast.floatX !== rx || imeLast.floatY !== ry) {
      imeFloating.style.transform = 'translate(' + rx + 'px,' + ry + 'px)';
      imeLast.floatX = rx;
      imeLast.floatY = ry;
    }
  }

  // =========================================================================
  // Interface download (client/pageloadoverlay.cpp)
  // =========================================================================

  const loadRoot = document.getElementById('pageload');
  const loadLabel = loadRoot.querySelector('.pageload-label');
  const loadPct = loadRoot.querySelector('.pageload-pct');
  const loadFill = loadRoot.querySelector('.pageload-fill');

  function kb(n) {
    return n >= 1048576 ? (n / 1048576).toFixed(1) + ' MB' : Math.round(n / 1024) + ' KB';
  }

  function updatePageLoad(s, display) {
    loadRoot.classList.toggle('hidden', !s);
    if (!s) return;
    const f = Math.max(0, Math.min(1, Number(s.fraction) || 0));
    loadRoot.style.setProperty('--lscale', Math.max(0.75, Math.min(3, ((display && display.h) || 1080) / 1080)).toFixed(3));
    loadLabel.textContent = s.label + (s.total > 0 ? '  ' + kb(s.received) + ' / ' + kb(s.total) : '');
    loadPct.textContent = Math.floor(f * 100) + '%';
    loadFill.style.width = (f * 100).toFixed(1) + '%';
  }

  // =========================================================================
  // Main Entry Point (called from C++ via LockJSContext)
  // =========================================================================

  window.__nscnUpdateJson = function (raw) {
    let state;
    try {
      state = JSON.parse(raw);
    } catch (_) {
      return;
    }
    if (!state || typeof state !== 'object') return;
    updatePageLoad(state.pageload || null, state.display || null);
    updateNotices(state.notices || null);
    updateNetGraph(state.netgraph || null);
    updateDemo(state.demo || null);
    updateIme(state.ime || null, state.display || null);
  };
})();
