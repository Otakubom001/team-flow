// drive-sync: เช็คแฟ้ม Google Drive "WORK 🎬 > 1.การ์ตูนเรื่องสั้น AI" แล้วเพิ่มงานเข้าอีนิล
// - แฟ้มเรื่องชื่อ "<เลข>.<ชื่อเรื่อง>" (ไม่นับ "0.ลงแล้ว") ที่มีไฟล์ครบ 8 ไฟล์:
//   คลิปแนวตั้งตอนที่ 1–3, คลิปรวมแนวนอน, ปกแนวตั้งตอนที่ 1–3, ปก YouTube
//   (อยู่ในแฟ้มเรื่องเลย หรือในแฟ้มย่อยชั้นเดียว เช่น Render / ปก ก็ได้)
//   หรือเรื่องเดียวจบ 4 ไฟล์: คลิปแนวตั้ง, คลิปแนวนอน, ปกแนวตั้ง, ปก YouTube
// - สร้างงาน "🎦 <ชื่อเรื่อง> ตอนที่ 1..3" และ "🎦 <ชื่อเรื่อง> ตอนที่ 1-3 แนวนอน"
//   (เรื่องเดียวจบ: "🎦 <ชื่อเรื่อง> แนวตั้ง" และ "🎦 <ชื่อเรื่อง> แนวนอน") สถานะพร้อมโพสต์
//   พร้อมลิงก์ไฟล์ใน Drive และข้อความจากเอกสารคำโพสต์/แชปเตอร์ในแฟ้ม (ถ้ามี)
// - ถ้าในอีนิลมีงานชื่อตรงกับงานที่จะสร้างอยู่แล้ว (เช่นสร้างไว้จากกระดานไอเดีย) จะเติมลิงก์ลงงานนั้นแทน
//   โดยไม่แก้ชื่อ สถานะ หรือวันโพสต์ของงานนั้น
// - ไม่สร้างซ้ำ: จำแฟ้มที่จัดการแล้วใน drive_imports และข้ามเรื่องที่มีงานชื่อนี้ในอีนิลอยู่แล้ว
// - ใช้ service account (secret GOOGLE_SERVICE_ACCOUNT_JSON) เห็นเฉพาะแฟ้มที่แชร์ให้บัญชีนั้น
// - เรื่องที่วันโพสต์ของทุกงานผ่านไปแล้ว ย้ายแฟ้มเรื่องเข้า "0.ลงแล้ว" (ต้องให้ service account เป็น Editor)
//   ย้ายเฉพาะแฟ้มเรื่องที่ระบบรู้จักใน drive_imports ไปที่แฟ้มนั้นเท่านั้น ไม่ลบ ไม่แก้ไฟล์ใน Drive
// - แฟ้ม "2.หนังสั้น ทำเอง": ไม่สร้างงาน แค่จับคู่ชื่อแฟ้มเรื่องกับชื่องาน แล้วย้ายเรื่องที่โพสต์ครบเข้า "ลงเเล้ว" ของแฟ้มนั้น
// - ตัวตั้งเวลาเรียกทุกชั่วโมง (migrations/202612020002_drive_sync_schedule.sql)
//   สกิลทำคลิปและปุ่มในหน้าเว็บเรียกได้ทันที เว้นกัน 1 นาที
type Deps = { env: (name: string) => string | undefined; fetch: typeof fetch; now?: () => number };
export type DriveFile = { id: string; name: string; mimeType: string; webViewLink?: string; size?: string; folder?: string };
export type Parts = {
  episodes: Record<number, DriveFile>; horizontal?: DriveFile;
  covers: Record<number, DriveFile>; youtubeCover?: DriveFile; notes: DriveFile[];
  // One-part story: a vertical clip and cover without an episode number.
  single?: DriveFile; singleCover?: DriveFile;
};

const STUDIO = 'enil';
export const ROOT_FOLDER_NAME = '1.การ์ตูนเรื่องสั้น AI';
export const SHORT_FOLDER_NAME = '2.หนังสั้น ทำเอง';
export const COOLDOWN_MS = 60000;
const RUN_RETENTION_DAYS = 30;
const FOLDER = 'application/vnd.google-apps.folder';
const GDOC = 'application/vnd.google-apps.document';
const DRIVE = 'https://www.googleapis.com/drive/v3/files';

// "12.ห้ามดับตะเกียงที่ท่าน้ำ" -> { number: 12, title: 'ห้ามดับตะเกียงที่ท่าน้ำ' }; "0.ลงแล้ว" is not a story.
export function parseStoryFolder(name: string): { number: number; title: string } | null {
  const m = name.normalize('NFC').match(/^\s*(\d{1,4})\s*\.\s*(.+?)\s*$/);
  if (!m || Number(m[1]) === 0) return null;
  return { number: Number(m[1]), title: m[2].slice(0, 200) };
}

const isVideo = (f: DriveFile) => f.mimeType.startsWith('video/') || /\.(mp4|mov|m4v|webm)$/i.test(f.name);
const isImage = (f: DriveFile) => f.mimeType.startsWith('image/') || /\.(png|jpe?g|webp)$/i.test(f.name);
// Compilations seen in the folders: "_รวม3ตอนจบ_แนวนอน", "รวมตอนที่ 1-3", "ตอนที่1-3", "ตอนที่1-3 Youtube".
const WIDE = /แนวนอน|รวม|youtube|[1-3]\s*-\s*[1-3]/i;
function episodeOf(name: string): number | null {
  const m = name.match(/(?:ตอนที่|ตอน|ep)\s*0?([1-3])(?![\d-])/i);
  return m ? Number(m[1]) : null;
}

// Sort so files in the story folder beat sub-folders, and "original" (raw renders) comes last.
const rank = (f: DriveFile) => (!f.folder ? 0 : /original/i.test(f.folder) ? 2 : 1);
export function classifyFiles(files: DriveFile[]): Parts {
  const parts: Parts = { episodes: {}, covers: {}, notes: [] };
  for (const f of [...files].sort((a, b) => rank(a) - rank(b) || a.name.localeCompare(b.name))) {
    const name = f.name.normalize('NFC');
    if (isVideo(f)) {
      if (WIDE.test(name)) { parts.horizontal ??= f; continue; }
      const ep = episodeOf(name);
      if (ep && !parts.episodes[ep]) parts.episodes[ep] = f;
      else if (!ep) parts.single ??= f;
    } else if (isImage(f)) {
      if (/youtube|แนวนอน/i.test(name)) { parts.youtubeCover ??= f; continue; }
      const ep = episodeOf(name);
      if (ep && !parts.covers[ep]) parts.covers[ep] = f;
      else if (!ep && /^ปก/.test(name)) parts.singleCover ??= f;
    } else if ((f.mimeType === GDOC || f.mimeType === 'text/plain') && /คำโพส|แชปเตอร์|chapter|caption/i.test(name)) {
      if (parts.notes.length < 2) parts.notes.push(f);
    }
  }
  return parts;
}
// A folder with no numbered episode but a plain vertical clip is a one-part story.
export function isSingle(p: Parts): boolean {
  return !Object.keys(p.episodes).length && !Object.keys(p.covers).length && !!p.single;
}
export function missingParts(p: Parts): string[] {
  const missing: string[] = [];
  if (isSingle(p)) {
    if (!p.horizontal) missing.push('คลิปแนวนอน');
    if (!p.singleCover) missing.push('ปกแนวตั้ง');
    if (!p.youtubeCover) missing.push('ปก YouTube');
    return missing;
  }
  for (const n of [1, 2, 3]) if (!p.episodes[n]) missing.push('คลิปตอนที่ ' + n);
  if (!p.horizontal) missing.push('คลิปรวมแนวนอน');
  for (const n of [1, 2, 3]) if (!p.covers[n]) missing.push('ปกตอนที่ ' + n);
  if (!p.youtubeCover) missing.push('ปก YouTube');
  return missing;
}

// Compare titles ignoring emoji, spaces and punctuation: "🎦AI  ไรเดอร์กะดึก ตอนที่ 1" contains "ไรเดอร์กะดึก".
export function normalizeTitle(s: string): string {
  return s.normalize('NFC').toLowerCase().replace(/[^\p{L}\p{N}\p{M}]/gu, '');
}
export function alreadyInWeb(series: string, titles: string[]): boolean {
  const key = normalizeTitle(series);
  return key.length > 0 && titles.some(t => normalizeTitle(t).includes(key));
}

function escapeHtml(s: string): string {
  return s.replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]!));
}
function driveLink(f: DriveFile): string {
  const url = f.mimeType === FOLDER ? 'https://drive.google.com/drive/folders/' + f.id : 'https://drive.google.com/file/d/' + f.id + '/view';
  // Prefer the link Drive returns, but only if it is plain https on a Google host.
  try {
    const given = new URL(f.webViewLink || '');
    if (given.protocol === 'https:' && /(^|\.)google\.com$/.test(given.hostname)) return given.href;
  } catch { /* fall back */ }
  return url;
}
function fileLine(label: string, f: DriveFile): string {
  return '<p>' + label + ': <a href="' + escapeHtml(driveLink(f)) + '" target="_blank" rel="noopener noreferrer">' + escapeHtml(f.name) + '</a></p>';
}
function textBlock(text: string): string {
  return text.split(/\r?\n/).map(l => l.trim()).filter(Boolean).slice(0, 80).map(l => '<p>' + escapeHtml(l.slice(0, 500)) + '</p>').join('');
}
export function newId(now: number): string {
  return now.toString(36) + crypto.getRandomValues(new Uint32Array(1))[0].toString(36).slice(0, 5).padStart(5, '0');
}
// "0.ลงแล้ว", "ลงเเล้ว" (typed with two เ) and the like.
export function isPostedFolder(f: DriveFile): boolean {
  return f.mimeType === FOLDER && /^\s*(?:\d+\s*\.\s*)?ลง(?:แ|เเ)ล้ว\s*$/.test(f.name.normalize('NFC'));
}
// "YYYY-MM-DD" in Thai time (UTC+7), the same day the website calls today.
export function thaiDay(now: number): string {
  return new Date(now + 7 * 3600000).toISOString().slice(0, 10);
}
// Every task of the story is on the calendar and its day has passed.
export function storyFinished(tasks: { post_date: string | null }[], today: string): boolean {
  return tasks.length > 0 && tasks.every(t => !!t.post_date && t.post_date < today);
}
// Titles of the tasks a folder becomes (works for incomplete folders too).
export function storyTitles(title: string, p: Parts): string[] {
  return isSingle(p) ? ['🎦 ' + title + ' แนวตั้ง', '🎦 ' + title + ' แนวนอน']
    : [1, 2, 3].map(n => '🎦 ' + title + ' ตอนที่ ' + n).concat('🎦 ' + title + ' ตอนที่ 1-3 แนวนอน');
}
// The four stories the team usually creates by hand for a 3-episode series.
export function buildStories(folder: DriveFile, title: string, p: Parts, notes: string, now: number) {
  const head = '<p>เพิ่มอัตโนมัติจาก Google Drive · แฟ้ม <a href="' + escapeHtml(driveLink(folder)) + '" target="_blank" rel="noopener noreferrer">' + escapeHtml(folder.name) + '</a></p>';
  const extra = notes ? '<p><strong>จากเอกสารในแฟ้ม</strong></p>' + textBlock(notes) : '';
  const rows = isSingle(p)
    ? [{ title: '🎦 ' + title + ' แนวตั้ง', body: head + fileLine('คลิป', p.single!) + fileLine('ปก', p.singleCover!) + extra }]
    : [1, 2, 3].map(n => ({ title: '🎦 ' + title + ' ตอนที่ ' + n, body: head + fileLine('คลิป', p.episodes[n]) + fileLine('ปก', p.covers[n]) + extra }));
  rows.push({ title: '🎦 ' + title + (isSingle(p) ? ' แนวนอน' : ' ตอนที่ 1-3 แนวนอน'),
    body: head + fileLine(isSingle(p) ? 'คลิปแนวนอน' : 'คลิปรวม', p.horizontal!) + fileLine('ปก YouTube', p.youtubeCover!) + extra });
  return rows.map((r, i) => {
    const at = new Date(now + i).toISOString(); // keeps ตอนที่ 1–3 then แนวนอน in order
    return { id: newId(now + i), title: r.title.slice(0, 300), content: r.body, assigned_to: '', status: 'ready', post_date: null,
      created_at: at, updated_at: at, voiced: true, studio_id: STUDIO };
  });
}

// ---- Google auth: service-account JWT (RS256) exchanged for a read-only token ----
const b64url = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const textB64 = (s: string) => b64url(new TextEncoder().encode(s));
async function googleToken(deps: Deps, raw: string, now: number): Promise<string> {
  let sa: { client_email?: string; private_key?: string; token_uri?: string };
  try { sa = JSON.parse(raw); } catch { throw new Error('GOOGLE_SERVICE_ACCOUNT_JSON ไม่ใช่ไฟล์ JSON ของ service account'); }
  if (!sa.client_email || !sa.private_key) throw new Error('GOOGLE_SERVICE_ACCOUNT_JSON ไม่มี client_email หรือ private_key');
  const tokenUri = sa.token_uri && /^https:\/\/oauth2\.googleapis\.com\//.test(sa.token_uri) ? sa.token_uri : 'https://oauth2.googleapis.com/token';
  const iat = Math.floor(now / 1000);
  const unsigned = textB64(JSON.stringify({ alg: 'RS256', typ: 'JWT' })) + '.' + textB64(JSON.stringify({
    iss: sa.client_email, scope: 'https://www.googleapis.com/auth/drive', aud: tokenUri, iat, exp: iat + 3000 }));
  const der = Uint8Array.from(atob(sa.private_key.replace(/-----[^-]+-----|\s/g, '')), c => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const signature = new Uint8Array(await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(unsigned)));
  const r = await deps.fetch(tokenUri, { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: unsigned + '.' + b64url(signature) }),
    signal: AbortSignal.timeout(15000) });
  if (!r.ok) throw new Error('เข้าสู่ระบบ Google ไม่สำเร็จ (HTTP ' + r.status + ') ตรวจ service account key');
  const token = (await r.json())?.access_token;
  if (typeof token !== 'string') throw new Error('Google ไม่ส่ง token กลับมา');
  return token;
}

function driveClient(deps: Deps, token: string) {
  async function drive(url: string): Promise<Response> {
    const r = await deps.fetch(url, { headers: { Authorization: 'Bearer ' + token }, signal: AbortSignal.timeout(20000) });
    if (r.status === 403) throw new Error('Google Drive ไม่อนุญาต: เปิด Google Drive API ในโปรเจกต์ และแชร์แฟ้มให้ service account แล้วหรือยัง');
    if (!r.ok) throw new Error('Google Drive ตอบกลับ HTTP ' + r.status);
    return r;
  }
  async function list(q: string): Promise<DriveFile[]> {
    const out: DriveFile[] = [];
    let pageToken = '';
    do {
      const url = new URL(DRIVE);
      url.searchParams.set('q', q);
      url.searchParams.set('fields', 'nextPageToken,files(id,name,mimeType,webViewLink,size)');
      url.searchParams.set('pageSize', '1000');
      url.searchParams.set('supportsAllDrives', 'true');
      url.searchParams.set('includeItemsFromAllDrives', 'true');
      if (pageToken) url.searchParams.set('pageToken', pageToken);
      const page = await (await drive(url.href)).json();
      out.push(...(page.files || []).filter((f: any) => typeof f?.id === 'string' && typeof f?.name === 'string'));
      pageToken = page.nextPageToken || '';
    } while (pageToken && out.length < 5000);
    return out;
  }
  const children = (id: string) => list(`'${id}' in parents and trashed = false`);
  return { drive, list, children };
}

// ---- Skill library: WORK 🎬 > 4.คลังสกิล > <skill>/<skill>_v<N>.zip + .json (written by tools/skillhub/skillhub.ps1) ----
export const SKILLS_FOLDER_NAME = '4.คลังสกิล';
const clip = (v: unknown, n: number) => (typeof v === 'string' ? v.slice(0, n) : '');
const SKILL_NAME = /^[a-z0-9][a-z0-9-]{0,63}$/;
export const SKILL_IMAGE_MAX = 1_500_000;
const IMAGE_MIME: Record<string, string> = { jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', webp: 'image/webp' };
// The preview picture of one version: "<skill>_v<N>.jpg|png|webp", next to its zip.
const imageName = (skill: string, n: number) => new RegExp('^' + skill + '_v' + n + '\\.(jpg|jpeg|png|webp)$');

async function findHub(c: ReturnType<typeof driveClient>, deps: Deps) {
  const fixed = deps.env('DRIVE_SKILLS_FOLDER_ID') || '';
  if (/^[A-Za-z0-9_-]{10,200}$/.test(fixed)) return { id: fixed, count: 1 };
  const found = (await c.list(`name contains '${SKILLS_FOLDER_NAME}' and mimeType = '${FOLDER}' and trashed = false`))
    .filter(f => f.name.normalize('NFC').trim() === SKILLS_FOLDER_NAME);
  return { id: found.length === 1 ? found[0].id : '', count: found.length };
}

export async function skillImage(deps: Deps, now: number, skill: unknown, version: unknown) {
  const sa = deps.env('GOOGLE_SERVICE_ACCOUNT_JSON');
  if (!sa) return { ok: false, error: 'ยังไม่ได้ตั้งค่า GOOGLE_SERVICE_ACCOUNT_JSON ใน Supabase' };
  if (typeof skill !== 'string' || !SKILL_NAME.test(skill) || !Number.isInteger(version) || (version as number) < 1 || (version as number) > 99999) return { ok: false, error: 'คำขอไม่ถูกต้อง' };
  try {
    const c = driveClient(deps, await googleToken(deps, sa, now));
    const hub = await findHub(c, deps);
    if (!hub.id) return { ok: false, error: 'ไม่เจอแฟ้มคลังสกิล' };
    const dir = (await c.children(hub.id)).find(f => f.mimeType === FOLDER && f.name === skill);
    if (!dir) return { ok: false, error: 'ไม่เจอสกิลนี้' };
    const re = imageName(skill, version as number);
    const img = (await c.children(dir.id)).find(f => re.test(f.name));
    if (!img) return { ok: false, error: 'เวอร์ชันนี้ไม่มีภาพ' };
    if (Number(img.size || 0) > SKILL_IMAGE_MAX) return { ok: false, error: 'ภาพใหญ่เกินไป' };
    const bytes = new Uint8Array(await (await c.drive(`${DRIVE}/${img.id}?alt=media`)).arrayBuffer());
    if (bytes.length > SKILL_IMAGE_MAX) return { ok: false, error: 'ภาพใหญ่เกินไป' };
    let bin = '';
    for (let i = 0; i < bytes.length; i += 0x8000) bin += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
    return { ok: true, mime: IMAGE_MIME[img.name.split('.').pop()!.toLowerCase()], data: btoa(bin) };
  } catch (e) {
    return { ok: false, error: e instanceof Error && e.name !== 'TimeoutError' ? e.message : 'Google Drive ไม่ตอบกลับภายในเวลา' };
  }
}

export async function listSkills(deps: Deps, now: number) {
  const sa = deps.env('GOOGLE_SERVICE_ACCOUNT_JSON');
  if (!sa) return { ok: false, error: 'ยังไม่ได้ตั้งค่า GOOGLE_SERVICE_ACCOUNT_JSON ใน Supabase' };
  try {
    const c = driveClient(deps, await googleToken(deps, sa, now));
    const { drive, children } = c;
    const hub = await findHub(c, deps);
    if (!hub.id) return { ok: true, shared: false, ambiguous: hub.count > 1, skills: [] };
    const hubId = hub.id;
    const skills = [];
    for (const dir of (await children(hubId)).filter(f => f.mimeType === FOLDER && SKILL_NAME.test(f.name)).slice(0, 50)) {
      const files = await children(dir.id);
      const zips = new Map(files.filter(f => f.name.endsWith('.zip')).map(f => [f.name, f]));
      const issues: string[] = [];
      let info: { title: string; about: string; kind: string; maintainers: string[] } = { title: '', about: '', kind: 'work', maintainers: [] };
      const versions: { version: number; based_on: number | null; author: string; notes: string; published_at: string; file_count: number | null; size: number; link: string; has_image: boolean }[] = [];
      const re = new RegExp('^' + dir.name + '_v(\\d{1,5})\\.json$');
      const jsons = files.filter(f => re.test(f.name)).sort((a, b) => Number(b.name.match(re)![1]) - Number(a.name.match(re)![1])).slice(0, 40);
      for (const j of jsons) {
        const n = Number(j.name.match(re)![1]);
        const zip = zips.get(dir.name + '_v' + n + '.zip');
        if (!zip) { issues.push('v' + n + ' ยังอัปโหลดไม่ครบ'); continue; }
        let m: any = {};
        if (Number(j.size || 0) < 50000) { try { m = await (await drive(`${DRIVE}/${j.id}?alt=media`)).json(); } catch { /* listed without details */ } }
        const img = imageName(dir.name, n);
        versions.push({ version: n, based_on: Number.isInteger(m.based_on) ? m.based_on : null, author: clip(m.author, 60), notes: clip(m.notes, 500),
          published_at: clip(m.published_at, 30), file_count: Number.isInteger(m.file_count) ? m.file_count : null, size: Number(zip.size || 0),
          link: driveLink(zip), has_image: files.some(f => img.test(f.name) && Number(f.size || 0) <= SKILL_IMAGE_MAX) });
        // Thai name/description come from the newest version that has them.
        if (!info.title && clip(m.title, 80)) info = { title: clip(m.title, 80), about: clip(m.about, 600), kind: m.kind === 'tool' ? 'tool' : 'work', maintainers: info.maintainers };
        // Who may send new versions: the newest version that names them.
        if (!info.maintainers.length && (Array.isArray(m.maintainers) || typeof m.maintainers === 'string')) info.maintainers = [m.maintainers].flat().filter((x: unknown) => typeof x === 'string' && x.trim()).slice(0, 10).map((x: string) => x.trim().slice(0, 40));
      }
      // Two people saving the same version through Drive leaves copies like "x_v4 (1).zip".
      if (files.some(f => / \(\d+\)\.(zip|json)$/.test(f.name))) issues.push('มีไฟล์ซ้ำ (ส่งพร้อมกัน 2 คน) ให้คนส่งทีหลังรวมงานแล้วส่งใหม่');
      versions.forEach((v, i) => { const prev = versions[i + 1]; if (prev && v.based_on !== null && v.based_on !== prev.version) issues.push('v' + v.version + ' แก้ต่อจาก v' + v.based_on + ' ไม่ใช่ v' + prev.version); });
      skills.push({ name: dir.name, ...info, folder: driveLink(dir), versions, issues });
    }
    // Work skills first, helper tools last.
    skills.sort((a, b) => (a.kind === b.kind ? 0 : a.kind === 'tool' ? 1 : -1) || a.name.localeCompare(b.name));
    return { ok: true, shared: true, skills };
  } catch (e) {
    return { ok: false, error: e instanceof Error && e.name !== 'TimeoutError' ? e.message : 'Google Drive ไม่ตอบกลับภายในเวลา' };
  }
}

export function createHandler(deps: Deps) {
  return async (request: Request): Promise<Response> => {
    const origin = deps.env('DRIVE_ORIGIN') || 'https://otakubom001.github.io';
    const headers = { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', 'Access-Control-Allow-Origin': origin,
      'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info', 'Access-Control-Allow-Methods': 'POST, OPTIONS', 'Vary': 'Origin' };
    const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers });
    // Browsers must come from the website; the scheduler and the clip skill send no Origin.
    if (request.headers.get('origin') && request.headers.get('origin') !== origin) return reply({ code: 'ORIGIN_DENIED' }, 403);
    if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers });
    if (request.method !== 'POST') return reply({ code: 'METHOD_NOT_ALLOWED' }, 405);
    const base = deps.env('SUPABASE_URL') || '', admin = deps.env('SUPABASE_SERVICE_ROLE_KEY') || '';
    if (!base || !admin) return reply({ code: 'SERVER_CONFIG_MISSING' }, 503);
    let input: any;
    try { input = await request.json(); } catch { return reply({ code: 'INVALID_REQUEST' }, 400); }
    const now = deps.now ? deps.now() : Date.now();
    if (input?.action === 'skills') return reply(await listSkills(deps, now));
    if (input?.action === 'skill-image') return reply(await skillImage(deps, now, input.skill, input.version));
    if (input?.action !== 'sync') return reply({ code: 'INVALID_REQUEST' }, 400);

    async function api(path: string, method = 'GET', body?: unknown, extra: Record<string, string> = {}) {
      return await deps.fetch(base + '/rest/v1/' + path, { method, headers: { apikey: admin, Authorization: `Bearer ${admin}`, 'Content-Type': 'application/json', ...extra },
        ...(body !== undefined ? { body: JSON.stringify(body) } : {}), signal: AbortSignal.timeout(20000) });
    }
    async function rows(path: string) { const r = await api(path); if (!r.ok) throw new Error('อ่านฐานข้อมูลไม่สำเร็จ'); return await r.json(); }

    let runId: number | null = null;
    try {
      const last = await rows('drive_sync_runs?select=started_at,finished_at,ok,imported_count,summary,error&order=started_at.desc&limit=1');
      if (last[0] && now - Date.parse(last[0].started_at) < COOLDOWN_MS) return reply({ ok: true, skipped: true, last: last[0] });
      const started = await api('drive_sync_runs', 'POST', { started_at: new Date(now).toISOString() }, { Prefer: 'return=representation' });
      if (!started.ok) throw new Error('บันทึกรอบการเช็คไม่สำเร็จ');
      runId = (await started.json())[0]?.id ?? null;
    } catch {
      return reply({ code: 'SERVICE_UNAVAILABLE' }, 503);
    }

    const summary: { folder: string; state: string; missing?: string[] }[] = [];
    let imported = 0, error: string | null = null;
    try {
      const sa = deps.env('GOOGLE_SERVICE_ACCOUNT_JSON');
      if (!sa) throw new Error('ยังไม่ได้ตั้งค่า GOOGLE_SERVICE_ACCOUNT_JSON ใน Supabase');
      const token = await googleToken(deps, sa, now);
      const { drive, list, children } = driveClient(deps, token);
      async function noteText(f: DriveFile): Promise<string> {
        const url = f.mimeType === GDOC ? `${DRIVE}/${f.id}/export?mimeType=text/plain` : `${DRIVE}/${f.id}?alt=media`;
        if (f.mimeType !== GDOC && Number(f.size || 0) > 200000) return '';
        return (await (await drive(url)).text()).slice(0, 6000);
      }

      let rootId = deps.env('DRIVE_FOLDER_ID') || '';
      if (rootId && !/^[A-Za-z0-9_-]{10,200}$/.test(rootId)) throw new Error('DRIVE_FOLDER_ID ไม่ถูกรูปแบบ');
      if (!rootId) {
        // The real folder is named "1.การ์ตูนเรื่องสั้น AI " (trailing space), so match ignoring outer spaces.
        const found = (await list(`name contains '${ROOT_FOLDER_NAME}' and mimeType = '${FOLDER}' and trashed = false`))
          .filter(f => f.name.normalize('NFC').trim() === ROOT_FOLDER_NAME);
        if (!found.length) throw new Error('ไม่เห็นแฟ้ม "' + ROOT_FOLDER_NAME + '" ต้องแชร์แฟ้มนี้ให้ service account ก่อน');
        if (found.length > 1) throw new Error('เจอแฟ้มชื่อ "' + ROOT_FOLDER_NAME + '" มากกว่า 1 แฟ้ม ให้ตั้ง secret DRIVE_FOLDER_ID');
        rootId = found[0].id;
      }
      const done = new Set<string>((await rows('drive_imports?select=folder_id&limit=10000')).map((r: any) => r.folder_id));
      const existing: { id: string; title: string }[] = (await rows(`contents?studio_id=eq.${STUDIO}&select=id,title&limit=10000`))
        .map((r: any) => ({ id: String(r.id), title: String(r.title || '') }));
      const titles = existing.map(e => e.title);
      const exactMatch = (title: string) => existing.find(e => normalizeTitle(e.title) === normalizeTitle(title));
      const rootItems = await children(rootId);
      const folders = rootItems.filter(f => f.mimeType === FOLDER && parseStoryFolder(f.name) && /^[A-Za-z0-9_-]{10,200}$/.test(f.id))
        .sort((a, b) => parseStoryFolder(a.name)!.number - parseStoryFolder(b.name)!.number);

      for (const folder of folders) {
        if (done.has(folder.id)) continue;
        const story = parseStoryFolder(folder.name)!;
        const record = { folder_id: folder.id, studio_id: STUDIO, folder_name: folder.name.slice(0, 300), series_title: story.title };
        const top = await children(folder.id);
        const files: DriveFile[] = top.filter(f => f.mimeType !== FOLDER);
        for (const sub of top.filter(f => f.mimeType === FOLDER).slice(0, 10)) {
          files.push(...(await children(sub.id)).filter(f => f.mimeType !== FOLDER).map(f => ({ ...f, folder: sub.name })));
        }
        const parts = classifyFiles(files);
        const missing = missingParts(parts);
        // A task with exactly the title we would create (e.g. made from the idea board) gets the links when the files are ready.
        const fillsTask = storyTitles(story.title, parts).some(t => exactMatch(t));
        if (!fillsTask && alreadyInWeb(story.title, titles)) {
          // Stories the team already added by hand (in any format) are remembered and never listed again.
          await api('drive_imports?on_conflict=folder_id', 'POST', { ...record, status: 'already_in_web' }, { Prefer: 'resolution=ignore-duplicates,return=minimal' });
          summary.push({ folder: folder.name, state: 'already_in_web' });
          continue;
        }
        if (missing.length) { summary.push({ folder: folder.name, state: 'incomplete', missing }); continue; }
        // Claim the folder first so a scheduled run and a skill run can't both create it.
        const claim = await api('drive_imports?on_conflict=folder_id', 'POST', { ...record, status: 'importing' }, { Prefer: 'resolution=ignore-duplicates,return=representation' });
        if (!claim.ok) throw new Error('บันทึกแฟ้มที่กำลังเพิ่มไม่สำเร็จ');
        if (!(await claim.json()).length) continue;
        try {
          const notes = (await Promise.all(parts.notes.map(noteText))).filter(Boolean).join('\n');
          const stories = buildStories(folder, story.title, parts, notes, now + imported * 10);
          const ids: string[] = [];
          const toCreate = [];
          for (const s of stories) {
            const match = exactMatch(s.title);
            if (!match) { toCreate.push(s); continue; }
            // Add the links below what the task already has; title, status and post date stay as they are.
            const [cur] = await rows(`contents?id=eq.${encodeURIComponent(match.id)}&select=content,updated_at`);
            if (!cur) throw new Error('อ่านงานเดิมไม่สำเร็จ');
            const old = String(cur.content || '');
            if (!old.includes(driveLink(folder))) {
              const filter = `contents?id=eq.${encodeURIComponent(match.id)}` + (cur.updated_at ? `&updated_at=eq.${encodeURIComponent(cur.updated_at)}` : '');
              const patched = await api(filter, 'PATCH', { content: old + s.content, updated_at: new Date(now).toISOString() }, { Prefer: 'return=representation' });
              if (!patched.ok || !(await patched.json()).length) throw new Error('เติมลิงก์ลงงานเดิมไม่สำเร็จ (งานถูกแก้พร้อมกัน) จะลองใหม่รอบหน้า');
            }
            ids.push(match.id);
          }
          if (toCreate.length) {
            const created = await api('contents', 'POST', toCreate, { Prefer: 'return=representation' });
            if (!created.ok) throw new Error('สร้างงานไม่สำเร็จ');
            for (const r of await created.json()) { ids.push(r.id); existing.push({ id: r.id, title: r.title }); }
          }
          await api(`drive_imports?folder_id=eq.${encodeURIComponent(folder.id)}`, 'PATCH', { status: 'imported', content_ids: ids, updated_at: new Date().toISOString() }, { Prefer: 'return=minimal' });
          titles.push(...toCreate.map(s => s.title));
          imported++;
          summary.push({ folder: folder.name, state: 'imported' });
        } catch (e) {
          // Release the claim so the next run tries again.
          await api(`drive_imports?folder_id=eq.${encodeURIComponent(folder.id)}&status=eq.importing`, 'DELETE');
          throw e;
        }
      }

      // Stories whose every task has a post date that has passed (the calendar is already scheduled on the page)
      // move into "0.ลงแล้ว". Only story folders this function knows, only that one destination, nothing deleted.
      const today = thaiDay(now);
      const tasks: { id: string; title: string; post_date: string | null }[] = await rows(`contents?studio_id=eq.${STUDIO}&select=id,title,post_date&limit=10000`);
      const byTitle = (title: string) => { const key = normalizeTitle(title); return key.length >= 3 ? tasks.filter(t => normalizeTitle(t.title).includes(key)) : []; };
      let moved = 0;
      // Returns false when Drive refuses (the service account is still a Viewer): stop trying in that folder.
      async function moveInto(folder: DriveFile, label: string, from: string, to: string): Promise<boolean> {
        const url = `${DRIVE}/${folder.id}?addParents=${to}&removeParents=${from}&supportsAllDrives=true&fields=id`;
        const r = await deps.fetch(url, { method: 'PATCH', headers: { Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' }, body: '{}', signal: AbortSignal.timeout(20000) });
        if (r.status === 401 || r.status === 403) { summary.push({ folder: label, state: 'move_denied' }); return false; }
        summary.push({ folder: label, state: r.ok ? 'moved_to_posted' : 'move_failed' });
        if (r.ok) moved++;
        return true;
      }

      // 1) The AI cartoon folder: only story folders this function knows (drive_imports).
      const postedFolder = rootItems.find(isPostedFolder);
      if (postedFolder) {
        const known = new Map<string, any>((await rows(`drive_imports?studio_id=eq.${STUDIO}&select=folder_id,series_title,status,content_ids&limit=10000`))
          .map((r: any) => [String(r.folder_id), r]));
        for (const folder of folders) {
          const rec = known.get(folder.id);
          if (!rec || !['imported', 'already_in_web'].includes(rec.status) || moved >= 10) continue;
          const ids: string[] = Array.isArray(rec.content_ids) ? rec.content_ids.map(String) : [];
          const mine = rec.status === 'imported' ? tasks.filter(t => ids.includes(t.id)) : byTitle(String(rec.series_title || ''));
          if (storyFinished(mine, today) && !(await moveInto(folder, folder.name, rootId, postedFolder.id))) break;
        }
      }

      // 2) "2.หนังสั้น ทำเอง": no import, only matched to tasks by folder title, moved into its own "ลงแล้ว".
      let shortId = deps.env('DRIVE_SHORT_FOLDER_ID') || '';
      if (shortId && !/^[A-Za-z0-9_-]{10,200}$/.test(shortId)) shortId = '';
      if (!shortId) {
        const found = (await list(`name contains '${SHORT_FOLDER_NAME.split(' ')[0]}' and mimeType = '${FOLDER}' and trashed = false`))
          .filter(f => f.name.normalize('NFC').trim() === SHORT_FOLDER_NAME);
        if (found.length === 1) shortId = found[0].id;
        else summary.push({ folder: SHORT_FOLDER_NAME, state: found.length ? 'short_ambiguous' : 'not_shared' });
      }
      if (shortId) {
        const items = await children(shortId);
        const shortPosted = items.find(isPostedFolder);
        if (!shortPosted) summary.push({ folder: SHORT_FOLDER_NAME, state: 'no_posted_folder' });
        else {
          for (const folder of items.filter(f => f.mimeType === FOLDER && f !== shortPosted && parseStoryFolder(f.name) && /^[A-Za-z0-9_-]{10,200}$/.test(f.id))) {
            if (moved >= 10) break;
            const label = SHORT_FOLDER_NAME + ' / ' + folder.name;
            const mine = byTitle(parseStoryFolder(folder.name)!.title);
            if (!mine.length) { summary.push({ folder: label, state: 'no_match' }); continue; }
            if (storyFinished(mine, today) && !(await moveInto(folder, label, shortId, shortPosted.id))) break;
          }
        }
      }
    } catch (e) {
      error = e instanceof Error && e.name !== 'TimeoutError' ? e.message : 'Google Drive ไม่ตอบกลับภายในเวลา';
    }
    await api(`drive_sync_runs?id=eq.${runId}`, 'PATCH', { finished_at: new Date().toISOString(), ok: !error, imported_count: imported,
      summary: summary.slice(0, 100), error: error ? error.slice(0, 300) : null }, { Prefer: 'return=minimal' }).catch(() => null);
    await api(`drive_sync_runs?started_at=lt.${new Date(now - RUN_RETENTION_DAYS * 86400000).toISOString()}`, 'DELETE').catch(() => null);
    return reply(error ? { ok: false, error, imported, results: summary } : { ok: true, imported, results: summary });
  };
}
if (import.meta.main) Deno.serve(createHandler({ env: name => Deno.env.get(name), fetch }));
