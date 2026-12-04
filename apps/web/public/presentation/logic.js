/* Pure logic for the three small simulations in the deck. No DOM in here, so the same
   file runs in the browser (as window.FW) and under node for testing. */
(function (root) {
  'use strict';

  // mulberry32: a small seeded generator, so a "draw" can be repeated exactly.
  function rng(seed) {
    var a = seed >>> 0;
    return function () {
      a = (a + 0x6D2B79F5) >>> 0;
      var t = a;
      t = Math.imul(t ^ (t >>> 15), t | 1);
      t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }
  function gauss(r) {
    var u = 0;
    while (u === 0) u = r();
    return Math.sqrt(-2 * Math.log(u)) * Math.cos(2 * Math.PI * r());
  }
  function mean(xs) {
    if (!xs.length) return 0;
    var s = 0;
    for (var i = 0; i < xs.length; i++) s += xs[i];
    return s / xs.length;
  }

  /* ---- 1. How much fits in one context window ------------------------------------ */
  function calc(planLines, expansion, tokensPerLine, windowTokens) {
    var tpl = tokensPerLine || 12, win = windowTokens || 1e6;
    var planTok = planLines * tpl;
    var codeLines = planLines * expansion;
    var codeTok = codeLines * tpl;
    return {
      planTok: planTok, planFrac: planTok / win,
      codeLines: codeLines, codeTok: codeTok, windows: codeTok / win
    };
  }

  /* ---- 2. Blend everything, or let a judge pick ----------------------------------
     Each contributor proposes ten ideas with an invented quality score. The weak model is
     worse on average and more varied. Every model draws from its own stream, so switching
     one contributor on or off never changes what the others proposed. */
  var MODELS = [
    { id: 'A', name: "The arbiter's own plan", mean: 63, sd: 13 },
    { id: 'B', name: 'Model B', mean: 61, sd: 14 },
    { id: 'C', name: 'Model C', mean: 59, sd: 15 },
    { id: 'W', name: 'Weak model', mean: 37, sd: 22 }
  ];
  function ideasFor(seed) {
    var out = [];
    MODELS.forEach(function (m, mi) {
      var r = rng((seed * 7919 + mi * 104729 + 13) >>> 0);
      for (var i = 0; i < 10; i++) {
        var q = Math.round(m.mean + m.sd * gauss(r));
        out.push({ m: m.id, i: i, q: Math.max(3, Math.min(97, q)) });
      }
    });
    return out;
  }
  function judge(seed, on, pick) {
    var k = pick || 10;
    var all = ideasFor(seed);
    var live = all.filter(function (d) { return d.m === 'A' || on[d.m]; });
    var ranked = live.slice().sort(function (a, b) {
      return b.q - a.q || (a.m < b.m ? -1 : a.m > b.m ? 1 : a.i - b.i);
    });
    var picks = ranked.slice(0, k);
    var key = {};
    picks.forEach(function (d) { key[d.m + d.i] = true; });
    var byModel = {};
    picks.forEach(function (d) { byModel[d.m] = (byModel[d.m] || 0) + 1; });
    return {
      ideas: all.map(function (d) {
        return { m: d.m, i: d.i, q: d.q, live: d.m === 'A' || !!on[d.m], picked: !!key[d.m + d.i] };
      }),
      blend: mean(live.map(function (d) { return d.q; })),
      judged: mean(picks.map(function (d) { return d.q; })),
      byModel: byModel
    };
  }

  /* ---- 3. Which bead next ---------------------------------------------------------
     Seventeen tasks of equal length. Three chores labeled P3 form a chain, and eight
     tasks wait behind that chain. Six more tasks are independent and labeled important. */
  var DAG = [
    { id: 'c1', p: 3, deps: [] },
    { id: 'c2', p: 3, deps: ['c1'] },
    { id: 'c3', p: 3, deps: ['c2'] },
    { id: 'd1', p: 1, deps: ['c3'] },
    { id: 'd2', p: 1, deps: ['c3'] },
    { id: 'd3', p: 1, deps: ['c3'] },
    { id: 'd4', p: 1, deps: ['c3'] },
    { id: 'e1', p: 1, deps: ['d1', 'd2'] },
    { id: 'e2', p: 1, deps: ['d3', 'd4'] },
    { id: 'f1', p: 0, deps: ['e1', 'e2'] },
    { id: 'g1', p: 0, deps: ['f1'] },
    { id: 'a1', p: 0, deps: [] },
    { id: 'a2', p: 0, deps: [] },
    { id: 'a3', p: 0, deps: [] },
    { id: 'a4', p: 1, deps: [] },
    { id: 'a5', p: 1, deps: [] },
    { id: 'a6', p: 2, deps: [] }
  ];
  // How many tasks sit downstream of each task (its transitive dependents).
  function downstream() {
    var kids = {}, memo = {};
    DAG.forEach(function (n) { kids[n.id] = []; });
    DAG.forEach(function (n) { n.deps.forEach(function (d) { kids[d].push(n.id); }); });
    function walk(id) {
      if (memo[id]) return memo[id];
      var seen = {};
      kids[id].forEach(function (k) {
        seen[k] = true;
        Object.keys(walk(k)).forEach(function (x) { seen[x] = true; });
      });
      memo[id] = seen;
      return seen;
    }
    var out = {};
    DAG.forEach(function (n) { out[n.id] = Object.keys(walk(n.id)).length; });
    return out;
  }
  // policy 'prio': lowest priority number first. policy 'unb': most downstream tasks first.
  function schedule(agents, policy) {
    var down = downstream(), done = {}, ticks = [], idle = 0, left = DAG.length;
    var order = {};
    DAG.forEach(function (n, i) { order[n.id] = i; });
    while (left > 0 && ticks.length < 200) {
      var ready = DAG.filter(function (n) {
        return !done[n.id] && n.deps.every(function (d) { return done[d]; });
      });
      ready.sort(function (a, b) {
        if (policy === 'unb') return down[b.id] - down[a.id] || a.p - b.p || order[a.id] - order[b.id];
        return a.p - b.p || order[a.id] - order[b.id];
      });
      var take = ready.slice(0, agents).map(function (n) { return n.id; });
      take.forEach(function (id) { done[id] = true; });
      left -= take.length;
      idle += agents - take.length;
      ticks.push(take);
    }
    return { ticks: ticks, idle: idle };
  }
  // The longest dependency chain: no number of agents can finish in fewer ticks.
  function criticalPath() {
    var memo = {}, byId = {};
    DAG.forEach(function (n) { byId[n.id] = n; });
    function depth(id) {
      if (memo[id]) return memo[id];
      var d = 1;
      byId[id].deps.forEach(function (p) { d = Math.max(d, depth(p) + 1); });
      memo[id] = d;
      return d;
    }
    var best = 0;
    DAG.forEach(function (n) { best = Math.max(best, depth(n.id)); });
    return best;
  }

  /* ---- 4. Who holds which file --------------------------------------------------------
     Six agents on an 8 by 5 grid of files, numbered 0 to 39. Each row of the result is one
     step: the cell every agent holds. Two reservations never touch, even at a corner, and
     that holds while some agents have moved to the next step and others have not. An agent
     moves at most three cells when it can, and stays where it is when nothing else is free. */
  function reservations(steps) {
    var seq = [];
    function far(a, b) {
      return Math.max(Math.abs((a % 8) - (b % 8)), Math.abs(((a / 8) | 0) - ((b / 8) | 0))) >= 2;
    }
    var start = [0, 3, 6, 32, 35, 38];
    for (var m = 0; m < steps; m++) {
      var r = rng(977 + m * 31), row = [], prev = m ? seq[m - 1] : null;
      for (var b = 0; b < 6; b++) {
        var c = -1;
        for (var tries = 0; prev && tries < 400 && c < 0; tries++) {
          var cand = (r() * 40) | 0, ok = cand !== prev[b], k;
          for (k = 0; k < row.length && ok; k++) ok = far(cand, row[k]);
          for (k = 0; k < 6 && ok; k++) if (k !== b) ok = far(cand, prev[k]);
          if (ok && tries < 200) {
            ok = Math.abs((cand % 8) - (prev[b] % 8)) + Math.abs(((cand / 8) | 0) - ((prev[b] / 8) | 0)) <= 3;
          }
          if (ok) c = cand;
        }
        row.push(c < 0 ? (prev ? prev[b] : start[b]) : c);
      }
      seq.push(row);
    }
    return seq;
  }

  var api = {
    rng: rng, calc: calc, MODELS: MODELS, judge: judge,
    DAG: DAG, downstream: downstream, schedule: schedule, criticalPath: criticalPath,
    reservations: reservations
  };
  root.FW = api;
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
})(typeof window !== 'undefined' ? window : globalThis);
