// Run: deno test tests/drive-sync.test.ts
import { assert, assertEquals, assertMatch } from 'jsr:@std/assert@1';
import { alreadyInWeb, classifyFiles, createHandler, type DriveFile, isSingle, missingParts, normalizeTitle, parseStoryFolder, storyFinished, thaiDay } from '../supabase/functions/drive-sync/index.ts';

const file = (name: string, folder?: string): DriveFile => ({
  id: 'f' + Math.abs([...name].reduce((h, c) => (h * 31 + c.charCodeAt(0)) | 0, 7)).toString(36).padEnd(12, 'x'),
  name, folder, mimeType: /\.mp4$/.test(name) ? 'video/mp4' : /\.png$/.test(name) ? 'image/png' : /\.gdoc$/.test(name) ? 'application/vnd.google-apps.document' : /\.txt$/.test(name) ? 'text/plain' : 'application/octet-stream',
});

// File layouts copied from the real "1.การ์ตูนเรื่องสั้น AI" folders (names only).
const LAYOUTS: Record<string, DriveFile[]> = {
  '12.ห้ามดับตะเกียงที่ท่าน้ำ': ['ห้ามดับตะเกียงที่ท่าน้ำ_ตอนที่1.mp4', 'ห้ามดับตะเกียงที่ท่าน้ำ_ตอนที่2.mp4', 'ห้ามดับตะเกียงที่ท่าน้ำ_ตอนที่3.mp4',
    'ห้ามดับตะเกียงที่ท่าน้ำ_รวม3ตอนจบ_แนวนอน.mp4', 'ปก_ห้ามดับตะเกียงที่ท่าน้ำ_YouTube.png', 'ปกแนวตั้ง_ห้ามดับตะเกียงที่ท่าน้ำ_ตอนที่1.png',
    'ปกแนวตั้ง_ห้ามดับตะเกียงที่ท่าน้ำ_ตอนที่2.png', 'ปกแนวตั้ง_ห้ามดับตะเกียงที่ท่าน้ำ_ตอนที่3.png'].map(n => file(n)),
  '11.ห้ามไขลานย้อนเวลา': [file('คำโพส Facebook และ YouTube - ห้ามไขลานย้อนเวลา.gdoc'),
    ...['ห้ามไขลานย้อนเวลา_ตอนที่1.mp4', 'ห้ามไขลานย้อนเวลา_ตอนที่2.mp4', 'ห้ามไขลานย้อนเวลา_ตอนที่3.mp4', 'ห้ามไขลานย้อนเวลา_รวม3ตอนจบ_แนวนอน.mp4'].map(n => file(n, 'Render')),
    ...['ปกแนวตั้ง_ห้ามไขลานย้อนเวลา_ตอนที่1.png', 'ปกแนวตั้ง_ห้ามไขลานย้อนเวลา_ตอนที่2.png', 'ปกแนวตั้ง_ห้ามไขลานย้อนเวลา_ตอนที่3.png', 'ปก_ห้ามไขลานย้อนเวลา_YouTube.png'].map(n => file(n, 'ปก'))],
  '9.ไรเดอร์กะดึก': [...['ไรเดอร์กะดึก ตอนที่ 1.mp4', 'ไรเดอร์กะดึก ตอนที่ 2.mp4', 'ไรเดอร์กะดึก ตอนที่ 3.mp4', 'ไรเดอร์กะดึก รวมตอนที่ 1-3.mp4'].map(n => file(n)),
    ...['ไรเดอร์กะดึก_EP1_9x16.mp4', 'ไรเดอร์กะดึก_EP2_9x16.mp4', 'ไรเดอร์กะดึก_EP3_9x16.mp4'].map(n => file(n, 'original')),
    ...['ปก_ไรเดอร์กะดึก_YouTube.png', 'ปกแนวตั้ง_ไรเดอร์กะดึก_ตอนที่1.png', 'ปกแนวตั้ง_ไรเดอร์กะดึก_ตอนที่2.png', 'ปกแนวตั้ง_ไรเดอร์กะดึก_ตอนที่3.png'].map(n => file(n, 'ปก'))],
  '8.รถตู้เที่ยวสุดท้าย': [...['รถตู้ ตอนที่ 1.mp4', 'รถตู้ ตอนที่ 2.mp4', 'รถตู้ ตอนที่ 3.mp4', 'รถตู้ ตอนที่1-3.mp4'].map(n => file(n, 'Render')),
    ...['ปก_รถตู้เที่ยวสุดท้าย_YouTube.png', 'ปกแนวตั้ง_รถตู้เที่ยวสุดท้าย_ตอนที่1.png', 'ปกแนวตั้ง_รถตู้เที่ยวสุดท้าย_ตอนที่2.png', 'ปกแนวตั้ง_รถตู้เที่ยวสุดท้าย_ตอนที่3.png'].map(n => file(n, 'ปก'))],
  '10.ศพที่ 13': [file('ศพที่ 13 สมบูรณ์.mp4'), file('ปกศพที่ 13.png')],
  '13.ซานตาคลอสตัวจริงไม่เคยมีกวางเรนเดียร์': ['ซานตาคลอสตัวจริงไม่เคยมีกวางเรนเดียร์_แนวนอน.mp4', 'ซานตาคลอสตัวจริงไม่เคยมีกวางเรนเดียร์_แนวตั้ง.mp4',
    'ปก_ซานตาคลอสตัวจริงไม่เคยมีกวางเรนเดียร์_YouTube.png', 'ปกแนวตั้ง_ซานตาคลอสตัวจริงไม่เคยมีกวางเรนเดียร์.png',
    'แชปเตอร์ YouTube - ซานตาคลอสตัวจริงไม่เคยมีกวางเรนเดียร์.txt'].map(n => file(n)),
  '4.ห้ามไลฟ์สดในห้อง13': ['ห้ามไลฟ์สดในห้อง13_ตอนที่1.mp4', 'ห้ามไลฟ์สดในห้อง13_ตอนที่2.mp4', 'ห้ามไลฟ์สดในห้อง13_ตอนที่3.mp4', 'ห้ามไลฟ์สดในห้อง13_รวม3ตอน_แนวนอน.mp4',
    'ห้ามไลฟ์สดในห้อง13 ตอนที่1-3 Youtube.mp4', 'ทดสอบการเดิน.mp4', 'ตัวละคร_ห้ามไลฟ์สดในห้อง13.jpg', 'ปก_ห้ามไลฟ์สดในห้อง13_YouTube.png',
    'ปกแนวตั้ง_ห้ามไลฟ์สดในห้อง13_ตอนที่1.png', 'ปกแนวตั้ง_ห้ามไลฟ์สดในห้อง13_ตอนที่2.png', 'ปกแนวตั้ง_ห้ามไลฟ์สดในห้อง13_ตอนที่3.png'].map(n => file(n)),
};

Deno.test('story folder names', () => {
  assertEquals(parseStoryFolder('12.ห้ามดับตะเกียงที่ท่าน้ำ'), { number: 12, title: 'ห้ามดับตะเกียงที่ท่าน้ำ' });
  assertEquals(parseStoryFolder('10.ศพที่ 13'), { number: 10, title: 'ศพที่ 13' });
  assertEquals(parseStoryFolder('0.ลงแล้ว'), null);
  assertEquals(parseStoryFolder('Render'), null);
});

Deno.test('every real folder layout is recognised', () => {
  for (const name of ['12.ห้ามดับตะเกียงที่ท่าน้ำ', '11.ห้ามไขลานย้อนเวลา', '9.ไรเดอร์กะดึก', '8.รถตู้เที่ยวสุดท้าย', '4.ห้ามไลฟ์สดในห้อง13']) {
    assertEquals(missingParts(classifyFiles(LAYOUTS[name])), [], name);
  }
  // One long clip and one cover: a one-part story still missing its horizontal clip and YouTube cover.
  assert(isSingle(classifyFiles(LAYOUTS['10.ศพที่ 13'])));
  assertEquals(missingParts(classifyFiles(LAYOUTS['10.ศพที่ 13'])), ['คลิปแนวนอน', 'ปก YouTube']);
  const santa = classifyFiles(LAYOUTS['13.ซานตาคลอสตัวจริงไม่เคยมีกวางเรนเดียร์']);
  assert(isSingle(santa));
  assertEquals(missingParts(santa), []);
  assertEquals([santa.single!.name, santa.singleCover!.name, santa.horizontal!.name, santa.youtubeCover!.name, santa.notes.length], ['ซานตาคลอสตัวจริงไม่เคยมีกวางเรนเดียร์_แนวตั้ง.mp4',
    'ปกแนวตั้ง_ซานตาคลอสตัวจริงไม่เคยมีกวางเรนเดียร์.png', 'ซานตาคลอสตัวจริงไม่เคยมีกวางเรนเดียร์_แนวนอน.mp4', 'ปก_ซานตาคลอสตัวจริงไม่เคยมีกวางเรนเดียร์_YouTube.png', 1]);
  const rider = classifyFiles(LAYOUTS['9.ไรเดอร์กะดึก']);
  assertEquals(rider.episodes[1].name, 'ไรเดอร์กะดึก ตอนที่ 1.mp4', 'finished clip beats the raw "original" render');
  assertEquals(rider.horizontal!.name, 'ไรเดอร์กะดึก รวมตอนที่ 1-3.mp4');
  const live = classifyFiles(LAYOUTS['4.ห้ามไลฟ์สดในห้อง13']);
  assertEquals(live.episodes[3].name, 'ห้ามไลฟ์สดในห้อง13_ตอนที่3.mp4', '"ห้อง13" is not episode 3 of a compilation');
  assertEquals(classifyFiles(LAYOUTS['11.ห้ามไขลานย้อนเวลา']).notes.length, 1, 'caption doc picked up');
  const partial = LAYOUTS['12.ห้ามดับตะเกียงที่ท่าน้ำ'].filter(f => !/ตอนที่2\.png|รวม/.test(f.name));
  assertEquals(missingParts(classifyFiles(partial)), ['คลิปรวมแนวนอน', 'ปกตอนที่ 2']);
});

Deno.test('existing stories are matched by title despite emoji, spaces and "AI"', () => {
  const titles = ['🎦AI  ไรเดอร์กะดึก ตอนที่ 1', '🎥 ศพที่ 13', '🎦รถตู้เที่ยวสุดท้าย ตอนที่ 3'];
  assert(alreadyInWeb('ไรเดอร์กะดึก', titles));
  assert(alreadyInWeb('รถตู้เที่ยวสุดท้าย', titles));
  assert(alreadyInWeb('ศพที่ 13', titles));
  assert(!alreadyInWeb('ห้ามดับตะเกียงที่ท่าน้ำ', titles));
  assertEquals(normalizeTitle('🎦 ห้าม, ไขลาน!'), 'ห้ามไขลาน');
});

// ---- Handler with a fake Google and a fake database ----------------------------
async function serviceAccount() {
  const pair = await crypto.subtle.generateKey({ name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' }, true, ['sign', 'verify']);
  const der = new Uint8Array(await crypto.subtle.exportKey('pkcs8', pair.privateKey));
  const pem = '-----BEGIN PRIVATE KEY-----\n' + btoa(String.fromCharCode(...der)).replace(/(.{64})/g, '$1\n') + '\n-----END PRIVATE KEY-----\n';
  return { json: JSON.stringify({ type: 'service_account', client_email: 'teamflow@test.iam.gserviceaccount.com', private_key: pem, token_uri: 'https://oauth2.googleapis.com/token' }), publicKey: pair.publicKey };
}

type Row = Record<string, any>;
function world(publicKey: CryptoKey, folders: Record<string, DriveFile[]>, shortFolders: Record<string, DriveFile[]> | null = {}) {
  const db: Record<string, Row[]> = { drive_sync_runs: [], drive_imports: [], contents: [{ id: 'old', title: '🎦AI  ไรเดอร์กะดึก ตอนที่ 1', studio_id: 'enil' }] };
  const drive = new Map<string, DriveFile[]>(); // parent id -> children
  const ids = new Map<string, string>();
  const idOf = (path: string) => { if (!ids.has(path)) ids.set(path, 'id' + String(ids.size).padStart(12, '0')); return ids.get(path)!; };
  const root = idOf('root');
  drive.set(root, []);
  for (const [name, files] of Object.entries(folders)) {
    const fid = idOf(name);
    drive.get(root)!.push({ id: fid, name, mimeType: 'application/vnd.google-apps.folder' });
    const top: DriveFile[] = [];
    for (const f of files) {
      if (f.folder) {
        const sid = idOf(name + '/' + f.folder);
        if (!top.some(t => t.id === sid)) { top.push({ id: sid, name: f.folder, mimeType: 'application/vnd.google-apps.folder' }); drive.set(sid, []); }
        drive.get(sid)!.push({ ...f, folder: undefined, id: idOf(name + '/' + f.folder + '/' + f.name) });
      } else top.push({ ...f, id: idOf(name + '/' + f.name) });
    }
    drive.set(fid, top);
  }
  drive.get(root)!.push({ id: idOf('0'), name: '0.ลงแล้ว', mimeType: 'application/vnd.google-apps.folder' });
  drive.set(idOf('0'), []);
  const short = idOf('short'), shortPosted = idOf('short/posted');
  drive.set(short, [{ id: shortPosted, name: 'ลงเเล้ว', mimeType: 'application/vnd.google-apps.folder' }]);
  drive.set(shortPosted, []);
  for (const name of Object.keys(shortFolders || {})) { drive.get(short)!.push({ id: idOf('short/' + name), name, mimeType: 'application/vnd.google-apps.folder' }); drive.set(idOf('short/' + name), []); }
  const calls: string[] = [];
  let driveStatus = 200, moveStatus = 200;
  const moves: string[] = [];
  let nextRun = 1;
  const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
  const filter = (rows: Row[], params: URLSearchParams) => rows.filter(r => [...params].every(([k, v]) => {
    if (['select', 'order', 'limit', 'on_conflict'].includes(k)) return true;
    const [op, val] = [v.slice(0, v.indexOf('.')), v.slice(v.indexOf('.') + 1)];
    return op === 'eq' ? String(r[k]) === decodeURIComponent(val) : op === 'lt' ? String(r[k]) < val : true;
  }));
  const fetch = (async (input: string | URL | Request, init: RequestInit = {}) => {
    const url = new URL(String(input instanceof Request ? input.url : input));
    calls.push(url.host + url.pathname);
    if (url.href === 'https://oauth2.googleapis.com/token') {
      const assertion = new URLSearchParams(String(init.body)).get('assertion')!;
      const [h, p, s] = assertion.split('.');
      const sig = Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), c => c.charCodeAt(0));
      const ok = await crypto.subtle.verify('RSASSA-PKCS1-v1_5', publicKey, sig, new TextEncoder().encode(h + '.' + p));
      const claims = JSON.parse(atob(p.replace(/-/g, '+').replace(/_/g, '/')));
      if (!ok || claims.scope !== 'https://www.googleapis.com/auth/drive') return json({ error: 'invalid_grant' }, 400);
      return json({ access_token: 'drive-token' });
    }
    if (url.host === 'www.googleapis.com') {
      if ((init.headers as Record<string, string>).Authorization !== 'Bearer drive-token') return json({}, 401);
      if (driveStatus !== 200) return json({}, driveStatus);
      if (init.method === 'PATCH') {
        moves.push(url.pathname.split('/').pop() + ' ' + url.searchParams.get('addParents') + ' ' + url.searchParams.get('removeParents'));
        if (moveStatus !== 200) return json({}, moveStatus);
        const id = url.pathname.split('/').pop()!, from = drive.get(url.searchParams.get('removeParents')!)!;
        const f = from.find(x => x.id === id)!;
        from.splice(from.indexOf(f), 1); drive.get(url.searchParams.get('addParents')!)!.push(f);
        return json({ id });
      }
      if (url.searchParams.get('alt') === 'media') return new Response('00:00 เปิดเรื่อง\n01:30 ซานต้าตัวจริง');
      if (url.pathname.endsWith('/export')) return new Response('คำโพส Facebook: ห้ามเปิดประตู <script>\nYouTube: 00:00 ตอนที่ 1');
      const q = url.searchParams.get('q')!;
      // Like Drive: "contains" also returns other names; the real folder has a trailing space.
      if (q.startsWith("name contains '1.การ์ตูนเรื่องสั้น AI'")) return json({ files: [
        { id: root, name: '1.การ์ตูนเรื่องสั้น AI ', mimeType: 'application/vnd.google-apps.folder' },
        { id: 'idbackup000000', name: '1.การ์ตูนเรื่องสั้น AI (สำรอง)', mimeType: 'application/vnd.google-apps.folder' }] });
      if (q.startsWith("name contains '2.หนังสั้น'")) return json({ files: shortFolders ? [{ id: short, name: '2.หนังสั้น ทำเอง', mimeType: 'application/vnd.google-apps.folder' }] : [] });
      const parent = q.match(/^'([^']+)' in parents/)![1];
      return json({ files: drive.get(parent) || [] });
    }
    // Fake PostgREST
    const table = url.pathname.replace('/rest/v1/', '');
    const method = init.method || 'GET', body = init.body ? JSON.parse(String(init.body)) : null;
    const prefer = (init.headers as Record<string, string>)?.Prefer || '';
    const rows = db[table];
    if (method === 'GET') {
      let out = filter(rows, url.searchParams);
      if (url.searchParams.get('order')?.endsWith('.desc')) out = [...out].reverse();
      return json(out.slice(0, Number(url.searchParams.get('limit') || 1e9)));
    }
    if (method === 'POST') {
      const list = Array.isArray(body) ? body : [body];
      const added: Row[] = [];
      for (const r of list) {
        if (table === 'drive_imports' && rows.some(x => x.folder_id === r.folder_id)) continue;
        if (table === 'drive_sync_runs') r.id = nextRun++;
        rows.push({ ...r }); added.push(r);
      }
      return prefer.includes('return=representation') ? json(added, 201) : new Response(null, { status: 201 });
    }
    if (method === 'PATCH') {
      const hit = filter(rows, url.searchParams);
      hit.forEach(r => Object.assign(r, body));
      return prefer.includes('return=representation') ? json(hit) : new Response(null, { status: 204 });
    }
    if (method === 'DELETE') { const gone = new Set(filter(rows, url.searchParams)); db[table] = rows.filter(r => !gone.has(r)); return new Response(null, { status: 204 }); }
    return json({}, 405);
  }) as typeof globalThis.fetch;
  return { db, fetch, calls, moves, drive, root, posted: idOf('0'), short, shortPosted, setDriveStatus: (s: number) => { driveStatus = s; }, setMoveStatus: (s: number) => { moveStatus = s; } };
}

Deno.test('sync creates the four stories once, skips existing and incomplete folders', async () => {
  const sa = await serviceAccount();
  const w = world(sa.publicKey, {
    '9.ไรเดอร์กะดึก': LAYOUTS['9.ไรเดอร์กะดึก'], '10.ศพที่ 13': LAYOUTS['10.ศพที่ 13'],
    '11.ห้ามไขลานย้อนเวลา': LAYOUTS['11.ห้ามไขลานย้อนเวลา'], '12.ห้ามดับตะเกียงที่ท่าน้ำ': LAYOUTS['12.ห้ามดับตะเกียงที่ท่าน้ำ'] });
  let now = Date.parse('2026-12-02T10:00:00Z');
  const env: Record<string, string> = { SUPABASE_URL: 'https://db.test', SUPABASE_SERVICE_ROLE_KEY: 'service', GOOGLE_SERVICE_ACCOUNT_JSON: sa.json };
  const handler = createHandler({ env: n => env[n], fetch: w.fetch, now: () => now });
  const call = (headers: Record<string, string> = {}) => handler(new Request('https://fn.test', { method: 'POST', headers, body: JSON.stringify({ action: 'sync' }) }));

  const first = await (await call()).json();
  assertEquals(first.ok, true);
  assertEquals(first.imported, 2);
  assertEquals(first.results, [
    { folder: '9.ไรเดอร์กะดึก', state: 'already_in_web' },
    { folder: '10.ศพที่ 13', state: 'incomplete', missing: ['คลิปแนวนอน', 'ปก YouTube'] },
    { folder: '11.ห้ามไขลานย้อนเวลา', state: 'imported' },
    { folder: '12.ห้ามดับตะเกียงที่ท่าน้ำ', state: 'imported' },
  ]);
  const created = w.db.contents.filter(c => c.id !== 'old');
  assertEquals(created.map(c => c.title).slice(4), ['🎦 ห้ามดับตะเกียงที่ท่าน้ำ ตอนที่ 1', '🎦 ห้ามดับตะเกียงที่ท่าน้ำ ตอนที่ 2', '🎦 ห้ามดับตะเกียงที่ท่าน้ำ ตอนที่ 3', '🎦 ห้ามดับตะเกียงที่ท่าน้ำ ตอนที่ 1-3 แนวนอน']);
  for (const c of created) {
    assertEquals([c.status, c.studio_id, c.assigned_to, c.post_date], ['ready', 'enil', '', null]);
    assertMatch(c.content, /href="https:\/\/drive\.google\.com\//);
  }
  assert(created[0].content.includes('ห้ามไขลานย้อนเวลา_ตอนที่1.mp4') && created[0].content.includes('ปกแนวตั้ง_ห้ามไขลานย้อนเวลา_ตอนที่1.png'));
  assert(created[3].content.includes('รวม3ตอนจบ_แนวนอน.mp4') && created[3].content.includes('ปก_ห้ามไขลานย้อนเวลา_YouTube.png'));
  assert(created[0].content.includes('คำโพส Facebook: ห้ามเปิดประตู &lt;script&gt;'), 'caption doc text included and escaped');
  assert(!created[4].content.includes('คำโพส'), 'no caption doc in folder 12');
  assertEquals(new Set(created.map(c => c.id)).size, 8);
  assertEquals(w.db.drive_imports.map(i => [i.series_title, i.status, (i.content_ids ?? []).length]),
    [['ไรเดอร์กะดึก', 'already_in_web', 0], ['ห้ามไขลานย้อนเวลา', 'imported', 4], ['ห้ามดับตะเกียงที่ท่าน้ำ', 'imported', 4]]);
  const run = w.db.drive_sync_runs[0];
  assertEquals([run.ok, run.imported_count, run.error], [true, 2, null]);

  // Within a minute: cooldown, nothing re-read.
  const before = w.calls.length;
  assertEquals((await (await call()).json()).skipped, true);
  assertEquals(w.calls.filter(c => c.startsWith('www.googleapis')).length, w.calls.slice(0, before).filter(c => c.startsWith('www.googleapis')).length);

  // A single long clip the team added by hand: remembered as already in the web, not "incomplete" forever.
  w.db.contents.push({ id: 'manual', title: '🎥 ศพที่ 13', studio_id: 'enil' });
  now += 3600000;
  const third = await (await call()).json();
  assertEquals(third.results, [{ folder: '10.ศพที่ 13', state: 'already_in_web' }]);
  w.db.contents.pop();

  // Next hour, even after the team renames the stories: nothing is created again.
  w.db.contents.forEach(c => { c.title = 'ชื่อใหม่ ' + c.id; });
  now += 3600000;
  const again = await (await call()).json();
  assertEquals(again.imported, 0);
  assertEquals(w.db.contents.length, 9);
  assertEquals(again.results, []);
});

Deno.test('a one-part story fills the task made from the idea board and adds the horizontal task', async () => {
  const sa = await serviceAccount();
  const SANTA = '13.ซานตาคลอสตัวจริงไม่เคยมีกวางเรนเดียร์';
  const w = world(sa.publicKey, { [SANTA]: LAYOUTS[SANTA].filter(f => !/YouTube\.png/.test(f.name)) });
  const prefix = '<!--teamflow-queue:v1 3 1764900000000 ready-->';
  w.db.contents.push({ id: 'xmas', title: '🎦 ซานตาคลอสตัวจริงไม่เคยมีกวางเรนเดียร์ แนวตั้ง', content: prefix + '<p>คลิปพิเศษวันคริสต์มาส</p>',
    status: 'posted', post_date: '2026-12-25', studio_id: 'enil', updated_at: '2026-12-01T00:00:00.000Z' });
  let now = Date.parse('2026-12-04T10:00:00Z');
  const env: Record<string, string> = { SUPABASE_URL: 'https://db.test', SUPABASE_SERVICE_ROLE_KEY: 'service', GOOGLE_SERVICE_ACCOUNT_JSON: sa.json };
  const handler = createHandler({ env: n => env[n], fetch: w.fetch, now: () => now });
  const call = async () => await (await handler(new Request('https://fn.test', { method: 'POST', body: JSON.stringify({ action: 'sync' }) }))).json();

  // Files not finished yet: waits, and is NOT written off as "already in the web" because of the task's name.
  assertEquals((await call()).results, [{ folder: SANTA, state: 'incomplete', missing: ['ปก YouTube'] }]);
  assertEquals(w.db.drive_imports.length, 0);

  // Upload finished.
  const w2 = world(sa.publicKey, { [SANTA]: LAYOUTS[SANTA] });
  w2.db.contents.push(w.db.contents.find(c => c.id === 'xmas')!);
  const h2 = createHandler({ env: n => env[n], fetch: w2.fetch, now: () => now });
  const call2 = async () => await (await h2(new Request('https://fn.test', { method: 'POST', body: JSON.stringify({ action: 'sync' }) }))).json();
  assertEquals((await call2()).results, [{ folder: SANTA, state: 'imported' }]);
  const xmas = w2.db.contents.find(c => c.id === 'xmas')!;
  assertEquals([xmas.title, xmas.status, xmas.post_date], ['🎦 ซานตาคลอสตัวจริงไม่เคยมีกวางเรนเดียร์ แนวตั้ง', 'posted', '2026-12-25']);
  assert(xmas.content.startsWith(prefix + '<p>คลิปพิเศษวันคริสต์มาส</p>'), 'old text and board position kept');
  assert(xmas.content.includes('_แนวตั้ง.mp4') && xmas.content.includes('ปกแนวตั้ง_ซานตาคลอส'), 'vertical links added');
  const added = w2.db.contents.filter(c => !['old', 'xmas'].includes(c.id));
  assertEquals(added.map(c => [c.title, c.status]), [['🎦 ซานตาคลอสตัวจริงไม่เคยมีกวางเรนเดียร์ แนวนอน', 'ready']]);
  assert(added[0].content.includes('_แนวนอน.mp4') && added[0].content.includes('_YouTube.png'));
  assertEquals(w2.db.drive_imports.map(i => [i.status, i.content_ids]), [['imported', ['xmas', added[0].id]]]);

  // A retry after a half-finished run neither duplicates the links nor the task.
  w2.db.drive_imports.length = 0;
  now += 3600000;
  assertEquals((await call2()).results, [{ folder: SANTA, state: 'imported' }]);
  assertEquals(w2.db.contents.length, 3);
  assertEquals(xmas.content.split('_แนวตั้ง.mp4').length, 2);
});

Deno.test('a story is finished only when every task has a post date before today (Thai time)', () => {
  assertEquals(thaiDay(Date.parse('2026-12-25T16:59:00Z')), '2026-12-25');
  assertEquals(thaiDay(Date.parse('2026-12-25T17:00:00Z')), '2026-12-26');
  assert(storyFinished([{ post_date: '2026-12-25' }, { post_date: '2026-12-20' }], '2026-12-26'));
  assert(!storyFinished([{ post_date: '2026-12-25' }], '2026-12-25'), 'not on the post day itself');
  assert(!storyFinished([{ post_date: '2026-12-20' }, { post_date: null }], '2026-12-26'), 'a task not on the calendar yet');
  assert(!storyFinished([], '2026-12-26'), 'no tasks found');
});

Deno.test('finished stories move into "0.ลงแล้ว"; nothing else moves', async () => {
  const sa = await serviceAccount();
  const SANTA = '13.ซานตาคลอสตัวจริงไม่เคยมีกวางเรนเดียร์';
  const w = world(sa.publicKey, { [SANTA]: LAYOUTS[SANTA], '9.ไรเดอร์กะดึก': LAYOUTS['9.ไรเดอร์กะดึก'], '10.ศพที่ 13': LAYOUTS['10.ศพที่ 13'] });
  w.db.contents.push({ id: 'xmas', title: '🎦 ซานตาคลอสตัวจริงไม่เคยมีกวางเรนเดียร์ แนวตั้ง', content: '', status: 'posted', post_date: '2026-12-25', studio_id: 'enil', updated_at: 'u' });
  w.db.contents.push({ id: 'rider2', title: '🎦 ไรเดอร์กะดึก ตอนที่ 2', status: 'ready', post_date: null, studio_id: 'enil' });
  let now = Date.parse('2026-12-04T10:00:00Z');
  const env: Record<string, string> = { SUPABASE_URL: 'https://db.test', SUPABASE_SERVICE_ROLE_KEY: 'service', GOOGLE_SERVICE_ACCOUNT_JSON: sa.json };
  const handler = createHandler({ env: n => env[n], fetch: w.fetch, now: () => now });
  const call = async () => await (await handler(new Request('https://fn.test', { method: 'POST', body: JSON.stringify({ action: 'sync' }) }))).json();
  const inRoot = () => w.drive.get(w.root)!.map(f => f.name);

  await call(); // imports Santa (fills xmas, adds แนวนอน without a date), remembers rider as already in web
  assertEquals(w.moves, [], 'nothing finished yet');

  // Rider: one episode has a date, the others are not on the calendar -> stays.
  w.db.contents.find(c => c.id === 'old')!.post_date = '2026-11-01';
  // Santa: horizontal clip scheduled the day after Christmas.
  const hz = w.db.contents.find(c => c.title === '🎦 ซานตาคลอสตัวจริงไม่เคยมีกวางเรนเดียร์ แนวนอน')!;
  hz.post_date = '2026-12-26';
  now = Date.parse('2026-12-26T10:00:00Z'); // 26th in Thailand: horizontal posts today -> not yet
  await call();
  assertEquals(w.moves, []);

  now = Date.parse('2026-12-26T17:30:00Z'); // 27th 00:30 in Thailand
  const r = await call();
  assertEquals(r.results.filter((x: any) => x.state !== 'incomplete'), [{ folder: SANTA, state: 'moved_to_posted' }]);
  assertEquals(w.moves.length, 1);
  assert(w.moves[0].endsWith(' ' + w.posted + ' ' + w.root), 'from the story root into 0.ลงแล้ว');
  assert(!inRoot().includes(SANTA) && w.drive.get(w.posted)!.some(f => f.name === SANTA));
  assert(inRoot().includes('9.ไรเดอร์กะดึก') && inRoot().includes('10.ศพที่ 13'), 'unfinished and unknown stories stay');

  // Next run: already moved, nothing happens; contents untouched.
  now += 3600000;
  assertEquals((await call()).results.filter((x: any) => x.state !== 'incomplete'), []);
  assertEquals(w.moves.length, 1);
  assertEquals(w.db.contents.find(c => c.id === 'xmas')!.status, 'posted');
});

Deno.test('without Editor access the move is reported and imports still work', async () => {
  const sa = await serviceAccount();
  const w = world(sa.publicKey, { '9.ไรเดอร์กะดึก': LAYOUTS['9.ไรเดอร์กะดึก'], '12.ห้ามดับตะเกียงที่ท่าน้ำ': LAYOUTS['12.ห้ามดับตะเกียงที่ท่าน้ำ'] });
  w.db.contents.find(c => c.id === 'old')!.post_date = '2026-11-01';
  w.setMoveStatus(403);
  const env: Record<string, string> = { SUPABASE_URL: 'https://db.test', SUPABASE_SERVICE_ROLE_KEY: 'service', GOOGLE_SERVICE_ACCOUNT_JSON: sa.json };
  const handler = createHandler({ env: n => env[n], fetch: w.fetch, now: () => Date.parse('2026-12-04T10:00:00Z') });
  const r = await (await handler(new Request('https://fn.test', { method: 'POST', body: JSON.stringify({ action: 'sync' }) }))).json();
  assertEquals(r.ok, true);
  assertEquals(r.results, [{ folder: '9.ไรเดอร์กะดึก', state: 'already_in_web' }, { folder: '12.ห้ามดับตะเกียงที่ท่าน้ำ', state: 'imported' },
    { folder: '9.ไรเดอร์กะดึก', state: 'move_denied' }]);
  assertEquals(w.drive.get(w.root)!.length, 3, 'nothing moved');
});

Deno.test('"2.หนังสั้น ทำเอง": finished stories move into its "ลงเเล้ว", matched by title, nothing imported', async () => {
  const sa = await serviceAccount();
  const w = world(sa.publicKey, {}, { '5.หลิงเอ๋อร์-ลูกมังกรจอมวางหมาก': [], '1.ห้องเช่า ราคาถูก': [], '4.ตาชืนหลงตานี': [] });
  w.db.contents.push(
    { id: 'l1', title: '🎦 หลิงเอ๋อร์-ลูกมังกรจอมวางหมาก ตอนที่ 1', post_date: '2026-12-04', studio_id: 'enil' },
    { id: 'l2', title: '🎦หลิงเอ๋อร์-ลูกมังกรจอมวางหมาก ตอนที่ 2', post_date: '2026-12-06', studio_id: 'enil' },
    { id: 'r1', title: '🎦 ห้องเช่า ราคาถูก ตอนที่ 1', post_date: '2026-12-01', studio_id: 'enil' },
    { id: 'r2', title: '🎦 ห้องเช่า ราคาถูก ตอนที่ 2', post_date: null, studio_id: 'enil' },
    { id: 't1', title: '🎦 ตาชื่นหลงตานี ตอนที่ 1', post_date: '2026-11-30', studio_id: 'enil' });
  let now = Date.parse('2026-12-06T10:00:00Z');
  const env: Record<string, string> = { SUPABASE_URL: 'https://db.test', SUPABASE_SERVICE_ROLE_KEY: 'service', GOOGLE_SERVICE_ACCOUNT_JSON: sa.json };
  const handler = createHandler({ env: n => env[n], fetch: w.fetch, now: () => now });
  const call = async () => await (await handler(new Request('https://fn.test', { method: 'POST', body: JSON.stringify({ action: 'sync' }) }))).json();
  const names = (id: string) => w.drive.get(id)!.map(f => f.name);

  // 6th: episode 2 posts today -> stays. Room: episode 2 has no date -> stays. "ตาชืน" is spelled differently -> reported.
  let r = await call();
  assertEquals(r.results, [{ folder: '2.หนังสั้น ทำเอง / 4.ตาชืนหลงตานี', state: 'no_match' }]);
  assertEquals(w.moves, []);

  now = Date.parse('2026-12-07T01:00:00Z');
  r = await call();
  assert(r.results.some((x: any) => x.folder === '2.หนังสั้น ทำเอง / 5.หลิงเอ๋อร์-ลูกมังกรจอมวางหมาก' && x.state === 'moved_to_posted'));
  assert(names(w.shortPosted).includes('5.หลิงเอ๋อร์-ลูกมังกรจอมวางหมาก'));
  assert(names(w.short).includes('1.ห้องเช่า ราคาถูก') && names(w.short).includes('4.ตาชืนหลงตานี'));
  assertEquals(w.moves[0].split(' ').slice(1), [w.shortPosted, w.short]);
  assertEquals(w.db.contents.length, 6, 'no tasks created from short films');
  assertEquals(w.db.drive_imports, []);
});

Deno.test('the short-film folder not shared yet is reported, nothing else changes', async () => {
  const sa = await serviceAccount();
  const w = world(sa.publicKey, {}, null);
  const env: Record<string, string> = { SUPABASE_URL: 'https://db.test', SUPABASE_SERVICE_ROLE_KEY: 'service', GOOGLE_SERVICE_ACCOUNT_JSON: sa.json };
  const handler = createHandler({ env: n => env[n], fetch: w.fetch, now: () => Date.parse('2026-12-06T10:00:00Z') });
  const r = await (await handler(new Request('https://fn.test', { method: 'POST', body: JSON.stringify({ action: 'sync' }) }))).json();
  assertEquals([r.ok, r.results], [true, [{ folder: '2.หนังสั้น ทำเอง', state: 'not_shared' }]]);
});

Deno.test('skill library lists versions newest first with who/what, and flags clashes', async () => {
  const sa = await serviceAccount();
  const F = 'application/vnd.google-apps.folder';
  const tree: Record<string, any[]> = {
    hub: [{ id: 'skillA0000000', name: 'einil-horror-clips', mimeType: F }, { id: 'junk00000000', name: 'ไม่ใช่สกิล', mimeType: F }],
    skillA0000000: [
      { id: 'z1', name: 'einil-horror-clips_v1.zip', mimeType: 'application/zip', size: '5000' },
      { id: 'j1', name: 'einil-horror-clips_v1.json', mimeType: 'application/json', size: '300' },
      { id: 'z2', name: 'einil-horror-clips_v2.zip', mimeType: 'application/zip', size: '6000' },
      { id: 'j2', name: 'einil-horror-clips_v2.json', mimeType: 'application/json', size: '300' },
      { id: 'i2', name: 'einil-horror-clips_v2.jpg', mimeType: 'image/jpeg', size: '4' },
      { id: 'i1', name: 'einil-horror-clips_v1.png', mimeType: 'image/png', size: '9000000' }, // too big: not offered
      { id: 'z3', name: 'einil-horror-clips_v3 (1).zip', mimeType: 'application/zip', size: '6000' },
      { id: 'j4', name: 'einil-horror-clips_v4.json', mimeType: 'application/json', size: '300' }], // zip still uploading
  };
  const meta: Record<string, unknown> = {
    j1: { version: 1, based_on: 0, author: 'บอม', notes: 'เวอร์ชันแรก', published_at: '2026-12-04T10:00:00Z', file_count: 15, maintainers: 'บอม' },
    j2: { version: 2, based_on: 1, author: 'เพชร', notes: '<b>เพิ่มเสียง</b>', published_at: '2026-12-05T10:00:00Z', file_count: 16,
      title: 'เขียนเรื่องผีช่องอีนิล', about: 'เขียนเรื่อง 3 ตอน', kind: 'work', maintainers: ['บอม', ' พลอย ', 5, ''] },
  };
  let shared = true;
  const fetch = (async (input: string | URL | Request) => {
    const url = new URL(String(input instanceof Request ? input.url : input));
    const json = (b: unknown) => new Response(JSON.stringify(b), { headers: { 'Content-Type': 'application/json' } });
    if (url.host === 'oauth2.googleapis.com') return json({ access_token: 't' });
    if (url.searchParams.get('alt') === 'media' && url.pathname.endsWith('/i2')) return new Response(new Uint8Array([255, 216, 255, 217]));
    if (url.searchParams.get('alt') === 'media') return json(meta[url.pathname.split('/').pop()!] ?? {});
    const q = url.searchParams.get('q')!;
    if (q.startsWith("name contains '4.คลังสกิล'")) return json({ files: shared ? [{ id: 'hub', name: '4.คลังสกิล', mimeType: F }] : [] });
    return json({ files: tree[q.match(/^'([^']+)' in parents/)![1]] || [] });
  }) as typeof globalThis.fetch;
  const env: Record<string, string> = { SUPABASE_URL: 'https://db.test', SUPABASE_SERVICE_ROLE_KEY: 'service', GOOGLE_SERVICE_ACCOUNT_JSON: sa.json };
  const handler = createHandler({ env: n => env[n], fetch, now: () => Date.parse('2026-12-05T10:00:00Z') });
  const ask = async () => await (await handler(new Request('https://fn.test', { method: 'POST', headers: { origin: 'https://otakubom001.github.io' }, body: JSON.stringify({ action: 'skills' }) }))).json();

  const r = await ask();
  assertEquals([r.ok, r.shared, r.skills.length], [true, true, 1]);
  const s = r.skills[0];
  assertEquals(s.name, 'einil-horror-clips');
  assertEquals(s.versions.map((v: any) => [v.version, v.author, v.based_on]), [[2, 'เพชร', 1], [1, 'บอม', 0]]);
  assertEquals(s.versions[0].notes, '<b>เพิ่มเสียง</b>', 'raw text: the page escapes it');
  assertMatch(s.versions[0].link, /^https:\/\/drive\.google\.com\/file\/d\/z2\//);
  assertEquals(s.issues, ['v4 ยังอัปโหลดไม่ครบ', 'มีไฟล์ซ้ำ (ส่งพร้อมกัน 2 คน) ให้คนส่งทีหลังรวมงานแล้วส่งใหม่']);
  assertEquals([s.title, s.about, s.kind], ['เขียนเรื่องผีช่องอีนิล', 'เขียนเรื่อง 3 ตอน', 'work']);
  assertEquals(s.maintainers, ['บอม', 'พลอย']);
  assertEquals(s.versions.map((v: any) => v.has_image), [true, false]);

  const image = async (body: unknown) => await (await handler(new Request('https://fn.test', { method: 'POST', body: JSON.stringify({ action: 'skill-image', ...body as object }) }))).json();
  assertEquals(await image({ skill: 'einil-horror-clips', version: 2 }), { ok: true, mime: 'image/jpeg', data: btoa(String.fromCharCode(255, 216, 255, 217)) });
  assertEquals((await image({ skill: 'einil-horror-clips', version: 1 })).error, 'ภาพใหญ่เกินไป');
  assertEquals((await image({ skill: "x' or name contains '", version: 2 })).ok, false);
  assertEquals((await image({ skill: 'einil-horror-clips', version: '2' })).ok, false);

  shared = false;
  assertEquals(await ask(), { ok: true, shared: false, ambiguous: false, skills: [] });
});

Deno.test('browser calls must come from the website; errors are reported, not thrown', async () => {
  const sa = await serviceAccount();
  const w = world(sa.publicKey, { '12.ห้ามดับตะเกียงที่ท่าน้ำ': LAYOUTS['12.ห้ามดับตะเกียงที่ท่าน้ำ'] });
  let now = Date.parse('2026-12-02T10:00:00Z');
  const env: Record<string, string> = { SUPABASE_URL: 'https://db.test', SUPABASE_SERVICE_ROLE_KEY: 'service' };
  const handler = createHandler({ env: n => env[n], fetch: w.fetch, now: () => now });
  const post = (headers: Record<string, string> = {}, body = { action: 'sync' }) => handler(new Request('https://fn.test', { method: 'POST', headers, body: JSON.stringify(body) }));
  assertEquals((await post({ origin: 'https://evil.test' })).status, 403);
  assertEquals((await post({}, { action: 'x' } as any)).status, 400);
  // No key configured yet.
  let r = await (await post({ origin: 'https://otakubom001.github.io' })).json();
  assertEquals(r.ok, false);
  assertMatch(r.error, /GOOGLE_SERVICE_ACCOUNT_JSON/);
  assertEquals(w.db.drive_sync_runs[0].error, r.error);
  // Folder not shared / API disabled.
  env.GOOGLE_SERVICE_ACCOUNT_JSON = sa.json;
  w.setDriveStatus(403);
  now += 120000;
  r = await (await post()).json();
  assertMatch(r.error, /แชร์แฟ้มให้ service account/);
  assertEquals(w.db.contents.length, 1, 'nothing created on failure');
  // Broken key file.
  env.GOOGLE_SERVICE_ACCOUNT_JSON = '{not json';
  now += 120000;
  assertMatch((await (await post()).json()).error, /ไม่ใช่ไฟล์ JSON/);
});
