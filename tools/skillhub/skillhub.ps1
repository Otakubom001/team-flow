#requires -Version 5.1
<#
คลังสกิลทีม (Team Flow) - ส่งสกิลขึ้นคลังกลางใน Google Drive, ติดตั้งเวอร์ชันล่าสุด, กันแก้ทับกัน

คลังอยู่ที่ Google Drive  WORK 🎬 > 4.คลังสกิล  (เห็นในเครื่องผ่านโปรแกรม Google Drive เช่น G:\My Drive\...)
  4.คลังสกิล\<ชื่อสกิล>\<ชื่อสกิล>_v<เลข>.zip   ไฟล์สกิลทั้งแฟ้ม
  4.คลังสกิล\<ชื่อสกิล>\<ชื่อสกิล>_v<เลข>.json  ใครส่ง เมื่อไหร่ แก้อะไร แก้ต่อจากเวอร์ชันไหน
ในแฟ้มสกิลที่ติดตั้งจากคลังจะมี SKILL-VERSION.json บอกว่าเป็นเวอร์ชันไหน

คำสั่ง (เรียกด้วย powershell -ExecutionPolicy Bypass -File skillhub.ps1 <คำสั่ง> ...):
  status                          สกิลในคลังกับในเครื่อง ตรงกันไหม มีเวอร์ชันใหม่ไหม
  sync <สกิล>                     ก่อนใช้สกิล: ไม่ได้แก้อะไร = อัปเดตให้เลย, แก้ค้างไว้และมีเวอร์ชันใหม่ = รหัส 2 ให้รวมตอนนี้
  note <สกิล> -Notes "..."         จดว่าแก้อะไร (ยังไม่ส่ง) ไว้รวมเป็นบันทึกของเวอร์ชันถัดไป (HUB-PENDING.md)
  check <สกิล>                    ตรวจสกิลในเครื่องก่อนส่ง
  changes <สกิล>                  ไฟล์ไหนเพิ่ม/แก้/ลบ เทียบกับเวอร์ชันที่ติดตั้งไว้ (ให้ Claude สรุปว่าแก้อะไร)
  preview <สกิล>                  ภาพประกอบที่จะแนบไปกับเวอร์ชันใหม่ (จาก -Image, ภาพฉากจากคลิปเรื่องล่าสุด หรือปกเรื่องล่าสุด)
  edit <สกิล> -Version N [-Notes "..." | -ClearNotes] [-Image ภาพ | -NoImage]   แก้บันทึก/ภาพของเวอร์ชันที่ส่งไปแล้ว (ผู้ดูแล)
  publish <สกิล> [-Notes "..."] [-Author "ชื่อ"] [-Image ภาพ | -NoImage]
                                  ส่งเป็นเวอร์ชันใหม่ (ต้องแก้ต่อจากเวอร์ชันล่าสุด) ชื่อคนส่งจำไว้หลังส่งครั้งแรก
  HUB-INFO.json ในแฟ้มสกิล: ชื่อ/คำอธิบายภาษาไทยที่แสดงบนเว็บ ประเภท (work/tool) และ preview = "latest-story-cover"
  install <สกิล> [-Version N] [-Force]        ติดตั้ง (สำรองของเดิมไว้ก่อนเสมอ ถ้าพังจะคืนของเดิม)
  prepare-merge <สกิล>            เตรียมแฟ้มให้ Claude รวมงานในเครื่องกับเวอร์ชันล่าสุด
  mark-merged <สกิล>              บอกว่ารวมกับเวอร์ชันล่าสุดแล้ว พร้อมส่ง
  link -Url teamflow-skill:...   ปุ่มบนหน้าเว็บคลังสกิล (เปิดหน้าต่างติดตั้ง/ส่ง/เพิ่มสกิลใหม่)
  register                        ผูกปุ่มบนเว็บกับเครื่องนี้ (ทำให้เองตอนติดตั้ง teamflow-skill-hub)
  import -Zip สกิล.zip [-DryRun] [-Force]   ติดตั้งสกิลใหม่จากไฟล์ zip ลงเครื่อง (ยังไม่ส่งขึ้นคลัง) -DryRun = ตรวจอย่างเดียว
ผู้ดูแล: HUB-INFO.json "maintainers" ส่งเวอร์ชันใหม่ได้เฉพาะคนในรายชื่อ (เปลี่ยนรายชื่อและเพิ่มสกิลใหม่ได้เฉพาะ $Admins)
รหัสจบ: 0 สำเร็จ, 1 ผิดพลาด, 2 ต้องรวมกับเวอร์ชันล่าสุดก่อน, 3 มีงานในเครื่องที่ยังไม่ได้ส่ง, 4 ไม่ใช่ผู้ดูแลสกิลนี้
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][ValidateSet('status', 'sync', 'note', 'link', 'register', 'import', 'edit', 'check', 'changes', 'preview', 'publish', 'install', 'prepare-merge', 'mark-merged')][string]$Command = 'status',
    [Parameter(Position = 1)][string]$Skill = '',
    [int]$Version = 0,
    [string]$Notes = '',
    [string]$Author = $env:TEAMFLOW_NAME,
    [string]$Image = '',
    [switch]$NoImage,
    [switch]$ClearNotes,
    [switch]$Force,
    [string]$Url = '',
    [string]$Zip = '',
    [switch]$DryRun,
    [switch]$FirstRun,
    [switch]$Json,
    [string]$HubRoot = $env:TEAMFLOW_SKILL_HUB,
    [string]$SkillsRoot = (Join-Path $env:USERPROFILE '.claude\skills'),
    [string]$BackupRoot = (Join-Path $env:USERPROFILE '.claude\skill-backups'),
    [string]$ConfigPath = (Join-Path $env:USERPROFILE '.claude\skillhub-config.json')
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

$HubName = '4.คลังสกิล'
$ManifestName = 'SKILL-VERSION.json'
$InfoName = 'HUB-INFO.json'
$PendingName = 'HUB-PENDING.md'   # notes of edits not sent yet: stays on this computer, never zipped
$StoryFolderName = '1.การ์ตูนเรื่องสั้น AI'
$Admins = @('บอม')                 # may add new skills and change who maintains a skill
$LinkScheme = 'teamflow-skill'      # web buttons: teamflow-skill:install/<skill>[/v<N>], publish/<skill>, new
$HubSkill = 'teamflow-skill-hub'
$FirstRunName = 'ติดตั้งครั้งแรก.cmd'
$MaxBytes = 25MB
$MaxFiles = 600
$KeepBackups = 5
$Blocked = @('.exe', '.dll', '.bat', '.cmd', '.msi', '.scr', '.com', '.vbs', '.pyd', '.so', '.dylib', '.jar', '.lnk', '.reg', '.pem', '.key', '.p12', '.pfx')
$SkipDirs = @('__pycache__', '.git', 'node_modules', '.venv', 'venv')
$TextExt = @('', '.md', '.txt', '.py', '.js', '.mjs', '.cjs', '.ts', '.json', '.html', '.css', '.ps1', '.sh', '.yaml', '.yml', '.toml', '.csv', '.xml', '.ini', '.cfg', '.env')
$SecretPatterns = @(
    @{ re = '-----BEGIN (?:RSA |EC |OPENSSH |DSA |ENCRYPTED )?PRIVATE KEY-----'; what = 'private key' },
    @{ re = 'sk-ant-[A-Za-z0-9_-]{20,}'; what = 'Anthropic API key' },
    @{ re = 'AIza[0-9A-Za-z_-]{35}'; what = 'Google API key' },
    @{ re = '\bsk_[0-9a-f]{40,}\b'; what = 'ElevenLabs API key' },
    @{ re = '\bsk-(?:proj-)?[A-Za-z0-9_-]{32,}'; what = 'API key' },
    @{ re = '\bgh[pousr]_[A-Za-z0-9]{36,}'; what = 'GitHub token' },
    @{ re = '"private_key"\s*:\s*"'; what = 'service account key' }
)
$Utf8 = New-Object Text.UTF8Encoding $false
if ($Json) { [Console]::OutputEncoding = $Utf8 }
$Script:Out = [ordered]@{ ok = $true; command = $Command }
$Script:Cleanup = New-Object System.Collections.Generic.List[string]   # temp folders removed on exit

function Say([string]$text, [string]$color = '') {
    if ($Json) { return }
    if ($color) { Write-Host $text -ForegroundColor $color } else { Write-Host $text }
}
function Finish([int]$code = 0) {
    foreach ($d in $Script:Cleanup) { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue }
    if ($Json) { [pscustomobject]$Script:Out | ConvertTo-Json -Depth 8 | Write-Output }
    exit $code
}
function Fail([int]$code, [string]$text, $extra = $null) {
    $Script:Out.ok = $false; $Script:Out.code = $code; $Script:Out.error = $text
    if ($extra) { foreach ($k in $extra.Keys) { $Script:Out[$k] = $extra[$k] } }
    Say ('ไม่สำเร็จ: ' + $text) 'Red'
    Finish $code
}

function Read-Json([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    try { return ([IO.File]::ReadAllText($path, [Text.Encoding]::UTF8) | ConvertFrom-Json) } catch { return $null }
}
function Write-Json([string]$path, $obj) { [IO.File]::WriteAllText($path, ($obj | ConvertTo-Json -Depth 6), $Utf8) }
function Prop($obj, [string]$name, $default = $null) {
    if ($null -ne $obj -and $obj.PSObject.Properties[$name]) { return $obj.$name }
    return $default
}
function New-TempDir([string]$tag) {
    $p = Join-Path ([IO.Path]::GetTempPath()) ('skillhub-' + $tag + '-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $p | Out-Null
    return $p
}
function Stamp { return (Get-Date).ToString('yyyyMMdd-HHmmss') }

function Find-Hub {
    if ($HubRoot) {
        if (Test-Path -LiteralPath $HubRoot) { return (Resolve-Path -LiteralPath $HubRoot).ProviderPath }
        Fail 1 ('ไม่เจอแฟ้มคลังสกิลที่ ' + $HubRoot)
    }
    foreach ($d in Get-PSDrive -PSProvider FileSystem) {
        foreach ($rel in @("My Drive\WORK 🎬\$HubName", "My Drive\$HubName", "ไดรฟ์ของฉัน\WORK 🎬\$HubName", "ไดรฟ์ของฉัน\$HubName")) {
            $p = Join-Path $d.Root $rel
            if (Test-Path -LiteralPath $p) { return $p }
        }
        $sc = Join-Path $d.Root '.shortcut-targets-by-id'
        if (Test-Path -LiteralPath $sc) {
            $hit = Get-ChildItem -LiteralPath $sc -Directory -ErrorAction SilentlyContinue |
                ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq $HubName } } |
                Select-Object -First 1
            if ($hit) { return $hit.FullName }
        }
    }
    Fail 1 ('ไม่เจอแฟ้ม "' + $HubName + '" ในเครื่อง: เปิดโปรแกรม Google Drive และเพิ่มทางลัดของแฟ้มนี้ไว้ใน My Drive (หรือตั้ง -HubRoot)')
}

function Test-SkillName([string]$name) {
    if ($name -notmatch '^[a-z0-9][a-z0-9-]{0,63}$') { Fail 1 ('ชื่อสกิลไม่ถูกต้อง: "' + $name + '" (ใช้ a-z 0-9 และ - เท่านั้น)') }
}

# Files that make up a skill (no caches, no version file), with paths relative to the skill folder.
function Get-SkillFiles([string]$dir) {
    $root = (Resolve-Path -LiteralPath $dir).ProviderPath.TrimEnd('\')
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($f in Get-ChildItem -LiteralPath $root -Recurse -File -Force) {
        $rel = $f.FullName.Substring($root.Length + 1)
        $skip = $false
        foreach ($part in $rel.Split('\')) { if ($SkipDirs -contains $part) { $skip = $true } }
        if ($skip -or $f.Extension -eq '.pyc' -or $rel -eq $ManifestName -or $rel -eq $PendingName) { continue }
        $list.Add([pscustomobject]@{ Rel = $rel.Replace('\', '/'); Full = $f.FullName; Length = $f.Length; Ext = $f.Extension.ToLowerInvariant(); Name = $f.Name })
    }
    return , $list
}
function Get-SkillHash($files) {
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($f in $files) { $lines.Add($f.Rel + '|' + (Get-FileHash -LiteralPath $f.Full -Algorithm SHA256).Hash) }
    $lines.Sort([StringComparer]::Ordinal)
    $sha = [Security.Cryptography.SHA256]::Create()
    return (($sha.ComputeHash($Utf8.GetBytes(($lines -join "`n"))) | ForEach-Object { $_.ToString('x2') }) -join '')
}
function Decode-B64Url([string]$s) {
    $s = $s.Replace('-', '+').Replace('_', '/')
    while ($s.Length % 4) { $s += '=' }
    try { return [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($s)) } catch { return '' }
}

# Everything that must hold before a skill is shared or installed.
function Test-Skill([string]$dir, [string]$name) {
    $problems = New-Object System.Collections.Generic.List[string]
    $md = Join-Path $dir 'SKILL.md'
    if (-not (Test-Path -LiteralPath $md)) { $problems.Add('ไม่มีไฟล์ SKILL.md'); return , $problems }
    $text = [IO.File]::ReadAllText($md, [Text.Encoding]::UTF8)
    $m = [regex]::Match($text, '^\uFEFF?---\r?\n(.*?)\r?\n---', 'Singleline')
    if (-not $m.Success) { $problems.Add('SKILL.md ไม่มีส่วนหัว --- name / description ---') }
    else {
        $fm = $m.Groups[1].Value
        $n = [regex]::Match($fm, '(?m)^name:\s*(.+?)\s*$')
        if (-not $n.Success -or $n.Groups[1].Value.Trim('"', "'") -ne $name) { $problems.Add('ชื่อใน SKILL.md (name:) ต้องเป็น ' + $name) }
        if (-not [regex]::IsMatch($fm, '(?m)^description:\s*\S')) { $problems.Add('SKILL.md ไม่มี description') }
    }
    $files = Get-SkillFiles $dir
    if ($files.Count -gt $MaxFiles) { $problems.Add('ไฟล์เยอะเกินไป (' + $files.Count + ' ไฟล์ เกิน ' + $MaxFiles + ')') }
    $total = 0; foreach ($f in $files) { $total += $f.Length }
    if ($total -gt $MaxBytes) { $problems.Add('ขนาดรวมใหญ่เกินไป (' + [math]::Round($total / 1MB, 1) + ' MB เกิน ' + ($MaxBytes / 1MB) + ' MB)') }
    foreach ($f in $files) {
        if ($Blocked -contains $f.Ext) { $problems.Add('ไฟล์ประเภทที่ไม่อนุญาต: ' + $f.Rel) }
        if ($f.Name -match '^(\.env(\..+)?|id_rsa.*|credentials.*\.json|service[-_]?account.*\.json)$' -and $f.Name -notmatch '\.(example|sample)$') { $problems.Add('ไฟล์ที่อาจมีรหัสลับ: ' + $f.Rel) }
        if ($f.Length -gt 3MB -or -not ($TextExt -contains $f.Ext)) { continue }
        $body = [IO.File]::ReadAllText($f.Full, [Text.Encoding]::UTF8)
        foreach ($p in $SecretPatterns) { if ([regex]::IsMatch($body, $p.re)) { $problems.Add('เจอ ' + $p.what + ' ใน ' + $f.Rel + ' (ห้ามใส่รหัสลับในสกิล)') } }
        # Supabase keys are JWTs: the public "anon" key is fine, anything else (service_role) is not.
        foreach ($j in [regex]::Matches($body, 'eyJ[A-Za-z0-9_-]{10,}\.(eyJ[A-Za-z0-9_-]{10,})\.[A-Za-z0-9_-]{10,}')) {
            $payload = Decode-B64Url $j.Groups[1].Value
            if ($payload -notmatch '"role"\s*:\s*"anon"') { $problems.Add('เจอ token ที่ไม่ใช่ anon key ใน ' + $f.Rel + ' (ห้ามใส่รหัสลับในสกิล)'); break }
        }
    }
    return , $problems
}

function Get-HubVersions([string]$hub, [string]$name) {
    $dir = Join-Path $hub $name
    $out = New-Object System.Collections.Generic.List[object]
    if (-not (Test-Path -LiteralPath $dir)) { return , $out }
    foreach ($j in Get-ChildItem -LiteralPath $dir -File) {
        $m = [regex]::Match($j.Name, '^' + [regex]::Escape($name) + '_v(\d+)\.json$')
        if (-not $m.Success) { continue }
        $zip = Join-Path $dir ($j.BaseName + '.zip')
        $man = Read-Json $j.FullName
        if (-not (Test-Path -LiteralPath $zip) -or -not $man) { continue }
        $out.Add([pscustomobject]@{ Version = [int]$m.Groups[1].Value; Zip = $zip; Manifest = $man })
    }
    $sorted = New-Object System.Collections.Generic.List[object]
    foreach ($v in ($out | Sort-Object Version)) { $sorted.Add($v) }
    return , $sorted
}
function Get-Latest($versions) { if ($versions.Count) { return $versions[$versions.Count - 1] } return $null }

# Local state of one skill: installed?, which hub version it came from, edited since?
function Get-LocalState([string]$name) {
    $dir = Join-Path $SkillsRoot $name
    if (-not (Test-Path -LiteralPath (Join-Path $dir 'SKILL.md'))) { return [pscustomobject]@{ Dir = $dir; Installed = $false; Version = 0; Modified = $false; Manifest = $null; Hash = '' } }
    $man = Read-Json (Join-Path $dir $ManifestName)
    $hash = Get-SkillHash (Get-SkillFiles $dir)
    $ver = [int](Prop $man 'version' 0)
    $modified = (-not $man) -or ((Prop $man 'hash' '') -ne $hash)
    return [pscustomobject]@{ Dir = $dir; Installed = $true; Version = $ver; Modified = $modified; Manifest = $man; Hash = $hash }
}

function Expand-Version($entry, [string]$name) {
    $tmp = New-TempDir 'unzip'
    try { [IO.Compression.ZipFile]::ExtractToDirectory($entry.Zip, $tmp) }
    catch { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue; Fail 1 ('เปิดไฟล์ ' + (Split-Path $entry.Zip -Leaf) + ' ไม่ได้ (ไฟล์อาจยังโหลดจาก Drive ไม่เสร็จ)') }
    $dir = Join-Path $tmp $name
    if (-not (Test-Path -LiteralPath $dir)) { Fail 1 ('ใน zip ไม่มีแฟ้ม ' + $name) }
    return $dir
}

# HUB-INFO.json in a skill folder: Thai name/description for the web page, and where its preview picture comes from.
#   { "title": "...", "about": "...", "kind": "work" | "tool", "preview": "latest-story-cover" }
function Get-HubInfo([string]$dir) {
    $i = Read-Json (Join-Path $dir $InfoName)
    return [pscustomobject]@{
        title = ([string](Prop $i 'title' '')).Trim(); about = ([string](Prop $i 'about' '')).Trim()
        kind = $(if ((Prop $i 'kind' '') -eq 'tool') { 'tool' } else { 'work' }); preview = [string](Prop $i 'preview' '')
        maintainers = @(@(Prop $i 'maintainers' @()) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ } | Select-Object -Unique)
    }
}

# Who may send new versions. The hub's newest version is the authority (a local file cannot grant rights);
# skills without a list, and brand-new skills, belong to the admins.
function Get-Maintainers($latest) {
    $m = @(@(Prop (Prop $latest 'Manifest') 'maintainers' @()) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
    if ($m.Count) { return , $m }
    return , @($Admins)
}

# Story folders in "1.การ์ตูนเรื่องสั้น AI" (next to the hub in WORK 🎬), also inside its "ลงแล้ว" folder, newest number first.
function Get-StoryDirs([string]$hub) {
    $parent = Split-Path $hub -Parent
    $stories = Get-ChildItem -LiteralPath $parent -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name.Trim() -like "$StoryFolderName*" } | Select-Object -First 1
    if (-not $stories) { return @() }
    $dirs = @(Get-ChildItem -LiteralPath $stories.FullName -Directory -ErrorAction SilentlyContinue)
    foreach ($p in @($dirs | Where-Object { $_.Name -match 'ลง(แ|เเ)ล้ว' })) { $dirs += @(Get-ChildItem -LiteralPath $p.FullName -Directory -ErrorAction SilentlyContinue) }
    return @($dirs | ForEach-Object {
        $m = [regex]::Match($_.Name, '^\s*(\d+)\s*\.')
        if ($m.Success -and [int]$m.Groups[1].Value -gt 0) { [pscustomobject]@{ No = [int]$m.Groups[1].Value; Dir = $_ } }
    } | Sort-Object No -Descending | ForEach-Object { $_.Dir })
}

function Find-LatestCover([string]$hub) {
    foreach ($d in (Get-StoryDirs $hub)) {
        $pics = @(Get-ChildItem -LiteralPath $d.FullName -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^\.(png|jpe?g)$' -and $_.Name -like 'ปก*' })
        $pick = @($pics | Where-Object { $_.Name -like '*YouTube*' }) + $pics | Select-Object -First 1
        if ($pick) { return $pick }
    }
    return $null
}

function Find-Ffmpeg([string]$name) {
    $c = Get-Command $name -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    $w = Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages') -Recurse -Filter ($name + '.exe') -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($w) { return $w.FullName }
    return ''
}

# Scene pictures from the newest story's horizontal clip: 8 frames spread through the story (titles at the
# very start and end are skipped). The one with the most detail (largest file: characters + background) is
# the default; people pick another in the window, Claude by looking at them.
function Get-SceneCandidates([string]$hub) {
    $ff = Find-Ffmpeg 'ffmpeg'; $fp = Find-Ffmpeg 'ffprobe'
    if (-not $ff -or -not $fp) { return [pscustomobject]@{ Files = @(); Reason = 'เครื่องนี้ไม่มีโปรแกรม ffmpeg (ใช้ดึงภาพจากคลิป) เลือกรูปเองได้' } }
    foreach ($d in (Get-StoryDirs $hub)) {
        $mp4 = Get-ChildItem -LiteralPath $d.FullName -File -Filter '*.mp4' -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '*แนวนอน*' } | Select-Object -First 1
        if (-not $mp4) { continue }
        $dur = 0.0
        try { $dur = [double]::Parse(((& $fp -v error -show_entries format=duration -of csv=p=0 $mp4.FullName) | Select-Object -First 1), [Globalization.CultureInfo]::InvariantCulture) } catch { }
        if ($dur -le 5) { continue }
        $out = New-TempDir 'scenes'
        $files = New-Object System.Collections.Generic.List[string]
        for ($i = 0; $i -lt 8; $i++) {
            $at = [string]::Format([Globalization.CultureInfo]::InvariantCulture, '{0:0.00}', $dur * (0.12 + 0.76 * $i / 7))
            $f = Join-Path $out ('scene' + $i + '.jpg')
            & $ff -v error -y -ss $at -i $mp4.FullName -frames:v 1 -q:v 3 -vf 'scale=1280:-2' $f 2>$null
            if (Test-Path -LiteralPath $f) { $files.Add($f) }
        }
        if ($files.Count) {
            $best = $files | Sort-Object { (Get-Item -LiteralPath $_).Length } -Descending | Select-Object -First 1
            return [pscustomobject]@{ Files = @($files); Best = $best; Story = $d.Name.Trim(); Reason = '' }
        }
    }
    return [pscustomobject]@{ Files = @(); Reason = 'ไม่เจอคลิปแนวนอนของเรื่องล่าสุด เลือกรูปเองได้' }
}
# A web-sized JPEG copy of the picture (max 1280 px wide), so the page loads fast.
function Save-Preview([string]$src, [string]$dest) {
    Add-Type -AssemblyName System.Drawing
    # Drive folder names can end with a space, which System.Drawing cannot open: read a plain temp copy.
    $copy = Join-Path ([IO.Path]::GetTempPath()) ('skillhub-img-' + [guid]::NewGuid().ToString('N') + [IO.Path]::GetExtension($src))
    Copy-Item -LiteralPath $src -Destination $copy
    try { $img = [Drawing.Image]::FromFile($copy) } catch { Remove-Item -LiteralPath $copy -Force -ErrorAction SilentlyContinue; throw 'เปิดไฟล์ภาพไม่ได้' }
    try {
        $scale = [math]::Min(1.0, 1280.0 / [math]::Max($img.Width, 1))
        $w = [int][math]::Max(1, [math]::Round($img.Width * $scale)); $h = [int][math]::Max(1, [math]::Round($img.Height * $scale))
        $bmp = New-Object Drawing.Bitmap $w, $h
        try {
            $g = [Drawing.Graphics]::FromImage($bmp)
            $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $g.Clear([Drawing.Color]::Black); $g.DrawImage($img, 0, 0, $w, $h); $g.Dispose()
            $codec = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
            $q = New-Object Drawing.Imaging.EncoderParameters 1
            $q.Param[0] = New-Object Drawing.Imaging.EncoderParameter ([Drawing.Imaging.Encoder]::Quality), ([long]82)
            $bmp.Save($dest, $codec, $q)
        } finally { $bmp.Dispose() }
    } finally { $img.Dispose(); Remove-Item -LiteralPath $copy -Force -ErrorAction SilentlyContinue }
    if ((Get-Item -LiteralPath $dest).Length -gt 1.4MB) { Remove-Item -LiteralPath $dest -Force; throw 'ภาพใหญ่เกินไปหลังย่อแล้ว' }
}

function Resolve-PreviewSource([string]$hub, $info) {
    if ($NoImage) { return $null }
    if ($Image) {
        if (-not (Test-Path -LiteralPath $Image -PathType Leaf)) { Fail 1 ('ไม่เจอไฟล์ภาพ ' + $Image) }
        if ([IO.Path]::GetExtension($Image) -notmatch '^\.(png|jpe?g|bmp)$') { Fail 1 'ภาพต้องเป็น .png หรือ .jpg' }
        return (Resolve-Path -LiteralPath $Image).ProviderPath
    }
    if ($info.preview -eq 'latest-story-cover') { $c = Find-LatestCover $hub; if ($c) { return $c.FullName } }
    if ($info.preview -eq 'latest-story-scene') { $sc = Get-SceneCandidates $hub; if ($sc.Files.Count) { return $sc.Best } }
    return $null
}

function Get-Config { $c = Read-Json $ConfigPath; if ($c) { return $c } return [pscustomobject]@{} }

# Unsent edit notes ("- 2026-12-05 ข้อความ" per line) kept beside the skill until the next publish.
function Get-Pending([string]$dir) {
    $f = Join-Path $dir $PendingName
    if (-not (Test-Path -LiteralPath $f)) { return @() }
    return @([IO.File]::ReadAllLines($f, [Text.Encoding]::UTF8) | Where-Object { $_ -match '^\s*-\s*\S' } | ForEach-Object { $_.Trim() })
}

function Copy-SkillFiles([string]$from, [string]$to) {
    New-Item -ItemType Directory -Path $to -Force | Out-Null
    $files = Get-SkillFiles $from
    foreach ($f in $files) {
        $dest = Join-Path $to ($f.Rel.Replace('/', '\'))
        New-Item -ItemType Directory -Path (Split-Path $dest -Parent) -Force | Out-Null
        Copy-Item -LiteralPath $f.Full -Destination $dest -Force
    }
}

# After teamflow-skill-hub is installed: hook up the web buttons; on the first-run double-click also say so in a window.
function Complete-HubInstall {
    if ($Skill -ne $HubSkill) { return }
    $target = Join-Path (Join-Path $SkillsRoot $HubSkill) 'skillhub.ps1'
    $ok = $false
    try { if (Test-Path -LiteralPath $target) { Register-Link $target; $ok = $true } } catch { }
    $Script:Out.buttons = $ok
    if ($FirstRun) {
        Add-Type -AssemblyName System.Windows.Forms
        $msg = $(if ($ok) { "ติดตั้งตัวช่วยคลังสกิลเรียบร้อย`n`nตอนนี้กดปุ่มในหน้าเว็บ Team Flow › คลังสกิล ได้เลย (ติดตั้ง / อัปเดต / ส่งเวอร์ชันใหม่)`nครั้งแรกเบราว์เซอร์จะถามว่าเปิดตัวช่วยไหม ให้กดอนุญาต (ติ๊ก 'อนุญาตเสมอ' ได้)" } else { 'ติดตั้งตัวช่วยแล้ว แต่ผูกปุ่มบนเว็บไม่สำเร็จ ลองดับเบิลคลิกไฟล์นี้อีกครั้ง' })
        [void][Windows.Forms.MessageBox]::Show($msg, 'คลังสกิลทีม', 'OK', $(if ($ok) { 'Information' } else { 'Warning' }))
    }
}

# "ติดตั้งครั้งแรก.cmd" at the top of the hub: a new computer double-clicks it once.
function Write-FirstRunFile([string]$hub) {
    $cmd = "@echo off`r`n" +
        "rem Team Flow skill library: first-time setup on this computer (installs the helper and the web buttons)`r`n" +
        "powershell -NoProfile -ExecutionPolicy Bypass -File `"%~dp0skillhub.ps1`" install $HubSkill -FirstRun`r`n" +
        "if errorlevel 1 pause`r`n"
    [IO.File]::WriteAllText((Join-Path $hub $FirstRunName), $cmd, (New-Object Text.ASCIIEncoding))
}
# ---- Web buttons ---------------------------------------------------------------------------
# The skill library page links to teamflow-skill:<action>; Windows hands the link to this script ("link").
# Only these exact shapes are accepted, nothing from the link is ever run as a command.
function Read-Link([string]$link) {
    $m = [regex]::Match($link, '^' + $LinkScheme + ':(?://)?(install|publish|new)(?:/([a-z0-9][a-z0-9-]{0,63}))?(?:/v(\d{1,5}))?/?$')
    if (-not $m.Success) { return $null }
    $action = $m.Groups[1].Value; $name = $m.Groups[2].Value
    if ($action -ne 'new' -and -not $name) { return $null }
    if ($action -eq 'new' -and $name) { return $null }
    if ($m.Groups[3].Success -and $action -ne 'install') { return $null }
    return [pscustomobject]@{ action = $action; skill = $name; version = $(if ($m.Groups[3].Success) { [int]$m.Groups[3].Value } else { 0 }) }
}

function Register-Link([string]$scriptPath) {
    $base = 'HKCU:\Software\Classes\' + $LinkScheme
    $exe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    New-Item -Path ($base + '\shell\open\command') -Force | Out-Null
    Set-Item -Path $base -Value 'URL:Team Flow คลังสกิล'
    Set-ItemProperty -Path $base -Name 'URL Protocol' -Value ''
    Set-Item -Path ($base + '\shell\open\command') -Value ('"' + $exe + '" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $scriptPath + '" link -Url "%1"')
}

# Runs this script for one command and reads its JSON, so a failure shows in the window instead of closing it.
function Invoke-Self([string[]]$cmdArgs) {
    $exe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $extra = @('-SkillsRoot', $SkillsRoot, '-BackupRoot', $BackupRoot, '-ConfigPath', $ConfigPath)
    if ($HubRoot) { $extra += @('-HubRoot', $HubRoot) }
    $prev = [Console]::OutputEncoding; [Console]::OutputEncoding = $Utf8
    try { $text = (& $exe -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath @cmdArgs -Json @extra 2>$null | Out-String) } finally { [Console]::OutputEncoding = $prev }
    $code = $LASTEXITCODE
    $obj = $null; try { $obj = $text | ConvertFrom-Json } catch { }
    if (-not $obj) { $obj = [pscustomobject]@{ ok = $false; error = 'ตัวช่วยทำงานผิดพลาด' } }
    return [pscustomobject]@{ Code = $code; Out = $obj }
}

function Initialize-Ui {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    try { Add-Type -Namespace SkillHub -Name Dpi -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();' -ErrorAction Stop; [void][SkillHub.Dpi]::SetProcessDPIAware() } catch { }
    [Windows.Forms.Application]::EnableVisualStyles()
    $Script:UiFont = New-Object Drawing.Font('Leelawadee UI', 10)
    if ($Script:UiFont.Name -ne 'Leelawadee UI') { $Script:UiFont = New-Object Drawing.Font('Tahoma', 10) }
}
function Show-Box([string]$text, [string]$kind = 'info') {
    $icon = @{ info = 'Information'; warn = 'Warning'; error = 'Error' }[$kind]
    [void][Windows.Forms.MessageBox]::Show($text, 'คลังสกิลทีม', 'OK', $icon)
}
function Ask-Box([string]$text) { return ([Windows.Forms.MessageBox]::Show($text, 'คลังสกิลทีม', 'YesNo', 'Question') -eq 'Yes') }

function New-Label($form, [string]$text, [int]$x, [int]$y, [int]$w, [int]$h = 24, [bool]$bold = $false) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $text; $l.Location = New-Object Drawing.Point($x, $y); $l.Size = New-Object Drawing.Size($w, $h)
    if ($bold) { $l.Font = New-Object Drawing.Font($Script:UiFont, [Drawing.FontStyle]::Bold) }
    $form.Controls.Add($l); return $l
}
function New-Form([string]$title, [int]$w, [int]$h) {
    $f = New-Object Windows.Forms.Form
    $f.Text = $title; $f.Font = $Script:UiFont; $f.ClientSize = New-Object Drawing.Size($w, $h)
    $f.StartPosition = 'CenterScreen'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.TopMost = $true
    return $f
}
function Add-Buttons($form, [string]$okText, [int]$y) {
    $ok = New-Object Windows.Forms.Button; $ok.Text = $okText; $ok.Size = New-Object Drawing.Size(130, 34)
    $ok.Location = New-Object Drawing.Point(($form.ClientSize.Width - 290), $y); $ok.DialogResult = 'OK'
    $no = New-Object Windows.Forms.Button; $no.Text = 'ยกเลิก'; $no.Size = New-Object Drawing.Size(130, 34)
    $no.Location = New-Object Drawing.Point(($form.ClientSize.Width - 150), $y); $no.DialogResult = 'Cancel'
    $form.Controls.AddRange(@($ok, $no)); $form.AcceptButton = $ok; $form.CancelButton = $no
    return $ok
}
# Author box: remembered name, or a pick from the team.
function Add-AuthorBox($form, [int]$y) {
    [void](New-Label $form 'ชื่อคนส่ง' 16 ($y + 4) 110)
    $c = New-Object Windows.Forms.ComboBox; $c.Location = New-Object Drawing.Point(130, $y); $c.Size = New-Object Drawing.Size(200, 28)
    [void]$c.Items.AddRange(@('บอม', 'พลอย'))
    $c.Text = [string](Prop (Get-Config) 'author' '')
    $form.Controls.Add($c); return $c
}
function Add-Picture($form, [string]$path, [int]$y, $candidates = @()) {
    $box = New-Object Windows.Forms.PictureBox; $box.Location = New-Object Drawing.Point(16, $y); $box.Size = New-Object Drawing.Size(256, 144)
    $box.SizeMode = 'Zoom'; $box.BorderStyle = 'FixedSingle'
    $check = New-Object Windows.Forms.CheckBox; $check.Location = New-Object Drawing.Point(286, $y); $check.Size = New-Object Drawing.Size(300, 26); $check.Text = 'แนบภาพนี้เป็นภาพตัวอย่าง'
    $pick = New-Object Windows.Forms.Button; $pick.Location = New-Object Drawing.Point(286, ($y + 34)); $pick.Size = New-Object Drawing.Size(170, 32); $pick.Text = 'เลือกรูปอื่น…'
    $name = New-Object Windows.Forms.Label; $name.Location = New-Object Drawing.Point(286, ($y + 74)); $name.Size = New-Object Drawing.Size(320, 66)
    $state = [pscustomobject]@{ Path = ''; Check = $check }
    $show = {
        param($p)
        $state.Path = $p
        if ($box.Image) { $box.Image.Dispose(); $box.Image = $null }
        if ($p) {
            try { $bytes = [IO.File]::ReadAllBytes($p); $box.Image = [Drawing.Image]::FromStream((New-Object IO.MemoryStream(, $bytes))) } catch { }
            $name.Text = Split-Path $p -Leaf; $check.Checked = $true; $check.Enabled = $true
        } else { $name.Text = 'ไม่มีภาพ'; $check.Checked = $false; $check.Enabled = $false }
    }.GetNewClosure()
    $pick.Add_Click({
        $d = New-Object Windows.Forms.OpenFileDialog; $d.Filter = 'ภาพ (*.png;*.jpg;*.jpeg)|*.png;*.jpg;*.jpeg'
        if ($d.ShowDialog() -eq 'OK') { & $show $d.FileName }
    }.GetNewClosure())
    $form.Controls.AddRange(@($box, $check, $pick, $name))
    $x = 16
    foreach ($c in @($candidates | Select-Object -First 8)) {
        $t = New-Object Windows.Forms.PictureBox; $t.Location = New-Object Drawing.Point($x, ($y + 150)); $t.Size = New-Object Drawing.Size(72, 40)
        $t.SizeMode = 'Zoom'; $t.BorderStyle = 'FixedSingle'; $t.Cursor = [Windows.Forms.Cursors]::Hand; $t.Tag = [string]$c
        try { $bytes = [IO.File]::ReadAllBytes([string]$c); $t.Image = [Drawing.Image]::FromStream((New-Object IO.MemoryStream(, $bytes))) } catch { }
        $t.Add_Click({ param($s, $e) & $show ([string]$s.Tag) }.GetNewClosure())
        $form.Controls.Add($t); $x += 76
    }
    & $show $path
    return $state
}

function Show-Install($link) {
    $label = $link.skill + $(if ($link.version) { ' v' + $link.version } else { '' })
    $args1 = @('install', $link.skill); if ($link.version) { $args1 += @('-Version', [string]$link.version) }
    $r = Invoke-Self $args1
    if ($r.Code -eq 3) {
        if (-not (Ask-Box ('เครื่องนี้แก้สกิล ' + $link.skill + ' ไว้และยังไม่ได้ส่งขึ้นคลัง' + "`n`n" + 'ถ้าติดตั้ง ' + $label + ' ทับ งานที่แก้จะถูกเก็บไว้ในแฟ้มสำรอง (skill-backups) แต่จะไม่อยู่ในสกิลแล้ว' + "`n`n" + 'ติดตั้งทับเลยไหม? (ถ้าอยากเก็บงานไว้ ให้กด "ส่งเวอร์ชันใหม่" ก่อน)'))) { return }
        $r = Invoke-Self ($args1 + '-Force')
    }
    if ($r.Code -eq 0) {
        $msg = $(if ($r.Out.PSObject.Properties['already'] -and $r.Out.already) { $link.skill + ' v' + $r.Out.version + ' ติดตั้งอยู่แล้ว (เป็นเวอร์ชันเดียวกับในคลัง ไม่ต้องทำอะไร)' }
            elseif ($r.Out.PSObject.Properties['backup'] -and $r.Out.backup) { 'ติดตั้ง ' + $link.skill + ' v' + $r.Out.version + ' แล้ว (สำรองของเดิมไว้ให้แล้ว)' }
            else { 'ติดตั้ง ' + $link.skill + ' v' + $r.Out.version + ' แล้ว' })
        Show-Box ($msg + "`n`nเปิดแชทใหม่ใน Claude เพื่อใช้สกิลเวอร์ชันนี้")
    } else { Show-Box ('ติดตั้งไม่สำเร็จ: ' + $r.Out.error) 'error' }
}

function Show-Publish([string]$name, [bool]$isNew = $false) {
    $st = Invoke-Self @('status')
    $row = @($st.Out.skills) | Where-Object { $_.skill -eq $name } | Select-Object -First 1
    if (-not $isNew) {
        if ($st.Code -ne 0) { Show-Box ('อ่านคลังไม่ได้: ' + $st.Out.error) 'error'; return }
        if (-not $row -or $row.state -eq 'not_installed') { Show-Box ('เครื่องนี้ยังไม่มีสกิล ' + $name + ' ให้กด "ติดตั้ง" ก่อน') 'warn'; return }
        if ($row.state -eq 'edited_and_behind') { Show-Box ('คลังมี ' + $name + ' v' + $row.latest_version + ' ของ ' + $row.latest_author + ' ที่ใหม่กว่าเครื่องนี้' + "`n`n" + 'ให้ Claude รวมงานก่อน โดยบอก Claude ว่า "รวมสกิล ' + $name + ' กับเวอร์ชันล่าสุดในคลัง" แล้วค่อยกดส่งใหม่') 'warn'; return }
        if ($row.state -ne 'edited') { Show-Box ('เครื่องนี้ไม่ได้แก้ ' + $name + ' (เวอร์ชัน v' + $row.local_version + ') ไม่มีอะไรต้องส่ง') ; return }
    }
    $ch = Invoke-Self @('changes', $name)
    if ($ch.Out.PSObject.Properties['base_dir'] -and $ch.Out.base_dir) { Remove-Item -LiteralPath (Split-Path $ch.Out.base_dir -Parent) -Recurse -Force -ErrorAction SilentlyContinue }
    $pending = @(); if ($ch.Out.PSObject.Properties['pending']) { $pending = @($ch.Out.pending) }
    $pv = Invoke-Self @('preview', $name)
    $title = $name; if ($pv.Out.PSObject.Properties['title'] -and $pv.Out.title) { $title = $pv.Out.title }
    $next = 1; if ($row) { $next = [int]$row.latest_version + 1 }

    $cands = @(); if ($pv.Out.PSObject.Properties['candidates']) { $cands = @($pv.Out.candidates) }
    $extra = $(if ($cands.Count) { 50 } else { 0 })
    $form = New-Form ('ส่ง ' + $title + ' v' + $next + ' ขึ้นคลัง') 640 (470 + $extra)
    [void](New-Label $form ($title + '  (' + $name + ')  →  v' + $next) 16 14 600 26 $true)
    [void](New-Label $form 'เวอร์ชันนี้เปลี่ยนอะไร (คนในทีมจะเห็นข้อความนี้บนเว็บ)' 16 48 600)
    $notes = New-Object Windows.Forms.TextBox; $notes.Multiline = $true; $notes.ScrollBars = 'Vertical'
    $notes.Location = New-Object Drawing.Point(16, 74); $notes.Size = New-Object Drawing.Size(608, 110)
    $notes.Text = ((@($pending) | ForEach-Object { '- ' + ($_ -replace '^\s*-\s*(\d{4}-\d\d-\d\d\s+)?', '') }) -join "`r`n")
    if (-not $notes.Text -and $isNew) { $notes.Text = '- เวอร์ชันแรกในคลัง' }
    $form.Controls.Add($notes)
    $form.Add_Shown({ $notes.SelectionStart = $notes.TextLength; $notes.SelectionLength = 0 }.GetNewClosure())
    $pic = Add-Picture $form $(if ($pv.Out.PSObject.Properties['image']) { [string]$pv.Out.image } else { '' }) 196 $cands
    $author = Add-AuthorBox $form (356 + $extra)
    [void](Add-Buttons $form 'ส่งขึ้นคลัง' (420 + $extra))
    $ok = $false
    while ($true) {
        if ($form.ShowDialog() -ne 'OK') { break }
        if (-not $author.Text.Trim()) { Show-Box 'ใส่ชื่อคนส่ง' 'warn'; continue }
        if (-not $notes.Text.Trim() -and -not (Ask-Box ('ยังไม่ได้เขียนว่าเวอร์ชันนี้เปลี่ยนอะไรในผลงาน (เช่น มุมกล้อง ท่าทางตัวละคร ลายเส้น)' + "`n`n" + 'ถ้าไม่มีอะไรที่เห็นในผลงานเปลี่ยน ก็ส่งได้เลย ส่งเลยไหม?'))) { continue }
        $ok = $true; break
    }
    if ($pv.Out.PSObject.Properties['candidates_dir'] -and $pv.Out.candidates_dir -and -not ($ok -and $pic.Check.Checked -and $pic.Path -like ([string]$pv.Out.candidates_dir + '*'))) { Remove-Item -LiteralPath ([string]$pv.Out.candidates_dir) -Recurse -Force -ErrorAction SilentlyContinue }
    if (-not $ok) { return }
    $a = @('publish', $name, '-Notes', $notes.Text.Trim(), '-Author', $author.Text.Trim())
    if ($pic.Check.Checked -and $pic.Path) { $a += @('-Image', $pic.Path) } else { $a += '-NoImage' }
    $r = Show-Progress ('ส่ง ' + $title + ' v' + $next + ' ขึ้นคลัง') @(@{ args = $a }) @('ตรวจไฟล์', 'แพ็กเป็น zip', 'ส่งขึ้นคลัง', 'เสร็จ') { param($r) Get-SendMessage $r $title $name }
    if ($pv.Out.PSObject.Properties['candidates_dir'] -and $pv.Out.candidates_dir) { Remove-Item -LiteralPath ([string]$pv.Out.candidates_dir) -Recurse -Force -ErrorAction SilentlyContinue }
}

# ---- Drawing helpers (windows) --------------------------------------------------------------
function New-Color([string]$hex, [int]$alpha = 255) { $c = [Drawing.ColorTranslator]::FromHtml($hex); return [Drawing.Color]::FromArgb($alpha, $c) }
function Enable-DoubleBuffer($control) {
    $control.GetType().GetProperty('DoubleBuffered', [Reflection.BindingFlags]'NonPublic,Instance').SetValue($control, $true, $null)
}
function New-RoundRect([float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
    $p = New-Object Drawing.Drawing2D.GraphicsPath; $d = $r * 2
    $p.AddArc($x, $y, $d, $d, 180, 90); $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90); $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $p.CloseFigure(); return $p
}
function Draw-Cloud($g, [float]$cx, [float]$cy, [float]$s, [Drawing.Color]$color) {
    $p = New-Object Drawing.Drawing2D.GraphicsPath; $p.FillMode = 'Winding'
    $p.AddEllipse($cx - 0.95 * $s, $cy - 0.15 * $s, 0.7 * $s, 0.7 * $s)
    $p.AddEllipse($cx - 0.5 * $s, $cy - 0.62 * $s, 1.0 * $s, 1.0 * $s)
    $p.AddEllipse($cx + 0.25 * $s, $cy - 0.25 * $s, 0.75 * $s, 0.75 * $s)
    $p.AddRectangle((New-Object Drawing.RectangleF(($cx - 0.6 * $s), ($cy + 0.1 * $s), (1.25 * $s), (0.45 * $s))))
    $b = New-Object Drawing.SolidBrush $color; $g.FillPath($b, $p); $b.Dispose(); $p.Dispose()
}
function Draw-Arrow($g, [float]$cx, [float]$cy, [float]$s, [Drawing.Color]$color) {
    $b = New-Object Drawing.SolidBrush $color
    $pts = [Drawing.PointF[]]@((New-Object Drawing.PointF($cx, ($cy - 0.45 * $s))), (New-Object Drawing.PointF(($cx - 0.34 * $s), ($cy - 0.04 * $s))), (New-Object Drawing.PointF(($cx + 0.34 * $s), ($cy - 0.04 * $s))))
    $g.FillPolygon($b, $pts); $g.FillRectangle($b, ($cx - 0.12 * $s), ($cy - 0.08 * $s), (0.24 * $s), (0.42 * $s)); $b.Dispose()
}
function Draw-Check($g, [float]$cx, [float]$cy, [float]$s, [Drawing.Color]$color, [float]$width) {
    $pen = New-Object Drawing.Pen($color, $width); $pen.StartCap = 'Round'; $pen.EndCap = 'Round'; $pen.LineJoin = 'Round'
    $pts = [Drawing.PointF[]]@((New-Object Drawing.PointF(($cx - 0.45 * $s), $cy)), (New-Object Drawing.PointF(($cx - 0.12 * $s), ($cy + 0.32 * $s))), (New-Object Drawing.PointF(($cx + 0.5 * $s), ($cy - 0.38 * $s))))
    $g.DrawLines($pen, $pts); $pen.Dispose()
}
function Draw-Cross($g, [float]$cx, [float]$cy, [float]$s, [Drawing.Color]$color, [float]$width) {
    $pen = New-Object Drawing.Pen($color, $width); $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
    $g.DrawLine($pen, ($cx - 0.4 * $s), ($cy - 0.4 * $s), ($cx + 0.4 * $s), ($cy + 0.4 * $s)); $g.DrawLine($pen, ($cx + 0.4 * $s), ($cy - 0.4 * $s), ($cx - 0.4 * $s), ($cy + 0.4 * $s)); $pen.Dispose()
}
function New-Text($parent, [string]$text, [int]$x, [int]$y, [int]$w, [int]$h, [float]$size = 10, [bool]$bold = $false, $color = $null) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $text; $l.Location = New-Object Drawing.Point($x, $y); $l.Size = New-Object Drawing.Size($w, $h); $l.BackColor = [Drawing.Color]::Transparent
    $l.Font = New-Object Drawing.Font($Script:UiFont.FontFamily, $size, $(if ($bold) { [Drawing.FontStyle]::Bold } else { [Drawing.FontStyle]::Regular }))
    if ($color) { $l.ForeColor = $color }
    $parent.Controls.Add($l); return $l
}
function New-FlatButton($parent, [string]$text, [int]$x, [int]$y, [int]$w, [int]$h, [bool]$primary) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $text; $b.Location = New-Object Drawing.Point($x, $y); $b.Size = New-Object Drawing.Size($w, $h)
    $b.FlatStyle = 'Flat'; $b.Cursor = [Windows.Forms.Cursors]::Hand
    if ($primary) { $b.BackColor = New-Color '#147391'; $b.ForeColor = [Drawing.Color]::White; $b.FlatAppearance.BorderSize = 0; $b.Font = New-Object Drawing.Font($Script:UiFont.FontFamily, 10, [Drawing.FontStyle]::Bold) }
    else { $b.BackColor = [Drawing.Color]::White; $b.ForeColor = New-Color '#1B2735'; $b.FlatAppearance.BorderColor = New-Color '#C6D4DF' }
    $parent.Controls.Add($b); return $b
}

# Runs this script for one command in the background and hands back its JSON (used by the progress window).
$Script:RunSelf = @'
param($exe, $script, [string[]]$a, [string[]]$extra)
[Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
$o = (& $exe -NoProfile -ExecutionPolicy Bypass -File $script @a -Json @extra 2>$null | Out-String)
[pscustomobject]@{ Text = $o; Code = $LASTEXITCODE }
'@
function ConvertFrom-SelfRun($raw) {
    $text = ''; $code = 1
    if ($raw) { $text = [string]$raw.Text; $code = [int]$raw.Code }
    $obj = $null; try { $obj = $text | ConvertFrom-Json } catch { }
    if (-not $obj) { $obj = [pscustomobject]@{ ok = $false; error = 'ตัวช่วยทำงานผิดพลาด' } }
    return [pscustomobject]@{ Code = $code; Out = $obj }
}

# The sending window (colours of the Team Flow website's night theme): a glowing ring fills while the
# work runs in the background, sparks rise into the cloud and the steps tick off. Jobs run one after
# another (@{ args = @(...); before = { ... } }); the first failure stops and shows the reason in red.
function Show-Progress([string]$title, $jobs, [string[]]$steps, [scriptblock]$describe) {
    # Rows top to bottom, kept apart: title 16–74, ring and glow 92–318, steps 372–410, message 430–520, button 532–570.
    $W = 560; $H = 590; $cx = 280.0; $cy = 205.0; $R = 78.0; $sy = 372.0
    $form = New-Object Windows.Forms.Form
    $form.Text = $title; $form.FormBorderStyle = 'None'; $form.ClientSize = New-Object Drawing.Size($W, $H)
    $form.StartPosition = 'CenterScreen'; $form.TopMost = $true; $form.ShowInTaskbar = $true; $form.KeyPreview = $true
    $form.BackColor = New-Color '#090E17'; $form.Font = $Script:UiFont
    Enable-DoubleBuffer $form
    $form.Region = New-Object Drawing.Region((New-RoundRect 0 0 $W $H 18))
    $rng = New-Object Random
    $S = @{ t0 = [DateTime]::UtcNow; t = 0.0; phase = 'run'; progress = 0.0; target = 0.02; job = 0; jobStart = [DateTime]::UtcNow
        ps = $null; handle = $null; result = $null; ok = $false; head = ''; body = ''; parts = (New-Object Collections.ArrayList); stars = @() }
    for ($i = 0; $i -lt 60; $i++) { $S.stars += , @([float]$rng.Next(0, $W), [float]$rng.Next(0, $H), ($rng.NextDouble() * 6.28), [float]($rng.NextDouble() * 1.8 + 0.7)) }
    $palette = @(@('#65DFFF', '#A0ECFF', '#73DCB1') | ForEach-Object { New-Color $_ })
    $fam = $Script:UiFont.FontFamily
    $fTitle = New-Object Drawing.Font($fam, 15, [Drawing.FontStyle]::Bold); $fSub = New-Object Drawing.Font($fam, 10)
    $fPct = New-Object Drawing.Font($fam, 11, [Drawing.FontStyle]::Bold); $fStep = New-Object Drawing.Font($fam, 9)
    $fHead = New-Object Drawing.Font($fam, 13, [Drawing.FontStyle]::Bold); $fBody = New-Object Drawing.Font($fam, 9.5)
    $sfC = New-Object Drawing.StringFormat; $sfC.Alignment = 'Center'
    # midnight.css: --primary #147391 / #65dfff, --text #edf4fc, --text-secondary #9aaec4, --border #233144, --success #73dcb1
    $cTealA = New-Color '#147391'; $cTealB = New-Color '#65DFFF'; $cRedA = New-Color '#E24B4A'; $cRedB = New-Color '#F09595'
    $cCloud = New-Color '#EDF4FC'; $cInk = New-Color '#147391'; $cSoft = New-Color '#9AAEC4'

    $close = New-Object Windows.Forms.Button
    $close.Size = New-Object Drawing.Size(150, 38); $close.Location = New-Object Drawing.Point((($W - 150) / 2), ($H - 58))
    $close.FlatStyle = 'Flat'; $close.FlatAppearance.BorderSize = 0; $close.BackColor = $cTealA; $close.ForeColor = [Drawing.Color]::White
    $close.Font = New-Object Drawing.Font($fam, 10, [Drawing.FontStyle]::Bold); $close.Cursor = [Windows.Forms.Cursors]::Hand
    $close.Visible = $false; $close.DialogResult = 'OK'; $form.Controls.Add($close); $form.AcceptButton = $close

    $exe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $extra = @('-SkillsRoot', $SkillsRoot, '-BackupRoot', $BackupRoot, '-ConfigPath', $ConfigPath)
    if ($HubRoot) { $extra += @('-HubRoot', $HubRoot) }

    $finish = {
        param([bool]$ok)
        $S.phase = 'done'; $S.ok = $ok
        if ($ok) { $S.target = 1.0 } else { $S.target = $S.progress }
        $m = $null; try { $m = & $describe $S.result } catch { }
        if (-not $m) { $m = @{ head = $(if ($ok) { 'เสร็จแล้ว' } else { 'ไม่สำเร็จ' }); body = '' } }
        $S.head = [string]$m.head; $S.body = [string]$m.body
        if ($ok) { $close.Text = 'เรียบร้อย' } else { $close.Text = 'ปิด'; $close.BackColor = New-Color '#A32D2D' }
        $close.Visible = $true; [void]$close.Focus()
    }
    $startJob = {
        $j = $jobs[$S.job]
        try { if ($j.ContainsKey('before') -and $j.before) { & $j.before } }
        catch { $S.result = [pscustomobject]@{ Code = 1; Out = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }; & $finish $false; return }
        $ps = [PowerShell]::Create()
        [void]$ps.AddScript($Script:RunSelf).AddArgument($exe).AddArgument($PSCommandPath).AddArgument([string[]]$j.args).AddArgument([string[]]$extra)
        $S.ps = $ps; $S.handle = $ps.BeginInvoke(); $S.jobStart = [DateTime]::UtcNow
    }

    $timer = New-Object Windows.Forms.Timer; $timer.Interval = 30
    $timer.Add_Tick({
        $now = [DateTime]::UtcNow; $S.t = ($now - $S.t0).TotalSeconds
        if ($S.phase -eq 'run' -and $S.handle) {
            $el = ($now - $S.jobStart).TotalSeconds
            $S.target = [math]::Min(0.96, ($S.job + [math]::Min($el / 1.6, 0.92)) / $jobs.Count)
            if ($S.handle.IsCompleted -and $el -ge 1.2) {
                $raw = $null; try { $raw = @($S.ps.EndInvoke($S.handle))[0] } catch { }
                $S.ps.Dispose(); $S.ps = $null; $S.handle = $null
                $S.result = ConvertFrom-SelfRun $raw
                if ($S.result.Code -ne 0) { & $finish $false }
                else { $S.job = $S.job + 1; if ($S.job -lt $jobs.Count) { & $startJob } else { & $finish $true } }
            }
        }
        $S.progress = $S.progress + ($S.target - $S.progress) * 0.09
        if ($S.phase -eq 'run') {
            for ($i = 0; $i -lt 2; $i++) {
                # Sparks rise beside the ring (never over the cloud or the percent) and fade before the title.
                $side = $(if ($rng.Next(0, 2) -eq 0) { -1 } else { 1 })
                [void]$S.parts.Add(@{ x = $cx + $side * ($R + 18 + $rng.Next(0, 18)); y = $cy + 30 + $rng.Next(0, 30); vx = ($rng.NextDouble() - 0.5) * 0.6; vy = -(1.1 + $rng.NextDouble() * 1.3)
                    life = 40 + $rng.Next(0, 20); max = 60; s = [float](2 + $rng.Next(0, 3)); c = $palette[$rng.Next(0, $palette.Count)] })
            }
        }
        for ($i = $S.parts.Count - 1; $i -ge 0; $i--) {
            $p = $S.parts[$i]; $p.x = $p.x + $p.vx; $p.y = $p.y + $p.vy; $p.life = $p.life - 1
            if ($p.life -le 0 -or $p.y -lt ($cy - $R - 10)) { $S.parts.RemoveAt($i) }
        }
        $form.Invalidate()
    })

    $form.Add_Paint({
        param($sender, $e)
        $g = $e.Graphics; $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'
        $t = $S.t; $fail = ($S.phase -eq 'done' -and -not $S.ok)
        $c1 = $(if ($fail) { $cRedA } else { $cTealA }); $c2 = $(if ($fail) { $cRedB } else { $cTealB })
        foreach ($st in $S.stars) {
            $a = [int](35 + 55 * (0.5 + 0.5 * [math]::Sin($t * 1.7 + $st[2])))
            $b = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb($a, 255, 255, 255)); $g.FillEllipse($b, $st[0], $st[1], $st[3], $st[3]); $b.Dispose()
        }
        $pulse = 0.5 + 0.5 * [math]::Sin($t * 2.2)
        $glow = $(if ($fail) { $c1 } else { $c2 })
        for ($k = 4; $k -ge 1; $k--) {
            $rr = $R + 6 + $k * 8; $a = [int]((5 - $k) * (3 + 2.5 * $pulse))
            $b = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb($a, $glow)); $g.FillEllipse($b, ($cx - $rr), ($cy - $rr), (2 * $rr), (2 * $rr)); $b.Dispose()
        }
        foreach ($p in $S.parts) {
            $a = [int](255 * [math]::Max(0.0, [math]::Min(1.0, $p.life / [double]$p.max * 1.3)))
            $b = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb($a, $p.c)); $g.FillEllipse($b, [float]$p.x, [float]$p.y, $p.s, $p.s); $b.Dispose()
        }
        $rect = New-Object Drawing.RectangleF(($cx - $R), ($cy - $R), (2 * $R), (2 * $R))
        $pt = New-Object Drawing.Pen((New-Color '#172334'), 11); $g.DrawEllipse($pt, $rect); $pt.Dispose()
        $lg = New-Object Drawing.Drawing2D.LinearGradientBrush($rect, $c1, $c2, [single]45)
        $pp = New-Object Drawing.Pen($lg, 11); $pp.StartCap = 'Round'; $pp.EndCap = 'Round'
        $g.DrawArc($pp, $rect, -90, [float](360 * [math]::Max(0.002, [math]::Min(1.0, $S.progress)))); $pp.Dispose(); $lg.Dispose()
        if ($S.phase -eq 'run') {
            $R2 = $R + 17; $rect2 = New-Object Drawing.RectangleF(($cx - $R2), ($cy - $R2), (2 * $R2), (2 * $R2)); $ang = [float](($t * 260) % 360)
            $pc = New-Object Drawing.Pen([Drawing.Color]::FromArgb(210, $c2), 3); $pc.StartCap = 'Round'; $pc.EndCap = 'Round'; $g.DrawArc($pc, $rect2, $ang, 46); $pc.Dispose()
            $pc = New-Object Drawing.Pen([Drawing.Color]::FromArgb(90, $c1), 2); $pc.StartCap = 'Round'; $pc.EndCap = 'Round'; $g.DrawArc($pc, $rect2, ($ang + 180), 28); $pc.Dispose()
        }
        $bob = $(if ($S.phase -eq 'run') { 3 * [math]::Sin($t * 3) } else { 0 })
        Draw-Cloud $g $cx ($cy - 12 + $bob) 34 $cCloud
        if ($S.phase -eq 'run') { Draw-Arrow $g $cx ($cy - 4 + $bob - 5 * [math]::Abs([math]::Sin($t * 4))) 27 $cInk }
        elseif ($S.ok) { Draw-Check $g $cx ($cy - 5) 26 $cInk 6 }
        else { Draw-Cross $g $cx ($cy - 5) 24 $cRedA 6 }
        $b = New-Object Drawing.SolidBrush $c2; if ($fail) { $b.Color = $cRedB }
        $g.DrawString(([string][math]::Round([math]::Min(1.0, $S.progress) * 100) + '%'), $fPct, $b, (New-Object Drawing.RectangleF(($cx - 50), ($cy + 26), 100, 24)), $sfC); $b.Dispose()
        $bw = New-Object Drawing.SolidBrush $cCloud
        $g.DrawString($title, $fTitle, $bw, (New-Object Drawing.RectangleF(10, 16, ($W - 20), 32)), $sfC)
        $n = $steps.Count; $done = $(if ($S.phase -eq 'done' -and $S.ok) { $n } else { [math]::Min($n - 1, [int][math]::Floor($S.progress * ($n - 1) + 0.05)) })
        $sub = $(if ($S.phase -eq 'run') { $steps[$done] + '…' } elseif ($S.ok) { 'สำเร็จ' } else { 'หยุดที่ขั้น "' + $steps[$done] + '"' })
        $bs = New-Object Drawing.SolidBrush ($(if ($fail) { $cRedB } else { $cSoft }))
        $g.DrawString($sub, $fSub, $bs, (New-Object Drawing.RectangleF(10, 50, ($W - 20), 24)), $sfC); $bs.Dispose()
        $x0 = 84.0; $x1 = $W - 84.0
        for ($i = 0; $i -lt $n - 1; $i++) {
            $xa = $x0 + ($x1 - $x0) * $i / ($n - 1); $xb = $x0 + ($x1 - $x0) * ($i + 1) / ($n - 1)
            $pl = New-Object Drawing.Pen($(if ($i + 1 -le $done) { $cTealA } else { New-Color '#233144' }), 3); $g.DrawLine($pl, ($xa + 12), $sy, ($xb - 12), $sy); $pl.Dispose()
        }
        for ($i = 0; $i -lt $n; $i++) {
            $x = $x0 + ($x1 - $x0) * $i / ($n - 1)
            if ($i -lt $done) {
                $b = New-Object Drawing.SolidBrush $cTealA; $g.FillEllipse($b, ($x - 11), ($sy - 11), 22, 22); $b.Dispose(); Draw-Check $g $x ($sy - 1) 12 ([Drawing.Color]::White) 2.5
            } elseif ($i -eq $done -and $fail) {
                $b = New-Object Drawing.SolidBrush $cRedA; $g.FillEllipse($b, ($x - 11), ($sy - 11), 22, 22); $b.Dispose(); Draw-Cross $g $x $sy 12 ([Drawing.Color]::White) 2.5
            } elseif ($i -eq $done) {
                $b = New-Object Drawing.SolidBrush (New-Color '#101824'); $g.FillEllipse($b, ($x - 11), ($sy - 11), 22, 22); $b.Dispose()
                $rr = 11 + 3 * $pulse; $pr = New-Object Drawing.Pen([Drawing.Color]::FromArgb(230, $cTealB), 2.5); $g.DrawEllipse($pr, ($x - $rr), ($sy - $rr), (2 * $rr), (2 * $rr)); $pr.Dispose()
            } else {
                $b = New-Object Drawing.SolidBrush (New-Color '#172334'); $g.FillEllipse($b, ($x - 9), ($sy - 9), 18, 18); $b.Dispose()
            }
            $bl = New-Object Drawing.SolidBrush ($(if ($i -le $done) { $cCloud } else { New-Color '#5D6F84' }))
            $g.DrawString($steps[$i], $fStep, $bl, (New-Object Drawing.RectangleF(($x - 64), ($sy + 18), 128, 22)), $sfC); $bl.Dispose()
        }
        if ($S.phase -eq 'done') {
            # The message sits on its own card under the steps so nothing draws over it.
            $card = New-RoundRect 28 428 ($W - 56) 92 12
            $bc = New-Object Drawing.SolidBrush (New-Color '#101824'); $g.FillPath($bc, $card); $bc.Dispose()
            $pc = New-Object Drawing.Pen((New-Color '#233144'), 1); $g.DrawPath($pc, $card); $pc.Dispose(); $card.Dispose()
            $bh = New-Object Drawing.SolidBrush ($(if ($S.ok) { New-Color '#73DCB1' } else { New-Color '#F5A3A3' }))
            $g.DrawString($S.head, $fHead, $bh, (New-Object Drawing.RectangleF(40, 438, ($W - 80), 28)), $sfC); $bh.Dispose()
            $bb = New-Object Drawing.SolidBrush $cSoft
            $g.DrawString($S.body, $fBody, $bb, (New-Object Drawing.RectangleF(44, 468, ($W - 88), 48)), $sfC); $bb.Dispose()
        }
        $bw.Dispose()
        $edge = New-RoundRect 0.75 0.75 ($W - 1.5) ($H - 1.5) 18; $pe = New-Object Drawing.Pen((New-Color '#233144'), 1.5); $g.DrawPath($pe, $edge); $pe.Dispose(); $edge.Dispose()
    })
    # Not "$s": PowerShell names ignore case, so it would hide the window state $S.
    $form.Add_FormClosing({ param($who, $e) if ($S.phase -eq 'run') { $e.Cancel = $true } })
    $form.Add_KeyDown({ param($who, $e) if ($S.phase -ne 'run' -and $e.KeyCode -eq 'Escape') { $form.Close() } })
    $form.Add_Shown({ & $startJob; $timer.Start() })
    $prevEnc = [Console]::OutputEncoding
    try { [void]$form.ShowDialog() }
    finally {
        $timer.Stop(); $timer.Dispose()
        if ($S.ps) { try { $S.ps.Stop() } catch { }; $S.ps.Dispose() }
        [Console]::OutputEncoding = $prevEnc; $form.Dispose()
    }
    return $S.result
}

function Get-SendMessage($r, [string]$title, [string]$name) {
    if ($r -and $r.Code -eq 0 -and $r.Out.PSObject.Properties['version']) {
        return @{ head = 'ส่งขึ้นคลังแล้ว!'; body = ($title + ' v' + $r.Out.version + ' อยู่ในคลังทีมแล้ว' + "`n" + 'Google Drive จะอัปโหลดภายใน 1–2 นาที แล้วการ์ดบนหน้าเว็บจะอัปเดตเอง') }
    }
    if ($r -and $r.Code -eq 2) { return @{ head = 'ต้องรวมงานก่อน'; body = ('มีคนส่งเวอร์ชันใหม่กว่าก่อนแล้ว บอก Claude ว่า "รวมสกิล ' + $name + ' กับเวอร์ชันล่าสุดในคลัง" แล้วค่อยส่งใหม่') } }
    $err = 'ตัวช่วยทำงานผิดพลาด'; if ($r -and $r.Out.PSObject.Properties['error']) { $err = [string]$r.Out.error }
    return @{ head = 'ส่งไม่สำเร็จ'; body = $err }
}

# Thai name, description, kind and maintainers for the web card, written into the skill (other fields kept).
function Write-SkillInfo([string]$dir, [string]$title, [string]$about, [string]$kind, [string[]]$owners) {
    $path = Join-Path $dir $InfoName
    $old = Read-Json $path
    $info = [ordered]@{}
    if ($old) { foreach ($pp in $old.PSObject.Properties) { $info[$pp.Name] = $pp.Value } }
    $info.title = $title.Trim(); $info.about = ($about -replace '\s+', ' ').Trim(); $info.kind = $kind
    $list = New-Object System.Collections.Generic.List[string]; foreach ($o in $owners) { if ($o.Trim()) { $list.Add($o.Trim()) } }
    $info.maintainers = $list
    Write-Json $path $info
}

# "เพิ่มสกิลใหม่เข้าคลัง": one window, two ways in — a skill already on this computer, or a zip dropped in.
function Show-New {
    $hub = $null; try { $hub = (Invoke-Self @('status')).Out.hub } catch { }
    $inHub = @(); if ($hub -and (Test-Path -LiteralPath $hub)) { $inHub = @(Get-ChildItem -LiteralPath $hub -Directory | ForEach-Object { $_.Name }) }
    $candidates = @()
    if (Test-Path -LiteralPath $SkillsRoot) {
        $candidates = @(Get-ChildItem -LiteralPath $SkillsRoot -Directory | Where-Object {
            $_.Name -match '^[a-z0-9][a-z0-9-]{0,63}$' -and $inHub -notcontains $_.Name -and (Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md'))
        } | ForEach-Object { $_.Name })
    }
    # Same colours as the website (midnight.css light: --primary #147391).
    $teal = New-Color '#147391'; $tealMid = New-Color '#2A9CC0'; $tealPale = New-Color '#E3F3F8'; $tealInk = New-Color '#0D4F63'
    $cardBg = New-Color '#F4F8FB'; $lineC = New-Color '#D5E1EA'; $muted = New-Color '#5F7185'; $ink = New-Color '#1B2735'
    $okC = New-Color '#3B6D11'; $badC = New-Color '#A32D2D'
    $st = @{ mode = ''; zip = ''; info = $null; image = ''; kind = 'work' }

    $form = New-Form 'เพิ่มสกิลใหม่เข้าคลังทีม' 720 652
    $form.BackColor = [Drawing.Color]::White; $form.AllowDrop = $true
    Enable-DoubleBuffer $form

    $head = New-Object Windows.Forms.Panel; $head.Location = New-Object Drawing.Point(0, 0); $head.Size = New-Object Drawing.Size(720, 70); $head.BackColor = $teal
    Enable-DoubleBuffer $head
    $head.Add_Paint({ param($s, $e) $e.Graphics.SmoothingMode = 'AntiAlias'; Draw-Cloud $e.Graphics 40 38 23 $tealPale; Draw-Arrow $e.Graphics 40 41 19 $teal })
    $form.Controls.Add($head)
    [void](New-Text $head 'เพิ่มสกิลใหม่เข้าคลังทีม' 78 12 600 28 14 $true ([Drawing.Color]::White))
    [void](New-Text $head 'เลือกสกิลที่มีในเครื่อง หรือลากไฟล์ zip มาวาง แล้วกรอกสิ่งที่จะโชว์บนเว็บ' 78 40 620 22 9.5 $false (New-Color '#BFEAF6'))

    [void](New-Text $form '1 · เลือกสกิล' 16 82 300 22 10 $true $muted)
    $paintCard = {
        param($s, $e)
        $e.Graphics.SmoothingMode = 'AntiAlias'
        $on = ($s.Tag -eq $st.mode)
        $pen = New-Object Drawing.Pen($(if ($on) { $tealMid } else { $lineC }), $(if ($on) { 2.5 } else { 1 }))
        $rr = New-RoundRect 1.5 1.5 ($s.Width - 3) ($s.Height - 3) 10; $e.Graphics.DrawPath($pen, $rr); $pen.Dispose(); $rr.Dispose()
    }
    $cardA = New-Object Windows.Forms.Panel; $cardA.Location = New-Object Drawing.Point(16, 108); $cardA.Size = New-Object Drawing.Size(336, 200); $cardA.BackColor = $cardBg; $cardA.Tag = 'local'
    $cardB = New-Object Windows.Forms.Panel; $cardB.Location = New-Object Drawing.Point(368, 108); $cardB.Size = New-Object Drawing.Size(336, 200); $cardB.BackColor = $cardBg; $cardB.Tag = 'zip'
    foreach ($c in @($cardA, $cardB)) { Enable-DoubleBuffer $c; $c.Region = New-Object Drawing.Region((New-RoundRect 0 0 $c.Width $c.Height 11)); $c.Add_Paint($paintCard); $form.Controls.Add($c) }
    [void](New-Text $cardA 'สกิลในเครื่องนี้' 14 10 300 24 10.5 $true $ink)
    [void](New-Text $cardA 'ติดตั้งไว้แล้ว แต่ยังไม่อยู่ในคลัง' 14 34 300 20 9 $false $muted)
    $list = New-Object Windows.Forms.ListBox; $list.Location = New-Object Drawing.Point(12, 60); $list.Size = New-Object Drawing.Size(312, 128)
    $list.BorderStyle = 'None'; $list.BackColor = $cardBg; $list.DrawMode = 'OwnerDrawFixed'; $list.ItemHeight = 30; $list.IntegralHeight = $false
    [void]$list.Items.AddRange([object[]]$candidates); $cardA.Controls.Add($list)
    $list.Add_DrawItem({
        param($s, $e)
        if ($e.Index -lt 0) { return }
        $sel = (($e.State -band [Windows.Forms.DrawItemState]::Selected) -ne 0)
        $bg = New-Object Drawing.SolidBrush ($(if ($sel) { $tealPale } else { $cardBg })); $e.Graphics.FillRectangle($bg, $e.Bounds); $bg.Dispose()
        $fb = New-Object Drawing.SolidBrush ($(if ($sel) { $tealInk } else { $ink }))
        $e.Graphics.DrawString([string]$s.Items[$e.Index], $s.Font, $fb, [float]($e.Bounds.X + 10), [float]($e.Bounds.Y + 5)); $fb.Dispose()
    })
    if (-not $candidates.Count) { [void](New-Text $cardA 'ไม่มีสกิลในเครื่องที่ยังไม่อยู่ในคลัง' 14 70 300 40 9.5 $false $muted) }

    [void](New-Text $cardB 'ไฟล์ zip' 14 10 300 24 10.5 $true $ink)
    [void](New-Text $cardB 'สกิลที่ยังไม่เคยติดตั้งในเครื่อง' 14 34 300 20 9 $false $muted)
    $drop = New-Object Windows.Forms.Panel; $drop.Location = New-Object Drawing.Point(12, 60); $drop.Size = New-Object Drawing.Size(312, 100); $drop.BackColor = [Drawing.Color]::White
    Enable-DoubleBuffer $drop; $cardB.Controls.Add($drop)
    $drop.Add_Paint({
        param($s, $e)
        $e.Graphics.SmoothingMode = 'AntiAlias'
        $pen = New-Object Drawing.Pen($tealMid, 1.6); $pen.DashStyle = 'Dash'
        $rr = New-RoundRect 1 1 ($s.Width - 2) ($s.Height - 2) 8; $e.Graphics.DrawPath($pen, $rr); $pen.Dispose(); $rr.Dispose()
    })
    $dz1 = New-Text $drop 'ลากไฟล์ zip มาวางตรงนี้' 8 16 296 24 10.5 $true $ink; $dz1.TextAlign = 'MiddleCenter'
    $dz2 = New-Text $drop 'หรือกด "เลือกไฟล์…" ด้านล่าง' 8 42 296 20 9 $false $muted; $dz2.TextAlign = 'MiddleCenter'
    $dz3 = New-Text $drop '' 8 64 296 30 9 $false $okC; $dz3.TextAlign = 'MiddleCenter'
    $pickZip = New-Object Windows.Forms.LinkLabel; $pickZip.Text = 'เลือกไฟล์…'; $pickZip.Location = New-Object Drawing.Point(14, 168); $pickZip.Size = New-Object Drawing.Size(120, 22)
    $pickZip.LinkColor = $teal; $pickZip.BackColor = [Drawing.Color]::Transparent; $cardB.Controls.Add($pickZip)

    $lic = New-Object Windows.Forms.Panel; $lic.Location = New-Object Drawing.Point(16, 318); $lic.Size = New-Object Drawing.Size(688, 48); $lic.BackColor = New-Color '#FAEEDA'; $lic.Visible = $false
    $lic.Region = New-Object Drawing.Region((New-RoundRect 0 0 688 48 8)); $form.Controls.Add($lic)
    $licText = New-Text $lic '' 12 4 560 40 9 $false (New-Color '#633806')
    $licMore = New-Object Windows.Forms.LinkLabel; $licMore.Text = 'อ่านทั้งหมด'; $licMore.Location = New-Object Drawing.Point(590, 14); $licMore.Size = New-Object Drawing.Size(90, 22)
    $licMore.LinkColor = New-Color '#854F0B'; $licMore.BackColor = [Drawing.Color]::Transparent; $lic.Controls.Add($licMore)

    [void](New-Text $form '2 · แสดงบนเว็บ' 16 374 300 22 10 $true $muted)
    [void](New-Text $form 'ชื่อภาษาไทย' 16 400 300 20 9 $false $muted)
    $title = New-Object Windows.Forms.TextBox; $title.Location = New-Object Drawing.Point(16, 420); $title.Size = New-Object Drawing.Size(440, 28); $form.Controls.Add($title)
    [void](New-Text $form 'สกิลนี้ทำอะไร (1–2 ประโยค)' 16 454 300 20 9 $false $muted)
    $about = New-Object Windows.Forms.TextBox; $about.Multiline = $true; $about.ScrollBars = 'Vertical'; $about.Location = New-Object Drawing.Point(16, 474); $about.Size = New-Object Drawing.Size(440, 56); $form.Controls.Add($about)
    $kWork = New-FlatButton $form 'สกิลทำงาน' 16 542 104 30 $false
    $kTool = New-FlatButton $form 'ตัวช่วยระบบ' 120 542 104 30 $false
    $paintKind = {
        foreach ($b in @($kWork, $kTool)) {
            $on = (($b -eq $kWork) -and $st.kind -eq 'work') -or (($b -eq $kTool) -and $st.kind -eq 'tool')
            $b.BackColor = $(if ($on) { $teal } else { [Drawing.Color]::White }); $b.ForeColor = $(if ($on) { [Drawing.Color]::White } else { $ink })
            $b.FlatAppearance.BorderColor = $(if ($on) { $teal } else { $lineC })
        }
    }
    $kWork.Add_Click({ $st.kind = 'work'; & $paintKind }); $kTool.Add_Click({ $st.kind = 'tool'; & $paintKind }); & $paintKind
    [void](New-Text $form 'ผู้ดูแล' 246 547 60 22 9 $false $muted)
    $owners = @{}; $ox = 300
    foreach ($nm in @('บอม', 'พลอย')) {
        $cb = New-Object Windows.Forms.CheckBox; $cb.Text = $nm; $cb.Location = New-Object Drawing.Point($ox, 544); $cb.Size = New-Object Drawing.Size(74, 26); $cb.Checked = ($Admins -contains $nm)
        $form.Controls.Add($cb); $owners[$nm] = $cb; $ox += 76
    }

    $pic = New-Object Windows.Forms.PictureBox; $pic.Location = New-Object Drawing.Point(472, 420); $pic.Size = New-Object Drawing.Size(232, 110); $pic.SizeMode = 'Zoom'; $pic.BackColor = $cardBg
    $pic.Add_Paint({
        param($s, $e)
        $pen = New-Object Drawing.Pen($lineC, 1); $e.Graphics.DrawRectangle($pen, 0, 0, ($s.Width - 1), ($s.Height - 1)); $pen.Dispose()
        if (-not $s.Image) {
            $sf = New-Object Drawing.StringFormat; $sf.Alignment = 'Center'; $sf.LineAlignment = 'Center'
            $b = New-Object Drawing.SolidBrush $muted; $e.Graphics.DrawString("ภาพตัวอย่างบนเว็บ`n(ไม่บังคับ)", $s.Font, $b, (New-Object Drawing.RectangleF(0, 0, $s.Width, $s.Height)), $sf); $b.Dispose()
        }
    })
    $form.Controls.Add($pic)
    [void](New-Text $form 'ภาพตัวอย่าง' 472 400 200 20 9 $false $muted)
    $pickPic = New-FlatButton $form 'เลือกรูป…' 472 540 110 30 $false
    $noPic = New-Object Windows.Forms.LinkLabel; $noPic.Text = 'ไม่ใส่รูป'; $noPic.Location = New-Object Drawing.Point(594, 546); $noPic.Size = New-Object Drawing.Size(100, 22); $noPic.LinkColor = $muted; $form.Controls.Add($noPic)
    $setPic = {
        param([string]$p)
        if ($pic.Image) { $pic.Image.Dispose(); $pic.Image = $null }
        $st.image = ''
        if ($p) { try { $bytes = [IO.File]::ReadAllBytes($p); $pic.Image = [Drawing.Image]::FromStream((New-Object IO.MemoryStream(, $bytes))); $st.image = $p } catch { Show-Box 'เปิดไฟล์ภาพนี้ไม่ได้' 'warn' } }
        $pic.Invalidate()
    }
    $pickPic.Add_Click({ $d = New-Object Windows.Forms.OpenFileDialog; $d.Filter = 'ภาพ (*.png;*.jpg;*.jpeg)|*.png;*.jpg;*.jpeg'; if ($d.ShowDialog() -eq 'OK') { & $setPic $d.FileName } })
    $noPic.Add_Click({ & $setPic '' })

    $foot = New-Object Windows.Forms.Panel; $foot.Location = New-Object Drawing.Point(0, 588); $foot.Size = New-Object Drawing.Size(720, 64); $foot.BackColor = New-Color '#F7FAFC'
    $foot.Add_Paint({ param($s, $e) $pen = New-Object Drawing.Pen($lineC, 1); $e.Graphics.DrawLine($pen, 0, 0, $s.Width, 0); $pen.Dispose() })
    $form.Controls.Add($foot)
    [void](New-Text $foot 'คนส่ง' 16 21 48 22 9 $false $muted)
    $author = New-Object Windows.Forms.ComboBox; $author.Location = New-Object Drawing.Point(64, 17); $author.Size = New-Object Drawing.Size(110, 28)
    [void]$author.Items.AddRange(@('บอม', 'พลอย')); $author.Text = [string](Prop (Get-Config) 'author' ''); $foot.Controls.Add($author)
    $btnCancel = New-FlatButton $foot 'ยกเลิก' 224 14 96 36 $false
    $btnInstall = New-FlatButton $foot 'ติดตั้งในเครื่องก่อน' 328 14 170 36 $false
    $btnMain = New-FlatButton $foot 'ส่งขึ้นคลัง' 506 14 198 36 $true
    $btnCancel.Add_Click({ $form.Close() })

    $setMode = {
        param([string]$m)
        $st.mode = $m; $cardA.Invalidate(); $cardB.Invalidate()
        $btnInstall.Visible = ($m -eq 'zip'); $btnCancel.Left = $(if ($m -eq 'zip') { 224 } else { 402 })
        $btnMain.Text = $(if ($m -eq 'zip') { 'ติดตั้งและส่งขึ้นคลัง' } else { 'ส่งขึ้นคลัง' })
        $lic.Visible = ($m -eq 'zip' -and $st.info -and $st.info.PSObject.Properties['license'] -and $st.info.license)
    }
    $fillFrom = {
        param($info, [string]$desc)
        $title.Text = $info.title; $about.Text = $(if ($info.about) { $info.about } else { $desc })
        $st.kind = $info.kind; & $paintKind
        if ($info.maintainers.Count) { foreach ($k in $owners.Keys) { $owners[$k].Checked = ($info.maintainers -contains $k) } }
    }
    $list.Add_SelectedIndexChanged({
        if ($list.SelectedIndex -lt 0) { return }
        $dir = Join-Path $SkillsRoot ([string]$list.SelectedItem)
        $desc = ''; $md = [IO.File]::ReadAllText((Join-Path $dir 'SKILL.md'), [Text.Encoding]::UTF8)
        $d = [regex]::Match($md, '(?m)^description:\s*(.+)$'); if ($d.Success) { $desc = $d.Groups[1].Value.Trim().Trim('"') }
        & $fillFrom (Get-HubInfo $dir) $desc
        & $setMode 'local'
    })
    $cardA.Add_Click({ if ($list.Items.Count -and $list.SelectedIndex -lt 0) { $list.SelectedIndex = 0 } elseif ($list.SelectedIndex -ge 0) { & $setMode 'local' } })

    $loadZip = {
        param([string]$path)
        $form.Cursor = [Windows.Forms.Cursors]::WaitCursor
        $dz1.Text = [IO.Path]::GetFileName($path); $dz2.Text = 'กำลังตรวจไฟล์…'; $dz3.Text = ''; [Windows.Forms.Application]::DoEvents()
        $r = Invoke-Self @('import', '-Zip', $path, '-DryRun')
        $form.Cursor = [Windows.Forms.Cursors]::Default
        $st.zip = $path; $st.info = $r.Out
        $o = $r.Out
        if ($o.PSObject.Properties['files']) { $dz2.Text = ('{0:N0} KB · {1} ไฟล์ · สกิล {2}' -f [math]::Ceiling([double]$o.bytes / 1KB), $o.files, $o.skill) } else { $dz2.Text = '' }
        if ($r.Code -eq 0) { $dz3.ForeColor = $okC; $dz3.Text = '✓ ตรวจแล้ว ไม่มีรหัสลับหรือไฟล์ต้องห้าม' + $(if ($o.local_exists) { "`nในเครื่องมีชื่อนี้แล้ว จะสำรองของเดิมไว้ให้" } else { '' }) }
        else { $dz3.ForeColor = $badC; $dz3.Text = '✗ ' + [string]$o.error }
        $licText.Text = ''
        if ($o.PSObject.Properties['license'] -and $o.license) {
            $first = (($o.license -split "`n") | Where-Object { $_.Trim() } | Select-Object -First 2) -join ' · '
            $licText.Text = 'มีสัญญาอนุญาต (' + $o.license_file + '): ' + $first
        }
        if ($o.PSObject.Properties['skill']) {
            $title.Text = ''; $about.Text = $(if ($o.PSObject.Properties['about']) { [string]$o.about } else { '' })
            $st.kind = 'work'; & $paintKind
            foreach ($k in $owners.Keys) { $owners[$k].Checked = ($Admins -contains $k) }
        }
        $list.ClearSelected()
        & $setMode 'zip'
    }
    $pickZip.Add_Click({ $d = New-Object Windows.Forms.OpenFileDialog; $d.Filter = 'ไฟล์ zip (*.zip)|*.zip'; if ($d.ShowDialog() -eq 'OK') { & $loadZip $d.FileName } })
    $licMore.Add_Click({ if ($st.info -and $st.info.PSObject.Properties['license'] -and $st.info.license) { Show-Box ([string]$st.info.license) } })
    $dragEnter = {
        param($s, $e)
        $e.Effect = 'None'
        if ($e.Data.GetDataPresent([Windows.Forms.DataFormats]::FileDrop)) {
            $f = @($e.Data.GetData([Windows.Forms.DataFormats]::FileDrop))
            if ($f.Count -eq 1 -and ([IO.Path]::GetExtension([string]$f[0])).ToLowerInvariant() -eq '.zip') { $e.Effect = 'Copy' }
        }
    }
    $dragDrop = { param($s, $e) $f = @($e.Data.GetData([Windows.Forms.DataFormats]::FileDrop)); if ($f.Count -eq 1) { $form.Activate(); & $loadZip ([string]$f[0]) } }
    foreach ($c in @($form, $cardB, $drop, $dz1, $dz2, $dz3)) { $c.AllowDrop = $true; $c.Add_DragEnter($dragEnter); $c.Add_DragDrop($dragDrop) }

    # Checks shared by both buttons; returns $null when something is missing.
    $ready = {
        param([bool]$sending)
        if (-not $st.mode) { Show-Box 'เลือกสกิลในเครื่อง หรือวางไฟล์ zip ก่อน' 'warn'; return $null }
        if ($st.mode -eq 'zip' -and ((-not $st.info) -or $st.info.ok -eq $false)) { Show-Box ('ไฟล์ zip นี้ใช้ไม่ได้: ' + [string]$st.info.error) 'warn'; return $null }
        $name = $(if ($st.mode -eq 'zip') { [string]$st.info.skill } else { [string]$list.SelectedItem })
        if ($sending -and -not $title.Text.Trim()) { Show-Box 'ใส่ชื่อภาษาไทยของสกิล' 'warn'; [void]$title.Focus(); return $null }
        if ($sending -and -not $author.Text.Trim()) { Show-Box 'ใส่ชื่อคนส่ง' 'warn'; return $null }
        if ($sending -and $Admins -notcontains $author.Text.Trim()) { Show-Box ('สกิลใหม่ส่งขึ้นคลังได้เฉพาะ ' + ($Admins -join ', ')) 'warn'; return $null }
        $imp = @('import', '-Zip', $st.zip)
        if ($st.mode -eq 'zip' -and $st.info.local_exists) {
            if (-not (Ask-Box ('ในเครื่องมีสกิล ' + $name + ' อยู่แล้ว' + "`n`n" + 'แทนที่ด้วยไฟล์ zip นี้ไหม? (ของเดิมจะถูกสำรองไว้ใน skill-backups)'))) { return $null }
            $imp += '-Force'
        }
        $sel = @(); foreach ($k in $owners.Keys) { if ($owners[$k].Checked) { $sel += $k } }
        if (-not $sel.Count) { $sel = @($Admins) }
        return @{ name = $name; import = $imp; owners = $sel }
    }
    $btnInstall.Add_Click({
        $p = & $ready $false; if (-not $p) { return }
        $tt = $title.Text; $ab = $about.Text; $kd = $st.kind; $nm = $p.name; $ow = $p.owners
        $r = Show-Progress ('ติดตั้ง ' + $nm + ' ลงเครื่อง') @(@{ args = $p.import }) @('แตกไฟล์', 'ตรวจความปลอดภัย', 'ติดตั้งลงเครื่อง', 'เสร็จ') {
            param($r)
            if ($r -and $r.Code -eq 0) {
                if ($tt.Trim()) { try { Write-SkillInfo (Join-Path $SkillsRoot $nm) $tt $ab $kd $ow } catch { } }
                return @{ head = 'ติดตั้งลงเครื่องแล้ว!'; body = ('เปิดแชทใหม่ใน Claude แล้วลองใช้ ' + $nm + "`n" + 'ใช้ได้ดีแล้ว กดปุ่ม "ส่งสกิลใหม่ขึ้นคลัง" อีกครั้ง สกิลนี้จะอยู่ในรายการ "สกิลในเครื่องนี้"') }
            }
            return @{ head = 'ติดตั้งไม่สำเร็จ'; body = $(if ($r) { [string]$r.Out.error } else { 'ตัวช่วยทำงานผิดพลาด' }) }
        }
        if ($r -and $r.Code -eq 0) { $form.Close() }
    })
    $btnMain.Add_Click({
        $p = & $ready $true; if (-not $p) { return }
        $tt = $title.Text; $ab = $about.Text; $kd = $st.kind; $nm = $p.name; $ow = $p.owners; $au = $author.Text.Trim()
        try { Write-Json $ConfigPath ([ordered]@{ author = $au }) } catch { }
        $pub = @('publish', $nm, '-Notes', '- เวอร์ชันแรกในคลัง', '-Author', $au)
        if ($st.image) { $pub += @('-Image', $st.image) } else { $pub += '-NoImage' }
        $info = { Write-SkillInfo (Join-Path $SkillsRoot $nm) $tt $ab $kd $ow }
        if ($st.mode -eq 'zip') {
            $jobs = @(@{ args = $p.import }, @{ args = $pub; before = $info }); $steps = @('ตรวจไฟล์', 'ติดตั้งลงเครื่อง', 'แพ็กเป็น zip', 'ส่งขึ้นคลัง', 'เสร็จ')
        } else { $jobs = @(@{ args = $pub; before = $info }); $steps = @('ตรวจไฟล์', 'แพ็กเป็น zip', 'ส่งขึ้นคลัง', 'เสร็จ') }
        $r = Show-Progress ('ส่ง ' + $tt.Trim() + ' ขึ้นคลัง') $jobs $steps { param($r) Get-SendMessage $r $tt.Trim() $nm }
        if ($r -and $r.Code -eq 0) { $form.Close() }
    })
    [void]$form.ShowDialog()
    $form.Dispose()
}
# ---------------------------------------------------------------------------------------------
if ($Command -eq 'register') {
    $target = Join-Path (Join-Path $SkillsRoot $HubSkill) 'skillhub.ps1'
    if (-not (Test-Path -LiteralPath $target)) { Fail 1 ('ยังไม่ได้ติดตั้ง ' + $HubSkill + ' ในเครื่องนี้') }
    Register-Link $target
    $Script:Out.script = $target
    Say 'ผูกปุ่มบนหน้าเว็บคลังสกิลกับเครื่องนี้แล้ว' 'Green'
    Finish 0
}
if ($Command -eq 'link') {
    $link = Read-Link $Url
    if ($DryRun) { $Script:Out.link = $link; if (-not $link) { Fail 1 'ลิงก์ไม่ถูกต้อง' }; Finish 0 }
    Initialize-Ui
    if (-not $link) { Show-Box 'ลิงก์จากหน้าเว็บไม่ถูกต้อง' 'error'; exit 1 }
    try {
        switch ($link.action) { 'install' { Show-Install $link } 'publish' { Show-Publish $link.skill } 'new' { Show-New } }
    } catch { Show-Box ('ตัวช่วยทำงานผิดพลาด: ' + $_.Exception.Message) 'error'; exit 1 }
    exit 0
}

# import = a skill that arrived as a zip (never installed): unpack safely, check it, install it on this
# computer. Sending it to the hub stays a separate step (publish), usually after trying it once.
if ($Command -eq 'import') {
    if (-not $Zip -or -not (Test-Path -LiteralPath $Zip -PathType Leaf)) { Fail 1 'ไม่เจอไฟล์ zip' }
    if ([IO.Path]::GetExtension($Zip).ToLowerInvariant() -ne '.zip') { Fail 1 'รับเฉพาะไฟล์ .zip' }
    $Script:Out.zip = Split-Path $Zip -Leaf
    $tmp = New-TempDir 'import'; $Script:Cleanup.Add($tmp)
    $za = $null; $bad = ''
    try { $za = [IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $Zip).ProviderPath) } catch { Fail 1 'เปิดไฟล์ zip ไม่ได้ (ไฟล์เสียหรือไม่ใช่ zip)' }
    try {
        $sum = [long]0; foreach ($e in $za.Entries) { $sum += $e.Length }
        if ($za.Entries.Count -gt 20000 -or $sum -gt 500MB) { $bad = 'ไฟล์ใน zip ใหญ่หรือเยอะเกินไป' }
        $rootFull = [IO.Path]::GetFullPath($tmp).TrimEnd('\') + '\'
        if (-not $bad) {
            foreach ($e in $za.Entries) {
                $rel = $e.FullName.Replace('/', '\')
                if (-not $rel -or $rel.EndsWith('\')) { continue }
                $dest = $null; try { $dest = [IO.Path]::GetFullPath((Join-Path $tmp $rel)) } catch { }
                if (-not $dest -or -not $dest.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) { $bad = 'zip มีไฟล์ที่ชี้ออกนอกแฟ้ม (ไม่ปลอดภัย)'; break }
                $skip = $false; foreach ($part in $rel.Split('\')) { if ($SkipDirs -contains $part) { $skip = $true } }
                if ($skip) { continue }
                New-Item -ItemType Directory -Path (Split-Path $dest -Parent) -Force | Out-Null
                [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $dest, $true)
            }
        }
    } catch { if (-not $bad) { $bad = 'แตกไฟล์ zip ไม่ได้: ' + $_.Exception.Message } } finally { $za.Dispose() }
    if ($bad) { Fail 1 $bad }

    # The skill is the shallowest folder with a SKILL.md (zips may or may not wrap it in a folder).
    $mds = @(Get-ChildItem -LiteralPath $tmp -Recurse -File -Filter 'SKILL.md' | Sort-Object { $_.FullName.Split('\').Count })
    if (-not $mds.Count) { Fail 1 'ใน zip ไม่มีไฟล์ SKILL.md (ไม่ใช่สกิลของ Claude)' }
    $src = $mds[0].DirectoryName
    $text = [IO.File]::ReadAllText($mds[0].FullName, [Text.Encoding]::UTF8)
    $fm = [regex]::Match($text, '^﻿?---\r?\n(.*?)\r?\n---', 'Singleline')
    $name = ''; $desc = ''
    if ($fm.Success) {
        $n = [regex]::Match($fm.Groups[1].Value, '(?m)^name:\s*(.+?)\s*$'); if ($n.Success) { $name = $n.Groups[1].Value.Trim('"', "'") }
        $d = [regex]::Match($fm.Groups[1].Value, '(?m)^description:\s*(.+?)\s*$'); if ($d.Success) { $desc = $d.Groups[1].Value.Trim(); if ($desc.Length -ge 2 -and ($desc[0] -eq '"' -or $desc[0] -eq "'") -and $desc[-1] -eq $desc[0]) { $desc = $desc.Substring(1, $desc.Length - 2) } }
    }
    if (-not $name) { Fail 1 'SKILL.md ไม่มีชื่อสกิล (name:)' }
    Test-SkillName $name
    $Script:Out.skill = $name; $Script:Out.about = $desc
    $stageRoot = New-TempDir 'stage'; $Script:Cleanup.Add($stageRoot)
    $stage = Join-Path $stageRoot $name
    Copy-SkillFiles $src $stage
    $files = Get-SkillFiles $stage
    $bytes = [long]0; foreach ($f in $files) { $bytes += $f.Length }
    $Script:Out.files = $files.Count; $Script:Out.bytes = $bytes
    $Script:Out.license = ''; $Script:Out.license_file = ''
    $lic = Get-ChildItem -LiteralPath $src -File | Where-Object { $_.Name -match '^(LICEN[CS]E|COPYING)(\.(md|txt))?$' } | Select-Object -First 1
    if ($lic) {
        $lt = [IO.File]::ReadAllText($lic.FullName, [Text.Encoding]::UTF8).Trim()
        if ($lt.Length -gt 3000) { $lt = $lt.Substring(0, 3000) + ' …' }
        $Script:Out.license = $lt; $Script:Out.license_file = $lic.Name
    }
    $problems = New-Object System.Collections.Generic.List[string]
    foreach ($p in (Test-Skill $stage $name)) { $problems.Add($p) }
    $Script:Out.problems = $problems
    $hub = Find-Hub
    $Script:Out.in_hub = [bool](Test-Path -LiteralPath (Join-Path $hub $name))
    $dest = Join-Path $SkillsRoot $name
    $Script:Out.local_exists = [bool](Test-Path -LiteralPath $dest)
    if ($problems.Count) { Fail 1 ('ตรวจไม่ผ่าน: ' + ($problems -join ' | ')) }
    if ($Script:Out.in_hub) { Fail 1 ('มีสกิล ' + $name + ' ในคลังแล้ว ใช้ปุ่ม "ติดตั้ง / อัปเดต" หรือ "ส่งเวอร์ชันใหม่" ของการ์ดนั้นแทน') }
    if ($DryRun) { Say ('ตรวจ ' + $name + ' แล้ว ผ่าน (' + $files.Count + ' ไฟล์)') 'Green'; Finish 0 }
    if ($Script:Out.local_exists -and -not $Force) { Fail 3 ('ในเครื่องมีสกิลชื่อ ' + $name + ' อยู่แล้ว ใส่ -Force เพื่อแทนที่ (ของเดิมจะถูกสำรองไว้)') }
    $backup = ''
    if ($Script:Out.local_exists) {
        $backup = Join-Path (Join-Path $BackupRoot $name) ((Stamp) + '-import')
        New-Item -ItemType Directory -Path (Split-Path $backup -Parent) -Force | Out-Null
        Copy-Item -LiteralPath $dest -Destination $backup -Recurse
        Remove-Item -LiteralPath $dest -Recurse -Force
    }
    New-Item -ItemType Directory -Path $SkillsRoot -Force | Out-Null
    Copy-Item -LiteralPath $stage -Destination $dest -Recurse
    $Script:Out.installed = $dest; $Script:Out.backup = $backup
    Say ('ติดตั้ง ' + $name + ' ลงเครื่องแล้ว (ยังไม่ได้ส่งขึ้นคลัง)') 'Green'
    Finish 0
}

if ($Command -ne 'status') {
    if (-not $Skill) { Fail 1 'ต้องบอกชื่อสกิล เช่น skillhub.ps1 install einil-horror-clips' }
    Test-SkillName $Skill
    $Script:Out.skill = $Skill
}

# sync = what to do before using a skill: take the newest version when nothing is edited here,
# say "merge now" when both sides changed (small merges are easy), otherwise stay quiet.
if ($Command -eq 'sync') {
    $hub = Find-Hub
    $local = Get-LocalState $Skill
    $latest = Get-Latest (Get-HubVersions $hub $Skill)
    $lv = 0; if ($latest) { $lv = $latest.Version }
    $pending = @(); if ($local.Installed) { $pending = @(Get-Pending $local.Dir) }
    $Script:Out.local_version = $local.Version; $Script:Out.latest_version = $lv; $Script:Out.modified = $local.Modified; $Script:Out.pending = $pending
    if (-not $latest -or -not $local.Installed) { $Script:Out.state = 'not_in_hub'; Say ('สกิล ' + $Skill + ' ยังไม่อยู่ในคลัง หรือยังไม่ได้ติดตั้ง'); Finish 0 }
    if ($local.Version -ge $lv) {
        $Script:Out.state = $(if ($local.Modified) { 'edited' } else { 'up_to_date' })
        Say ($Skill + ' v' + $local.Version + ' ล่าสุดแล้ว' + $(if ($local.Modified) { ' (มีที่แก้ค้างไว้ยังไม่ส่ง ' + $pending.Count + ' รายการ)' } else { '' }))
        Finish 0
    }
    if ($local.Modified) {
        $Script:Out.state = 'merge_now'; $Script:Out.latest_author = Prop $latest.Manifest 'author' ''; $Script:Out.latest_notes = Prop $latest.Manifest 'notes' ''
        Say ('คลังมี v' + $lv + ' (' + $Script:Out.latest_author + ') แต่เครื่องนี้แก้ v' + $local.Version + ' ค้างไว้: รวมตอนนี้เลย (prepare-merge) ก่อนเริ่มงาน') 'Yellow'
        Finish 2
    }
    # Nothing edited here: update now (backup + rollback as in install).
    $Script:Out.state = 'updated'; $Script:Out.latest_notes = Prop $latest.Manifest 'notes' ''; $Script:Out.latest_author = Prop $latest.Manifest 'author' ''
    $Command = 'install'; $Version = 0
}

switch ($Command) {
    'note' {
        # Remember one edit for the next version; nothing is sent.
        $local = Get-LocalState $Skill
        if (-not $local.Installed) { Fail 1 ('ไม่มีสกิล ' + $Skill + ' ในเครื่อง') }
        $text = ($Notes -replace '[\r\n]+', ' ').Trim()
        if (-not $text) { Fail 1 'ใส่ข้อความด้วย -Notes "แก้อะไร"' }
        $f = Join-Path $local.Dir $PendingName
        $line = '- ' + (Get-Date).ToString('yyyy-MM-dd') + ' ' + $text
        $old = ''; if (Test-Path -LiteralPath $f) { $old = [IO.File]::ReadAllText($f, [Text.Encoding]::UTF8).TrimEnd() + "`n" }
        [IO.File]::WriteAllText($f, $old + $line + "`n", $Utf8)
        $Script:Out.pending = @(Get-Pending $local.Dir)
        Say ('จดไว้แล้ว (ยังไม่ส่ง) ' + $Skill + ' มีที่แก้ค้าง ' + $Script:Out.pending.Count + ' รายการ')
        Finish 0
    }

    'check' {
        $dir = Join-Path $SkillsRoot $Skill
        if (-not (Test-Path -LiteralPath $dir)) { Fail 1 ('ไม่มีสกิล ' + $Skill + ' ในเครื่อง (' + $dir + ')') }
        $problems = Test-Skill $dir $Skill
        $Script:Out.problems = @($problems)
        if ($problems.Count) { Fail 1 ('สกิลยังส่งไม่ได้: ' + ($problems -join ' | ')) @{ problems = @($problems) } }
        Say ('ตรวจแล้ว ' + $Skill + ' พร้อมส่ง') 'Green'
        Finish 0
    }

    'changes' {
        # What this computer changed since the version it installed: lets Claude write the notes for the user.
        $local = Get-LocalState $Skill
        if (-not $local.Installed) { Fail 1 ('ไม่มีสกิล ' + $Skill + ' ในเครื่อง (' + $local.Dir + ')') }
        $Script:Out.local_version = $local.Version; $Script:Out.modified = $local.Modified
        $mine = @{}; foreach ($f in (Get-SkillFiles $local.Dir)) { $mine[$f.Rel] = (Get-FileHash -LiteralPath $f.Full -Algorithm SHA256).Hash }
        $base = @{}
        $hub = Find-Hub
        $versions = Get-HubVersions $hub $Skill
        $entry = $versions | Where-Object { $_.Version -eq $local.Version } | Select-Object -First 1
        $baseDir = ''
        if ($entry) {
            $baseDir = Expand-Version $entry $Skill
            foreach ($f in (Get-SkillFiles $baseDir)) { $base[$f.Rel] = (Get-FileHash -LiteralPath $f.Full -Algorithm SHA256).Hash }
            $Script:Out.base_dir = $baseDir
        }
        $Script:Out.added = @($mine.Keys | Where-Object { -not $base.ContainsKey($_) } | Sort-Object)
        $Script:Out.changed = @($mine.Keys | Where-Object { $base.ContainsKey($_) -and $base[$_] -ne $mine[$_] } | Sort-Object)
        $Script:Out.removed = @($base.Keys | Where-Object { -not $mine.ContainsKey($_) } | Sort-Object)
        $Script:Out.skill_dir = $local.Dir
        $Script:Out.pending = @(Get-Pending $local.Dir)
        Say ($Skill + ' เครื่องนี้แก้จาก v' + $local.Version + ': เพิ่ม ' + $Script:Out.added.Count + ' แก้ ' + $Script:Out.changed.Count + ' ลบ ' + $Script:Out.removed.Count + ' ไฟล์')
        foreach ($k in 'added', 'changed', 'removed') { foreach ($r in $Script:Out[$k]) { Say ('  ' + @{ added = '+'; changed = '~'; removed = '-' }[$k] + ' ' + $r) } }
        if ($baseDir) { Say ('ของเดิม (v' + $local.Version + ') แตกไว้ที่ ' + $baseDir + ' ไว้เทียบ ลบได้เมื่อดูเสร็จ') }
        Finish 0
    }

    'preview' {
        # The picture publish would attach, so the user can see it first.
        $hub = Find-Hub
        $local = Get-LocalState $Skill
        if (-not $local.Installed) { Fail 1 ('ไม่มีสกิล ' + $Skill + ' ในเครื่อง') }
        $info = Get-HubInfo $local.Dir
        $Script:Out.title = $info.title; $Script:Out.kind = $info.kind; $Script:Out.candidates = @()
        if (-not $Image -and $info.preview -eq 'latest-story-scene') {
            # Several scene pictures to choose from (temp files: delete the folder when done).
            $sc = Get-SceneCandidates $hub
            $Script:Out.candidates = @($sc.Files); $Script:Out.image = $(if ($sc.Files.Count) { $sc.Best } else { '' })
            if ($sc.Files.Count) { $Script:Out.story = $sc.Story; $Script:Out.candidates_dir = Split-Path $sc.Best -Parent } else { $Script:Out.note = $sc.Reason }
        } else { $Script:Out.image = Resolve-PreviewSource $hub $info }
        if ($Script:Out.image) { Say ('ภาพที่จะแนบ: ' + $Script:Out.image) } else { Say 'ไม่มีภาพแนบ (ใส่ -Image "ไฟล์ภาพ" ได้)' }
        foreach ($c in $Script:Out.candidates) { Say ('  ตัวเลือก: ' + $c) }
        Finish 0
    }

    'edit' {
        # Fix the notes or the picture of a version already sent (maintainers only). The skill files never change.
        $hub = Find-Hub
        if (-not $Version) { Fail 1 'บอกเวอร์ชันด้วย -Version N' }
        if (-not $Author) { $Author = [string](Prop (Get-Config) 'author' '') }
        $versions = Get-HubVersions $hub $Skill
        $entry = $versions | Where-Object { $_.Version -eq $Version } | Select-Object -First 1
        if (-not $entry) { Fail 1 ('ไม่มี ' + $Skill + ' v' + $Version + ' ในคลัง') }
        $maintainers = Get-Maintainers (Get-Latest $versions)
        if ($maintainers -notcontains $Author.Trim()) { Fail 4 ('แก้ได้เฉพาะผู้ดูแล: ' + ($maintainers -join ', ')) @{ maintainers = $maintainers } }
        if (-not $Image -and -not $ClearNotes -and -not $Notes -and -not $NoImage) { Fail 1 'บอกว่าจะแก้อะไร: -Notes "..." / -ClearNotes / -Image ภาพ / -NoImage' }
        $jsonPath = Join-Path (Join-Path $hub $Skill) ($Skill + '_v' + $Version + '.json')
        $man = [ordered]@{}; foreach ($pp in $entry.Manifest.PSObject.Properties) { $man[$pp.Name] = $pp.Value }
        if ($ClearNotes) { $man.notes = '' } elseif ($Notes) { $man.notes = $Notes.Trim() }
        $imgName = $Skill + '_v' + $Version + '.jpg'
        if ($Image) {
            $src = Resolve-PreviewSource $hub ([pscustomobject]@{ preview = '' })
            $tmp = Join-Path ([IO.Path]::GetTempPath()) ('skillhub-edit-' + [guid]::NewGuid().ToString('N') + '.jpg')
            try { Save-Preview $src $tmp } catch { Fail 1 ('ทำภาพประกอบไม่ได้: ' + $_.Exception.Message) }
            Copy-Item -LiteralPath $tmp -Destination (Join-Path (Join-Path $hub $Skill) $imgName) -Force
            Remove-Item -LiteralPath $tmp -Force
            $man.image = $imgName; $man.image_from = Split-Path $src -Leaf
        } elseif ($NoImage) {
            Remove-Item -LiteralPath (Join-Path (Join-Path $hub $Skill) $imgName) -Force -ErrorAction SilentlyContinue
            $man.Remove('image'); $man.Remove('image_from')
        }
        if ($man.Contains('maintainers')) { $l = New-Object System.Collections.Generic.List[string]; foreach ($o in @($man.maintainers)) { $l.Add([string]$o) }; $man.maintainers = $l }
        $man.edited_by = $Author.Trim(); $man.edited_at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        Write-Json $jsonPath $man
        # Keep this computer's copy of the version file in step when it is that version.
        $local = Get-LocalState $Skill
        if ($local.Installed -and $local.Version -eq $Version) {
            $lm = Read-Json (Join-Path $local.Dir $ManifestName)
            if ($lm) { $lm | Add-Member -NotePropertyName notes -NotePropertyValue $man.notes -Force; Write-Json (Join-Path $local.Dir $ManifestName) $lm }
        }
        $Script:Out.version = $Version; $Script:Out.notes = $man.notes; $Script:Out.image = $(if ($man.Contains('image')) { $man.image } else { '' })
        Say ('แก้บันทึก/ภาพของ ' + $Skill + ' v' + $Version + ' แล้ว') 'Green'
        Finish 0
    }

    'status' {
        $hub = Find-Hub
        $Script:Out.hub = $hub
        $names = New-Object System.Collections.Generic.SortedSet[string]
        foreach ($d in Get-ChildItem -LiteralPath $hub -Directory) { if ($d.Name -match '^[a-z0-9][a-z0-9-]{0,63}$') { [void]$names.Add($d.Name) } }
        if (Test-Path -LiteralPath $SkillsRoot) {
            foreach ($d in Get-ChildItem -LiteralPath $SkillsRoot -Directory) { if (Test-Path -LiteralPath (Join-Path $d.FullName $ManifestName)) { [void]$names.Add($d.Name) } }
        }
        $rows = @()
        foreach ($n in $names) {
            $latest = Get-Latest (Get-HubVersions $hub $n)
            $local = Get-LocalState $n
            $lv = 0; if ($latest) { $lv = $latest.Version }
            $state = if (-not $local.Installed) { 'not_installed' }
                elseif ($local.Modified -and $local.Version -lt $lv) { 'edited_and_behind' }
                elseif ($local.Modified) { 'edited' }
                elseif ($local.Version -lt $lv) { 'update_available' }
                else { 'up_to_date' }
            $label = @{ not_installed = 'ยังไม่ได้ติดตั้ง'; edited_and_behind = 'แก้ในเครื่องไว้ และมีเวอร์ชันใหม่กว่า (ต้องรวมก่อนส่ง)'; edited = 'แก้ในเครื่องไว้ ยังไม่ได้ส่ง'; update_available = 'มีเวอร์ชันใหม่'; up_to_date = 'ล่าสุดแล้ว' }[$state]
            $rows += [pscustomobject]@{ skill = $n; local_version = $local.Version; latest_version = $lv; latest_author = (Prop (Prop $latest 'Manifest') 'author' ''); state = $state; pending = @($(if ($local.Installed) { Get-Pending $local.Dir } else { @() })).Count }
            Say ('{0,-28} เครื่องนี้ v{1}  คลัง v{2}  {3}' -f $n, $local.Version, $lv, $label)
        }
        $Script:Out.skills = $rows
        Finish 0
    }

    'publish' {
        $hub = Find-Hub
        if (-not $Author) { $Author = [string](Prop (Get-Config) 'author' '') }
        if (-not $Author) { Fail 1 'ใส่ชื่อคนส่งด้วย -Author "ชื่อ" (ครั้งแรกครั้งเดียว เครื่องจะจำไว้)' }
        $local = Get-LocalState $Skill
        # No -Notes: the edits noted along the way become this version's notes.
        if (-not $Notes -and $local.Installed) { $Notes = ((Get-Pending $local.Dir) | ForEach-Object { '- ' + ($_ -replace '^\s*-\s*(\d{4}-\d\d-\d\d\s+)?', '') }) -join "`n" }
        # No notes is fine: only changes people can see in the work are written down (system changes are not).
        if (-not $local.Installed) { Fail 1 ('ไม่มีสกิล ' + $Skill + ' ในเครื่อง (' + $local.Dir + ')') }
        $problems = Test-Skill $local.Dir $Skill
        if ($problems.Count) { Fail 1 ('สกิลยังส่งไม่ได้: ' + ($problems -join ' | ')) @{ problems = @($problems) } }
        $versions = Get-HubVersions $hub $Skill
        $latest = Get-Latest $versions
        $latestVer = 0; if ($latest) { $latestVer = $latest.Version }
        $maintainers = Get-Maintainers $latest
        $Script:Out.maintainers = $maintainers
        if ($maintainers -notcontains $Author.Trim()) {
            Fail 4 ($(if ($latest) { 'สกิล ' + $Skill + ' ส่งเวอร์ชันใหม่ได้เฉพาะผู้ดูแล: ' } else { 'สกิลใหม่ส่งขึ้นคลังได้เฉพาะ: ' }) + ($maintainers -join ', ') + ' (เครื่องนี้ส่งในชื่อ ' + $Author.Trim() + ')') @{ maintainers = $maintainers }
        }
        $wanted = (Get-HubInfo $local.Dir).maintainers
        if ($Admins -notcontains $Author.Trim() -and $wanted.Count -and ((@($wanted) | Sort-Object) -join ',') -ne ((@($maintainers) | Sort-Object) -join ',')) {
            Fail 4 ('เปลี่ยนรายชื่อผู้ดูแลใน HUB-INFO.json ได้เฉพาะ ' + ($Admins -join ', ') + ' (ตอนนี้: ' + ($maintainers -join ', ') + ')') @{ maintainers = $maintainers }
        }
        if ($local.Version -ne $latestVer) {
            if (-not $local.Modified) {
                $Script:Out.latest_version = $latestVer
                Say ('เครื่องนี้ไม่ได้แก้อะไร แต่ยังเป็น v' + $local.Version + ' ส่วนคลังเป็น v' + $latestVer + ' แล้ว ใช้คำสั่ง install เพื่ออัปเดต') 'Yellow'
                Finish 0
            }
            $who = Prop (Prop $latest 'Manifest') 'author' ''
            Fail 2 ('ต้องรวมก่อน: เครื่องนี้แก้ต่อจาก v' + $local.Version + ' แต่ในคลังล่าสุดเป็น v' + $latestVer + ' (' + $who + ') ใช้คำสั่ง prepare-merge แล้วให้ Claude รวมให้') @{ local_version = $local.Version; latest_version = $latestVer }
        }
        if (-not $local.Modified) { $Script:Out.version = $latestVer; Say ('ไม่มีอะไรเปลี่ยนจาก v' + $latestVer) 'Yellow'; Finish 0 }

        $new = $latestVer + 1
        $dir = Join-Path $hub $Skill
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $zipPath = Join-Path $dir ($Skill + '_v' + $new + '.zip')
        $jsonPath = Join-Path $dir ($Skill + '_v' + $new + '.json')
        if ((Test-Path -LiteralPath $zipPath) -or (Test-Path -LiteralPath $jsonPath)) { Fail 2 ('มีคนเพิ่งส่ง v' + $new + ' ลองใหม่ด้วย prepare-merge') }

        $files = Get-SkillFiles $local.Dir
        $size = 0; foreach ($f in $files) { $size += $f.Length }
        $info = Get-HubInfo $local.Dir
        $imgSrc = Resolve-PreviewSource $hub $info
        $manifest = [ordered]@{ skill = $Skill; version = $new; based_on = $latestVer; author = $Author.Trim(); notes = $Notes.Trim();
            published_at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'); hash = $local.Hash; file_count = $files.Count; size = $size }
        if ($info.title) { $manifest.title = $info.title; $manifest.about = $info.about; $manifest.kind = $info.kind }
        # Only an admin can change who maintains a skill; everyone else keeps the current list.
        # (kept as a real list: PowerShell would otherwise save a one-name list as plain text)
        $newOwners = New-Object System.Collections.Generic.List[string]
        foreach ($o in $(if ($Admins -contains $Author.Trim() -and $info.maintainers.Count) { $info.maintainers } else { $maintainers })) { $newOwners.Add([string]$o) }
        $manifest.maintainers = $newOwners
        $stage = New-TempDir 'publish'
        try {
            Copy-SkillFiles $local.Dir (Join-Path $stage $Skill)
            Write-Json (Join-Path (Join-Path $stage $Skill) $ManifestName) $manifest
            $tmpZip = Join-Path ([IO.Path]::GetTempPath()) ('skillhub-' + [guid]::NewGuid().ToString('N') + '.zip')
            [IO.Compression.ZipFile]::CreateFromDirectory((Join-Path $stage $Skill), $tmpZip, [IO.Compression.CompressionLevel]::Optimal, $true)
            if ($imgSrc) {
                $tmpImg = Join-Path $stage 'preview.jpg'
                try { Save-Preview $imgSrc $tmpImg } catch { Fail 1 ('ทำภาพประกอบไม่ได้: ' + $_.Exception.Message + ' (ส่งโดยไม่มีภาพได้ด้วย -NoImage)') }
            }
            # The zip goes in first under a temporary name; the .json appears last, so a half-copied version is never listed.
            Copy-Item -LiteralPath $tmpZip -Destination ($zipPath + '.partial') -Force
            Move-Item -LiteralPath ($zipPath + '.partial') -Destination $zipPath
            $manifest.zip_bytes = (Get-Item -LiteralPath $zipPath).Length
            if ($imgSrc) {
                $imgName = $Skill + '_v' + $new + '.jpg'
                Copy-Item -LiteralPath $tmpImg -Destination (Join-Path $dir $imgName) -Force
                $manifest.image = $imgName; $manifest.image_from = Split-Path $imgSrc -Leaf
            }
            Write-Json $jsonPath $manifest
            Remove-Item -LiteralPath $tmpZip -Force
        } finally { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
        Write-Json (Join-Path $local.Dir $ManifestName) $manifest
        # The hub's own script also sits at the top of the hub, so a new computer can install it the first time.
        if ($Skill -eq 'teamflow-skill-hub' -and (Test-Path -LiteralPath (Join-Path $local.Dir 'skillhub.ps1'))) {
            Copy-Item -LiteralPath (Join-Path $local.Dir 'skillhub.ps1') -Destination (Join-Path $hub 'skillhub.ps1') -Force
            Write-FirstRunFile $hub
        }
        Remove-Item -LiteralPath (Join-Path $local.Dir $PendingName) -Force -ErrorAction SilentlyContinue
        # Remember who sends from this computer, so next time nobody has to type it.
        try { Write-Json $ConfigPath ([ordered]@{ author = $Author.Trim() }) } catch { }
        $Script:Out.version = $new; $Script:Out.based_on = $latestVer; $Script:Out.zip = $zipPath; $Script:Out.image = Prop ([pscustomobject]$manifest) 'image' ''
        Say ('ส่ง ' + $Skill + ' v' + $new + ' ขึ้นคลังแล้ว (แก้ต่อจาก v' + $latestVer + ')' + $(if ($imgSrc) { ' พร้อมภาพประกอบ' } else { '' }) + ' โปรแกรม Google Drive จะอัปโหลดให้เอง') 'Green'
        Finish 0
    }

    'install' {
        $hub = Find-Hub
        $versions = Get-HubVersions $hub $Skill
        if (-not $versions.Count) { Fail 1 ('ยังไม่มีสกิล ' + $Skill + ' ในคลัง') }
        $target = Get-Latest $versions
        if ($Version) {
            $target = $versions | Where-Object { $_.Version -eq $Version } | Select-Object -First 1
            if (-not $target) { Fail 1 ('ไม่มี ' + $Skill + ' v' + $Version + ' ในคลัง') }
        }
        $local = Get-LocalState $Skill
        $Script:Out.version = $target.Version
        if ($local.Installed -and -not $local.Modified -and $local.Version -eq $target.Version) { $Script:Out.already = $true; Say ($Skill + ' v' + $target.Version + ' ติดตั้งอยู่แล้ว') 'Green'; Complete-HubInstall; Finish 0 }
        if ($local.Installed -and $local.Modified -and -not $Force) {
            Fail 3 ('สกิล ' + $Skill + ' ในเครื่องนี้มีการแก้ที่ยังไม่ได้ส่งขึ้นคลัง ถ้าอยากเก็บไว้ให้ส่งขึ้นคลังก่อน (publish หรือ prepare-merge) ถ้าจะแทนที่เลยให้ใส่ -Force (ของเดิมจะถูกสำรองไว้)') @{ local_version = $local.Version }
        }

        $newDir = Expand-Version $target $Skill
        $problems = Test-Skill $newDir $Skill
        $expected = Prop (Read-Json (Join-Path $newDir $ManifestName)) 'hash' ''
        if ($expected -ne (Get-SkillHash (Get-SkillFiles $newDir))) { $problems.Add('ไฟล์ใน zip ไม่ตรงกับที่บันทึกไว้ตอนส่ง') }
        if ($problems.Count) { Fail 1 ('ไม่ติดตั้ง v' + $target.Version + ' เพราะตรวจไม่ผ่าน: ' + ($problems -join ' | ')) @{ problems = @($problems) } }

        $backup = ''
        if (Test-Path -LiteralPath $local.Dir) {
            $backup = Join-Path (Join-Path $BackupRoot $Skill) ((Stamp) + '-v' + $local.Version)
            New-Item -ItemType Directory -Path (Split-Path $backup -Parent) -Force | Out-Null
            Copy-Item -LiteralPath $local.Dir -Destination $backup -Recurse
        }
        $old = $local.Dir + '.old-' + (Stamp)
        if (Test-Path -LiteralPath $local.Dir) { Move-Item -LiteralPath $local.Dir -Destination $old }
        try {
            New-Item -ItemType Directory -Path $SkillsRoot -Force | Out-Null
            Copy-Item -LiteralPath $newDir -Destination $local.Dir -Recurse
            $after = Get-LocalState $Skill
            if (-not $after.Installed -or $after.Modified -or $after.Version -ne $target.Version) { throw 'ติดตั้งแล้วตรวจไม่ผ่าน' }
        } catch {
            if (Test-Path -LiteralPath $local.Dir) { Remove-Item -LiteralPath $local.Dir -Recurse -Force }
            if (Test-Path -LiteralPath $old) { Move-Item -LiteralPath $old -Destination $local.Dir }
            Fail 1 ('ติดตั้งไม่สำเร็จ คืนสกิลเดิมให้แล้ว: ' + $_.Exception.Message)
        } finally {
            Remove-Item -LiteralPath (Split-Path $newDir -Parent) -Recurse -Force -ErrorAction SilentlyContinue
        }
        if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Recurse -Force }
        # Keep the newest few backups per skill.
        $bdir = Join-Path $BackupRoot $Skill
        if (Test-Path -LiteralPath $bdir) {
            Get-ChildItem -LiteralPath $bdir -Directory | Sort-Object Name -Descending | Select-Object -Skip $KeepBackups | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force }
        }
        $Script:Out.backup = $backup
        Say ('ติดตั้ง ' + $Skill + ' v' + $target.Version + ' แล้ว' + $(if ($backup) { ' (สำรองของเดิมไว้ที่ ' + $backup + ')' } else { '' })) 'Green'
        Say 'เปิดหน้าต่างแชทใหม่ใน Claude เพื่อให้ใช้สกิลเวอร์ชันนี้'
        Complete-HubInstall
        Finish 0
    }

    'prepare-merge' {
        $hub = Find-Hub
        $versions = Get-HubVersions $hub $Skill
        $latest = Get-Latest $versions
        if (-not $latest) { Fail 1 ('ยังไม่มีสกิล ' + $Skill + ' ในคลัง ส่งได้เลยด้วย publish') }
        $local = Get-LocalState $Skill
        if (-not $local.Installed) { Fail 1 ('ไม่มีสกิล ' + $Skill + ' ในเครื่อง') }
        $ws = Join-Path ([IO.Path]::GetTempPath()) ('skillhub-merge\' + $Skill + '-' + (Stamp))
        New-Item -ItemType Directory -Path $ws -Force | Out-Null
        $latestDir = Expand-Version $latest $Skill
        Copy-SkillFiles $latestDir (Join-Path $ws 'latest')
        Remove-Item -LiteralPath (Split-Path $latestDir -Parent) -Recurse -Force
        $base = $versions | Where-Object { $_.Version -eq $local.Version } | Select-Object -First 1
        $baseDir = ''
        if ($base) {
            $b = Expand-Version $base $Skill
            Copy-SkillFiles $b (Join-Path $ws 'base')
            Remove-Item -LiteralPath (Split-Path $b -Parent) -Recurse -Force
            $baseDir = Join-Path $ws 'base'
        }
        Copy-SkillFiles $local.Dir (Join-Path $ws 'mine')
        $Script:Out.workspace = $ws; $Script:Out.base = $baseDir; $Script:Out.latest = (Join-Path $ws 'latest'); $Script:Out.mine = (Join-Path $ws 'mine')
        $Script:Out.local_version = $local.Version; $Script:Out.latest_version = $latest.Version; $Script:Out.skill_dir = $local.Dir
        Say ('เตรียมแฟ้มรวมงานไว้ที่ ' + $ws)
        Say ('  latest = v' + $latest.Version + ' จากคลัง (' + (Prop $latest.Manifest 'author' '') + ': ' + (Prop $latest.Manifest 'notes' '') + ')')
        Say ('  base   = v' + $local.Version + ' ที่เครื่องนี้เริ่มแก้' + $(if ($base) { '' } else { ' (ไม่มีในคลัง)' }))
        Say ('  mine   = ของในเครื่องนี้')
        Say ('ให้ Claude รวม: เอา latest เป็นหลัก แล้วใส่สิ่งที่ mine เปลี่ยนจาก base ลงไป เขียนผลลงแฟ้ม ' + $local.Dir + ' แล้วสั่ง mark-merged')
        Finish 0
    }

    'mark-merged' {
        $hub = Find-Hub
        $latest = Get-Latest (Get-HubVersions $hub $Skill)
        if (-not $latest) { Fail 1 ('ยังไม่มีสกิล ' + $Skill + ' ในคลัง') }
        $local = Get-LocalState $Skill
        if (-not $local.Installed) { Fail 1 ('ไม่มีสกิล ' + $Skill + ' ในเครื่อง') }
        $problems = Test-Skill $local.Dir $Skill
        if ($problems.Count) { Fail 1 ('ผลที่รวมแล้วยังตรวจไม่ผ่าน: ' + ($problems -join ' | ')) @{ problems = @($problems) } }
        # Now based on the latest version, and marked as changed so publish sends it.
        $man = [ordered]@{ skill = $Skill; version = $latest.Version; based_on = (Prop $latest.Manifest 'based_on' 0); author = (Prop $latest.Manifest 'author' ''); notes = 'รวมกับ v' + $latest.Version + ' ในเครื่องนี้'; hash = 'merged' }
        Write-Json (Join-Path $local.Dir $ManifestName) $man
        $Script:Out.version = $latest.Version
        Say ('บันทึกแล้วว่า ' + $Skill + ' ในเครื่องนี้รวมกับ v' + $latest.Version + ' แล้ว ส่งด้วย publish ได้เลย') 'Green'
        Finish 0
    }
}
