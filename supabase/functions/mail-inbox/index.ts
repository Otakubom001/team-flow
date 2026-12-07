// กล่องงานติดต่อ: รับสรุปเมลติดต่องานจาก Apps Script ใน Gmail ของช่อง (tools/gmail-inbox/Code.gs)
// แล้วเก็บลง business_inquiries ด้วย service role
//
// ความปลอดภัย:
//   * เรียกได้จากเซิร์ฟเวอร์ของ Google เท่านั้น (ไม่รับคำขอจากเบราว์เซอร์: มี Origin = ปฏิเสธ)
//   * ต้องมีหัว x-inbox-secret ตรงกับ secret INBOX_INGEST_SECRET (ตั้งใน Supabase เท่านั้น ไม่อยู่ใน repo หรือหน้าเว็บ)
//   * ตรวจและตัดทุกช่องก่อนเก็บ ไม่เขียนทับสถานะที่ทีมตั้งไว้แล้ว (เมลเดิมส่งซ้ำ = ข้าม)
//   * ผู้ส่งที่ทีมกด "ไม่ใช่งาน" ไว้ จะไม่ถูกเก็บอีก
// หน้าเว็บอ่านตารางเองผ่าน RLS (เฉพาะสมาชิกที่เข้าสู่ระบบ) ฟังก์ชันนี้ไม่ส่งข้อมูลเมลกลับออกไป

type Deps = { env: (name: string) => string | undefined; fetch: typeof fetch; now?: () => number };

export const CATEGORIES = ['sponsor', 'review', 'ads', 'collab', 'license', 'rate', 'other'] as const;
const MAX_BATCH = 50;
const GMAIL_ID = /^[0-9a-f]{8,32}$/;
const EMAIL = /^[^\s@<>"(),;:]{1,64}@[A-Za-z0-9.-]{1,189}\.[A-Za-z]{2,24}$/;

export type Inquiry = {
  gmail_message_id: string; gmail_thread_id: string; from_name: string; from_email: string; subject: string; snippet: string;
  category: string; confidence: string; has_attachment: boolean; received_at: string;
};

function text(v: unknown, max: number): string {
  // No control characters; whitespace collapsed; cut on a whole character.
  return Array.from(String(v ?? '').replace(/[\u0000-\u001f\u007f]+/g, ' ').replace(/\s+/g, ' ').trim()).slice(0, max).join('');
}

/** Checks one message summary from the Apps Script; returns a row or null. */
export function cleanMessage(m: any, now: number): Inquiry | null {
  if (!m || typeof m !== 'object') return null;
  const id = String(m.id ?? '').toLowerCase(), thread = String(m.thread ?? '').toLowerCase();
  if (!GMAIL_ID.test(id) || !GMAIL_ID.test(thread)) return null;
  const email = String(m.from_email ?? '').trim().toLowerCase();
  if (email.length > 254 || !EMAIL.test(email)) return null;
  if (!(CATEGORIES as readonly string[]).includes(m.category) || !['clear', 'maybe'].includes(m.confidence)) return null;
  const at = Date.parse(String(m.received_at ?? ''));
  if (!Number.isFinite(at) || at < now - 31 * 86400000 || at > now + 86400000) return null;
  return {
    gmail_message_id: id, gmail_thread_id: thread, from_name: text(m.from_name, 120), from_email: email,
    subject: text(m.subject, 300), snippet: text(m.snippet, 240), category: m.category, confidence: m.confidence,
    has_attachment: m.has_attachment === true, received_at: new Date(at).toISOString(),
  };
}

async function sameSecret(a: string, b: string): Promise<boolean> {
  // Compare hashes so the time taken does not depend on how much of the secret matches.
  const enc = new TextEncoder();
  const [x, y] = await Promise.all([crypto.subtle.digest('SHA-256', enc.encode(a)), crypto.subtle.digest('SHA-256', enc.encode(b))]);
  const p = new Uint8Array(x), q = new Uint8Array(y);
  let diff = 0;
  for (let i = 0; i < p.length; i++) diff |= p[i] ^ q[i];
  return diff === 0;
}

export function createHandler(deps: Deps) {
  return async (request: Request): Promise<Response> => {
    const headers = { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' };
    const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers });
    if (request.headers.get('origin')) return reply({ code: 'ORIGIN_DENIED' }, 403);
    if (request.method !== 'POST') return reply({ code: 'METHOD_NOT_ALLOWED' }, 405);
    const base = deps.env('SUPABASE_URL') || '', admin = deps.env('SUPABASE_SERVICE_ROLE_KEY') || '', secret = deps.env('INBOX_INGEST_SECRET') || '';
    if (!base || !admin || secret.length < 32) return reply({ code: 'SERVER_CONFIG_MISSING' }, 503);
    if (!(await sameSecret(request.headers.get('x-inbox-secret') || '', secret))) return reply({ code: 'UNAUTHORIZED' }, 401);
    if (Number(request.headers.get('content-length') || 0) > 200000) return reply({ code: 'TOO_LARGE' }, 413);
    let input: any;
    try { input = await request.json(); } catch { return reply({ code: 'INVALID_REQUEST' }, 400); }
    if (input?.action !== 'ingest' || !Array.isArray(input.messages) || input.messages.length > MAX_BATCH) return reply({ code: 'INVALID_REQUEST' }, 400);
    const now = deps.now ? deps.now() : Date.now();
    const mailbox = EMAIL.test(String(input.mailbox ?? '')) ? String(input.mailbox).toLowerCase() : null;

    async function api(path: string, method = 'GET', body?: unknown, extra: Record<string, string> = {}) {
      return await deps.fetch(base + '/rest/v1/' + path, { method, headers: { apikey: admin, Authorization: `Bearer ${admin}`, 'Content-Type': 'application/json', ...extra },
        ...(body !== undefined ? { body: JSON.stringify(body) } : {}), signal: AbortSignal.timeout(20000) });
    }

    const seen = new Set<string>();
    let rows: Inquiry[] = (input.messages as unknown[]).map(m => cleanMessage(m, now)).filter((r): r is Inquiry => !!r && !seen.has(r.gmail_message_id) && !!seen.add(r.gmail_message_id));
    const rejected = input.messages.length - rows.length;
    try {
      if (rows.length) {
        const emails = [...new Set(rows.map((r: Inquiry) => r.from_email))].map(e => '"' + e.replace(/"/g, '') + '"').join(',');
        const ig = await api('inbox_ignored_senders?select=email&email=in.(' + encodeURIComponent(emails) + ')');
        if (!ig.ok) throw new Error('ignored');
        const ignored = new Set((await ig.json()).map((r: { email: string }) => r.email));
        rows = rows.filter((r: Inquiry) => !ignored.has(r.from_email));
      }
      let added = 0;
      if (rows.length) {
        // Already stored messages keep whatever status the team gave them.
        const ins = await api('business_inquiries?on_conflict=gmail_message_id&select=id', 'POST', rows.map((r: Inquiry) => ({ ...r, studio_id: 'enil' })),
          { Prefer: 'resolution=ignore-duplicates,return=representation' });
        if (!ins.ok) throw new Error('insert');
        added = (await ins.json()).length;
      }
      const run = await api('inbox_runs', 'POST', { checked_at: new Date(now).toISOString(), mailbox, received: input.messages.length, added });
      if (!run.ok) throw new Error('run');
      return reply({ ok: true, added, skipped: input.messages.length - added - rejected, rejected });
    } catch {
      return reply({ code: 'SERVICE_UNAVAILABLE' }, 503);
    }
  };
}

if (import.meta.main) Deno.serve(createHandler({ env: name => Deno.env.get(name), fetch }));
