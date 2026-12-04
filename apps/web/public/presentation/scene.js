/* The canvas under the deck. 420 points rest on the drafting grid and assemble into a
   diagram on the sheets that have one: the flywheel, the six scarcities, the swarm, the loop.
   Each point follows a moving target through a damped spring on its offset from that
   target, so a formation tracks its sheet exactly while the transitions stay soft. */
(function () {
  'use strict';
  var noop = function () {};
  var app = document.getElementById('app');
  var deckEl = document.getElementById('deck');
  var canvas = document.getElementById('scene');
  var ctx = canvas && canvas.getContext ? canvas.getContext('2d') : null;
  if (!app || !ctx) { window.FWScene = { set: noop, push: noop, refresh: noop }; return; }

  var TAU = Math.PI * 2, N = 420;
  var mqReduce = window.matchMedia('(prefers-reduced-motion: reduce)');
  var W = 0, H = 0, dpr = 1, u = 14, px1 = 1, ox = 0, oy = 0;
  var col = { ink: '#10243a', dim: '#47607a', line: '#b7c7d5', frame: '#7d8fa1', accent: '#cf4410', paper: '#eef2f4',
    halo: 'rgba(207, 68, 16, .09)', halo0: 'rgba(207, 68, 16, 0)' };

  var ex = new Float32Array(N), ey = new Float32Array(N), evx = new Float32Array(N), evy = new Float32Array(N);
  var X = new Float32Array(N), Y = new Float32Array(N), SVX = new Float32Array(N), SVY = new Float32Array(N);
  var A = new Float32Array(N), SZ = new Float32Array(N), KD = new Uint8Array(N);
  var r1 = new Float32Array(N), r2 = new Float32Array(N), r3 = new Float32Array(N);
  (function () {
    var r = window.FW && window.FW.rng ? window.FW.rng(20261203) : Math.random;
    for (var i = 0; i < N; i++) { r1[i] = r(); r2[i] = r(); r3[i] = r(); }
  })();

  var cur = { type: 'field', el: null, slide: null }, prev = null, curAlpha = 1;
  var fresh = false, inited = false, time = 0, last = 0, raf = 0, readT = 0;
  var wheelAngle = 0, omega = 0.35, omegaBase = 0.35, boost = 0;
  var sweep = { on: false, x: 0, dir: 1 };
  var ptr = { on: false, x: 0, y: 0 };
  var o = { x: 0, y: 0, a: 0, s: 1, k: 0 };
  // How far the deck is between two sheets, 0 to 1. The grid and the field points slide one
  // major grid square per sheet, slower than the sheets, so the paper reads as further away.
  var panF = 0, lastPan = 1e9, frameEl = document.querySelector('.frame');

  function smooth(x) { x = x < 0 ? 0 : x > 1 ? 1 : x; return x * x * (3 - 2 * x); }
  function line(x1, y1, x2, y2) { ctx.beginPath(); ctx.moveTo(x1, y1); ctx.lineTo(x2, y2); ctx.stroke(); }
  function circle(x, y, r) { ctx.beginPath(); ctx.arc(x, y, r, 0, TAU); ctx.stroke(); }
  function arc(x, y, r, a0, a1) { ctx.beginPath(); ctx.arc(x, y, r, a0, a1); ctx.stroke(); }
  // a soft pool of the accent color behind a diagram, so it reads as lit
  function halo(cx, cy, r, al) {
    var g = ctx.createRadialGradient(cx, cy, r * 0.08, cx, cy, r);
    g.addColorStop(0, col.halo); g.addColorStop(1, col.halo0);
    ctx.globalAlpha = al; ctx.fillStyle = g;
    ctx.beginPath(); ctx.arc(cx, cy, r, 0, TAU); ctx.fill();
  }

  /* ---- field: the points sit on the 5u intersections of the drafting grid ---------- */
  var field = {
    sp: 70, cols: 1, rows: 1, n: 1,
    prep: function (R, dt) {
      var sp = u * 5, cols, rows;
      do {
        cols = Math.floor(W / 2 / sp) * 2 + 5;
        rows = Math.floor(H / 2 / sp) * 2 + 1;
        if (cols * rows > N) sp *= 1.2;
      } while (cols * rows > N);
      this.sp = sp; this.cols = cols; this.rows = rows; this.n = Math.max(1, cols * rows);
      if (sweep.on) {
        sweep.x -= sweep.dir * (W + u * 30) / 0.75 * dt;
        if (sweep.x < -u * 16 || sweep.x > W + u * 16) sweep.on = false;
      }
    },
    target: function (i) {
      var j = i % this.n, c = j % this.cols, r = (j / this.cols) | 0;
      o.x = W / 2 + (c - (this.cols - 1) / 2) * this.sp - panF * 2 * this.sp;
      o.y = H / 2 + (r - (this.rows - 1) / 2) * this.sp;
      var al = 0;
      if (i < this.n) {
        al = 0.065 + 0.03 * Math.sin(time * 0.5 - (o.x + o.y * 1.4) / (u * 20));
        if (sweep.on) { var d = (o.x - sweep.x) / (u * 8); al += 0.55 * Math.exp(-d * d); }
      }
      o.a = al; o.s = 1.2 * px1; o.k = 0;
    },
    draw: noop
  };

  /* ---- wheel: rim, spokes and hub turn; a ring of scale marks stays put -------------- */
  var wheel = {
    prep: noop,
    target: function (i, R) {
      var S = Math.min(R.w, R.h), cx = R.w / 2, cy = R.h / 2, th = wheelAngle;
      var r, ang, al = 0.9, sz = 1.5, k = 0, j;
      if (i < 148) {
        r = 0.4 * S; ang = i / 148 * TAU + th;
        if (i % 37 === 0) { k = 1; sz = 3.4; al = 1; }
      } else if (i < 258) {
        r = 0.345 * S; ang = (i - 148) / 110 * TAU + th; al = 0.7; sz = 1.25;
      } else if (i < 366) {
        j = i - 258;
        ang = ((j / 18) | 0) / 6 * TAU + th;
        r = (0.105 + (j % 18) / 17 * 0.215) * S; al = 0.8; sz = 1.3;
      } else if (i < 396) {
        r = 0.07 * S; ang = (i - 366) / 30 * TAU + th; sz = 1.2;
      } else {
        r = 0.455 * S; ang = (i - 396) / 24 * TAU - Math.PI / 2; al = 0.5; sz = 1.1;
      }
      o.x = cx + Math.cos(ang) * r; o.y = cy + Math.sin(ang) * r;
      o.a = al; o.s = sz * px1; o.k = k;
    },
    draw: function (R, al) {
      var S = Math.min(R.w, R.h), cx = R.x + R.w / 2, cy = R.y + R.h / 2, i, a;
      halo(cx, cy, S * 0.58, al);
      // center lines: the drafting convention for an axis of rotation
      ctx.lineWidth = 1; ctx.strokeStyle = col.dim; ctx.globalAlpha = al * 0.55;
      ctx.setLineDash([u * 1.2, u * 0.35, u * 0.2, u * 0.35]);
      line(cx - S * 0.5, cy, cx + S * 0.5, cy);
      line(cx, cy - S * 0.5, cx, cy + S * 0.5);
      ctx.setLineDash([]);
      ctx.strokeStyle = col.ink; ctx.globalAlpha = al * 0.8;
      circle(cx, cy, S * 0.418); circle(cx, cy, S * 0.327); circle(cx, cy, S * 0.095); circle(cx, cy, S * 0.03);
      ctx.globalAlpha = al * 0.4;
      for (i = 0; i < 6; i++) {
        a = wheelAngle + i * TAU / 6;
        line(cx + Math.cos(a) * S * 0.095, cy + Math.sin(a) * S * 0.095, cx + Math.cos(a) * S * 0.327, cy + Math.sin(a) * S * 0.327);
      }
      // direction of rotation
      var a0 = -1.25, a1 = -0.62, rr = S * 0.49, tx = cx + Math.cos(a1) * rr, ty = cy + Math.sin(a1) * rr, h = u * 0.75;
      ctx.strokeStyle = col.accent; ctx.fillStyle = col.accent; ctx.globalAlpha = al; ctx.lineWidth = 1.5;
      arc(cx, cy, rr, a0, a1);
      var dx = -Math.sin(a1), dy = Math.cos(a1);
      ctx.beginPath();
      ctx.moveTo(tx + dx * h * 0.55, ty + dy * h * 0.55);
      ctx.lineTo(tx - dx * h * 0.6 + dy * h * 0.42, ty - dy * h * 0.6 - dx * h * 0.42);
      ctx.lineTo(tx - dx * h * 0.6 - dy * h * 0.42, ty - dy * h * 0.6 + dx * h * 0.42);
      ctx.closePath(); ctx.fill();
    }
  };

  /* ---- hex: one crowded pool of labor, six small scarce nodes around it -------------- */
  var hex = {
    prep: noop,
    target: function (i, R) {
      var S = Math.min(R.w, R.h), cx = R.w / 2, cy = R.h / 2, j, node, na, ang, rr, ph;
      if (i < 300) {
        rr = (0.105 + 0.085 * Math.sqrt(r1[i])) * S;
        ang = r2[i] * TAU + time * (0.08 + 0.2 * r3[i]);
        o.x = cx + Math.cos(ang) * rr; o.y = cy + Math.sin(ang) * rr;
        o.a = 0.3 + 0.5 * r3[i]; o.s = (0.9 + 0.9 * r1[i]) * px1; o.k = 0;
      } else if (i < 384) {
        j = i - 300; node = (j / 14) | 0;
        na = -Math.PI / 2 + node * TAU / 6;
        ang = (j % 14) / 14 * TAU - time * 0.45;
        o.x = cx + Math.cos(na) * 0.29 * S + Math.cos(ang) * 0.04 * S;
        o.y = cy + Math.sin(na) * 0.29 * S + Math.sin(ang) * 0.04 * S;
        o.a = 0.95; o.s = 1.6 * px1; o.k = 1;
      } else {
        j = i - 384; node = j % 6;
        na = -Math.PI / 2 + node * TAU / 6;
        ph = (time * 0.2 + ((j / 6) | 0) / 6 + node * 0.13) % 1;
        rr = (0.2 + ph * 0.032) * S;
        o.x = cx + Math.cos(na) * rr; o.y = cy + Math.sin(na) * rr;
        o.a = Math.sin(ph * Math.PI) * 0.9; o.s = 1.3 * px1; o.k = 0;
      }
    },
    draw: function (R, al) {
      var S = Math.min(R.w, R.h), cx = R.x + R.w / 2, cy = R.y + R.h / 2, i, a, x, y;
      halo(cx, cy, S * 0.5, al);
      ctx.lineWidth = 1; ctx.strokeStyle = col.dim; ctx.globalAlpha = al * 0.6;
      circle(cx, cy, S * 0.2);
      ctx.setLineDash([u * 0.4, u * 0.4]);
      ctx.beginPath();
      for (i = 0; i <= 6; i++) {
        a = -Math.PI / 2 + i * TAU / 6;
        x = cx + Math.cos(a) * S * 0.29; y = cy + Math.sin(a) * S * 0.29;
        if (i) ctx.lineTo(x, y); else ctx.moveTo(x, y);
      }
      ctx.stroke();
      ctx.setLineDash([]);
      for (i = 0; i < 6; i++) {
        a = -Math.PI / 2 + i * TAU / 6;
        x = cx + Math.cos(a) * S * 0.29; y = cy + Math.sin(a) * S * 0.29;
        ctx.globalAlpha = al; ctx.fillStyle = col.paper;
        ctx.beginPath(); ctx.arc(x, y, S * 0.058, 0, TAU); ctx.fill();
        ctx.strokeStyle = col.accent; ctx.globalAlpha = al * 0.9;
        circle(x, y, S * 0.058);
      }
    }
  };

  /* ---- cells: files in one shared tree, agents holding reservations ----------------- */
  var cells = {
    cols: 8, rows: 5, P: 4.2,
    names: ['orange dog', 'yellow bird', 'green lake', 'blue castle', 'red fox', 'silver pine'],
    seq: [], ag: [], held: new Int8Array(40), gw: 1, gh: 1, g: 1,
    // Where agent a is at step n. The schedule comes from logic.js, where it is tested.
    cellAt: function (a, n) {
      if (!this.seq.length) {
        this.seq = window.FW && window.FW.reservations ? window.FW.reservations(512) : [[0, 3, 6, 32, 35, 38]];
      }
      return this.seq[n % this.seq.length][a];
    },
    prep: function (R) {
      var gw = R.w / this.cols, gh = R.h / this.rows, g = gw * 0.12, a, n, f, c0, c1, e, k;
      this.gw = gw; this.gh = gh; this.g = g;
      for (k = 0; k < 40; k++) this.held[k] = -1;
      for (a = 0; a < 6; a++) {
        var lt = time / this.P + a / 6 + 2;
        n = Math.floor(lt); f = lt - n;
        c0 = this.cellAt(a, n % 512); c1 = this.cellAt(a, (n + 1) % 512);
        e = f < 0.8 ? 0 : smooth((f - 0.8) / 0.2);
        var x0 = (c0 % 8) * gw, y0 = ((c0 / 8) | 0) * gh, x1 = (c1 % 8) * gw, y1 = ((c1 / 8) | 0) * gh;
        this.ag[a] = { x: x0 + (x1 - x0) * e, y: y0 + (y1 - y0) * e, moving: f >= 0.8 };
        if (f < 0.8) this.held[c0] = a;
      }
    },
    target: function (i) {
      var gw = this.gw, gh = this.gh, g = this.g, j, a, q, s;
      if (i < 360) {
        var cell = (i / 9) | 0;
        q = i % 9;
        var ln = q < 4 ? 0 : q < 6 ? 1 : 2, idx = q < 4 ? q : q < 6 ? q - 4 : q - 6;
        var x0 = (cell % 8) * gw + g / 2 + gw * 0.16, y0 = ((cell / 8) | 0) * gh + g / 2 + gh * 0.26;
        var held = this.held[cell] >= 0;
        o.x = x0 + (ln === 1 ? gw * 0.1 : 0) + idx * gw * 0.15 + (held ? Math.sin(time * 7 + i) * 0.7 : 0);
        o.y = y0 + ln * gh * 0.2;
        o.a = held ? 0.95 : 0.38; o.s = (held ? 1.5 : 1.2) * px1; o.k = 0;
      } else if (i < 408) {
        j = i - 360; a = (j / 8) | 0;
        var A0 = this.ag[a], w = gw - g, h = gh - g, L = 2 * (w + h);
        s = (((j % 8) / 8 + time * 0.09) % 1) * L;
        var bx = A0.x + g / 2, by = A0.y + g / 2;
        if (s < w) { o.x = bx + s; o.y = by; }
        else if (s < w + h) { o.x = bx + w; o.y = by + s - w; }
        else if (s < 2 * w + h) { o.x = bx + w - (s - w - h); o.y = by + h; }
        else { o.x = bx; o.y = by + h - (s - 2 * w - h); }
        o.a = 1; o.s = 1.7 * px1; o.k = 1;
      } else {
        // a message in flight from one agent to another
        j = i - 408;
        var per = 2.8, lt = time / per + j * 0.37, cyc = Math.floor(lt), f = lt - cyc;
        var from = (j + cyc * 5) % 6, to = (from + 1 + ((j + cyc) % 5)) % 6;
        var p = smooth(f / 0.55), F = this.ag[from], T = this.ag[to];
        o.x = F.x + gw / 2 + (T.x - F.x) * p;
        o.y = F.y + gh / 2 + (T.y - F.y) * p - Math.sin(p * Math.PI) * gh * 0.35;
        o.a = f < 0.55 ? Math.sin(p * Math.PI) : 0; o.s = 1.5 * px1; o.k = 1;
      }
    },
    draw: function (R, al) {
      var gw = this.gw, gh = this.gh, g = this.g, k, a;
      ctx.lineWidth = 1; ctx.strokeStyle = col.frame; ctx.globalAlpha = al * 0.7;
      for (k = 0; k < 40; k++) {
        ctx.strokeRect(R.x + (k % 8) * gw + g / 2, R.y + ((k / 8) | 0) * gh + g / 2, gw - g, gh - g);
      }
      ctx.font = '500 ' + (0.76 * u).toFixed(1) + 'px "IBM Plex Mono", ui-monospace, monospace';
      ctx.textAlign = 'start'; ctx.textBaseline = 'bottom';
      for (a = 0; a < this.ag.length; a++) {
        var A0 = this.ag[a], x = R.x + A0.x + g / 2 - 3, y = R.y + A0.y + g / 2 - 3;
        ctx.strokeStyle = col.accent; ctx.globalAlpha = al; ctx.lineWidth = 1.5;
        ctx.setLineDash([u * 0.45, u * 0.3]);
        ctx.strokeRect(x, y, gw - g + 6, gh - g + 6);
        ctx.setLineDash([]);
        ctx.fillStyle = col.ink; ctx.globalAlpha = al * (A0.moving ? 0.5 : 1);
        ctx.fillText(this.names[a], x, y - 2);
      }
    }
  };

  /* ---- orbit: a wide stream narrows at each gate; what survives lands in the middle,
          and the loop turns faster as that pile grows ---------------------------------- */
  var orbit = {
    phase: 0.1, pile: 0, kept: 0, speed: 0.055, vis: new Uint8Array(80),
    enter: function () { this.pile = 0; this.kept = 0; for (var i = 0; i < 80; i++) this.vis[i] = 0; },
    prep: function (R, dt) {
      this.speed = 0.055 * (1 + 0.9 * Math.min(1, this.pile / 80));
      this.phase += this.speed * dt;
      this.kept += dt * 340 * 0.1 * this.speed;
      this.pile = Math.min(80, this.kept);
    },
    target: function (i, R) {
      var S = Math.min(R.w, R.h), cx = R.w / 2, cy = R.h / 2, Rl = 0.3 * S;
      if (i >= 340) {
        var j = i - 340, d = S * 0.026;
        o.x = cx + ((j % 10) - 4.5) * d; o.y = cy + (3.5 - ((j / 10) | 0)) * d;
        var show = j < Math.floor(this.pile);
        if (show && !this.vis[j]) {
          this.vis[j] = 1;
          if (!mqReduce.matches && inited) {
            ex[i] = cx + Math.cos(0.75 * Math.PI) * Rl - o.x; ey[i] = cy + Math.sin(0.75 * Math.PI) * Rl - o.y;
            evx[i] = 0; evy[i] = 0;
          }
        }
        o.a = show ? 1 : 0; o.s = 1.7 * px1; o.k = 1;
        return;
      }
      var p = (this.phase + r2[i]) % 1, sv = r1[i], lat = r3[i] * 2 - 1, sg = lat >= 0 ? 1 : -1;
      var ang = -0.75 * Math.PI + p * TAU, rr = Rl, al = 0.85, k = 0, sz = 1.3, f;
      if (p < 0.25) {
        rr = Rl + lat * 0.085 * S * smooth(p / 0.07);
        al = 0.85 * Math.min(1, p / 0.02);
      } else if (p < 0.5) {
        if (sv < 0.3) { rr = Rl + lat * S * (0.085 - 0.05 * smooth((p - 0.25) / 0.05)); }
        else { f = (p - 0.25) / 0.07; rr = Rl + lat * 0.085 * S + sg * f * 0.07 * S; al = 0.85 * Math.max(0, 1 - f); }
      } else if (p < 0.75) {
        if (sv < 0.1) { rr = Rl + lat * S * (0.035 - 0.027 * smooth((p - 0.5) / 0.05)); k = 1; sz = 1.7; al = 1; }
        else if (sv < 0.3) { f = (p - 0.5) / 0.07; rr = Rl + lat * 0.035 * S + sg * f * 0.07 * S; al = 0.85 * Math.max(0, 1 - f); }
        else al = 0;
      } else if (sv < 0.1 && p < 0.9) {
        f = smooth((p - 0.75) / 0.15);
        var sx = cx + Math.cos(0.75 * Math.PI) * Rl, sy = cy + Math.sin(0.75 * Math.PI) * Rl;
        o.x = sx + (cx - sx) * f; o.y = sy + (cy - sy) * f;
        o.a = 1 - f * f; o.s = 1.7 * px1; o.k = 1;
        return;
      } else {
        al = 0;
      }
      o.x = cx + Math.cos(ang) * rr; o.y = cy + Math.sin(ang) * rr;
      o.a = al; o.s = sz * px1; o.k = k;
    },
    draw: function (R, al) {
      var S = Math.min(R.w, R.h), cx = R.x + R.w / 2, cy = R.y + R.h / 2, Rl = 0.3 * S, i, a;
      var w = [0.085, 0.035, 0.008], pad = u * 0.45;
      halo(cx, cy, S * 0.5, al);
      ctx.lineWidth = 1; ctx.strokeStyle = col.dim; ctx.globalAlpha = al * 0.6;
      for (i = 0; i < 3; i++) {
        a = -0.75 * Math.PI + i * TAU / 4;
        arc(cx, cy, Rl + w[i] * S + pad, a, a + TAU / 4);
        arc(cx, cy, Rl - w[i] * S - pad, a, a + TAU / 4);
      }
      ctx.setLineDash([u * 0.35, u * 0.45]);
      arc(cx, cy, Rl, 0.75 * Math.PI, 1.25 * Math.PI);
      ctx.setLineDash([]);
      ctx.strokeStyle = col.ink; ctx.globalAlpha = al; ctx.lineWidth = 1.5;
      for (i = 0; i < 4; i++) {
        a = -0.75 * Math.PI + i * TAU / 4;
        line(cx + Math.cos(a) * (Rl - 0.105 * S), cy + Math.sin(a) * (Rl - 0.105 * S), cx + Math.cos(a) * (Rl + 0.105 * S), cy + Math.sin(a) * (Rl + 0.105 * S));
      }
      var d = S * 0.026, bw = d * 10.7, bh = d * 8.7;
      ctx.strokeStyle = col.accent; ctx.lineWidth = 1;
      ctx.strokeRect(cx - bw / 2, cy - bh / 2, bw, bh);
      // how much the loop has kept so far
      ctx.fillStyle = col.dim; ctx.globalAlpha = al;
      ctx.font = '500 ' + (0.78 * u).toFixed(1) + 'px "IBM Plex Mono", ui-monospace, monospace';
      ctx.textAlign = 'center'; ctx.textBaseline = 'top';
      ctx.fillText(Math.floor(this.kept) + ' kept', cx, cy + bh / 2 + u * 0.45);
      ctx.textAlign = 'start';
    }
  };

  var scenes = { field: field, wheel: wheel, hex: hex, cells: cells, orbit: orbit };

  function rectOf(sc) {
    if (!sc.el) return { x: 0, y: 0, w: W, h: H };
    var r = sc.el.getBoundingClientRect();
    return { x: r.left - ox, y: r.top - oy, w: r.width, h: r.height };
  }

  var probe = document.createElement('i');
  probe.setAttribute('aria-hidden', 'true');
  probe.style.cssText = 'position:absolute;left:0;top:0;width:calc(var(--u) * 100);height:0;visibility:hidden;pointer-events:none';
  app.appendChild(probe);

  function readColors() {
    var cs = getComputedStyle(app);
    Object.keys(col).forEach(function (k) {
      var v = cs.getPropertyValue('--' + k).trim();
      if (v) col[k] = v;
    });
  }
  function measure() {
    var r = canvas.getBoundingClientRect();
    ox = r.left; oy = r.top;
    var w = Math.max(1, Math.round(r.width)), h = Math.max(1, Math.round(r.height));
    var d = Math.min(2, window.devicePixelRatio || 1);
    if (w !== W || h !== H || d !== dpr) {
      W = w; H = h; dpr = d;
      canvas.width = Math.round(W * dpr); canvas.height = Math.round(H * dpr);
    }
    var pu = probe.getBoundingClientRect().width / 100;
    if (pu > 0) u = pu;
    px1 = Math.max(0.85, u / 14);
  }

  function readout() {
    if (!cur.slide) return;
    var el = cur.slide.querySelector('.omega');
    if (!el) return;
    var w = mqReduce.matches ? omegaBase : omega, e = (w / 0.35) * (w / 0.35);
    var txt = 'ω ' + w.toFixed(2) + ' rad/s';
    if (e > 1.15) txt += '\n' + (e < 10 ? e.toFixed(1) : String(Math.round(e))) + '× its starting energy';
    if (el.textContent !== txt) el.textContent = txt;
  }

  function paint(R) {
    var i, k;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, W, H);
    if (prev && prev.alpha > 0.01) { scenes[prev.type].draw(rectOf(prev), prev.alpha); ctx.setLineDash([]); }
    scenes[cur.type].draw(R, curAlpha);
    ctx.setLineDash([]);
    ctx.fillStyle = col.accent;
    for (i = 0; i < N; i++) {
      if (KD[i] !== 1 || A[i] < 0.05) continue;
      ctx.globalAlpha = (A[i] > 1 ? 1 : A[i]) * 0.15;
      ctx.beginPath(); ctx.arc(X[i], Y[i], SZ[i] * 3.4, 0, TAU); ctx.fill();
    }
    for (k = 0; k < 2; k++) {
      ctx.fillStyle = k ? col.accent : col.ink;
      for (i = 0; i < N; i++) {
        if (KD[i] !== k || A[i] < 0.012) continue;
        ctx.globalAlpha = A[i] > 1 ? 1 : A[i];
        ctx.beginPath(); ctx.arc(X[i], Y[i], SZ[i], 0, TAU); ctx.fill();
      }
    }
    ctx.globalAlpha = 1;
  }

  function step(dt) {
    var S = scenes[cur.type], R = rectOf(cur), i, k, ax, ay, x, y, d2, d, f;
    var K = 42, C = 11.5, pr = u * 7, pr2 = pr * pr, lim = 1400;
    var fr = deckEl ? deckEl.scrollLeft / (deckEl.clientWidth || 1) : 0, gp;
    panF = fr - Math.floor(fr);
    if (panF < 0.002 || panF > 0.998) panF = 0;
    gp = -panF * u * 10;
    if (frameEl && Math.abs(gp - lastPan) > 0.05) { lastPan = gp; frameEl.style.setProperty('--pan', gp.toFixed(1) + 'px'); }
    boost *= Math.exp(-dt / 10);
    omega += (omegaBase + boost - omega) * Math.min(1, dt * 1.4);
    wheelAngle = (wheelAngle + omega * dt) % TAU;
    S.prep(R, dt);
    for (i = 0; i < N; i++) {
      S.target(i, R);
      if (!inited) {
        ex[i] = ey[i] = evx[i] = evy[i] = 0; A[i] = o.a; SZ[i] = o.s;
        X[i] = R.x + o.x; Y[i] = R.y + o.y;
      } else if (fresh) {
        ex[i] = X[i] - (R.x + o.x); ey[i] = Y[i] - (R.y + o.y);
        evx[i] = SVX[i] > lim ? lim : SVX[i] < -lim ? -lim : SVX[i];
        evy[i] = SVY[i] > lim ? lim : SVY[i] < -lim ? -lim : SVY[i];
      }
      k = K * (0.55 + 0.9 * r1[i]);
      ax = -k * ex[i] - C * evx[i]; ay = -k * ey[i] - C * evy[i];
      if (ptr.on) {
        x = X[i] - ptr.x; y = Y[i] - ptr.y; d2 = x * x + y * y;
        if (d2 < pr2) { d = Math.sqrt(d2) + 0.01; f = (1 - d / pr) * 2600; ax += x / d * f; ay += y / d * f; }
      }
      evx[i] += ax * dt; evy[i] += ay * dt;
      ex[i] += evx[i] * dt; ey[i] += evy[i] * dt;
      x = R.x + o.x + ex[i]; y = R.y + o.y + ey[i];
      SVX[i] = (x - X[i]) / dt; SVY[i] = (y - Y[i]) / dt;
      X[i] = x; Y[i] = y;
      f = Math.min(1, dt * 7);
      A[i] += (o.a - A[i]) * f; SZ[i] += (o.s - SZ[i]) * f; KD[i] = o.k;
    }
    inited = true; fresh = false;
    curAlpha += (1 - curAlpha) * Math.min(1, dt * 3.5);
    if (prev) { prev.alpha -= dt * 3.5; if (prev.alpha <= 0) prev = null; }
    paint(R);
  }

  function frame(now) {
    raf = 0;
    var t = now / 1000, dt = last ? t - last : 0.016;
    last = t;
    if (dt > 0.05) dt = 0.05;
    if (dt <= 0) dt = 0.001;
    time += dt;
    step(dt);
    if (t - readT > 0.2) { readT = t; readout(); }
    if (!mqReduce.matches && !document.hidden) raf = requestAnimationFrame(frame);
  }

  // Reduced motion: one still drawing, redrawn only when the sheet, size or theme changes.
  function renderStatic() {
    var S = scenes[cur.type], R, i;
    measure();
    time = 4.2; wheelAngle = 0.3; omega = omegaBase; sweep.on = false; ptr.on = false;
    panF = 0;
    if (frameEl && lastPan !== 0) { lastPan = 0; frameEl.style.setProperty('--pan', '0px'); }
    if (cur.type === 'orbit') { orbit.pile = 52; orbit.kept = 52; orbit.phase = 0.37; }
    R = rectOf(cur);
    S.prep(R, 0);
    for (i = 0; i < N; i++) {
      S.target(i, R);
      ex[i] = ey[i] = evx[i] = evy[i] = 0;
      X[i] = R.x + o.x; Y[i] = R.y + o.y; A[i] = o.a; SZ[i] = o.s; KD[i] = o.k;
    }
    inited = true; fresh = false; curAlpha = 1; prev = null;
    paint(R);
    readout();
  }
  var staticQueued = false;
  function queueStatic() {
    if (staticQueued) return;
    staticQueued = true;
    requestAnimationFrame(function () { staticQueued = false; if (mqReduce.matches) renderStatic(); });
  }
  function kick() {
    if (mqReduce.matches) { if (raf) { cancelAnimationFrame(raf); raf = 0; } queueStatic(); return; }
    if (!raf && !document.hidden) { last = 0; raf = requestAnimationFrame(frame); }
  }

  function set(slide, dir) {
    var type = slide.getAttribute('data-scene') || 'field';
    if (!scenes[type]) type = 'field';
    var el = type === 'field' ? null : slide.querySelector('.stage');
    if (type !== 'field' && !el) type = 'field';
    var om = parseFloat(slide.getAttribute('data-omega'));
    if (!isNaN(om)) omegaBase = om;
    var same = cur.type === type && cur.el === el;
    if (!same) {
      if (inited) { prev = { type: cur.type, el: cur.el, alpha: curAlpha }; fresh = true; curAlpha = 0; }
      if (scenes[type].enter) scenes[type].enter();
    } else if (type === 'field' && inited && dir) {
      sweep.on = true; sweep.dir = dir; sweep.x = dir > 0 ? W + u * 12 : -u * 12;
    }
    cur = { type: type, el: el, slide: slide };
    readout();
    kick();
  }
  function push() {
    boost = Math.min(8.5, boost + 0.9);
    kick();
  }
  function refresh() { readColors(); measure(); kick(); }

  if (window.ResizeObserver) new ResizeObserver(function () { measure(); kick(); }).observe(app);
  window.addEventListener('resize', function () { measure(); kick(); });
  document.addEventListener('visibilitychange', function () { if (!document.hidden) kick(); });
  if (mqReduce.addEventListener) mqReduce.addEventListener('change', kick);
  var mqDark = window.matchMedia('(prefers-color-scheme: dark)');
  if (mqDark.addEventListener) mqDark.addEventListener('change', refresh);
  if (window.MutationObserver) {
    new MutationObserver(refresh).observe(document.documentElement, { attributes: true, attributeFilter: ['data-theme', 'class', 'style'] });
  }
  if (deckEl) deckEl.addEventListener('scroll', function () { if (mqReduce.matches) queueStatic(); }, { capture: true, passive: true });
  app.addEventListener('pointermove', function (e) {
    if (e.pointerType !== 'mouse' || mqReduce.matches) { ptr.on = false; return; }
    ptr.on = true; ptr.x = e.clientX - ox; ptr.y = e.clientY - oy;
  }, { passive: true });
  app.addEventListener('pointerleave', function () { ptr.on = false; });
  if (document.fonts && document.fonts.ready) document.fonts.ready.then(function () { measure(); kick(); });

  readColors();
  measure();
  window.FWScene = { set: set, push: push, refresh: refresh };
  kick();
})();
