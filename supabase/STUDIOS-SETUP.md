# Studios (อีนิล + Ladyploy.Studio) และหน้า "กระแส AI": วิธีติดตั้ง

ยังไม่ได้รันกับฐานข้อมูลจริงและยังไม่ได้ deploy ทำตามลำดับนี้หลังตรวจทาน SQL แล้ว

## ก่อนเริ่ม

- หน้าเว็บเวอร์ชันใหม่ใช้งานได้ทั้งก่อนและหลังรัน migration
  ก่อนรันจะมีแค่อีนิล และปุ่ม Ladyploy.Studio ถูกปิดไว้
- ระบบโพสต์ Buffer ของอีนิล (`publishers`, `publishing_*`, bucket `publishing-media`)
  และ PIN ในตาราง `settings` ไม่ถูกแก้ไข

## 1. สำรองข้อมูล

Supabase Dashboard → Table Editor → `contents` และ `events` → Export → CSV
เก็บไฟล์ไว้ก่อนรัน migration

## 2. รัน migration

SQL Editor → New query → วางไฟล์ `migrations/202611270001_studios.sql` ทั้งไฟล์ → Run

ผลที่ควรได้: `Success. No rows returned`
ถ้ามี error ใดๆ ทั้งไฟล์จะถูกยกเลิกเอง (อยู่ใน `begin … commit`) ข้อมูลเดิมไม่เปลี่ยน

ตรวจผลด้วย query ใหม่:

```sql
select studio_id, count(*) from contents group by 1;   -- ทุกแถวต้องเป็น enil
select studio_id, count(*) from events group by 1;     -- ทุกแถวต้องเป็น enil
select id, name from studios;                          -- enil, ladyploy
select tablename, policyname, cmd, roles from pg_policies
 where tablename in ('contents','events','settings') order by 1;
```

## 3. ติดตั้งฟังก์ชันดึงข่าว `ai-trends`

> ติดตั้งแล้ว (2026-11-27): Dashboard ตั้งชื่อฟังก์ชันเป็น `dynamic-function`
> หน้าเว็บเรียกชื่อนี้ (`TRENDS_FUNCTION` ใน `trends.js`) เมื่อแก้โค้ดให้อัปเดตฟังก์ชันเดิม
> ด้วย `functions/ai-trends/index.ts` แล้วกด Deploy updates อย่าสร้างฟังก์ชันใหม่ซ้ำ

1. Edge Functions → Deploy a new function → Via Editor
2. ตั้งชื่อ `ai-trends` เก็บชื่อไฟล์ `index.ts` วางโค้ดจาก `functions/ai-trends/index.ts` → Deploy
3. Settings ของฟังก์ชัน: เปิด **Verify JWT** ไว้ (ค่าเริ่มต้น) หน้าเว็บเรียกด้วย anon key ซึ่งเป็น JWT
4. ไม่ต้องเพิ่ม secret ใหม่ ฟังก์ชันใช้ `SUPABASE_URL` และ `SUPABASE_SERVICE_ROLE_KEY`
   ที่ Supabase ใส่ให้อัตโนมัติ ห้ามนำ service role key ไปใส่ในหน้าเว็บ
5. ถ้าเว็บไม่ได้อยู่ที่ `https://otakubom001.github.io` ให้ตั้ง secret `TRENDS_ORIGIN` เป็นโดเมนของเว็บ

ทดสอบ: เข้าเว็บ → สลับเป็น Ladyploy.Studio → กระแส AI → กด "อัปเดตข่าว"
ระบบดึงใหม่ได้ทุก 15 นาที เรียกถี่กว่านั้นจะแสดงข้อมูลที่บันทึกไว้

แหล่งข้อมูลอยู่ในตาราง `ai_trend_sources` ปิดแหล่งไหนได้โดยตั้ง `enabled = false`
ผลการดึงแต่ละครั้ง (เวลา สำเร็จหรือไม่ จำนวน และสาเหตุที่ล้มเหลว) อยู่ใน `ai_trend_runs`

## 3.1 กระแส AI รอบที่ 2: 4 หมวดไฮไลต์ + อัปเดตเองทุกชั่วโมง

ทำตามลำดับนี้ (ฟังก์ชันเวอร์ชันใหม่ต้องใช้คอลัมน์ที่ migration นี้เพิ่ม):

1. SQL Editor → New query → วาง `migrations/202611270002_trends_sections.sql` → Run
   เพิ่มแหล่ง OpenAI News, Google AI Blog, Hugging Face และ YouTube กับคอลัมน์ `metric`
2. Edge Functions → `dynamic-function` → Code → แทนโค้ดทั้งหมดด้วย `functions/ai-trends/index.ts` → Deploy updates
3. SQL Editor → New query → วาง `migrations/202611270003_trends_schedule.sql` → Run
   ตั้งเวลาให้ดึงเองทุกชั่วโมง (นาทีที่ 5) ผลสุดท้ายต้องเห็นแถว `ladyploy-ai-trends` ที่ `active = true`
4. (ไม่บังคับ) คลิป AI ที่เป็นกระแส ต้องใช้ YouTube API key ฟรี:
   - console.cloud.google.com → สร้างโปรเจกต์ → APIs & Services → Library → เปิด **YouTube Data API v3**
   - Credentials → Create credentials → API key → Edit → API restrictions: เลือกเฉพาะ YouTube Data API v3
   - Supabase → Edge Functions → Secrets → เพิ่ม `YOUTUBE_API_KEY` = key นั้น (ห้ามใส่ในหน้าเว็บหรือไฟล์ใน repo)
   - ใช้โควตาประมาณ 2,400 จาก 10,000 หน่วยฟรีต่อวัน (ดึงทุกชั่วโมง)
   ถ้ายังไม่ตั้ง หน้าเว็บจะขึ้นว่า "ยังไม่ได้เชื่อม YouTube" และไม่แสดงคลิปตัวอย่าง

4 หมวดคัดอย่างไร (ไม่ใช้ AI):
- **กระแสแรงตอนนี้**: คำค้นรอบล่าสุดจาก Google Trends ไทย เรียงตามปริมาณค้นหา (ทุกหมวด)
- **ข่าว AI ที่น่าจับตา**: ข่าว 7 วันล่าสุด ให้คะแนนจากคำสำคัญ (เปิดตัว/ประกาศ, บริษัท AI รายใหญ่, ฟรี/ราคา/กฎหมาย/ไทย) และความใหม่
- **คลิป AI ที่เป็นกระแส**: คลิปเกี่ยวกับ AI ยอดดูสูงสุดใน YouTube ประเทศไทย 7 วันล่าสุด
- **โมเดล AI ที่เข้ามาใหม่**: โพสต์ที่มีชื่อรุ่นโมเดล (GPT-6, Gemini 3 ฯลฯ) หรือคำว่า "โมเดล" รวมกับโมเดลมาแรงบน
  Hugging Face ที่สร้างไม่เกิน 45 วัน (ตัดไฟล์แปลงรูปแบบอย่าง GGUF และรุ่น uncensored ออก)

ย้อนกลับ: `select cron.unschedule('ladyploy-ai-trends');` แล้วรัน `202611270002_trends_sections_rollback.sql`
และคืนโค้ดฟังก์ชันเป็นเวอร์ชันก่อนหน้า

## 3.2 กระดานไอเดีย (ทั้งอีนิลและ Ladyploy)

SQL Editor → New query → วาง `migrations/202611280001_idea_board.sql` → Run
ผลที่ควรได้: `Success. No rows returned`

- สร้างตารางใหม่ `idea_notes` ตารางเดียว ไม่แก้ `contents`, `events` หรือ `settings`
- แต่ละ Studio เห็นเฉพาะโพสต์อิทของตัวเอง ย้ายโพสต์อิทข้าม Studio ไม่ได้
- ปุ่ม "+ ไอเดีย" ในหน้ากระแส AI จะเปลี่ยนจากสร้างเนื้อเรื่องทันที เป็นแปะไว้ในกองไอเดีย (สีฟ้า พร้อมลิงก์ต้นฉบับ)
- ก่อนรันไฟล์นี้ หน้ากระดานไอเดียจะขึ้นว่า "ยังไม่ได้ติดตั้ง" ส่วนอื่นใช้งานได้ตามปกติ

ตรวจผล: `select count(*) from idea_notes;` ต้องได้ 0

ย้อนกลับ: วาง `migrations/202611280001_idea_board_rollback.sql` → Run
ถ้ามีโพสต์อิทอยู่ สคริปต์จะหยุดเองโดยไม่ลบอะไร (export ตาราง `idea_notes` ก่อน แล้วค่อยลบเอง)
เนื้อเรื่องที่สร้างจากโพสต์อิทไปแล้วอยู่ในตาราง `contents` ไม่ถูกลบ

## 3.3 เชื่อม Google Drive → อีนิล (เพิ่มงานเองเมื่อคลิปเสร็จ)

ฟังก์ชัน `drive-sync` เช็คแฟ้ม **WORK 🎬 › 1.การ์ตูนเรื่องสั้น AI** ทุกชั่วโมง (และทันทีเมื่อสกิลทำคลิปส่งงานเสร็จ หรือกดปุ่มในแดชบอร์ดอีนิล)
แฟ้มเรื่อง `<เลข>.<ชื่อเรื่อง>` ที่มีไฟล์ครบ 8 ไฟล์ (คลิปตอนที่ 1–3, คลิปรวมแนวนอน, ปกตอนที่ 1–3, ปก YouTube) จะกลายเป็นงาน 4 งานในอีนิล
เรื่องเดียวจบ 4 ไฟล์ (`<ชื่อเรื่อง>_แนวตั้ง.mp4`, `_แนวนอน.mp4`, `ปกแนวตั้ง_<ชื่อเรื่อง>.png`, `ปก_<ชื่อเรื่อง>_YouTube.png`) จะกลายเป็น 2 งาน (แนวตั้ง + แนวนอน)
สถานะ "พร้อมโพสต์" ไม่ระบุผู้รับผิดชอบ พร้อมลิงก์ไฟล์ใน Drive
- ไม่สร้างซ้ำ: เรื่องที่มีชื่ออยู่ในเว็บแล้วจะถูกจำไว้และข้าม (เช่นเรื่อง 8–11 ที่ทำมือไว้แล้ว)
- ถ้ามีงานชื่อตรงกับงานที่จะสร้างเป๊ะ (เช่น `🎦 <ชื่อเรื่อง> แนวตั้ง` ที่สร้างจากกระดานไอเดีย) จะเติมลิงก์ต่อท้ายงานนั้น ไม่แก้ชื่อ สถานะ หรือวันโพสต์
- ดีพลอยด้วย Supabase CLI: `supabase functions deploy swift-api --remote=axaebqeezpgbvvkivnqn --use-api` (ถามเจ้าของโปรเจกต์ก่อนทุกครั้ง)
- เรื่องที่วันโพสต์ของทุกงานผ่านไปแล้ว (ตามเวลาไทย) ย้ายแฟ้มเรื่องเข้า `0.ลงแล้ว` ให้เอง ต้องให้ service account เป็น **Editor** ของแฟ้ม `1.การ์ตูนเรื่องสั้น AI`
  ย้ายเฉพาะแฟ้มเรื่องที่บันทึกไว้ใน drive_imports ไปที่ `0.ลงแล้ว` เท่านั้น ไม่ลบ ไม่แก้ไฟล์ใน Drive และไม่แตะ Ladyploy
  ถ้ายังเป็น Viewer การ์ด Drive ในแดชบอร์ดจะเตือนว่าย้ายแฟ้มไม่ได้ ส่วนการเพิ่มงานยังทำงานปกติ
- แฟ้ม `WORK 🎬 › 2.หนังสั้น ทำเอง` (แชร์ให้ service account เป็น Editor ด้วย): ไม่สร้างงาน แต่จับคู่ชื่อแฟ้มเรื่อง `<เลข>.<ชื่อเรื่อง>` กับชื่องานในอีนิล
  เมื่อทุกงานที่ชื่อมีชื่อเรื่องนั้นเลยวันโพสต์แล้ว ย้ายแฟ้มเข้า `ลงเเล้ว` ของแฟ้มนั้น ชื่อแฟ้มต้องสะกดตรงกับชื่องาน ถ้าหาไม่เจอการ์ด Drive จะบอก

**ขั้นที่ 1 สร้าง service account (ทำครั้งเดียว)** ที่ https://console.cloud.google.com (โปรเจกต์เดียวกับ YouTube key ได้)
1. APIs & Services → Library → ค้น **Google Drive API** → Enable
2. IAM & Admin → Service Accounts → Create service account (ชื่ออะไรก็ได้ เช่น `teamflow-drive`) ไม่ต้องให้ role ใดๆ → Done
3. กดเข้า service account นั้น → Keys → Add key → Create new key → JSON → ไฟล์ .json จะดาวน์โหลดมา
   **ไฟล์นี้คือรหัสลับ** ห้ามใส่ใน repo, หน้าเว็บ หรือส่งในแชท
4. คัดลอกอีเมลของ service account (ลงท้าย `.iam.gserviceaccount.com`)

**ขั้นที่ 2 แชร์แฟ้ม** ใน Google Drive คลิกขวาแฟ้ม `1.การ์ตูนเรื่องสั้น AI` → แชร์ → วางอีเมล service account → สิทธิ์ **ผู้มีสิทธิ์อ่าน (Viewer)** → ส่ง

**ขั้นที่ 3 ใส่ secret** Supabase → Edge Functions → Secrets → Add
- ชื่อ `GOOGLE_SERVICE_ACCOUNT_JSON` ค่า = เนื้อหาทั้งไฟล์ .json จากขั้นที่ 1
- (ไม่บังคับ) ถ้ามีแฟ้มชื่อ `1.การ์ตูนเรื่องสั้น AI` มากกว่า 1 แฟ้ม ให้เพิ่ม `DRIVE_FOLDER_ID` = รหัสแฟ้มจาก URL (`drive.google.com/drive/folders/<รหัส>`)

**ขั้นที่ 4 deploy ฟังก์ชัน** Edge Functions → Deploy a new function → ตั้งชื่อ **`drive-sync`**
→ วางโค้ด `functions/drive-sync/index.ts` → Deploy (เปิด Verify JWT ไว้ตามค่าเริ่มต้น)
ตอนติดตั้งจริง Dashboard ตั้งชื่อให้เป็น **`swift-api`** (เปลี่ยน URL ภายหลังไม่ได้) จึงใช้ชื่อนี้ใน `drive.js` (`DRIVE_FUNCTION`), ในไฟล์ SQL ขั้นที่ 5 และในสกิลทำคลิป
ถ้า deploy ใหม่แล้วได้ชื่ออื่น ต้องแก้ทั้ง 3 ที่ให้ตรง
อัปเดตโค้ดภายหลัง: เปิดฟังก์ชัน `swift-api` → Code → วางโค้ดใหม่ → Deploy

**ขั้นที่ 5 รัน SQL** ตามลำดับ (SQL Editor → New query → วาง → Run)
1. `migrations/202612020001_drive_sync.sql` → `Success. No rows returned`
2. `migrations/202612020002_drive_sync_schedule.sql` → ได้ 1 แถว `enil-drive-sync`, `20 * * * *`, active = true

**ตรวจผล** เปิดเว็บ → อีนิล → แดชบอร์ด → การ์ด Google Drive → กด "เช็ค Google Drive ตอนนี้"
ครั้งแรกควรเพิ่ม "ห้ามดับตะเกียงที่ท่าน้ำ" (4 งาน) ส่วนเรื่อง 8–11 ขึ้นว่ามีในเว็บอยู่แล้ว
ถ้าขึ้นข้อความผิดพลาด การ์ดจะบอกสาเหตุ (เช่น ยังไม่ได้แชร์แฟ้ม หรือยังไม่ได้เปิด Drive API)
ดูประวัติ: `select * from drive_sync_runs order by started_at desc limit 10;`

ย้อนกลับ: `select cron.unschedule('enil-drive-sync');` แล้ววาง `migrations/202612020001_drive_sync_rollback.sql` → Run
งานที่ระบบเพิ่มไปแล้วยังอยู่ในอีนิลตามปกติ ลบ secret และฟังก์ชันได้ที่ Edge Functions และยกเลิกแชร์แฟ้มใน Drive

## 3.4 คลังสกิลทีม (หน้า "คลังสกิล" ในอีนิล)

สกิล Claude ของทีมทุกเวอร์ชันอยู่ใน Google Drive `WORK 🎬 › 4.คลังสกิล`:
`<สกิล>/<สกิล>_v<เลข>.zip` (ทั้งแฟ้มสกิล) + `.json` (ใครส่ง เมื่อไหร่ แก้อะไร แก้ต่อจากเวอร์ชันไหน)
และ `skillhub.ps1` ที่บนสุดของแฟ้ม สำหรับติดตั้งครั้งแรกในเครื่องใหม่
- ติดตั้ง/ส่ง/รวมงานทำบนเครื่องแต่ละคนผ่านสกิล `teamflow-skill-hub` (สคริปต์ `tools/skillhub/skillhub.ps1`)
  - ส่งได้เฉพาะเมื่อแก้ต่อจากเวอร์ชันล่าสุด ถ้ามีคนส่งก่อนต้อง `prepare-merge` ให้ Claude รวมแล้วส่งใหม่
  - ก่อนส่งตรวจ: SKILL.md ชื่อตรง, ไม่มีรหัสลับ/API key/service_role key, ไม่มีไฟล์โปรแกรม (.exe ฯลฯ), ขนาดไม่เกิน 25 MB
  - ติดตั้งจะสำรองของเดิมไว้ที่ `%USERPROFILE%\.claude\skill-backups` ก่อน ถ้าพังคืนของเดิมให้เอง และไม่ทับงานที่ยังไม่ได้ส่ง
- หน้าเว็บอ่านรายการผ่านฟังก์ชันเดียวกับ Drive (`{"action":"skills"}`) ต้องแชร์แฟ้ม `4.คลังสกิล` ให้ service account (Viewer พอ)
  และแชร์ให้คนในทีมเป็น Editor (ทุกคนต้องเพิ่มทางลัดแฟ้มนี้ใน My Drive ของโปรแกรม Google Drive)
- ทดสอบ: `powershell -ExecutionPolicy Bypass -File tests\skillhub.tests.ps1`
## 4. Deploy หน้าเว็บ

อัปโหลด/commit ไฟล์ `index.html`, `theme-init.js`, `studios.css`, `trends.js`, `ideas.js`, `ideas.css`, `drive.js` ขึ้น GitHub Pages

## เรื่องสิทธิ์การเข้าถึง (สำคัญ)

เว็บยังเข้าด้วย PIN ร่วมกันเหมือนเดิม และตาราง `contents` / `events` ยังเปิดให้ anon key อ่าน/เขียนได้ทั้งหมด
การแยก Studio จึงป้องกันได้แค่ **การหยิบข้อมูลผิด Studio โดยไม่ตั้งใจ**:

- หน้าเว็บโหลด บันทึก แก้ และลบโดยระบุ `studio_id` เสมอ และตัดแถวของ Studio อื่นทิ้งซ้ำอีกชั้น
- ฐานข้อมูลห้ามย้ายงานหรือกำหนดการข้าม Studio และห้ามผูกกำหนดการกับเนื้อเรื่องของอีก Studio

แต่ **ไม่สามารถกันคนที่มี anon key (อยู่ในซอร์สหน้าเว็บ) ไม่ให้อ่านหรือแก้ข้อมูลของอีก Studio ได้**
และค่า PIN ในตาราง `settings` ก็อ่านได้ด้วย key เดียวกัน
ถ้าต้องการกันสิทธิ์จริง ต้องเปลี่ยนเป็นให้แต่ละคน login ด้วยบัญชีของตัวเอง (Supabase Auth)
แล้วเขียน RLS ตามสมาชิกของแต่ละ Studio

ตาราง `ai_trend_*` อ่านได้อย่างเดียวจากหน้าเว็บ เขียนได้เฉพาะฟังก์ชัน `ai-trends`
ตาราง `drive_imports` / `drive_sync_runs` ก็อ่านได้อย่างเดียว เขียนได้เฉพาะฟังก์ชัน `drive-sync`
คีย์ Google อยู่ใน Supabase secret เท่านั้น ใครมี anon key แค่สั่ง "เช็คตอนนี้" ได้ (เว้นกัน 1 นาที) อ่านไฟล์ใน Drive ไม่ได้

## ย้อนกลับ

SQL Editor → วาง `migrations/202611270001_studios_rollback.sql` → Run
- ถ้า Ladyploy.Studio มีงานหรือกำหนดการแล้ว สคริปต์จะหยุดเองโดยไม่แก้อะไร
  ให้ export ข้อมูล Ladyploy ออกก่อน แล้วค่อยลบเอง
- งานของอีนิลไม่ถูกแก้ไข สคริปต์แค่ลบคอลัมน์ `studio_id` และตารางใหม่ออก
- ลบฟังก์ชัน `ai-trends` ได้ที่ Edge Functions

## การทดสอบในเครื่อง

```
node tests/studios-migration.cjs      # migration บน Postgres จริง (PGlite)
node tests/trends-page.cjs
node tests/ideas-board.cjs
node tests/calendar-status.cjs
deno test tests/ai-trends.test.ts
deno test tests/drive-sync.test.ts   # จัดไฟล์ในแฟ้มเรื่องตามชื่อไฟล์จริง + จำลอง Google/ฐานข้อมูล
node tests/fake-supabase.cjs 8090     # เปิดเว็บกับฐานข้อมูลจำลองที่ http://localhost:8090 (PIN ทดสอบ 1234)
```

ไฟล์ทดสอบที่ใช้ PGlite ต้องติดตั้งก่อน: `npm install @electric-sql/pglite@0.2.17`
แล้วรันด้วย `NODE_PATH=<โฟลเดอร์ node_modules>` หรือ `--pglite=<โฟลเดอร์ที่มี node_modules>`
