// A pretend database, sign-in and Claude on this computer, with the website and its real api/
// functions on top. For testing sign-up, sync in both directions and Tape's notes without
// touching anybody's real account and without spending money.
//
//   node tools/pretend.js            then open http://localhost:5190/tick/
//   iPhone apps (simulator, debug):  xcrun simctl launch <device> io.github.rrgehbsb.tick -server http://localhost:5190
//
// Everything lives in memory and is gone when you stop it. GET /_db shows it, POST /_db {table: rows} adds to it.
const http = require('http'), fs = require('fs'), path = require('path'), crypto = require('crypto');
const ROOT = path.resolve(__dirname, '..'), PORT = Number(process.env.PORT) || 5190, HERE = 'http://localhost:' + PORT;
const REAL = ['https://mtuoqwbrujxutofhyahb.supabase.co', 'https://y-tdashh1-black.vercel.app'];
const SERVICE = 'pretend-service-key';
Object.assign(process.env, { SUPABASE_URL: HERE, SUPABASE_SERVICE_ROLE_KEY: SERVICE, ANTHROPIC_BASE_URL: HERE, ANTHROPIC_API_KEY: 'sk-ant-pretend', TAPE_SITE: HERE, CRON_SECRET: 'pretend' });

const DB = { app_state: [], profiles: [], friendships: [], presence: [], locations: [], activity: [], nudges: [], notify_log: [], reminders: [], push_subscriptions: [] };
const KEYS = { app_state: 'key', profiles: 'id', presence: 'user_id', locations: 'user_id', notify_log: 'key', friendships: 'id' };
const users = new Map(), tokens = new Map(); // email -> user · token -> user id
let claudeCalls = 0;
// Some api/ files name the real servers themselves. Here they get this one too, so a test never leaves this computer.
const away = globalThis.fetch;
globalThis.fetch = (u, o) => { const s = String(u && u.url || u), h = [...REAL, 'https://api.anthropic.com', 'https://openrouter.ai'].find(x => s.startsWith(x)); return away(h ? HERE + s.slice(h.length) : u, o); };

/* ---------- sign-in ---------- */
function session(u) {
  const a = 'at-' + crypto.randomBytes(12).toString('hex'), r = 'rt-' + crypto.randomBytes(12).toString('hex');
  tokens.set(a, u.id); tokens.set(r, u.id);
  return { access_token: a, refresh_token: r, token_type: 'bearer', expires_in: 3600, expires_at: Math.floor(Date.now() / 1000) + 3600, user: u };
}
function auth(q, b, me) {
  const p = q.pathname.replace('/auth/v1', ''), byId = id => [...users.values()].find(u => u.id === id);
  if (p === '/token') {
    if (q.searchParams.get('grant_type') === 'refresh_token') { const u = byId(tokens.get(b.refresh_token)); return u ? [200, session(u)] : [400, { error_code: 'refresh_token_not_found', msg: 'Invalid Refresh Token' }]; }
    const u = users.get(String(b.email || '').toLowerCase());
    return u && u._pw === b.password ? [200, session(u)] : [400, { error_code: 'invalid_credentials', msg: 'Invalid login credentials' }];
  }
  if (p === '/user') return me && me !== SERVICE ? [200, byId(me)] : [401, { msg: 'no user' }];
  if (p === '/logout') return [204];
  if (p === '/admin/users' && me === SERVICE) {
    if (q.method === 'GET') return [200, { users: [...users.values()] }];
    const e = String(b.email).toLowerCase();
    if (users.has(e)) return [422, { error_code: 'email_exists', msg: 'already been registered' }];
    const u = { id: crypto.randomUUID(), email: e, email_confirmed_at: new Date().toISOString(), user_metadata: b.user_metadata || {}, app_metadata: {} };
    Object.defineProperty(u, '_pw', { value: b.password, writable: true, enumerable: false });
    users.set(e, u); return [200, u];
  }
  if (p.startsWith('/admin/users/') && me === SERVICE) { const u = byId(p.split('/').pop()); if (!u) return [404, {}]; if (q.method === 'PUT') { if (b.password) u._pw = b.password; Object.assign(u, { app_metadata: b.app_metadata || u.app_metadata }); } return [200, u]; }
  return [404, { msg: 'pretend: ' + p }];
}

/* ---------- the database (the part of PostgREST the apps use) ---------- */
const at = (row, col) => { const parts = col.split(/(->>|->)/); let v = row[parts[0]]; for (let i = 1; i < parts.length; i += 2) { v = v == null ? null : v[parts[i + 1].replace(/^"|"$/g, '')]; if (parts[i] === '->>' && v != null && typeof v === 'object') v = JSON.stringify(v); } return v === undefined ? null : v; };
function test(row, col, cond) {
  const m = /^(not\.)?(eq|neq|gt|gte|lt|lte|like|ilike|in|is)\.([\s\S]*)$/.exec(cond); if (!m) return true;
  const v = at(row, col), x = m[3]; let ok;
  switch (m[2]) {
    case 'eq': ok = String(v) === x; break; case 'neq': ok = String(v) !== x; break;
    case 'gt': ok = String(v) > x; break; case 'gte': ok = String(v) >= x; break; case 'lt': ok = String(v) < x; break; case 'lte': ok = String(v) <= x; break;
    case 'like': case 'ilike': ok = v != null && new RegExp('^' + x.replace(/[.+?^${}()|[\]\\]/g, '\\$&').replace(/[*%]/g, '.*') + '$', m[2] === 'ilike' ? 'i' : '').test(v); break;
    case 'in': ok = (x.slice(1, -1).match(/"[^"]*"|[^,]+/g) || []).map(s => s.replace(/^"|"$/g, '')).includes(String(v)); break;
    case 'is': ok = x === 'null' ? v == null : String(v) === x; break;
  }
  return m[1] ? !ok : ok;
}
const split = s => { const out = []; let d = 0, c = ''; for (const ch of s) { if (ch === '(') d++; if (ch === ')') d--; if (ch === ',' && !d) { out.push(c); c = ''; } else c += ch; } if (c) out.push(c); return out; };
const either = (row, s) => split(s.replace(/^\(|\)$/g, '')).some(p => p.startsWith('and(') ? split(p.slice(4, -1)).every(x => one(row, x)) : one(row, p));
const one = (row, p) => { const i = p.indexOf('.'); return test(row, p.slice(0, i), p.slice(i + 1)); };
const mine = (table, row, me) => me === SERVICE || table !== 'app_state' || String(row.key).split(':')[0] === me;
function rest(q, b, me, headers) {
  const table = q.pathname.replace('/rest/v1/', '');
  if (!me) return [401, { message: 'no key' }];
  if (table === 'rpc/app_state_patch') {
    if (!mine('app_state', { key: b.p_key }, me)) return [403, { message: 'row-level security' }];
    const r = DB.app_state.find(x => x.key === b.p_key);
    if (r) { r.data = Object.assign({}, r.data, b.p_patch); r.updated_at = new Date().toISOString(); } else DB.app_state.push({ key: b.p_key, data: b.p_patch, updated_at: new Date().toISOString() });
    return [204];
  }
  const T = DB[table]; if (!T) return [404, { message: 'pretend: no table ' + table }];
  const skip = new Set(['select', 'order', 'limit', 'offset', 'on_conflict', 'or', 'columns']);
  const hit = row => mine(table, row, me) && [...q.searchParams].every(([k, v]) => skip.has(k) || test(row, k, v)) && (!q.searchParams.get('or') || either(row, q.searchParams.get('or')));
  const show = rows => { const sel = q.searchParams.get('select'); if (!sel || sel === '*') return rows; return rows.map(r => Object.fromEntries(split(sel).map(c => { const m = /^([\w]+):(?!:)(.*)$/.exec(c), col = m ? m[2] : c; return [m ? m[1] : col.split(/->>?/).pop().replace(/"/g, ''), at(r, col)]; }))); };
  const back = /return=representation/.test(headers.prefer || '');
  if (q.method === 'GET') {
    let rows = T.filter(hit); const o = q.searchParams.get('order');
    if (o) { const [c, d] = o.split('.'); rows = rows.slice().sort((x, y) => (String(at(x, c)) < String(at(y, c)) ? -1 : 1) * (d === 'desc' ? -1 : 1)); }
    const l = Number(q.searchParams.get('limit')); if (l) rows = rows.slice(0, l);
    if (/vnd.pgrst.object/.test(headers.accept || '')) return rows.length === 1 ? [200, show(rows)[0]] : [406, { code: 'PGRST116', message: 'not one row' }];
    return [200, show(rows)];
  }
  if (q.method === 'POST') {
    const key = q.searchParams.get('on_conflict') || KEYS[table], out = [];
    for (const x of Array.isArray(b) ? b : [b]) {
      if (!mine(table, x, me)) return [403, { message: 'row-level security' }];
      const same = key && T.find(r => key.split(',').every(k => r[k] !== undefined && r[k] === x[k]));
      if (same) { if (/ignore-duplicates/.test(headers.prefer || '')) continue; if (!/merge-duplicates/.test(headers.prefer || '')) return [409, { code: '23505', message: 'duplicate key' }]; Object.assign(same, x); out.push(same); }
      else { const r = Object.assign(table === 'app_state' ? {} : { id: crypto.randomUUID(), created_at: new Date().toISOString() }, x); T.push(r); out.push(r); }
    }
    return [201, back ? show(out) : undefined];
  }
  const rows = T.filter(hit);
  if (q.method === 'PATCH') { rows.forEach(r => Object.assign(r, b)); return [back ? 200 : 204, back ? show(rows) : undefined]; }
  if (q.method === 'DELETE') { DB[table] = T.filter(r => !rows.includes(r)); return [back ? 200 : 204, back ? show(rows) : undefined]; }
  return [405, {}];
}

/* ---------- Claude (makes something up in the right shape, takes a moment) ---------- */
function claude(b) {
  claudeCalls++;
  const s = JSON.stringify((((b.output_config || {}).format || {}).schema || {}).properties || {}), text = b.messages.map(m => typeof m.content === 'string' ? m.content : JSON.stringify(m.content)).join('\n');
  const L = [...text.matchAll(/^\[(\d+) [\d:]+\] (.*)$/gm)].map(m => ({ i: +m[1], s: m[2] })), pick = L.filter(x => x.s.length > 40);
  let out = { text: 'pretend' };
  // typed food ("2 eggs and toast"): the website's old way of asking wants a bare list
  if (/nutrition estimator/.test(String(b.system))) out = text.split(/,|\band\b/).map(x => x.trim()).filter(Boolean).map((x, i) => ({ name: x.replace(/^\d+\s*/, ''), qty_desc: (/^\d+/.exec(x) || ['1'])[0], kcal: 150 + 40 * i, protein_g: 9 + i, carbs_g: 12, fat_g: 6 }));
  if (s.includes('"keep"')) out = { title: 'Pretend notes', points: pick.slice(0, 5).map(x => ({ text: x.s.slice(0, 120), line: x.i })), homework: [{ text: 'עמוד 84, תרגילים 3 עד 6', date: '', line: (pick[0] || { i: 0 }).i }], tests: [], keep: pick.filter((x, i) => i % 3 === 0).map(x => ({ from: x.i, to: Math.min(L.length - 1, x.i + 2), weight: 1 + x.i % 3 })) };
  else if (s.includes('"questions"')) out = { title: 'Pretend test', minutes: 75, questions: [1, 2, 3].map(n => ({ points: 30, text: `Question ${n}: a body of mass $m=${n}\\,kg$ moves at $v=\\frac{${n}0}{3}$. Find its energy.`, solution: `$E=\\frac{1}{2}mv^2$, ${n * 10} points each.` })) };
  else if (s.includes('"kcal"')) out = { items: [{ name: 'Grilled chicken', qty: '1 breast', kcal: 280, protein_g: 45, carbs_g: 0, fat_g: 9 }, { name: 'Rice', qty: '1 cup', kcal: 205, protein_g: 4, carbs_g: 45, fat_g: 0 }, { name: 'Side salad', qty: 'a small bowl', kcal: 60, protein_g: 2, carbs_g: 8, fat_g: 2 }] };
  const t = JSON.stringify(out);
  return { id: 'msg_pretend', type: 'message', role: 'assistant', model: b.model, content: [{ type: 'text', text: t }], stop_reason: 'end_turn', usage: { input_tokens: Math.round(text.length / 1.8), output_tokens: Math.round(t.length / 3) } };
}

/* ---------- the website: files and the real api/ functions ---------- */
const TYPE = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css', '.json': 'application/json', '.webmanifest': 'application/json', '.png': 'image/png', '.svg': 'image/svg+xml', '.woff2': 'font/woff2' };
function file(q, res) {
  let p = decodeURIComponent(q.pathname); if (p.endsWith('/')) p += 'index.html';
  const f = path.join(ROOT, p); if (!f.startsWith(ROOT)) { res.writeHead(403); return res.end(); }
  fs.readFile(f, (e, d) => {
    if (e) { res.writeHead(404); return res.end('not found'); }
    const x = path.extname(f); if (['.html', '.js'].includes(x)) d = REAL.reduce((s, u) => s.split(u).join(HERE), d.toString()); // the pages talk to this server, not the real one
    res.writeHead(200, { 'Content-Type': TYPE[x] || 'application/octet-stream', 'Cache-Control': 'no-store' }); res.end(d);
  });
}
async function api(q, req, res, body) {
  const f = path.join(ROOT, 'api', q.pathname.replace('/api/', '').replace(/[^\w-]/g, '') + '.js');
  if (!fs.existsSync(f)) { res.writeHead(404); return res.end('no such function'); }
  delete require.cache[require.resolve(f)];
  Object.defineProperty(req, 'query', { value: Object.fromEntries(q.searchParams) }); Object.defineProperty(req, 'body', { value: body });
  res.status = c => { res.statusCode = c; return res; };
  res.json = o => { res.setHeader('Content-Type', 'application/json; charset=utf-8'); res.end(JSON.stringify(o)); return res; };
  res.send = t => { res.end(typeof t === 'string' ? t : JSON.stringify(t)); return res; };
  try { await require(f)(req, res); } catch (e) { console.error(q.pathname, e); if (!res.writableEnded) { res.statusCode = 500; res.end('crash'); } }
}

const server = http.createServer(async (req, res) => {
  const q = new URL(req.url, HERE); q.method = req.method;
  const chunks = []; for await (const c of req) chunks.push(c);
  let body; const raw = Buffer.concat(chunks).toString('utf8'); try { body = raw ? JSON.parse(raw) : undefined; } catch (e) { body = raw; }
  const reply = ([code, o], more) => { res.writeHead(code, Object.assign({ 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': '*', 'Access-Control-Allow-Methods': '*' }, more)); res.end(o === undefined ? '' : JSON.stringify(o)); };
  if (req.method === 'OPTIONS') return reply([204]);
  const bearer = String(req.headers.authorization || '').replace(/^Bearer /, ''), me = bearer === SERVICE ? SERVICE : tokens.get(bearer);
  if (process.env.LOUD) console.log(req.method, req.url.slice(0, 140));
  if (q.pathname === '/_db') { if (req.method === 'POST') { for (const [t, rows] of Object.entries(body)) DB[t] = (DB[t] || []).filter(r => !rows.some(x => x[KEYS[t]] === r[KEYS[t]])).concat(rows); return reply([200, { ok: true }]); } return reply([200, { users: [...users.values()], claudeCalls, ...DB }]); }
  if (q.pathname === '/_crash') { process.exit(0); }
  if (q.pathname.startsWith('/auth/v1')) return reply(auth(q, body || {}, me));
  if (q.pathname.startsWith('/rest/v1')) return reply(rest(q, body, me, req.headers));
  if (q.pathname === '/v1/messages' && process.env.CLAUDE_FAIL) return reply([Number(process.env.CLAUDE_FAIL), { type: 'error', error: { message: 'pretend trouble' } }]); // CLAUDE_FAIL=401: a key that stopped working
  if (q.pathname === '/v1/messages') { await new Promise(f => setTimeout(f, Number(process.env.CLAUDE_MS) || 1500)); return reply([200, claude(body)]); }
  if (q.pathname.startsWith('/api/')) return api(q, req, res, body);
  file(q, res);
});
if (require.main === module) server.listen(PORT, () => console.log('ready ' + HERE));
module.exports = { server, DB, users, SERVICE, HERE, PORT, calls: () => claudeCalls };
