-- กล่องงานติดต่อ (อีนิล): เมลติดต่องานจาก Gmail ของช่อง (สปอนเซอร์ รีวิว โฆษณา ร่วมงาน ขอใช้คลิป)
-- Apps Script ในบัญชี Gmail ของช่องคัดเมล แล้วส่งเฉพาะสรุปมาที่ฟังก์ชัน mail-inbox (service role เขียน)
-- รันหลัง 202611270001_studios.sql ไฟล์นี้ไม่มีรหัสหรือ secret ใดๆ
--
-- ความเป็นส่วนตัว: ข้อมูลเมลเป็นของคนนอก (ชื่อ อีเมล รายละเอียดดีล) จึงต่างจากตารางอื่นของเว็บ
--   * anon key (อยู่ในหน้าเว็บ ใครก็เห็นได้) อ่าน/เขียนไม่ได้เลย และ PIN ของเว็บไม่ใช่สิทธิ์เข้าถึง
--   * อ่านได้เฉพาะบัญชีที่เข้าสู่ระบบ (Supabase Auth) และอยู่ในรายชื่อ inbox_members
--   * ในเว็บแก้ได้แค่ สถานะ และ ผู้ดูแล ของแต่ละเรื่อง กับเพิ่มผู้ส่งที่ "ไม่ใช่งาน"
--   * เก็บแค่ผู้ส่ง หัวเรื่อง ข้อความย่อ (ไม่เกิน 240 ตัวอักษร) เวลา และรหัสเมลไว้เปิดใน Gmail ไม่เก็บเนื้อเมลทั้งฉบับ
-- ไม่แก้ตารางเดิมใดๆ ย้อนกลับ: 202612070001_business_inbox_rollback.sql

begin;

create table if not exists public.inbox_members (
  user_id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (length(display_name) between 1 and 40),
  created_at timestamptz not null default now()
);

create table if not exists public.business_inquiries (
  id uuid primary key default gen_random_uuid(),
  studio_id text not null default 'enil' references public.studios(id),
  gmail_message_id text not null unique check (gmail_message_id ~ '^[0-9a-f]{8,32}$'),
  gmail_thread_id text not null check (gmail_thread_id ~ '^[0-9a-f]{8,32}$'),
  from_name text not null default '' check (length(from_name) <= 120),
  from_email text not null check (length(from_email) between 3 and 254),
  subject text not null default '' check (length(subject) <= 300),
  snippet text not null default '' check (length(snippet) <= 240),
  -- sponsor สปอนเซอร์, review รีวิวสินค้า, ads โฆษณา, collab ร่วมงาน, license ขอใช้คลิป/ลิขสิทธิ์, rate ขอราคา, other อื่นๆ
  category text not null check (category in ('sponsor', 'review', 'ads', 'collab', 'license', 'rate', 'other')),
  confidence text not null check (confidence in ('clear', 'maybe')),
  has_attachment boolean not null default false,
  received_at timestamptz not null,
  -- new ใหม่, talking กำลังคุย, agreed ตกลงแล้ว, closed ปิด/ไม่รับ, not_work ไม่ใช่งาน
  status text not null default 'new' check (status in ('new', 'talking', 'agreed', 'closed', 'not_work')),
  assignee text check (assignee is null or length(assignee) between 1 and 40),
  status_changed_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists business_inquiries_recent_idx on public.business_inquiries (studio_id, received_at desc);

-- "ไม่ใช่งาน": เมลจากผู้ส่งนี้จะไม่เข้ากล่องอีก
create table if not exists public.inbox_ignored_senders (
  email text primary key check (length(email) between 3 and 254 and email = lower(email)),
  added_by uuid references auth.users(id) on delete set null default auth.uid(),
  created_at timestamptz not null default now()
);

-- การเช็คเมลแต่ละรอบ (เวลา จำนวน) ไว้โชว์ "เช็คเมลล่าสุด" และกล่องเมลที่ใช้ทำลิงก์เปิดใน Gmail
create table if not exists public.inbox_runs (
  id bigint generated always as identity primary key,
  checked_at timestamptz not null default now(),
  mailbox text check (mailbox is null or length(mailbox) <= 254),
  received integer not null default 0 check (received >= 0),
  added integer not null default 0 check (added >= 0)
);
create index if not exists inbox_runs_recent_idx on public.inbox_runs (checked_at desc);

create or replace function public.teamflow_is_inbox_member()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.inbox_members where user_id = auth.uid());
$$;
revoke all on function public.teamflow_is_inbox_member() from public;
grant execute on function public.teamflow_is_inbox_member() to authenticated;

create or replace function public.teamflow_inquiry_touch()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  if new.status is distinct from old.status then new.status_changed_at := now(); end if;
  return new;
end;
$$;
drop trigger if exists business_inquiries_touch on public.business_inquiries;
create trigger business_inquiries_touch before update on public.business_inquiries
  for each row execute function public.teamflow_inquiry_touch();

alter table public.inbox_members enable row level security;
alter table public.business_inquiries enable row level security;
alter table public.inbox_ignored_senders enable row level security;
alter table public.inbox_runs enable row level security;
revoke all on public.inbox_members, public.business_inquiries, public.inbox_ignored_senders, public.inbox_runs from anon, authenticated;

grant select on public.inbox_members, public.business_inquiries, public.inbox_ignored_senders, public.inbox_runs to authenticated;
-- เว็บแก้ได้เฉพาะ 2 คอลัมน์นี้
grant update (status, assignee) on public.business_inquiries to authenticated;
grant insert (email) on public.inbox_ignored_senders to authenticated;

drop policy if exists inbox_members_read on public.inbox_members;
create policy inbox_members_read on public.inbox_members for select to authenticated using (public.teamflow_is_inbox_member());
drop policy if exists business_inquiries_read on public.business_inquiries;
create policy business_inquiries_read on public.business_inquiries for select to authenticated using (public.teamflow_is_inbox_member());
drop policy if exists business_inquiries_update on public.business_inquiries;
create policy business_inquiries_update on public.business_inquiries for update to authenticated
  using (public.teamflow_is_inbox_member()) with check (public.teamflow_is_inbox_member());
drop policy if exists inbox_ignored_read on public.inbox_ignored_senders;
create policy inbox_ignored_read on public.inbox_ignored_senders for select to authenticated using (public.teamflow_is_inbox_member());
drop policy if exists inbox_ignored_add on public.inbox_ignored_senders;
create policy inbox_ignored_add on public.inbox_ignored_senders for insert to authenticated
  with check (public.teamflow_is_inbox_member() and added_by = auth.uid());
drop policy if exists inbox_runs_read on public.inbox_runs;
create policy inbox_runs_read on public.inbox_runs for select to authenticated using (public.teamflow_is_inbox_member());

grant all on public.inbox_members, public.business_inquiries, public.inbox_ignored_senders, public.inbox_runs to service_role;

commit;

-- เพิ่มสมาชิก (รันหลังสร้างบัญชีใน Authentication › Users แล้ว ใส่อีเมลของแต่ละคน):
-- insert into public.inbox_members (user_id, display_name)
--   select id, 'บอม' from auth.users where email = '<อีเมลบัญชีของบอม>'
--   on conflict (user_id) do update set display_name = excluded.display_name;
