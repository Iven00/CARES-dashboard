<#
 dispatch_v2.ps1 — CARES 派工（依 AI-System 01.06 派工與交握、01.05.01 票據與資源交接、01.03.12.05 拆票與派工、01.03.10 範本 F）
 與舊 dispatch_tickets.ps1 並存，不修改它。相容 Windows PowerShell 5.1 與 pwsh 7。

 設計原則（睿思）：程式只做「可決定的後置檢查」，需要判斷的事（怎麼拆票、功能邊界）交給模型，不寫死在程式裡。
   程式檢查：缺範圍／缺排除範圍、多個父 Task／多個 Owner、meta 宣告的功能數（features 必須恰好 1）、
             循環／懸空／不存在／格式錯誤的前置票號、前置條件非可觀察、缺 DoR／DoD、meta 損毀、檔案缺漏。
   模型負責：拆分決定、features 與範圍文字怎麼寫。舊的「標題連接詞／AC 子句數」啟發式預設關閉（lint.heuristic_enabled=false），
             開啟時也只產生警告 W10，不會擋票。

 流程（每個 tick）：
   檢查 tickets.md／meta → 逐票驗證（READY／HELD／REFUSED + 原因碼）→ 對帳執行中的嘗試 →
   對每張 READY 且前置已交付的候選票：重查 6 個條件 → 原子保留槽位 → 寫嘗試紀錄 → 啟動 worker →
   確認接手（逾時／拒絕則對帳，不盲目重派）→ 確認後才把 tickets.md 寫成「執行中」與開始時間。
 回程：worker 結束碼 + 證據檔都符合才算 RETURNED；預設仍須人工 -Accept 才標「已交付」
 （01.03.13：自驗之後還要獨立審查；auto_deliver_on_evidence=true 可略過，僅供模擬）。

 原因碼：L01 缺欄位／占位值　L02 上游缺產物或證據　L03 路徑不合法　L04 功能數不是 1　L06 多個父 Task／Owner 或與區段 K 不符
         L08 meta 欄位型別錯　L09 DoR 條件結構錯　L10 狀態值不合法　L11 meta 上游與 tickets.md 不一致　L12 允許／排除路徑重疊
         L13 缺 dor_conditions（F-0.5）　G01 前置票不存在　G02 循環依賴　G03 自我依賴　G04 票號重複　G05 票號格式錯　G06 標題無法解析
         H01 待討論（hold）　H02 前置條件非可觀察　P1~P7 開工前重查　E01~E06、E99 致命錯誤（結束碼 2）

 開關：-DryRun 只印計畫，不啟動、不寫檔；-Lint 只跑檢查；-Convert 產生 ticket_meta.json 骨架；-Report 檔案 輸出 JSON 驗證報告；
       -Strict 搭配 -Lint/-DryRun：有任何 HELD／REFUSED 就以結束碼 1 結束；
       -UntilIdle 持續 tick 到沒有執行中且無可派；-Only T-001,T-002 限定候選；-Accept/-Reject T-xxx。
#>
[CmdletBinding()]
param(
  [string]$Root = $PSScriptRoot,
  [string]$Config = '',
  [string]$TicketsFile = '',
  [string]$MetaFile = '',
  [string[]]$Only = @(),
  [switch]$DryRun,
  [switch]$Lint,
  [switch]$Convert,
  [switch]$UntilIdle,
  [int]$IntervalSec = 2,
  [int]$MaxTicks = 300,
  [string]$Accept = '',
  [string]$Reject = '',
  [string]$Report = '',
  [switch]$Strict
)
$ErrorActionPreference = 'Stop'
$Only = @($Only | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
$script:Utf8 = New-Object System.Text.UTF8Encoding $false
function Stop-Fatal([string]$code, [string]$msg) { Write-Host "FATAL ${code}: $msg"; exit 2 }
if (-not $Config) { $Config = Join-Path $PSScriptRoot 'dispatch_config.json' }
if (-not (Test-Path -LiteralPath $Root -PathType Container)) { Stop-Fatal 'E05' "Root 資料夾不存在：$Root" }
$Root = (Resolve-Path -LiteralPath $Root).Path
if (-not $TicketsFile) { $TicketsFile = Join-Path $Root 'tickets.md' }
if (-not $MetaFile) { $MetaFile = Join-Path $Root 'ticket_meta.json' }
$Config = [System.IO.Path]::GetFullPath($Config); $TicketsFile = [System.IO.Path]::GetFullPath($TicketsFile); $MetaFile = [System.IO.Path]::GetFullPath($MetaFile)
if ($Report) { $Report = [System.IO.Path]::GetFullPath($Report) }
$onWin = ($env:OS -eq 'Windows_NT')
$hostExe = (Get-Process -Id $PID).Path

function ConvertTo-Hash($o) {
  if ($null -eq $o) { return $null }
  if ($o -is [System.Management.Automation.PSCustomObject]) {
    $h = [ordered]@{}
    foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = ConvertTo-Hash $p.Value }
    return $h
  }
  if ($o -is [System.Collections.IEnumerable] -and $o -isnot [string]) {
    $l = @(); foreach ($i in $o) { $l += , (ConvertTo-Hash $i) }; return , $l
  }
  return $o
}
function Read-Json([string]$path) {
  $txt = [System.IO.File]::ReadAllText($path, $script:Utf8)
  if ([string]::IsNullOrWhiteSpace($txt)) { throw "空檔案：$path" }
  ConvertTo-Hash ($txt | ConvertFrom-Json)
}
# 原子寫入：先寫暫存檔、確認長度，再搬移覆蓋（Windows 上檔案被監看程式短暫鎖住時重試）。中途失敗不會留下半個目標檔。
function Write-AtomicText([string]$path, [string]$text) {
  $tmp = $path + '.tmp.' + $PID
  [System.IO.File]::WriteAllText($tmp, $text, $script:Utf8)
  if ($text.Length -gt 0 -and (Get-Item -LiteralPath $tmp).Length -eq 0) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue; throw "暫存檔寫入後長度為 0：$tmp" }
  for ($try = 1; $try -le 5; $try++) {
    try { Move-Item -LiteralPath $tmp -Destination $path -Force; return }
    catch { if ($try -eq 5) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue; throw }; Start-Sleep -Milliseconds (200 * $try) }
  }
}
function Write-Json([string]$path, $obj) { Write-AtomicText $path ($obj | ConvertTo-Json -Depth 8) }
function Get-LintVal([string]$key, $default) {
  if ($cfg.Contains('lint') -and $cfg.lint -is [System.Collections.IDictionary] -and $cfg.lint.Contains($key) -and $null -ne $cfg.lint[$key]) { return $cfg.lint[$key] }
  return $default
}

# ---------------- 設定檔 ----------------
if (-not (Test-Path -LiteralPath $Config -PathType Leaf)) { Stop-Fatal 'E01' "找不到設定檔：$Config" }
try { $cfg = Read-Json $Config } catch { Stop-Fatal 'E01' "設定檔不是合法 JSON：$Config（$($_.Exception.Message)）" }
function Test-Config {
  $p = @()
  if ($cfg -isnot [System.Collections.IDictionary]) { Stop-Fatal 'E01' '設定檔最上層必須是物件' }
  $cap = 0; if (-not [int]::TryParse([string]$cfg.capacity, [ref]$cap) -or $cap -lt 1) { $p += 'capacity 必須是 >= 1 的整數' }
  $ws = @($cfg.workers)
  if ($ws.Count -lt 1) { $p += 'workers 至少要有 1 個' }
  $seen = @{}
  foreach ($w in $ws) {
    if ($w -isnot [System.Collections.IDictionary] -or -not $w.Contains('id') -or [string]$w.id -notmatch '^[A-Za-z0-9_-]+$') { $p += 'worker 需要 id（僅限英數、底線、連字號）'; continue }
    if ($seen.ContainsKey([string]$w.id)) { $p += "worker id 重複：$($w.id)" }; $seen[[string]$w.id] = 1
  }
  if (-not $cfg.worker -or -not $cfg.worker.command) { $p += 'worker.command 未設定' }
  if (-not $cfg.state_dir -or ([string]$cfg.state_dir) -match '(^|[\\/])\.\.([\\/]|$)' -or [System.IO.Path]::IsPathRooted([string]$cfg.state_dir)) { $p += 'state_dir 必須是不含 .. 的相對路徑' }
  if ($p.Count -gt 0) { Stop-Fatal 'E04' ('設定檔不合法：' + ($p -join '；')) }
}
Test-Config
$script:Mutating = -not ($DryRun -or $Lint -or $Convert)
if ($Accept -or $Reject) { $script:Mutating = $true }
$stateDir = Join-Path $Root $cfg.state_dir
foreach ($d in @('', 'attempts', 'leases', 'logs', 'evidence', 'backup')) {
  $p = Join-Path $stateDir $d
  if ($script:Mutating -and -not (Test-Path -LiteralPath $p)) { New-Item -ItemType Directory -Path $p -Force | Out-Null }
}
$logFile = Join-Path $stateDir 'dispatch.log'
function Write-Log([string]$msg) {
  $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ' + $msg
  Write-Host $line
  if ($script:Mutating -and (Test-Path -LiteralPath $stateDir)) { [System.IO.File]::AppendAllText($logFile, $line + "`n", $script:Utf8) }
}
function Get-Capacity { [Math]::Min([int]$cfg.capacity, @($cfg.workers).Count) }
# 清掉上次中斷留下的暫存檔（超過 30 秒、不是正在寫的）
function Clear-StaleTmp {
  foreach ($f in @($TicketsFile, $MetaFile)) {
    $dir = Split-Path -Parent $f; $leaf = Split-Path -Leaf $f
    if (-not (Test-Path -LiteralPath $dir)) { continue }
    foreach ($x in @(Get-ChildItem -LiteralPath $dir -Filter ($leaf + '.tmp*') -ErrorAction SilentlyContinue)) {
      if (((Get-Date) - $x.LastWriteTime).TotalSeconds -gt 30) { Remove-Item -LiteralPath $x.FullName -Force -ErrorAction SilentlyContinue; Write-Log "CLEAN 移除中斷遺留的暫存檔 $($x.Name)" }
    }
  }
}

# ---------------- tickets.md 解析 ----------------
$script:ParseProblems = @()
function Read-Tickets {
  if (-not (Test-Path -LiteralPath $TicketsFile -PathType Leaf)) { Stop-Fatal 'E02' "找不到 tickets.md：$TicketsFile" }
  $text = [System.IO.File]::ReadAllText($TicketsFile, $script:Utf8)
  if ([string]::IsNullOrWhiteSpace($text)) { Stop-Fatal 'E02' "tickets.md 是空的：$TicketsFile" }
  $idPat = [string](Get-LintVal 'id_pattern' '^T-[0-9A-Z]{1,6}$')
  $lines = $text -split "`n"
  $items = @(); $section = ''; $cur = $null; $lineNo = 0
  $script:ParseProblems = @()
  foreach ($raw in $lines) {
    $lineNo++
    $line = $raw.TrimEnd("`r")
    if ($line -match '^## ') { $section = $line; if ($cur) { $items += $cur; $cur = $null }; continue }
    if ($line -match '^###\s') {
      if ($line -match '^###\s+(?:\((?<up>[^)]*)\)\s+)?(?<id>T-[A-Za-z0-9]+)\s+(?<title>.+)$') {
        if ($cur) { $items += $cur }
        $mUp = $Matches['up']; $mId = $Matches['id']; $mTitle = $Matches['title']
        $probs = @()
        $up = @(); if ($mUp) { $up = @([regex]::Matches($mUp, 'T-[A-Za-z0-9]+') | ForEach-Object { $_.Value }) }
        if ($mUp -and $up.Count -eq 0) { $probs += "G06 前置括號內沒有有效票號：($mUp)" }
        if ($mId -cnotmatch $idPat) { $probs += "G05 票號格式不合法：$mId（需符合 $idPat）" }
        foreach ($u in $up) { if ($u -cnotmatch $idPat) { $probs += "G05 前置票號格式不合法：$u" } }
        $k = ''; if ($section -match 'K\d+(\.\d+)+') { $k = $Matches[0] }
        $num = 0; if ($mId -match '(\d+)[A-Z]?$') { $num = [int]$Matches[1] }
        $cur = [pscustomobject]@{ Id = $mId; Number = $num; Title = $mTitle.Trim(); Upstream = $up; Parent = $k; Line = $lineNo
          SRS = ''; AC = ''; DOD = ''; DOR = ''; Status = ''; Started = ''; Body = @(); Problems = $probs }
      } else {
        if ($cur) { $items += $cur; $cur = $null }
        $script:ParseProblems += "G06 第 $lineNo 行標題無法解析：$line"
      }
      continue
    }
    if ($cur) {
      $cur.Body += $line
      if ($line -match '^- SRS：(.*)$') { $cur.SRS = $Matches[1].Trim() }
      elseif ($line -match '^- AC：(.*)$') { $cur.AC = $Matches[1].Trim() }
      elseif ($line -match '^- DOD：(.*)$') { $cur.DOD = $Matches[1].Trim() }
      elseif ($line -match '^- DOR：(.*)$') { $cur.DOR = $Matches[1].Trim() }
      elseif ($line -match '^- 狀態：(.*)$') { $cur.Status = $Matches[1].Trim() }
      elseif ($line -match '^- 開始時間：(.*)$') { $cur.Started = $Matches[1].Trim() }
    }
  }
  if ($cur) { $items += $cur }
  return $items
}
function Get-TicketHash($t) {
  $keep = @($t.Id, $t.Title, ($t.Upstream -join ',')) + @($t.Body | Where-Object { $_ -notmatch '^- (狀態|開始時間|結束時間|嘗試)：' -and $_.Trim() })
  $sha = [System.Security.Cryptography.SHA256]::Create()
  ([BitConverter]::ToString($sha.ComputeHash($script:Utf8.GetBytes(($keep -join "`n")))) -replace '-', '').Substring(0, 16).ToLower()
}
$script:Mutex = New-Object System.Threading.Mutex($false, 'Local\CARES-dispatch-tickets')
function Set-TicketField([string]$id, [string]$status, [string]$started, [string]$ended, [string]$attempt) {
  [void]$script:Mutex.WaitOne()
  try {
    $text = [System.IO.File]::ReadAllText($TicketsFile, $script:Utf8)
    if ([string]::IsNullOrWhiteSpace($text)) { throw "tickets.md 讀到空內容，拒絕寫入（避免把空檔寫回去）" }
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.AddRange([string[]]($text -split "`n"))
    $before = ([regex]::Matches($text, '(?m)^###\s')).Count
    $i = 0; $found = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
      if ($lines[$i] -match ('^###\s+(?:\([^)]*\)\s+)?' + [regex]::Escape($id) + '\s')) { $found = $true; break }
    }
    if (-not $found) { throw "ticket $id not found" }
    $end = $lines.Count
    for ($j = $i + 1; $j -lt $lines.Count; $j++) { if ($lines[$j] -match '^##') { $end = $j; break } }
    $eol = ''; if ($lines[$i].EndsWith("`r")) { $eol = "`r" }
    function Upsert([string]$label, [string]$value, [ref]$endRef, [string]$after) {
      $idx = -1
      for ($k = $i + 1; $k -lt $endRef.Value; $k++) { if ($lines[$k] -match ('^- ' + $label + '：')) { $idx = $k; break } }
      if ($idx -ge 0) { $lines[$idx] = '- ' + $label + '：' + $value + $eol; return }
      $pos = -1
      for ($k = $i + 1; $k -lt $endRef.Value; $k++) { if ($lines[$k] -match ('^- ' + $after + '：')) { $pos = $k } }
      if ($pos -lt 0) { $pos = $i }
      $lines.Insert($pos + 1, '- ' + $label + '：' + $value + $eol); $endRef.Value = $endRef.Value + 1
    }
    Upsert '狀態' $status ([ref]$end) '狀態'
    if ($started) { Upsert '開始時間' $started ([ref]$end) '狀態' }
    if ($ended) { Upsert '結束時間' $ended ([ref]$end) '開始時間' }
    if ($attempt) { Upsert '嘗試' $attempt ([ref]$end) '狀態' }
    $bak = Join-Path (Join-Path $stateDir 'backup') 'tickets.md.bak'
    if (Test-Path -LiteralPath (Split-Path -Parent $bak)) { Copy-Item -LiteralPath $TicketsFile -Destination $bak -Force }
    Write-AtomicText $TicketsFile ($lines -join "`n")
    # 寫後驗證：票數沒變、該票狀態確實是新值；否則還原備份（防半寫、防誤刪）
    $new = [System.IO.File]::ReadAllText($TicketsFile, $script:Utf8)
    $after = ([regex]::Matches($new, '(?m)^###\s')).Count
    $okStatus = $false; $nl = $new -split "`n"
    for ($x = 0; $x -lt $nl.Count; $x++) {
      if ($nl[$x] -match ('^###\s+(?:\([^)]*\)\s+)?' + [regex]::Escape($id) + '\s')) {
        for ($y = $x + 1; $y -lt $nl.Count -and $nl[$y] -notmatch '^##'; $y++) { if ($nl[$y].TrimEnd("`r") -eq ('- 狀態：' + $status)) { $okStatus = $true; break } }
        break
      }
    }
    if ($after -ne $before -or -not $okStatus) {
      if (Test-Path -LiteralPath $bak) { Copy-Item -LiteralPath $bak -Destination $TicketsFile -Force }
      throw "寫入 tickets.md 後驗證失敗（票數 $before→$after／狀態 $okStatus），已用備份還原"
    }
  } finally { $script:Mutex.ReleaseMutex() }
}

# ---------------- meta（範本 F 欄位）與驗證 ----------------
$script:MetaCache = $null
$script:MetaSchema = 'F-0.5'
function Read-Meta {
  if (-not (Test-Path -LiteralPath $MetaFile -PathType Leaf)) {
    $script:MetaSchema = 'F-0.5'
    return [ordered]@{ schema = 'F-0.5'; tickets = [ordered]@{} }
  }
  $fi = Get-Item -LiteralPath $MetaFile; $key = [string]$fi.LastWriteTimeUtc.Ticks + '/' + [string]$fi.Length
  if ($script:MetaCache -and $script:MetaCache.key -eq $key) { return $script:MetaCache.meta }
  try {
    $m = Read-Json $MetaFile
    if ($m -isnot [System.Collections.IDictionary]) { throw '最上層必須是 JSON 物件' }
    if (-not $m.Contains('tickets') -or $m.tickets -isnot [System.Collections.IDictionary]) { throw '缺少 tickets 物件' }
  } catch {
    if ($script:MetaCache) { Write-Log "WARN W14 ticket_meta.json 暫時讀不到或損毀（$($_.Exception.Message)），沿用上一份有效內容"; return $script:MetaCache.meta }
    Stop-Fatal 'E03' "ticket_meta.json 損毀或格式不對：$MetaFile（$($_.Exception.Message)）。不派工、不覆寫它；請修好或從備份還原。"
  }
  $script:MetaSchema = [string]$m.schema
  $script:MetaCache = @{ key = $key; meta = $m }
  return $m
}
function Get-Meta($meta, [string]$id) {
  if ($meta.tickets.Contains($id)) { return $meta.tickets[$id] }
  return $null
}
function Get-MetaList($m, [string]$key) {
  if ($null -eq $m -or -not $m.Contains($key) -or $null -eq $m[$key]) { return @() }
  $v = $m[$key]
  if ($v -is [string]) { return @($v) }
  return @($v)
}
function Get-AllowedPaths($m) {
  if ($m.Contains('allowed_paths')) { return @(Get-MetaList $m 'allowed_paths') }
  if ($script:MetaSchema -ne 'F-0.5') { return @(Get-MetaList $m 'allowed_scope') }   # 舊 schema F-0.4：allowed_scope 本身就是路徑
  return @()
}
function Invoke-Convert($tickets) {
  $meta = Read-Meta; $added = 0
  if (Test-Path -LiteralPath $MetaFile) { Copy-Item -LiteralPath $MetaFile -Destination ($MetaFile + '.bak') -Force }
  foreach ($t in $tickets) {
    if ($meta.tickets.Contains($t.Id)) { continue }
    $up = [ordered]@{}; foreach ($u in $t.Upstream) { $up[$u] = [ordered]@{ artifact = ''; artifact_path = ''; evidence = '' } }
    $meta.tickets[$t.Id] = [ordered]@{
      version = '1'; parent_task = $t.Parent; owner = ''; features = @($t.Title)
      allowed_scope = @(); excluded_scope = @(); allowed_paths = @(); dor_conditions = @(); upstream = $up }
    $added++
  }
  Write-Json $MetaFile $meta
  Write-Log "CONVERT wrote $MetaFile (+$added skeletons; owner/allowed_scope/excluded_scope/dor_conditions/上游產物與證據 必須由人或模型填，未填的票驗證會拒絕派工)"
}
function Get-Area([string]$path) {
  foreach ($r in @(Get-LintVal 'area_patterns' @())) { if ($path -match $r.pattern) { return $r.area } }
  return 'other'
}
function Test-ScopeOverlap([string]$a, [string]$b) {
  $x = ($a -replace '\\', '/').TrimEnd('/').ToLower(); $y = ($b -replace '\\', '/').TrimEnd('/').ToLower()
  return ($x -eq $y -or $x.StartsWith($y + '/') -or $y.StartsWith($x + '/'))
}
function Test-BadPath([string]$p) {
  return ([string]::IsNullOrWhiteSpace($p) -or [System.IO.Path]::IsPathRooted($p) -or $p -match '(^|[\\/])\.\.([\\/]|$)' -or $p -match '^[A-Za-z]:')
}
$script:KnownMetaKeys = @('version', 'parent_task', 'owner', 'features', 'allowed_scope', 'excluded_scope', 'allowed_paths', 'excluded_paths', 'dor_conditions', 'upstream', 'hold', 'split_from', 'single_feature_confirmed', 'notes')
function Invoke-TicketLint($t, $m) {
  $err = New-Object System.Collections.ArrayList; $warn = New-Object System.Collections.ArrayList; $hold = New-Object System.Collections.ArrayList
  foreach ($p in @($t.Problems)) { if ($p -notmatch '^G') { [void]$err.Add($p) } }
  if (@('未開始', '執行中', '已交付', '錯誤') -notcontains $t.Status) { [void]$err.Add("L10 狀態值不合法：「$($t.Status)」（只能是 未開始／執行中／已交付／錯誤）") }
  if (-not $t.SRS) { [void]$err.Add('L01 缺 SRS 來源') }
  if (-not $t.AC) { [void]$err.Add('L01 缺 AC') }
  if (-not $t.DOD) { [void]$err.Add('L01 缺 DoD') }
  if (-not $t.DOR) { [void]$err.Add('L01 缺 DoR') }
  if ($null -eq $m) { [void]$err.Add('L01 meta 無此票（版本/父 Task/Owner/範圍）'); return [pscustomobject]@{ Id = $t.Id; Errors = @($err); Warns = @($warn); Holds = @($hold) } }
  if ($m -isnot [System.Collections.IDictionary]) { [void]$err.Add('L08 meta 這張票的內容必須是物件'); return [pscustomobject]@{ Id = $t.Id; Errors = @($err); Warns = @($warn); Holds = @($hold) } }
  $f05 = ($script:MetaSchema -eq 'F-0.5')
  $placeholder = '^\s*(TBD|TODO|N/?A|待定|待補|\?+|－|-)\s*$'
  foreach ($k in @($m.Keys)) { if ($script:KnownMetaKeys -notcontains $k -and $k -notlike '_*') { [void]$warn.Add("W08 meta 有未知欄位「$k」（拼錯？）") } }
  # 純量欄位
  foreach ($k in @('version', 'parent_task', 'owner')) {
    if ($m.Contains($k) -and $null -ne $m[$k] -and ($m[$k] -is [System.Collections.IEnumerable]) -and $m[$k] -isnot [string]) {
      if ($k -eq 'version') { [void]$err.Add('L08 version 必須是單一值') } else { [void]$err.Add("L06 $k 必須是單一值，不可多個（單一 Task／單一 Owner）") }
    }
  }
  if (-not $m.Contains('version') -or [string]::IsNullOrWhiteSpace([string]$m.version)) { [void]$err.Add('L01 缺 version') }
  # 單一父 Task
  $pt = ''; if ($m.Contains('parent_task') -and $m.parent_task -is [string]) { $pt = $m.parent_task.Trim() }
  if (-not $m.Contains('parent_task') -or ($m.parent_task -is [string] -and -not $pt)) { [void]$err.Add('L01 缺單一父 Task') }
  elseif ($m.parent_task -is [string]) {
    if ($pt -match '[,;；、/\s]') { [void]$err.Add("L06 父 Task 有多個：「$pt」") }
    elseif ($pt -cnotmatch [string](Get-LintVal 'parent_task_pattern' '^K\d+(\.\d+)+$')) { [void]$err.Add("L06 父 Task 格式不合法：「$pt」") }
    elseif ($t.Parent -and $t.Parent -ne $pt) { [void]$err.Add("L06 meta 父 Task $pt 與 tickets.md 區段 $($t.Parent) 不同") }
  }
  # 單一 Owner
  $ow = ''; if ($m.Contains('owner') -and $m.owner -is [string]) { $ow = $m.owner.Trim() }
  if (-not $m.Contains('owner') -or ($m.owner -is [string] -and -not $ow)) { [void]$err.Add('L01 缺單一 Owner') }
  elseif ($m.owner -is [string] -and $ow -match '[,;；、/＆&]') { [void]$err.Add("L06 Owner 有多個：「$ow」") }
  # 清單欄位（允許/排除範圍必須非空、非占位）
  foreach ($k in @('allowed_scope', 'excluded_scope', 'features', 'allowed_paths', 'excluded_paths')) {
    if ($m.Contains($k) -and $null -ne $m[$k]) {
      if ($m[$k] -is [string]) { [void]$warn.Add("W07 $k 應為陣列，已視為單一元素") }
      elseif ($m[$k] -isnot [System.Collections.IEnumerable]) { [void]$err.Add("L08 $k 必須是陣列") }
      else { foreach ($e in @($m[$k])) { if ($e -isnot [string]) { [void]$err.Add("L08 $k 的元素必須是字串"); break } } }
    }
  }
  $allowed = @(Get-MetaList $m 'allowed_scope' | Where-Object { $_ -is [string] })
  if ($allowed.Count -lt 1 -or @($allowed | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }).Count -lt 1) { [void]$err.Add('L01 缺允許範圍（allowed_scope 不可空）') }
  foreach ($s in $allowed) { if ($s -match $placeholder) { [void]$err.Add("L01 允許範圍是占位值「$s」") } elseif ($s -match '^\s*上游未定義\s*$') { [void]$err.Add('L01 允許範圍寫「上游未定義」＝範圍沒定下來，不可派工') } }
  $excluded = @(Get-MetaList $m 'excluded_scope' | Where-Object { $_ -is [string] })
  if ($excluded.Count -lt 1 -or @($excluded | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }).Count -lt 1) { [void]$err.Add('L01 缺排除範圍（excluded_scope 不可空；沒有可寫的就明寫「上游未定義」）') }
  foreach ($s in $excluded) { if ($s -match $placeholder) { [void]$err.Add("L01 排除範圍是占位值「$s」") } elseif ($s -match '^\s*上游未定義\s*$') { [void]$warn.Add('W05 排除範圍只有「上游未定義」（占位，尚無具體排除項）') } }
  # 單一功能：由 meta.features 決定（不再用標題連接詞猜）
  $feat = @(Get-MetaList $m 'features' | Where-Object { $_ -is [string] -and -not [string]::IsNullOrWhiteSpace($_) })
  if ($feat.Count -lt 1) { [void]$err.Add('L04 meta 未宣告 features（單一功能由 meta.features 決定，必須恰好 1 個）') }
  elseif ($feat.Count -gt 1) { [void]$err.Add("L04 單一功能：meta 宣告 $($feat.Count) 個功能（" + ($feat -join '／') + '），應拆票') }
  # 路徑（互斥用）
  $paths = @(Get-AllowedPaths $m | Where-Object { $_ -is [string] })
  if ($paths.Count -eq 0) { [void]$warn.Add('W04 沒有 allowed_paths，並行時無法檢查檔案範圍互斥') }
  foreach ($p in $paths) { if (Test-BadPath $p) { [void]$err.Add("L03 路徑不合法: $p") } }
  foreach ($p in @(Get-MetaList $m 'excluded_paths' | Where-Object { $_ -is [string] })) { if (Test-BadPath $p) { [void]$err.Add("L03 排除路徑不合法: $p") } }
  foreach ($a in $paths) { foreach ($b in @(Get-MetaList $m 'excluded_paths' | Where-Object { $_ -is [string] })) { if (Test-ScopeOverlap $a $b) { [void]$err.Add("L12 允許路徑 $a 與排除路徑 $b 重疊") } } }
  $areas = @($paths | ForEach-Object { Get-Area $_ } | Select-Object -Unique)
  if ($areas.Count -gt 1) { [void]$warn.Add('W03 允許路徑跨 ' + $areas.Count + ' 個領域 (' + ($areas -join '/') + ')，請確認是否真的單一功能') }
  # 上游（01.05.01：指向可觀察產物 + 驗證來源）
  $mu = $null; if ($m.Contains('upstream')) { $mu = $m.upstream }
  if ($null -ne $mu -and $mu -isnot [System.Collections.IDictionary]) { [void]$err.Add('L08 upstream 必須是物件（票號 → {artifact, evidence}）'); $mu = $null }
  foreach ($u in $t.Upstream) {
    $e = $null; if ($null -ne $mu -and $mu.Contains($u)) { $e = $mu[$u] }
    if ($null -eq $e -or $e -isnot [System.Collections.IDictionary] -or [string]::IsNullOrWhiteSpace([string]$e.artifact) -or [string]::IsNullOrWhiteSpace([string]$e.evidence)) { [void]$err.Add("L02 上游 $u 缺產物或證據來源") }
    elseif (-not $e.Contains('artifact_path') -or [string]::IsNullOrWhiteSpace([string]$e.artifact_path)) { [void]$warn.Add("W12 上游 $u 沒有 artifact_path，程式無法驗證產物存在") }
    elseif (Test-BadPath ([string]$e.artifact_path)) { [void]$err.Add("L03 上游 $u 的 artifact_path 不合法: $($e.artifact_path)") }
  }
  if ($null -ne $mu) { foreach ($k in @($mu.Keys)) { if (@($t.Upstream) -notcontains $k) { [void]$err.Add("L11 meta 上游 $k 不在 tickets.md 的前置括號裡") } } }
  # DoR 逐條（可觀察）
  if ($m.Contains('dor_conditions') -and $null -ne $m.dor_conditions) {
    if ($m.dor_conditions -isnot [System.Collections.IEnumerable] -or $m.dor_conditions -is [string]) { [void]$err.Add('L08 dor_conditions 必須是陣列') }
    else {
      foreach ($c in @($m.dor_conditions)) {
        if ($c -isnot [System.Collections.IDictionary] -or [string]::IsNullOrWhiteSpace([string]$c.text) -or @('ticket', 'file', 'observation', 'knowledge') -notcontains [string]$c.kind -or $c.observable -isnot [bool]) {
          [void]$err.Add('L09 dor_conditions 每條需要 text、kind(ticket|file|observation|knowledge)、observable(true|false)'); continue }
        if ($c.observable -eq $true -and $c.kind -eq 'knowledge') { [void]$err.Add("L09 知識型條件不可標可觀察：$($c.text)"); continue }
        if ($c.observable -eq $true) {
          if ([string]::IsNullOrWhiteSpace([string]$c.ref) -or [string]::IsNullOrWhiteSpace([string]$c.verify)) { [void]$err.Add("L09 可觀察條件必須有 ref（產物／事件）與 verify（驗證來源）：$($c.text)") }
          elseif ($c.kind -eq 'ticket' -and @($t.Upstream) -notcontains [string]$c.ref) { [void]$err.Add("L09 條件指向票 $($c.ref)，但它不在 tickets.md 的前置裡") }
          elseif ($c.kind -eq 'file' -and (Test-BadPath ([string]$c.ref))) { [void]$err.Add("L03 條件檔案路徑不合法：$($c.ref)") }
        } else { [void]$hold.Add("H02 前置條件非可觀察：$($c.text)") }
      }
    }
  } elseif ($f05) { [void]$err.Add('L13 缺 dor_conditions（F-0.5 要求 DoR 逐條標示可觀察與驗證來源）') }
  else { [void]$warn.Add('W09 舊 schema，沒有 dor_conditions，未檢查前置條件是否可觀察') }
  # 待討論：這是人（睿思）尚未決定的票，程式不決定也不派
  if ($m.Contains('hold') -and $null -ne $m.hold) {
    $h = $m.hold
    if ($h -isnot [System.Collections.IDictionary] -or [string]::IsNullOrWhiteSpace([string]$h.code) -or [string]::IsNullOrWhiteSpace([string]$h.question)) { [void]$err.Add('L01 hold 需要 code 與 question（待討論要寫明具體問題）') }
    else { [void]$hold.Add("H01 待討論（$($h.code)）：$($h.question)") }
  }
  # 啟發式（預設關閉；開了也只給警告，不擋票）
  if ((Get-LintVal 'heuristic_enabled' $false) -eq $true) {
    $clauses = @(($t.AC -split '[。；;]') | Where-Object { $_.Trim() }).Count
    $conn = ([regex]::Matches($t.Title, '[與及和／、]')).Count
    $score = [Math]::Max(0, $clauses - 1) + $conn
    if ($score -ge 1) { [void]$warn.Add("W10 啟發式提示 $score（AC 子句 $clauses、標題連接詞 $conn）；僅供參考，功能數以 meta.features 為準") }
  }
  return [pscustomobject]@{ Id = $t.Id; Errors = @($err); Warns = @($warn); Holds = @($hold) }
}
# 圖檢查：G01 前置不存在、G02 循環、G03 自我依賴、G04 票號重複、G05/G06 解析期問題。回傳 票號 → 問題陣列
function Get-GraphProblems($tickets) {
  $problems = @{}
  function Add-Problem([string]$id, [string]$msg) { if (-not $problems.ContainsKey($id)) { $problems[$id] = @() }; if ($problems[$id] -notcontains $msg) { $problems[$id] += $msg } }
  $byId = @{}; $count = @{}
  foreach ($t in $tickets) { $byId[$t.Id] = $t; if (-not $count.ContainsKey($t.Id)) { $count[$t.Id] = 0 }; $count[$t.Id]++ }
  foreach ($k in @($count.Keys)) { if ($count[$k] -gt 1) { Add-Problem $k "G04 票號重複 $($count[$k]) 次：$k" } }
  foreach ($t in $tickets) {
    foreach ($p in @($t.Problems)) { if ($p -match '^G') { Add-Problem $t.Id $p } }
    foreach ($u in $t.Upstream) {
      if ($u -eq $t.Id) { Add-Problem $t.Id "G03 自我依賴 $u"; continue }
      if (-not $byId.ContainsKey($u)) { Add-Problem $t.Id "G01 前置票 $u 不存在於 tickets.md" }
    }
  }
  $color = @{}
  $stack = New-Object System.Collections.ArrayList
  function Visit($id) {
    $color[$id] = 1; [void]$stack.Add($id)
    foreach ($u in $byId[$id].Upstream) {
      if ($u -eq $id -or -not $byId.ContainsKey($u)) { continue }
      if (-not $color.ContainsKey($u)) { Visit $u }
      elseif ($color[$u] -eq 1) {
        $from = $stack.IndexOf($u); $cyc = @($stack[$from..($stack.Count - 1)]) + $u
        foreach ($c in $cyc) { Add-Problem $c ('G02 循環依賴 ' + ($cyc -join '->')) }
      }
    }
    $color[$id] = 2; $stack.RemoveAt($stack.Count - 1)
  }
  foreach ($t in $tickets) { if (-not $color.ContainsKey($t.Id)) { Visit $t.Id } }
  foreach ($pp in $script:ParseProblems) { Add-Problem '(tickets.md)' $pp }
  return $problems
}
# 逐票判定：READY／HELD（待討論、前置非可觀察）／REFUSED（違反規則），並帶原因碼；另算「前置被擋」的下游
function Get-Verdicts($tickets, $meta) {
  $graph = Get-GraphProblems $tickets
  $byId = @{}; $list = @()
  foreach ($t in $tickets) {
    $l = Invoke-TicketLint $t (Get-Meta $meta $t.Id)
    $errs = @($l.Errors); if ($graph.ContainsKey($t.Id)) { $errs += @($graph[$t.Id]) }
    $holds = @($l.Holds)
    $verdict = 'READY'; if ($errs.Count -gt 0) { $verdict = 'REFUSED' } elseif ($holds.Count -gt 0) { $verdict = 'HELD' }
    $codes = @(($errs + $holds) | ForEach-Object { if ($_ -match '^([A-Z]\d{2})') { $Matches[1] } } | Select-Object -Unique)
    $v = [pscustomobject]@{ Id = $t.Id; Verdict = $verdict; Codes = $codes; Reasons = @($errs + $holds); Warns = @($l.Warns); Status = $t.Status; Upstream = @($t.Upstream); BlockedBy = @() }
    $byId[$t.Id] = $v; $list += $v
  }
  foreach ($v in $list) {
    $seen = @{}; $blk = @(); $queue = New-Object System.Collections.ArrayList; foreach ($u in $v.Upstream) { [void]$queue.Add($u) }
    while ($queue.Count -gt 0) {
      $u = [string]$queue[0]; $queue.RemoveAt(0)
      if ($seen.ContainsKey($u)) { continue }; $seen[$u] = 1
      if (-not $byId.ContainsKey($u)) { $blk += "$u[G01]"; continue }
      if ($byId[$u].Verdict -ne 'READY') { $blk += ($u + '[' + ($byId[$u].Codes -join ',') + ']') }
      foreach ($w in $byId[$u].Upstream) { [void]$queue.Add($w) }
    }
    $v.BlockedBy = @($blk)
  }
  $orphan = @(); foreach ($k in @($meta.tickets.Keys)) { if (-not $byId.ContainsKey($k)) { $orphan += $k } }
  return [pscustomobject]@{ Items = $list; ById = $byId; Graph = $graph; OrphanMeta = $orphan }
}
function Write-VerdictReport($VR) {
  if (-not $Report) { return }
  $n = @{ READY = 0; HELD = 0; REFUSED = 0 }; $codes = @{}; $waiting = 0
  foreach ($v in $VR.Items) { $n[$v.Verdict]++; foreach ($c in $v.Codes) { if (-not $codes.ContainsKey($c)) { $codes[$c] = 0 }; $codes[$c]++ }; if ($v.Verdict -eq 'READY' -and $v.BlockedBy.Count -gt 0) { $waiting++ } }
  $obj = [ordered]@{ generated = (Get-Date).ToString('o'); script = 'dispatch_v2'; metaSchema = $script:MetaSchema; capacity = (Get-Capacity)
    summary = [ordered]@{ total = @($VR.Items).Count; ready = $n.READY; held = $n.HELD; refused = $n.REFUSED; ready_but_blocked_by_upstream = $waiting; codes = $codes; orphan_meta = @($VR.OrphanMeta); parse_problems = @($VR.Graph['(tickets.md)'] | Where-Object { $_ }) }
    tickets = @($VR.Items | ForEach-Object { [ordered]@{ id = $_.Id; verdict = $_.Verdict; codes = @($_.Codes); reasons = @($_.Reasons); warns = @($_.Warns); status = $_.Status; upstream = @($_.Upstream); blocked_by = @($_.BlockedBy) } }) }
  $dir = Split-Path -Parent $Report; if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  Write-Json $Report $obj
}

# ---------------- 嘗試紀錄、租約 ----------------
function Get-Attempts {
  $list = @()
  $dir = Join-Path $stateDir 'attempts'
  if (Test-Path -LiteralPath $dir) {
    foreach ($f in Get-ChildItem -LiteralPath $dir -Filter '*.json') {
      try { $list += , (Read-Json $f.FullName) }
      catch {
        # 半寫或損毀的嘗試紀錄：不讓整個 tick 當掉；改名隔離並警告（租約檔仍會限制容量）
        Write-Log "WARN W15 嘗試紀錄損毀已隔離：$($f.Name)（$($_.Exception.Message)）"
        if ($script:Mutating) { Move-Item -LiteralPath $f.FullName -Destination ($f.FullName + '.corrupt') -Force -ErrorAction SilentlyContinue }
      }
    }
  }
  return $list
}
function Get-LeaseCount {
  $d = Join-Path $stateDir 'leases'
  if (-not (Test-Path -LiteralPath $d)) { return 0 }
  return @(Get-ChildItem -LiteralPath $d -Filter '*.lease' -ErrorAction SilentlyContinue).Count
}
function Save-Attempt($a) { Write-Json (Join-Path (Join-Path $stateDir 'attempts') ($a.attempt_id + '.json')) $a }
function Get-LiveAttempts { @(Get-Attempts | Where-Object { @('DISPATCHING', 'RUNNING', 'ACCEPT_UNKNOWN') -contains $_.status }) }
function Reserve-Slot([string]$attemptId) {
  foreach ($w in @($cfg.workers)) {
    $p = Join-Path (Join-Path $stateDir 'leases') ($w.id + '.lease')
    try {
      $fs = [System.IO.File]::Open($p, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
      $b = $script:Utf8.GetBytes($attemptId); $fs.Write($b, 0, $b.Length); $fs.Close()
      return $w
    } catch [System.IO.IOException] { continue }
  }
  return $null
}
function Release-Slot([string]$slotId) {
  $p = Join-Path (Join-Path $stateDir 'leases') ($slotId + '.lease')
  if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }
}
function Test-PidAlive($procId) {
  if (-not $procId) { return $false }
  $p = Get-Process -Id ([int]$procId) -ErrorAction SilentlyContinue
  return ($null -ne $p -and -not $p.HasExited)
}
function Resolve-Command {
  $c = $cfg.worker.command -replace '\{host\}', $hostExe
  if (Test-Path -LiteralPath $c) { return $c }
  $g = Get-Command $c -ErrorAction SilentlyContinue
  if ($g) { return $g.Source }
  return $null
}

# ---------------- 01.06 開工前重查：6 個條件（+ P7 DoR 檔案條件）----------------
function Test-Predicates($t, $m, $tickets, [string]$planHash) {
  $fail = @()
  $byId = @{}; foreach ($x in $tickets) { $byId[$x.Id] = $x }
  $now = $byId[$t.Id]
  $meta = Read-Meta
  # 1 ticket_version_current
  if ($null -eq $now -or (Get-TicketHash $now) -ne $planHash) { $fail += 'P1 票據版本已變動（內容雜湊與排程時不同）' }
  if ($now -and $now.Status -ne '未開始') { $fail += "P1 票據狀態已是 $($now.Status)" }
  # 2 predecessor_artifact_released
  foreach ($u in $t.Upstream) {
    $up = $byId[$u]
    if ($null -eq $up -or $up.Status -ne '已交付') { $fail += "P2 上游 $u 尚未已交付"; continue }
    $ev = Join-Path (Join-Path $stateDir 'evidence') ($u + '.json')
    $um = Get-Meta $meta $u
    if ($null -eq $um) { $fail += "P2 上游 $u 無 meta 版本"; continue }
    if (-not (Test-Path -LiteralPath $ev)) { $fail += "P2 上游 $u 缺證據檔 evidence/$u.json"; continue }
    try { $e = Read-Json $ev } catch { $fail += "P2 上游 $u 證據檔不是合法 JSON"; continue }
    if ($e.ticket_version -ne $um.version) { $fail += "P2 上游 $u 證據版本 $($e.ticket_version) ≠ 票據版本 $($um.version)" }
    $ap = $null; if ($m.upstream[$u].Contains('artifact_path')) { $ap = $m.upstream[$u].artifact_path }
    if ($ap -and -not (Test-Path -LiteralPath (Join-Path $cfg.workspace $ap))) { $fail += "P2 上游產物不存在 $ap" }
  }
  # 3 owner_and_worker_eligible
  if (@($cfg.allowed_owners) -notcontains $m.owner) { $fail += "P3 Owner「$($m.owner)」不在 allowed_owners" }
  # 4 model_and_environment_compatible
  if (-not (Resolve-Command)) { $fail += "P4 找不到 worker 指令 $($cfg.worker.command)" }
  if ($cfg.worker.require_api_key -and -not $env:CURSOR_API_KEY) { $fail += 'P4 未設 CURSOR_API_KEY（或先 cursor-agent login 並把 require_api_key 設 false）' }
  # 5 workspace_and_permission_valid（含範圍互斥）
  if (-not (Test-Path -LiteralPath $cfg.workspace)) { $fail += "P5 工作區不存在 $($cfg.workspace)" }
  $myPaths = @(Get-AllowedPaths $m)
  foreach ($a in Get-LiveAttempts) {
    $om = Get-Meta $meta $a.ticket_id
    if ($null -eq $om) { continue }
    foreach ($p1 in $myPaths) { foreach ($p2 in @(Get-AllowedPaths $om)) {
      if (Test-ScopeOverlap ([string]$p1) ([string]$p2)) { $fail += "P5 範圍 $p1 與執行中的 $($a.ticket_id)($p2) 互斥" } } }
  }
  # 6 resources_currently_available（以嘗試紀錄與租約檔兩者較大者為準）
  $used = [Math]::Max(@(Get-LiveAttempts).Count, (Get-LeaseCount))
  if ($used -ge (Get-Capacity)) { $fail += "P6 容量已滿 ($(Get-Capacity))" }
  # 7 DoR 的檔案型條件（kind=file）實際存在
  foreach ($c in @(Get-MetaList $m 'dor_conditions')) {
    if ($c -is [System.Collections.IDictionary] -and $c.kind -eq 'file' -and $c.observable -eq $true -and -not (Test-Path -LiteralPath (Join-Path $cfg.workspace ([string]$c.ref)))) { $fail += "P7 DoR 檔案條件未滿足：$($c.ref)" }
  }
  return $fail
}

function New-Prompt($t, $m, $attemptId, [string]$evidencePath) {
  $up = @(); foreach ($u in $t.Upstream) { $up += ('- ' + $u + '：產物 ' + $m.upstream[$u].artifact + '；證據 ' + $m.upstream[$u].evidence) }
  if ($up.Count -eq 0) { $up = @('- 無') }
  $lines = @(
    "# CARES 派工票 $($t.Id)｜$($t.Title)",
    "TICKET_ID: $($t.Id)", "ATTEMPT_ID: $attemptId", "EVIDENCE_FILE: $evidencePath",
    "票據版本：$($m.version)　父 Task：$($m.parent_task)　Owner：$($m.owner)　SRS：$($t.SRS)",
    "允許範圍：$(@($m.allowed_scope) -join '；')", "允許路徑：$(@(Get-AllowedPaths $m) -join '、')", "排除範圍：$(@($m.excluded_scope) -join '；')",
    '上游依賴：') + $up + @(
    "AC：$($t.AC)", "DoD：$($t.DOD)", "DoR：$($t.DOR)", '',
    '規則：只可修改「允許範圍／允許路徑」內的內容；不得動排除範圍；不得 commit、push 或改動其他票。只做這一個功能。',
    "完成後把證據寫成 JSON 到 EVIDENCE_FILE，格式：{`"ticket_id`":`"$($t.Id)`",`"ticket_version`":`"$($m.version)`",`"attempt_id`":`"$attemptId`",`"ac_results`":[{`"id`":`"AC-1`",`"pass`":true,`"evidence`":`"...`"}],`"changed_files`":[`"...`"],`"summary`":`"...`"}。AC 未全數通過時 pass 填 false。")
  return ($lines -join "`n")
}

function Build-WorkerArgs {
  $a = @()
  foreach ($x in @($cfg.worker.args)) { $a += (([string]$x) -replace '\{cwd\}', $cfg.workspace -replace '\{root\}', $Root -replace '\{host\}', $hostExe) }
  if ($cfg.worker.model) { $a += @('--model', [string]$cfg.worker.model) }
  return $a
}

function Invoke-Dispatch($t, $m, $tickets, [string]$planHash) {
  $fail = @(Test-Predicates $t $m $tickets $planHash)
  if ($fail.Count -gt 0) { Write-Log ("BLOCKED $($t.Id): " + ($fail -join ' | ')); return $false }
  $n = 1 + @(Get-Attempts | Where-Object { $_.ticket_id -eq $t.Id }).Count
  $attemptId = 'ATT-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + $t.Id + '-' + $n
  $evPath = Join-Path (Join-Path $stateDir 'evidence') ($t.Id + '.json')
  $cmd = Resolve-Command; $wargs = Build-WorkerArgs
  if ($DryRun) {
    Write-Log ("DRYRUN would dispatch $($t.Id) as $attemptId : $cmd " + ($wargs -join ' ') + ' "<prompt ' + (New-Prompt $t $m $attemptId $evPath).Length + ' chars>"')
    return $true
  }
  $slot = Reserve-Slot $attemptId
  if ($null -eq $slot) { Write-Log "BLOCKED $($t.Id): P6 沒有可保留的槽位"; return $false }
  $dir = Join-Path $stateDir 'logs'
  $a = [ordered]@{ attempt_id = $attemptId; ticket_id = $t.Id; ticket_version = $m.version; ticket_hash = $planHash
    slot = $slot.id; slot_name = $slot.name; status = 'DISPATCHING'; created = (Get-Date).ToString('o'); started = ''; finished = ''
    pid = 0; exit_code = $null; log = (Join-Path $dir ($attemptId + '.log')); evidence = $evPath; reason = '' }
  Save-Attempt $a
  Write-Log "RESERVE $($t.Id) slot $($slot.id)($($slot.name)) $attemptId"
  $promptFile = Join-Path $dir ($attemptId + '.prompt.txt'); $argsFile = Join-Path $dir ($attemptId + '.args.json')
  $startedFile = Join-Path $dir ($attemptId + '.started.json'); $exitFile = Join-Path $dir ($attemptId + '.exit.json')
  [System.IO.File]::WriteAllText($promptFile, (New-Prompt $t $m $attemptId $evPath), $script:Utf8)
  [System.IO.File]::WriteAllText($argsFile, (ConvertTo-Json -InputObject @($wargs)), $script:Utf8)
  $q = { param($s) '"' + $s + '"' }
  $argStr = ('-NoProfile -ExecutionPolicy Bypass -File ' + (& $q (Join-Path $PSScriptRoot 'worker_launcher.ps1')) +
    ' -Command ' + (& $q $cmd) + ' -ArgsFile ' + (& $q $argsFile) + ' -PromptFile ' + (& $q $promptFile) + ' -Cwd ' + (& $q $cfg.workspace) +
    ' -OutLog ' + (& $q $a.log) + ' -StartedFile ' + (& $q $startedFile) + ' -ExitFile ' + (& $q $exitFile))
  $sp = @{ FilePath = $hostExe; ArgumentList = $argStr; PassThru = $true }
  if ($onWin) { $sp['WindowStyle'] = 'Hidden' }
  $proc = Start-Process @sp
  $a.pid = $proc.Id; Save-Attempt $a
  $deadline = (Get-Date).AddSeconds([int]$cfg.accept_timeout_sec); $accepted = $false
  while ((Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 300
    $ok = (Test-Path -LiteralPath $startedFile)
    if ($ok -and $cfg.accept_mode -eq 'first_output') { $ok = ((Test-Path -LiteralPath $a.log) -and (Get-Item -LiteralPath $a.log).Length -gt 0) }
    if ($ok) { $accepted = $true; break }
    if ($proc.HasExited -and -not (Test-Path -LiteralPath $startedFile)) { break }
  }
  if ($accepted) { Confirm-Started $a $startedFile; return $true }
  Resolve-UnknownAcceptance $a $startedFile
  return $false
}
function Confirm-Started($a, [string]$startedFile) {
  try { $st = Read-Json $startedFile } catch { Start-Sleep -Milliseconds 300; $st = Read-Json $startedFile }
  $when = [datetime]::Parse($st.time)
  $a.status = 'RUNNING'; $a.started = $when.ToString('o'); $a.pid = $st.pid; Save-Attempt $a
  Set-TicketField $a.ticket_id '執行中' $when.ToString('yyyy-MM-dd HH:mm') '' $a.attempt_id
  Write-Log "STATUS $($a.ticket_id) 未開始 -> 執行中 (開始時間 $($when.ToString('yyyy-MM-dd HH:mm:ss')), $($a.attempt_id), slot $($a.slot))"
}
function Resolve-UnknownAcceptance($a, [string]$startedFile) {
  # 01.06-S12/S13：先查原嘗試是否已開始，確認沒開始才釋放；已開始或仍存活就保留租約，不重派
  if (Test-Path -LiteralPath $startedFile) { Confirm-Started $a $startedFile; return }
  if (Test-PidAlive $a.pid) {
    $a.status = 'ACCEPT_UNKNOWN'; $a.reason = 'worker 行程仍存活但尚無輸出，保留租約待對帳'; Save-Attempt $a
    Write-Log "ACCEPT_UNKNOWN $($a.ticket_id) $($a.attempt_id): 行程存活，保留 slot $($a.slot)，不重派"
  } else {
    $a.status = 'REJECTED'; $a.reason = '逾時/拒絕且確認未開工'; $a.finished = (Get-Date).ToString('o'); Save-Attempt $a
    Release-Slot $a.slot
    Write-Log "REJECTED $($a.ticket_id) $($a.attempt_id): 確認未開工，釋放 slot $($a.slot)，票維持未開始"
  }
}
function Test-Evidence($a, $m) {
  if (-not (Test-Path -LiteralPath $a.evidence)) { return '缺證據檔' }
  try { $e = Read-Json $a.evidence } catch { return '證據檔不是合法 JSON' }
  if ($e.ticket_id -ne $a.ticket_id) { return '證據 ticket_id 不符' }
  if ($e.attempt_id -ne $a.attempt_id) { return '證據 attempt_id 不符（不是這次嘗試產生的）' }
  $wantVer = $a.ticket_version; if ($null -ne $m) { $wantVer = $m.version }
  if ($e.ticket_version -ne $wantVer) { return '證據票據版本不符' }
  $r = @($e.ac_results)
  if ($r.Count -lt 1) { return '證據沒有 AC 結果' }
  foreach ($x in $r) { if ($x.pass -ne $true) { return ('AC 未通過: ' + $x.id) } }
  return ''
}
function Invoke-Reconcile {
  $meta = Read-Meta
  foreach ($a in @(Get-Attempts | Where-Object { @('DISPATCHING', 'RUNNING', 'ACCEPT_UNKNOWN') -contains $_.status })) {
    $dir = Join-Path $stateDir 'logs'
    $startedFile = Join-Path $dir ($a.attempt_id + '.started.json'); $exitFile = Join-Path $dir ($a.attempt_id + '.exit.json')
    if ($a.status -ne 'RUNNING') { Resolve-UnknownAcceptance $a $startedFile; if ($a.status -ne 'RUNNING') { continue } }
    $m = Get-Meta $meta $a.ticket_id
    if (Test-Path -LiteralPath $exitFile) {
      try { $ex = Read-Json $exitFile } catch { continue }   # 結束標記可能正在寫，下個 tick 再讀
      $a.exit_code = $ex.code; $a.finished = (Get-Date).ToString('o')
      $why = ''; if ($ex.code -ne 0) { $why = "結束碼 $($ex.code)" } else { $why = Test-Evidence $a $m }
      Release-Slot $a.slot
      if ($why) {
        $a.status = 'FAILED'; $a.reason = $why; Save-Attempt $a
        Set-TicketField $a.ticket_id '錯誤' '' (Get-Date).ToString('yyyy-MM-dd HH:mm') ''
        Write-Log "STATUS $($a.ticket_id) 執行中 -> 錯誤 ($why; $($a.attempt_id))；下游維持阻塞"
      } elseif ($cfg.auto_deliver_on_evidence -eq $true) {
        $a.status = 'DELIVERED'; Save-Attempt $a
        Set-TicketField $a.ticket_id '已交付' '' (Get-Date).ToString('yyyy-MM-dd HH:mm') ''
        Write-Log "STATUS $($a.ticket_id) 執行中 -> 已交付 (結束碼 0 + 證據通過；auto_deliver_on_evidence)"
      } else {
        $a.status = 'RETURNED_PENDING_ACCEPT'; Save-Attempt $a
        Write-Log "RETURNED $($a.ticket_id) $($a.attempt_id): 結束碼 0、證據通過；待獨立審查後執行 -Accept $($a.ticket_id)（ACK 不等於 DONE）"
      }
    } elseif (-not (Test-PidAlive $a.pid)) {
      Release-Slot $a.slot; $a.status = 'FAILED'; $a.reason = 'launcher 行程消失且無結束標記'; $a.finished = (Get-Date).ToString('o'); Save-Attempt $a
      Set-TicketField $a.ticket_id '錯誤' '' (Get-Date).ToString('yyyy-MM-dd HH:mm') ''
      Write-Log "STATUS $($a.ticket_id) 執行中 -> 錯誤 (launcher 消失; $($a.attempt_id))"
    } elseif ($a.started -and ((Get-Date) - [datetime]::Parse($a.started)).TotalMinutes -gt [int]$cfg.worker_timeout_min) {
      Stop-Process -Id ([int]$a.pid) -Force -ErrorAction SilentlyContinue; Release-Slot $a.slot
      $a.status = 'FAILED'; $a.reason = 'worker 逾時'; $a.finished = (Get-Date).ToString('o'); Save-Attempt $a
      Set-TicketField $a.ticket_id '錯誤' '' (Get-Date).ToString('yyyy-MM-dd HH:mm') ''
      Write-Log "STATUS $($a.ticket_id) 執行中 -> 錯誤 (worker 逾時 $($cfg.worker_timeout_min) 分; $($a.attempt_id))"
    }
  }
}

# ---------------- 主流程 ----------------
function Write-Once([string]$key, [string]$msg) { if (-not $script:Reported.ContainsKey($key)) { Write-Log $msg; $script:Reported[$key] = 1 } }
function Invoke-Tick {
  $tickets = @(Read-Tickets); $meta = Read-Meta
  $VR = Get-Verdicts $tickets $meta
  if ($script:Tick -eq 1) { Write-VerdictReport $VR }
  if ($script:Mutating) { Invoke-Reconcile; $tickets = @(Read-Tickets) }
  $byId = @{}; foreach ($t in $tickets) { $byId[$t.Id] = $t }
  $live = @(Get-LiveAttempts)
  $allAtt = @(Get-Attempts | Where-Object { @('DISPATCHING', 'RUNNING', 'ACCEPT_UNKNOWN', 'RETURNED_PENDING_ACCEPT') -contains $_.status })
  $inScope = { param($id) ($Only.Count -eq 0 -or $Only -contains $id) }
  # 非「未開始」但被擋的票（例如待討論又已在執行中、或手寫成執行中）也要說清楚
  foreach ($t in $tickets) {
    if ($t.Status -eq '未開始' -or -not (& $inScope $t.Id)) { continue }
    $v = $VR.ById[$t.Id]
    if ($v.Verdict -ne 'READY') { Write-Once ('v:' + $t.Id) ("$($v.Verdict) $($t.Id) (狀態=$($t.Status)) [" + ($v.Codes -join ',') + ']: ' + ($v.Reasons -join ' | ')) }
    if ($t.Status -eq '執行中' -and @($allAtt | Where-Object { $_.ticket_id -eq $t.Id }).Count -eq 0) { Write-Once ('o:' + $t.Id) "WARN W11 ORPHAN_RUNNING $($t.Id): tickets.md 寫「執行中」但沒有本腳本的嘗試紀錄（非本腳本啟動）；不接管、不重派" }
  }
  $cands = @($tickets | Where-Object { $_.Status -eq '未開始' -and (& $inScope $_.Id) } | Sort-Object Number, Id)
  $dispatched = 0
  foreach ($t in $cands) {
    $v = $VR.ById[$t.Id]
    if ($v.Verdict -ne 'READY') { Write-Once ('v:' + $t.Id) ("$($v.Verdict) $($t.Id) [" + ($v.Codes -join ',') + ']: ' + ($v.Reasons -join ' | ')); continue }
    $unmet = @($t.Upstream | Where-Object { $byId.ContainsKey($_) -and $byId[$_].Status -ne '已交付' })
    if ($unmet.Count -gt 0) {
      $note = ''; if ($v.BlockedBy.Count -gt 0) { $note = '；上游被擋：' + ($v.BlockedBy -join ', ') + '，本票在上游被放行前不會開始' }
      Write-Once ('w:' + $t.Id + ':' + ($unmet -join ',')) "WAIT $($t.Id): 前置未交付 $($unmet -join ',')$note"; continue
    }
    $used = [Math]::Max(@(Get-LiveAttempts).Count, (Get-LeaseCount))
    if ($used -ge (Get-Capacity) -and $script:Mutating) { Write-Once ('cap:' + $t.Id) "WAIT $($t.Id): 容量已滿 ($(Get-Capacity))"; continue }
    if (-not $script:Mutating -and $dispatched -ge (Get-Capacity)) { Write-Log "WAIT $($t.Id): 容量已滿 ($(Get-Capacity)) [dry-run]"; continue }
    if (Invoke-Dispatch $t (Get-Meta $meta $t.Id) $tickets (Get-TicketHash $t)) { $dispatched++ }
  }
  return $dispatched
}
function Write-VerdictTable($VR) {
  foreach ($v in $VR.Items) {
    $w = ''; if ($v.Warns.Count) { $w = ' warn: ' + (($v.Warns | ForEach-Object { if ($_ -match '^([A-Z]\d{2})') { $Matches[1] } }) -join ',') }
    if ($v.Verdict -eq 'READY') {
      $b = ''; if ($v.BlockedBy.Count) { $b = ' (前置被擋: ' + ($v.BlockedBy -join ', ') + ')' }
      Write-Host ("PASS    $($v.Id)$b$w")
    } else { Write-Host ("$($v.Verdict.PadRight(7)) $($v.Id) [" + ($v.Codes -join ',') + ']: ' + ($v.Reasons -join ' | ')) }
  }
  $n = @{ READY = 0; HELD = 0; REFUSED = 0 }; $wait = 0
  foreach ($v in $VR.Items) { $n[$v.Verdict]++; if ($v.Verdict -eq 'READY' -and $v.BlockedBy.Count) { $wait++ } }
  foreach ($o in @($VR.OrphanMeta)) { Write-Host "WARN M01 meta 有 tickets.md 沒有的票：$o" }
  foreach ($pp in @($VR.Graph['(tickets.md)'])) { if ($pp) { Write-Host "REFUSED (tickets.md) [G06]: $pp" } }
  Write-Host "LINT total=$(@($VR.Items).Count) pass=$($n.READY) (其中前置被擋 $wait) held=$($n.HELD) refused=$($n.REFUSED)"
  return ($n.HELD + $n.REFUSED)
}
function Invoke-Main {
  if ($script:Mutating) { Clear-StaleTmp }
  $tickets0 = @(Read-Tickets)
  foreach ($o in $Only) { if (-not (@($tickets0 | ForEach-Object { $_.Id }) -contains $o)) { Write-Host "WARN -Only 指定的票 $o 不在 tickets.md（拼錯？例如 T-010A 要寫完整）" } }
  if ($Convert) { Invoke-Convert $tickets0; return }
  if ($Lint) {
    $VR = Get-Verdicts $tickets0 (Read-Meta); Write-VerdictReport $VR
    $bad = Write-VerdictTable $VR
    if ($Strict -and $bad -gt 0) { exit 1 }
    return
  }
  if ($Accept -or $Reject) {
    $id = $Accept; if ($Reject) { $id = $Reject }
    if (-not (@($tickets0 | ForEach-Object { $_.Id }) -contains $id)) { Stop-Fatal 'E06' "$id 不在 tickets.md" }
    $a = @(Get-Attempts | Where-Object { $_.ticket_id -eq $id -and $_.status -eq 'RETURNED_PENDING_ACCEPT' } | Sort-Object created | Select-Object -Last 1)
    if ($a.Count -eq 0) { Stop-Fatal 'E06' "$id 沒有待驗收的嘗試" }
    $a = $a[0]
    if ($Accept) { $a.status = 'DELIVERED'; Save-Attempt $a; Set-TicketField $id '已交付' '' (Get-Date).ToString('yyyy-MM-dd HH:mm') ''; Write-Log "STATUS $id 執行中 -> 已交付 (人工 -Accept)" }
    else { $a.status = 'FAILED'; $a.reason = '人工 -Reject'; Save-Attempt $a; Set-TicketField $id '錯誤' '' (Get-Date).ToString('yyyy-MM-dd HH:mm') ''; Write-Log "STATUS $id 執行中 -> 錯誤 (人工 -Reject)" }
    return
  }
  $script:Reported = @{}
  $script:Tick = 0
  while ($true) {
    $script:Tick++
    [void](Invoke-Tick)
    if ($DryRun) {
      if ($Strict) { $VR = Get-Verdicts @(Read-Tickets) (Read-Meta); if (@($VR.Items | Where-Object { $_.Verdict -ne 'READY' }).Count -gt 0) { exit 1 } }
      break
    }
    if (-not $UntilIdle) { break }
    $live = @(Get-LiveAttempts).Count
    $left = @(Read-Tickets | Where-Object { $_.Status -eq '未開始' -and ($Only.Count -eq 0 -or $Only -contains $_.Id) })
    $pending = @(Get-Attempts | Where-Object { $_.status -eq 'RETURNED_PENDING_ACCEPT' }).Count
    if ($live -eq 0) {
      Start-Sleep -Milliseconds 500
      $n = Invoke-Tick
      if ($n -eq 0) { Write-Log "IDLE 無執行中、無可派 (剩 $($left.Count) 張未開始，待驗收 $pending)"; break }
    }
    if ($script:Tick -ge $MaxTicks) { Write-Log 'MAXTICKS reached'; break }
    Start-Sleep -Seconds $IntervalSec
  }
}
try { Invoke-Main }
catch { Write-Host "FATAL E99: $($_.Exception.Message)"; Write-Host $_.ScriptStackTrace; exit 2 }
