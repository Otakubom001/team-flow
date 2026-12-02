-- ตั้งเวลาให้ Supabase เช็ค Google Drive เองทุกชั่วโมง (นาทีที่ 20 ของทุกชั่วโมง)
-- รันหลัง 202612020001_drive_sync.sql และหลัง deploy ฟังก์ชัน drive-sync แล้ว
-- ใช้ anon key ตัวเดียวกับที่อยู่ในหน้าเว็บอยู่แล้ว (ไม่ใช่ความลับ) ไม่ต้องใช้ service role key
-- เรียกฟังก์ชัน swift-api (ชื่อที่ Dashboard ตั้งให้ตอน deploy โค้ด functions/drive-sync/index.ts)
--
-- ดูประวัติการทำงาน: select * from public.drive_sync_runs order by started_at desc limit 10;
-- หยุดตั้งเวลา:       select cron.unschedule('enil-drive-sync');

create extension if not exists pg_cron with schema pg_catalog;
create extension if not exists pg_net with schema extensions;

select cron.unschedule(jobid) from cron.job where jobname = 'enil-drive-sync';

select cron.schedule(
  'enil-drive-sync',
  '20 * * * *',
  $job$
  select net.http_post(
    url := 'https://axaebqeezpgbvvkivnqn.supabase.co/functions/v1/swift-api',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'apikey', 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImF4YWVicWVlenBnYnZ2a2l2bnFuIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODQ4OTkxNzUsImV4cCI6MjEwMDQ3NTE3NX0.uu82si5hlYV5dSBGTrrorAS465Yo8FwakNU86fSY6Vw',
      'Authorization', 'Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImF4YWVicWVlenBnYnZ2a2l2bnFuIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODQ4OTkxNzUsImV4cCI6MjEwMDQ3NTE3NX0.uu82si5hlYV5dSBGTrrorAS465Yo8FwakNU86fSY6Vw'
    ),
    body := '{"action":"sync"}'::jsonb,
    timeout_milliseconds := 120000
  );
  $job$
);

select jobid, jobname, schedule, active from cron.job where jobname = 'enil-drive-sync';
