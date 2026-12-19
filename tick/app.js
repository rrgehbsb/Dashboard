/* Tick (web) — the same screens as the iPhone app: Today, Week, sheets, settings.
   Data: uid:dashboard (to-dos goals:YYYY-MM-DD), uid:school (trip + timetable settings,
   trip picks, tests, homework), uid:settings (name). Engine: v3/commute.js (timetables,
   live), v3/timetable.js (Handasaim). */
(function () {
'use strict';
const T = window.TK, C = window.COMMUTE, TT = window.TIMETABLE;
const esc = T.esc, hhmm = T.hhmm;
const $ = s => document.querySelector(s);
const DAY_S = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const DAY_L = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
const MON_S = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const MON_L = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const ACC = '#FF5A1F';

/* ================= words for dates and times ================= */
const dnum = k => +k.slice(8, 10), mnum = k => +k.slice(5, 7), ynum = k => +k.slice(0, 4);
const longDate = k => DAY_L[T.weekday(k)] + ' ' + dnum(k) + ' ' + MON_S[mnum(k) - 1];
const shortDate = k => DAY_S[T.weekday(k)] + ' ' + dnum(k) + ' ' + MON_S[mnum(k) - 1];
function when(k) {
  const d = T.daysFrom(k);
  if (d === 0) return 'Today';
  if (d === 1) return 'Tomorrow';
  if (d === -1) return 'Yesterday';
  if (d > 1 && d < 7) return DAY_L[T.weekday(k)];
  return shortDate(k) + (ynum(k) !== ynum(T.todayKey()) ? ' ' + ynum(k) : '');
}
const whenMid = k => { const w = when(k); return ['Today', 'Tomorrow', 'Yesterday'].indexOf(w) >= 0 ? w.toLowerCase() : w; };
const clock = sec => { const s = Math.max(0, Math.floor(sec)); return s >= 3600 ? Math.floor(s / 3600) + ':' + T.pad(Math.floor(s % 3600 / 60)) + ':' + T.pad(s % 60) : Math.floor(s / 60) + ':' + T.pad(s % 60); };
const span = m => m < 60 ? m + ' min' : (m % 60 ? Math.floor(m / 60) + ' h ' + (m % 60) + ' min' : Math.floor(m / 60) + ' h');
const cap = s => s ? s.charAt(0).toUpperCase() + s.slice(1) : s;
const lowFirst = s => s && !/^[A-Z]{2}/.test(s) ? s.charAt(0).toLowerCase() + s.slice(1) : s;
const lastIndex = (a, f) => { for (let i = a.length - 1; i >= 0; i--) if (f(a[i])) return i; return -1; };
const newId = () => Date.now().toString(36) + Math.random().toString(36).slice(2, 6);
const buzz = () => { try { if (navigator.vibrate) navigator.vibrate(10); } catch (e) {} };

const SUBJ = { 'מתמטיקה': 'Math', 'מתמטיקה מואץ': 'Math (fast track)', 'אנגלית': 'English', 'היסטוריה': 'History', 'ספרות': 'Literature', 'לשון': 'Hebrew', 'תנך': 'Bible',
  'אזרחות': 'Civics', 'פיזיקה': 'Physics', 'כימיה': 'Chemistry', 'כימיה ומדעים': 'Chemistry', 'ביולוגיה': 'Biology', 'ביוטכנולוגיה': 'Biotech', 'מדעי המחשב': 'Computer science',
  'חינוך גופני': 'PE', 'חינוך': 'Homeroom', 'חשמל': 'Electricity', 'מערכות ספרתיות': 'Digital systems', 'סייבר': 'Cyber', 'אלגוריתמיקה': 'Algorithms', 'תבא': 'Project',
  'ערבית': 'Arabic', 'מעבדת ביו': 'Bio lab', 'צרפתית': 'French', 'מדעים': 'Science', 'גיאוגרפיה': 'Geography', 'אמנות': 'Art', 'מוזיקה': 'Music' };
const subj = he => SUBJ[TT.norm(he)] || SUBJ[he] || he;

/* ================= rows and state ================= */
let dash, school, settings;
const S = { view: 'today', sheet: null, arg: null, undo: null, forTomorrow: false, weekOff: 0, open: {}, testsOnly: false, stopQ: '', email: '', step: 'class', lastDone: null, lastDoneAt: 0 };
const doneKey = 'tick:done:' + (T.DEMO ? 'demo' : 'x');
let doneBlocks = new Set(T.readJSON(doneKey) || []);
const saveDone = () => { const cut = T.addDays(T.todayKey(), -2); doneBlocks = new Set(Array.from(doneBlocks).filter(k => k >= cut)); T.writeJSON(doneKey, Array.from(doneBlocks)); };

const name = () => { const n = settings && settings.get('name'); return n ? String(n) : 'You'; };
function commute() {
  const c = school && C.cfg(school);
  if (c) return c;
  const d = C.defaults(); d.hz = { mode: 'auto', prefer: 'auto' }; d.setup = false;
  const raw = school && school.get(C.KEY);
  if (raw && raw.home) d.home = Object.assign({}, d.home, raw.home);
  return d;
}
function setCommute(fn) {
  const raw = Object.assign({}, school.get(C.KEY) || C.defaults());
  raw.legs = Object.assign({}, C.defaults().legs, raw.legs); raw.home = Object.assign({ lines: ['71', '72', '73', '74'], stop: null }, raw.home); raw.hz = Object.assign({ mode: 'auto', prefer: 'auto' }, raw.hz);
  fn(raw); raw.setup = true;
  school.set(C.KEY, raw);
}
const tts = () => TT.settings(school);
function setTT(fn) { const s = Object.assign({}, tts()); fn(s); s.early = +s.lateMin > 0 ? hhmm(465 + +s.lateMin) : null; school.set(TT.KEY, s); }
const isSetUp = () => !!tts().cls && !!commute().home.stop;
const setupDone = () => isSetUp() || !!(settings && settings.get('tickSetupSkip'));

/* ================= when school starts and ends ================= */
function dayTimes(k) {
  const c = commute();
  if (c.offUntil && k < c.offUntil) return null;
  const s = tts(), d = TT.data();
  if (s.cls && d && d.cls === s.cls) {
    const t = TT.dayTimes(k, Object.assign({}, s, { trip: true, early: null }));
    if (!t || t.none) return null;
    const lateMin = s.lateMin != null ? +s.lateMin : (s.early ? Math.max(0, T.tm(s.early) - 465) : 0);
    const late = ((s.lateMin != null && s.lateAll) || t.start === 465) ? lateMin : 0;
    return { start: t.start, end: t.end, by: t.start + late, lateOK: late, published: !!t.published };
  }
  if (!c.setup) return null;
  const m = c.days && c.days[T.weekday(k)];
  if (!m || !m.start) return null;
  const st = T.tm(m.start), by = m.by ? T.tm(m.by) : st;
  return { start: st, end: T.tm(m.end || '14:00'), by, lateOK: by - st, published: false };
}

/* ================= the trip planner (same as the iPhone app) ================= */
const walkMin = (a, b) => Math.max(1, Math.round(C.dist(a, b) * 1.3 / 75));
const hzWalk = () => C.PLATFORM + walkMin(C.HZ_LL, C.SCHOOL.main.ll);
function trips(r, wd, i, j) {
  return ((r.days && r.days[wd]) || []).map(x => { const p = r.pats[x[1]]; return p && p[i] != null && p[j] != null ? { line: r.line, route: r.id, origin: x[0], at: x[0] + p[i], off: x[0] + p[j], from: r.stops[i], to: r.stops[j] } : null; }).filter(Boolean);
}
const nearCache = {};
function hzLeave(c, wd, end, dep) {
  const W = hzWalk();
  let best = dep - W >= end ? { leave: dep - W, walk: W, bus: null } : null;
  if (c.hz.mode === 'walk') return best;
  [C.SCHOOL.main, C.SCHOOL.nw].forEach(E => {
    const conns = nearCache[E.key] || (nearCache[E.key] = C.connectionsNear(E.ll, 260, C.HZ_LL, 320, null));
    conns.forEach(cn => {
      const from = cn.r.stops[cn.i], to = cn.r.stops[cn.j], fl = C.stopLL(from), tl = C.stopLL(to);
      if (!fl || !tl) return;
      const wa = walkMin(E.ll, fl), wb = walkMin(tl, C.HZ_LL) + C.PLATFORM;
      trips(cn.r, wd, cn.i, cn.j).forEach(t => { if (t.off + wb > dep || t.at - wa < end) return; if (!best || t.at - wa > best.leave) best = { leave: t.at - wa, walk: wa, bus: t }; });
    });
  });
  return best;
}
const tripChoice = (k, dir) => { const a = school && school.get(C.DAYS_KEY); return (a && a[k] && a[k][dir]) || null; };
let planCache = {};
const resetPlans = () => { planCache = {}; };
function morning(k) {
  const ck = 'm' + k;
  if (ck in planCache) return planCache[ck];
  return (planCache[ck] = morning0(k));
}
function morning0(k) {
  const times = dayTimes(k);
  if (!times || !C.rail()) return null;
  const c = commute(), wd = T.weekday(k), by = times.by, ch = tripChoice(k, 'to');
  const prefer = c.hz.mode === 'walk' ? 'foot' : ((ch && ch.hz) || c.hz.prefer || 'auto');
  const hzArrive = arr => { const o = C.hzOptions(c, wd, arr); return o.find(x => x.kind === prefer) || o.reduce((a, b) => (b.arrive < a.arrive ? b : a)); };
  const trains = C.trainsOf('toHerzliya', wd).map(t => ({ t, h: hzArrive(t.arr) })).filter(x => x.h.arrive <= by + 90);
  if (!trains.length) return null;
  const conns = c.home.stop ? C.homeRoutes('to', c.home.lines).map(r => ({ r, i: r.stops.indexOf(c.home.stop), j: r.stops.length - 1 })).filter(x => x.i >= 0) : [];
  const all = conns.reduce((a, x) => a.concat(trips(x.r, wd, x.i, x.j)), []).sort((a, b) => a.at - b.at);
  const busesFor = t => all.filter(b => b.off + C.PLATFORM <= t.dep && b.off >= t.dep - 80).map(b => {
    const late = C.lateness(b.line, b.off), spare = t.dep - (b.off + late.safe + C.PLATFORM);
    return { trip: b, safe: spare, ok: spare >= c.legs.buffer, risky: spare < 0 };
  });
  const way = (x, busAt, busLine) => {
    const bs = busesFor(x.t);
    let p = lastIndex(bs, b => b.ok); if (p < 0) p = lastIndex(bs, b => !b.risky); if (p < 0 && bs.length) p = bs.length - 1;
    if (busAt != null) { const i = bs.findIndex(b => b.trip.at === busAt && (!busLine || b.trip.line === busLine)); if (i >= 0) p = i; }
    const b = p >= 0 ? bs[p] : null;
    const leave = b ? b.trip.at - c.legs.walk1 : x.t.dep - c.legs.buffer - C.LATE_DEFAULT - C.PLATFORM - c.legs.bus1 - c.legs.walk1;
    return { id: x.t.dep + '|' + (b ? b.trip.line + b.trip.at : '-'), leave, bus: b ? b.trip : null, busSafe: b ? b.safe : null, train: x.t, hzKind: x.h.kind, hzNick: x.h.nick, hzBus: x.h.hz || null, arrive: x.h.arrive, ok: x.h.arrive <= by };
  };
  let ways = trains.map(x => way(x));
  let sug = lastIndex(ways, w => w.ok); if (sug < 0) sug = 0;
  let chosen = sug;
  if (ch && ch.train != null) { const i = ways.findIndex(w => w.train.dep === ch.train); if (i >= 0) { chosen = i; if (ch.bus != null) ways[i] = way(trains[i], ch.bus, ch.busLine); } }
  const lo = Math.max(0, Math.min(sug, chosen) - 3), hi = Math.min(ways.length - 1, Math.max(sug, chosen) + 2);
  ways = ways.slice(lo, hi + 1); sug -= lo; chosen -= lo;
  return { dir: 'to', dk: k, times, ways, suggested: sug, chosen, pick: ways[chosen] };
}
function afternoon(k) {
  const ck = 'a' + k;
  if (ck in planCache) return planCache[ck];
  return (planCache[ck] = afternoon0(k));
}
function afternoon0(k) {
  const times = dayTimes(k);
  if (!times || !C.rail()) return null;
  const c = commute(), wd = T.weekday(k), ch = tripChoice(k, 'home');
  const homeLL = c.home.stop ? C.stopLL(c.home.stop) : null;
  let back = [];
  if (homeLL) C.homeRoutes('from', c.home.lines).forEach(r => {
    let best = null;
    r.stops.forEach((s, j) => { if (!j) return; const ll = C.stopLL(s); if (!ll) return; const d = C.dist(ll, homeLL); if (d <= 400 && (!best || d < best.d)) best = { j, d }; });
    if (best) back = back.concat(trips(r, wd, 0, best.j));
  });
  back.sort((a, b) => a.at - b.at);
  const ways = [];
  for (const t of C.trainsOf('toRoshHaAyin', wd)) {
    const h = hzLeave(c, wd, times.end, t.dep); if (!h) continue;
    let bus = back.find(b => b.at >= t.arr + 4 && b.at <= t.arr + 60) || null;
    if (ch && ch.train === t.dep && ch.bus != null) { const b = back.find(b => b.at === ch.bus && b.at >= t.arr + 2 && (!ch.busLine || b.line === ch.busLine)); if (b) bus = b; }
    ways.push({ id: t.dep + '|' + (bus ? bus.line + bus.at : '-'), leave: h.leave, bus, train: t, hzKind: h.bus ? 'bus' : 'foot', hzBus: h.bus, arrive: bus ? bus.off + c.legs.walk1 : t.arr + 5 + c.legs.bus1 + c.legs.walk1, ok: true });
    if (ways.length >= 6) break;
  }
  if (!ways.length) return null;
  let chosen = 0;
  if (ch && ch.train != null) { const i = ways.findIndex(w => w.train.dep === ch.train); if (i >= 0) chosen = i; }
  return { dir: 'home', dk: k, times, ways, suggested: 0, chosen, pick: ways[chosen] };
}
function choose(way, plan) {
  const all = Object.assign({}, school.get(C.DAYS_KEY) || {}), before = JSON.parse(JSON.stringify(all));
  const day = Object.assign({}, all[plan.dk] || {});
  if (way.id === plan.ways[plan.suggested].id) delete day[plan.dir];
  else {
    const c = { train: way.train.dep, at: Date.now(), shift: plan.ways.indexOf(way) - plan.suggested };
    if (way.bus) { c.bus = way.bus.at; c.busLine = way.bus.line; }
    day[plan.dir] = c;
  }
  if (Object.keys(day).length) all[plan.dk] = day; else delete all[plan.dk];
  const cut = T.addDays(T.todayKey(), -21);
  Object.keys(all).forEach(k => { if (k < cut) delete all[k]; });
  school.set(C.DAYS_KEY, all);
  offerUndo('Switched to ' + (way.bus ? 'bus ' + way.bus.line + ' at ' + hhmm(way.bus.at) : 'train ' + hhmm(way.train.dep)), () => school.set(C.DAYS_KEY, before));
}

/* ================= to-dos (goals:YYYY-MM-DD) ================= */
const list = k => { const a = dash && dash.get('goals:' + k); return Array.isArray(a) ? a : []; };
const save = (k, l) => dash.set('goals:' + k, l);
const todos = k => list(k).map((g, i) => g && g.text ? { dk: k, i, text: String(g.text), done: !!g.done, at: T.tm(g.at), carried: g.carriedFrom || null } : null).filter(Boolean);
function addTodo(text, k, at) {
  const l = list(k).slice(), g = { text, done: false };
  if (at != null) g.at = hhmm(at);
  l.push(g); save(k, l);
  const idx = l.length - 1;
  offerUndo('Added ' + (k === T.todayKey() ? 'for today' : 'for ' + whenMid(k)), () => { const m = list(k).slice(); if (m[idx] && m[idx].text === text) { m.splice(idx, 1); save(k, m); } });
}
function toggle(t) {
  const l = list(t.dk).map(x => Object.assign({}, x));
  if (!l[t.i]) return;
  const was = !!l[t.i].done;
  if (!was) { S.lastDone = t.dk + '|' + t.i; S.lastDoneAt = Date.now(); }
  l[t.i].done = !was; save(t.dk, l);
  if (!was) { buzz(); offerUndo('Done: ' + t.text, () => { const m = list(t.dk).map(x => Object.assign({}, x)); if (m[t.i]) { m[t.i].done = false; save(t.dk, m); } }); }
  else hideUndo();
}
function removeTodo(t) {
  const l = list(t.dk).slice(), item = l.splice(t.i, 1)[0]; save(t.dk, l);
  offerUndo('Deleted', () => { const m = list(t.dk).slice(); m.splice(Math.min(t.i, m.length), 0, item); save(t.dk, m); });
}
function moveTodo(t, to) {
  const l = list(t.dk).slice(), item = l.splice(t.i, 1)[0]; save(t.dk, l);
  const m = list(to).slice(); m.push(item); save(to, m);
  offerUndo('Moved to ' + whenMid(to), () => {
    const a = list(to).slice(), j = lastIndex(a, x => x.text === item.text); if (j >= 0) { a.splice(j, 1); save(to, a); }
    const b = list(t.dk).slice(); b.splice(Math.min(t.i, b.length), 0, item); save(t.dk, b);
  });
}
// Unfinished to-dos from past days move to today. Past days become [] (never deleted:
// a deleted key would come straight back from the cloud).
function rollover() {
  if (!dash || !dash.ready || T.DEMO) return;
  const t = T.todayKey(), today = list(t).slice(), have = new Set(today.map(g => g.text));
  let changed = false;
  Object.keys(dash.data).filter(k => k.indexOf('goals:') === 0 && k.slice(6) < t).sort().forEach(k => {
    const arr = list(k); if (!arr.length) return;
    arr.forEach(g => {
      if (!g || g.done || !g.text || have.has(g.text)) return;
      const n = Object.assign({}, g, { done: false, carriedFrom: g.carriedFrom || k.slice(6) });
      delete n.at;
      today.push(n); have.add(g.text);
    });
    save(k, []); changed = true;
  });
  if (changed) save(t, today);
}

/* ================= tests and homework (same lists as the website) ================= */
const sch = k => { const a = school && school.get('dashboard:school:v1:' + k); return Array.isArray(a) ? a : []; };
const subjectName = id => { const s = sch('subjects').find(x => x && x.id === id); return s ? s.name : ''; };
function schoolItems(from, days) {
  from = from || T.todayKey();
  const to = T.addDays(from, days == null ? 120 : days), out = [], ownDays = new Set(), linked = new Set();
  sch('tests').forEach(t => {
    if (!t || t.deleted || !t.testDate) return;
    ownDays.add(t.testDate); if (t.calUid) linked.add(t.calUid);
    if (t.testDate >= from && t.testDate <= to) out.push({ id: t.id, kind: 'test', title: t.name || 'Test', dk: t.testDate, cal: false, done: false });
  });
  sch('assignments').forEach(a => {
    if (!a || a.deleted || !a.dueDate || a.dueDate < from || a.dueDate > to) return;
    const s = subjectName(a.subjectId), title = a.title || 'Homework';
    out.push({ id: a.id, kind: 'hw', title: s && title.toLowerCase().indexOf(s.toLowerCase()) < 0 ? s + ': ' + title : title, dk: a.dueDate, cal: false, done: a.status === 'Done' });
  });
  const hidden = new Set(tts().hidden || []);
  (TT.tests(tts()) || []).forEach(t => {
    if (t.date < from || t.date > to || hidden.has(t.uid) || linked.has(t.uid) || ownDays.has(t.date)) return;
    out.push({ id: t.uid, kind: 'test', title: t.subject ? subj(t.subject) + (t.quiz ? ' quiz' : ' test') : t.title, dk: t.date, cal: true, done: false });
  });
  return out.sort((a, b) => (a.dk + (a.kind === 'test' ? 0 : 1)).localeCompare(b.dk + (b.kind === 'test' ? 0 : 1)));
}
function subjectId(n) {
  if (!n) return null;
  const subs = sch('subjects').slice(), l = n.toLowerCase();
  const hit = subs.find(s => s && s.name && (s.name.toLowerCase().indexOf(l) === 0 || l.indexOf(s.name.toLowerCase()) === 0));
  if (hit) return hit.id;
  const id = newId();
  subs.push({ id, name: n, color: ACC, hidden: false, createdAt: new Date().toISOString() });
  school.set('dashboard:school:v1:subjects', subs);
  return id;
}
function addParsed(p) {
  if (p.kind === 'todo') return addTodo(p.title, p.dk, p.at);
  const test = p.kind === 'test', key = test ? 'tests' : 'assignments', id = newId(), sid = subjectId(p.subject);
  const l = sch(key).slice();
  l.push(test ? { id, subjectId: sid, name: p.title, type: 'Test', testDate: p.dk, studyStatus: 'Not started', importance: 'Normal' }
              : { id, subjectId: sid, title: p.title, type: 'Homework', dueDate: p.dk, priority: 'Auto', status: 'Not started' });
  school.set('dashboard:school:v1:' + key, l);
  offerUndo((test ? 'Test' : 'Homework') + ' added for ' + whenMid(p.dk), () => school.set('dashboard:school:v1:' + key, sch(key).filter(x => x.id !== id)));
}
function setHomework(id, done) {
  const l = sch('assignments').map(x => x.id === id ? Object.assign({}, x, { status: done ? 'Done' : 'Not started' }) : x);
  school.set('dashboard:school:v1:assignments', l);
  if (done) offerUndo('Homework done', () => setHomework(id, false));
}
function removeItem(it) {
  if (it.cal) {
    setTT(s => { s.hidden = (s.hidden || []).concat([it.id]); });
    return offerUndo('Hidden', () => setTT(s => { s.hidden = (s.hidden || []).filter(x => x !== it.id); }));
  }
  const key = it.kind === 'test' ? 'tests' : 'assignments', before = sch(key);
  school.set('dashboard:school:v1:' + key, before.filter(x => x.id !== it.id));
  offerUndo('Deleted', () => school.set('dashboard:school:v1:' + key, before));
}

/* ================= the day as blocks ================= */
function buildPlan(k) {
  const p = { dk: k, blocks: [], times: dayTimes(k), holiday: TT.holidayOn(k) ? TT.holidayOn(k).title : null, morning: null, afternoon: null };
  let homeAt = null;
  if (p.times) {
    const m = p.morning = morning(k);
    if (m) {
      const w = m.pick;
      p.blocks.push({ id: 'wake', kind: 'wake', start: w.leave - 45, end: w.leave - 45, name: 'Wake up', note: '' });
      p.blocks.push({ id: 'to', kind: 'tripTo', start: w.leave, end: w.arrive, name: w.bus ? 'Bus ' + w.bus.line : 'Leave for school', note: 'at school ' + hhmm(w.arrive), trip: m });
    }
    p.blocks.push({ id: 'school', kind: 'school', start: p.times.start, end: p.times.end, name: 'School', note: 'till ' + hhmm(p.times.end) });
    const a = p.afternoon = afternoon(k);
    if (a) { p.blocks.push({ id: 'home', kind: 'tripHome', start: a.pick.leave, end: a.pick.arrive, name: 'Ride home', note: 'home ' + hhmm(a.pick.arrive), trip: a }); homeAt = a.pick.arrive; }
    else homeAt = p.times.end + 60;
  }
  // study first, hobbies after: test tomorrow 2 h, in 2 days 1.5 h, in 3 days 1 h
  let at = Math.ceil(((homeAt || 960) + 30) / 15) * 15;
  schoolItems(T.addDays(k, 1), 2).filter(x => x.kind === 'test').slice(0, 3).forEach(t => {
    const d = T.daysFrom(t.dk, k), len = d <= 1 ? 120 : d === 2 ? 90 : 60, s = t.title.replace(/ (test|quiz)$/, '');
    p.blocks.push({ id: 'study-' + t.id, kind: 'study', start: at, end: at + len, name: 'Study ' + s, note: span(len) + ' · test ' + whenMid(t.dk) });
    at += len + 15;
  });
  todos(k).forEach(t => { if (t.at != null && !t.done) p.blocks.push({ id: 'task-' + t.i, kind: 'task', start: t.at, end: t.at + 45, name: t.text, note: '', todo: t }); });
  const tm = morning(T.addDays(k, 1));
  if (tm) {
    const wake = tm.pick.leave - 45, sl = Math.min(1410, Math.max(1260, wake - 480 + 1440));
    p.blocks.push({ id: 'sleep', kind: 'sleep', start: sl, end: sl + 15, name: 'Sleep', note: '8 h before tomorrow’s ' + (tm.pick.bus ? 'bus ' + hhmm(tm.pick.bus.at) : 'train ' + hhmm(tm.pick.train.dep)) });
  } else p.blocks.push({ id: 'sleep', kind: 'sleep', start: 1380, end: 1395, name: 'Sleep', note: 'nothing early tomorrow' });
  p.blocks.sort((a, b) => a.start - b.start || a.end - b.end);
  return p;
}
const isDone = (k, b) => doneBlocks.has(k + '|' + b.id);
const current = (p, now) => p.blocks.find(b => !isDone(p.dk, b) && b.kind !== 'wake' && (b.end > now || (b.kind === 'sleep' && now < b.start + 60))) || null;
function rest(p, b) { if (!b) return []; const i = p.blocks.indexOf(b); return p.blocks.slice(i + 1).filter(x => x.kind !== 'wake' && !isDone(p.dk, x)); }
function markDone(b, k) {
  const key = k + '|' + b.id; doneBlocks.add(key); saveDone();
  offerUndo('Done: ' + b.name, () => { doneBlocks.delete(key); saveDone(); render(); });
}

/* ================= the one add box ================= */
const DAYS = { sun: 0, sunday: 0, mon: 1, monday: 1, tue: 2, tues: 2, tuesday: 2, wed: 3, weds: 3, wednesday: 3, thu: 4, thur: 4, thurs: 4, thursday: 4, fri: 5, friday: 5, sat: 6, saturday: 6,
  'ראשון': 0, 'שני': 1, 'שלישי': 2, 'רביעי': 3, 'חמישי': 4, 'שישי': 5, 'שבת': 6 };
const MONTHS = { jan: 1, january: 1, feb: 2, february: 2, mar: 3, march: 3, apr: 4, april: 4, may: 5, jun: 6, june: 6, jul: 7, july: 7, aug: 8, august: 8, sep: 9, sept: 9, september: 9, oct: 10, october: 10, nov: 11, november: 11, dec: 12, december: 12 };
const TESTW = new Set(['test', 'exam', 'quiz', 'מבחן', 'בוחן', 'מבדק']), HWW = new Set(['hw', 'homework', 'ש"ב', 'שיעורי', 'worksheet']);
function parse(raw, def) {
  const text = String(raw || '').trim(); if (!text) return null;
  const today = T.todayKey(), words = text.split(/\s+/), low = words.map(w => w.toLowerCase().replace(/[,.!?]+$/, '')), used = new Set();
  let k = null, at = null;
  const mark = (a, b) => { for (let x = a; x <= b; x++) used.add(x); };
  const dateOf = (d, mo, y) => {
    let yy = y != null ? (y < 100 ? 2000 + y : y) : ynum(today);
    let dt = new Date(yy, mo - 1, d, 12); if (dt.getMonth() !== mo - 1) return null;
    let r = T.dk(dt);
    if (y == null && r < today) { dt = new Date(yy + 1, mo - 1, d, 12); r = T.dk(dt); }
    return r;
  };
  const addMonths = n => { const d = T.parseDk(today); d.setMonth(d.getMonth() + n); return T.dk(d); };
  const yearOf = s => { const n = parseInt(s, 10); return !isNaN(n) && String(n) === s && (n >= 2000 || (n >= 24 && n < 100)) ? n : null; };
  for (let i = 0; i < low.length; i++) {
    const w = low[i], nx = low[i + 1] || '', nx2 = low[i + 2] || '';
    if (k == null) {
      if (['today', 'tonight', 'היום', 'הערב'].indexOf(w) >= 0) { k = today; mark(i, i); }
      else if (['tomorrow', 'tmrw', 'tmr', 'tom', 'מחר'].indexOf(w) >= 0) { k = T.addDays(today, 1); mark(i, i); }
      else if (w === 'next' && nx === 'week') { k = T.addDays(today, 7); mark(i, i + 1); }
      else if (w === 'next' && nx in DAYS) { let off = (DAYS[nx] - T.weekday(today) + 7) % 7 || 7; if (T.weekday(today) + off <= 6) off += 7; k = T.addDays(today, off); mark(i, i + 1); }
      else if (w in DAYS) { const off = (DAYS[w] - T.weekday(today) + 7) % 7 || 7; k = T.addDays(today, off); mark(i, i); if (i > 0 && ['on', 'this', 'ב', 'יום', 'ביום'].indexOf(low[i - 1]) >= 0) mark(i - 1, i - 1); }
      else if (w === 'in' && (/^\d+$/.test(nx) || ['a', 'an', 'one'].indexOf(nx) >= 0)) {
        const n = /^\d+$/.test(nx) ? +nx : 1;
        if (/^day/.test(nx2)) { k = T.addDays(today, n); mark(i, i + 2); }
        else if (/^week/.test(nx2)) { k = T.addDays(today, 7 * n); mark(i, i + 2); }
        else if (/^month/.test(nx2)) { k = addMonths(n); mark(i, i + 2); }
        else if (/^year/.test(nx2)) { k = addMonths(12 * n); mark(i, i + 2); }
      } else {
        let m = w.match(/^(\d{1,2})[/.](\d{1,2})(?:[/.](\d{2,4}))?$/);
        if (m) { const r = dateOf(+m[1], +m[2], m[3] ? +m[3] : null); if (r) { k = r; mark(i, i); } }
        else if ((m = w.match(/^(\d{1,2})(st|nd|rd|th)?$/)) && nx in MONTHS) { const y = yearOf(nx2); const r = dateOf(+m[1], MONTHS[nx], y); if (r) { k = r; mark(i, i + (y ? 2 : 1)); } }
        else if (w in MONTHS && /^\d{1,2}$/.test(nx)) { const y = yearOf(nx2); const r = dateOf(+nx, MONTHS[w], y); if (r) { k = r; mark(i, i + (y ? 2 : 1)); } }
      }
    }
    if (at == null && !used.has(i)) {
      let m = w.match(/^(\d{1,2})[:.](\d{2})(am|pm)?$/);
      if (m) { let h = +m[1]; if (m[3] === 'pm' && h < 12) h += 12; if (m[3] === 'am' && h === 12) h = 0; if (h < 24 && +m[2] < 60) { at = h * 60 + +m[2]; mark(i, i); if (i > 0 && low[i - 1] === 'at') mark(i - 1, i - 1); } }
      else if ((m = w.match(/^(\d{1,2})(am|pm)$/))) { let h = +m[1]; if (m[2] === 'pm' && h < 12) h += 12; if (m[2] === 'am' && h === 12) h = 0; if (h < 24) { at = h * 60; mark(i, i); if (i > 0 && low[i - 1] === 'at') mark(i - 1, i - 1); } }
    }
  }
  const isTest = low.some(w => TESTW.has(w)), isHw = !isTest && low.some(w => HWW.has(w));
  let rest = words.filter((w, i) => !used.has(i));
  while (rest.length && ['on', 'by', 'at', 'for', 'due', 'ב', 'ל'].indexOf(rest[rest.length - 1].toLowerCase()) >= 0) rest.pop();
  let title = rest.join(' ').trim() || text;
  title = cap(title);
  let subject = null;
  if (isTest || isHw) { const s = rest.filter(w => !TESTW.has(w.toLowerCase()) && !HWW.has(w.toLowerCase()) && ['in', 'on', 'for', 'a'].indexOf(w.toLowerCase()) < 0); subject = s[0] ? cap(s[0]) : null; }
  return { kind: isTest ? 'test' : isHw ? 'homework' : 'todo', title, dk: k || def, at, dateGiven: k != null, subject };
}
function preview(p) {
  const what = p.kind === 'todo' ? 'To-do' : p.kind === 'test' ? 'Test' : 'Homework', d = T.daysFrom(p.dk);
  return what + ' · ' + when(p.dk) + (d >= 2 && d < 7 ? ' ' + dnum(p.dk) + ' ' + MON_S[mnum(p.dk) - 1] : '') + (p.at != null ? ' at ' + hhmm(p.at) : '');
}

/* ================= undo ================= */
let undoT = null;
function offerUndo(text, fn) {
  S.undo = { text, fn, id: Date.now() };
  renderUndo();
  clearTimeout(undoT); undoT = setTimeout(hideUndo, 5000);
}
function hideUndo() { S.undo = null; renderUndo(); }
function renderUndo() {
  const el = $('#undo'); if (!el) return;
  if (!S.undo) { el.classList.remove('on'); return; }
  el.innerHTML = '<span>' + esc(S.undo.text) + '</span><button type="button" data-act="undo">Undo</button>';
  el.classList.add('on');
}

/* ================= the big sentence ================= */
function hero(p, b, nowS) {
  const k = p.dk, now = Math.floor(nowS / 60);
  if (!b) {
    const tm = morning(T.addDays(k, 1));
    return { big: 'All done for today.', small: tm ? 'Tomorrow: leave at ' + hhmm(tm.pick.leave) + (tm.pick.bus ? ', bus ' + tm.pick.bus.line : '') + '.' : 'Nothing early tomorrow.' };
  }
  if (!b.trip && b.start - now > 75 && b.kind !== 'school') {
    if (p.holiday && !p.times) return { big: 'No school today.', small: p.holiday };
    if (b.kind === 'sleep') return { big: p.times ? 'Free time.' : 'Free day.', small: nextSchool(k) || 'Nothing planned. Add something below.' };
    return { big: 'Free till ' + hhmm(b.start) + '.', small: 'Then ' + lowFirst(b.name) + (b.note ? ' · ' + b.note : '') + '.' };
  }
  if (b.kind === 'tripTo' || b.kind === 'tripHome') {
    const tp = b.trip, w = tp.pick, to = tp.dir === 'to';
    const riding = doneBlocks.has(k + '|ride-' + b.id) || now >= w.leave;
    const secs = w.leave * 60 - nowS;
    if (!riding) {
      const cd = secs <= (to ? 90 : 45) * 60;
      const big = cd ? 'Leave in ' + clock(secs) + '.' : (to ? 'Leave at ' + hhmm(w.leave) + '.' : 'Leave school ' + hhmm(w.leave) + '.');
      let small, arrive;
      if (to) {
        small = w.bus ? 'Bus ' + w.bus.line + ' at ' + hhmm(w.bus.at) + ' · train ' + hhmm(w.train.dep) : 'Train ' + hhmm(w.train.dep) + ' from Rosh HaAyin North';
        const lv = w.bus && commute().home.stop ? C.liveBus(commute().home.stop, w.bus) : null;
        if (lv && lv.live) small += lv.delay >= 2 ? ' · bus running ' + lv.delay + ' min late' : ' · bus on time';
        const diff = w.arrive - tp.times.start;
        arrive = ['At school ' + hhmm(w.arrive), diff < 0 ? (-diff) + ' min early' : diff === 0 ? 'right on time' : diff <= tp.times.lateOK ? diff + ' min late, that’s ok' : diff + ' min late', diff > tp.times.lateOK];
      } else {
        small = 'Train ' + hhmm(w.train.dep) + (w.bus ? ', then bus ' + w.bus.line + ' at ' + hhmm(w.bus.at) : '');
        arrive = ['Home ' + hhmm(w.arrive), w.leave - 20 > tp.times.end ? 'school ends ' + hhmm(tp.times.end) : 'after school', false];
      }
      return { big, small, arrive, cd, button: to ? 'On the bus' : 'On my way', change: tp, act: () => { doneBlocks.add(k + '|ride-' + b.id); saveDone(); offerUndo('On the way', () => { doneBlocks.delete(k + '|ride-' + b.id); saveDone(); render(); }); } };
    }
    if (to) {
      const busStill = w.bus && w.bus.at > now;
      const hz = w.hzKind === 'foot' ? 'then a ' + hzWalk() + ' min walk' : 'then bus ' + (w.hzBus ? w.hzBus.line : '') + (w.hzNick ? ' (' + w.hzNick + ')' : '');
      return { big: 'School at ' + hhmm(w.arrive) + '.', small: busStill ? 'Bus ' + w.bus.line + ' at ' + hhmm(w.bus.at) + ', train ' + hhmm(w.train.dep) : 'Train ' + hhmm(w.train.dep) + ', ' + hz, button: 'I’m there', change: busStill ? tp : null, act: () => markDone(b, k) };
    }
    return { big: 'Home by ' + hhmm(w.arrive) + '.', small: 'Train ' + hhmm(w.train.dep) + (w.bus ? ' · bus ' + w.bus.line + ' at ' + hhmm(w.bus.at) : ''), button: 'I’m home', act: () => markDone(b, k) };
  }
  if (b.kind === 'school') {
    const v = TT.day(k, tts()), real = v ? v.periods.filter(x => x.items.length && x.status !== 'cancelled') : [];
    const names = x => x.items.map(e => subj(e.subject)).join(' / ');
    if (now < b.start) return { big: 'School at ' + hhmm(b.start) + '.', small: real[0] ? 'First: ' + names(real[0]) : '' };
    let small = '';
    const cur = real.find(x => T.tm(x.start) <= now && now < T.tm(x.end)), nxt = real.find(x => T.tm(x.start) > now);
    if (cur) small = 'Now: ' + names(cur) + (nxt ? ' · then ' + names(nxt) : '');
    else if (nxt) small = 'Break. Next: ' + names(nxt) + ' at ' + nxt.start;
    const ch = v && v.published ? v.periods.filter(x => ['changed', 'cancelled', 'added'].indexOf(x.status) >= 0).length : 0;
    if (ch) small += (small ? ' · ' : '') + ch + (ch === 1 ? ' change' : ' changes') + ' today';
    return { big: 'School till ' + hhmm(b.end) + '.', small, button: 'Done', act: () => markDone(b, k) };
  }
  if (b.kind === 'study') return { big: now >= b.start ? b.name + '. ' + span(b.end - b.start) + '.' : b.name + ' at ' + hhmm(b.start) + '.', small: cap(b.note) + '. Hobbies after.', button: 'Done', act: () => markDone(b, k) };
  if (b.kind === 'task') {
    if (now < b.start && b.name.length > 18) return { big: 'Free till ' + hhmm(b.start) + '.', small: 'Then ' + lowFirst(b.name) + '.' };
    return { big: now >= b.start ? b.name + '.' : b.name + ' at ' + hhmm(b.start) + '.', small: now >= b.start ? 'Since ' + hhmm(b.start) : '', button: 'Done', act: () => toggle(b.todo) };
  }
  if (b.kind === 'sleep') return { big: now >= b.start ? 'Time to sleep.' : 'Sleep at ' + hhmm(b.start) + '.', small: cap(b.note) + '.' };
  return { big: b.name };
}
function nextSchool(k) {
  for (let i = 1; i <= 4; i++) { const d = T.addDays(k, i), m = morning(d); if (m) return when(d) + ': leave at ' + hhmm(m.pick.leave) + (m.pick.bus ? ', bus ' + m.pick.bus.line : '') + '.'; }
  return null;
}

/* ================= rendering ================= */
let H = null; // the hero shown now (its button / change actions)
function render() {
  const app = $('#app');
  if (!app) return;
  document.documentElement.dataset.look = T.readJSON('tick:light') ? 'light' : 'dark';
  if (S.view === 'login') { app.innerHTML = loginHTML(); return; }
  if (S.view === 'setup') { renderSetup(); return; }
  if (!app.querySelector('.shell')) app.innerHTML = '<div class="shell"><main id="main"></main></div><div id="undo" class="undo" role="status"></div><nav class="tabs" aria-label="Main"><button type="button" data-act="tab" data-v="today">Today<i></i></button><button type="button" data-act="tab" data-v="week">Week<i></i></button></nav><div id="sheet-root"></div>';
  document.querySelectorAll('.tabs button').forEach(b => b.setAttribute('aria-current', b.dataset.v === S.view ? 'page' : 'false'));
  if (S.view === 'week') renderWeek(); else renderToday();
  renderSheet();
  renderUndo();
}

function renderToday() {
  const main = $('#main');
  if (!main.querySelector('#hero')) {
    main.innerHTML = '<div class="today"><header class="top"><span id="date"></span><button type="button" class="avatar" data-act="sheet" data-v="settings" aria-label="You and settings"></button></header>' +
      '<div id="strip" class="strip" role="img" aria-label="Your day from 06:00 to 23:00"></div><section id="hero" class="hero" aria-live="polite"></section>' +
      '<section class="todo"><div id="todo-list"></div>' + addHTML() + '</section><section id="foot" class="foot"></section></div>';
    updateAdd($('#main .add'));
  }
  $('#date').textContent = longDate(T.todayKey());
  $('.avatar').textContent = name().charAt(0).toUpperCase();
  tickToday(true);
  renderTodos();
}
let heroSig = '';
function tickToday(force) {
  if (S.view !== 'today' || !$('#hero')) return;
  const k = T.todayKey(), p = buildPlan(k), nowS = T.nowSec(), b = current(p, Math.floor(nowS / 60));
  // strip
  const pct = m => Math.max(0, Math.min(100, (m - 360) / 1020 * 100)), ci = b ? p.blocks.indexOf(b) : p.blocks.length;
  $('#strip').innerHTML = '<i class="track"></i>' + p.blocks.map((x, i) => x.kind === 'wake' ? '' : '<i class="seg ' + (i < ci ? 'past' : i === ci ? 'now' : 'later') + '" style="left:' + pct(x.start).toFixed(2) + '%;width:' + Math.max(0.8, pct(x.end) - pct(x.start)).toFixed(2) + '%"></i>').join('') + '<i class="mark" style="left:' + pct(nowS / 60).toFixed(2) + '%"></i>';
  const h = hero(p, b, nowS);
  H = h;
  const sig = JSON.stringify([b && b.id, h.small, h.arrive, h.button, !!h.change, isSetUp()]);
  if (force || sig !== heroSig) {
    heroSig = sig;
    $('#hero').innerHTML = '<h1 id="big" class="big">' + esc(h.big) + '</h1>' +
      (h.small ? '<p class="small">' + esc(h.small) + '</p>' : '') +
      (h.arrive ? '<p class="arrive"><b>' + esc(h.arrive[0]) + '</b> <span class="' + (h.arrive[2] ? 'warn' : '') + '">· ' + esc(h.arrive[1]) + '</span></p>' : '') +
      '<div class="acts">' + (h.button ? '<button type="button" class="done" data-act="hero">' + esc(h.button) + ' →</button>' : '') +
      (h.change ? '<button type="button" class="link" data-act="sheet" data-v="bus">' + (h.change.dir === 'to' ? 'Change bus' : 'Change train') + '</button>' : '') + '</div>' +
      (!isSetUp() && !T.DEMO ? '<button type="button" class="setup" data-act="setup">Set up your class and bus stop →</button>' : '');
    renderFoot(p, b);
  } else $('#big').textContent = h.big;
}
function renderFoot(p, b) {
  const items = schoolItems(null, 10).filter(x => !x.done), r = rest(p, b), first = items[0];
  let study = '';
  if (first && first.kind === 'test') { const sb = p.blocks.find(x => x.kind === 'study' && x.id === 'study-' + first.id); if (sb && T.daysFrom(first.dk) >= 1) study = ' · ' + span(sb.end - sb.start) + ' of study ' + (sb.start >= 1080 ? 'tonight' : 'today'); }
  $('#foot').innerHTML = (first ? '<button type="button" class="fi" data-act="tab" data-v="week"><span class="lab">Tests and homework</span><span class="line"><i class="dot' + (first.kind === 'test' ? ' acc' : '') + '"></i><span>' + esc(first.title + (first.kind === 'test' ? ' ' : ' · ') + whenMid(first.dk) + study + (items.length > 1 ? ' · ' + (items.length - 1) + ' more' : '')) + '</span></span></button>' : '') +
    '<button type="button" class="fi row" data-act="sheet" data-v="day"><span><span class="lab">Rest of today</span><span class="line">' + esc(r.length ? r.slice(0, 2).map(x => x.name + ' ' + hhmm(x.start)).join(' · ') + (r.length > 2 ? ' · ' + (r.length - 2) + ' more' : '') : 'Nothing else today') + '</span></span><svg class="chev" viewBox="0 0 24 24" aria-hidden="true"><path d="M9 6l6 6-6 6"/></svg></button>';
}
function todoRow(t) {
  const w = t.at != null ? hhmm(t.at) : t.carried ? (T.daysFrom(t.carried) === -1 ? 'from yesterday' : T.daysFrom(t.carried) > -7 ? 'from ' + DAY_S[T.weekday(t.carried)] : 'from ' + dnum(t.carried) + ' ' + MON_S[mnum(t.carried) - 1]) : '';
  const just = t.done && S.lastDone === t.dk + '|' + t.i && Date.now() - S.lastDoneAt < 1500;
  return '<div class="trow' + (t.done ? ' is-done' : '') + (just ? ' just' : '') + '" data-dk="' + t.dk + '" data-i="' + t.i + '">' +
    '<button type="button" class="cb" data-act="toggle" aria-label="' + esc((t.done ? 'Not done: ' : 'Done: ') + t.text) + '"><i><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg></i></button>' +
    '<button type="button" class="tt" data-act="tmenu" aria-label="' + esc(t.text) + ': move or delete"><span class="txt">' + esc(t.text) + '</span></button>' + (w ? '<span class="when">' + esc(w) + '</span>' : '') + '</div>';
}
function renderTodos() {
  const el = $('#todo-list'); if (!el) return;
  const k = T.todayKey(), l = todos(k), open = l.filter(t => !t.done).length, tm = todos(T.addDays(k, 1)).filter(t => !t.done).length;
  const shown = l.filter(t => !t.done || S.lastDone === t.dk + '|' + t.i).slice(0, 3);
  const hiddenOpen = open - shown.filter(t => !t.done).length, doneN = l.filter(t => t.done).length - shown.filter(t => t.done).length;
  const more = [];
  if (hiddenOpen) more.push(hiddenOpen + ' more to do');
  if (tm) more.push(tm + ' for tomorrow');
  if (doneN && !hiddenOpen) more.push(doneN + ' done');
  el.innerHTML = '<div class="shead"><b>To do</b><span>' + (l.length ? (open ? open + ' left' : 'All done') : '') + '</span></div>' +
    shown.map(todoRow).join('') + (more.length ? '<button type="button" class="morel" data-act="sheet" data-v="todos">' + more.join(' · ') + '</button>' : '');
}
function addHTML(id) {
  id = id || 'add';
  return '<form class="add" data-form="add" autocomplete="off"><svg class="plus" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 5v14M5 12h14"/></svg><label class="sr" for="' + id + '">Add a to-do, a test or homework</label>' +
    '<input id="' + id + '" name="t" placeholder="Add anything" enterkeyhint="done"><span class="whens" role="radiogroup" aria-label="For when"></span><div class="addmeta"></div></form>';
}
function updateAdd(form) {
  if (!form) return;
  const inp = form.querySelector('input'), meta = form.querySelector('.addmeta'), whens = form.querySelector('.whens');
  const p = parse(inp.value, T.addDays(T.todayKey(), S.forTomorrow ? 1 : 0));
  const dated = p && p.dateGiven;
  whens.innerHTML = '<button type="button" role="radio" aria-checked="' + !S.forTomorrow + '" class="wb' + (!S.forTomorrow && !dated ? ' on' : '') + '" data-act="when" data-v="0">Today</button><button type="button" role="radio" aria-checked="' + S.forTomorrow + '" class="wb' + (S.forTomorrow && !dated ? ' on' : '') + '" data-act="when" data-v="1">Tomorrow</button>';
  const show = p && (p.kind !== 'todo' || dated || p.at != null);
  meta.innerHTML = show ? '<span class="pv">' + esc(preview(p)) + '</span><button type="submit" class="addbtn">Add</button>' : '';
  form.classList.toggle('open', !!show);
}

/* ---------- Week ---------- */
function renderWeek() {
  const today = T.todayKey(), sun = T.addDays(today, -T.weekday(today) + S.weekOff * 7), days = [0, 1, 2, 3, 4, 5, 6].map(i => T.addDays(sun, i)), sat = days[6];
  const items = schoolItems(S.weekOff === 0 ? today : sun, 200).filter(x => !x.done);
  const rangeS = (a, b) => mnum(a) === mnum(b) ? dnum(a) + '–' + dnum(b) + ' ' + MON_S[mnum(a) - 1] : dnum(a) + ' ' + MON_S[mnum(a) - 1] + ' – ' + dnum(b) + ' ' + MON_S[mnum(b) - 1];
  let h = '<div class="week"><h1 class="title">' + (S.weekOff === 0 ? 'This week' : S.weekOff === 1 ? 'Next week' : 'In ' + S.weekOff + ' weeks') + '</h1><p class="range">' + rangeS(sun, sat) + '</p><div class="wnav">' +
    (S.weekOff > 0 ? '<button type="button" class="link" data-act="wk" data-v="-1">← Earlier</button>' : '') + (S.weekOff < 8 ? '<button type="button" class="link" data-act="wk" data-v="1">' + (S.weekOff ? 'Later →' : 'Next week →') + '</button>' : '') + '</div><div class="days">';
  days.forEach(k => {
    const past = k < today, isT = k === today, t = dayTimes(k), hol = TT.holidayOn(k), m = t ? morning(k) : null, a = t ? afternoon(k) : null;
    const its = items.filter(x => x.dk === k), nTodo = todos(k).filter(x => !x.done).length;
    let mid;
    if (t) mid = '<b>School ' + hhmm(t.start) + '–' + hhmm(t.end) + '</b>' + ((m || a) ? '<span class="sub">' + [m ? 'Leave ' + hhmm(m.pick.leave) : '', a ? 'home ' + hhmm(a.pick.arrive) : ''].filter(Boolean).join(' · ') + '</span>' : '');
    else if (hol) mid = '<b>No school</b><span class="sub">' + esc(hol.title) + '</span>';
    else mid = '<b class="dim">' + (T.weekday(k) >= 5 ? 'Weekend' : 'No school') + '</b>';
    mid += its.map(x => '<span class="it"><i class="dot' + (x.kind === 'test' ? ' acc' : '') + '"></i>' + esc(x.title) + '</span>').join('');
    if (nTodo && !past) mid += '<span class="sub">' + nTodo + ' to-do' + (nTodo === 1 ? '' : 's') + '</span>';
    h += '<button type="button" class="day' + (past ? ' past' : '') + (isT ? ' today' : '') + '" data-act="sheet" data-v="day" data-k="' + k + '"><span class="dn"><span class="dw">' + DAY_S[T.weekday(k)] + '</span><span class="dd">' + dnum(k) + '</span></span><span class="dm">' + mid + '</span></button>';
  });
  h += '</div>' + comingUp(items.filter(x => x.dk > sat)) + '</div>';
  $('#main').innerHTML = h;
}
function comingUp(items) {
  const l = S.testsOnly ? items.filter(x => x.kind === 'test') : items, today = T.todayKey(), nextSun = T.addDays(today, 7 - T.weekday(today)), groups = [];
  l.forEach(it => {
    let lab;
    if (it.dk < T.addDays(nextSun, 7)) lab = 'Next week';
    else if (it.dk < T.addDays(nextSun, 14)) lab = 'The week after';
    else { const mo = mnum(it.dk), y = ynum(it.dk); lab = (mo === mnum(today) && y === ynum(today) ? 'Later in ' + MON_L[mo - 1] : MON_L[mo - 1]) + (y !== ynum(today) && mo !== 1 ? ' ' + y : ''); }
    let g = groups.find(x => x.lab === lab); if (!g) groups.push(g = { lab, items: [] });
    g.items.push(it);
  });
  let h = '<section class="coming"><div class="chead"><h2>Coming up</h2><button type="button" class="link" data-act="testsonly">' + (S.testsOnly ? 'Show homework too' : 'Tests only') + '</button></div>';
  if (!l.length) h += '<p class="empty">Nothing yet. Tests from the school calendar show up here by themselves.</p>';
  groups.forEach(g => {
    const open = !!S.open[g.lab];
    h += '<div class="grp"><div class="shead"><b>' + esc(g.lab) + '</b><span>' + g.items.length + '</span></div>' +
      (open ? g.items : g.items.slice(0, 3)).map(it => '<div class="irow" data-id="' + esc(it.id) + '"><i class="dot' + (it.kind === 'test' ? ' acc' : '') + '"></i><button type="button" class="tt" data-act="imenu" aria-label="' + esc(it.title) + ': options">' + esc(it.title) + '</button><span class="when">' + esc(when(it.dk)) + '</span></div>').join('') +
      (g.items.length > 3 ? '<button type="button" class="morel" data-act="grp" data-v="' + esc(g.lab) + '">' + (open ? 'Show fewer' : (g.items.length - 3) + ' more') + '</button>' : '') + '</div>';
  });
  return h + '</section>';
}

/* ---------- sheets ---------- */
function openSheet(kind, arg) { S.sheet = kind; S.arg = arg || null; renderSheet(); }
function closeSheet() { S.sheet = null; S.arg = null; renderSheet(); }
function renderSheet() {
  const root = $('#sheet-root'); if (!root) return;
  if (!S.sheet) { if (root.firstChild) { root.querySelector('.sheet') && root.querySelector('.sheet').classList.add('out'); setTimeout(() => { if (!S.sheet) root.innerHTML = ''; }, 180); } document.body.classList.remove('locked'); return; }
  const fresh = !root.querySelector('.sheet[data-kind="' + S.sheet + '"]');
  const scroll = root.querySelector('.sheet') ? root.querySelector('.sheet').scrollTop : 0;
  let body = '';
  if (S.sheet === 'bus') body = busSheet();
  else if (S.sheet === 'day') body = daySheet(S.arg || T.todayKey());
  else if (S.sheet === 'todos') body = todosSheet();
  else if (S.sheet === 'settings') body = settingsSheet();
  else if (S.sheet === 'stops') body = stopsSheet();
  else if (S.sheet === 'tmenu' || S.sheet === 'imenu') body = menuSheet();
  if (!fresh && S.sheet === 'todos') { // keep the add box while typing
    const keep = root.querySelector('.sheet .add'), list = root.querySelector('.sheet .lists');
    if (keep && list) { const tmp = document.createElement('div'); tmp.innerHTML = body; list.replaceWith(tmp.querySelector('.lists')); return; }
  }
  if (!fresh && S.sheet === 'stops') { const l = root.querySelector('.stoplist'); if (l) { const tmp = document.createElement('div'); tmp.innerHTML = body; l.replaceWith(tmp.querySelector('.stoplist')); return; } }
  root.innerHTML = '<div class="scrim" data-act="close"></div><div class="sheet' + (fresh ? ' in' : '') + '" data-kind="' + S.sheet + '" role="dialog" aria-modal="true"><button type="button" class="grab" data-act="close" aria-label="Close"></button>' + body + '</div>';
  document.body.classList.add('locked');
  if (!fresh) root.querySelector('.sheet').scrollTop = scroll;
  if (S.sheet === 'stops' && fresh) setTimeout(() => { const i = root.querySelector('#stopq'); if (i) i.focus(); }, 50);
  if (S.sheet === 'todos') fillAdds();
}
function busSheet() {
  const p0 = H && H.change; if (!p0) return '<h2 class="stitle">Change bus</h2><p class="sub">Nothing to change right now.</p>';
  const p = (p0.dir === 'to' ? morning(p0.dk) : afternoon(p0.dk)) || p0, to = p.dir === 'to';
  let h = '<h2 class="stitle">' + (to ? 'Change bus' : 'Change train') + '</h2><p class="sub">' + (to ? 'First lesson ' + hhmm(p.times.start) + '.' + (p.times.lateOK ? ' You can be up to ' + p.times.lateOK + ' min late.' : '') : 'School ends ' + hhmm(p.times.end) + '. Pick the train you’ll take.') + '</p>';
  p.ways.forEach((w, i) => {
    const chosen = i === p.chosen, diff = w.arrive - p.times.start;
    const title = to ? (w.bus ? 'Bus ' + w.bus.line + ' at ' + hhmm(w.bus.at) : 'Train ' + hhmm(w.train.dep)) : 'Train ' + hhmm(w.train.dep) + (w.bus ? ' · bus ' + w.bus.line + ' ' + hhmm(w.bus.at) : '');
    const note = to ? '<span class="l2">At school ' + hhmm(w.arrive) + ' <span class="' + (diff > p.times.lateOK ? 'warn' : 'dim') + '">· ' + (diff < 0 ? (-diff) + ' min early' : diff === 0 ? 'right on time' : diff <= p.times.lateOK ? diff + ' min late, that’s ok' : diff + ' min late, too late') + '</span></span><span class="l3">Train ' + hhmm(w.train.dep) + (w.busSafe != null ? (w.busSafe < 0 ? ' · tight if the bus is late' : ' · ' + w.busSafe + ' min to spare at the station') : '') + '</span>'
      : '<span class="l2 dim">Leave school ' + hhmm(w.leave) + ' · home ' + hhmm(w.arrive) + '</span>';
    h += '<button type="button" class="way' + (chosen ? ' on' : '') + '" data-act="pick" data-i="' + i + '"><span class="radio"><i></i></span><span class="wt"><span class="l1">' + esc(title) + '</span>' + note + (i === p.suggested ? '<span class="l3">Suggested</span>' : '') + '</span></button>';
  });
  S.busPlan = p;
  return h + '<p class="fine">Times are from the timetable. Your bus usually runs a little late at this hour, so the app leaves you room on the platform.</p>';
}
function daySheet(k) {
  const p = buildPlan(k), now = T.nowMin(), cur = k === T.todayKey() ? current(p, now) : null, ci = cur ? p.blocks.indexOf(cur) : -1;
  let h = '<h2 class="stitle">' + (k === T.todayKey() ? 'Today' : esc(longDate(k))) + '</h2>';
  if (!p.times) h += '<p class="sub">' + esc(p.holiday ? 'No school: ' + p.holiday : 'No school.') + '</p>';
  h += p.blocks.map((b, i) => { const past = (ci >= 0 && i < ci) || isDone(k, b), nw = cur && cur.id === b.id; return '<div class="brow' + (past ? ' past' : '') + (nw ? ' now' : '') + '"><span class="t">' + hhmm(b.start) + '</span><span class="n">' + esc(b.name) + (b.note ? ' <span class="dim">· ' + esc(b.note) + '</span>' : '') + '</span></div>'; }).join('');
  const v = TT.day(k, tts());
  if (v && v.periods.length) {
    h += '<div class="lessons"><div class="shead"><b>Lessons</b><span>' + (v.published ? 'posted by the school' : 'usual week, not posted yet') + '</span></div>' +
      v.periods.map(x => '<div class="brow"><span class="t">' + esc(x.start || '') + '</span><span class="n">' + (x.status === 'cancelled' ? '<span class="warn">' + esc((x.was && x.was[0] ? subj(x.was[0]) : 'Lesson') + ' is off') + '</span>' : esc(x.items.map(e => subj(e.subject)).join(' / ')) + (x.status === 'changed' || x.status === 'added' ? ' <span class="warn">' + (x.status === 'added' ? 'added' : 'changed') + '</span>' : '')) + '</span></div>').join('') +
      (v.notes || []).map(n => '<p class="fine">' + esc(n.text || n) + '</p>').join('') + '</div>';
  }
  return h;
}
function todosSheet() {
  let h = '<h2 class="stitle">To do</h2><div class="lists">';
  for (let off = 0; off < 7; off++) {
    const k = T.addDays(T.todayKey(), off), l = todos(k);
    if (!l.length && off > 1) continue;
    h += '<div class="tgroup"><div class="shead"><b>' + esc(when(k)) + '</b><span>' + (l.length ? l.filter(t => !t.done).length + ' left' : 'nothing yet') + '</span></div>' + l.map(todoRow).join('') + '</div>';
  }
  return h + '</div>' + addHTML('add2');
}
function fillAdds() { document.querySelectorAll('form[data-form="add"]').forEach(updateAdd); }
function menuSheet() {
  const a = S.arg || {};
  if (S.sheet === 'tmenu') {
    const t = todos(a.dk)[a.pos]; if (!t) return '';
    return '<h2 class="stitle small">' + esc(t.text) + '</h2>' + (t.dk === T.todayKey() ? '<button type="button" class="mrow" data-act="tmove" data-v="1">Move to tomorrow</button>' : '<button type="button" class="mrow" data-act="tmove" data-v="0">Move to today</button>') + '<button type="button" class="mrow warn" data-act="tdel">Delete</button>';
  }
  const it = schoolItems(null, 200).find(x => x.id === a.id); if (!it) return '';
  return '<h2 class="stitle small">' + esc(it.title) + '</h2>' + (it.kind === 'hw' ? '<button type="button" class="mrow" data-act="hwdone">Done</button>' : '') + '<button type="button" class="mrow warn" data-act="idel">' + (it.cal ? 'Hide' : 'Delete') + '</button>';
}
let classList = null;
function settingsSheet() {
  const s = tts(), c = commute(), groups = TT.groupSubjects ? TT.groupSubjects() : [];
  if (!classList) TT.classes().then(l => { classList = l; if (S.sheet === 'settings') renderSheet(); });
  const mineHas = g => (s.mine || []).some(x => TT.norm(String(x).split('|')[0]) === g);
  const step = (label, act, val, unit) => '<div class="srow"><span>' + label + '</span><span class="step"><button type="button" data-act="' + act + '" data-v="-1" aria-label="Less">−</button><b>' + val + ' ' + unit + '</b><button type="button" data-act="' + act + '" data-v="1" aria-label="More">+</button></span></div>';
  const lateMin = s.lateMin != null ? +s.lateMin : (s.early ? Math.max(0, T.tm(s.early) - 465) : 0);
  let h = '<h2 class="stitle">You</h2><div class="grp"><span class="glab">Your name</span><input class="field" id="nm" value="' + esc(name() === 'You' ? '' : name()) + '" placeholder="Your first name" autocomplete="given-name"></div>' +
    '<div class="grp"><span class="glab">School</span><label class="srow"><span>Your class</span><select id="cls"><option value="">Pick</option>' + (classList || (s.cls ? [{ id: s.cls, name: s.cls }] : [])).map(x => '<option value="' + esc(x.id) + '"' + (x.id === s.cls ? ' selected' : '') + '>' + esc(x.name) + '</option>').join('') + '</select></label>';
  if (s.cls && groups.length) h += '<p class="gl">Your groups</p><p class="fine">Some lessons split into groups. Tick yours, so your day starts and ends at the right time.</p>' + groups.map(g => '<button type="button" class="chk' + (mineHas(g.s) ? ' on' : '') + '" data-act="grpPick" data-v="' + esc(g.s) + '"><i></i><span>' + esc(subj(g.s) === g.s ? g.s : subj(g.s) + ' · ' + g.s) + '</span></button>').join('');
  h += step('I can arrive up to', 'late', lateMin, 'min late');
  if (lateMin > 0) h += '<button type="button" class="tog' + (s.lateAll ? '' : ' on') + '" data-act="lateAll"><span>Only on days that start at 07:45</span><i></i></button>';
  h += '</div><div class="grp"><span class="glab">Your bus</span><button type="button" class="srow" data-act="sheet" data-v="stops"><span>Bus stop</span><span class="' + (c.home.stop ? 'dim' : 'warn') + '">' + esc(c.home.stop ? C.stopName(c.home.stop) : 'Pick') + ' ›</span></button>' +
    '<div class="srow"><span>Lines</span><span class="lines">' + ['71', '72', '73', '74'].map(l => '<button type="button" class="ln' + (c.home.lines.indexOf(l) >= 0 ? ' on' : '') + '" data-act="line" data-v="' + l + '">' + l + '</button>').join('') + '</span></div>' +
    step('Walk to the stop', 'walk', c.legs.walk1, 'min') + step('Time on the platform', 'buf', c.legs.buffer, 'min') + '</div>' +
    '<div class="grp"><span class="glab">Look</span><button type="button" class="tog' + (T.readJSON('tick:light') ? ' on' : '') + '" data-act="light"><span>Light look</span><i></i></button></div>' +
    '<div class="grp"><span class="glab">Account</span><p class="dim">' + esc(T.DEMO ? 'Demo' : S.email || '') + '</p><button type="button" class="link" data-act="signout">Sign out</button></div>' +
    '<p class="fine">Tick ' + T.VERSION + '. Timetables come from the Ministry of Transport and your school’s website.</p>';
  return h;
}
function stopRows(act) {
  if (!C.bus()) return '<p class="dim">Loading the bus timetable</p>';
  const c = commute(), seen = {};
  C.homeRoutes('to', []).forEach(r => r.stops.slice(0, -1).forEach(s => { (seen[s] = seen[s] || new Set()).add(r.line.replace(/\D+$/, '')); }));
  const q = S.stopQ.trim().toLowerCase();
  const all = Object.keys(seen).map(code => ({ code, name: C.stopName(code), lines: Array.from(seen[code]).sort() })).filter(x => !q || x.name.toLowerCase().indexOf(q) >= 0 || x.code.indexOf(q) >= 0).sort((a, b) => a.name.localeCompare(b.name, 'he'));
  const max = 60;
  return all.slice(0, max).map(x => '<button type="button" class="stop" data-act="' + act + '" data-v="' + x.code + '"><span><b>' + esc(x.name) + '</b><span class="dim">Stop ' + x.code + ' · lines ' + x.lines.join(', ') + '</span></span>' + (c.home.stop === x.code ? '<span class="acc">✓</span>' : '') + '</button>').join('') +
    (all.length > max ? '<p class="fine">' + (all.length - max) + ' more stops. Type to find yours.</p>' : '') + (!all.length ? '<p class="dim">No stop found. Try part of the street name, or the number on the sign.</p>' : '');
}
function stopsSheet() {
  return '<h2 class="stitle">Your bus stop</h2><p class="sub">Where you get on in the morning. Type a street name (in Hebrew) or the stop number from the sign.</p><input class="field acc" id="stopq" value="' + esc(S.stopQ) + '" placeholder="Search" autocomplete="off">' +
    '<div class="stoplist">' + stopRows('stop') + '</div>';
}

/* ---------- first open: class, groups, bus stop, late ---------- */
function renderSetup() {
  const app = $('#app'), s = tts(), c = commute(), steps = ['class', 'groups', 'stop', 'late'];
  const n = Math.max(1, steps.indexOf(S.step === 'wait' ? 'class' : S.step) + 1);
  let h = '<div class="setupv"><p class="stepn">Step ' + n + ' of 4</p>';
  if (S.step === 'class' || S.step === 'wait') {
    if (!classList) TT.classes().then(l => { classList = l; if (S.view === 'setup') render(); });
    h += '<h1 class="big">Which class are you in?</h1><p class="small">Your lessons and tests come straight from the school’s website.</p>';
    if (S.step === 'wait') h += '<p class="dim pad">Getting your timetable</p>';
    else h += classList ? '<div class="classes">' + classList.map(x => '<button type="button" class="cls' + (x.id === s.cls ? ' on' : '') + '" data-act="su-class" data-v="' + esc(x.id) + '"><bdi>' + esc(x.name) + '</bdi></button>').join('') + '</div>' : '<p class="dim pad">Loading the classes</p>';
    h += '<button type="button" class="link" data-act="su-skip">Not at this school? Skip</button>';
  } else if (S.step === 'groups') {
    const groups = TT.groupSubjects(), mineHas = g => (s.mine || []).some(x => TT.norm(String(x).split('|')[0]) === g);
    h += '<h1 class="big">Which groups are you in?</h1><p class="small">Some lessons split into groups. Tick yours, so your day starts and ends at the right time.</p><div class="pad">' +
      groups.map(g => '<button type="button" class="chk' + (mineHas(g.s) ? ' on' : '') + '" data-act="grpPick" data-v="' + esc(g.s) + '"><i></i><span>' + esc(subj(g.s) === g.s ? g.s : subj(g.s) + ' · ' + g.s) + '</span></button>').join('') +
      '</div><button type="button" class="done" data-act="su-next" data-v="stop">Next →</button>';
  } else if (S.step === 'stop') {
    h += '<h1 class="big">Where do you get the bus?</h1><p class="small">The stop where you get on in the morning. Type the street (in Hebrew) or the number on the stop sign.</p>' +
      '<input class="field acc" id="suq" value="' + esc(S.stopQ) + '" placeholder="Search for your stop" autocomplete="off"><div class="stoplist su-list">' + stopRows('su-stop') + '</div>' +
      '<button type="button" class="link" data-act="su-nobus">I don’t take the bus</button>';
  } else {
    const lateMin = s.lateMin != null ? +s.lateMin : (s.early ? Math.max(0, T.tm(s.early) - 465) : 0);
    h += '<h1 class="big">Can you come in a bit late?</h1><p class="small">Some classes come from another city and are allowed to arrive after the first lesson starts. Leave it at 0 if you can’t.</p><div class="pad">' +
      '<div class="srow"><span>I can arrive up to</span><span class="step"><button type="button" data-act="late" data-v="-1" aria-label="Less">−</button><b>' + lateMin + ' min late</b><button type="button" data-act="late" data-v="1" aria-label="More">+</button></span></div>' +
      (lateMin > 0 ? '<button type="button" class="tog' + (s.lateAll ? '' : ' on') + '" data-act="lateAll"><span>Only on days that start at 07:45</span><i></i></button>' : '') +
      '</div><button type="button" class="done" data-act="su-done">Show my day →</button>';
  }
  app.innerHTML = h + '</div>';
  if (S.step === 'stop') { const i = $('#suq'); if (i && !('ontouchstart' in window)) i.focus(); }
}

/* ---------- sign in ---------- */
function loginHTML() {
  const up = S.creating;
  return '<div class="login"><svg viewBox="0 0 100 100" class="ltick" aria-hidden="true"><path d="M18 52 L42 74 L84 24"/></svg><h1 class="big">' + (up ? 'Make your account.' : 'Your day, sorted.') + '</h1>' +
    '<p class="small">' + (up ? 'Takes a minute. No email to confirm.' : 'Sign in with your account.') + '</p><form data-form="login" class="lform">' +
    (up ? '<input class="field" name="name" placeholder="Your first name" autocomplete="given-name" required>' : '') +
    '<input class="field" name="email" type="email" placeholder="Email" autocomplete="email" required><input class="field" name="pw" type="password" placeholder="' + (up ? 'Pick a password (6+ characters)' : 'Password') + '" autocomplete="' + (up ? 'new-password' : 'current-password') + '" required minlength="6">' +
    '<p class="msg" role="alert">' + esc(S.msg || '') + '</p><button type="submit" class="done"' + (S.busy ? ' disabled' : '') + '>' + (S.busy ? (up ? 'Making it…' : 'Signing in…') : (up ? 'Create account' : 'Sign in')) + ' →</button></form>' +
    '<button type="button" class="link" data-act="swapLogin">' + (up ? 'I already have an account' : 'New here? Make an account') + '</button></div>';
}

/* ================= taps ================= */
function rowOf(el) { const r = el.closest('.trow'); return r ? todos(r.dataset.dk)[+r.dataset.i] && todos(r.dataset.dk).find(t => t.i === +r.dataset.i) : null; }
document.addEventListener('click', e => {
  const el = e.target.closest('[data-act]'); if (!el) return;
  const a = el.dataset.act, v = el.dataset.v;
  if (S.view === 'setup') S.suTouched = true;
  if (a === 'tab') { S.view = v; closeSheet(); render(); window.scrollTo(0, 0); return; }
  if (a === 'close') return closeSheet();
  if (a === 'setup') { closeSheet(); S.view = 'setup'; S.step = tts().cls ? (commute().home.stop ? 'late' : 'stop') : 'class'; S.stopQ = ''; render(); window.scrollTo(0, 0); return; }
  if (a === 'su-class') { const v2 = el.dataset.v; setTT(s => { s.cls = v2; s.mine = []; if (s.trip == null) s.trip = true; }); TT.load(v2, true); S.step = 'wait'; render(); TT.loadGroups(v2).then(g => { S.step = g && g.length ? 'groups' : 'stop'; render(); }); return; }
  if (a === 'su-next') { S.step = el.dataset.v; S.stopQ = ''; render(); window.scrollTo(0, 0); return; }
  if (a === 'su-stop') { const code = el.dataset.v, lines = []; C.homeRoutes('to', []).forEach(r => { const ln = r.line.replace(/\D+$/, ''); if (r.stops.indexOf(code) >= 0 && r.stops.indexOf(code) < r.stops.length - 1 && lines.indexOf(ln) < 0) lines.push(ln); }); setCommute(c => { c.home.stop = code; if (lines.length) c.home.lines = lines.sort(); }); buzz(); S.step = 'late'; render(); window.scrollTo(0, 0); return; }
  if (a === 'su-nobus') { settings.set('tickSetupSkip', true); S.step = 'late'; render(); return; }
  if (a === 'su-done' || a === 'su-skip') { if (a === 'su-skip') settings.set('tickSetupSkip', true); S.view = 'today'; resetPlans(); render(); window.scrollTo(0, 0); if (a === 'su-done') { drawTick(); buzz(); } return; }
  if (a === 'sheet') { if (v === 'stops') S.stopQ = ''; return openSheet(v, el.dataset.k); }
  if (a === 'undo') { if (S.undo) { const f = S.undo.fn; hideUndo(); f(); buzz(); } return; }
  if (a === 'hero') {
    if (H && H.act) { H.act(); buzz(); drawTick(); render(); }
    return;
  }
  if (a === 'toggle') { const t = rowOf(el); if (t) { toggle(t); el.closest('.trow').classList.toggle('is-done', !t.done); } return; }
  if (a === 'tmenu') { const r = el.closest('.trow'); return openSheet('tmenu', { dk: r.dataset.dk, pos: todos(r.dataset.dk).findIndex(t => t.i === +r.dataset.i) }); }
  if (a === 'tmove' || a === 'tdel') { const t = todos(S.arg.dk)[S.arg.pos]; closeSheet(); if (!t) return; if (a === 'tdel') removeTodo(t); else moveTodo(t, T.addDays(T.todayKey(), v === '1' ? 1 : 0)); return; }
  if (a === 'imenu') return openSheet('imenu', { id: el.closest('.irow').dataset.id });
  if (a === 'hwdone' || a === 'idel') { const it = schoolItems(null, 200).find(x => x.id === S.arg.id); closeSheet(); if (!it) return; if (a === 'hwdone') setHomework(it.id, true); else removeItem(it); return; }
  if (a === 'when') { S.forTomorrow = v === '1'; fillAdds(); const f = el.closest('form'); if (f.querySelector('input').value) f.querySelector('input').focus(); return; }
  if (a === 'pick') { const p = S.busPlan, w = p && p.ways[+el.dataset.i]; closeSheet(); if (w) { choose(w, p); buzz(); } return; }
  if (a === 'wk') { S.weekOff = Math.max(0, S.weekOff + +v); renderWeek(); window.scrollTo(0, 0); return; }
  if (a === 'grp') { S.open[v] = !S.open[v]; renderWeek(); return; }
  if (a === 'testsonly') { S.testsOnly = !S.testsOnly; renderWeek(); return; }
  if (a === 'grpPick') { setTT(s => { const has = (s.mine || []).some(x => TT.norm(String(x).split('|')[0]) === v); s.mine = has ? (s.mine || []).filter(x => TT.norm(String(x).split('|')[0]) !== v) : (s.mine || []).concat([v]); }); return; }
  if (a === 'late') { setTT(s => { const cur = s.lateMin != null ? +s.lateMin : (s.early ? Math.max(0, T.tm(s.early) - 465) : 0); s.lateMin = Math.max(0, Math.min(30, cur + 5 * +v)); if (s.lateAll == null) s.lateAll = false; }); return; }
  if (a === 'lateAll') { setTT(s => { s.lateAll = !s.lateAll; if (s.lateMin == null) s.lateMin = 0; }); return; }
  if (a === 'line') { setCommute(c => { const i = c.home.lines.indexOf(v); if (i >= 0) { if (c.home.lines.length > 1) c.home.lines = c.home.lines.filter(x => x !== v); } else c.home.lines = c.home.lines.concat([v]); }); return; }
  if (a === 'walk') { setCommute(c => { c.legs.walk1 = Math.max(1, Math.min(20, (+c.legs.walk1 || 3) + +v)); }); return; }
  if (a === 'buf') { setCommute(c => { c.legs.buffer = Math.max(2, Math.min(15, (+c.legs.buffer || 5) + +v)); }); return; }
  if (a === 'stop') { setCommute(c => { c.home.stop = v; }); buzz(); return openSheet('settings'); }
  if (a === 'light') { const on = !T.readJSON('tick:light'); try { localStorage.setItem('tick:light', JSON.stringify(on)); } catch (e) {} render(); return; }
  if (a === 'signout') { T.signOut(); return; }
  if (a === 'swapLogin') { S.creating = !S.creating; S.msg = ''; render(); return; }
});
document.addEventListener('input', e => {
  const f = e.target.closest('form[data-form="add"]'); if (f) return updateAdd(f);
  if (e.target.id === 'stopq') { S.stopQ = e.target.value; renderSheet(); }
  if (e.target.id === 'suq') { S.stopQ = e.target.value; const l = $('.su-list'); if (l) l.innerHTML = stopRows('su-stop'); }
});
document.addEventListener('change', e => {
  if (e.target.id === 'cls') { const v = e.target.value || null; setTT(s => { s.cls = v; s.mine = []; }); if (v) TT.load(v, true); }
  if (e.target.id === 'nm') { const n = e.target.value.trim(); if (n) settings.set('name', n); }
});
document.addEventListener('submit', e => {
  const f = e.target;
  if (f.dataset.form === 'add') {
    e.preventDefault();
    const inp = f.querySelector('input'), p = parse(inp.value, T.addDays(T.todayKey(), S.forTomorrow ? 1 : 0));
    if (!p) return;
    addParsed(p); buzz(); inp.value = ''; updateAdd(f); inp.focus();
    return;
  }
  if (f.dataset.form === 'login') {
    e.preventDefault();
    const fd = new FormData(f), email = String(fd.get('email') || '').trim().toLowerCase(), pw = String(fd.get('pw') || ''), nm = String(fd.get('name') || '').trim();
    if (!email || pw.length < 6) { S.msg = 'Type your email and a password of 6 or more characters.'; render(); return; }
    S.busy = true; S.msg = ''; render();
    (S.creating ? T.signUp(nm, email, pw) : T.signIn(email, pw)).then(() => location.reload()).catch(err => { S.busy = false; S.msg = err.message || String(err); render(); });
  }
});
document.addEventListener('keydown', e => { if (e.key === 'Escape' && S.sheet) closeSheet(); });

function drawTick() {
  const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  s.setAttribute('viewBox', '0 0 100 100'); s.setAttribute('class', 'bigtick'); s.setAttribute('aria-hidden', 'true');
  s.innerHTML = '<path d="M18 52 L42 74 L84 24" pathLength="100"/>';
  document.body.appendChild(s);
  setTimeout(() => s.remove(), 1000);
}

/* ================= start ================= */
function demoRows() {
  const t = T.todayKey(), tm = T.addDays(t, 1), thu = [1, 2, 3, 4, 5, 6, 7].map(i => T.addDays(t, i)).find(k => T.weekday(k) === 4);
  return {
    dashboard: { ['goals:' + t]: [{ text: 'Text Dan about the servo', done: false }, { text: 'Charge laptop for FRC', done: true }, { text: 'Return the library book', done: false, carriedFrom: T.addDays(t, -2) }, { text: 'Ask mom about Friday', done: false }, { text: 'Coding: finish the Arduino timer', done: false, at: '20:30' }, { text: 'Order the new soldering tip', done: false }], ['goals:' + tm]: [{ text: 'Bio worksheet', done: false }] },
    school: { [C.KEY]: { setup: true, legs: { walk1: 3, buffer: 5, bus1: 30 }, home: { lines: ['71', '72', '73', '74'], stop: '32679' }, hz: { mode: 'auto', prefer: 'auto' }, days: {} },
      [TT.KEY]: { cls: '11-3', trip: true, lateMin: 15, lateAll: false }, 'dashboard:school:v1:subjects': [{ id: 'm', name: 'Math' }],
      'dashboard:school:v1:tests': [{ id: 't1', subjectId: 'm', name: 'Math test', testDate: thu }], 'dashboard:school:v1:assignments': [{ id: 'a1', subjectId: 'm', title: 'Worksheet 4', dueDate: T.addDays(t, 2), status: 'Not started' }] },
    settings: { name: 'Tom' }
  };
}
async function boot() {
  const id = await T.session();
  if (!id) { S.view = 'login'; render(); return; }
  const demo = T.DEMO ? (T.Q.get('demo') === 'new' ? { dashboard: {}, school: {}, settings: { name: 'Tom' } } : demoRows()) : {};
  dash = T.Row('dashboard', { demo: demo.dashboard });
  school = T.Row('school', { demo: demo.school });
  settings = T.Row('settings', { demo: demo.settings });
  C.useRow(school);
  const again = src => { resetPlans();
    // a new phone or PC: the cloud copy may say you're already set up
    if (S.view === 'setup') { if (!S.suTouched && setupDone()) { S.view = 'today'; render(); } else if (src === 'local' || src === 'tt') render(); return; } if (src === 'remote' && dash.ready) rollover(); if (S.view === 'today') { tickToday(true); renderTodos(); } else if (S.view === 'week') renderWeek(); if (S.sheet && S.sheet !== 'stops' && S.sheet !== 'settings' || src === 'local') renderSheet(); };
  dash.on(again); school.on(src => { const c = tts().cls; if (c && (!TT.data() || TT.data().cls !== c)) TT.load(c); again(src); }); settings.on(again);
  TT.onChange(() => { resetPlans(); again('tt'); });
  if (T.Q.get('tab') === 'week') S.view = 'week';
  if ((!T.DEMO || T.Q.get('demo') === 'new') && !setupDone()) { S.view = 'setup'; S.step = tts().cls ? 'stop' : 'class'; }
  render();
  T.email().then(e => { S.email = e || ''; });
  C.load().then(() => { resetPlans(); again('tt'); });
  if (tts().cls) TT.load(tts().cls);
  T.startSync();
  setInterval(() => { if (S.view === 'today') tickToday(false); }, 1000);
  let lastDay = T.todayKey();
  setInterval(() => {
    if (T.todayKey() !== lastDay) { lastDay = T.todayKey(); resetPlans(); rollover(); render(); }
    if (tts().cls) TT.load(tts().cls);
    const p = buildPlan(T.todayKey()), b = current(p, T.nowMin());
    if (b && b.trip && Math.abs(b.trip.pick.leave - T.nowMin()) < 75) C.fetchLive([b.trip.dir === 'to' ? C.RH_STATION : C.HZ_STATION, commute().home.stop]).then(() => tickToday(true));
  }, 60000);
  if (T.DEMO && T.Q.get('sheet')) setTimeout(() => openSheet(T.Q.get('sheet')), 400);
  if ('serviceWorker' in navigator && !T.DEMO) navigator.serviceWorker.register('/sw.js').catch(() => {});
}
boot();
})();
