# dispatch_v2（草稿，只新增檔案，不改舊的 dispatch_tickets.ps1）

依 AI-System 01.06 派工與交握、01.05.01 票據與資源交接、01.03.12.05 拆票與派工、01.03.10 範本 §F。
相容 Windows PowerShell 5.1 與 pwsh 7（腳本含中文，已存成 UTF-8 BOM）。

## 設計原則：程式只做可決定的檢查，判斷交給模型
- **程式（deterministic）**：缺範圍／缺排除範圍、多個父 Task／多個 Owner、`features` 不是恰好 1 個、循環／懸空／重複／格式錯的票號、
  前置條件非可觀察、缺 DoR／DoD、meta 損毀、檔案缺漏、半寫檔案。
- **模型／人（judgment）**：怎麼拆票、功能邊界、`features` 與範圍文字怎麼寫、待討論票怎麼決定。這些不寫死在程式裡。
- 舊的標題連接詞／AC 子句數啟發式已降級：`lint.heuristic_enabled=false`（預設），開啟也只給警告 W10，不擋票。

## 檔案
| 檔案 | 用途 |
|---|---|
| dispatch_v2.ps1 | 主程式：驗證 → 圖檢查 → 對帳 → 6 條件重查（+P7）→ 原子保留槽位 → 啟動 worker → 確認接手 → 寫 tickets.md |
| dispatch_config.json | capacity（預設 5）、5 個 worker 槽位、Cursor CLI 指令與旗標、lint 設定 |
| worker_launcher.ps1 | 一票一個行程：寫 started 標記、執行 CLI、寫 exit 標記 |
| dispatch_v2_test/ | stub worker、模擬輸入（舊 A/B 與 48 張重拆分）、建置與斷言腳本、各次模擬輸出 |

## 判定與原因碼
每張票判定為 **READY**（可派）、**HELD**（要等人決定）或 **REFUSED**（違反規則）。HELD／REFUSED 的票不會被派，輸出時帶原因碼。
| 碼 | 意義 |
|---|---|
| H01 | 待討論（meta.hold，需寫明具體問題）|
| H02 | 前置條件非可觀察（dor_conditions 有 observable=false，如知識型／決策型條件）|
| L01 | 缺欄位或占位值：SRS／AC／DoD／DoR、version、父 Task、Owner、允許範圍、排除範圍 |
| L02 | 上游缺產物或證據來源（01.05.01）　L03 路徑不合法　L04 功能數不是 1　L06 多個父 Task／Owner，或與 tickets.md 區段 K 不符 |
| L08 | meta 欄位型別錯　L09 dor_conditions 結構錯　L10 狀態值不合法　L11 meta 上游與 tickets.md 前置括號不一致　L12 允許／排除路徑重疊　L13 缺 dor_conditions |
| G01~G06 | 前置票不存在／循環／自我依賴／票號重複／票號格式（接受 T-010A 這種後綴，拒絕 T-010a）／標題無法解析 |
| P1~P7 | 開工前重查（版本、上游已交付＋證據＋產物、Owner、指令與金鑰、工作區與路徑互斥、容量、DoR 檔案條件）|
| E01~E06、E99 | 致命錯誤，結束碼 2，且不改任何檔（設定檔、tickets.md、meta 損毀或缺漏等）|
警告（不擋票）：W03 路徑跨領域、W04 沒有 allowed_paths、W05 排除範圍只是占位「上游未定義」、W07 欄位應為陣列、W08 meta 有未知欄位、W09 舊 schema 沒檢查前置可觀察、W11 tickets.md 寫執行中但沒有嘗試紀錄、W12 上游沒有 artifact_path、W15 嘗試紀錄損毀已隔離。

## ticket_meta.json（schema F-0.5）每張票
```json
{ "version": "1", "parent_task": "K2.3.2", "owner": "（單一 Owner）",
  "features": ["單一功能名稱"],
  "allowed_scope": ["一行範圍描述"], "excluded_scope": ["排除項；沒有可寫的就明寫「上游未定義」"],
  "allowed_paths": ["可修改的檔案或資料夾，用於並行互斥"],
  "dor_conditions": [ {"text":"…","kind":"ticket|file|observation|knowledge","ref":"T-006 或檔名","verify":"驗證來源","observable":true} ],
  "upstream": { "T-006": {"artifact":"…","artifact_path":"相對路徑","evidence":"dispatch_state/evidence/T-006.json"} },
  "hold": {"code":"DISCUSSION","question":"要問睿思的具體問題"} }
```
舊 schema F-0.4（allowed_scope 直接是路徑）仍可讀，但會有 W09，且不檢查前置可觀察。

## 用法（在 `!參考資料\市場行情與個人報價\`）
1. `.\dispatch_v2.ps1 -Convert`：產生 `ticket_meta.json` 骨架（F-0.5）。owner／範圍／dor_conditions／上游證據要人或模型填。
2. `.\dispatch_v2.ps1 -Lint -Report lint.json`：每張票 PASS／HELD／REFUSED 與原因碼，另存 JSON 報告（`-Strict` 有非 READY 就結束碼 1）。
3. `.\dispatch_v2.ps1 -DryRun`：只印計畫（含 HELD／WAIT 原因與容量），不寫檔。
4. 設好 `CURSOR_API_KEY` 後 `.\dispatch_v2.ps1 -UntilIdle -Only T-029`（先挑一張）。
5. worker 回程且證據通過 → `RETURNED_PENDING_ACCEPT`，獨立審查後 `.\dispatch_v2.ps1 -Accept T-029`（或 `-Reject`）。

`worker.args` 的旗標請先在本機用 `cursor-agent --help` 核對（舊版 `--print --force --workspace`，新版 Grok Build `-p --always-approve --cwd`）。

## 測試（箱子上，stub worker，不啟動任何真 worker）
`PW=pwsh dispatch_v2_test/run_all.sh` → 語法相容檢查、舊 A/B 負向模擬、48 張重拆分模擬（lint／dry-run／容量 5 實跑／斷言）、65 項負向測試。
`dispatch_v2_test/build_sim48.py` 由 `/workspace/cares-resplit/proposal.md` 機械產生 48 張票的模擬輸入；Owner 為模擬假設（Q10 未答）。

## 已知限制
- 儀表板 `rebuild_trace_dashboard.ps1` 只認 `T-\d+` 且依 task_to_ticket.md 一對一建票：在 48 張的複本上只畫出 39 張（T-010A/B 等 8 張後綴票與 `(T-020A T-020B) T-021` 被丟掉）。要顯示需改這支既有檔與 task_to_ticket.md，本補丁沒動。
- 沒有 Windows PowerShell 5.1 可實跑：只做了語法層相容檢查與 BOM 檢查，行為只在 pwsh 7.4.6 上測過。
- `Set-TicketField` 的「寫後驗證失敗就用備份還原」路徑沒有被測試觸發（只測了正常寫入、備份存在、殘留暫存檔清除、損毀嘗試紀錄隔離）。
- dor_conditions 的 observation 型條件（資料表／欄位／畫面）程式不會自動驗證；只有 kind=file 會在派工前檢查檔案存在。
