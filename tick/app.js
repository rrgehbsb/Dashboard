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
  'ערבית': 'Arabic', 'מעבדת ביו': 'Bio lab', 'צרפתית': 'French', 'מדעים': 'Science', 'גיאוגרפיה': 'Geography', 'אמנות': 'Art', 'מוזיקה': 'Music',
  'חשמל ואלקטרוניקה': 'Electronics', 'פיתוח אפליקציות': 'App development', 'יישומים בביוטכנולוגיה': 'Biotech applications', 'מעבדת כימיה': 'Chemistry lab', 'אזרחות ומורשת': 'Civics',
  'לשון עברית': 'Hebrew', 'מדעי המחשב וסייבר': 'Computer science and cyber', 'מדעי ההנדסה וטכנולוגיה': 'Engineering', 'טכנולוגיה מוכללת': 'Technology', 'חינוך תעבורתי': 'Road safety', 'פסיכולוגיה': 'Psychology' };
const subj = he => SUBJ[TT.norm(he)] || SUBJ[he] || he;

/* ================= rows and state ================= */
let dash, school, settings, food, gym;
const S = { view: 'today', back: 'today', sheet: null, arg: null, undo: null, forTomorrow: false, weekOff: 0, open: {}, testsOnly: false, stopQ: '', email: '', step: 'class', lastDone: null, lastDoneAt: 0,
  dayOpen: null, body: T.readJSON('tick:body') === 'food' ? 'food' : 'gym', gymPick: null, restEnd: 0, addText: '', addPick: null, calOpen: false, calMo: 0, added: [], addNote: '', foodNote: '', groupsOpen: false };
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
    const h = hzLeave(c, wd, schoolOut(k, times.end), t.dep); if (!h) continue;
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
  const to = T.addDays(from, days == null ? 120 : days), out = [], own = {}, linked = new Set();
  sch('tests').forEach(t => {
    if (!t || t.deleted || !t.testDate) return;
    (own[t.testDate] = own[t.testDate] || []).push(subjectName(t.subjectId) + ' ' + (t.name || '')); if (t.calUid) linked.add(t.calUid);
    if (t.testDate >= from && t.testDate <= to) out.push({ id: t.id, kind: 'test', title: t.name || 'Test', dk: t.testDate, cal: false, done: false });
  });
  sch('assignments').forEach(a => {
    if (!a || a.deleted || !a.dueDate || a.dueDate < from || a.dueDate > to) return;
    const s = subjectName(a.subjectId), title = a.title || 'Homework';
    out.push({ id: a.id, kind: 'hw', title: s && title.toLowerCase().indexOf(s.toLowerCase()) < 0 ? s + ': ' + title : title, dk: a.dueDate, cal: false, done: a.status === 'Done' });
  });
  const hidden = new Set(tts().hidden || []);
  (TT.tests(tts()) || []).forEach(t => {
    if (t.date < from || t.date > to || hidden.has(t.uid) || linked.has(t.uid)) return;
    const su = TT.testSubject ? TT.testSubject(t) : t.subject, title = su ? subj(su) + (t.quiz ? ' quiz' : ' test') : t.title;
    if ((own[t.date] || []).some(n => sameTest(n, [title, su, t.title]))) return;
    // the school lists one test once per group: show it once
    const twin = out.find(x => x.cal && x.dk === t.date && x.title === title);
    if (twin) { twin.ids.push(t.uid); return; }
    out.push({ id: t.uid, ids: [t.uid], kind: 'test', title, dk: t.date, cal: true, done: false });
  });
  return out.sort((a, b) => (a.dk + (a.kind === 'test' ? 0 : 1)).localeCompare(b.dk + (b.kind === 'test' ? 0 : 1)));
}
// Your own "bio test" stands in for the calendar's "Biology test", but never hides a different one that day.
const bareTest = s => String(s || '').toLowerCase().split(/[\s,.:·\-–]+/).filter(w => w && !TESTW.has(w)).join(' ');
function sameTest(mine, names) { const a = Array.from(new Set(bareTest(mine).split(' '))).filter(Boolean); return !a.length || names.some(n => { const b = bareTest(n); return b && a.some(w => w.length > 1 && b.split(' ').some(x => x.indexOf(w) === 0 || w.indexOf(x) === 0)); }); }
// Homework from the last week that isn't done yet: it stays with today until it is.
const lateHw = () => schoolItems(T.addDays(T.todayKey(), -7), 6).filter(x => x.kind === 'hw' && !x.done);
const findItem = id => schoolItems(T.addDays(T.todayKey(), -7), 207).find(x => x.id === id);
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
  if (p.kind === 'food') return logFood(p.title);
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
    setTT(s => { s.hidden = (s.hidden || []).concat(it.ids); });
    return offerUndo('Hidden', () => setTT(s => { s.hidden = (s.hidden || []).filter(x => it.ids.indexOf(x) < 0); }));
  }
  const key = it.kind === 'test' ? 'tests' : 'assignments', before = sch(key);
  school.set('dashboard:school:v1:' + key, before.filter(x => x.id !== it.id));
  offerUndo('Deleted', () => school.set('dashboard:school:v1:' + key, before));
}

/* ================= the day as blocks ================= */
// Where a study session fits between `from` and bedtime, around what's busy: the first gap
// that holds all of it, else the longest gap (shorter session), else nothing. Never past bedtime.
function studySlot(from, bed, busy, len) {
  const up = m => Math.ceil(m / 15) * 15, gaps = [];
  let at = from;
  busy.slice().sort((a, b) => a[0] - b[0]).forEach(b => { if (b[1] <= at) return; if (b[0] > at) gaps.push([at, Math.min(b[0], bed)]); at = Math.max(at, up(b[1] + 15)); });
  gaps.push([at, bed]);
  const size = g => Math.floor((g[1] - g[0]) / 15) * 15;
  const g = gaps.find(x => size(x) >= len) || gaps.reduce((a, b) => (size(b) > size(a) ? b : a));
  const n = Math.min(len, size(g));
  return n >= 30 ? [g[0], g[0] + n] : null;
}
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
  // what repeats today (practice, FRC, gym…)
  const rt = routineOn(k);
  rt.forEach(r => p.blocks.push({ id: 'rt-' + r.id, kind: 'routine', start: r.start, end: r.end, name: r.name, note: 'till ' + hhmm(r.end) }));
  // study before tests: your hours per test, split over the three days before it. Study
  // first and hobbies after (or the other way round), never on top of them.
  const q15 = m => Math.ceil(m / 15) * 15;
  let at = q15((homeAt || 960) + 30);
  const tm = morning(T.addDays(k, 1)), bed = tm ? Math.min(1410, Math.max(1260, tm.pick.leave - 45 - 480 + 1440)) : 1380;
  const busy = rt.filter(r => r.end > at).map(r => [r.start, r.end]);
  if (!studyFirst() && busy.length) at = q15(Math.max.apply(null, busy.map(x => x[1])) + 15);
  schoolItems(T.addDays(k, 1), 2).filter(x => x.kind === 'test').slice(0, 3).forEach(t => {
    const d = T.daysFrom(t.dk, k), len = studyMinutes(d), s = t.title.replace(/ (test|quiz)$/, '');
    if (!len) return;
    const g = studySlot(at, bed, busy, len); if (!g) return;
    p.blocks.push({ id: 'study-' + t.id, kind: 'study', start: g[0], end: g[1], name: 'Study ' + s, note: span(g[1] - g[0]) + ' · test ' + whenMid(t.dk) });
    busy.push(g);
  });
  todos(k).forEach(t => { if (t.at != null && !t.done) p.blocks.push({ id: 'task-' + t.i, kind: 'task', start: t.at, end: t.at + 45, name: t.text, note: '', todo: t }); });
  if (tm) {
    p.blocks.push({ id: 'sleep', kind: 'sleep', start: bed, end: bed + 15, name: 'Sleep', note: '8 h before tomorrow’s ' + (tm.pick.bus ? 'bus ' + hhmm(tm.pick.bus.at) : 'train ' + hhmm(tm.pick.train.dep)) });
  } else p.blocks.push({ id: 'sleep', kind: 'sleep', start: bed, end: bed + 15, name: 'Sleep', note: 'nothing early tomorrow' });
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
// "1.5 l milk", "3.5 km", "ex 2.4": a number, not a date or a time
const UNITS = new Set(['l', 'liter', 'liters', 'litre', 'litres', 'ml', 'kg', 'kilo', 'kilos', 'g', 'gr', 'gram', 'grams', 'km', 'm', 'cm', 'h', 'hr', 'hrs', 'hour', 'hours', 'min', 'mins', 'minutes', 'cup', 'cups', '%', 'ליטר', 'קילו', 'ק"ג', 'ק"מ', 'שעות', 'שעה']);
const NUMW = new Set(['ch', 'chapter', 'ex', 'exercise', 'exercises', 'page', 'pages', 'p', 'section', 'unit', 'question', 'questions', 'q', 'תרגיל', 'תרגילים', 'פרק', 'עמוד', 'שאלה', 'סעיף']);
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
    if (/^\d{1,2}\.\d{1,2}$/.test(w) && (UNITS.has(nx) || NUMW.has(low[i - 1]))) continue;
    if (k == null) {
      if (['today', 'tonight', 'היום', 'הערב'].indexOf(w) >= 0) { k = today; mark(i, i); }
      else if (['tomorrow', 'tmrw', 'tmr', 'מחר'].indexOf(w) >= 0) { k = T.addDays(today, 1); mark(i, i); }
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
  // "ate chicken and rice", "had 2 eggs for breakfast"
  const foodStart = ['ate', 'eaten', 'had', 'אכלתי'].indexOf(low[0]) >= 0 || (low[0] === 'i' && ['ate', 'had'].indexOf(low[1]) >= 0);
  const foodMeal = low.some((w, i) => i > 0 && low[i - 1] === 'for' && ['breakfast', 'lunch', 'dinner', 'snack'].indexOf(w) >= 0);
  const isFood = !isTest && !isHw && (foodStart || foodMeal);
  let rest = words.filter((w, i) => !used.has(i));
  while (rest.length && ['on', 'by', 'at', 'for', 'due', 'ב', 'ל'].indexOf(rest[rest.length - 1].toLowerCase()) >= 0) rest.pop();
  let title = rest.join(' ').trim() || text;
  title = cap(title);
  let subject = null;
  if (isTest || isHw) { const s = rest.filter(w => !TESTW.has(w.toLowerCase()) && !HWW.has(w.toLowerCase()) && ['in', 'on', 'for', 'a'].indexOf(w.toLowerCase()) < 0); subject = s[0] ? cap(s[0]) : null; }
  if (isFood) { const w = title.split(/\s+/); while (w.length && ['i', 'ate', 'eaten', 'had', 'אכלתי'].indexOf(w[0].toLowerCase()) >= 0) w.shift(); title = w.join(' ') || text; }
  return { kind: isTest ? 'test' : isHw ? 'homework' : isFood ? 'food' : 'todo', title, dk: isFood ? today : (k || def), at, dateGiven: k != null, subject };
}
function preview(p) {
  const what = p.kind === 'todo' ? 'To-do' : p.kind === 'test' ? 'Test' : p.kind === 'food' ? 'Food' : 'Homework', d = T.daysFrom(p.dk);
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
  if (b.kind === 'study') return { big: now >= b.start ? b.name + ' till ' + hhmm(b.end) + '.' : b.name + ' at ' + hhmm(b.start) + '.', small: cap(b.note) + (studyFirst() ? '. Hobbies after.' : '.'), button: 'Done', act: () => markDone(b, k) };
  if (b.kind === 'routine') return { big: now >= b.start ? b.name + ' till ' + hhmm(b.end) + '.' : b.name + ' at ' + hhmm(b.start) + '.', small: '', button: now >= b.start ? 'Done' : null, act: () => markDone(b, k) };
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

/* ================= your routine and studying (uid:settings) =================
   tickRoutine = [{id, name, days:[0…6], start:"20:00", end:"21:30", on}] · tickStudyH · tickStudyFirst */
const routineAll = () => { const a = settings && settings.get('tickRoutine'); return (Array.isArray(a) ? a : []).map(r => r && r.id && r.name ? { id: r.id, name: String(r.name), days: (Array.isArray(r.days) ? r.days : []).map(Number).filter(d => d >= 0 && d <= 6).sort(), start: T.tm(r.start), end: T.tm(r.end), on: r.on !== false, raw: r } : null).filter(r => r && r.start != null && r.end != null); };
const routineJSON = r => Object.assign({}, r.raw || {}, { id: r.id, name: r.name, days: r.days.slice().sort(), start: hhmm(r.start), end: hhmm(Math.max(r.end, r.start + 15)), on: !!r.on });
const routineOn = k => routineAll().filter(r => r.on && r.days.indexOf(T.weekday(k)) >= 0).sort((a, b) => a.start - b.start);
function saveRoutine(list, msg, before) { settings.set('tickRoutine', list.map(routineJSON)); resetPlans(); if (msg) offerUndo(msg, () => { settings.set('tickRoutine', before.map(routineJSON)); resetPlans(); render(); }); }
const daysText = d => { const s = d.slice().sort(); if (s.length === 7) return 'Every day'; if (s.join() === '0,1,2,3,4') return 'Sun to Thu'; if (!s.length) return 'No days picked'; const n = s.map(x => DAY_S[x]); return n.length === 1 ? n[0] : n.slice(0, -1).join(', ') + ' and ' + n[n.length - 1]; };
const studyHours = () => Math.max(1, Math.min(12, +(settings && settings.get('tickStudyH')) || 5));
const studyFirst = () => !(settings && settings.get('tickStudyFirst') === false);
function studyMinutes(d) {
  const units = studyHours() * 2, a1 = Math.ceil(units * 0.4), rest = units - a1, a2 = Math.ceil(rest / 2), a3 = rest - a2;
  return 30 * (d <= 1 ? a1 : d === 2 ? a2 : d === 3 ? a3 : 0);
}
// FRC at school, practice next door: starting within half an hour of school ending moves the trip home after it
function schoolOut(k, end) { const r = routineOn(k).find(x => x.start >= end - 10 && x.start <= end + 30); return r ? Math.max(end, r.end) : end; }

/* ================= gym (uid:po-coach) and food (uid:food) =================
   Same keys as the website's gym and food pages; logs merge per exercise, food per entry. */
const GTPL = 'dashboard:gym:v1:template', GLOG = 'dashboard:gym:v1:logs', GACT = 'dashboard:gym:v1:activeDay';
function mergeLogs(a, b) {
  if (!a || typeof a !== 'object') return b || {};
  if (!b || typeof b !== 'object') return a;
  const out = {};
  new Set(Object.keys(a).concat(Object.keys(b))).forEach(d => { const x = a[d] || {}, y = b[d] || {}, day = {}; new Set(Object.keys(x).concat(Object.keys(y))).forEach(id => { day[id] = y[id] !== undefined ? y[id] : x[id]; }); out[d] = day; });
  return out;
}
function mergeDays(a, b) {
  const out = {};
  new Set(Object.keys(a || {}).concat(Object.keys(b || {}))).forEach(d => {
    const x = (a || {})[d] || {}, y = (b || {})[d] || {}, by = new Map();
    (x.entries || []).concat(y.entries || []).forEach(e => { if (!e || !e.id) return; const c = by.get(e.id); if (!c || (e.updatedAt || e.at || 0) >= (c.updatedAt || c.at || 0)) by.set(e.id, e); });
    out[d] = Object.assign({}, x, y, { entries: Array.from(by.values()) });
  });
  return out;
}
const num = v => String(Math.round(v * 100) / 100);
const exOf = e => { const t = String(e.target || ''), w = parseFloat(t.replace(',', '.')); return { id: e.id, name: String(e.name || 'Exercise'), sets: Math.max(1, parseInt(e.sets, 10) || 3), lo: parseInt(e.repMin, 10) || 8, hi: Math.max(parseInt(e.repMin, 10) || 8, parseInt(e.repMax, 10) || 12), target: isNaN(w) ? null : w, unit: /lb/i.test(t) ? 'lb' : 'kg', bw: !!e.bw, uni: !!e.unilateral, step: !isNaN(w) && w <= 12 ? 1.25 : 2.5 }; };
const workouts = () => { const t = gym && gym.get(GTPL); return (Array.isArray(t) ? t : []).filter(d => d && d.id).map(d => ({ id: d.id, name: String(d.name || 'Workout'), ex: (d.exercises || []).filter(e => e && e.id).map(exOf) })); };
const glogs = () => { const l = gym && gym.get(GLOG); return l && typeof l === 'object' ? l : {}; };
const isDate = k => /^\d{4}-\d{2}-\d{2}$/.test(k);
function parseSet(txt) {
  const raw = String(txt || '').trim(); if (!raw) return null;
  let m = raw.match(/(\d+(?:[.,]\d+)?)\s*(?:kg|lb)?\s*[x×*]\s*(\d+(?:[.,]\d+)?)/i);
  if (m) return { w: parseFloat(m[1].replace(',', '.')), r: parseFloat(m[2].replace(',', '.')) };
  const n = raw.match(/\d+(?:\.\d+)?/g); return n && n.length === 1 ? { w: null, r: parseFloat(n[0]) } : null;
}
const setText = (ex, v) => (ex.bw || v.w == null) ? num(v.r) : num(v.w) + ex.unit + ' x ' + num(v.r);
const setLabel = (ex, v) => (ex.bw || v.w == null) ? num(v.r) : num(v.w) + '×' + num(v.r);
const hasLog = (day, w) => !!day && w.ex.some(ex => Object.keys(day[ex.id] || {}).some(k => /^set/.test(k) && String(day[ex.id][k] || '').trim()));
function currentWorkout() {
  const all = workouts(); if (!all.length) return null;
  if (S.gymPick) { const w = all.find(x => x.id === S.gymPick); if (w) return w; }
  const L = glogs(), t = L[T.todayKey()];
  const td = all.find(w => hasLog(t, w) || (t && t.__new && t.__new[w.id])); if (td) return td;
  const ds = Object.keys(L).filter(d => isDate(d) && d < T.todayKey()).sort().reverse();
  for (const d of ds) { const i = all.findIndex(w => hasLog(L[d], w)); if (i >= 0) return all[(i + 1) % all.length]; }
  return all.find(w => w.id === gym.get(GACT)) || all[0];
}
function sessionKey(w) {
  const L = glogs(), t = T.todayKey();
  if (hasLog(L[t], w) || (L[t] && L[t].__new && L[t].__new[w.id])) return t;
  const ws = T.addDays(t, -T.weekday(t));
  return Object.keys(L).filter(d => isDate(d) && d >= ws && d < t && hasLog(L[d], w)).sort().pop() || t;
}
const cell = (ex, i, sk) => { const v = String(((glogs()[sk] || {})[ex.id] || {})['set' + i] || '').trim(); return v || null; };
function lastSession(ex, before) {
  const L = glogs();
  for (const d of Object.keys(L).filter(x => isDate(x) && x < before).sort().reverse()) {
    const log = (L[d] || {})[ex.id]; if (!log) continue;
    const sets = Object.keys(log).filter(k => /^set\d+$/.test(k)).sort((a, b) => +a.slice(3) - +b.slice(3)).map(k => parseSet(log[k])).filter(Boolean);
    if (sets.length) return { dk: d, sets };
  }
  return null;
}
function gplan(ex, sk) {
  const prev = lastSession(ex, sk);
  if (!prev) return { w: ex.bw ? null : ex.target, r: ex.lo, tip: ex.target == null || ex.bw ? 'First time · aim for ' + ex.lo + ' reps' : 'First time · ' + num(ex.target) + ' ' + ex.unit + ' for ' + ex.lo };
  const gap = T.daysFrom(sk, prev.dk), avg = prev.sets.reduce((a, s) => a + s.r, 0) / prev.sets.length, ws = prev.sets.map(s => s.w).filter(w => w != null);
  if (ex.bw || !ws.length) {
    if (gap > 21) return { w: null, r: Math.max(ex.lo, Math.round(avg)), tip: 'Back after a break · same as last time' };
    const t = avg >= ex.lo ? Math.ceil(avg) + 1 : ex.lo;
    return { w: null, r: t, tip: 'Body weight · aim for ' + t + ' on each set' };
  }
  const w = Math.max.apply(null, ws), up = Math.round((w + ex.step) / ex.step) * ex.step;
  if (gap > 21) return { w, r: ex.lo, tip: 'Back after a break · same weight as last time' };
  if (avg >= ex.hi) return { w: up, r: ex.lo, tip: 'Up to ' + num(up) + ' ' + ex.unit + ' today, ' + ex.lo + ' reps is enough' };
  if (avg >= ex.lo) return { w, r: Math.min(ex.hi, Math.ceil(avg) + 1), tip: 'Get ' + ex.hi + ' on all ' + ex.sets + ' and next time it goes up to ' + num(up) };
  return { w, r: ex.lo, tip: 'Same as last time · aim for ' + ex.lo };
}
function lastText(ex, sk) {
  const p = lastSession(ex, sk); if (!p) return 'New';
  const ws = Array.from(new Set(p.sets.map(s => s.w).filter(w => w != null))), reps = p.sets.map(s => num(s.r)).join(', ');
  if (!ws.length || ex.bw) return 'Last: ' + reps;
  return ws.length === 1 ? 'Last: ' + num(ws[0]) + ' × ' + reps : 'Last: ' + p.sets.map(s => setLabel(ex, s)).join(', ');
}
function logSet(ex, i, w, text) {
  const sk = sessionKey(w), before = glogs(), all = Object.assign({}, before), day = Object.assign({}, all[sk] || {}), e = Object.assign({}, day[ex.id] || {});
  ['set' + i].concat(ex.uni ? ['set' + i + 'R'] : []).forEach(k => { if (text == null) delete e[k]; else e[k] = text; });
  e.nm = ex.name; e.dn = w.name; day[ex.id] = e; all[sk] = day;
  gym.set(GLOG, all); gym.set(GACT, w.id);
  if (text == null) offerUndo('Set cleared', () => gym.set(GLOG, before));
}
const score = v => v.w != null ? v.w * (1 + Math.min(v.r, 15) / 30) : v.r;
function records() {
  const L = glogs(), days = Object.keys(L).filter(isDate).sort(), seen = {}, out = [];
  workouts().forEach(w => w.ex.forEach(ex => {
    if (seen[ex.id]) return; seen[ex.id] = 1;
    let best = null, first = null;
    days.forEach(d => { const log = (L[d] || {})[ex.id]; if (!log) return; const sets = Object.keys(log).filter(k => /^set/.test(k)).map(k => parseSet(log[k])).filter(Boolean); if (!sets.length) return; const top = sets.reduce((a, b) => score(b) > score(a) ? b : a); if (!first) first = { v: top, d }; if (!best || score(top) > score(best)) best = top; });
    if (!best || !first || score(best) <= score(first.v)) return;
    out.push({ name: ex.name, best: ex.bw || best.w == null ? num(best.r) + ' in a row' : num(best.w) + ' ' + ex.unit + ' × ' + num(best.r),
      from: ex.bw || first.v.w == null ? 'up from ' + num(first.v.r) : first.v.w === best.w ? 'up from ' + num(first.v.r) + ' reps' : 'up from ' + num(first.v.w) + ' in ' + MON_L[mnum(first.d) - 1], gain: score(best) / Math.max(1, score(first.v)) });
  }));
  return out.sort((a, b) => b.gain - a.gain).slice(0, 3);
}
function saveWorkout(id, nm, lines) {
  const before = gym.get(GTPL) || [], all = (Array.isArray(before) ? before : []).slice(), old = id ? all.find(d => d.id === id) : null, oldEx = (old && old.exercises) || [];
  const exs = [];
  lines.forEach(raw => {
    const line = raw.trim(); if (!line) return;
    let n = line, sets = 3, lo = 8, hi = 12, target = '', bw = true, m = line.match(/(\d+)\s*[x×]\s*(\d+)(?:\s*[-–]\s*(\d+))?/);
    if (m) { sets = +m[1]; lo = +m[2]; hi = m[3] ? +m[3] : lo; n = line.slice(0, m.index); }
    const mw = line.match(/(\d+(?:[.,]\d+)?)\s*(kg|lb)/i);
    if (mw) { target = mw[1].replace(',', '.') + mw[2].toLowerCase(); bw = false; if (n === line) n = line.slice(0, mw.index); }
    n = n.replace(/^[\s,·\-–@]+|[\s,·\-–@]+$/g, ''); if (!n) return;
    const e = Object.assign({}, oldEx.find(x => String(x.name || '').toLowerCase() === n.toLowerCase()) || { id: 'ex_' + newId() });
    Object.assign(e, { name: n, sets, repMin: lo, repMax: Math.max(lo, hi), target, bw });
    exs.push(e);
  });
  const nid = id || 'd_' + newId(), day = Object.assign({}, old || {}, { id: nid, name: nm || 'Workout', exercises: exs }), i = all.findIndex(d => d.id === nid);
  if (i >= 0) all[i] = day; else all.push(day);
  gym.set(GTPL, all);
  offerUndo(old ? 'Workout saved' : 'Workout added', () => gym.set(GTPL, before));
  return nid;
}
function removeWorkout(id) {
  const before = gym.get(GTPL) || [];
  gym.set(GTPL, before.filter(d => d.id !== id)); if (S.gymPick === id) S.gymPick = null;
  offerUndo('Workout removed', () => gym.set(GTPL, before));
}
function eatAgain(id) {
  let src = null;
  for (let i = 0; i < 14 && !src; i++) src = (((foodDays()[T.addDays(T.todayKey(), -i)] || {}).entries) || []).find(e => e && e.id === id);
  if (!src) return;
  const now = Date.now(), e = Object.assign({}, src, { id: 'e' + newId(), group: mealGroup(), at: now, updatedAt: now }), k = T.todayKey();
  delete e.deleted;
  putFood(k, l => l.push(e));
  offerUndo('Logged ' + e.name, () => deleteFood([e.id], k, true));
}
const workoutLines = id => { const d = (gym.get(GTPL) || []).find(x => x.id === id); return ((d && d.exercises) || []).map(e => e.name + ' ' + (e.sets || 3) + 'x' + (e.repMin || 8) + ((e.repMax || 0) > (e.repMin || 8) ? '-' + e.repMax : '') + (e.target ? ' ' + e.target : '')); };
const gymPaused = () => { const g = routineAll().filter(r => /gym/i.test(r.name)); return g.length > 0 && g.every(r => !r.on); };

const foodDays = () => { const d = food && food.get('days'); return d && typeof d === 'object' ? d : {}; };
const foodEntries = k => (((foodDays()[k] || {}).entries) || []).filter(e => e && e.id && !e.deleted).map(e => ({ id: e.id, name: String(e.name || 'Food'), kcal: e.n && e.n.kcal != null ? +e.n.kcal : null, prot: e.n && e.n.protein_g != null ? +e.n.protein_g : null, at: +e.at || 0 })).sort((a, b) => a.at - b.at);
const foodTargets = () => { const c = (food && food.get('custom')) || {}; return { kcal: c.kcal ? +c.kcal : null, prot: c.protein_g ? +c.protein_g : null }; };
function putFood(k, fn) { const days = Object.assign({}, foodDays()), day = Object.assign({}, days[k] || {}), l = (day.entries || []).slice(); fn(l); day.entries = l; days[k] = day; food.set('days', days); }
const mealGroup = () => { const h = Math.floor(T.nowMin() / 60); return h < 11 ? 'breakfast' : h < 16 ? 'lunch' : h < 21 ? 'dinner' : 'snacks'; };
function newFood(nm, kcal, prot, extra, src) {
  const now = Date.now(), n = Object.assign({}, extra || {});
  if (kcal != null) n.kcal = Math.round(kcal);
  if (prot != null) n.protein_g = Math.round(prot * 10) / 10;
  return { id: 'e' + newId(), group: mealGroup(), foodId: null, name: nm, qty: 1, unit: 'serving', n, src, at: now, updatedAt: now };
}
const ROUGH = [['egg', 78, 6], ['toast', 80, 3], ['bread', 80, 3], ['rice', 200, 4], ['chicken', 250, 35], ['pasta', 350, 12], ['banana', 105, 1], ['apple', 95, 0], ['yogurt', 150, 12], ['milk', 120, 8], ['oat', 300, 10], ['pita', 165, 5], ['hummus', 180, 6], ['schnitzel', 400, 30], ['salad', 100, 2], ['pizza', 285, 12], ['burger', 500, 25], ['shake', 160, 30], ['coffee', 60, 3], ['cheese', 110, 7], ['tuna', 120, 26], ['falafel', 330, 13], ['shawarma', 600, 40], ['cereal', 200, 5], ['sandwich', 350, 15], ['steak', 450, 45], ['fish', 250, 30]];
function guess(t) { t = t.toLowerCase(); let k = 0, p = 0; ROUGH.forEach(([w, kc, pr]) => { if (t.indexOf(w) < 0) return; const m = t.match(new RegExp('(\\d+)\\s*' + w)); const n = m ? +m[1] : 1; k += kc * n; p += pr * n; }); return k ? { kcal: k, prot: p } : null; }
// "2 eggs and toast" → the website's food AI. Without it, a rough guess (and you're told so).
async function logFood(text) {
  const t = String(text || '').trim(); if (!t) return '';
  const k = T.todayKey(); let items = [], note = '';
  if (!T.DEMO) {
    try {
      const ses = await T.sb().auth.getSession(), token = ses.data.session && ses.data.session.access_token;
      const r = await fetch('/api/food', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ text: t, token }) });
      const j = await r.json();
      if (j.ok && j.items && j.items.length) items = j.items.map(it => newFood(cap(String(it.name || t)) + (it.qty_desc ? ' (' + it.qty_desc + ')' : ''), it.kcal, it.protein_g, { carbs_g: it.carbs_g, fat_g: it.fat_g }, 'ai'));
      else note = j.error === 'not-allowed' ? 'The food AI isn’t on for your account, so this is a rough guess.' : 'Couldn’t reach the food AI, so this is a rough guess.';
    } catch (e) { note = 'No connection, so this is a rough guess.'; }
  }
  if (!items.length) { const g = guess(t); items = [newFood(cap(t), g && g.kcal, g && g.prot, null, 'guess')]; if (!g && !T.DEMO) note = 'Saved without calories: the app couldn’t tell.'; }
  const ids = items.map(x => x.id);
  putFood(k, l => items.forEach(x => l.push(x)));
  offerUndo(items.length === 1 ? 'Logged ' + items[0].name : 'Logged ' + items.length + ' foods', () => deleteFood(ids, k, true));
  return note;
}
function deleteFood(ids, k, quiet) {
  putFood(k, l => l.forEach((e, i) => { if (ids.indexOf(e.id) >= 0) l[i] = Object.assign({}, e, { deleted: true, updatedAt: Date.now() }); }));
  if (!quiet) offerUndo('Deleted', () => putFood(k, l => l.forEach((e, i) => { if (ids.indexOf(e.id) >= 0) { const n = Object.assign({}, e, { updatedAt: Date.now() }); delete n.deleted; l[i] = n; } })));
}
function foodFavs() {
  const c = {};
  for (let i = 0; i < 14; i++) foodEntries(T.addDays(T.todayKey(), -i)).forEach(e => { const key = e.name.toLowerCase(); c[key] = c[key] || { n: 0, e }; c[key].n++; });
  return Object.values(c).sort((a, b) => b.n - a.n).slice(0, 3).map(x => x.e);
}

/* ================= friends (profiles, friendships, presence, locations) =================
   A friend's trip is a PLAN. Where they are only ever comes from a fresh shared location. */
const FR = { loaded: false, failed: false, me: null, people: [], incoming: [], outgoing: [], trips: {}, locs: {}, at: 0, busy: false, sent: null, alert: null };
const FCOL = ['#FF8FB8', '#8FC8FF', '#B8F28F', '#FFD36E', '#C9A7FF', '#7EE0D2'];
const fcol = p => FCOL[Math.max(0, FR.people.indexOf(p)) % FCOL.length];
const fname = p => p.name || p.username;
const shareTrip = () => !!(settings && settings.get('shareTrip') === true);
const rideOk = (k, home) => { const r = settings && settings.get(home ? 'rideOkHome' : 'rideOk'); return r && typeof r[k] === 'number' ? r[k] : null; };
function setRideOk(k, home, train) {
  const key = home ? 'rideOkHome' : 'rideOk', r = Object.assign({}, settings.get(key) || {}), t = T.todayKey();
  Object.keys(r).forEach(x => { if (x < t) delete r[x]; });
  if (train == null) delete r[k]; else r[k] = train;
  settings.set(key, r); FR.sent = null; publishTrip();
}
async function q(fn) { await T.sb().auth.getSession(); const r = await fn(T.sb()); if (r.error) throw r.error; return r.data; }
async function loadFriends(force) {
  if (T.DEMO || FR.busy || !T.uid()) return;
  if (!force && Date.now() - FR.at < 15000) return;
  FR.busy = true;
  try {
    const uid = T.uid();
    FR.me = await q(sb => sb.from('profiles').select('id,username,display_name').eq('id', uid).maybeSingle());
    const fr = await q(sb => sb.from('friendships').select('id,requester,addressee,status')) || [];
    const other = f => f.requester === uid ? f.addressee : f.requester, ids = Array.from(new Set(fr.map(other)));
    const profs = {};
    if (ids.length) (await q(sb => sb.from('profiles').select('id,username,display_name').in('id', ids)) || []).forEach(p => { profs[p.id] = p; });
    const person = f => { const o = other(f), p = profs[o] || {}; return { id: o, fid: f.id, username: p.username || 'someone', name: p.display_name || '' }; };
    FR.people = fr.filter(f => f.status === 'accepted').map(person).sort((a, b) => fname(a).localeCompare(fname(b)));
    FR.incoming = fr.filter(f => f.status !== 'accepted' && f.addressee === uid).map(person);
    FR.outgoing = fr.filter(f => f.status !== 'accepted' && f.requester === uid).map(person);
    FR.trips = {}; FR.locs = {};
    if (FR.people.length) {
      const pid = FR.people.map(p => p.id);
      try { (await q(sb => sb.from('presence').select('user_id,trip').in('user_id', pid)) || []).forEach(p => { if (p.trip) FR.trips[p.user_id] = p.trip; }); } catch (e) {}
      try { (await q(sb => sb.from('locations').select('user_id,lat,lng,loc_at').in('user_id', pid)) || []).forEach(l => { FR.locs[l.user_id] = l; }); } catch (e) {}
    }
    FR.failed = false;
  } catch (e) { console.warn('[tick] friends', e); FR.failed = true; }
  FR.loaded = true; FR.busy = false; FR.at = Date.now();
  publishTrip();
  checkSwitches();
  if (S.view === 'friends') renderFriends();
}
const seg = (m, k, d) => [m, k, d == null ? '' : String(d)];
function legTo(w) {
  const s = [seg(w.leave, 'walk', w.bus ? 'stop' : 'rh')];
  if (w.bus) s.push(seg(w.bus.at, 'bus', w.bus.line), seg(w.bus.off, 'station', 'rh'));
  s.push(seg(w.train.dep, 'train', w.train.no || ''));
  if (w.hzBus) s.push(seg(w.train.arr, 'walk', 'hzstop'), seg(w.hzBus.at, 'bus', w.hzBus.line + (w.hzNick ? ' · ' + w.hzNick : '')), seg(w.hzBus.off, 'walk', 'school'));
  else s.push(seg(w.train.arr, 'walk', 'school'));
  s.push(seg(w.arrive, 'school', ''));
  return s;
}
function legHome(w) {
  const s = [seg(w.leave, 'walk', w.hzBus ? 'hzstop' : 'hz')];
  if (w.hzBus) s.push(seg(w.hzBus.at, 'bus', w.hzBus.line), seg(w.hzBus.off, 'station', 'hz'));
  else s.push(seg(Math.min(w.train.dep, w.leave + hzWalk()), 'station', 'hz'));
  s.push(seg(w.train.dep, 'train', w.train.no || ''), seg(w.train.arr, 'station', 'rh'));
  if (w.bus) s.push(seg(w.bus.at, 'bus', w.bus.line));
  s.push(seg(w.arrive, 'home', ''));
  return s;
}
function weekPlan() {
  const days = {};
  for (let o = 0; o < 7; o++) {
    const k = T.addDays(T.todayKey(), o), m = morning(k), a = afternoon(k), d = {};
    if (m) { d.to = legTo(m.pick); if (rideOk(k) === m.pick.train.dep) d.ok = 1; }
    if (a) { d.home = legHome(a.pick); if (rideOk(k, true) === a.pick.train.dep) d.okHome = 1; }
    if (d.to || d.home) days[k] = d;
  }
  return Object.keys(days).length ? { v: 3, days } : null;
}
async function publishTrip() {
  if (T.DEMO || !shareTrip() || !T.uid()) return;
  const t = weekPlan(); if (!t) return;
  const key = JSON.stringify(t);
  if (FR.sent && FR.sent.key === key && Date.now() - FR.sent.at < 30 * 60e3) return;
  try { await q(sb => sb.from('presence').upsert({ user_id: T.uid(), trip: t, updated_at: new Date().toISOString() }, { onConflict: 'user_id' })); FR.sent = { key, at: Date.now() }; } catch (e) {}
}
async function setShare(on) {
  settings.set('shareTrip', !!on); FR.sent = null;
  if (on) publishTrip(); else if (!T.DEMO) { try { await q(sb => sb.from('presence').upsert({ user_id: T.uid(), trip: null, updated_at: new Date().toISOString() }, { onConflict: 'user_id' })); } catch (e) {} }
  if (S.view === 'friends') renderFriends();
}
function legOf(p, k, dir) {
  const t = FR.trips[p.id], d = t && t.v === 3 && t.days && t.days[k], l = d && d[dir];
  return Array.isArray(l) && l.length && l.every(x => Array.isArray(x) && typeof x[0] === 'number') ? l : null;
}
const trainOf = l => { const x = l && l.find(s => s[1] === 'train'); return x ? x[0] : null; };
const okOf = (p, k, dir) => { const t = FR.trips[p.id]; return !!(t && t.days && t.days[k] && t.days[k][dir === 'to' ? 'ok' : 'okHome']); };
function planText(l, dir) {
  const bus = l.find(s => s[1] === 'bus'), tr = trainOf(l);
  if (dir === 'to') return (bus ? 'bus ' + String(bus[2]).split(' ')[0] + ' at ' + hhmm(bus[0]) + ', then ' : 'leave at ' + hhmm(l[0][0]) + ', then ') + (tr != null ? 'the ' + hhmm(tr) + ' train' : 'school');
  return 'leave school ' + hhmm(l[0][0]) + (tr != null ? ', the ' + hhmm(tr) + ' train home' : '');
}
function liveOf(p) {
  const l = FR.locs[p.id]; if (!l || l.lat == null || !l.loc_at) return null;
  const age = Math.max(0, Math.round((Date.now() - Date.parse(l.loc_at)) / 60e3)); if (age > 20) return null;
  const ll = [+l.lat, +l.lng];
  if (C.dist(ll, C.RH_LL) < 350) return { age, place: 'At Rosh HaAyin North station', stage: 3 };
  if (C.dist(ll, C.HZ_LL) < 350) return { age, place: 'At Herzliya station', stage: 5 };
  if (C.dist(ll, C.SCHOOL.main.ll) < 220) return { age, place: 'At school', stage: 7 };
  return { age, place: null, stage: null };
}
// Before 12:45 the way to school, then the way home, then the next school morning.
function ride() {
  const t = T.todayKey(), now = T.nowMin(), m = morning(t), a = afternoon(t);
  if (now < 765 && m && now < m.pick.arrive + 60) return { dk: t, dir: 'to', title: 'This morning’s ride', mine: m };
  if (a && now < a.pick.arrive) return { dk: t, dir: 'home', title: 'Ride home · today', mine: a };
  for (let i = 1; i <= 7; i++) { const d = T.addDays(t, i), mm = morning(d); if (mm) return { dk: d, dir: 'to', title: i === 1 ? 'Tomorrow’s ride · ' + DAY_L[T.weekday(d)] : DAY_L[T.weekday(d)] + '’s ride', mine: mm }; }
  return { dk: T.addDays(t, 1), dir: 'to', title: 'Tomorrow’s ride', mine: null };
}
function checkSwitches() {
  const r = ride(), mine = r.mine ? r.mine.pick.train.dep : null, seen = T.readJSON('tick:seenTrains') || {};
  FR.people.forEach((p, i) => {
    const t = trainOf(legOf(p, r.dk, r.dir)); if (t == null) return;
    const key = p.id + '|' + r.dk + '|' + r.dir;
    if (seen[key] != null && seen[key] !== t && t !== mine) FR.alert = { p, t };
    if (T.DEMO && !FR.alert && i === 0 && t !== mine) FR.alert = { p, t };
    seen[key] = t;
  });
  Object.keys(seen).forEach(k => { if ((k.split('|')[1] || '') < T.addDays(T.todayKey(), -1)) delete seen[k]; });
  T.writeJSON('tick:seenTrains', seen);
}
function joinTrain(train, r) {
  const plan = r.mine, w = plan && plan.ways.find(x => x.train.dep === train); if (!w) return;
  choose(w, plan); resetPlans(); setRideOk(r.dk, r.dir === 'home', train); buzz();
}
function demoFriends() {
  FR.loaded = true; FR.me = { username: 'tom', display_name: 'Tom' };
  FR.people = [{ id: 'n', fid: 1, username: 'noa.k', name: 'Noa' }, { id: 'd', fid: 2, username: 'dan_l', name: 'Dan' }, { id: 'm', fid: 3, username: 'maya', name: 'Maya' }];
  FR.locs = { n: { lat: C.RH_LL[0], lng: C.RH_LL[1], loc_at: new Date(Date.now() - 120e3).toISOString() } };
  FR.trips = {};
  FR.people.forEach((p, i) => {
    const days = {};
    for (let o = 0; o < 3; o++) {
      const k = T.addDays(T.todayKey(), o), m = morning(k), a = afternoon(k), d = {};
      if (m) { const w = m.ways[Math.max(0, Math.min(m.ways.length - 1, m.chosen + (i === 1 ? -1 : 1)))]; d.to = legTo(w); if (i !== 1) d.ok = 1; }
      if (a) { d.home = legHome(a.ways[Math.min(a.ways.length - 1, i === 2 ? 1 : 0)]); if (i === 0) d.okHome = 1; }
      if (d.to || d.home) days[k] = d;
    }
    if (Object.keys(days).length) FR.trips[p.id] = { v: 3, days };
  });
  checkSwitches();
}

/* ================= pages ================= */
const ICON = {
  plus: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 5v14M5 12h14"/></svg>',
  chev: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 9l6 6 6-6"/></svg>',
  back: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M15 6l-6 6 6 6"/></svg>',
  x: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18"/></svg>',
  out: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M7 17L17 7M9 7h8v8"/></svg>',
  tick: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>'
};
const avatarBtn = () => '<button type="button" class="avatar" data-act="you" aria-label="You and settings">' + esc(name().charAt(0).toUpperCase()) + '</button>';
const pageHead = (title, sub) => '<header class="phead"><div><h1 class="title">' + esc(title) + '</h1>' + (sub ? '<p class="range">' + esc(sub) + '</p>' : '') + '</div>' + avatarBtn() + '</header>';
const iso = s => '⁨' + s + '⁩';
const stepRow = (label, note, val, unit, act) => '<div class="srow2"><span class="sl"><span>' + esc(label) + '</span>' + (note ? '<span class="sn">' + esc(note) + '</span>' : '') + '</span><button type="button" class="rnd" data-act="' + act + '" data-v="-1" aria-label="Less">−</button><b class="sv">' + esc(val + (unit ? ' ' + unit : '')) + '</b><button type="button" class="rnd" data-act="' + act + '" data-v="1" aria-label="More">+</button></div>';
const switchRow = (label, note, on, act, v) => '<button type="button" class="srow2 sw' + (on ? ' on' : '') + '" role="switch" aria-checked="' + !!on + '" data-act="' + act + '"' + (v ? ' data-v="' + esc(v) + '"' : '') + '><span class="sl"><span>' + esc(label) + '</span>' + (note ? '<span class="sn">' + esc(note) + '</span>' : '') + '</span><i></i></button>';
// re-render without losing what you're typing
function keepTyping(fn) {
  const a = document.activeElement, id = a && a.id, val = a && 'value' in a ? a.value : null, sel = a && a.selectionStart;
  fn();
  if (id) { const n = document.getElementById(id); if (n && n !== a) { if (val != null) n.value = val; n.focus(); try { if (sel != null) n.setSelectionRange(sel, sel); } catch (e) {} } }
}

/* ---------- Week ---------- */
function renderWeek() {
  const today = T.todayKey(), sun = T.addDays(today, -T.weekday(today)), days = [0, 1, 2, 3, 4, 5, 6].map(i => T.addDays(sun, i)), sat = days[6];
  const items = schoolItems(sun, 220).filter(x => !x.done), late = lateHw();
  const range = mnum(sun) === mnum(sat) ? dnum(sun) + '–' + dnum(sat) + ' ' + MON_L[mnum(sun) - 1] : dnum(sun) + ' ' + MON_L[mnum(sun) - 1] + ' – ' + dnum(sat) + ' ' + MON_L[mnum(sat) - 1];
  if (S.dayOpen === null) S.dayOpen = today;
  let h = '<div class="week">' + pageHead('This week', range) + focusBlock(items.filter(x => x.dk >= today)) + '<div class="wdays">';
  const now = T.nowMin(), pct = m => Math.max(0, Math.min(100, (m - 360) / 1020 * 100));
  days.forEach(k => {
    const isT = k === today, past = k < today, open = S.dayOpen === k, p = buildPlan(k), blocks = p.blocks.filter(b => b.kind !== 'wake' && b.kind !== 'sleep');
    const its = items.filter(x => x.dk === k && !(past && x.kind === 'hw')), lates = isT ? late : [], first = p.times ? p.times.start : 480;
    const parts = its.map(x => x.kind === 'test' ? x.title : x.title + ' due').concat(lates.map(x => x.title + ' was due ' + whenMid(x.dk)), blocks.filter(b => ['school', 'study', 'routine', 'task'].indexOf(b.kind) >= 0).map(b => b.name + ' ' + hhmm(b.start)));
    const sum = parts.length ? parts.map(iso).join(' · ') : (p.holiday ? 'No school · ' + iso(p.holiday) : 'Free day');
    const strip = '<span class="mstrip"><i class="track"></i>' + blocks.map(b => '<i class="seg" style="left:' + pct(b.start).toFixed(2) + '%;width:' + Math.max(0.8, pct(b.end) - pct(b.start)).toFixed(2) + '%;background:' + (past ? 'var(--ink)' : isT ? (b.end <= now ? 'var(--ink)' : b.start <= now + 90 ? 'var(--acc)' : 'var(--future)') : 'var(--future)') + '"></i>').join('') +
      its.map(x => '<i class="due" style="left:' + pct(x.kind === 'test' ? first + 45 : first).toFixed(2) + '%"></i>').join('') + '</span>';
    h += '<div class="wday"><button type="button" class="wrow" data-act="dayopen" data-v="' + k + '" aria-expanded="' + open + '"><span class="wdn"><b class="' + (isT ? 'acc' : '') + '">' + (isT ? 'Today' : DAY_S[T.weekday(k)]) + '</b><span>' + dnum(k) + '</span></span><span class="wmid">' + strip + '<span class="wsum' + (past ? ' past' : '') + '">' + esc(sum) + '</span></span><span class="ring' + (open ? ' on' : '') + '">' + ICON.chev + '</span></button>';
    if (open) {
      const rows = blocks.map(b => ({ t: b.start, n: b.kind === 'tripTo' ? 'Leave · ' + b.name : b.kind === 'tripHome' ? 'Ride home · home ' + hhmm(b.end) : b.kind === 'task' ? b.name : b.name + ' until ' + hhmm(b.end), due: false }))
        .concat(its.map(x => ({ t: x.kind === 'test' ? first + 45 : first, n: x.kind === 'test' ? x.title : x.title + ' due', due: true, it: x })), lates.map(x => ({ t: -1, n: x.title + ' was due ' + whenMid(x.dk), due: true, it: x })))
        .concat(todos(k).filter(t => !t.done && t.at == null).map(t => ({ t: 1440, n: t.text, due: false }))).sort((a, b) => a.t - b.t);
      h += '<div class="wopen">' + (rows.length ? rows.map(r => '<div class="wit' + (r.it ? ' irow" data-id="' + esc(r.it.id) : '') + '"><span>' + (r.t >= 1440 || r.t < 0 ? '' : hhmm(r.t)) + '</span>' + (r.it ? '<button type="button" class="due" data-act="imenu" aria-label="' + esc(r.n) + ': options">' + esc(r.n) + '</button>' + (r.it.kind === 'hw' ? '<button type="button" class="ul" data-act="hwtick" aria-label="' + esc(r.it.title) + ': done">Done</button>' : '') : '<span>' + esc(r.n) + '</span>') + '</div>').join('') : '<div class="wit"><span></span><span class="dim">Nothing planned</span></div>') + '</div>';
    }
    h += '</div>';
  });
  h += '</div>' + comingUp(items.filter(x => x.dk > sat)) + '</div>';
  $('#main').innerHTML = h;
}
function focusBlock(items) {
  const test = items.find(x => x.kind === 'test' && T.daysFrom(x.dk) <= 7);
  if (!test) return '<div class="focus empty"></div>';
  const sessions = [3, 2, 1].map(d => { const k = T.addDays(test.dk, -d), b = buildPlan(k).blocks.find(x => x.id === 'study-' + test.id); return b ? { k, mins: b.end - b.start, done: doneBlocks.has(k + '|' + b.id) || k < T.todayKey() || (k === T.todayKey() && T.nowMin() >= b.end) } : null; }).filter(Boolean);
  const total = sessions.reduce((a, s) => a + s.mins, 0), next = sessions.findIndex(s => !s.done), also = items.find(x => x.id !== test.id && T.daysFrom(x.dk) <= 7);
  const hrs = m => m % 60 === 0 ? m / 60 + ' h' : m < 60 ? m + ' min' : (m / 60) + ' h';
  return '<div class="focus"><p class="ft"><i class="dot acc"></i>' + esc(test.title + ', ' + whenMid(test.dk)) + '</p>' +
    (sessions.length ? '<p class="fs">' + esc(hrs(total) + ' of study planned' + (studyFirst() ? ', before your hobbies' : '') + ': ' + sessions.map(s => DAY_S[T.weekday(s.k)] + ' ' + hrs(s.mins)).join(' · ')) + '</p><div class="fbar" role="img" aria-label="Study progress: ' + sessions.filter(s => s.done).length + ' of ' + sessions.length + ' sessions done">' + sessions.map((s, i) => '<i style="flex:' + s.mins + ';background:' + (s.done ? 'var(--ink)' : i === next ? 'var(--acc)' : 'var(--future)') + '"></i>').join('') + '</div>'
      : '<p class="fs">' + (T.daysFrom(test.dk) <= 0 ? 'Good luck.' : 'No study time fits before it. Change your study hours on the You page.') + '</p>') +
    (also ? '<p class="fa">Also: ' + esc(also.title + ' ' + (also.kind === 'hw' ? 'due ' : '') + whenMid(also.dk)) + '</p>' : '') + '</div>';
}
function comingUp(items) {
  const l = S.testsOnly ? items.filter(x => x.kind === 'test') : items, today = T.todayKey(), ns = T.addDays(today, 7 - T.weekday(today)), later = T.addDays(ns, 14), groups = [];
  const spanS = (a, b) => mnum(a) === mnum(b) ? dnum(a) + '–' + dnum(b) + ' ' + MON_S[mnum(a) - 1] : dnum(a) + ' ' + MON_S[mnum(a) - 1] + ' – ' + dnum(b) + ' ' + MON_S[mnum(b) - 1];
  l.forEach(it => {
    let lab;
    if (it.dk < T.addDays(ns, 7)) lab = 'Next week · ' + spanS(ns, T.addDays(ns, 6));
    else if (it.dk < later) lab = spanS(T.addDays(ns, 7), T.addDays(ns, 13));
    else { const mo = mnum(it.dk), y = ynum(it.dk); lab = (mo === mnum(later) && y === ynum(later) ? 'Later in ' + MON_L[mo - 1] : MON_L[mo - 1]) + (y !== ynum(today) ? ' ' + y : ''); }
    let g = groups.find(x => x.lab === lab); if (!g) groups.push(g = { lab, items: [] });
    g.items.push(it);
  });
  let h = '<section class="coming"><div class="chead2"><h2>Coming up</h2><span class="uchoice" role="radiogroup" aria-label="Show"><button type="button" role="radio" aria-checked="' + !S.testsOnly + '" class="' + (S.testsOnly ? '' : 'on') + '" data-act="testsonly" data-v="0">Everything</button><button type="button" role="radio" aria-checked="' + S.testsOnly + '" class="' + (S.testsOnly ? 'on' : '') + '" data-act="testsonly" data-v="1">Tests only</button></span></div>';
  if (!l.length) h += '<p class="empty">' + (tts().cls ? 'Nothing yet. Tests from your class calendar show up here by themselves.' : 'Nothing yet. Add tests and homework with the round +.') + '</p>';
  groups.forEach(g => {
    const open = !!S.open[g.lab];
    h += '<div class="cgrp"><p class="cl">' + esc(g.lab) + '</p>' +
      (open ? g.items : g.items.slice(0, 3)).map(it => '<div class="crow irow" data-id="' + esc(it.id) + '"><span class="cd">' + esc(shortDate(it.dk)) + '</span><button type="button" class="cn" data-act="imenu" aria-label="' + esc(it.title) + ': options"><span class="cnm"><i class="dot' + (it.kind === 'test' ? ' acc' : '') + '"></i>' + esc(it.title) + '</span><span class="cs">' + (it.cal ? 'school calendar' : 'you added it') + (it.kind === 'test' && T.daysFrom(it.dk) <= 3 ? ' · study plan ready' : '') + '</span></button></div>').join('') +
      (g.items.length > 3 ? '<button type="button" class="cmore" data-act="grp" data-v="' + esc(g.lab) + '">' + (open ? 'Show fewer' : (g.items.length - 3) + ' more in ' + esc(g.lab.split(' · ')[0].replace('Later in ', ''))) + '</button>' : '') + '</div>';
  });
  return h + '</section>';
}

/* ---------- You ---------- */
function renderYou() {
  const s = tts(), c = commute(), groups = TT.groupSubjects ? TT.groupSubjects() : [];
  if (!classList) TT.classes().then(l => { classList = l; if (S.view === 'you') renderYou(); });
  const clsName = s.cls ? ((classList || []).find(x => x.id === s.cls) || { name: s.cls }).name : null;
  const mineHas = g => (s.mine || []).some(x => TT.norm(String(x).split('|')[0]) === g);
  const lateMin = s.lateMin != null ? +s.lateMin : (s.early ? Math.max(0, T.tm(s.early) - 465) : 0);
  const d0 = TT.data(), fa = d0 && d0._at && s.cls && d0.cls === s.cls ? Math.max(0, Math.round((Date.now() - d0._at) / 60e3)) : null;
  const picked = groups.filter(g => mineHas(g.s));
  let h = '<div class="you"><button type="button" class="backb" data-act="back" aria-label="Back">' + ICON.back + '</button>' +
    '<button type="button" class="who" data-act="rename"><span class="bigav">' + esc(name().charAt(0).toUpperCase()) + '</span><span><h1 class="yname">' + esc(name()) + '</h1><span class="ycls">' + esc(clsName ? 'Class ' + iso(clsName) + ' · Handasaim, Herzliya' : 'No class picked yet') + '</span></span></button>' +
    '<p class="ylab">Where your day comes from</p><p class="ytext">Your <b>school timetable</b> and <b>tests</b> come from the school site by themselves. <b>Buses and trains</b> come from the national timetable, with live delays. <b>Your routine</b> is what you set below. Everything else is what you add.</p>' +
    '<h2 class="ghead">School</h2><label class="srow2"><span class="sl"><span>Your class</span></span><select id="cls"><option value="">Pick</option>' + (classList || (s.cls ? [{ id: s.cls, name: s.cls }] : [])).map(x => '<option value="' + esc(x.id) + '"' + (x.id === s.cls ? ' selected' : '') + '>' + esc(x.name) + '</option>').join('') + '</select></label>';
  if (s.cls && groups.length) {
    h += '<button type="button" class="srow2" data-act="groupsopen"><span class="sl"><span>Your groups</span><span class="sn">' + esc(picked.length ? picked.map(g => iso(subj(g.s))).join(', ') : 'Some lessons split into groups. Tick yours, so your day starts and ends at the right time.') + '</span></span><span class="sval' + (!picked.length && !S.groupsOpen ? ' acc' : '') + '">' + (S.groupsOpen ? 'Done' : picked.length ? 'Change' : 'Pick') + '</span></button>';
    if (S.groupsOpen) h += '<div class="gopen">' + groups.map(g => '<button type="button" class="chk' + (mineHas(g.s) ? ' on' : '') + '" data-act="grpPick" data-v="' + esc(g.s) + '"><i></i><span>' + esc(subj(g.s) === g.s ? g.s : subj(g.s) + ' · ' + g.s) + '</span></button>').join('') + '</div>';
  }
  h += stepRow('I can arrive late, up to', 'If your class comes from another city. Buses within this count as on time.', lateMin, 'min', 'late');
  if (lateMin > 0) h += switchRow('Only on days that start at 07:45', '', !s.lateAll, 'lateAll');
  h += '<div class="srow2"><span class="sl"><span>Timetable</span></span><span class="sval">' + (fa == null ? (s.cls ? 'Not checked yet' : 'Pick your class') : fa < 1 ? 'Checked just now' : fa < 60 ? 'Checked ' + fa + ' min ago' : fa < 1440 ? 'Checked ' + Math.round(fa / 60) + ' h ago' : 'Checked ' + Math.round(fa / 1440) + ' days ago') + '</span></div>' +
    '<h2 class="ghead">Getting there</h2><button type="button" class="srow2" data-act="sheet" data-v="stops"><span class="sl"><span>Your bus stop</span><span class="sn">' + esc(c.home.stop ? iso(C.stopName(c.home.stop)) + ' · bus ' + c.home.lines.join(', ') : 'Not set yet') + '</span></span><span class="sval' + (c.home.stop ? '' : ' acc') + '">' + (c.home.stop ? 'Change' : 'Pick') + '</span></button>' +
    (c.home.stop ? '<div class="srow2"><span class="sl"><span>Lines</span></span><span class="lines2">' + ['71', '72', '73', '74'].map(l => '<button type="button" class="ln2' + (c.home.lines.indexOf(l) >= 0 ? ' on' : '') + '" data-act="line" data-v="' + l + '" aria-pressed="' + (c.home.lines.indexOf(l) >= 0) + '">' + l + '</button>').join('') + '</span></div>' : '') +
    stepRow('Walk to the stop', '', c.legs.walk1, 'min', 'walk') + stepRow('Time on the platform before the train', '', c.legs.buffer, 'min', 'buf') +
    '<h2 class="ghead">Your routine</h2>' + routineAll().map(r => '<div class="srow2 rrow"><button type="button" class="sl" data-act="rtedit" data-v="' + esc(r.id) + '"><span class="' + (r.on ? '' : 'dimt') + '">' + esc(r.name) + '</span><span class="sn">' + esc((r.on ? '' : 'Paused · ') + daysText(r.days) + ' · ' + hhmm(r.start) + '–' + hhmm(r.end)) + '</span></button><button type="button" class="swb' + (r.on ? ' on' : '') + '" role="switch" aria-checked="' + r.on + '" aria-label="' + esc(r.name) + '" data-act="rttoggle" data-v="' + esc(r.id) + '"><i></i></button></div>').join('') +
    '<button type="button" class="addrow" data-act="rtedit" data-v="">' + ICON.plus + 'Add something that repeats</button>' +
    '<h2 class="ghead">Studying</h2>' + stepRow('Study time for each test', 'Split over the three days before it', studyHours(), 'h', 'studyh') +
    switchRow('Study before hobbies', studyFirst() ? 'Your routine comes after studying' : 'Studying comes after your routine', studyFirst(), 'studyfirst') +
    '<h2 class="ghead">Look</h2><button type="button" class="srow2" data-act="light"><span class="sl"><span>Dark or light</span></span><span class="sval">' + (T.readJSON('tick:light') ? 'Light' : 'Dark') + '</span></button>' +
    '<h2 class="ghead">Account</h2><p class="dim yacct">' + esc(T.DEMO ? 'Demo (nothing is saved)' : S.email || '') + '</p><button type="button" class="link" data-act="signout">Sign out</button>' +
    '<p class="fine">Tick ' + T.VERSION + '. Timetables come from the Ministry of Transport and your school’s website.</p></div>';
  keepTyping(() => { $('#main').innerHTML = h; });
}

/* ---------- Gym & food ---------- */
function renderBody() {
  const isGym = S.body === 'gym';
  let h = '<div class="body">' + pageHead(isGym ? 'Gym' : 'Food') + '<div class="btabs" role="tablist" aria-label="Gym or food"><button type="button" role="tab" aria-selected="' + isGym + '" class="' + (isGym ? 'on' : '') + '" data-act="bodytab" data-v="gym">Gym</button><button type="button" role="tab" aria-selected="' + !isGym + '" class="' + (isGym ? '' : 'on') + '" data-act="bodytab" data-v="food">Food</button></div>';
  h += isGym ? gymHTML() : foodHTML();
  keepTyping(() => { $('#main').innerHTML = h + '</div>'; });
  renderRest();
}
function gymHTML() {
  const w = currentWorkout();
  if (!w) return '<h2 class="big b34">No workout yet.</h2><p class="small">Type your workout once, one exercise a line, like “Bench press 3x8 60kg”. Then each set is one tap.</p><button type="button" class="done" data-act="sheet" data-v="workout">Make a workout →</button>';
  const sk = sessionKey(w), total = w.ex.reduce((a, e) => a + e.sets, 0);
  let done = 0; w.ex.forEach(ex => { for (let i = 0; i < ex.sets; i++) if (cell(ex, i, sk)) done++; });
  let h = (gymPaused() ? '<p class="bnote">You’re on a break from the gym. Your plan and records are saved, and anything you log still counts.</p>' : '') +
    '<div class="whead"><button type="button" class="wname" data-act="sheet" data-v="wpick">' + esc(w.name) + ICON.chev + '</button><span>' + done + ' of ' + total + ' sets</span></div><div class="wbar"><i style="width:' + Math.round(done / Math.max(1, total) * 100) + '%"></i></div>';
  w.ex.forEach(ex => {
    const p = gplan(ex, sk), target = { w: p.w, r: p.r };
    h += '<div class="exr"><div class="exh"><b>' + esc(ex.name) + '</b><span>' + esc(lastText(ex, sk)) + '</span></div><div class="sets">';
    for (let i = 0; i < ex.sets; i++) {
      const c = cell(ex, i, sk), v = c && parseSet(c), lab = v ? setLabel(ex, v) : setLabel(ex, target);
      h += '<button type="button" class="setb' + (c ? ' on' : '') + '" data-act="set" data-w="' + esc(w.id) + '" data-x="' + esc(ex.id) + '" data-i="' + i + '" aria-label="' + esc(ex.name + ' set ' + (i + 1) + (c ? ', logged ' + lab : ', tap to log ' + lab)) + '">' + (c ? '✓ ' : '') + esc(lab) + '</button>';
    }
    h += '</div><p class="tip">' + esc(p.tip) + ' · <button type="button" class="tiny" data-act="sheet" data-v="setedit" data-k="' + esc(w.id + '|' + ex.id) + '">change a set</button></p></div>';
  });
  if (sk !== T.todayKey()) h += '<p class="fine">Adding to your ' + DAY_L[T.weekday(sk)] + ' session.</p>';
  const rec = records();
  if (rec.length) h += '<p class="ylab">Your records</p><div class="recs">' + rec.map(r => '<span>' + esc(r.name) + ' <b>' + esc(r.best) + '</b> <span class="dimt">· ' + esc(r.from) + '</span></span>').join('') + '</div>';
  return h;
}
function renderRest() {
  let el = $('#rest');
  const on = S.view === 'body' && S.body === 'gym' && S.restEnd > Date.now();
  if (!on) { if (el) el.remove(); return; }
  if (!el) { el = document.createElement('div'); el.id = 'rest'; el.className = 'rest'; el.setAttribute('role', 'timer'); document.body.appendChild(el); }
  const left = Math.max(0, Math.ceil((S.restEnd - Date.now()) / 1000));
  el.innerHTML = '<b>Rest</b><span>' + Math.floor(left / 60) + ':' + T.pad(left % 60) + '</span><button type="button" data-act="skiprest">Skip</button>';
  if (!left) { S.restEnd = 0; buzz(); el.remove(); }
}
function foodHTML() {
  const l = foodEntries(T.todayKey()), kcal = Math.round(l.reduce((a, e) => a + (e.kcal || 0), 0)), prot = Math.round(l.reduce((a, e) => a + (e.prot || 0), 0)), t = foodTargets(), favs = foodFavs();
  const bar = (label, v, of, unit, color) => '<div class="fbar2"><div><span>' + label + '</span><span class="mono">' + (of ? v.toLocaleString('en-US') + ' of ' + of.toLocaleString('en-US') + unit : v.toLocaleString('en-US') + unit) + '</span></div><i class="trk"><i style="width:' + (of ? Math.min(100, Math.round(v / of * 100)) : 0) + '%;background:' + color + '"></i></i></div>';
  return '<label class="ylab" for="foodq">What did you eat?</label><form class="fin" data-form="food" autocomplete="off"><input id="foodq" placeholder="2 eggs and toast" enterkeyhint="done"><button type="submit" class="addbtn">Add</button></form>' +
    (S.foodNote ? '<p class="fine">' + esc(S.foodNote) + '</p>' : '') +
    '<button type="button" class="fbars" data-act="sheet" data-v="targets" aria-label="Set your goals">' + bar('Calories', kcal, t.kcal, '', 'var(--ink)') + bar('Protein', prot, t.prot, ' g', 'var(--acc)') + '</button>' +
    (!t.kcal && !t.prot ? '<button type="button" class="link" data-act="sheet" data-v="targets">Set your goals</button>' : '') +
    '<p class="ylab">Today</p>' + (l.length ? l.map(e => { const m = T.nowMin() - Math.round((Date.now() - e.at) / 60e3); return '<div class="meal"><span class="mono">' + hhmm(m) + '</span><button type="button" class="mn" data-act="foodmenu" data-v="' + esc(e.id) + '">' + esc(e.name) + '</button><span class="mono dim">' + (e.kcal != null ? Math.round(e.kcal) : '–') + '</span></div>'; }).join('') : '<p class="dim">Nothing yet.</p>') +
    (favs.length ? '<p class="ylab">Again?</p><div class="favs">' + favs.map(f => '<button type="button" data-act="again" data-v="' + esc(f.id) + '">+ ' + esc(f.name) + '</button>').join('') + '</div>' : '');
}

/* ---------- Friends ---------- */
function renderFriends() {
  if (T.DEMO && !FR.loaded) demoFriends(); else if (!T.DEMO) loadFriends(false);
  const names = FR.people.map(fname), sub = names.length === 0 ? '' : names.length === 1 ? names[0] : names.length <= 3 ? names.slice(0, -1).join(', ') + ' and ' + names[names.length - 1] : names.slice(0, 2).join(', ') + ' and ' + (names.length - 2) + ' more';
  let h = '<div class="friends">' + pageHead('Friends', sub);
  if (!FR.loaded) h += '<p class="dim pad">Loading</p>';
  else if (!FR.me || !FR.me.username) h += '<h2 class="big b34">Pick a username.</h2><p class="small">Friends add you by it. Letters, numbers, _ or . (3 to 20).</p><form class="uin" data-form="user" autocomplete="off"><span>@</span><input id="userq" value="' + esc(S.userQ || '') + '" placeholder="tom.k" autocapitalize="none" spellcheck="false"></form><p class="msg" role="alert">' + esc(S.userMsg || '') + '</p><button type="button" class="done" data-act="saveuser">Save →</button>';
  else {
    h += FR.incoming.map(p => '<div class="req"><span class="fav" style="background:' + fcol(p) + '">' + esc(fname(p).charAt(0).toUpperCase()) + '</span><span class="rq"><b>' + esc(fname(p)) + ' wants to be friends</b><span class="dim">@' + esc(p.username) + '</span></span><button type="button" class="ul" data-act="frYes" data-v="' + p.fid + '">Yes</button><button type="button" class="dim nob" data-act="frNo" data-v="' + p.fid + '">No</button></div>').join('') +
      FR.outgoing.map(p => '<p class="fine">Waiting for @' + esc(p.username) + ' to say yes · <button type="button" class="tiny" data-act="frNo" data-v="' + p.fid + '">cancel</button></p>').join('');
    const r = ride();
    if (FR.alert) {
      const a = FR.alert, others = FR.people.filter(x => x !== a.p && trainOf(legOf(x, r.dk, r.dir)) === a.t).map(fname), canJoin = r.mine && r.mine.ways.some(w => w.train.dep === a.t);
      h += '<div class="falert" role="status"><span class="fav" style="background:' + fcol(a.p) + '">' + esc(fname(a.p).charAt(0).toUpperCase()) + '</span><span class="rq"><b>' + esc(fname(a.p)) + ' switched to the ' + hhmm(a.t) + '</b><span class="dim">' + esc(others.length ? others.join(' and ') + (others.length === 1 ? ' is' : ' are') + ' on it too' : 'Their plan for ' + (r.dir === 'to' ? (r.dk === T.todayKey() ? 'this morning' : whenMid(r.dk)) : 'the way home')) + '</span></span>' + (canJoin ? '<button type="button" class="ul" data-act="join" data-v="' + a.t + '">Join</button>' : '') + '<button type="button" class="xb" data-act="alertx" aria-label="Stay on my train">' + ICON.x + '</button></div>';
    }
    const my = r.mine ? r.mine.pick.train.dep : null, conf = my != null && rideOk(r.dk, r.dir === 'home') === my, groups = {};
    FR.people.forEach(p => { const t = trainOf(legOf(p, r.dk, r.dir)); if (t != null) (groups[t] = groups[t] || []).push(p); });
    if (my != null && !groups[my]) groups[my] = [];
    const times = Object.keys(groups).map(Number).sort((a, b) => a - b), tp = r.title.split(' · ');
    h += '<div class="rsec"><p class="rhead"><b>' + esc(tp[0]) + '</b>' + (tp[1] ? '<span> · ' + esc(tp[1]) + '</span>' : '') + '</p>';
    if (!FR.people.length) h += '<p class="small">Add a friend from your school to see who’s on your train.</p>';
    else if (!times.length) h += '<p class="small">No one has shared a plan for this ride yet.</p>';
    const chip = (nm, ini, col, ok) => '<span class="chip"><span class="fav s" style="background:' + col + '">' + esc(ini) + (ok ? '<i class="okb">' + ICON.tick + '</i>' : '') + '</span>' + esc(nm) + '</span>';
    times.forEach(t => {
      const mine = t === my, gone = r.dk === T.todayKey() && t < T.nowMin(), can = r.mine && !gone && (mine || r.mine.ways.some(w => w.train.dep === t));
      h += '<div class="rgrp"><span class="rt"><b class="mono' + (mine ? ' acc' : '') + '">' + hhmm(t) + '</b><span>train</span></span><span class="rp"><span class="chips">' + (mine ? chip('You', name().charAt(0).toUpperCase(), 'var(--ink)', conf) : '') + (groups[t] || []).map(p => chip(fname(p), fname(p).charAt(0).toUpperCase(), fcol(p), okOf(p, r.dk, r.dir))).join('') + '</span>' +
        (can ? '<button type="button" class="ul' + (mine && conf ? ' off' : '') + '" data-act="' + (mine ? 'confirm' : 'join') + '" data-v="' + t + '">' + (mine ? (conf ? 'Confirmed · tap to undo' : 'Confirm this train') : 'Switch to this train') + '</button>' : '') + '</span></div>';
    });
    if (FR.people.length) h += '<p class="fine">Orange tick: they confirmed. No tick: it’s only what the app planned for them. Changes show up within a few seconds when you’re both online.</p>';
    if (!shareTrip()) h += '<div class="shareq"><span class="dim">Your friends can’t see your trains yet.</span><button type="button" class="ul" data-act="share" data-v="1">Share them</button></div>';
    h += '</div><div class="rsec nowsec"><p class="rhead"><b>Right now</b></p>';
    FR.people.forEach(p => {
      const live = liveOf(p), leg = legOf(p, r.dk, r.dir), plan = leg ? 'Plan: ' + planText(leg, r.dir) + '.' : 'No trip shared.';
      const status = live ? (live.place ? live.place + '.' : 'Sharing where they are, away from the stations and school.') + (leg ? ' Plan: ' + planText(leg, r.dir) + '.' : '') : plan + (leg ? ' Not sharing where they are.' : '');
      const slot = live && live.stage != null ? (r.dir === 'to' ? [0, 1, 2, 3, 4, 5, 6, 8][live.stage] : ({ 7: 0, 5: 3, 3: 5, 0: 8 })[live.stage] || 0) : null;
      const labels = r.dir === 'to' ? ['Home', 'Bus', 'Train', 'Bus', 'School'] : ['School', 'Bus', 'Train', 'Bus', 'Home'];
      h += '<div class="fnow"><span class="fav l" style="background:' + fcol(p) + '">' + esc(fname(p).charAt(0).toUpperCase()) + '</span><div class="fb"><div class="fh"><b>' + esc(fname(p)) + '</b>' + (live ? '<span class="live"><i></i>Live · ' + (live.age ? live.age + ' min ago' : 'just now') + '</span>' : '<span class="plan">Plan</span>') + '</div><p>' + esc(status) + '</p>' +
        (leg || live ? '<div class="track9" aria-hidden="true">' + [0, 1, 2, 3, 4, 5, 6, 7, 8].map(k => { const lit = slot != null && k <= slot, at = slot === k, node = k % 2 === 0; return '<span class="' + (lit ? 'lit' : '') + '">' + (at || node ? '<i class="' + (at ? 'at' : '') + '"></i>' : '') + '</span>'; }).join('') + '</div><div class="tlabs" aria-hidden="true">' + labels.map(x => '<span>' + x + '</span>').join('') + '</div>' : '') + '</div></div>';
    });
    h += '<button type="button" class="addrow" data-act="sheet" data-v="addfriend">' + ICON.plus + 'Add a friend</button>' + (shareTrip() ? switchRow('Share my trains with friends', 'Your planned buses and trains, times only. Never where you are.', true, 'share', '0') : '') + '</div>';
  }
  if (FR.failed) h += '<p class="fine">Couldn’t reach friends just now. It tries again by itself.</p>';
  keepTyping(() => { $('#main').innerHTML = h + '</div>'; });
}

/* ---------- the round + : add anything ---------- */
const niceDay = k => { const n = T.daysFrom(k); return n === 0 ? 'today' : n === 1 ? 'tomorrow' : DAY_L[T.weekday(k)] + ' ' + dnum(k) + ' ' + MON_S[mnum(k) - 1] + (ynum(k) !== ynum(T.todayKey()) ? ' ' + ynum(k) : ''); };
const awayText = k => { const n = T.daysFrom(k); if (n <= 1) return ''; if (n < 7) return ' (in ' + n + ' days)'; if (n < 28) { const w = Math.round(n / 7); return ' (in ' + w + ' week' + (w > 1 ? 's' : '') + ')'; } if (n < 330) { const m = Math.max(1, Math.round(n / 30.4)); return ' (in about ' + m + ' month' + (m > 1 ? 's' : '') + ')'; } const y = Math.max(1, Math.round(n / 365)); return ' (in about ' + y + ' year' + (y > 1 ? 's' : '') + ')'; };
const ADD_TRIES = ['bio homework friday', 'english essay in 2 weeks', 'matriculation exam 19 oct 2027', 'ate chicken and rice'];
function addParse() { const p = parse(S.addText, T.todayKey()); if (p && p.kind !== 'food' && S.addPick) p.dk = S.addPick; return p; }
function addWhat(p) { const at = p.at != null ? ' at ' + hhmm(p.at) : ''; return p.kind === 'food' ? 'Food: ' + p.title : p.title + ' · ' + (p.kind === 'homework' ? 'due ' : '') + niceDay(p.dk) + at + awayText(p.dk); }
function addWhere(p) { const n = T.daysFrom(p.dk), place = n <= 6 ? 'on your Week' : 'in Coming up on your Week'; return p.kind === 'test' ? 'Goes ' + place + '. The app plans study time before it.' : p.kind === 'homework' ? 'Shows under “Tests and homework” on Today and ' + place + '.' : p.kind === 'food' ? 'Logged under Gym & food, with calories and protein.' : n === 0 ? 'Shows in your list on Today.' : 'Goes ' + place + (p.at != null ? ', at ' + hhmm(p.at) : '') + '.'; }
function addSheet() {
  return '<div class="addh"><h2 class="stitle">Add anything</h2><button type="button" class="xb" data-act="close" aria-label="Close">' + ICON.x + '</button></div><p class="fine0">' + (tts().cls ? 'Tests from your class calendar show up by themselves.' : 'Homework, a test, a to-do or what you ate.') + '</p>' +
    '<form data-form="addany" autocomplete="off"><label class="sr" for="addq">Type what you want to add</label><input id="addq" class="bigin" placeholder="math test thursday" value="' + esc(S.addText) + '" enterkeyhint="done"></form><div id="addlive">' + addLive() + '</div>';
}
function addLive() {
  const p = addParse(), k = p ? p.dk : (S.addPick || T.todayKey()), n = T.daysFrom(k);
  let h = '';
  if (!p || p.kind !== 'food') {
    h += '<div class="whens2" role="radiogroup" aria-label="Which day"><button type="button" role="radio" aria-checked="' + (n === 0 && !S.calOpen) + '" class="' + (n === 0 && !S.calOpen ? 'on' : '') + '" data-act="addday" data-v="0">Today</button><button type="button" role="radio" aria-checked="' + (n === 1 && !S.calOpen) + '" class="' + (n === 1 && !S.calOpen ? 'on' : '') + '" data-act="addday" data-v="1">Tomorrow</button><button type="button" role="radio" aria-checked="' + (n > 1 || S.calOpen) + '" class="' + (n > 1 || S.calOpen ? 'on' : '') + '" data-act="addcal">' + esc(n > 1 ? niceDay(k) : 'Pick a date') + '</button></div>';
    if (S.calOpen) {
      const t = T.todayKey(), first = new Date(ynum(t), mnum(t) - 1 + S.calMo, 1, 12), fk = T.dk(first), lead = first.getDay(), mo = first.getMonth() + 1;
      h += '<div class="cal"><div class="calh"><button type="button" data-act="calmo" data-v="-1" aria-label="Previous month"' + (S.calMo ? '' : ' disabled') + '>' + ICON.back + '</button><b>' + MON_L[mo - 1] + ' ' + first.getFullYear() + '</b><button type="button" class="nx" data-act="calmo" data-v="1" aria-label="Next month">' + ICON.back + '</button></div><div class="calw">' + ['S', 'M', 'T', 'W', 'T', 'F', 'S'].map(x => '<span>' + x + '</span>').join('') + '</div><div class="calg">' +
        Array.from({ length: 42 }, (_, i) => { const d = T.addDays(fk, i - lead), mine = mnum(d) === mo, past = d < t; return '<button type="button" class="' + (d === k ? 'on' : past ? 'past' : '') + '" data-act="calpick" data-v="' + d + '"' + (!mine || past ? ' disabled' : '') + ' style="visibility:' + (mine ? 'visible' : 'hidden') + '" aria-label="' + esc(niceDay(d)) + '">' + dnum(d) + '</button>'; }).join('') + '</div></div>';
    }
  }
  h += '<div class="apv">' + (p ? '<i class="dot acc"></i><div><b>' + esc(addWhat(p)) + '</b><span>' + esc(addWhere(p)) + '</span></div>' : '<span class="dim">Homework, a test, gym, a to-do or what you ate. Say it the way you’d text a friend.</span>') + '</div>' +
    '<button type="button" class="done addgo' + (p ? '' : ' off') + '" data-act="addgo"' + (p ? '' : ' disabled') + '>Add →</button>' + (S.addNote ? '<p class="fine">' + esc(S.addNote) + '</p>' : '');
  if (S.added.length) h += '<div class="added" role="status"><p class="fine0">Added</p>' + S.added.map(a => '<p><span class="acc">✓</span> <b>' + esc(a.what) + '</b><span class="dim"> · ' + esc(a.place) + '</span></p>').join('') + '<button type="button" class="link" data-act="seeweek">See it on your Week</button></div>';
  if (!S.calOpen) h += '<p class="fine0 try">Try</p>' + ADD_TRIES.map(x => '<button type="button" class="tryrow" data-act="try" data-v="' + esc(x) + '"><span>' + esc(x) + '</span>' + ICON.out + '</button>').join('');
  return h;
}
function addGo() {
  const p = addParse(); if (!p) return;
  const n = T.daysFrom(p.dk), what = addWhat(p).replace(/ · /g, ', ').replace(awayText(p.dk), ''), place = p.kind === 'food' ? 'today’s food' : n === 0 ? 'Today' : n <= 6 ? 'Week' : 'Coming up';
  S.added = [{ what, place }].concat(S.added).slice(0, 3);
  S.addText = ''; S.addPick = null; S.calOpen = false; S.addNote = '';
  drawTick(); buzz();
  if (p.kind === 'food') logFood(p.title).then(note => { S.addNote = note; if (S.sheet === 'add') { const l = $('#addlive'); if (l) l.innerHTML = addLive(); } });
  else addParsed(p);
  const i = $('#addq'); if (i) { i.value = ''; i.focus(); }
  const l = $('#addlive'); if (l) l.innerHTML = addLive();
}

/* ---------- small sheets ---------- */
function routineSheet() {
  const r = S.rt; if (!r) return '';
  return '<h2 class="stitle">' + esc(r.isNew ? 'Something that repeats' : r.name || 'Routine') + '</h2><p class="sub">Practice, a club, the gym. It shows in your day, and studying is planned around it.</p>' +
    '<input class="field" id="rtname" value="' + esc(r.name) + '" placeholder="Volleyball practice">' +
    '<p class="fine0 pad">Days</p><div class="dpick">' + [0, 1, 2, 3, 4, 5, 6].map(d => '<button type="button" class="' + (r.days.indexOf(d) >= 0 ? 'on' : '') + '" data-act="rtday" data-v="' + d + '" aria-pressed="' + (r.days.indexOf(d) >= 0) + '" aria-label="' + DAY_L[d] + '">' + DAY_S[d].slice(0, 2) + '</button>').join('') + '</div>' +
    stepRow('From', '', hhmm(r.start), '', 'rtfrom') + stepRow('Until', '', hhmm(r.end), '', 'rtto') +
    '<div class="acts"><button type="button" class="done' + (r.name.trim() && r.days.length ? '' : ' off') + '" data-act="rtsave">Save →</button>' + (r.isNew ? '' : '<button type="button" class="link" data-act="rtdel">Remove</button>') + '</div>';
}
function wpickSheet() {
  const w = currentWorkout();
  return '<h2 class="stitle small">Workouts</h2>' + workouts().map(o => '<button type="button" class="mrow" data-act="wpick" data-v="' + esc(o.id) + '">' + esc(o.name) + (w && o.id === w.id ? ' <span class="acc">✓</span>' : '') + '</button>').join('') +
    (w ? '<button type="button" class="mrow" data-act="sheet" data-v="workout" data-k="' + esc(w.id) + '">Change this workout</button>' : '') + '<button type="button" class="mrow" data-act="sheet" data-v="workout">New workout</button>';
}
function workoutSheet(id) {
  const w = id ? workouts().find(x => x.id === id) : null;
  return '<h2 class="stitle">' + (w ? 'Change workout' : 'New workout') + '</h2><input class="field" id="wname" value="' + esc(w ? w.name : '') + '" placeholder="Upper body A"><p class="fine">One exercise a line: name, sets × reps, weight. Leave the weight out for body weight.</p>' +
    '<textarea class="field area" id="wlines" rows="6" placeholder="Bench press 3x6-8 80kg&#10;Barbell row 3x8-10 60kg&#10;Pull-ups 3x6-10" spellcheck="false">' + esc(w ? workoutLines(w.id).join('\n') : '') + '</textarea>' +
    '<div class="acts"><button type="button" class="done" data-act="wsave" data-v="' + esc(id || '') + '">Save →</button>' + (w ? '<button type="button" class="link" data-act="wdel" data-v="' + esc(w.id) + '">Remove this workout</button>' : '') + '</div>';
}
function seLoad(i) {
  const a = S.se, sk = sessionKey(a.wo), c = cell(a.ex, i, sk), v = c && parseSet(c), pl = gplan(a.ex, sk);
  a.i = i; a.w = v && v.w != null ? v.w : (pl.w != null ? pl.w : (a.ex.target || 20)); a.r = v ? v.r : pl.r;
}
function setEditSheet() {
  const a = S.se; if (!a) return '';
  return '<h2 class="stitle small">' + esc(a.ex.name) + '</h2><p class="fine0">Set</p><div class="dpick">' + Array.from({ length: a.ex.sets }, (_, i) => '<button type="button" class="' + (i === a.i ? 'on' : '') + '" data-act="sei" data-v="' + i + '">' + (i + 1) + '</button>').join('') + '</div>' +
    (a.ex.bw ? '' : stepRow('Weight', '', num(a.w) + ' ' + a.ex.unit, '', 'sew')) + stepRow('Reps', '', a.r, '', 'ser') +
    '<div class="acts"><button type="button" class="done" data-act="sesave">Save →</button>' + (cell(a.ex, a.i, sessionKey(a.wo)) ? '<button type="button" class="link" data-act="seclear">Clear this set</button>' : '') + '</div>';
}
function targetsSheet() {
  const t = S.tg || (S.tg = Object.assign({ kcal: 2400, prot: 120 }, Object.fromEntries(Object.entries(foodTargets()).filter(e => e[1]))));
  return '<h2 class="stitle">Your goals</h2><p class="sub">A day’s calories and protein. The bars fill up as you log food.</p>' + stepRow('Calories', '', t.kcal, '', 'tgk') + stepRow('Protein', '', t.prot, 'g', 'tgp') + '<div class="acts"><button type="button" class="done" data-act="tgsave">Save →</button></div>';
}
function addFriendSheet() {
  return '<h2 class="stitle">Add a friend</h2><p class="sub">Ask for their username. Yours is @' + esc((FR.me && FR.me.username) || '') + '.</p><form class="uin" data-form="friend" autocomplete="off"><span>@</span><input id="friendq" value="' + esc(S.frQ || '') + '" placeholder="their.username" autocapitalize="none" spellcheck="false" enterkeyhint="send"></form><p class="msg" role="alert">' + esc(S.frMsg || '') + '</p>' +
    '<div class="acts"><button type="button" class="done" data-act="frAsk">Ask →</button></div><p class="fine">They see your request in Friends. Once they say yes, you see each other’s planned trains (if you both share them).</p>';
}
function foodMenuSheet() {
  const e = foodEntries(T.todayKey()).find(x => x.id === S.arg); if (!e) return '';
  return '<h2 class="stitle small">' + esc(e.name) + '</h2><button type="button" class="mrow" data-act="again" data-v="' + esc(e.id) + '">Add it again</button><button type="button" class="mrow warn" data-act="fooddel" data-v="' + esc(e.id) + '">Delete</button>';
}
async function friendAction(kind, v) {
  const uid = T.uid();
  if (T.DEMO) {
    if (kind === 'user') FR.me = { username: String(v || 'tom').toLowerCase(), display_name: name() };
    else if (kind === 'ask') S.frMsg = 'This is the demo, so nothing is sent.';
    else { const i = FR.incoming.findIndex(p => p.fid === +v); if (i >= 0) { const p = FR.incoming.splice(i, 1)[0]; if (kind === 'yes') FR.people.push(p); } }
    if (S.sheet === 'addfriend') renderSheet();
    return renderFriends();
  }
  try {
    if (kind === 'user') {
      const u = String(v || '').trim().toLowerCase().replace(/^@/, '');
      if (!/^[a-z0-9_.]{3,20}$/.test(u)) throw new Error('3 to 20 letters, numbers, _ or . (no spaces).');
      const hits = await q(sb => sb.from('profiles').select('id').ilike('username', u.replace(/[%_]/g, m => '\\' + m)));
      if ((hits || []).some(x => x.id !== uid)) throw new Error('@' + u + ' is taken. Try another.');
      await q(sb => sb.from('profiles').upsert({ id: uid, username: u, display_name: name() === 'You' ? '' : name() }));
      S.userMsg = '';
      S.userQ = '';
    } else if (kind === 'ask') {
      const u = String(v || '').trim().toLowerCase().replace(/^@/, ''); if (!u) return;
      if (FR.me && u === FR.me.username) throw new Error('That’s you.');
      const hits = await q(sb => sb.from('profiles').select('id,username,display_name').ilike('username', u.replace(/[%_]/g, m => '\\' + m)));
      const p = hits && hits[0]; if (!p) throw new Error('No one is called @' + u + '. Check the spelling with your friend.');
      const inc = FR.incoming.find(x => x.id === p.id);
      if (FR.people.some(x => x.id === p.id)) S.frMsg = 'You’re already friends.';
      else if (inc) { await q(sb => sb.from('friendships').update({ status: 'accepted' }).eq('id', inc.fid)); S.frMsg = 'You’re friends now.'; }
      else if (FR.outgoing.some(x => x.id === p.id)) S.frMsg = 'Already asked. It shows up once they say yes.';
      else { await q(sb => sb.from('friendships').insert({ requester: uid, addressee: p.id, status: 'pending' })); S.frMsg = 'Asked @' + u + '. They’ll see it in Friends.'; }
    } else if (kind === 'yes') await q(sb => sb.from('friendships').update({ status: 'accepted' }).eq('id', +v));
    else if (kind === 'no') await q(sb => sb.from('friendships').delete().eq('id', +v));
  } catch (e) {
    const msg = e.message || String(e);
    if (kind === 'user') S.userMsg = msg; else S.frMsg = msg;
  }
  await loadFriends(true);
  if (S.sheet === 'addfriend') renderSheet();
  renderFriends();
}

/* ================= rendering ================= */
let H = null; // the hero shown now (its button / change actions)
function render() {
  const app = $('#app');
  if (!app) return;
  document.documentElement.dataset.look = T.readJSON('tick:light') ? 'light' : 'dark';
  if (S.view === 'login') { app.innerHTML = loginHTML(); return; }
  if (S.view === 'setup') { renderSetup(); return; }
  if (!app.querySelector('.shell')) app.innerHTML = '<div class="shell"><main id="main"></main></div><div id="undo" class="undo" role="status"></div><nav class="tabs" aria-label="Main">' +
    [['today', 'Today'], ['week', 'Week'], ['body', 'Gym & food'], ['friends', 'Friends']].map(t => '<button type="button" data-act="tab" data-v="' + t[0] + '">' + t[1] + '<i></i></button>').join('') +
    '<button type="button" class="plusb" data-act="add" aria-label="Add anything"><span>' + ICON.plus + '</span></button></nav><div id="sheet-root"></div>';
  document.querySelectorAll('.tabs button[data-v]').forEach(b => b.setAttribute('aria-current', b.dataset.v === S.view ? 'page' : 'false'));
  document.body.dataset.view = S.view;
  if (S.view !== 'body' && $('#rest')) $('#rest').remove();
  if (S.view === 'week') renderWeek(); else if (S.view === 'body') renderBody(); else if (S.view === 'friends') renderFriends(); else if (S.view === 'you') renderYou(); else renderToday();
  renderSheet();
  renderUndo();
}

function renderToday() {
  const main = $('#main');
  if (!main.querySelector('#hero')) {
    main.innerHTML = '<div class="today"><header class="top"><span id="date"></span><button type="button" class="avatar" data-act="you" aria-label="You and settings"></button></header>' +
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
  const next = schoolItems(null, 10).filter(x => !x.done), isSoon = x => T.daysFrom(x.dk) <= 1, items = next.filter(isSoon).concat(lateHw(), next.filter(x => !isSoon(x))), r = rest(p, b), first = items[0], late = first && first.dk < T.todayKey();
  let study = '';
  if (first && first.kind === 'test') { const sb = p.blocks.find(x => x.kind === 'study' && x.id === 'study-' + first.id); if (sb && T.daysFrom(first.dk) >= 1 && sb.end > T.nowMin() && !isDone(p.dk, sb)) study = ' · ' + span(sb.end - sb.start) + ' of study ' + (sb.start >= 1080 ? 'tonight' : 'today'); }
  $('#foot').innerHTML = (first ? '<button type="button" class="fi" data-act="goitem" data-v="' + first.dk + '"><span class="lab">Tests and homework</span><span class="line"><i class="dot' + (first.kind === 'test' ? ' acc' : '') + '"></i><span>' + esc(first.title + (first.kind === 'test' ? ' ' : late ? ' · was due ' : ' · ') + whenMid(first.dk) + study + (items.length > 1 ? ' · ' + (items.length - 1) + ' more' : '')) + '</span></span></button>' : '') +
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

/* ---------- sheets ---------- */
function openSheet(kind, arg) {
  if (kind === 'settings') return openYou();
  if (kind === 'add') { S.addText = ''; S.addPick = null; S.calOpen = false; S.added = []; S.addNote = ''; }
  if (kind === 'targets') S.tg = null;
  if (kind === 'addfriend') S.frMsg = '';
  S.sheet = kind; S.arg = arg || null; renderSheet();
  if (kind === 'add') setTimeout(() => { const i = $('#addq'); if (i) i.focus(); }, 60);
}
function openYou() { if (S.view !== 'you') S.back = S.view; S.view = 'you'; S.sheet = null; render(); window.scrollTo(0, 0); }
function nameSheet() { return '<h2 class="stitle">Your name</h2><p class="sub">Friends see it next to your trains.</p><input class="field" id="nm" value="' + esc(name() === 'You' ? '' : name()) + '" placeholder="Your first name" autocomplete="given-name"><div class="acts"><button type="button" class="done" data-act="nmsave">Save →</button></div>'; }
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
  else if (S.sheet === 'add') body = addSheet();
  else if (S.sheet === 'rt') body = routineSheet();
  else if (S.sheet === 'wpick') body = wpickSheet();
  else if (S.sheet === 'workout') body = workoutSheet(S.arg);
  else if (S.sheet === 'setedit') body = setEditSheet();
  else if (S.sheet === 'targets') body = targetsSheet();
  else if (S.sheet === 'addfriend') body = addFriendSheet();
  else if (S.sheet === 'foodmenu') body = foodMenuSheet();
  else if (S.sheet === 'name') body = nameSheet();
  else if (S.sheet === 'stops') body = stopsSheet();
  else if (S.sheet === 'tmenu' || S.sheet === 'imenu') body = menuSheet();
  if (!fresh && S.sheet === 'todos') { // keep the add box while typing
    const keep = root.querySelector('.sheet .add'), list = root.querySelector('.sheet .lists');
    if (keep && list) { const tmp = document.createElement('div'); tmp.innerHTML = body; list.replaceWith(tmp.querySelector('.lists')); return; }
  }
  if (!fresh && S.sheet === 'add') { const l = root.querySelector('#addlive'); if (l) { l.innerHTML = addLive(); return; } }
  if (!fresh && S.sheet === 'stops') { const l = root.querySelector('.stoplist'); if (l) { const tmp = document.createElement('div'); tmp.innerHTML = body; l.replaceWith(tmp.querySelector('.stoplist')); return; } }
  keepTyping(() => { root.innerHTML = '<div class="scrim" data-act="close"></div><div class="sheet' + (fresh ? ' in' : '') + '" data-kind="' + S.sheet + '" role="dialog" aria-modal="true"><button type="button" class="grab" data-act="close" aria-label="Close"></button>' + body + '</div>'; });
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
  const it = findItem(a.id); if (!it) return '';
  return '<h2 class="stitle small">' + esc(it.title) + '</h2>' + (it.kind === 'hw' ? '<button type="button" class="mrow" data-act="hwdone">Done</button>' : '') + '<button type="button" class="mrow warn" data-act="idel">' + (it.cal ? 'Hide' : 'Delete') + '</button>';
}
let classList = null;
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
  if (a === 'tab') { S.view = v; closeSheet(); render(); window.scrollTo(0, 0); if (v === 'friends') loadFriends(true); return; }
  if (a === 'goitem') { // straight to the day it's due (late homework waits on today)
    const t = T.todayKey(), sat = T.addDays(t, 6 - T.weekday(t));
    S.dayOpen = v > t && v <= sat ? v : t; S.view = 'week'; closeSheet(); render(); window.scrollTo(0, 0);
    const to = v > sat ? $('.coming') : S.dayOpen !== t ? ($('.wday .ring.on') || document.body).closest('.wday') : null;
    if (to) to.scrollIntoView({ block: v > sat ? 'start' : 'center' });
    return;
  }
  if (a === 'hwtick') { setHomework(el.closest('.irow').dataset.id, true); buzz(); return; }
  if (a === 'you') return openYou();
  if (a === 'back') { S.view = S.back && S.back !== 'you' ? S.back : 'today'; render(); window.scrollTo(0, 0); return; }
  if (a === 'add') return openSheet('add');
  if (a === 'addday') { S.addPick = T.addDays(T.todayKey(), +v); S.calOpen = false; return renderSheet(); }
  if (a === 'addcal') { S.calOpen = !S.calOpen; S.calMo = 0; return renderSheet(); }
  if (a === 'calmo') { S.calMo = Math.max(0, Math.min(24, S.calMo + +v)); return renderSheet(); }
  if (a === 'calpick') { S.addPick = v; S.calOpen = false; return renderSheet(); }
  if (a === 'addgo') return addGo();
  if (a === 'try') { S.addText = v; S.addPick = null; const i = $('#addq'); if (i) { i.value = v; i.focus(); } return renderSheet(); }
  if (a === 'seeweek') { closeSheet(); S.view = 'week'; render(); window.scrollTo(0, 0); return; }
  if (a === 'dayopen') { S.dayOpen = S.dayOpen === v ? '' : v; renderWeek(); return; }
  if (a === 'rename') return openSheet('name');
  if (a === 'nmsave') { const i = $('#nm'), n = i ? i.value.trim() : ''; if (n) settings.set('name', n); closeSheet(); render(); return; }
  if (a === 'groupsopen') { S.groupsOpen = !S.groupsOpen; renderYou(); return; }
  if (a === 'rtedit') {
    const r = v ? routineAll().find(x => x.id === v) : null;
    S.rt = r ? { id: r.id, name: r.name, days: r.days.slice(), start: r.start, end: r.end, on: r.on, raw: r.raw, isNew: false } : { id: 'r' + newId(), name: '', days: [], start: 960, end: 1050, on: true, isNew: true };
    return openSheet('rt');
  }
  if (a === 'rtday') { const d = +v, i = S.rt.days.indexOf(d); if (i >= 0) S.rt.days.splice(i, 1); else S.rt.days.push(d); S.rt.days.sort(); return renderSheet(); }
  if (a === 'rtfrom') { const len = S.rt.end - S.rt.start; S.rt.start = Math.max(300, Math.min(1380, S.rt.start + 15 * +v)); S.rt.end = Math.min(1439, S.rt.start + len); return renderSheet(); }
  if (a === 'rtto') { S.rt.end = Math.max(S.rt.start + 15, Math.min(1439, S.rt.end + 15 * +v)); return renderSheet(); }
  if (a === 'rtsave') {
    const r = S.rt; if (!r || !r.name.trim() || !r.days.length) return;
    r.name = r.name.trim();
    const before = routineAll(), l = before.slice(), i = l.findIndex(x => x.id === r.id);
    if (i >= 0) l[i] = r; else l.push(r);
    saveRoutine(l, r.isNew ? 'Added ' + r.name : 'Saved ' + r.name, before); closeSheet(); buzz(); return;
  }
  if (a === 'rtdel') { const r = S.rt, before = routineAll(); closeSheet(); saveRoutine(before.filter(x => x.id !== r.id), 'Removed ' + r.name, before); return; }
  if (a === 'rttoggle') { const l = routineAll().map(x => x.id === v ? Object.assign({}, x, { on: !x.on }) : x); saveRoutine(l, null); return; }
  if (a === 'studyh') { settings.set('tickStudyH', Math.max(1, Math.min(12, studyHours() + +v))); resetPlans(); return; }
  if (a === 'studyfirst') { settings.set('tickStudyFirst', !studyFirst()); resetPlans(); return; }
  if (a === 'bodytab') { S.body = v; try { if (!T.DEMO) localStorage.setItem('tick:body', JSON.stringify(v)); } catch (e) {} renderBody(); return; }
  if (a === 'set') {
    const w = workouts().find(x => x.id === el.dataset.w), ex = w && w.ex.find(e => e.id === el.dataset.x), i = +el.dataset.i; if (!ex) return;
    const sk = sessionKey(w);
    if (cell(ex, i, sk)) { logSet(ex, i, w, null); return; }
    const prev = i > 0 && cell(ex, i - 1, sk) ? parseSet(cell(ex, i - 1, sk)) : null, pl = gplan(ex, sk), val = prev || { w: pl.w, r: pl.r };
    logSet(ex, i, w, setText(ex, val)); buzz();
    S.restEnd = Date.now() + 90e3; renderRest(); return;
  }
  if (a === 'skiprest') { S.restEnd = 0; renderRest(); return; }
  if (a === 'wpick') { S.gymPick = v; gym.set(GACT, v); closeSheet(); renderBody(); return; }
  if (a === 'wsave') {
    const n = ($('#wname') || {}).value || '', lines = (($('#wlines') || {}).value || '').split('\n');
    if (!lines.some(x => x.trim())) { const t = $('#wlines'); if (t) t.focus(); return; }
    const id = saveWorkout(v || null, n.trim() || 'Workout', lines); S.gymPick = id; closeSheet(); return;
  }
  if (a === 'wdel') { closeSheet(); removeWorkout(v); return; }
  if (a === 'sei') { seLoad(+v); return renderSheet(); }
  if (a === 'sew') { S.se.w = Math.max(0, Math.round((S.se.w + S.se.ex.step * +v) * 100) / 100); return renderSheet(); }
  if (a === 'ser') { S.se.r = Math.max(1, Math.min(100, S.se.r + +v)); return renderSheet(); }
  if (a === 'sesave') { const x = S.se; closeSheet(); logSet(x.ex, x.i, x.wo, setText(x.ex, { w: x.ex.bw ? null : x.w, r: x.r })); buzz(); return; }
  if (a === 'seclear') { const x = S.se; closeSheet(); logSet(x.ex, x.i, x.wo, null); return; }
  if (a === 'tgk') { S.tg.kcal = Math.max(1000, Math.min(6000, S.tg.kcal + 100 * +v)); return renderSheet(); }
  if (a === 'tgp') { S.tg.prot = Math.max(20, Math.min(300, S.tg.prot + 5 * +v)); return renderSheet(); }
  if (a === 'tgsave') { const t = S.tg, before = food.get('custom'); closeSheet(); food.set('custom', Object.assign({}, before || {}, { kcal: t.kcal, protein_g: t.prot, _at: Date.now() })); offerUndo('Goals saved', () => food.set('custom', before || {})); return; }
  if (a === 'foodmenu') return openSheet('foodmenu', v);
  if (a === 'again') { if (S.sheet) closeSheet(); eatAgain(v); buzz(); return; }
  if (a === 'fooddel') { closeSheet(); deleteFood([v], T.todayKey()); return; }
  if (a === 'saveuser') { const i = $('#userq'); friendAction('user', i ? i.value : ''); return; }
  if (a === 'frAsk') { const i = $('#friendq'); friendAction('ask', i ? i.value : ''); return; }
  if (a === 'frYes' || a === 'frNo') { friendAction(a === 'frYes' ? 'yes' : 'no', v); return; }
  if (a === 'join') { const r = ride(); joinTrain(+v, r); FR.alert = null; renderFriends(); return; }
  if (a === 'confirm') { const r = ride(), home = r.dir === 'home', cur = rideOk(r.dk, home); setRideOk(r.dk, home, cur === +v ? null : +v); buzz(); return; }
  if (a === 'alertx') { FR.alert = null; renderFriends(); return; }
  if (a === 'share') { setShare(v === '1'); return; }
  if (a === 'close') return closeSheet();
  if (a === 'setup') { closeSheet(); S.view = 'setup'; S.step = tts().cls ? (commute().home.stop ? 'late' : 'stop') : 'class'; S.stopQ = ''; render(); window.scrollTo(0, 0); return; }
  if (a === 'su-class') { const v2 = el.dataset.v; setTT(s => { s.cls = v2; s.mine = []; if (s.trip == null) s.trip = true; }); TT.load(v2, true); S.step = 'wait'; render(); TT.loadGroups(v2).then(g => { S.step = g && g.length ? 'groups' : 'stop'; render(); }); return; }
  if (a === 'su-next') { S.step = el.dataset.v; S.stopQ = ''; render(); window.scrollTo(0, 0); return; }
  if (a === 'su-stop') { const code = el.dataset.v, lines = []; C.homeRoutes('to', []).forEach(r => { const ln = r.line.replace(/\D+$/, ''); if (r.stops.indexOf(code) >= 0 && r.stops.indexOf(code) < r.stops.length - 1 && lines.indexOf(ln) < 0) lines.push(ln); }); setCommute(c => { c.home.stop = code; if (lines.length) c.home.lines = lines.sort(); }); buzz(); S.step = 'late'; render(); window.scrollTo(0, 0); return; }
  if (a === 'su-nobus') { settings.set('tickSetupSkip', true); S.step = 'late'; render(); return; }
  if (a === 'su-done' || a === 'su-skip') { if (a === 'su-skip') settings.set('tickSetupSkip', true); S.view = 'today'; resetPlans(); render(); window.scrollTo(0, 0); if (a === 'su-done') { drawTick(); buzz(); } return; }
  if (a === 'sheet') {
    if (v === 'stops') S.stopQ = '';
    if (v === 'setedit') {
      const [wid, xid] = String(el.dataset.k).split('|'), wo = workouts().find(x => x.id === wid), ex = wo && wo.ex.find(e => e.id === xid); if (!ex) return;
      const sk = sessionKey(wo); let i = -1; for (let j = 0; j < ex.sets; j++) if (cell(ex, j, sk)) i = j;
      S.se = { wo, ex, i: 0 }; seLoad(i >= 0 ? i : 0);
    }
    return openSheet(v, el.dataset.k);
  }
  if (a === 'undo') { if (S.undo) { const f = S.undo.fn; hideUndo(); f(); buzz(); } return; }
  if (a === 'hero') {
    if (H && H.act) { H.act(); buzz(); drawTick(); render(); }
    return;
  }
  if (a === 'toggle') { const t = rowOf(el); if (t) { toggle(t); el.closest('.trow').classList.toggle('is-done', !t.done); } return; }
  if (a === 'tmenu') { const r = el.closest('.trow'); return openSheet('tmenu', { dk: r.dataset.dk, pos: todos(r.dataset.dk).findIndex(t => t.i === +r.dataset.i) }); }
  if (a === 'tmove' || a === 'tdel') { const t = todos(S.arg.dk)[S.arg.pos]; closeSheet(); if (!t) return; if (a === 'tdel') removeTodo(t); else moveTodo(t, T.addDays(T.todayKey(), v === '1' ? 1 : 0)); return; }
  if (a === 'imenu') return openSheet('imenu', { id: el.closest('.irow').dataset.id });
  if (a === 'hwdone' || a === 'idel') { const it = findItem(S.arg.id); closeSheet(); if (!it) return; if (a === 'hwdone') setHomework(it.id, true); else removeItem(it); return; }
  if (a === 'when') { S.forTomorrow = v === '1'; fillAdds(); const f = el.closest('form'); if (f.querySelector('input').value) f.querySelector('input').focus(); return; }
  if (a === 'pick') { const p = S.busPlan, w = p && p.ways[+el.dataset.i]; closeSheet(); if (w) { choose(w, p); buzz(); } return; }
  if (a === 'wk') { S.weekOff = Math.max(0, S.weekOff + +v); renderWeek(); window.scrollTo(0, 0); return; }
  if (a === 'grp') { S.open[v] = !S.open[v]; renderWeek(); return; }
  if (a === 'testsonly') { S.testsOnly = v === '1'; renderWeek(); return; }
  if (a === 'grpPick') { setTT(s => { const has = (s.mine || []).some(x => TT.norm(String(x).split('|')[0]) === v); s.mine = has ? (s.mine || []).filter(x => TT.norm(String(x).split('|')[0]) !== v) : (s.mine || []).concat([v]); }); return; }
  if (a === 'late') { setTT(s => { const cur = s.lateMin != null ? +s.lateMin : (s.early ? Math.max(0, T.tm(s.early) - 465) : 0); s.lateMin = Math.max(0, Math.min(30, cur + 5 * +v)); if (s.lateAll == null) s.lateAll = false; }); return; }
  if (a === 'lateAll') { setTT(s => { s.lateAll = !s.lateAll; if (s.lateMin == null) s.lateMin = 0; }); return; }
  if (a === 'line') { setCommute(c => { const i = c.home.lines.indexOf(v); if (i >= 0) { if (c.home.lines.length > 1) c.home.lines = c.home.lines.filter(x => x !== v); } else c.home.lines = c.home.lines.concat([v]); }); return; }
  if (a === 'walk') { setCommute(c => { c.legs.walk1 = Math.max(1, Math.min(20, (+c.legs.walk1 || 3) + +v)); }); return; }
  if (a === 'buf') { setCommute(c => { c.legs.buffer = Math.max(2, Math.min(15, (+c.legs.buffer || 5) + +v)); }); return; }
  if (a === 'stop') { const lines = []; C.homeRoutes('to', []).forEach(r => { const ln = r.line.replace(/\D+$/, ''); if (r.stops.indexOf(v) >= 0 && r.stops.indexOf(v) < r.stops.length - 1 && lines.indexOf(ln) < 0) lines.push(ln); }); setCommute(c => { c.home.stop = v; if (lines.length) c.home.lines = lines.sort(); }); buzz(); closeSheet(); return; }
  if (a === 'light') { const on = !T.readJSON('tick:light'); try { localStorage.setItem('tick:light', JSON.stringify(on)); } catch (e) {} render(); return; }
  if (a === 'signout') { T.signOut(); return; }
  if (a === 'swapLogin') { S.creating = !S.creating; S.msg = ''; render(); return; }
});
document.addEventListener('input', e => {
  const f = e.target.closest('form[data-form="add"]'); if (f) return updateAdd(f);
  if (e.target.id === 'stopq') { S.stopQ = e.target.value; renderSheet(); }
  if (e.target.id === 'addq') { S.addText = e.target.value; const p = parse(S.addText, T.todayKey()); if (p && p.dateGiven) S.addPick = null; if (S.added.length && S.addText) S.addNote = ''; renderSheet(); }
  if (e.target.id === 'rtname' && S.rt) { S.rt.name = e.target.value; const b = $('[data-act="rtsave"]'); if (b) b.classList.toggle('off', !(S.rt.name.trim() && S.rt.days.length)); }
  if (e.target.id === 'friendq') S.frQ = e.target.value;
  if (e.target.id === 'userq') S.userQ = e.target.value;
  if (e.target.id === 'suq') { S.stopQ = e.target.value; const l = $('.su-list'); if (l) l.innerHTML = stopRows('su-stop'); }
});
document.addEventListener('change', e => {
  if (e.target.id === 'cls') { const v = e.target.value || null; setTT(s => { s.cls = v; s.mine = []; }); if (v) TT.load(v, true); }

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
  if (f.dataset.form === 'addany') { e.preventDefault(); addGo(); return; }
  if (f.dataset.form === 'food') {
    e.preventDefault();
    const i = f.querySelector('input'), t = i.value.trim(); if (!t) return;
    i.value = ''; S.foodNote = ''; buzz();
    logFood(t).then(note => { S.foodNote = note; if (S.view === 'body') renderBody(); });
    return;
  }
  if (f.dataset.form === 'user') { e.preventDefault(); friendAction('user', f.querySelector('input').value); return; }
  if (f.dataset.form === 'friend') { e.preventDefault(); friendAction('ask', f.querySelector('input').value); return; }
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
      'dashboard:school:v1:tests': [{ id: 't1', subjectId: 'm', name: 'Math test', testDate: thu }], 'dashboard:school:v1:assignments': [{ id: 'a1', subjectId: 'm', title: 'Worksheet 4', dueDate: T.addDays(t, 2), status: 'Not started' }].concat(T.Q.has('late') ? [{ id: 'a0', subjectId: null, title: 'History essay', dueDate: T.addDays(t, -1), status: 'Not started' }] : []) },
    settings: { name: 'Tom', shareTrip: true, tickRoutine: [
      { id: 'vb', name: 'Volleyball practice', days: [0, 2], start: '20:00', end: '21:30', on: true },
      { id: 'frc', name: 'FRC', days: [2], start: '14:40', end: '17:40', on: true },
      { id: 'gym', name: 'Gym', days: [1, 3, 4], start: '16:30', end: '17:45', on: false }] },
    food: demoFood(), gym: demoGym()
  };
}
function demoFood() {
  const t = T.todayKey(), y = T.addDays(t, -1), at = (m, back) => Date.now() - ((T.nowMin() - m) + (back ? 1440 : 0)) * 60e3;
  const e = (id, g, n, k, pr, m, back) => ({ id, group: g, name: n, qty: 1, unit: 'serving', n: { kcal: k, protein_g: pr }, src: 'ai', at: at(m, back), updatedAt: at(m, back) });
  return { days: { [t]: { entries: [e('e1', 'breakfast', 'Oatmeal with banana', 380, 12, 420), e('e2', 'lunch', 'Chicken pita at school', 620, 42, 730), e('e3', 'snacks', 'Protein shake', 160, 30, 990)].filter(x => x.at <= Date.now()) },
    [y]: { entries: [e('e4', 'snacks', 'Protein shake', 160, 30, 1020, 1), e('e5', 'breakfast', 'Oatmeal', 380, 12, 420, 1)] } }, custom: { kcal: 2600, protein_g: 130, _at: 1 } };
}
function demoGym() {
  const ex = (id, n, sets, lo, hi, t, bw) => ({ id, name: n, sets, repMin: lo, repMax: hi, target: t, bw }), ago = n => T.addDays(T.todayKey(), -n);
  return { [GTPL]: [{ id: 'd1', name: 'Upper body A', exercises: [ex('bench', 'Bench press', 3, 6, 8, '80kg', false), ex('row', 'Barbell row', 3, 8, 10, '60kg', false), ex('pull', 'Pull-ups', 3, 6, 10, '', true)] },
    { id: 'd2', name: 'Legs', exercises: [ex('squat', 'Back squat', 3, 5, 6, '97.5kg', false)] }],
    [GLOG]: { [ago(60)]: { bench: { set0: '72.5kg x 8', set1: '72.5kg x 7', set2: '72.5kg x 6' }, pull: { set0: '5', set1: '5', set2: '4' } },
      [ago(6)]: { squat: { set0: '95kg x 6', set1: '95kg x 6', set2: '95kg x 5' } },
      [ago(4)]: { bench: { set0: '80kg x 8', set1: '80kg x 8', set2: '80kg x 7' }, row: { set0: '60kg x 10', set1: '60kg x 10', set2: '60kg x 9' }, pull: { set0: '9', set1: '8', set2: '7' } } } };
}
async function boot() {
  const id = await T.session();
  if (!id) { S.view = 'login'; render(); return; }
  const demo = T.DEMO ? (T.Q.get('demo') === 'new' ? { dashboard: {}, school: {}, settings: { name: 'Tom' }, food: {}, gym: {} } : demoRows()) : {};
  if (T.DEMO && T.Q.get('demo') === 'new') { FR.loaded = true; FR.me = null; }
  dash = T.Row('dashboard', { demo: demo.dashboard });
  school = T.Row('school', { demo: demo.school });
  settings = T.Row('settings', { demo: demo.settings });
  food = T.Row('food', { demo: demo.food, merge: { days: mergeDays } });
  gym = T.Row('po-coach', { demo: demo.gym, merge: { [GLOG]: mergeLogs } });
  C.useRow(school);
  const again = src => { resetPlans();
    // a new phone or PC: the cloud copy may say you're already set up
    if (S.view === 'setup') { if (!S.suTouched && setupDone()) { S.view = 'today'; render(); } else if (src === 'local' || src === 'tt') render(); return; } if (src === 'remote' && dash.ready) rollover();
    if (S.view === 'today') { tickToday(true); renderTodos(); } else if (S.view === 'week') renderWeek(); else if (S.view === 'body') renderBody(); else if (S.view === 'friends') renderFriends(); else if (S.view === 'you') renderYou();
    if (S.sheet && ['stops', 'workout', 'addfriend', 'name'].indexOf(S.sheet) < 0) renderSheet();
    if (src !== 'local' && !T.DEMO) publishTrip(); };
  dash.on(again); food.on(again); gym.on(again); school.on(src => { const c = tts().cls; if (c && (!TT.data() || TT.data().cls !== c)) TT.load(c); again(src); }); settings.on(again);
  TT.onChange(() => { resetPlans(); again('tt'); });
  const tab = T.Q.get('tab'); if (['week', 'body', 'friends', 'you'].indexOf(tab) >= 0) S.view = tab;
  if (T.DEMO && T.Q.get('body') === 'food') S.body = 'food';
  if ((!T.DEMO || T.Q.get('demo') === 'new') && !setupDone()) { S.view = 'setup'; S.step = tts().cls ? 'stop' : 'class'; }
  render();
  T.email().then(e => { S.email = e || ''; });
  C.load().then(() => { resetPlans(); again('tt'); if (T.DEMO && FR.me && S.view === 'friends') { FR.loaded = false; renderFriends(); } else loadFriends(true); });
  if (tts().cls) TT.load(tts().cls);
  T.startSync();
  setInterval(() => { if (S.view === 'today') tickToday(false); if (S.restEnd) renderRest(); }, 1000);
  setInterval(() => { if (S.view === 'friends' && document.visibilityState === 'visible') loadFriends(true); }, 20000);
  let lastDay = T.todayKey();
  setInterval(() => {
    if (T.todayKey() !== lastDay) { lastDay = T.todayKey(); resetPlans(); rollover(); render(); }
    if (tts().cls) TT.load(tts().cls);
    const p = buildPlan(T.todayKey()), b = current(p, T.nowMin());
    if (b && b.trip && Math.abs(b.trip.pick.leave - T.nowMin()) < 75) C.fetchLive([b.trip.dir === 'to' ? C.RH_STATION : C.HZ_STATION, commute().home.stop]).then(() => tickToday(true));
  }, 60000);
  if (T.DEMO && T.Q.get('sheet')) setTimeout(() => { openSheet(T.Q.get('sheet')); if (T.Q.get('add') && S.sheet === 'add') { S.addText = T.Q.get('add'); const i = $('#addq'); if (i) i.value = S.addText; renderSheet(); } }, 400);
  if ('serviceWorker' in navigator && !T.DEMO) navigator.serviceWorker.register('/sw.js').catch(() => {});
}
boot();
})();
