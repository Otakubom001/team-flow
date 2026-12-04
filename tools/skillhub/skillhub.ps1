#requires -Version 5.1
<#
คลังสกิลทีม (Team Flow) - ส่งสกิลขึ้นคลังกลางใน Google Drive, ติดตั้งเวอร์ชันล่าสุด, กันแก้ทับกัน

คลังอยู่ที่ Google Drive  WORK 🎬 > 4.คลังสกิล  (เห็นในเครื่องผ่านโปรแกรม Google Drive เช่น G:\My Drive\...)
  4.คลังสกิล\<ชื่อสกิล>\<ชื่อสกิล>_v<เลข>.zip   ไฟล์สกิลทั้งแฟ้ม
  4.คลังสกิล\<ชื่อสกิล>\<ชื่อสกิล>_v<เลข>.json  ใครส่ง เมื่อไหร่ แก้อะไร แก้ต่อจากเวอร์ชันไหน
ในแฟ้มสกิลที่ติดตั้งจากคลังจะมี SKILL-VERSION.json บอกว่าเป็นเวอร์ชันไหน

คำสั่ง (เรียกด้วย powershell -ExecutionPolicy Bypass -File skillhub.ps1 <คำสั่ง> ...):
  status                          สกิลในคลังกับในเครื่อง ตรงกันไหม มีเวอร์ชันใหม่ไหม
  check <สกิล>                    ตรวจสกิลในเครื่องก่อนส่ง
  changes <สกิล>                  ไฟล์ไหนเพิ่ม/แก้/ลบ เทียบกับเวอร์ชันที่ติดตั้งไว้ (ให้ Claude สรุปว่าแก้อะไร)
  preview <สกิล>                  ภาพประกอบที่จะแนบไปกับเวอร์ชันใหม่ (จาก -Image หรือปกเรื่องล่าสุด)
  publish <สกิล> -Notes "..." [-Author "ชื่อ"] [-Image ภาพ | -NoImage]
                                  ส่งเป็นเวอร์ชันใหม่ (ต้องแก้ต่อจากเวอร์ชันล่าสุด) ชื่อคนส่งจำไว้หลังส่งครั้งแรก
  HUB-INFO.json ในแฟ้มสกิล: ชื่อ/คำอธิบายภาษาไทยที่แสดงบนเว็บ ประเภท (work/tool) และ preview = "latest-story-cover"
  install <สกิล> [-Version N] [-Force]        ติดตั้ง (สำรองของเดิมไว้ก่อนเสมอ ถ้าพังจะคืนของเดิม)
  prepare-merge <สกิล>            เตรียมแฟ้มให้ Claude รวมงานในเครื่องกับเวอร์ชันล่าสุด
  mark-merged <สกิล>              บอกว่ารวมกับเวอร์ชันล่าสุดแล้ว พร้อมส่ง
รหัสจบ: 0 สำเร็จ, 1 ผิดพลาด, 2 ต้องรวมกับเวอร์ชันล่าสุดก่อน, 3 มีงานในเครื่องที่ยังไม่ได้ส่ง
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][ValidateSet('status', 'check', 'changes', 'preview', 'publish', 'install', 'prepare-merge', 'mark-merged')][string]$Command = 'status',
    [Parameter(Position = 1)][string]$Skill = '',
    [int]$Version = 0,
    [string]$Notes = '',
    [string]$Author = $env:TEAMFLOW_NAME,
    [string]$Image = '',
    [switch]$NoImage,
    [switch]$Force,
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
$StoryFolderName = '1.การ์ตูนเรื่องสั้น AI'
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
        if ($skip -or $f.Extension -eq '.pyc' -or $rel -eq $ManifestName) { continue }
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
    }
}

# Newest story cover in "1.การ์ตูนเรื่องสั้น AI" (next to the hub in WORK 🎬), also inside its "ลงแล้ว" folder.
function Find-LatestCover([string]$hub) {
    $parent = Split-Path $hub -Parent
    $stories = Get-ChildItem -LiteralPath $parent -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name.Trim() -like "$StoryFolderName*" } | Select-Object -First 1
    if (-not $stories) { return $null }
    $dirs = @(Get-ChildItem -LiteralPath $stories.FullName -Directory -ErrorAction SilentlyContinue)
    foreach ($p in @($dirs | Where-Object { $_.Name -match 'ลง(แ|เเ)ล้ว' })) { $dirs += @(Get-ChildItem -LiteralPath $p.FullName -Directory -ErrorAction SilentlyContinue) }
    $best = $null; $bestNo = -1
    foreach ($d in $dirs) {
        $m = [regex]::Match($d.Name, '^\s*(\d+)\s*\.')
        if (-not $m.Success -or [int]$m.Groups[1].Value -eq 0 -or [int]$m.Groups[1].Value -le $bestNo) { continue }
        $pics = @(Get-ChildItem -LiteralPath $d.FullName -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^\.(png|jpe?g)$' -and $_.Name -like 'ปก*' })
        $pick = @($pics | Where-Object { $_.Name -like '*YouTube*' }) + $pics | Select-Object -First 1
        if ($pick) { $best = $pick; $bestNo = [int]$m.Groups[1].Value }
    }
    return $best
}

# A web-sized JPEG copy of the picture (max 1280 px wide), so the page loads fast.
function Save-Preview([string]$src, [string]$dest) {
    Add-Type -AssemblyName System.Drawing
    $img = [Drawing.Image]::FromFile($src)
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
    } finally { $img.Dispose() }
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
    return $null
}

function Get-Config { $c = Read-Json $ConfigPath; if ($c) { return $c } return [pscustomobject]@{} }

function Copy-SkillFiles([string]$from, [string]$to) {
    New-Item -ItemType Directory -Path $to -Force | Out-Null
    $files = Get-SkillFiles $from
    foreach ($f in $files) {
        $dest = Join-Path $to ($f.Rel.Replace('/', '\'))
        New-Item -ItemType Directory -Path (Split-Path $dest -Parent) -Force | Out-Null
        Copy-Item -LiteralPath $f.Full -Destination $dest -Force
    }
}

# ---------------------------------------------------------------------------------------------
if ($Command -ne 'status') {
    if (-not $Skill) { Fail 1 'ต้องบอกชื่อสกิล เช่น skillhub.ps1 install einil-horror-clips' }
    Test-SkillName $Skill
    $Script:Out.skill = $Skill
}

switch ($Command) {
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
        $src = Resolve-PreviewSource $hub $info
        $Script:Out.title = $info.title; $Script:Out.kind = $info.kind; $Script:Out.image = $src
        if ($src) { Say ('ภาพที่จะแนบ: ' + $src) } else { Say 'ไม่มีภาพแนบ (ใส่ -Image "ไฟล์ภาพ" ได้)' }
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
            $rows += [pscustomobject]@{ skill = $n; local_version = $local.Version; latest_version = $lv; latest_author = (Prop (Prop $latest 'Manifest') 'author' ''); state = $state }
            Say ('{0,-28} เครื่องนี้ v{1}  คลัง v{2}  {3}' -f $n, $local.Version, $lv, $label)
        }
        $Script:Out.skills = $rows
        Finish 0
    }

    'publish' {
        $hub = Find-Hub
        if (-not $Author) { $Author = [string](Prop (Get-Config) 'author' '') }
        if (-not $Author) { Fail 1 'ใส่ชื่อคนส่งด้วย -Author "ชื่อ" (ครั้งแรกครั้งเดียว เครื่องจะจำไว้)' }
        if (-not $Notes) { Fail 1 'ใส่ว่าแก้อะไรด้วย -Notes "..."' }
        $local = Get-LocalState $Skill
        if (-not $local.Installed) { Fail 1 ('ไม่มีสกิล ' + $Skill + ' ในเครื่อง (' + $local.Dir + ')') }
        $problems = Test-Skill $local.Dir $Skill
        if ($problems.Count) { Fail 1 ('สกิลยังส่งไม่ได้: ' + ($problems -join ' | ')) @{ problems = @($problems) } }
        $versions = Get-HubVersions $hub $Skill
        $latest = Get-Latest $versions
        $latestVer = 0; if ($latest) { $latestVer = $latest.Version }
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
        }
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
        if ($local.Installed -and -not $local.Modified -and $local.Version -eq $target.Version) { Say ($Skill + ' v' + $target.Version + ' ติดตั้งอยู่แล้ว') 'Green'; Finish 0 }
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
