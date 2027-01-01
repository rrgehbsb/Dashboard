// node tools/test-tape.js : checks api/tape.js and the food photos of api/food.js against the pretend server (tools/pretend.js). No network, no money.
process.env.PORT = process.env.PORT || '5191'; process.env.CLAUDE_MS = '5';
const P = require('./pretend.js'), T = require('../api/tape.js').parts, H = P.HERE;
let bad = 0, good = 0;
const ok = (what, x, got) => { if (x) good++; else { bad++; console.log('✗ ' + what, got === undefined ? '' : JSON.stringify(got).slice(0, 400)); } };
const post = async (path, body, headers) => { const r = await fetch(H + path, { method: 'POST', headers: Object.assign({ 'Content-Type': 'application/json' }, headers), body: JSON.stringify(body) }); const t = await r.text(); let j = null; try { j = JSON.parse(t); } catch (e) {} return { s: r.status, j, t }; };
const row = key => (P.DB.app_state.find(r => r.key === key) || {}).data;
const put = (key, data) => { const r = P.DB.app_state.find(x => x.key === key); if (r) r.data = data; else P.DB.app_state.push({ key, data }); };

// a made-up lesson: one sentence every 9 seconds
const SAY = ['טוב בוקר טוב, תשבו בבקשה', 'היום נלמד על כוח החיכוך', 'כוח החיכוך פועל תמיד נגד כיוון התנועה של הגוף', 'הנוסחה היא מקדם החיכוך כפול הכוח הנורמלי', 'בואו נפתור דוגמה, גוף במסה של שני קילוגרם על מישור', 'הכוח הנורמלי שווה למשקל רק כשהמישור אופקי', 'שימו לב, זו הטעות שכולם עושים במבחן', 'שקט שם מאחור', 'אז קיבלנו ארבעה ניוטון', 'לשיעור הבא עמוד שמונים וארבע תרגילים שלוש עד שש'];
const lesson = (id, subject, n) => ({ id, dk: id.slice(0, 10), start: 515, seconds: n * 9 + 5, subject, teacher: 'רוני', state: 'written', marks: [], levels: '', cut: [[0, 3]], heard: false, at: 1, gone: false });
const lines = n => Array.from({ length: n }, (_, i) => [i * 9, i * 9 + 8, SAY[i % SAY.length]]);

(async () => {
  await new Promise(f => P.server.listen(P.PORT, f));
  const err = console.error; console.error = () => {};

  /* the shape of the notes */
  const L = lines(300), l = lesson('2027-01-04-0835-x7k2', 'פיזיקה', 300); // 45 minutes
  let r = T.shape({ title: ' חיכוך ', points: [{ text: 'א', line: 2 }, { text: '', line: 3 }, { text: 'ב', line: 9999 }], homework: [{ text: 'עמוד 84', date: '2027-01-06', line: 9 }, { text: 'x', date: '2020-01-01', line: 1 }], tests: [{ text: '', date: 'soon', line: 5 }], keep: [{ from: 10, to: 60, weight: 3 }, { from: 50, to: 70, weight: 1 }, { from: 200, to: 190, weight: 3 }, { from: 250, to: 900, weight: 1 }] }, l, L);
  ok('title', r.notes.title === 'חיכוך'); ok('points', r.notes.points.length === 2 && r.notes.points[0].t === 18 && r.notes.points[1].t === undefined, r.notes.points);
  ok('homework day', r.notes.homework[0].dk === '2027-01-06' && r.notes.homework[1].dk === undefined, r.notes.homework); ok('test without a day', r.notes.tests.length === 1 && r.notes.tests[0].dk === undefined);
  ok('short version', JSON.stringify(r.cut) === '[[10,70]]', r.cut);
  const mins = c => c.reduce((s, [a, b]) => s + L[b][1] - L[a][0], 0) / 60;
  r = T.shape({ title: 'a', points: [], homework: [], tests: [], keep: Array.from({ length: 28 }, (_, i) => ({ from: i * 10, to: i * 10 + 7, weight: 1 + i % 3 })) }, Object.assign({}, l, { marks: [1000] }), L);
  ok('fits in about 10 minutes', mins(r.cut) > 7 && mins(r.cut) <= T.target(l.seconds) * 1.13 / 60, mins(r.cut));
  ok('what you marked is in it', r.cut.some(([a, b]) => L[a][0] <= 975 && L[b][1] >= 998), r.cut);
  ok('in order, never twice', r.cut.every((c, i) => c[0] <= c[1] && (!i || c[0] > r.cut[i - 1][1])));
  ok('nothing kept → the phone’s own choice stays', T.shape({ title: 'a', points: [], homework: [], tests: [], keep: [] }, l, L).cut.length === 0);
  const m = T.askNotes(Object.assign({}, l, { marks: [20] }), L, ['2027-01-06', 'nonsense']);
  ok('the mark is shown', m.includes('[2 0:18]') && m.indexOf('pressed “on the test”') > m.indexOf('[2 0:18]') && m.indexOf('pressed “on the test”') < m.indexOf('[3 0:27]'));
  ok('the next lesson', m.includes('Wednesday 6 January (2027-01-06).') && !m.includes('nonsense'), m.slice(0, 300));
  const x = T.testOf({ title: 'T', minutes: 90, questions: [{ points: 30, text: 'a', solution: 'b' }, { points: 30, text: 'a', solution: 'b' }, { points: 30, text: 'a', solution: 'b' }] }, 'פיזיקה', []);
  ok('100 points', x.questions.reduce((s, q) => s + q.points, 0) === 100, x.questions.map(q => q.points));

  /* the app */
  const sign = async (email, name) => { await post('/api/account', { action: 'signup', email, password: 'secret12', name }); const s = (await post('/auth/v1/token?grant_type=password', { email, password: 'secret12' })).j; return { uid: s.user.id, h: { Authorization: 'Bearer ' + s.access_token } }; };
  const A = await sign('a@test.local', 'A'), B = await sign('b@test.local', 'B'), id = l.id;
  put(A.uid + ':tape-2027-01', { [id]: l, '2027-01-05-0800-aaaa': lesson('2027-01-05-0800-aaaa', 'מתמטיקה', 200) }); put(A.uid + ':tape-text-' + id, { lines: L }); put(A.uid + ':tape-text-2027-01-05-0800-aaaa', { lines: lines(200) });
  ok('signed out', (await post('/api/tape', { do: 'notes', id })).s === 401);
  r = await post('/api/tape', { do: 'notes', id }, A.h); ok('not switched on', r.j.ok === false && r.j.why === 'allowed', r.j);
  put('ai:allowlist', { allowed: { [A.uid]: true, [B.uid]: true } });
  r = await post('/api/tape', { do: 'notes', id, next: ['2027-01-06'] }, A.h); ok('notes', r.j.ok && r.j.notes.points.length > 2 && r.j.cut.length > 1, r.j);
  ok('kept in the account', row(A.uid + ':tape-2027-01')[id].notes.title === 'Pretend notes' && row(A.uid + ':tape-2027-01')._pushAt > 0 && row(A.uid + ':tape-2027-01')['2027-01-05-0800-aaaa'].dk === '2027-01-05');
  const n = P.calls(); r = await post('/api/tape', { do: 'notes', id }, A.h); ok('the second time is free', r.j.ok && P.calls() === n);
  ok('someone else’s lesson', (await post('/api/tape', { do: 'notes', id }, B.h)).j.ok === false && P.calls() === n);
  r = await post('/api/tape', { do: 'spent' }, A.h); ok('what it cost', r.j.may && r.j.spent > 0 && r.j.spent < 0.2 && r.j.limit === 5, r.j);
  const purse = Object.values(row('ai:tape-spent')); ok('one entry a call', purse.length === 1 && purse[0].what === 'notes' && purse[0].usd > 0.01 && purse[0].usd < 0.15, purse);
  r = await post('/api/tape', { do: 'exam', subject: 'פיזיקה', lessons: [id, '2027-01-05-0800-aaaa', 'junk'] }, A.h); ok('a test', r.j.ok && r.j.exam.questions.length === 3 && row(A.uid + ':tape-exams')[r.j.exam.id].title === 'Pretend test' && r.j.exam.lessons.length === 2, r.j);
  put('ai:tape-spent', { a: { usd: 4.99 } }); const c2 = P.calls();
  r = await post('/api/tape', { do: 'notes', id: '2027-01-05-0800-aaaa' }, A.h); ok('the last cent', r.j.ok === true || r.j.why === 'budget', r.j);
  put('ai:tape-spent', { a: { usd: 5 } }); r = await post('/api/tape', { do: 'exam', subject: 'פיזיקה', lessons: [id] }, A.h); ok('money used up', r.j.why === 'budget' && P.calls() <= c2 + 1, r.j);
  ok('nothing was charged for that', Math.abs(Object.values(row('ai:tape-spent')).reduce((s, v) => s + v.usd, 0) - 5) < 0.02, row('ai:tape-spent'));
  put('ai:tape-spent', { a: { usd: 4.2 } }); put(A.uid + ':tape-text-2027-01-05-0800-aaaa', { lines: lines(200) }); const M = row(A.uid + ':tape-2027-01'); delete M['2027-01-05-0800-aaaa'].notes;
  r = await post('/api/tape', { do: 'notes', id: '2027-01-05-0800-aaaa' }, A.h); ok('on the last dollar the small one reads', r.j.ok && Object.values(row('ai:tape-spent')).some(v => v.usd > 0 && v.usd < 0.01), row('ai:tape-spent'));

  /* your own Claude */
  const K = 'ab'.repeat(24), rpc = (method, params, h, key) => post('/api/tape?k=' + (key || K), { jsonrpc: '2.0', id: 7, method, params }, h);
  put(A.uid + ':settings', { claudeKey: K, name: 'A' }); put(B.uid + ':settings', { claudeKey: 'cd'.repeat(24) });
  r = await rpc('initialize', { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: {} }); ok('hello (older)', r.j.result.protocolVersion === '2025-06-18' && r.j.result.instructions.includes('find_lessons') && !r.j.result.resultType, r.j);
  r = await post('/api/tape?k=' + K, { jsonrpc: '2.0', method: 'notifications/initialized' }); ok('a note', r.s === 202 && !r.t);
  r = await rpc('tools/list', {}); ok('tools', r.j.result.tools.length === 6 && r.j.result.tools.every(t => t.inputSchema.type === 'object' && t.annotations), r.j);
  const meta = { _meta: { 'io.modelcontextprotocol/protocolVersion': '2026-07-28' } }, mh = (me, name) => Object.assign({ 'MCP-Protocol-Version': '2026-07-28', 'Mcp-Method': me }, name ? { 'Mcp-Name': name } : {});
  r = await rpc('server/discover', meta, mh('server/discover')); ok('hello (newest)', r.j.result.resultType === 'complete' && r.j.result.supportedVersions[0] === '2026-07-28', r.j);
  r = await rpc('tools/call', Object.assign({ name: 'school', arguments: {} }, meta), mh('tools/call', 'school')); ok('newest call', r.s === 200 && r.j.result.resultType === 'complete' && !r.j.result.isError, r.j);
  ok('headers must match', (await rpc('tools/list', meta, mh('tools/call'))).j.error.code === -32020);
  r = await rpc('tools/list', { _meta: { 'io.modelcontextprotocol/protocolVersion': '2099-01-01' } }); ok('a version from the future', r.s === 400 && r.j.error.code === -32022, r.j);
  ok('unknown method', (await rpc('nope', meta, mh('nope'))).s === 404);
  ok('a wrong link', (await rpc('tools/list', {}, {}, 'ef'.repeat(24))).s === 401); ok('a silly link', (await rpc('tools/list', {}, {}, '1%27%20or%20')).s === 401);
  ok('from another website', (await rpc('tools/list', {}, { Origin: 'https://evil.example' })).s === 403); ok('opened in a browser', (await fetch(H + '/api/tape?k=' + K)).status === 405);
  const call = async (name, a, key) => (await rpc('tools/call', { name, arguments: a }, {}, key)).j.result, say = async (name, a, key) => (await call(name, a, key)).content[0].text;
  put(A.uid + ':school', { 'dashboard:school:v1:subjects': [{ id: 's1', name: 'Physics' }], 'dashboard:school:v1:tests': [{ id: 't1', subjectId: 's1', name: 'Physics test', testDate: '2099-01-01' }], 'dashboard:school:v1:assignments': [{ id: 'h', subjectId: 's1', title: 'page 84', dueDate: '2099-01-01', status: 'Not started' }, { id: 'h2', title: 'old', dueDate: '2099-01-01', status: 'Done' }] });
  let t = await say('school', {}); ok('school', t.includes('Physics: Physics test') && t.includes('page 84') && !t.includes('old'), t);
  t = await say('find_lessons', { from: '2027-01-01', to: '2027-01-31' }); ok('find', t.split('\n').length === 2 && t.startsWith('2027-01-05'), t);
  ok('by subject', (await say('find_lessons', { from: '2027-01-01', to: '2027-01-31', subject: 'physics' })).split('\n').length === 1);
  t = await say('find_lessons', { from: '2027-01-01', to: '2027-01-31', words: 'חיכוך' }); ok('by words', t.includes('[2 0:18]') && t.includes('כוח החיכוך'), t);
  t = await say('read_lessons', { ids: [id] }); ok('read short', t.includes('What to remember') && t.includes('[…]') && t.length < 12000, t.length);
  t = await say('read_lessons', { ids: [id], whole: true }); ok('read whole', t.includes('[299 44:51]'), t.slice(-200));
  t = await say('save_notes', { id, title: 'כוח החיכוך', points: [{ text: 'החיכוך נגד התנועה', line: 2 }], homework: [{ text: 'עמוד 84', date: '2027-01-06' }], keep: [{ from: 1, to: 9 }] }); ok('save notes', t.startsWith('Saved') && row(A.uid + ':tape-2027-01')[id].notes.title === 'כוח החיכוך' && row(A.uid + ':tape-2027-01')[id].cut[0][1] === 9, t);
  t = await say('save_test', { subject: 'Physics', title: 'חיכוך', minutes: 60, questions: [{ points: 100, text: 'שאלה', solution: 'פתרון' }] }); ok('save test', t.startsWith('Saved') && Object.values(row(A.uid + ':tape-exams')).some(e => e.subject === 'פיזיקה' && e.title === 'חיכוך'), t);
  t = await say('read_tests', {}); ok('tests', t.includes('חיכוך'), t); ok('one test', (await say('read_tests', { id: t.split(' ')[0] })).includes('Solution:'));
  ok('only your own lessons', (await say('find_lessons', { from: '2027-01-01', to: '2027-01-31' }, 'cd'.repeat(24))).startsWith('No recorded') && (await call('read_lessons', { ids: [id] }, 'cd'.repeat(24))).isError);
  ok('junk ids', (await call('read_lessons', { ids: ['../x', id + '"),key=eq.x'] })).isError && (await call('save_notes', { id: 'x', title: 'a', points: [], keep: [] })).isError);
  ok('no such tool', (await rpc('tools/call', { name: 'constructor', arguments: {} })).j.error.code === -32602);

  /* Tank's food: a photo of the plate, and typed food (api/food.js) */
  const JPG = Buffer.from('x'.repeat(300)).toString('base64'), C = await sign('c@test.local', 'C'), tok = u => u.h.Authorization.slice(7), food = b => post('/api/food', b);
  put('ai:tape-spent', { a: { usd: 1 } }); let c3 = P.calls();
  ok('photo: signed out', (await food({ image: JPG, token: 'nope' })).j.error === 'auth'); ok('photo: not switched on', (await food({ image: JPG, token: tok(C) })).j.error === 'not-allowed');
  ok('photo: too big, or not a photo', (await food({ image: 'A'.repeat(4000001), token: tok(A) })).j.error === 'empty' && (await food({ image: '<svg>'.repeat(60), token: tok(A) })).j.error === 'empty' && P.calls() === c3);
  r = await food({ image: JPG, token: tok(A) }); ok('photo', r.j.ok && r.j.items.length === 3 && r.j.items[0].kcal === 280 && r.j.items[0].qty_desc === '1 breast' && P.calls() === c3 + 1, r.j);
  ok('photo: from the same money', Object.values(row('ai:tape-spent')).some(v => v.what === 'tank-photo' && v.usd > 0 && v.usd < 0.09), row('ai:tape-spent'));
  put('ai:tape-spent', { a: { usd: 5 } }); c3 = P.calls(); ok('photo: money used up', (await food({ image: JPG, token: tok(A) })).j.error === 'budget' && P.calls() === c3);
  r = await food({ text: '2 eggs and toast', token: tok(A) }); ok('typed food', r.j.ok && r.j.items.length === 2 && r.j.items[0].qty_desc === '2', r.j); ok('typed food: signed out', (await food({ text: 'egg' })).j.error === 'auth');
  /* the private link answers Claude and Grok, and no other website */
  const knock = async o => (await fetch(H + '/api/tape?k=' + '0'.repeat(48), { method: 'POST', headers: { 'Content-Type': 'application/json', Origin: o }, body: '{"jsonrpc":"2.0","id":1,"method":"ping"}' })).status;
  ok('link: Claude and Grok', await knock('https://claude.ai') === 401 && await knock('https://grok.com') === 401 && await knock('https://api.x.ai') === 401); // 401: let in, but not a real key
  ok('link: nobody else', await knock('https://evil.com') === 403 && await knock('https://grok.com.evil.com') === 403 && await knock('https://notx.ai') === 403);
  /* the key stopped working: nothing is charged, and only the owner hears the details */
  put('ai:tape-spent', { a: { usd: 1 } }); process.env.CLAUDE_FAIL = '401';
  r = await T.pay({ uid: A.uid, owner: true }, 'notes', 0.1, bill => T.claude({ model: T.BEST, system: 's', text: 't', schema: {}, max: 100, effort: 'low', until: Date.now() + 20000, bill })).catch(e => e);
  ok('broken key', /key for Claude/.test(r.message) && /401/.test(r.detail), { m: r.message, d: r.detail });
  ok('broken key costs nothing', Object.values(row('ai:tape-spent')).reduce((x, v) => x + (v.usd || 0), 0) === 1, row('ai:tape-spent'));
  delete process.env.CLAUDE_FAIL;
  console.error = err;
  console.log(`${good} passed, ${bad} failed`); process.exit(bad ? 1 : 0);
})().catch(e => { console.log('crash', e); process.exit(1); });
