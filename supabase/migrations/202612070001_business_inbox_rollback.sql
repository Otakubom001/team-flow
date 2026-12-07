-- ย้อนกลับกล่องงานติดต่อ (202612070001_business_inbox.sql)
-- ก่อนรัน: ลบ trigger ใน Apps Script ของ Gmail ช่อง (หรือหยุดฟังก์ชัน mail-inbox) เพื่อไม่ให้ส่งเข้ามาอีก
-- ข้อมูลเมลที่คัดไว้ในเว็บจะหายทั้งหมด (เมลจริงยังอยู่ใน Gmail ครบ และป้าย "ติดต่องาน" ใน Gmail ไม่ถูกแตะ)

begin;
drop table if exists public.inbox_runs;
drop table if exists public.inbox_ignored_senders;
drop table if exists public.business_inquiries;
drop table if exists public.inbox_members;
drop function if exists public.teamflow_inquiry_touch();
drop function if exists public.teamflow_is_inbox_member();
commit;
