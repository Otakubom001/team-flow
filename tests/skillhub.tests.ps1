# Run: powershell -NoProfile -ExecutionPolicy Bypass -File tests\skillhub.tests.ps1
# Two people (บอม, เพชร) share one hub folder; everything runs in a temp folder.
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
$script = Join-Path $PSScriptRoot '..\tools\skillhub\skillhub.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) ('skillhub-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$hub = Join-Path $root 'hub'; New-Item -ItemType Directory -Path $hub | Out-Null
$utf8 = New-Object Text.UTF8Encoding $false
$failures = 0; $passed = 0

function Hub([string]$who, [string[]]$hubArgs) {
    $skills = Join-Path $root "$who\skills"; $backups = Join-Path $root "$who\backups"
    $ErrorActionPreference = 'Continue'
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $script @hubArgs -Json -HubRoot $hub -SkillsRoot $skills -BackupRoot $backups -Author $who 2>&1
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
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host ''
Write-Host ("$passed passed, $failures failed") -ForegroundColor $(if ($failures) { 'Red' } else { 'Green' })
exit $(if ($failures) { 1 } else { 0 })
