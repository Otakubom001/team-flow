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
ผู้ดูแล: HUB-INFO.json "maintainers" ส่งเวอร์ชันใหม่ได้เฉพาะคนในรายชื่อ (เปลี่ยนรายชื่อและเพิ่มสกิลใหม่ได้เฉพาะ $Admins)
รหัสจบ: 0 สำเร็จ, 1 ผิดพลาด, 2 ต้องรวมกับเวอร์ชันล่าสุดก่อน, 3 มีงานในเครื่องที่ยังไม่ได้ส่ง, 4 ไม่ใช่ผู้ดูแลสกิลนี้
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][ValidateSet('status', 'sync', 'note', 'link', 'register', 'edit', 'check', 'changes', 'preview', 'publish', 'install', 'prepare-merge', 'mark-merged')][string]$Command = 'status',
    [Parameter(Position = 1)][string]$Skill = '',
    [int]$Version = 0,
    [string]$Notes = '',
    [string]$Author = $env:TEAMFLOW_NAME,
    [string]$Image = '',
    [switch]$NoImage,
    [switch]$ClearNotes,
    [switch]$Force,
    [string]$Url = '',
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

function Say([string]$text, [string]$color = '') {
    if ($Json) { return }
    if ($color) { Write-Host $text -ForegroundColor $color } else { Write-Host $text }
}
function Finish([int]$code = 0) {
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
        $msg = $(if ($r.Out.PSObject.Properties['backup'] -and $r.Out.backup) { 'ติดตั้ง ' + $link.skill + ' v' + $r.Out.version + ' แล้ว (สำรองของเดิมไว้ให้แล้ว)' } else { $link.skill + ' v' + $r.Out.version + ' ติดตั้งอยู่แล้ว' })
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
    $r = Invoke-Self $a
    if ($pv.Out.PSObject.Properties['candidates_dir'] -and $pv.Out.candidates_dir) { Remove-Item -LiteralPath ([string]$pv.Out.candidates_dir) -Recurse -Force -ErrorAction SilentlyContinue }
    if ($r.Code -eq 0 -and $r.Out.PSObject.Properties['version']) { Show-Box ('ส่ง ' + $title + ' v' + $r.Out.version + ' ขึ้นคลังแล้ว' + "`n`nโปรแกรม Google Drive จะอัปโหลดให้ภายในไม่กี่นาที แล้วหน้าเว็บคลังสกิลจะแสดงเวอร์ชันนี้") }
    elseif ($r.Code -eq 2) { Show-Box ('มีคนส่งเวอร์ชันใหม่กว่าก่อน ให้ Claude รวมงานก่อน โดยบอก Claude ว่า "รวมสกิล ' + $name + ' กับเวอร์ชันล่าสุดในคลัง"') 'warn' }
    else { Show-Box ('ส่งไม่สำเร็จ: ' + $r.Out.error) 'error' }
}

function Show-New {
    $hub = $null; try { $hub = (Invoke-Self @('status')).Out.hub } catch { }
    $inHub = @(); if ($hub -and (Test-Path -LiteralPath $hub)) { $inHub = @(Get-ChildItem -LiteralPath $hub -Directory | ForEach-Object { $_.Name }) }
    $candidates = @()
    if (Test-Path -LiteralPath $SkillsRoot) {
        $candidates = @(Get-ChildItem -LiteralPath $SkillsRoot -Directory | Where-Object {
            $_.Name -match '^[a-z0-9][a-z0-9-]{0,63}$' -and $inHub -notcontains $_.Name -and (Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md'))
        } | ForEach-Object { $_.Name })
    }
    if (-not $candidates.Count) { Show-Box 'ไม่เจอสกิลในเครื่องที่ยังไม่อยู่ในคลัง (สกิลอยู่ที่ .claude\skills ในแฟ้มผู้ใช้)'; return }

    $form = New-Form 'ส่งสกิลใหม่ขึ้นคลังทีม' 640 470
    [void](New-Label $form 'สกิลในเครื่องที่ยังไม่อยู่ในคลัง' 16 14 300)
    $list = New-Object Windows.Forms.ListBox; $list.Location = New-Object Drawing.Point(16, 40); $list.Size = New-Object Drawing.Size(250, 260)
    [void]$list.Items.AddRange([object[]]$candidates); $form.Controls.Add($list)
    [void](New-Label $form 'ชื่อภาษาไทยบนเว็บ' 284 40 340)
    $title = New-Object Windows.Forms.TextBox; $title.Location = New-Object Drawing.Point(284, 66); $title.Size = New-Object Drawing.Size(340, 28); $form.Controls.Add($title)
    [void](New-Label $form 'สกิลนี้ทำอะไร (1–2 ประโยค)' 284 104 340)
    $about = New-Object Windows.Forms.TextBox; $about.Multiline = $true; $about.Location = New-Object Drawing.Point(284, 130); $about.Size = New-Object Drawing.Size(340, 100); $form.Controls.Add($about)
    $work = New-Object Windows.Forms.RadioButton; $work.Text = 'สกิลทำงาน'; $work.Location = New-Object Drawing.Point(284, 242); $work.Size = New-Object Drawing.Size(150, 26); $work.Checked = $true
    $tool = New-Object Windows.Forms.RadioButton; $tool.Text = 'ตัวช่วยระบบ'; $tool.Location = New-Object Drawing.Point(440, 242); $tool.Size = New-Object Drawing.Size(150, 26)
    $form.Controls.AddRange(@($work, $tool))
    [void](New-Label $form ('ผู้ดูแล (ส่งเวอร์ชันใหม่ได้) คั่นด้วย , — ค่าเริ่มต้น: ' + ($Admins -join ', ')) 16 316 610)
    $owners = New-Object Windows.Forms.TextBox; $owners.Location = New-Object Drawing.Point(16, 342); $owners.Size = New-Object Drawing.Size(300, 28); $owners.Text = ($Admins -join ', '); $form.Controls.Add($owners)
    $author = Add-AuthorBox $form 380
    [void](Add-Buttons $form 'ถัดไป' 424)
    $list.Add_SelectedIndexChanged({
        $dir = Join-Path $SkillsRoot ([string]$list.SelectedItem)
        $info = Get-HubInfo $dir
        $title.Text = $info.title; $about.Text = $info.about; $tool.Checked = ($info.kind -eq 'tool'); $work.Checked = -not $tool.Checked
        if (-not $about.Text) {
            $md = [IO.File]::ReadAllText((Join-Path $dir 'SKILL.md'), [Text.Encoding]::UTF8)
            $d = [regex]::Match($md, '(?m)^description:\s*(.+)$'); if ($d.Success) { $about.Text = $d.Groups[1].Value.Trim().Trim('"') }
        }
        if ($info.maintainers.Count) { $owners.Text = $info.maintainers -join ', ' }
    }.GetNewClosure())
    $list.SelectedIndex = 0
    while ($true) {
        if ($form.ShowDialog() -ne 'OK') { return }
        if (-not $title.Text.Trim()) { Show-Box 'ใส่ชื่อภาษาไทยของสกิล' 'warn'; continue }
        if (-not $author.Text.Trim()) { Show-Box 'ใส่ชื่อคนส่ง' 'warn'; continue }
        break
    }
    $name = [string]$list.SelectedItem
    if ($Admins -notcontains $author.Text.Trim()) { Show-Box ('สกิลใหม่ส่งขึ้นคลังได้เฉพาะ ' + ($Admins -join ', ')) 'warn'; return }
    # Keep any other fields (e.g. preview) and write the web info into the skill.
    $infoPath = Join-Path (Join-Path $SkillsRoot $name) $InfoName
    $old = Read-Json $infoPath
    $info = [ordered]@{}
    if ($old) { foreach ($pp in $old.PSObject.Properties) { $info[$pp.Name] = $pp.Value } }
    $info.title = $title.Text.Trim(); $info.about = ($about.Text -replace '\s+', ' ').Trim(); $info.kind = $(if ($tool.Checked) { 'tool' } else { 'work' })
    $info.maintainers = @($owners.Text -split '[,،]' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    Write-Json $infoPath $info
    try { Write-Json $ConfigPath ([ordered]@{ author = $author.Text.Trim() }) } catch { }
    Show-Publish $name $true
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
        if ($local.Installed -and -not $local.Modified -and $local.Version -eq $target.Version) { Say ($Skill + ' v' + $target.Version + ' ติดตั้งอยู่แล้ว') 'Green'; Complete-HubInstall; Finish 0 }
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
