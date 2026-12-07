/**
 * Team Flow · กล่องงานติดต่อ (อีนิล)
 * วางไฟล์นี้ใน Apps Script ของบัญชี Gmail ช่อง (script.google.com > โปรเจกต์ใหม่) วิธีตั้งค่าอยู่ใน supabase/INBOX-SETUP.md
 *
 * ทำอะไร: ทุก 15 นาที อ่านเมลใหม่ คัดเฉพาะเมลติดต่องาน (สปอนเซอร์ รีวิว โฆษณา ร่วมงาน ขอใช้คลิป ขอราคา)
 *   แปะป้าย "ติดต่องาน" ใน Gmail แล้วส่ง "สรุป" ไปที่เว็บ Team Flow:
 *   ชื่อ/อีเมลผู้ส่ง หัวเรื่อง ข้อความย่อไม่เกิน 240 ตัวอักษร เวลา มีไฟล์แนบไหม และรหัสเมล (ไว้กดเปิดใน Gmail)
 * ไม่ทำ: ไม่ส่งเนื้อเมลทั้งฉบับ ไม่ส่งไฟล์แนบ ไม่ลบ ไม่ตอบ ไม่ย้ายเมล ไม่ส่งเมลที่ไม่ใช่งานออกไปไหน
 * รหัสลับ (INBOX_SECRET) เก็บใน Project Settings > Script properties เท่านั้น ห้ามพิมพ์ลงในไฟล์นี้
 */
var INBOX_URL = 'https://axaebqeezpgbvvkivnqn.supabase.co/functions/v1/mail-inbox';
var INBOX_LABEL = 'ติดต่องาน';
var FIRST_LOOKBACK_HOURS = 72;

// ---------- คัดเมล (ใช้ทั้งใน Apps Script และในเทสต์ tests/gmail-inbox.cjs) ----------
// คำที่บอกว่าเป็นเรื่องงาน: [หมวด, น้ำหนัก, รูปแบบ]  เจอในหัวเรื่องได้คะแนนสองเท่า
var INBOX_RULES = [
  ['license', 3, /ขออนุญาต(ใช้|นำ|เผยแพร่)|ลิขสิทธิ์|license|licensing|permission to (use|feature|repost)|copyright/i],
  ['sponsor', 3, /สปอนเซอร์|sponsor(ship|ed)?|paid (promotion|partnership)|brand deal|tie-?in|ไทอิน/i],
  ['review', 3, /รีวิว(สินค้า|ผลิตภัณฑ์)?|product review|review (our|my) product|unboxing|ส่งสินค้า(ไป)?ให้(ลอง|รีวิว)/i],
  ['ads', 3, /โฆษณา|advertis(e|ing|ement)|ad (spot|placement|slot)|pre-?roll|integration/i],
  ['collab', 3, /ร่วมงาน|ร่วมมือ|collab(oration|orate)?|partnership|partner with|influencer|อินฟลู|kol\b|campaign|แคมเปญ|ติดต่องาน|ติดต่อธุรกิจ|business inquir|proposal|ข้อเสนอ(ทางธุรกิจ)?/i],
  ['rate', 3, /rate ?card|เรท(ราคา)?|ค่าจ้าง|ค่าตัว|quotation|ใบเสนอราคา|งบ(ประมาณ)?|budget|ราคาโพสต์|ราคาคลิป/i],
  ['other', 1, /ช่อง|channel|คลิป|video|content|คอนเทนต์|โปรโมท|promot(e|ion)|agency|เอเจนซี่|แบรนด์|brand|marketing|การตลาด|สนใจ|interested|จ้าง|hire|brief|บรีฟ|ราคา|price/i]
];
// ผู้ส่งที่เป็นระบบอัตโนมัติ: ไม่ใช่คนติดต่องานแน่นอน
var INBOX_SKIP_SENDER = /(^|[._-])(no-?reply|do-?not-?reply|notifications?|notify|mailer-daemon|postmaster|alerts?|bounce)([._+-]|@)|@(.+\.)?(youtube\.com|google\.com|accounts\.google\.com|facebookmail\.com|tiktok\.com|instagram\.com|linkedin\.com|twitter\.com|x\.com|apple\.com|paypal\.com)$/i;
// หัวเรื่องแบบเมลระบบ
var INBOX_SKIP_SUBJECT = /ใบเสร็จ|receipt|รหัส ?otp|verification code|ยืนยัน(อีเมล|ตัวตน)|password|รหัสผ่าน|security alert|sign-?in attempt|การแจ้งเตือนความปลอดภัย|your order|คำสั่งซื้อ|delivery status|undeliverable/i;

/**
 * m: { from_email, subject, body, bulk }  (bulk = มีหัว List-Unsubscribe หรือ Precedence: bulk = เมลข่าวสาร)
 * คืน { category, confidence: 'clear'|'maybe', score } หรือ null ถ้าไม่ใช่เมลติดต่องาน
 */
function classifyInquiry(m) {
  var from = String(m.from_email || '').toLowerCase();
  var subject = String(m.subject || '');
  var body = String(m.body || '').slice(0, 3000);
  if (!from || INBOX_SKIP_SENDER.test(from) || INBOX_SKIP_SUBJECT.test(subject)) return null;
  var score = 0, best = null, bestWeight = 0;
  for (var i = 0; i < INBOX_RULES.length; i++) {
    var cat = INBOX_RULES[i][0], weight = INBOX_RULES[i][1], re = INBOX_RULES[i][2];
    var hit = (re.test(subject) ? 2 : 0) + (re.test(body) ? 1 : 0);
    if (!hit) continue;
    score += weight * hit;
    if (weight * hit > bestWeight) { bestWeight = weight * hit; best = cat; }
  }
  if (m.bulk) score -= 3;
  if (score >= 6) return { category: best, confidence: 'clear', score: score };
  if (score >= 3) return { category: best, confidence: 'maybe', score: score };
  return null;
}

/** ข้อความย่อ: ตัดส่วนที่อ้างเมลเก่า ลายเซ็น และช่องว่าง ให้เหลือไม่เกิน 240 ตัวอักษร */
function inquirySnippet(body) {
  var lines = String(body || '').split(/\r?\n/), out = [];
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i];
    if (/^\s*>/.test(line)) continue;
    if (/^\s*(on .+ wrote:|เมื่อ .+ เขียน(ว่า)?:|-{2,}\s*$|_{3,}|sent from my )/i.test(line)) break;
    out.push(line);
  }
  return Array.from(out.join(' ').replace(/\s+/g, ' ').trim()).slice(0, 240).join('');
}

// ---------- ส่วนที่ทำงานใน Gmail ----------
/** รันครั้งเดียวหลังวางสคริปต์: สร้างตัวตั้งเวลาทุก 15 นาที แล้วเช็คครั้งแรกทันที */
function setup() {
  if (!PropertiesService.getScriptProperties().getProperty('INBOX_SECRET')) throw new Error('ยังไม่ได้ใส่ INBOX_SECRET ใน Project Settings > Script properties');
  ScriptApp.getProjectTriggers().forEach(function (t) { if (t.getHandlerFunction() === 'checkInbox') ScriptApp.deleteTrigger(t); });
  ScriptApp.newTrigger('checkInbox').timeBased().everyMinutes(15).create();
  checkInbox();
}

function checkInbox() {
  var props = PropertiesService.getScriptProperties();
  var secret = props.getProperty('INBOX_SECRET');
  if (!secret) throw new Error('ยังไม่ได้ใส่ INBOX_SECRET');
  var started = Date.now();
  var since = Number(props.getProperty('LAST_CHECK')) || started - FIRST_LOOKBACK_HOURS * 3600000;
  var from = since - 3600000; // ซ้อนกัน 1 ชั่วโมงกันหลุด เมลซ้ำเว็บจะข้ามเอง
  var me = String(Session.getEffectiveUser().getEmail() || '').toLowerCase();
  var label = GmailApp.getUserLabelByName(INBOX_LABEL) || GmailApp.createLabel(INBOX_LABEL);
  var threads = GmailApp.search('-in:sent -in:drafts -in:chats after:' + Math.floor(from / 1000), 0, 100);
  var found = [], labelled = [];
  threads.forEach(function (thread) {
    var hit = false;
    thread.getMessages().forEach(function (msg) {
      if (msg.getDate().getTime() < from || msg.isInTrash()) return;
      var sender = parseSender(msg.getFrom());
      if (!sender.email || sender.email === me) return;
      var body = msg.getPlainBody() || '';
      var bulk = !!(msg.getHeader('List-Unsubscribe') || /bulk|list/i.test(msg.getHeader('Precedence') || ''));
      var verdict = classifyInquiry({ from_email: sender.email, subject: msg.getSubject(), body: body, bulk: bulk });
      if (!verdict) return;
      hit = true;
      found.push({ id: msg.getId(), thread: thread.getId(), from_name: sender.name, from_email: sender.email, subject: msg.getSubject(),
        snippet: inquirySnippet(body), category: verdict.category, confidence: verdict.confidence,
        has_attachment: msg.getAttachments({ includeInlineImages: false }).length > 0, received_at: msg.getDate().toISOString() });
    });
    if (hit) labelled.push(thread);
  });
  for (var i = 0; i < found.length || i === 0; i += 50) {
    var res = UrlFetchApp.fetch(INBOX_URL, { method: 'post', contentType: 'application/json', muteHttpExceptions: true,
      headers: { 'x-inbox-secret': secret }, payload: JSON.stringify({ action: 'ingest', mailbox: me, messages: found.slice(i, i + 50) }) });
    if (res.getResponseCode() !== 200) throw new Error('เว็บ Team Flow ไม่รับข้อมูล (' + res.getResponseCode() + ') จะลองใหม่รอบหน้า');
  }
  if (labelled.length) label.addToThreads(labelled);
  props.setProperty('LAST_CHECK', String(started));
}

function parseSender(from) {
  var s = String(from || ''), m = s.match(/^\s*"?([^"<]*?)"?\s*<([^>]+)>\s*$/);
  return m ? { name: m[1].trim(), email: m[2].trim().toLowerCase() } : { name: '', email: s.trim().toLowerCase() };
}

if (typeof module !== 'undefined') module.exports = { classifyInquiry: classifyInquiry, inquirySnippet: inquirySnippet, parseSender: parseSender };
