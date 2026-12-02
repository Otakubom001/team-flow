-- เชื่อม Google Drive → อีนิล: เมื่อแฟ้มเรื่องใน "WORK 🎬 > 1.การ์ตูนเรื่องสั้น AI" มีไฟล์ครบ
-- ฟังก์ชัน drive-sync จะสร้างงาน 4 รายการ (ตอนที่ 1–3 และคลิปรวมแนวนอน) ในอีนิลให้เอง
-- รันหลัง 202611270001_studios.sql ไฟล์นี้ไม่มีรหัสหรือ secret ใดๆ
--
-- สิ่งที่ไฟล์นี้ทำ:
--   1. drive_imports: จำว่าแฟ้มไหนจัดการแล้ว เพื่อไม่ให้สร้างงานซ้ำ
--      แม้ทีมจะแก้ชื่อหรือลบงานนั้นภายหลัง
--   2. drive_sync_runs: บันทึกการเช็คแต่ละรอบ (เวลา ผล แฟ้มที่ยังขาดไฟล์)
--   หน้าเว็บอ่านได้อย่างเดียว เขียนได้เฉพาะฟังก์ชัน drive-sync (service role)
--   ไม่แก้ contents, events, settings หรือข้อมูลเดิมใดๆ
-- ย้อนกลับ: 202612020001_drive_sync_rollback.sql

begin;

create table if not exists public.drive_imports (
  folder_id text primary key check (folder_id ~ '^[A-Za-z0-9_-]{10,200}$'),
  studio_id text not null default 'enil' references public.studios(id),
  folder_name text not null check (length(folder_name) between 1 and 300),
  series_title text not null check (length(series_title) between 1 and 300),
  -- importing = กำลังสร้างงาน, imported = สร้างงานแล้ว, already_in_web = มีงานชื่อนี้ในเว็บอยู่แล้ว
  status text not null check (status in ('importing', 'imported', 'already_in_web')),
  content_ids text[] not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.drive_sync_runs (
  id bigint generated always as identity primary key,
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  ok boolean,
  imported_count integer not null default 0 check (imported_count >= 0),
  -- รายการแฟ้มที่เจอในรอบนี้: [{folder, state, missing}] (ไม่มีลิงก์หรือข้อมูลลับ)
  summary jsonb not null default '[]'::jsonb,
  error text check (error is null or length(error) <= 300)
);
create index if not exists drive_sync_runs_recent_idx on public.drive_sync_runs (started_at desc);

alter table public.drive_imports enable row level security;
alter table public.drive_sync_runs enable row level security;
revoke all on public.drive_imports, public.drive_sync_runs from anon, authenticated;
grant select on public.drive_imports, public.drive_sync_runs to anon, authenticated;
drop policy if exists drive_imports_read on public.drive_imports;
create policy drive_imports_read on public.drive_imports for select to anon, authenticated using (true);
drop policy if exists drive_sync_runs_read on public.drive_sync_runs;
create policy drive_sync_runs_read on public.drive_sync_runs for select to anon, authenticated using (true);
-- ไม่มี policy เขียน: หน้าเว็บเขียนไม่ได้ มีแต่ service role ในฟังก์ชัน drive-sync
grant all on public.drive_imports, public.drive_sync_runs to service_role;

commit;
