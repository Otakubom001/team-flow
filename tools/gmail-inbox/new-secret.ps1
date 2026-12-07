#requires -Version 5.1
# สร้างรหัสลับของกล่องงานติดต่อ แล้วใส่ใน Supabase (secret INBOX_INGEST_SECRET) และคัดลอกไว้ในคลิปบอร์ด
# เพื่อวางใน Apps Script (Project Settings > Script properties > INBOX_SECRET)
# รหัสไม่ถูกพิมพ์ออกหน้าจอ ไม่ถูกเขียนลงไฟล์ และไม่อยู่ใน repo
# รันซ้ำเมื่อไหร่ = เปลี่ยนรหัสใหม่ (ต้องวางใน Apps Script ใหม่ด้วย ไม่อย่างนั้นการเช็คเมลจะถูกปฏิเสธ)
param([string]$Cli = (Join-Path $env:USERPROFILE 'tools\supabase-cli\node_modules\.bin\supabase.cmd'),
      [string]$Project = 'axaebqeezpgbvvkivnqn')
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Cli)) { throw "ไม่พบ Supabase CLI ที่ $Cli" }
$bytes = New-Object byte[] 36
[Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
$secret = [Convert]::ToBase64String($bytes).Replace('+', '-').Replace('/', '_').TrimEnd('=')
# --yes: running this script is the confirmation. Output is discarded so nothing can echo the value.
# (Windows PowerShell turns the CLI's progress lines on stderr into errors, so relax that just for this call.)
$ErrorActionPreference = 'Continue'
& $Cli secrets set "INBOX_INGEST_SECRET=$secret" "--remote=$Project" --yes *> $null
$code = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($code -ne 0) { $secret = $null; throw 'ตั้ง secret ใน Supabase ไม่สำเร็จ' }
Set-Clipboard -Value $secret
$secret = $null
Write-Host 'ตั้งรหัสใน Supabase แล้ว และคัดลอกไว้ในคลิปบอร์ดแล้ว' -ForegroundColor Green
Write-Host 'ไปที่ Apps Script > Project Settings > Script properties > Add: ชื่อ INBOX_SECRET แล้วกด Ctrl+V ที่ช่อง Value'
Write-Host 'วางเสร็จแล้วให้คัดลอกอะไรอย่างอื่นทับคลิปบอร์ด เพื่อไม่ให้รหัสค้างอยู่'
