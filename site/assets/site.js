(() => {
'use strict';

const TAU = Math.PI * 2, PI = Math.PI;
const clamp = (x, a, b) => Math.min(b, Math.max(a, x));
const lerp = (a, b, t) => a + (b - a) * t;
const hex = h => { h = h.replace('#', ''); return [parseInt(h.slice(0, 2), 16), parseInt(h.slice(2, 4), 16), parseInt(h.slice(4, 6), 16)]; };
const mix = (a, b, t) => [lerp(a[0], b[0], t), lerp(a[1], b[1], t), lerp(a[2], b[2], t)];
const rgba = (c, a) => `rgba(${c[0] | 0},${c[1] | 0},${c[2] | 0},${clamp(a, 0, 1).toFixed(3)})`;
const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)').matches;

const C = {
  coral: hex('#FF3B6B'), rose: hex('#F43F5E'), magenta: hex('#D946EF'), violet: hex('#8B5CF6'),
  cyan: hex('#06B6D4'), azure: hex('#3B82F6'), emerald: hex('#10B981'), white: [255, 255, 255]
};
const PALETTE = {
  disconnected: [C.coral, C.violet, hex('#F43F5E')],
  connecting: [C.violet, C.magenta, hex('#6366F1')],
  connected: [C.cyan, C.azure, C.violet],
  error: [C.rose, hex('#FF4D6D'), hex('#FF9E00')]
};
const STRAIN = {
  p: [C.violet, hex('#F43F5E'), hex('#FF2442')],
  s: [C.magenta, hex('#FF5E3A'), hex('#FF7B00')],
  a: [hex('#6366F1'), hex('#EC4899'), hex('#FFBE0B')]
};
const ms3 = (st, t) => { t = clamp(t, 0, 1); return t < .5 ? mix(st[0], st[1], t * 2) : mix(st[1], st[2], (t - .5) * 2); };

const Curves = {
  linear: t => t,
  easeOutCubic: t => 1 - Math.pow(1 - t, 3),
  easeInCubic: t => t * t * t,
  easeInOutCubic: t => t < .5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2,
  easeOutBack: t => { const c1 = 1.70158, c3 = c1 + 1; return 1 + c3 * Math.pow(t - 1, 3) + c1 * Math.pow(t - 1, 2); }
};

class Val {
  constructor(v, dur) { this.v = v; this.from = v; this.to = v; this.t0 = 0; this.dur = dur; this.curve = Curves.linear; this.active = false; this.onDone = null; }
  get value() {
    if (!this.active) return this.v;
    const t = clamp((performance.now() - this.t0) / this.dur, 0, 1);
    const v = this.from + (this.to - this.from) * this.curve(t);
    if (t >= 1) { this.active = false; this.v = this.to; const cb = this.onDone; this.onDone = null; if (cb) cb(); }
    return v;
  }
  set(v) { this.active = false; this.onDone = null; this.v = v; }
  animateTo(to, { duration = this.dur, curve = Curves.linear, onDone = null } = {}) {
    this.from = this.value; this.to = to; this.t0 = performance.now();
    this.dur = Math.max(1, duration); this.curve = curve; this.active = true; this.onDone = onDone;
  }
}

const CAN_FILTER = (() => { try { const c = document.createElement('canvas').getContext('2d'); c.filter = 'blur(2px)'; return c.filter === 'blur(2px)'; } catch (e) { return false; } })();
function blurred(ctx, px, fn) {
  if (px > .3 && CAN_FILTER) { ctx.save(); ctx.filter = `blur(${px.toFixed(2)}px)`; fn(); ctx.restore(); }
  else fn();
}
function sweep(ctx, cx, cy, rot, stops, r) {
  let g;
  if (ctx.createConicGradient) g = ctx.createConicGradient(rot, cx, cy);
  else g = ctx.createLinearGradient(cx + Math.cos(rot) * r, cy + Math.sin(rot) * r, cx - Math.cos(rot) * r, cy - Math.sin(rot) * r);
  for (const [o, c] of stops) g.addColorStop(o, c);
  return g;
}
function wavePath(cx, cy, R, amp, fa, fb, fc, pa, pb, pc) {
  const N = 72, pts = new Array(N);
  for (let i = 0; i < N; i++) {
    const th = (i / N) * TAU;
    const w = .50 * Math.sin(th * fa + pa) + .32 * Math.cos(th * fb + pb) + .18 * Math.sin(th * fc + pc);
    const r = R + amp * w;
    pts[i] = [cx + r * Math.cos(th), cy + r * Math.sin(th)];
  }
  const p = new Path2D(), l = pts[N - 1], f = pts[0];
  p.moveTo((l[0] + f[0]) / 2, (l[1] + f[1]) / 2);
  for (let i = 0; i < N; i++) {
    const c = pts[i], n = pts[(i + 1) % N];
    p.quadraticCurveTo(c[0], c[1], (c[0] + n[0]) / 2, (c[1] + n[1]) / 2);
  }
  p.closePath();
  return p;
}
function stadium(x, y, w, h) {
  const p = new Path2D(), r = Math.max(0, Math.min(w, h) / 2);
  p.moveTo(x + r, y); p.lineTo(x + w - r, y); p.arc(x + w - r, y + r, r, -PI / 2, 0);
  p.lineTo(x + w, y + h - r); p.arc(x + w - r, y + h - r, r, 0, PI / 2);
  p.lineTo(x + r, y + h); p.arc(x + r, y + h - r, r, PI / 2, PI);
  p.lineTo(x, y + r); p.arc(x + r, y + r, r, PI, PI * 1.5); p.closePath();
  return p;
}
function strokeP(ctx, path, color, width) { ctx.strokeStyle = color; ctx.lineWidth = width; ctx.stroke(path); }

function paintOrb(ctx, S, o) {
  const cx = S / 2, cy = S / 2, base = S * .32, v = o.v, k = S / 210, bz = k * o.dpr;
  const anger = clamp(o.anger, 0, 1), strain = clamp(o.strain, 0, 1);
  const happy = clamp(o.happy * (1 - strain) * (1 - anger), 0, 1), ph = o.phase, wig = o.wiggle;

  const syl = .55 + .28 * Math.sin(ph * (2 + strain * 2)) + .22 * Math.cos(ph * 5 - .7) + .15 * Math.sin(ph * 7 + 1.2);
  const energy = (.28 + .92 * v) * (.58 + .48 * syl) + Math.abs(wig) * .65 + anger * .22 + strain * .32;

  const pri = strain > .001 ? mix(o.P, ms3(STRAIN.p, strain), strain) : o.P;
  const sec = strain > .001 ? mix(o.S, ms3(STRAIN.s, strain), strain) : o.S;
  const acc = strain > .001 ? mix(o.A, ms3(STRAIN.a, strain), strain) : o.A;

  const hr = base * (1.55 + .58 * v + .16 * energy);
  let g = ctx.createRadialGradient(cx, cy, 0, cx, cy, hr);
  g.addColorStop(0, rgba(pri, (o.dark ? .32 : .24) + .36 * v + .12 * syl));
  g.addColorStop(.45, rgba(sec, (o.dark ? .22 : .16) + .28 * v));
  g.addColorStop(.76, rgba(acc, (o.dark ? .10 : .08) + .18 * v));
  g.addColorStop(1, rgba(acc, 0));
  ctx.fillStyle = g; ctx.beginPath(); ctx.arc(cx, cy, hr, 0, TAU); ctx.fill();

  const lobes = [
    { s: 1.08 + .22 * v, a: .11 + .16 * energy, f: [3, 5, 7], sp: [1, -2, 3], p: 0, w: 3.2 + 1.8 * v, c: [sec, pri, acc, sec] },
    { s: 1.03 + .18 * v, a: .12 + .18 * energy, f: [4, 3, 6], sp: [-1, 2, -3], p: 2.1, w: 2.6 + 1.5 * v, c: [acc, pri, sec, acc] },
    { s: .98 + .14 * v, a: .10 + .15 * energy, f: [2, 6, 5], sp: [2, -1, 2], p: 4.2, w: 2.2 + 1.2 * v, c: [pri, C.white, sec, pri] }
  ];
  const lStops = [0, .33, .66, 1];
  const fa = clamp(.48 + .28 * v, 0, 1), ra = clamp(.78 + .22 * v, 0, 1);
  lobes.forEach((L, i) => {
    const path = wavePath(cx, cy, base * L.s, base * L.a, L.f[0], L.f[1], L.f[2],
      ph * L.sp[0] + L.p + wig * .7, ph * L.sp[1] - L.p, ph * L.sp[2] + L.p * .5);
    const rot = ph * (i % 2 === 0 ? 1 : -1) + L.p, R = base * (L.s + L.a * 1.5);
    ctx.fillStyle = sweep(ctx, cx, cy, rot, L.c.map((c, j) => [lStops[j], rgba(c, fa)]), R);
    ctx.fill(path);
    ctx.lineWidth = L.w * k;
    ctx.strokeStyle = sweep(ctx, cx, cy, rot + .35, L.c.map((c, j) => [lStops[j], rgba(c, ra)]), R);
    ctx.stroke(path);
  });

  const cR = base * .90, camp = cR * (.045 + .085 * energy);
  const core = wavePath(cx, cy, cR, camp, 3, 4, 6, ph + wig * .8, -ph * 2 + 1.2, ph * 3 - .7);
  const bR = cR + camp * 1.5;
  blurred(ctx, 8 * bz, () => { ctx.fillStyle = 'rgba(7,8,14,.8)'; ctx.fill(core); });

  ctx.save(); ctx.clip(core);
  const bcx = cx - .28 * bR, bcy = cy - .32 * bR;
  g = ctx.createRadialGradient(bcx, bcy, 0, bcx, bcy, 1.15 * 2 * bR);
  g.addColorStop(0, rgba(mix(hex('#1B1F32'), pri, clamp(.24 + .20 * v + .18 * anger + .34 * strain, 0, .92)), 1));
  g.addColorStop(.60, rgba(mix(hex('#10131E'), sec, clamp(.26 * strain, 0, .6)), 1));
  g.addColorStop(1, 'rgb(7,8,14)');
  ctx.fillStyle = g; ctx.fillRect(cx - bR, cy - bR, bR * 2, bR * 2);
  const fcx = cx + wig * .20 * bR, fcy = cy - .02 * bR;
  g = ctx.createRadialGradient(fcx, fcy, 0, fcx, fcy, .62 * 2 * bR);
  g.addColorStop(0, rgba(mix(hex('#090B12'), hex('#2B0918'), strain * .55), .76));
  g.addColorStop(.65, 'rgba(9,11,18,.35)');
  g.addColorStop(1, 'rgba(9,11,18,0)');
  ctx.fillStyle = g; ctx.fillRect(cx - bR, cy - bR, bR * 2, bR * 2);
  ctx.restore();

  ctx.lineWidth = (2.2 + 1.4 * v + .8 * strain) * k;
  ctx.strokeStyle = sweep(ctx, cx, cy, ph, [
    [0, rgba(C.white, .70 + .25 * v)], [.25, rgba(pri, .85)], [.5, rgba(sec, .80)], [.75, rgba(acc, .78)], [1, rgba(C.white, .70 + .25 * v)]
  ], bR);
  ctx.stroke(core);

  ctx.lineCap = 'round'; ctx.lineJoin = 'round';
  const awake = o.awake, sleep = 1 - awake;
  const eyeSp = cR * (.34 - .03 * anger - .045 * strain);
  const breathY = sleep * (cR * .06 + Math.sin(ph) * cR * .035);
  const trem = Math.max(anger, strain * 1.15);
  const tx = trem > .01 ? Math.sin(ph * 22) * cR * .018 * trem : 0;
  const ty = trem > .01 ? Math.cos(ph * 17) * cR * .012 * trem : 0;
  const fx = cx + wig * cR * .18 + tx;
  const fy = cy - cR * .02 + breathY + ty + anger * cR * .025 + strain * cR * .03;
  const LE = [fx - eyeSp, fy], RE = [fx + eyeSp, fy];

  if (awake < .35) {
    const p = clamp(awake / .35, 0, 1), sw = cR * .115, hs = cR * .125, sag = cR * .11 * (1 - p);
    for (const e of [LE, RE]) {
      const path = new Path2D();
      path.moveTo(e[0] - hs, e[1] - sag * .25);
      path.quadraticCurveTo(e[0], e[1] + sag, e[0] + hs, e[1] - sag * .25);
      strokeP(ctx, path, 'rgba(255,255,255,.25)', sw * 1.35);
      strokeP(ctx, path, `rgba(255,255,255,${(.88 + .12 * p).toFixed(3)})`, sw);
    }
    drawZzz(ctx, cx, cy, cR, sleep * (1 - p), ph);
    return;
  }

  const q = clamp((awake - .35) / .65, 0, 1);
  const squint = o.wp > 0 ? 1 - .38 * Math.sin(o.wp * PI) : 1;

  if (strain > .12 && anger < .1) {
    drawStrained(ctx, { fx, fy, LE, RE, cR, strain, q, pri, sec, acc, ph, bz });
    return;
  }

  const bob = happy > .01 ? Math.sin(ph * 2) * cR * .032 * happy : 0;
  const dy = bob - happy * cR * .03;
  const aF = [fx, fy + dy], aL = [LE[0], LE[1] + dy], aR = [RE[0], RE[1] + dy];
  const ss = clamp(1 - strain * 4.5, .25, 1);
  const ew = cR * (.26 * (1 - q) + (.175 + .035 * anger + .025 * happy) * q);
  const eh = cR * (.115 * (1 - q) + (.38 - .04 * anger + .02 * happy) * q) * clamp(squint, .35, 1) * ss;

  ctx.fillStyle = '#fff';
  for (const isLeft of [true, false]) {
    const e = isLeft ? aL : aR;
    const eye = stadium(e[0] - ew / 2, e[1] - eh / 2, ew, eh);
    if (anger > .01) {
      const outerX = isLeft ? e[0] - ew * .9 : e[0] + ew * .9;
      const innerX = isLeft ? e[0] + ew * .9 : e[0] - ew * .9;
      const outerCut = e[1] - eh * (.58 - .10 * anger), innerCut = e[1] - eh * (.58 - .82 * anger), bottom = e[1] + eh;
      const clip = new Path2D();
      clip.moveTo(outerX, outerCut); clip.lineTo(innerX, innerCut); clip.lineTo(innerX, bottom); clip.lineTo(outerX, bottom); clip.closePath();
      ctx.save(); ctx.clip(clip); ctx.fill(eye); ctx.restore();
    } else if (happy > .01) {
      const cr = ew * (.95 + .25 * happy), ccy = e[1] + eh * (.92 - .36 * happy);
      const clip = new Path2D();
      clip.rect(e[0] - ew * 2, e[1] - eh * 2, ew * 4, eh * 4);
      clip.moveTo(e[0] + cr, ccy); clip.arc(e[0], ccy, cr, 0, TAU);
      ctx.save(); ctx.clip(clip, 'evenodd'); ctx.fill(eye); ctx.restore();
    } else {
      ctx.fill(eye);
    }
  }

  if (happy > .02 && anger < .05) {
    const ha = clamp(happy * q, 0, 1);
    ctx.fillStyle = `rgba(255,117,143,${(.34 * ha).toFixed(3)})`;
    for (const isLeft of [true, false]) {
      const e = isLeft ? aL : aR, dir = isLeft ? -1 : 1;
      ctx.beginPath();
      ctx.ellipse(e[0] + dir * cR * .11, e[1] + cR * .19, Math.max(.01, cR * .115 * ha), Math.max(.01, cR * .06 * ha), 0, 0, TAU);
      ctx.fill();
    }
    const smW = cR * (.14 + .11 * ha), smD = cR * (.04 + .10 * ha), smY = aF[1] + cR * .18, smS = cR * .082;
    const smile = new Path2D();
    smile.moveTo(aF[0] - smW, smY);
    smile.quadraticCurveTo(aF[0], smY + smD * 1.65, aF[0] + smW, smY);
    blurred(ctx, 4 * bz, () => strokeP(ctx, smile, rgba(pri, .55 * ha), smS * 1.65));
    strokeP(ctx, smile, `rgba(255,255,255,${ha.toFixed(3)})`, smS);
  }

  if (anger > .02) {
    const ba = clamp(anger * q, 0, 1), bs = cR * .072 * (.5 + .5 * anger);
    for (const isLeft of [true, false]) {
      const e = isLeft ? LE : RE, dir = isLeft ? 1 : -1;
      const brow = new Path2D();
      brow.moveTo(e[0] - dir * ew * .68, e[1] - eh * (.64 - .12 * anger));
      brow.lineTo(e[0] + dir * ew * .62, e[1] - eh * (.64 - .68 * anger));
      blurred(ctx, 4 * bz, () => strokeP(ctx, brow, rgba(pri, .65 * ba), bs * 1.6));
      strokeP(ctx, brow, `rgba(255,255,255,${ba.toFixed(3)})`, bs);
    }
  }
}

function drawStrained(ctx, f) {
  const { fx, fy, LE, RE, cR, strain, q, pri, sec, acc, ph, bz } = f;
  const s = clamp((strain - .12) / .88, 0, 1), sw = cR * (.095 + .018 * s);
  const blush = mix(hex('#FF4D6D'), hex('#FF2442'), s);
  blurred(ctx, 8 * bz, () => {
    ctx.fillStyle = rgba(blush, (.18 + .42 * s) * (CAN_FILTER ? 1 : .7));
    for (const isLeft of [true, false]) {
      const e = isLeft ? LE : RE, dir = isLeft ? -1 : 1;
      ctx.beginPath();
      ctx.ellipse(e[0] + dir * cR * .08, e[1] + cR * .17, cR * (.11 + .03 * s), cR * (.06 + .015 * s), 0, 0, TAU);
      ctx.fill();
    }
  });
  const spanX = cR * (.135 + .025 * s), spanY = cR * (.085 + .045 * s);
  const glow = rgba(mix(C.white, acc, .35 * s), .45 + .35 * s);
  for (const isLeft of [true, false]) {
    const e = isLeft ? LE : RE, dir = isLeft ? 1 : -1;
    const chev = new Path2D();
    chev.moveTo(e[0] - dir * spanX * .95, e[1] - spanY);
    chev.lineTo(e[0] + dir * spanX * .85, e[1] + spanY * .08);
    chev.lineTo(e[0] - dir * spanX * .95, e[1] + spanY);
    blurred(ctx, 5 * bz, () => strokeP(ctx, chev, glow, sw * 1.55));
    strokeP(ctx, chev, '#fff', sw);
    if (s > .25) {
      const ca = clamp((s - .25) / .75, 0, 1), cr = new Path2D();
      cr.moveTo(e[0] - dir * spanX * 1.15, e[1] + spanY * .06);
      cr.lineTo(e[0] - dir * spanX * .45, e[1] + spanY * .06);
      strokeP(ctx, cr, `rgba(255,255,255,${(.75 * ca).toFixed(3)})`, sw * .55);
    }
  }
  const bs = cR * .068 * (.65 + .35 * s);
  for (const isLeft of [true, false]) {
    const e = isLeft ? LE : RE, dir = isLeft ? 1 : -1;
    const brow = new Path2D();
    brow.moveTo(e[0] - dir * cR * .15, e[1] - cR * (.22 - .03 * s));
    brow.quadraticCurveTo(e[0], e[1] - cR * (.21 - .02 * s), e[0] + dir * cR * .13, e[1] - cR * (.17 - .06 * s));
    blurred(ctx, 4 * bz, () => strokeP(ctx, brow, rgba(pri, .70 * s), bs * 1.6));
    strokeP(ctx, brow, `rgba(255,255,255,${((.75 + .25 * s) * q).toFixed(3)})`, bs);
  }
  if (s > .30) {
    const wa = clamp((s - .30) / .70, 0, 1);
    for (const side of [-1, 1]) {
      const w = new Path2D(), wx = fx + side * cR * .055;
      w.moveTo(wx, fy - cR * .23); w.lineTo(wx, fy - cR * .14);
      strokeP(ctx, w, `rgba(255,255,255,${(.70 * wa).toFixed(3)})`, cR * .036);
    }
  }
  const mY = fy + cR * (.24 + .02 * s), mW = cR * (.16 + .07 * s), wA = cR * (.022 + .024 * s);
  const mouth = new Path2D();
  for (let i = 0; i <= 28; i++) {
    const t = i / 28, nx = t * 2 - 1, env = Math.sin(t * PI);
    const x = fx + nx * mW, y = mY + Math.sin(t * PI * 5 + Math.sin(ph * 12) * .5) * wA * env;
    if (i === 0) mouth.moveTo(x, y); else mouth.lineTo(x, y);
  }
  blurred(ctx, 4 * bz, () => strokeP(ctx, mouth, rgba(sec, .65 * s), sw * 1.25));
  strokeP(ctx, mouth, `rgba(255,255,255,${((.82 + .18 * s) * q).toFixed(3)})`, sw * .76);
  if (s > .20) {
    const dp = clamp((s - .20) / .80, 0, 1);
    const dx = fx - cR * .48, dyy = fy - cR * (.30 - .16 * dp);
    const dr = cR * (.048 + .018 * Math.sin(dp * PI));
    const drop = new Path2D();
    drop.moveTo(dx, dyy - dr * 1.8);
    drop.quadraticCurveTo(dx + dr * 1.15, dyy - dr * .2, dx + dr * .85, dyy + dr * .55);
    drop.quadraticCurveTo(dx, dyy + dr * 1.75, dx - dr * .85, dyy + dr * .55);
    drop.quadraticCurveTo(dx - dr * 1.15, dyy - dr * .2, dx, dyy - dr * 1.8);
    drop.closePath();
    ctx.fillStyle = rgba(hex('#7DD3FC'), .85 * Math.sin(dp * PI * .85 + .15));
    ctx.fill(drop);
  }
  if (s > .45) {
    const va = clamp((s - .45) / .55, 0, 1), pulse = 1 + .18 * Math.sin(ph * 10);
    const vx = fx + cR * .42, vy = fy - cR * .34, r = cR * .085 * pulse, gap = r * .28;
    const col = rgba(mix(C.white, pri, .45), .90 * va);
    for (const dx of [-1, 1]) for (const dy of [-1, 1]) {
      const p = new Path2D();
      p.moveTo(vx + dx * r, vy + dy * gap); p.lineTo(vx + dx * gap, vy + dy * gap); p.lineTo(vx + dx * gap, vy + dy * r);
      strokeP(ctx, p, col, cR * .032);
    }
  }
}

function drawZzz(ctx, cx, cy, cR, op, ph) {
  if (op <= .05) return;
  const cycle = ((ph / TAU) % 1 + 1) % 1;
  for (let i = 0; i < 2; i++) {
    const pr = (cycle + i * .5) % 1, fade = Math.sin(pr * PI) * op;
    if (fade <= .05) continue;
    const z = cR * (.11 + .07 * pr), zx = cx + cR * (.36 + .22 * pr), zy = cy - cR * (.32 + .38 * pr), h = z / 2;
    const p = new Path2D();
    p.moveTo(zx - h, zy - h); p.lineTo(zx + h, zy - h); p.lineTo(zx - h, zy + h); p.lineTo(zx + h, zy + h);
    strokeP(ctx, p, `rgba(255,255,255,${clamp(.72 * fade, 0, 1).toFixed(3)})`, cR * .032);
  }
}

const $ = s => document.querySelector(s);
const root = document.documentElement;
const isDark = () => root.getAttribute('data-theme') === 'dark';
const DPR = () => Math.min(2, window.devicePixelRatio || 1);
const cssv = n => getComputedStyle(root).getPropertyValue(n).trim();

const MOOD_ALIAS = { sleep: 'disconnected', strain: 'connecting', happy: 'connected', angry: 'error' };
const TARGET = {
  disconnected: { awake: 0, strain: 0, happy: 0, anger: 0, v: .08, speed: .9 },
  connecting:   { awake: 1, strain: 1, happy: 0, anger: 0, v: .55, speed: 1.7 },
  connected:    { awake: 1, strain: 0, happy: 1, anger: 0, v: .32, speed: 1.15 },
  error:        { awake: 1, strain: 0, happy: 0, anger: 1, v: .72, speed: 1.5 }
};

class Orb {
  constructor(canvas, mood, { dark = null } = {}) {
    this.c = canvas; this.ctx = canvas.getContext('2d'); this.dark = dark;
    this.visible = true; this.size = 0; this.dpr = 1; this.phase = Math.random() * TAU;
    const t = TARGET[mood];
    this.awake = new Val(t.awake, 600); this.strain = new Val(t.strain, 600); this.happy = new Val(t.happy, 600);
    this.anger = new Val(t.anger, 400); this.v = new Val(t.v, 600); this.speed = new Val(t.speed, 800);
    this.pal = PALETTE[mood].slice(); this.palFrom = this.pal; this.palT = new Val(1, 700);
    this.mood = mood; this.wigT = -1; this.wigA = 0;
    this.wp = new Val(0, 240); this.nextBlink = performance.now() + 1500 + Math.random() * 3000;
    this.resize();
  }
  resize() {
    const s = this.c.clientWidth || this.c.getBoundingClientRect().width;
    if (!s) return;
    const d = DPR(), px = Math.round(s * d);
    this.size = s; this.dpr = d;
    if (this.c.width !== px) { this.c.width = px; this.c.height = px; }
  }
  colors() { const t = clamp(this.palT.value, 0, 1); return [0, 1, 2].map(i => mix(this.palFrom[i], this.pal[i], t)); }
  setMood(m) {
    if (m === this.mood) return;
    const t = TARGET[m];
    this.palFrom = this.colors(); this.pal = PALETTE[m].slice();
    this.palT.set(0); this.palT.animateTo(1, { duration: 700, curve: Curves.easeInOutCubic });
    this.awake.animateTo(t.awake, { duration: m === 'disconnected' ? 1100 : 520, curve: Curves.easeOutCubic });
    this.strain.animateTo(t.strain, { duration: t.strain ? 900 : 380, curve: t.strain ? Curves.easeOutCubic : Curves.easeInCubic });
    this.happy.animateTo(t.happy, { duration: t.happy ? 700 : 300, curve: t.happy ? Curves.easeOutBack : Curves.easeOutCubic });
    this.anger.animateTo(t.anger, { duration: t.anger ? 260 : 500, curve: Curves.easeOutCubic });
    this.v.animateTo(t.v, { duration: 700, curve: Curves.easeInOutCubic });
    this.speed.animateTo(t.speed, { duration: 800 });
    this.mood = m;
  }
  poke(a = .9) { if (reduceMotion) return; this.wigT = performance.now(); this.wigA = a; }
  wink() { this.wp.set(0); this.wp.animateTo(1, { duration: 240, onDone: () => this.wp.set(0) }); }
  draw(now, dt) {
    if (!this.size) { this.resize(); if (!this.size) return; }
    const ctx = this.ctx, d = this.dpr, S = this.size;
    ctx.setTransform(1, 0, 0, 1, 0, 0); ctx.clearRect(0, 0, this.c.width, this.c.height); ctx.setTransform(d, 0, 0, d, 0, 0);
    this.phase += dt * this.speed.value * (reduceMotion ? .25 : 1);
    let wig = 0;
    if (this.wigT > 0) {
      const t = (now - this.wigT) / 1000;
      if (t > 1.6) this.wigT = -1; else wig = this.wigA * Math.sin(t * 17) * Math.exp(-t * 3.6);
    }
    const awake = this.awake.value, strain = this.strain.value;
    if (!reduceMotion && now > this.nextBlink) {
      if (awake > .95 && strain < .1) this.wink();
      this.nextBlink = now + 2600 + Math.random() * 3400;
    }
    const col = this.colors();
    paintOrb(ctx, S, {
      v: this.v.value, anger: this.anger.value, strain, happy: this.happy.value, awake,
      phase: this.phase, wiggle: wig, wp: this.wp.value,
      dark: this.dark == null ? isDark() : this.dark, dpr: d, P: col[0], S: col[1], A: col[2]
    });
  }
}

const orbs = [];
const orbIO = 'IntersectionObserver' in window
  ? new IntersectionObserver(es => es.forEach(e => { const o = e.target._orb; if (o) o.visible = e.isIntersecting; }), { rootMargin: '120px' })
  : null;
function addOrb(canvas, mood, opts = {}) {
  if (!canvas) return null;
  const o = new Orb(canvas, mood, opts);
  canvas._orb = o; orbs.push(o);
  if (orbIO && !opts.always) orbIO.observe(canvas);
  return o;
}
let last = performance.now();
function frame(now) {
  const dt = Math.min(.05, Math.max(0, (now - last) / 1000)); last = now;
  for (const o of orbs) if (o.visible) o.draw(now, dt);
  if (orbs.length) requestAnimationFrame(frame);
}

/* 5x7 dot-matrix type */
const G = {
  '0': ['01110', '10001', '10011', '10101', '11001', '10001', '01110'],
  '1': ['00100', '01100', '00100', '00100', '00100', '00100', '01110'],
  '2': ['01110', '10001', '00001', '00010', '00100', '01000', '11111'],
  '3': ['11111', '00010', '00100', '00010', '00001', '10001', '01110'],
  '4': ['00010', '00110', '01010', '10010', '11111', '00010', '00010'],
  '5': ['11111', '10000', '11110', '00001', '00001', '10001', '01110'],
  '6': ['00110', '01000', '10000', '11110', '10001', '10001', '01110'],
  '7': ['11111', '00001', '00010', '00100', '01000', '01000', '01000'],
  '8': ['01110', '10001', '10001', '01110', '10001', '10001', '01110'],
  '9': ['01110', '10001', '10001', '01111', '00001', '00010', '01100'],
  'M': ['10001', '11011', '10101', '10101', '10001', '10001', '10001'],
  'B': ['11110', '10001', '10001', '11110', '10001', '10001', '11110'],
  'S': ['01111', '10000', '10000', '01110', '00001', '00001', '11110'],
  '/': ['00001', '00010', '00010', '00100', '01000', '01000', '10000'],
  ':': ['0', '0', '1', '0', '1', '0', '0'],
  '.': ['0', '0', '0', '0', '0', '0', '1'],
  ' ': ['0', '0', '0', '0', '0', '0', '0']
};
function drawMatrix(cv, text, { pitch, on, off = null, fit = 0 }) {
  if (!cv) return;
  const gs = [...text].map(ch => G[ch] || G[' ']);
  const cols = gs.reduce((n, g, i) => n + g[0].length + (i ? 1 : 0), 0);
  if (fit) pitch = Math.min(pitch, fit / cols);
  const w = cols * pitch, h = 7 * pitch, d = DPR(), W = Math.round(w * d), H = Math.round(h * d);
  cv.style.width = w + 'px'; cv.style.height = h + 'px';
  if (cv.width !== W || cv.height !== H) { cv.width = W; cv.height = H; }
  const ctx = cv.getContext('2d');
  ctx.setTransform(d, 0, 0, d, 0, 0); ctx.clearRect(0, 0, w, h);
  const r = pitch * .36, onFill = typeof on === 'function' ? on(ctx, w) : on;
  let x = 0;
  gs.forEach((g, i) => {
    if (i) x += pitch;
    const gw = g[0].length;
    for (let row = 0; row < 7; row++) for (let col = 0; col < gw; col++) {
      const lit = g[row][col] === '1';
      if (!lit && !off) continue;
      ctx.fillStyle = lit ? onFill : off;
      ctx.beginPath(); ctx.arc(x + col * pitch + pitch / 2, row * pitch + pitch / 2, r, 0, TAU); ctx.fill();
    }
    x += gw * pitch;
  });
}
const offDot = () => isDark() ? 'rgba(255,255,255,.07)' : 'rgba(21,25,38,.07)';
const grad = (a, b, c) => (ctx, w) => { const g = ctx.createLinearGradient(0, 0, w, 0); g.addColorStop(0, a); g.addColorStop(.5, b); g.addColorStop(1, c); return g; };

/* Navbar orb (present on every page) */
const navOrb = addOrb($('#navOrb'), document.body.dataset.navMood || 'connected', { always: true });

/* Home hero console (only on home page) */
const isFa = root.lang === 'fa';
const heroOrbEl = $('#heroOrb');
const heroTimer = $('#heroTimer'), consoleEl = $('.console');
const pill = $('#heroPill'), pillText = $('#heroPillText'), btn = $('#connectBtn'), errBtn = $('#errorBtn'), hint = $('#stageHint');
let state = 'disconnected', connectedAt = 0, holdT = 0, errT = 0;
const UI = isFa ? {
  disconnected: { pill: 'amber', label: 'قطع', btn: 'اتصال', cls: '' },
  connecting:   { pill: 'lilac', label: 'در حال اتصال…', btn: 'لغو', cls: 'is-connecting' },
  connected:    { pill: 'mint', label: 'متصل', btn: 'قطع اتصال', cls: 'is-connected' },
  error:        { pill: 'rose', label: 'اتصال ناموفق', btn: 'تلاش مجدد', cls: '' }
} : {
  disconnected: { pill: 'amber', label: 'Disconnected', btn: 'Connect', cls: '' },
  connecting:   { pill: 'lilac', label: 'Connecting…', btn: 'Cancel', cls: 'is-connecting' },
  connected:    { pill: 'mint', label: 'Connected', btn: 'Disconnect', cls: 'is-connected' },
  error:        { pill: 'rose', label: 'Connection failed', btn: 'Try again', cls: '' }
};
const fmt = ms => {
  const s = Math.max(0, Math.floor(ms / 1000));
  return [Math.floor(s / 3600) % 100, Math.floor(s / 60) % 60, s % 60].map(n => String(n).padStart(2, '0')).join(':');
};
function renderTimer() {
  if (!heroTimer) return;
  const text = state === 'connected' ? fmt(performance.now() - connectedAt) : '00:00:00';
  let on;
  if (state === 'connected') on = grad(cssv('--cyan'), cssv('--azure'), cssv('--violet'));
  else if (state === 'connecting') on = cssv('--lilac-fg');
  else if (state === 'error') on = cssv('--rose-fg');
  else on = cssv('--subtle');
  const fit = Math.max(160, (consoleEl ? consoleEl.clientWidth : 380) - 48);
  drawMatrix(heroTimer, text, { pitch: 9, on, off: offDot(), fit });
}
const hero = heroOrbEl ? addOrb(heroOrbEl, 'disconnected') : null;
function go(s) {
  clearTimeout(holdT); clearTimeout(errT);
  state = s;
  const u = UI[s];
  if (pill) pill.className = 'pill ' + u.pill;
  if (pillText) pillText.textContent = u.label;
  if (btn) { btn.textContent = u.btn; btn.classList.remove('is-connecting', 'is-connected'); if (u.cls) btn.classList.add(u.cls); }
  if (errBtn) errBtn.style.visibility = s === 'error' ? 'hidden' : '';
  if (hero) hero.setMood(s);
  if (navOrb && hero) navOrb.setMood(s);
  if (s === 'connecting') holdT = setTimeout(() => { go('connected'); if (hero) hero.poke(.6); }, 3000);
  if (s === 'connected') connectedAt = performance.now();
  if (s === 'error') { if (hero) hero.poke(1); errT = setTimeout(() => go('disconnected'), 3200); }
  renderTimer();
}
const hideHint = () => { if (hint) hint.style.opacity = '0'; };
function toggle() {
  hideHint();
  go(state === 'disconnected' || state === 'error' ? 'connecting' : 'disconnected');
}
if (hero) {
  if (btn) btn.addEventListener('click', toggle);
  if (errBtn) errBtn.addEventListener('click', () => { hideHint(); go('error'); });
  hero.c.addEventListener('click', () => { hero.poke(.5); toggle(); });
  setInterval(() => { if (state === 'connected' && !document.hidden) renderTimer(); }, 500);
  go('disconnected');
}

/* Mood cards, download orb, 404 orb */
document.querySelectorAll('canvas[data-mood]').forEach(cv => {
  const m = MOOD_ALIAS[cv.dataset.mood] || cv.dataset.mood || 'connected';
  const dk = cv.dataset.dark;
  const o = addOrb(cv, m, { dark: dk == null ? null : dk === '1' });
  cv.addEventListener('click', () => { o.poke(.8); if (m === 'connected') o.wink(); });
});
const dl = addOrb($('#dlOrb'), 'connected');
if (dl) dl.c.addEventListener('click', () => { dl.poke(.9); dl.wink(); });
const errOrb = addOrb($('#errOrb'), 'error');
if (errOrb) errOrb.c.addEventListener('click', () => errOrb.poke(1));

/* Live stats widgets (only when present) */
const spark = $('#spark'), mxSpeed = $('#mxSpeed'), mxQuota = $('#mxQuota'), upLine = $('#upLine'), downLine = $('#downLine');
const series = Array.from({ length: 32 }, (_, i) => clamp(.45 + .25 * Math.sin(i * .6) + Math.random() * .15, .05, .95));
let downGB = 1.2, speedV = 2.4, upV = .8;
function drawSpark() {
  if (!spark) return;
  const w = spark.clientWidth || 135, h = spark.clientHeight || 36, d = DPR();
  if (spark.width !== Math.round(w * d)) { spark.width = Math.round(w * d); spark.height = Math.round(h * d); }
  const ctx = spark.getContext('2d');
  ctx.setTransform(d, 0, 0, d, 0, 0); ctx.clearRect(0, 0, w, h);
  const em = hex(cssv('--emerald') || '#10B981'), n = series.length;
  const pts = series.map((v, i) => [i / (n - 1) * w, h - 3 - v * (h - 6)]);
  const line = new Path2D();
  line.moveTo(pts[0][0], pts[0][1]);
  for (let i = 1; i < n - 1; i++) line.quadraticCurveTo(pts[i][0], pts[i][1], (pts[i][0] + pts[i + 1][0]) / 2, (pts[i][1] + pts[i + 1][1]) / 2);
  line.lineTo(pts[n - 1][0], pts[n - 1][1]);
  const area = new Path2D(line); area.lineTo(w, h); area.lineTo(0, h); area.closePath();
  const g = ctx.createLinearGradient(0, 0, 0, h);
  g.addColorStop(0, rgba(em, .28)); g.addColorStop(1, rgba(em, 0));
  ctx.fillStyle = g; ctx.fill(area);
  ctx.lineWidth = 2; ctx.lineCap = 'round'; ctx.lineJoin = 'round'; ctx.strokeStyle = rgba(em, 1); ctx.stroke(line);
}
const drawSpeed = () => mxSpeed && drawMatrix(mxSpeed, speedV.toFixed(1) + ' MB/S', { pitch: 3, on: cssv('--text') });
const drawQuota = () => mxQuota && drawMatrix(mxQuota, '500 MB', { pitch: 6, on: grad(cssv('--emerald'), cssv('--cyan'), cssv('--azure')), off: offDot() });
if (spark || mxSpeed) {
  setInterval(() => {
    if (document.hidden) return;
    speedV = clamp(speedV + (Math.random() - .5) * 1.4, .6, 6.8);
    upV = clamp(upV + (Math.random() - .5) * .5, .2, 1.8);
    downGB += speedV / 1024;
    series.shift(); series.push(clamp(speedV / 7 + Math.random() * .08, .05, .95));
    if (upLine) upLine.textContent = `↑ ${upV.toFixed(1)} MB/S • ${downGB.toFixed(2)} GB`;
    if (downLine) downLine.textContent = `↓ ${downGB.toFixed(2)} GB`;
    drawSpeed(); drawSpark();
  }, 1000);
}
function redrawStatics() { renderTimer(); drawSpeed(); drawQuota(); drawSpark(); }

/* Theme toggle & persistence */
function applyTheme(t, save) {
  root.setAttribute('data-theme', t);
  if (save) { try { localStorage.setItem('vv-theme', t); } catch (e) {} }
  document.querySelectorAll('meta[name="theme-color"]').forEach(m => m.setAttribute('content', t === 'dark' ? '#06070B' : '#F7F8FC'));
  redrawStatics();
}
const themeBtn = $('#themeBtn');
if (themeBtn) themeBtn.addEventListener('click', () => applyTheme(isDark() ? 'light' : 'dark', true));
try {
  const mq = matchMedia('(prefers-color-scheme: dark)');
  const onSys = e => { let saved = null; try { saved = localStorage.getItem('vv-theme'); } catch (x) {} if (!saved) applyTheme(e.matches ? 'dark' : 'light', false); };
  if (mq.addEventListener) mq.addEventListener('change', onSys); else if (mq.addListener) mq.addListener(onSys);
} catch (e) {}
if (!root.getAttribute('data-theme')) root.setAttribute('data-theme', 'light');

/* Mobile menu */
const menuBtn = $('#menuBtn'), mobileNav = $('#mobileNav');
if (menuBtn && mobileNav) {
  menuBtn.addEventListener('click', () => {
    const open = mobileNav.classList.toggle('open');
    menuBtn.setAttribute('aria-expanded', open ? 'true' : 'false');
  });
}

/* Copy buttons & language preference */
document.querySelectorAll('[data-lang-switch]').forEach(a => {
  a.addEventListener('click', () => {
    try { localStorage.setItem('vv-lang', a.getAttribute('data-lang-switch')); } catch (e) {}
  });
});
document.querySelectorAll('[data-copy]').forEach(btnEl => {
  btnEl.addEventListener('click', async () => {
    const text = btnEl.getAttribute('data-copy');
    const orig = btnEl.textContent;
    try {
      await navigator.clipboard.writeText(text);
      btnEl.textContent = isFa ? 'کپی شد' : 'Copied';
      setTimeout(() => { btnEl.textContent = orig; }, 1600);
    } catch (e) {
      btnEl.textContent = isFa ? 'خطا در کپی' : 'Copy failed';
      setTimeout(() => { btnEl.textContent = orig; }, 1600);
    }
  });
});

/* Scroll reveal */
document.querySelectorAll('.moods,.bento,.steps,.grid-2,.grid-3,.hero .wrap').forEach(group => {
  [...group.children].filter(el => el.classList.contains('rv')).forEach((el, i) => { el.style.transitionDelay = (i * 60) + 'ms'; });
});
const rvs = document.querySelectorAll('.rv');
if ('IntersectionObserver' in window && !reduceMotion) {
  const ro = new IntersectionObserver(es => es.forEach(e => {
    if (e.isIntersecting) { e.target.classList.add('in'); ro.unobserve(e.target); }
  }), { threshold: .1, rootMargin: '0px 0px -4% 0px' });
  rvs.forEach(el => ro.observe(el));
} else rvs.forEach(el => el.classList.add('in'));

/* Resize, year, start */
let rz = 0;
addEventListener('resize', () => {
  cancelAnimationFrame(rz);
  rz = requestAnimationFrame(() => { orbs.forEach(o => o.resize()); redrawStatics(); });
});
document.querySelectorAll('[data-year]').forEach(el => { el.textContent = new Date().getFullYear(); });

drawQuota(); drawSpeed(); drawSpark();
if (orbs.length) requestAnimationFrame(frame);
addEventListener('load', () => { orbs.forEach(o => o.resize()); redrawStatics(); });
})();
