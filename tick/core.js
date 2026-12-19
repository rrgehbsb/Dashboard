/* Tick (web) core — Israel time, sign-in and merge-safe synced rows.
   Same rows and keys as the iPhone app and the v3 pages. Sync rules (CLAUDE.md §5, do
   NOT regress): getSession() before every push/pull; push = only the keys changed here,
   merged into the row by the database (app_state_patch), stamped _pushAt; pull = overlay
   remote onto local, never wipe; change-detect with === on _pushAt; no pulls while an
   edit waits; skip pulls ~4 s after a local edit; flush with keepalive on pagehide;
   pull on focus / pageshow / visibility plus a poll.
   Also provides the small window.DASH the shared engine files (v3/commute.js,
   v3/timetable.js) need. */
(function () {
'use strict';
const VERSION = '3.0.1';
const SB_URL = 'https://mtuoqwbrujxutofhyahb.supabase.co';
const SB_KEY = 'sb_publishable_tYgBycEksvhfB-2sBenWHA_dLTeVO9F';
const Q = new URLSearchParams(location.search);
const DEMO = Q.has('demo');

/* ---------- small helpers ---------- */
const pad = n => String(n).padStart(2, '0');
const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const readJSON = k => { try { return JSON.parse(localStorage.getItem(k)); } catch (e) { return null; } };
const writeJSON = (k, v) => { try { if (!DEMO) localStorage.setItem(k, JSON.stringify(v)); } catch (e) {} };
const isObj = v => !!v && typeof v === 'object' && !Array.isArray(v);

/* ---------- Israel time (never the device's zone, never a fixed offset) ----------
   Day keys are YYYY-MM-DD in Israel; times are minutes after Israel midnight.
   Demo only: ?now=2026-12-21T06:40 pretends it's that time (and the clock runs on). */
const fake = DEMO && Q.get('now') ? { at: Q.get('now'), real: Date.now() } : null;
const fmt = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Jerusalem', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23' });
function parts(date) {
  const o = {};
  fmt.formatToParts(date).forEach(p => { o[p.type] = p.value; });
  return { y: +o.year, mo: +o.month, d: +o.day, h: +o.hour % 24, mi: +o.minute, s: +o.second };
}
function nowParts() {
  if (fake) {
    const m = fake.at.match(/^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d)/);
    const base = new Date(+m[1], +m[2] - 1, +m[3], +m[4], +m[5]);
    const d = new Date(base.getTime() + (Date.now() - fake.real));
    return { y: d.getFullYear(), mo: d.getMonth() + 1, d: d.getDate(), h: d.getHours(), mi: d.getMinutes(), s: d.getSeconds() };
  }
  return parts(new Date());
}
// Dates stand for Israel calendar days, built at local noon so getDay() is right everywhere.
const dk = d => d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate());
const dayAt = off => { const p = nowParts(); return new Date(p.y, p.mo - 1, p.d + (off || 0), 12); };
const todayKey = () => dk(dayAt(0));
const parseDk = s => { const p = String(s).split('-').map(Number); return new Date(p[0], p[1] - 1, p[2], 12); };
const daysFrom = (s, from) => { if (!s) return null; const d = parseDk(s); if (isNaN(d)) return null; return Math.round((d - (from ? parseDk(from) : dayAt(0))) / 864e5); };
const addDays = (s, n) => { const d = parseDk(s); d.setDate(d.getDate() + n); return dk(d); };
const weekday = s => parseDk(s).getDay();
const nowMin = () => { const p = nowParts(); return p.h * 60 + p.mi; };
const nowSec = () => { const p = nowParts(); return p.h * 3600 + p.mi * 60 + p.s; };
const hhmm = m => { m = ((Math.round(m) % 1440) + 1440) % 1440; return pad(Math.floor(m / 60)) + ':' + pad(m % 60); };
const tm = s => { if (!s) return null; const p = String(s).split(':'); const h = parseInt(p[0], 10); if (isNaN(h)) return null; return h * 60 + (parseInt(p[1], 10) || 0); };

window.DASH = { DEMO, dk, dayAt, todayKey, parseDk, daysFrom, nowMin, hhmm, pad, readJSON, writeJSON };

/* ---------- sign-in ---------- */
function storedAuth() {
  try {
    for (let i = 0; i < localStorage.length; i++) {
      const k = localStorage.key(i);
      if (!/^sb-.*-auth-token$/.test(k)) continue;
      let v = localStorage.getItem(k);
      if (v && v.slice(0, 7) === 'base64-') { try { v = decodeURIComponent(escape(atob(v.slice(7)))); } catch (e) { v = atob(v.slice(7)); } }
      const s = JSON.parse(v), sess = s && (s.currentSession || s);
      if (sess && sess.user && sess.user.id) return { uid: sess.user.id, token: sess.access_token };
      if (sess && sess.access_token) { const p = JSON.parse(atob(sess.access_token.split('.')[1].replace(/-/g, '+').replace(/_/g, '/'))); if (p && p.sub) return { uid: p.sub, token: sess.access_token }; }
    }
  } catch (e) {}
  return null;
}
const OWNER = DEMO ? 'demo' : ((storedAuth() || {}).uid || null);
let _sb = null, uid = null, offline = false;
const sb = () => { if (!_sb) _sb = window.supabase.createClient(SB_URL, SB_KEY); return _sb; };
async function fresh() { try { await sb().auth.getSession(); } catch (e) {} }
const wait = ms => new Promise(res => setTimeout(res, ms));

// Signed in? A bad connection is not a sign-out: keep working from this device's copy.
async function session() {
  if (DEMO) { uid = 'demo'; return uid; }
  for (let attempt = 0; attempt < 3; attempt++) {
    let s = null;
    try { const r = await sb().auth.getSession(); s = r.data && r.data.session; } catch (e) {}
    if (s) {
      // the account may have been deleted (a reset): then the server says no
      try { const u = await sb().auth.getUser(); if (u.error && u.error.status && u.error.status < 500 && u.error.status !== 429) { await signOut(true); return null; } } catch (e) {}
      uid = s.user.id; offline = false;
      try { localStorage.setItem('_dashUid', uid); } catch (e) {}
      return uid;
    }
    if (!storedAuth()) break;
    await wait(1200);
  }
  const st = storedAuth();
  if (st && st.uid === OWNER) { uid = st.uid; offline = true; return uid; }
  return null;
}

async function account(payload, token) {
  try {
    const headers = { 'Content-Type': 'application/json' };
    if (token) headers.Authorization = 'Bearer ' + token;
    const r = await fetch('/api/account', { method: 'POST', headers, body: JSON.stringify(payload) });
    const j = await r.json().catch(() => ({}));
    return Object.assign({ ok: r.ok }, j);
  } catch (e) { return { ok: false, error: 'No connection right now.' }; }
}
function friendly(err) {
  const m = String((err && (err.message || err.error_description)) || err || '');
  if (/invalid login|invalid credentials/i.test(m)) return 'That email and password don’t match.';
  if (/network|fetch/i.test(m)) return 'No connection right now.';
  return m || 'Something went wrong. Try again.';
}
async function signIn(email, password) {
  let { data, error } = await sb().auth.signInWithPassword({ email, password });
  if (error && (error.code === 'email_not_confirmed' || /not confirmed/i.test(error.message || ''))) {
    const fix = await account({ action: 'confirm', email, password });
    if (!fix.ok) throw new Error(fix.error || friendly(error));
    ({ data, error } = await sb().auth.signInWithPassword({ email, password }));
  }
  if (error) throw new Error(friendly(error));
  return data.user.id;
}
async function signUp(name, email, password) {
  const r = await account({ action: 'signup', email, password, name });
  if (!r.ok) throw new Error(r.error || 'Couldn’t make the account. Try again in a minute.');
  const id = await signIn(email, password);
  const now = new Date().toISOString();
  try {
    await sb().from('app_state').upsert([
      { key: id + ':_migrated', data: { done: true, newUser: true, at: now }, updated_at: now },
      { key: id + ':settings', data: { name, ui: 'tick', setupDone: true, lang: 'en', _pushAt: Date.now() }, updated_at: now }
    ], { onConflict: 'key' });
  } catch (e) {}
  return id;
}
async function signOut(gone) {
  try { await Promise.all(ROWS.map(r => r.flush())); } catch (e) {}
  try { await sb().auth.signOut({ scope: 'local' }); } catch (e) {}
  // this device's copies of that person's data go too
  try {
    const drop = [];
    for (let i = 0; i < localStorage.length; i++) { const k = localStorage.key(i); if (k && (k.indexOf('tick:') === 0 || k.indexOf('dash3:') === 0 || /^sb-.*-auth-token$/.test(k))) drop.push(k); }
    drop.forEach(k => localStorage.removeItem(k));
  } catch (e) {}
  if (!gone) location.reload();
}

/* ---------- merge-safe synced row (port of v3 Row) ---------- */
let patchRPC = null;
async function saveRow(rowKey, patch, cloud) {
  if (patchRPC !== false) {
    const r = await sb().rpc('app_state_patch', { p_key: rowKey, p_patch: patch });
    if (!r.error) { patchRPC = true; return; }
    if (!(r.error.code === 'PGRST202' || /could not find the function|function .* does not exist/i.test(r.error.message || ''))) throw r.error;
    patchRPC = false;
  }
  if (!cloud) {
    const res = await sb().from('app_state').select('data').eq('key', rowKey).maybeSingle();
    if (res.error) throw res.error;
    cloud = isObj(res.data && res.data.data) ? res.data.data : {};
  }
  const up = await sb().from('app_state').upsert({ key: rowKey, data: Object.assign({}, cloud, patch), updated_at: new Date().toISOString() }, { onConflict: 'key' });
  if (up.error) throw up.error;
}
function addOnly(cloudV, localV) {
  if (Array.isArray(cloudV) && Array.isArray(localV)) { const seen = new Set(cloudV.map(x => JSON.stringify(x))); return cloudV.concat(localV.filter(x => !seen.has(JSON.stringify(x)))); }
  if (isObj(cloudV) && isObj(localV)) { const out = Object.assign({}, cloudV); Object.keys(localV).forEach(k => { out[k] = k in cloudV ? addOnly(cloudV[k], localV[k]) : localV[k]; }); return out; }
  return localV === undefined ? cloudV : localV;
}
const ROWS = [];
function Row(area, opt) {
  opt = opt || {};
  const LS = OWNER ? 'tick:row:' + OWNER + ':' + area : null, LSD = LS ? LS + ':dirty' : null;
  const cached = DEMO || !LS ? null : readJSON(LS);
  const r = { area, data: isObj(cached) ? cached : (opt.demo || {}), lastRemoteAt: null, ready: !!DEMO, synced: false };
  const initial = new Set(Object.keys(r.data));
  const dirty = new Set(DEMO || !LSD ? [] : (readJSON(LSD) || []).filter(k => typeof k === 'string'));
  const gen = {}, subs = [];
  let pushT = null, pushing = false, localAt = 0;
  const mirror = () => { if (LS) writeJSON(LS, r.data); };
  const saveDirty = () => { if (LSD) writeJSON(LSD, Array.from(dirty)); };
  const key = () => uid + ':' + area;
  const mine = () => !DEMO && !!uid && uid === OWNER;
  const emit = src => subs.forEach(f => { try { f(src); } catch (e) { console.error(e); } });
  r.get = k => r.data[k];
  r.on = f => subs.push(f);
  r.set = (k, v) => {
    r.data[k] = v; gen[k] = (gen[k] || 0) + 1; dirty.add(k); localAt = Date.now();
    mirror(); saveDirty(); emit('local');
    clearTimeout(pushT); pushT = setTimeout(push, 500);
  };
  r.pending = () => !!pushT || pushing || dirty.size > 0;
  r.hasDirty = () => dirty.size > 0;
  async function push() {
    pushT = null;
    if (DEMO) { dirty.clear(); return; }
    if (!mine() || offline || !dirty.size || pushing) return;
    pushing = true;
    const keys = Array.from(dirty), snap = {};
    keys.forEach(k => { snap[k] = gen[k]; });
    try {
      await fresh();
      const res = await sb().from('app_state').select('data').eq('key', key()).maybeSingle();
      if (res.error) throw res.error;
      const cloud = isObj(res.data && res.data.data) ? res.data.data : {};
      const patch = {};
      keys.forEach(k => {
        const m = opt.merge && opt.merge[k];
        if (m) patch[k] = m(cloud[k], r.data[k]);
        else if (!r.synced && !initial.has(k) && cloud[k] !== undefined) patch[k] = addOnly(cloud[k], r.data[k]);
        else patch[k] = r.data[k];
      });
      const at = Date.now();
      patch._pushAt = at;
      await saveRow(key(), patch, cloud);
      let changed = false;
      keys.forEach(k => {
        if (gen[k] !== snap[k]) return;
        dirty.delete(k);
        if (JSON.stringify(patch[k]) !== JSON.stringify(r.data[k])) { r.data[k] = patch[k]; changed = true; }
      });
      r.synced = true; r.ready = true; r.lastRemoteAt = at;
      Object.keys(cloud).forEach(k => {
        if (k === '_pushAt' || k === '_localAt' || dirty.has(k) || keys.indexOf(k) >= 0) return;
        const v = (opt.merge && opt.merge[k]) ? opt.merge[k](r.data[k], cloud[k]) : cloud[k];
        if (JSON.stringify(v) !== JSON.stringify(r.data[k])) { r.data[k] = v; changed = true; }
      });
      mirror(); saveDirty();
      if (changed) emit('remote');
    } catch (e) {
      console.warn('[tick] push ' + area + ' failed, retrying', e);
      setTimeout(() => { if (dirty.size && !pushT) pushT = setTimeout(push, 0); }, 5000);
    } finally {
      pushing = false;
      if (dirty.size && !pushT && mine()) pushT = setTimeout(push, 500);
    }
  }
  r.flush = () => { if (dirty.size) { clearTimeout(pushT); return push(); } return Promise.resolve(); };
  r.pull = async force => {
    if (DEMO) { r.ready = true; emit('remote'); return; }
    if (!mine() || r.pending()) return;
    if (!force && Date.now() - localAt < 4000) return; // a value you just changed isn't overwritten
    try {
      await fresh();
      const res = await sb().from('app_state').select('data').eq('key', key()).maybeSingle();
      if (res.error) throw res.error;
      const data = res.data && res.data.data;
      const first = !r.ready;
      r.ready = true;
      if (!isObj(data)) { r.synced = true; if (first) emit('remote'); return; }
      const at = data._pushAt || 0;
      if (!force && !first && at === r.lastRemoteAt) return;
      if (r.pending()) return;
      r.lastRemoteAt = at;
      Object.keys(data).forEach(k => { if (k !== '_pushAt' && k !== '_localAt') r.data[k] = (opt.merge && opt.merge[k]) ? opt.merge[k](r.data[k], data[k]) : data[k]; });
      r.synced = true;
      mirror();
      emit('remote');
    } catch (e) { console.warn('[tick] pull ' + area + ' failed', e); }
  };
  // last-chance save when the page closes (plain keys only, never before the first sync)
  r.keepalive = () => {
    if (!mine() || !dirty.size || !r.synced || patchRPC !== true) return;
    const patch = { _pushAt: Date.now() };
    dirty.forEach(k => { if (!(opt.merge && opt.merge[k])) patch[k] = r.data[k]; });
    if (Object.keys(patch).length < 2) return;
    const st = storedAuth(); if (!st || !st.token) return;
    try {
      fetch(SB_URL + '/rest/v1/rpc/app_state_patch', {
        method: 'POST', keepalive: true,
        headers: { 'Content-Type': 'application/json', apikey: SB_KEY, Authorization: 'Bearer ' + st.token },
        body: JSON.stringify({ p_key: key(), p_patch: patch })
      }).catch(() => {});
    } catch (e) {}
  };
  ROWS.push(r);
  return r;
}

function syncAll(force) { ROWS.forEach(r => (r.hasDirty() ? r.flush() : r.pull(force))); }
let pollT = null;
function startSync() {
  if (DEMO) return;
  syncAll(true);
  clearInterval(pollT);
  pollT = setInterval(() => { if (document.visibilityState === 'visible') syncAll(false); }, 20000);
  const again = () => { if (document.visibilityState === 'visible') syncAll(false); };
  window.addEventListener('focus', again);
  window.addEventListener('pageshow', again);
  document.addEventListener('visibilitychange', again);
  window.addEventListener('online', () => { offline = false; syncAll(true); });
  window.addEventListener('pagehide', () => ROWS.forEach(r => r.keepalive()));
}

window.TK = { VERSION, DEMO, Q, pad, esc, readJSON, writeJSON, dk, dayAt, todayKey, parseDk, daysFrom, addDays, weekday, nowMin, nowSec, hhmm, tm,
  sb, session, signIn, signUp, signOut, Row, startSync, syncAll, uid: () => uid, email: async () => { try { const r = await sb().auth.getSession(); return r.data.session && r.data.session.user.email; } catch (e) { return ''; } } };
})();
