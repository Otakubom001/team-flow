-- ย้อนกลับการเชื่อม Google Drive (202612020001_drive_sync.sql)
-- ก่อนรัน: หยุดตัวตั้งเวลา  select cron.unschedule('enil-drive-sync');
-- งานที่ระบบสร้างไปแล้วอยู่ในตาราง contents ตามปกติ ไม่ถูกลบ
-- หมายเหตุ: ถ้าติดตั้งใหม่ภายหลัง ระบบจะลืมว่าแฟ้มไหนเคยเพิ่มแล้ว แต่ยังกันซ้ำจากชื่องานในเว็บได้

begin;
drop table if exists public.drive_sync_runs;
drop table if exists public.drive_imports;
commit;
