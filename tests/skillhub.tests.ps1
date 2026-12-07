# Run: powershell -NoProfile -ExecutionPolicy Bypass -File tests\skillhub.tests.ps1
# Two people (บอม, เพชร) share one hub folder; everything runs in a temp folder.
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
$script = Join-Path $PSScriptRoot '..\tools\skillhub\skillhub.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) ('skillhub-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$hub = Join-Path $root 'hub'; New-Item -ItemType Directory -Path $hub | Out-Null
$utf8 = New-Object Text.UTF8Encoding $false
$failures = 0; $passed = 0

function Hub([string]$who, [string[]]$hubArgs, [switch]$NoAuthor) {
    $skills = Join-Path $root "$who\skills"; $backups = Join-Path $root "$who\backups"; $config = Join-Path $root "$who\config.json"
    $ErrorActionPreference = 'Continue'
    $extra = @(); if (-not $NoAuthor) { $extra = @('-Author', $who) }
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $script @hubArgs -Json -HubRoot $hub -SkillsRoot $skills -BackupRoot $backups -ConfigPath $config @extra 2>&1
    $code = $LASTEXITCODE
    $text = ($out | Out-String)
    $obj = $null; try { $obj = $text | ConvertFrom-Json } catch { }
    return [pscustomobject]@{ Code = $code; Out = $obj; Text = $text }
}
function Check([bool]$cond, [string]$what, $detail = '') {
    if ($cond) { $script:passed++; Write-Host "  ok   $what" -ForegroundColor Green }
    else { $script:failures++; Write-Host "  FAIL $what $detail" -ForegroundColor Red }
}
function SkillDir([string]$who, [string]$name = 'demo-skill') { Join-Path $root "$who\skills\$name" }
function Put([string]$path, [string]$text) { New-Item -ItemType Directory -Path (Split-Path $path -Parent) -Force | Out-Null; [IO.File]::WriteAllText($path, $text, $utf8) }
function NewSkill([string]$who, [string]$body = 'ขั้นตอนเดิม') {
    Put (Join-Path (SkillDir $who) 'SKILL.md') "---`nname: demo-skill`ndescription: ทดสอบคลังสกิล`n---`n# เดโม`n$body`n"
    Put (Join-Path (SkillDir $who) 'templates\cover.py') "print('cover')`n"
    Put (Join-Path (SkillDir $who) 'HUB-INFO.json') '{"title":"สกิลเดโม","maintainers":["บอม","เพชร"]}'
}

try {
    Write-Host 'publish / install'
    NewSkill 'บอม'
    $r = Hub 'บอม' @('publish', 'demo-skill', '-Notes', 'เวอร์ชันแรก')
    Check ($r.Code -eq 0 -and $r.Out.version -eq 1) 'first publish becomes v1' $r.Text
    Check (Test-Path (Join-Path $hub 'demo-skill\demo-skill_v1.zip')) 'zip in hub'
    Check ((Get-Content -Raw -Encoding UTF8 (Join-Path $hub 'demo-skill\demo-skill_v1.json') | ConvertFrom-Json).author -eq 'บอม') 'sidecar json records author'
    $r = Hub 'บอม' @('publish', 'demo-skill', '-Notes', 'ซ้ำ')
    Check ($r.Code -eq 0 -and $r.Out.version -eq 1 -and -not (Test-Path (Join-Path $hub 'demo-skill\demo-skill_v2.zip'))) 'publishing without changes does nothing'

    $r = Hub 'เพชร' @('install', 'demo-skill')
    Check ($r.Code -eq 0 -and $r.Out.version -eq 1) 'เพชร installs v1' $r.Text
    Check (Test-Path (Join-Path (SkillDir 'เพชร') 'templates\cover.py')) 'sub folders installed'
    $r = Hub 'เพชร' @('status')
    Check ($r.Out.skills[0].state -eq 'up_to_date') 'status: up to date'

    Write-Host 'both edit at the same time'
    Add-Content -LiteralPath (Join-Path (SkillDir 'บอม') 'SKILL.md') -Value 'บอมเพิ่มขั้นตอน A' -Encoding UTF8
    Add-Content -LiteralPath (Join-Path (SkillDir 'เพชร') 'SKILL.md') -Value 'เพชรเพิ่มขั้นตอน B' -Encoding UTF8
    $r = Hub 'บอม' @('publish', 'demo-skill', '-Notes', 'เพิ่ม A')
    Check ($r.Code -eq 0 -and $r.Out.version -eq 2 -and $r.Out.based_on -eq 1) 'บอม publishes v2'
    $r = Hub 'เพชร' @('status')
    Check ($r.Out.skills[0].state -eq 'edited_and_behind') 'status: เพชร edited and behind'
    $r = Hub 'เพชร' @('publish', 'demo-skill', '-Notes', 'เพิ่ม B')
    Check ($r.Code -eq 2 -and -not (Test-Path (Join-Path $hub 'demo-skill\demo-skill_v3.zip'))) 'เพชร cannot overwrite v2 (must merge)' $r.Text
    $r = Hub 'เพชร' @('install', 'demo-skill')
    Check ($r.Code -eq 3 -and (Get-Content -Raw -Encoding UTF8 (Join-Path (SkillDir 'เพชร') 'SKILL.md')) -match 'เพชรเพิ่มขั้นตอน B') 'install refuses to wipe unsent edits'

    $r = Hub 'เพชร' @('prepare-merge', 'demo-skill')
    Check ($r.Code -eq 0 -and (Get-Content -Raw -Encoding UTF8 (Join-Path $r.Out.latest 'SKILL.md')) -match 'บอมเพิ่มขั้นตอน A' -and (Get-Content -Raw -Encoding UTF8 (Join-Path $r.Out.base 'SKILL.md')) -notmatch 'ขั้นตอน A' -and (Get-Content -Raw -Encoding UTF8 (Join-Path $r.Out.mine 'SKILL.md')) -match 'ขั้นตอน B') 'prepare-merge gives base v1, latest v2, mine' $r.Text
    # What Claude would do: latest + เพชร's line.
    Copy-Item (Join-Path $r.Out.latest 'SKILL.md') (Join-Path (SkillDir 'เพชร') 'SKILL.md') -Force
    Add-Content -LiteralPath (Join-Path (SkillDir 'เพชร') 'SKILL.md') -Value 'เพชรเพิ่มขั้นตอน B' -Encoding UTF8
    Remove-Item -LiteralPath $r.Out.workspace -Recurse -Force
    $r = Hub 'เพชร' @('mark-merged', 'demo-skill')
    Check ($r.Code -eq 0) 'mark-merged'
    $r = Hub 'เพชร' @('publish', 'demo-skill', '-Notes', 'เพิ่ม B (รวมกับ v2)')
    Check ($r.Code -eq 0 -and $r.Out.version -eq 3 -and $r.Out.based_on -eq 2) 'merged work published as v3'

    $r = Hub 'บอม' @('install', 'demo-skill')
    $md = Get-Content -Raw -Encoding UTF8 (Join-Path (SkillDir 'บอม') 'SKILL.md')
    Check ($r.Code -eq 0 -and $md -match 'ขั้นตอน A' -and $md -match 'ขั้นตอน B') 'บอม gets v3 with both changes' $r.Text
    Check ($r.Out.backup -and (Test-Path (Join-Path $r.Out.backup 'SKILL.md'))) 'old copy backed up'
    $r = Hub 'บอม' @('install', 'demo-skill', '-Version', '1')
    Check ($r.Code -eq 0 -and (Get-Content -Raw -Encoding UTF8 (Join-Path (SkillDir 'บอม') 'SKILL.md')) -notmatch 'ขั้นตอน A') 'can go back to v1'

    Write-Host 'safety checks'
    Put (Join-Path (SkillDir 'บอม') 'SKILL.md') ((Get-Content -Raw -Encoding UTF8 (Join-Path (SkillDir 'บอม') 'SKILL.md')) + "`nkey = sk-ant-api03-abcdefghijklmnopqrstuvwxyz0123`n")
    $r = Hub 'บอม' @('install', 'demo-skill', '-Force')
    Check ($r.Code -eq 0 -and $r.Out.version -eq 3) '-Force replaces local edits'
    Add-Content -LiteralPath (Join-Path (SkillDir 'บอม') 'notes.md') -Value 'key = sk-ant-api03-abcdefghijklmnopqrstuvwxyz0123' -Encoding UTF8
    $r = Hub 'บอม' @('publish', 'demo-skill', '-Notes', 'x')
    Check ($r.Code -eq 1 -and $r.Text -match 'Anthropic API key' -and $r.Text -notmatch 'abcdefghij') 'secret refused, value not printed' $r.Text
    Remove-Item (Join-Path (SkillDir 'บอม') 'notes.md')
    $anon = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('{"role":"anon","ref":"x"}')).TrimEnd('=') + '.c2lnbmF0dXJlc2lnbmF0dXJl'
    $svc = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('{"role":"service_role","ref":"x"}')).TrimEnd('=') + '.c2lnbmF0dXJlc2lnbmF0dXJl'
    Put (Join-Path (SkillDir 'บอม') 'call.md') "`$k = '$anon'`n"
    $r = Hub 'บอม' @('check', 'demo-skill')
    Check ($r.Code -eq 0) 'public anon key is allowed' $r.Text
    Put (Join-Path (SkillDir 'บอม') 'call.md') "`$k = '$svc'`n"
    $r = Hub 'บอม' @('check', 'demo-skill')
    Check ($r.Code -eq 1 -and $r.Text -match 'anon') 'service_role key refused'
    Remove-Item (Join-Path (SkillDir 'บอม') 'call.md')
    Put (Join-Path (SkillDir 'บอม') 'tool.exe') 'x'
    $r = Hub 'บอม' @('check', 'demo-skill')
    Check ($r.Code -eq 1 -and $r.Text -match 'tool.exe') 'programs (.exe) refused'
    Remove-Item (Join-Path (SkillDir 'บอม') 'tool.exe')
    $md = Get-Content -Raw -Encoding UTF8 (Join-Path (SkillDir 'บอม') 'SKILL.md')
    Put (Join-Path (SkillDir 'บอม') 'SKILL.md') ($md -replace 'name: demo-skill', 'name: other')
    $r = Hub 'บอม' @('check', 'demo-skill')
    Check ($r.Code -eq 1 -and $r.Text -match 'name') 'wrong name in SKILL.md refused'
    Put (Join-Path (SkillDir 'บอม') 'SKILL.md') $md
    $r = Hub 'บอม' @('install', 'demo-skill', '-Force')

    Write-Host 'broken download'
    $r = Hub 'เพชร' @('install', 'demo-skill', '-Version', '2', '-Force')
    $zip = Join-Path $hub 'demo-skill\demo-skill_v3.zip'
    $good = [IO.File]::ReadAllBytes($zip)
    [IO.File]::WriteAllBytes($zip, $good[0..200])
    $before = Get-Content -Raw -Encoding UTF8 (Join-Path (SkillDir 'เพชร') 'SKILL.md')
    $r = Hub 'เพชร' @('install', 'demo-skill', '-Version', '3', '-Force')
    Check ($r.Code -eq 1 -and (Get-Content -Raw -Encoding UTF8 (Join-Path (SkillDir 'เพชร') 'SKILL.md')) -eq $before) 'broken zip: refused, installed skill untouched' $r.Text
    [IO.File]::WriteAllBytes($zip, $good)
    $r = Hub 'เพชร' @('install', 'demo-skill', '-Version', '3', '-Force')
    Check ($r.Code -eq 0 -and $r.Out.version -eq 3) 'restored zip installs fine'

    Write-Host 'thai info, picture, changes, remembered name'
    Add-Type -AssemblyName System.Drawing, System.IO.Compression.FileSystem
    function Pic([string]$path, [int]$w, [int]$h) {
        New-Item -ItemType Directory -Path (Split-Path $path -Parent) -Force | Out-Null
        $tmp = Join-Path $root ([guid]::NewGuid().ToString('N') + '.png'); $b = New-Object Drawing.Bitmap $w, $h; $b.Save($tmp, [Drawing.Imaging.ImageFormat]::Png); $b.Dispose(); Move-Item -LiteralPath $tmp -Destination $path
    }
    $stories = Join-Path $root '1.การ์ตูนเรื่องสั้น AI'   # (on Drive the name ends with a space; Windows folders cannot)
    Pic (Join-Path $stories '0.ลงแล้ว\12.เรื่องเก่า\ปก_เรื่องเก่า_YouTube.png') 300 200
    Pic (Join-Path $stories '14.เรื่องล่าสุด\ปกแนวตั้ง_เรื่องล่าสุด_ตอนที่1.png') 200 300
    Pic (Join-Path $stories '14.เรื่องล่าสุด\ปก_เรื่องล่าสุด_YouTube.png') 2560 1440
    New-Item -ItemType Directory -Path (Join-Path $stories '15.ยังไม่มีปก') -Force | Out-Null
    Put (Join-Path (SkillDir 'เพชร') 'HUB-INFO.json') '{"title":"สกิลเดโม","about":"ไว้ทดสอบ","kind":"work","preview":"latest-story-cover","maintainers":["เพชร"]}'
    $r = Hub 'เพชร' @('publish', 'demo-skill', '-Notes', 'x')
    Check ($r.Code -eq 4 -and -not (Test-Path (Join-Path $hub 'demo-skill\demo-skill_v4.zip'))) 'non-admin cannot change the maintainer list' $r.Text
    Put (Join-Path (SkillDir 'เพชร') 'HUB-INFO.json') '{"title":"สกิลเดโม","about":"ไว้ทดสอบ","kind":"work","preview":"latest-story-cover","maintainers":["เพชร","บอม"]}'
    $r = Hub 'เพชร' @('changes', 'demo-skill')
    Check ($r.Code -eq 0 -and @($r.Out.changed) -contains 'HUB-INFO.json' -and @($r.Out.added).Count -eq 0) 'changes lists the edited file' $r.Text
    if ($r.Out.base_dir) { Remove-Item -LiteralPath (Split-Path $r.Out.base_dir -Parent) -Recurse -Force -ErrorAction SilentlyContinue }
    $r = Hub 'เพชร' @('preview', 'demo-skill')
    Check ($r.Code -eq 0 -and $r.Out.image -like '*14.เรื่องล่าสุด\ปก_เรื่องล่าสุด_YouTube.png') 'preview picks the newest YouTube cover' $r.Text
    $r = Hub 'เพชร' @('publish', 'demo-skill', '-Notes', 'เพิ่มคำอธิบาย') -NoAuthor
    Check ($r.Code -eq 0 -and $r.Out.version -eq 4) 'name remembered from the last send' $r.Text
    $j = Get-Content -Raw -Encoding UTF8 (Join-Path $hub 'demo-skill\demo-skill_v4.json') | ConvertFrom-Json
    Check ($j.author -eq 'เพชร' -and $j.title -eq 'สกิลเดโม' -and $j.kind -eq 'work' -and $j.image -eq 'demo-skill_v4.jpg') 'json has thai info and picture' ($j | ConvertTo-Json)
    $img = [Drawing.Image]::FromFile((Join-Path $hub 'demo-skill\demo-skill_v4.jpg')); $w = $img.Width; $img.Dispose()
    Check ($w -eq 1280) 'picture shrunk to web size' $w
    Add-Content -LiteralPath (Join-Path (SkillDir 'เพชร') 'SKILL.md') -Value 'อีกนิด' -Encoding UTF8
    $r = Hub 'เพชร' @('publish', 'demo-skill', '-Notes', 'x', '-NoImage') -NoAuthor
    Check ($r.Code -eq 0 -and -not (Test-Path (Join-Path $hub 'demo-skill\demo-skill_v5.jpg'))) '-NoImage sends without a picture'
    $r = Hub 'ใหม่' @('publish', 'demo-skill', '-Notes', 'x') -NoAuthor
    Check ($r.Code -eq 1 -and $r.Text -match 'Author') 'new computer must give a name once' $r.Text

    Write-Host 'pull often, send in batches'
    $r = Hub 'บอม' @('sync', 'demo-skill')
    Check ($r.Code -eq 0 -and $r.Out.state -eq 'updated' -and $r.Out.version -eq 5) 'sync: unedited copy is updated to the newest' $r.Text
    $r = Hub 'บอม' @('sync', 'demo-skill')
    Check ($r.Code -eq 0 -and $r.Out.state -eq 'up_to_date') 'sync: nothing to do'
    Add-Content -LiteralPath (Join-Path (SkillDir 'บอม') 'SKILL.md') -Value 'บอมแก้ 1' -Encoding UTF8
    $r = Hub 'บอม' @('note', 'demo-skill', '-Notes', 'ปกตัวหนังสือใหญ่ขึ้น')
    Add-Content -LiteralPath (Join-Path (SkillDir 'บอม') 'SKILL.md') -Value 'บอมแก้ 2' -Encoding UTF8
    $r = Hub 'บอม' @('note', 'demo-skill', '-Notes', 'เสียงพากย์ช้าลง')
    Check ($r.Code -eq 0 -and @($r.Out.pending).Count -eq 2) 'two edits noted, nothing sent' $r.Text
    Check (-not (Test-Path (Join-Path $hub 'demo-skill\demo-skill_v6.zip'))) 'still no new version'
    $r = Hub 'บอม' @('sync', 'demo-skill')
    Check ($r.Code -eq 0 -and $r.Out.state -eq 'edited' -and @($r.Out.pending).Count -eq 2) 'sync: keeps local edits, reports them' $r.Text
    $r = Hub 'บอม' @('publish', 'demo-skill', '-NoImage')
    $j = Get-Content -Raw -Encoding UTF8 (Join-Path $hub 'demo-skill\demo-skill_v6.json') | ConvertFrom-Json
    Check ($r.Code -eq 0 -and $j.notes -eq "- ปกตัวหนังสือใหญ่ขึ้น`n- เสียงพากย์ช้าลง") 'one version for both edits, notes from the list' ($j.notes)
    Check (-not (Test-Path (Join-Path (SkillDir 'บอม') 'HUB-PENDING.md'))) 'list cleared after sending'
    $zipNames = [IO.Compression.ZipFile]::OpenRead((Join-Path $hub 'demo-skill\demo-skill_v6.zip')); $hasPending = @($zipNames.Entries | Where-Object { $_.Name -eq 'HUB-PENDING.md' }).Count; $zipNames.Dispose()
    Check ($hasPending -eq 0) 'note list never goes into the zip'
    Add-Content -LiteralPath (Join-Path (SkillDir 'เพชร') 'SKILL.md') -Value 'เพชรแก้ค้าง' -Encoding UTF8
    $r = Hub 'เพชร' @('sync', 'demo-skill')
    Check ($r.Code -eq 2 -and $r.Out.state -eq 'merge_now' -and (Get-Content -Raw -Encoding UTF8 (Join-Path (SkillDir 'เพชร') 'SKILL.md')) -match 'เพชรแก้ค้าง') 'sync: both changed = merge now, nothing overwritten' $r.Text
    Write-Host 'who may send'
    $j = Get-Content -Raw -Encoding UTF8 (Join-Path $hub 'demo-skill\demo-skill_v6.json') | ConvertFrom-Json
    Check (((@($j.maintainers) | Sort-Object) -join ',') -eq ((@('บอม','เพชร') | Sort-Object) -join ',')) 'maintainer list kept through later versions' (@($j.maintainers) -join ',')
    Put (Join-Path (SkillDir 'บอม' 'web-skill') 'SKILL.md') "---`nname: web-skill`ndescription: แก้เว็บ`n---`nขั้นตอน`n"
    $r = Hub 'บอม' @('publish', 'web-skill', '-Notes', 'แรก', '-NoImage')
    Check ($r.Code -eq 0 -and (@($r.Out.maintainers) -join ',') -eq 'บอม') 'admin adds a new skill; no list = admin only' $r.Text
    $r = Hub 'เพชร' @('install', 'web-skill')
    Add-Content -LiteralPath (Join-Path (SkillDir 'เพชร' 'web-skill') 'SKILL.md') -Value 'เพชรแก้' -Encoding UTF8
    $r = Hub 'เพชร' @('publish', 'web-skill', '-Notes', 'x', '-NoImage')
    Check ($r.Code -eq 4 -and -not (Test-Path (Join-Path $hub 'web-skill\web-skill_v2.zip'))) 'non-maintainer cannot send a new version' $r.Text
    Put (Join-Path (SkillDir 'เพชร' 'own-skill') 'SKILL.md') "---`nname: own-skill`ndescription: x`n---`nx`n"
    $r = Hub 'เพชร' @('publish', 'own-skill', '-Notes', 'x', '-NoImage')
    Check ($r.Code -eq 4 -and -not (Test-Path (Join-Path $hub 'own-skill'))) 'only admins add new skills' $r.Text
    $raw = Get-Content -Raw -Encoding UTF8 (Join-Path $hub 'web-skill\web-skill_v1.json')
    Check ($raw -match '"maintainers"\s*:\s*\[') 'one maintainer is still saved as a list' $raw

    Write-Host 'fix a sent version (edit)'
    $r = Hub 'บอม' @('edit', 'demo-skill', '-Version', '6', '-ClearNotes')
    $j = Get-Content -Raw -Encoding UTF8 (Join-Path $hub 'demo-skill\demo-skill_v6.json') | ConvertFrom-Json
    Check ($r.Code -eq 0 -and -not $j.notes -and $j.edited_by -eq 'บอม' -and @($j.maintainers).Count -eq 2) 'maintainer clears the notes of v6' $r.Text
    Pic (Join-Path $root 'shot.png') 1600 900
    $r = Hub 'บอม' @('edit', 'demo-skill', '-Version', '6', '-Notes', '- มุมกล้องหลากหลายขึ้น', '-Image', (Join-Path $root 'shot.png'))
    $j = Get-Content -Raw -Encoding UTF8 (Join-Path $hub 'demo-skill\demo-skill_v6.json') | ConvertFrom-Json
    Check ($r.Code -eq 0 -and $j.notes -eq '- มุมกล้องหลากหลายขึ้น' -and $j.image -eq 'demo-skill_v6.jpg' -and (Test-Path (Join-Path $hub 'demo-skill\demo-skill_v6.jpg'))) 'maintainer sets new notes and a picture' $r.Text
    $r = Hub 'เพชร' @('edit', 'web-skill', '-Version', '1', '-ClearNotes')
    $j = Get-Content -Raw -Encoding UTF8 (Join-Path $hub 'web-skill\web-skill_v1.json') | ConvertFrom-Json
    Check ($r.Code -eq 4 -and $j.notes -eq 'แรก') 'non-maintainer cannot edit a version' $r.Text

    Write-Host 'scene pictures from the newest clip'
    $ff = (Get-Command ffmpeg -ErrorAction SilentlyContinue).Source
    if (-not $ff) { $ff = (Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages') -Recurse -Filter 'ffmpeg.exe' -ErrorAction SilentlyContinue | Select-Object -First 1).FullName }
    if ($ff) {
        $clip = Join-Path $stories '16.เรื่องมีคลิป\เรื่องมีคลิป_แนวนอน.mp4'
        New-Item -ItemType Directory -Path (Split-Path $clip -Parent) -Force | Out-Null
        $tmpClip = Join-Path $root 'clip.mp4'
        $ErrorActionPreference = 'Continue'; & $ff -v error -y -f lavfi -i 'testsrc=duration=8:size=640x360:rate=10' -pix_fmt yuv420p $tmpClip 2>$null; $ErrorActionPreference = 'Stop'
        Move-Item -LiteralPath $tmpClip -Destination $clip
        Put (Join-Path (SkillDir 'บอม') 'HUB-INFO.json') '{"title":"สกิลเดโม","preview":"latest-story-scene","maintainers":["บอม","เพชร"]}'
        $r = Hub 'บอม' @('preview', 'demo-skill')
        Check ($r.Code -eq 0 -and @($r.Out.candidates).Count -eq 8 -and @($r.Out.candidates) -contains $r.Out.image -and $r.Out.story -eq '16.เรื่องมีคลิป') 'preview offers 8 scene pictures from the newest clip' $r.Text
        if ($r.Out.candidates_dir) { Remove-Item -LiteralPath $r.Out.candidates_dir -Recurse -Force -ErrorAction SilentlyContinue }
    } else { Write-Host '  skip (no ffmpeg on this computer)' }

    Write-Host 'new skill from a zip'
    Add-Type -AssemblyName System.IO.Compression
    function MakeZip([string]$path, [hashtable]$entries) {
        $fs = [IO.File]::Open($path, 'Create'); $za = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create)
        foreach ($k in $entries.Keys) { $w = New-Object IO.StreamWriter($za.CreateEntry($k).Open(), $utf8); $w.Write($entries[$k]); $w.Dispose() }
        $za.Dispose(); $fs.Dispose()
    }
    $zipOk = Join-Path $root 'zip-skill-v1.zip'
    MakeZip $zipOk @{
        'pack/zip-skill/SKILL.md' = "---`nname: zip-skill`ndescription: `"ทำคลิป 'ทดสอบ'`"`n---`nขั้นตอน`n"
        'pack/zip-skill/LICENSE.txt' = "Zip Skill by someone`nห้ามขาย`n"
        'pack/zip-skill/scripts/run.mjs' = "console.log(1)`n"
        'pack/zip-skill/node_modules/big/index.js' = "module.exports = 1`n"
    }
    $r = Hub 'บอม' @('import', '-Zip', $zipOk, '-DryRun')
    Check ($r.Code -eq 0 -and $r.Out.skill -eq 'zip-skill' -and $r.Out.license_file -eq 'LICENSE.txt' -and $r.Out.files -eq 3 -and $r.Out.about -eq "ทำคลิป 'ทดสอบ'" -and -not (Test-Path (SkillDir 'บอม' 'zip-skill'))) 'zip check: finds the skill inside a folder, license, skips node_modules, installs nothing' $r.Text
    $r = Hub 'บอม' @('import', '-Zip', $zipOk)
    Check ($r.Code -eq 0 -and (Test-Path (Join-Path (SkillDir 'บอม' 'zip-skill') 'scripts\run.mjs')) -and -not (Test-Path (Join-Path (SkillDir 'บอม' 'zip-skill') 'node_modules'))) 'zip installs on this computer' $r.Text
    Check (-not (Test-Path (Join-Path $hub 'zip-skill'))) 'zip install does not send to the hub'
    $r = Hub 'บอม' @('import', '-Zip', $zipOk)
    Check ($r.Code -eq 3) 'zip refuses to replace an installed skill without -Force' $r.Text
    Add-Content -LiteralPath (Join-Path (SkillDir 'บอม' 'zip-skill') 'SKILL.md') -Value 'แก้เอง' -Encoding UTF8
    $r = Hub 'บอม' @('import', '-Zip', $zipOk, '-Force')
    Check ($r.Code -eq 0 -and $r.Out.backup -and (Get-Content -Raw -Encoding UTF8 (Join-Path $r.Out.backup 'SKILL.md')) -match 'แก้เอง') 'zip -Force replaces and backs up the old copy' $r.Text
    $r = Hub 'บอม' @('publish', 'zip-skill', '-Notes', 'แรก', '-NoImage')
    Check ($r.Code -eq 0 -and $r.Out.version -eq 1) 'zip skill sent to the hub as v1' $r.Text
    $r = Hub 'บอม' @('import', '-Zip', $zipOk, '-DryRun')
    Check ($r.Code -eq 1 -and $r.Out.in_hub -eq $true) 'zip of a skill already in the hub is refused' $r.Text
    $zipNo = Join-Path $root 'no-skill.zip'; MakeZip $zipNo @{ 'readme.txt' = 'x' }
    $r = Hub 'บอม' @('import', '-Zip', $zipNo, '-DryRun')
    Check ($r.Code -eq 1 -and $r.Text -match 'SKILL.md') 'zip without SKILL.md is refused' $r.Text
    $zipEvil = Join-Path $root 'evil.zip'; MakeZip $zipEvil @{ 'evil-skill/SKILL.md' = "---`nname: evil-skill`ndescription: x`n---`n"; '../../escaped.txt' = 'x' }
    $r = Hub 'บอม' @('import', '-Zip', $zipEvil, '-DryRun')
    Check ($r.Code -eq 1 -and -not (Test-Path (Join-Path ([IO.Path]::GetTempPath()) 'escaped.txt'))) 'zip with paths outside its folder is refused' $r.Text
    $zipKey = Join-Path $root 'key.zip'; MakeZip $zipKey @{ 'key-skill/SKILL.md' = "---`nname: key-skill`ndescription: x`n---`n"; 'key-skill/a.md' = 'k = sk-ant-api03-abcdefghijklmnopqrstuvwxyz0123' }
    $r = Hub 'บอม' @('import', '-Zip', $zipKey)
    Check ($r.Code -eq 1 -and -not (Test-Path (SkillDir 'บอม' 'key-skill')) -and $r.Text -notmatch 'abcdefghij') 'zip with a secret is refused, nothing installed' $r.Text

    Write-Host 'web button links'
    foreach ($ok in @(@('teamflow-skill:install/demo-skill', 'install', 'demo-skill', 0), @('teamflow-skill:install/demo-skill/v3', 'install', 'demo-skill', 3), @('teamflow-skill://publish/demo-skill/', 'publish', 'demo-skill', 0), @('teamflow-skill:new', 'new', '', 0))) {
        $r = Hub 'บอม' @('link', '-Url', $ok[0], '-DryRun')
        Check ($r.Code -eq 0 -and $r.Out.link.action -eq $ok[1] -and $r.Out.link.skill -eq $ok[2] -and $r.Out.link.version -eq $ok[3]) ('link accepted: ' + $ok[0]) $r.Text
    }
    foreach ($bad in @('teamflow-skill:install/../x', 'teamflow-skill:install/Demo', 'teamflow-skill:publish/demo-skill/v2', 'teamflow-skill:run/demo-skill', 'teamflow-skill:install/demo-skill%22%20-Force', 'teamflow-skill:install', 'teamflow-skill:new/x', 'https://evil.test/install/demo-skill')) {
        $r = Hub 'บอม' @('link', '-Url', $bad, '-DryRun')
        Check ($r.Code -eq 1) ('link refused: ' + $bad) $r.Text
    }
    # PowerShell names ignore case: an event handler with param($s, ...) hides the progress state $S
    # (pressing "เรียบร้อย" once crashed with "property 'phase' cannot be found").
    $src = [IO.File]::ReadAllText($script, [Text.Encoding]::UTF8)
    $shadow = [regex]::Matches($src, '\{\s*param\(\$s\b[^)]*\)[^\r\n]*\$S\.') | ForEach-Object { $_.Value }
    Check (-not $shadow) 'no window handler hides the progress state' ($shadow -join "`n")
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host ''
Write-Host ("$passed passed, $failures failed") -ForegroundColor $(if ($failures) { 'Red' } else { 'Green' })
exit $(if ($failures) { 1 } else { 0 })
