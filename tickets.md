# Ticket 清單

編號 T-001 到 T-044。所屬層級與 SRS 條款見各則。AC 為驗收條件，DOD 為完成定義，DOR 為開工前條件。狀態為未開始、執行中、已交付或錯誤。有前置工單時，編號寫在同一行、本張編號前面的括號裡，例如 (T-001) T-002。沒有前置工單就不加括號。

## E1 報價定義 / S1.1 / K1.1.1

### T-001 後台讀取報價公式
- SRS：1.3、3
- AC：讀到的公式等於「每日最終報價＝區域最低價＋服務附加費＋個人加減價」。
- DOD：讀取失敗時不改用別的公式。
- DOR：`quote_formula.json` 已在市場行情資料夾。
- 狀態：已交付
- 開始時間：2026-12-08 18:20
- 完成時間：2026-12-08 18:20
- 交付說明：新增 推薦系統程式碼_beta/mod_quote/（paths.py、formula.py、api.py），load_formula() 讀 quote_formula.json，公式文字或組成不符、檔案不存在、JSON 壞掉都丟 QuoteFormulaError，不改用別的公式；System1 admin/api.py 掛上 GET /api/system1/quote/formula。驗證：pytest mod_quote/tests/test_t001_t002_formula.py 4 項 T001 測試通過（含缺檔、壞檔、改過的公式被拒），TestClient 打 /api/system1/quote/formula 回 200 且公式字串完全相等。

## E1 / S1.1 / K1.1.2

### (T-001) T-002 單位定為每日新台幣
- SRS：1.3、3
- AC：單位為每日、新台幣，與公式檔 meta 一致。
- DOD：畫面或介面說明能指出這個單位。
- DOR：T-001 已能讀到 meta。
- 狀態：已交付
- 開始時間：2026-12-08 18:20
- 完成時間：2026-12-08 18:21
- 交付說明：mod_quote/formula.py 的 unit_label() 只在 meta 為 NTD／per_day 時回「每日、新台幣（NTD／日）」，否則丟錯；GET /api/system1/quote/formula 回 currency、unit、unit_label 作為介面說明（推薦表「加值／報價」表頭的 title 也會寫單位，見 T-015）。驗證：pytest test_T002_unit_matches_meta、test_T002_wrong_unit_rejected 通過；TestClient 回 unit_label=每日、新台幣（NTD／日）。

## E1 / S1.2 / K1.2.1

### T-003 4 小時不查底價
- SRS：10
- AC：服務時數為 4 時不顯示區域最低價金額。
- DOD：說明文字含「2026 年需求單無 4 小時需求，不是定義遺漏」。
- DOR：已知道需求單時數欄的值是 4，不是 9 或 24。
- 狀態：已交付
- 開始時間：2026-12-08 18:21
- 完成時間：2026-12-08 18:23
- 交付說明：mod_quote/lookup.py：服務時數正規化為 9H／24H／4H，4H 時 lookup_floor 回 floor_price=None 並附說明「4 小時不查底價：2026 年需求單無 4 小時需求，不是定義遺漏。」需求單時數欄實際只有 9、24（1,572 列）。驗證：pytest mod_quote/tests/test_e1_e2_tables.py 全部通過（test_T003_4h_no_floor）。

## E2 SQLite / S2.1 / K2.1.1

### T-004 建立 SQLite 與四張表
- SRS：2.1
- AC：區域最低價、服務附加費、案件服務附加費、月嫂個人加減價四表存在。
- DOD：第二次建立不刪除已有的案件列。
- DOR：已決定資料庫檔放在本機 CARES 可寫目錄。
- 狀態：已交付
- 開始時間：2026-12-08 18:21
- 完成時間：2026-12-08 18:23
- 交付說明：mod_quote/db.py：SQLite 檔預設在 System1模組/OutputData/quote.sqlite（CARES 本機可寫目錄，可用 CARES_QUOTE_DB 改），建 floor_prices、service_surcharges、case_surcharges、caregiver_personal 四表（另有 region_cities 縣市對照），全用 CREATE TABLE IF NOT EXISTS。驗證：pytest mod_quote/tests/test_e1_e2_tables.py 全部通過（test_T004：四表存在、第二次 connect 後案件列還在）。

## E2 / S2.1 / K2.1.2

### (T-004) T-005 定四張表的主鍵
- SRS：2.1
- AC：底價、價目、order_key、月嫂加國內或海外都能唯一辨識一列。
- DOD：同一鍵再寫入是更新。
- DOR：T-004 的四表已建立。
- 狀態：已交付
- 開始時間：2026-12-08 18:21
- 完成時間：2026-12-08 18:23
- 交付說明：主鍵：floor_prices(demand,scope,region,hours)、service_surcharges(demand,item,condition,scope)、case_surcharges(order_key)、caregiver_personal(caregiver_id,demand,scope)，寫入全用 ON CONFLICT DO UPDATE。月嫂表多帶 demand 一鍵，讓同一人當月嫂／育嬰師時不互蓋（T-031 要用）。驗證：pytest mod_quote/tests/test_e1_e2_tables.py 全部通過（test_T005：PRAGMA 主鍵相符、重灌後列數不變）。

## E2 / S2.2 / K2.2.1

### T-006 灌入區域最低價
- SRS：2.1、2.2
- AC：月嫂、北北基、9H 為 2800，24H 為 3800。
- DOD：列數與 market_floor_prices.json 的 records 相同。
- DOR：JSON 的 floor_prices 與 records 可讀。
- 狀態：已交付
- 開始時間：2026-12-08 18:21
- 完成時間：2026-12-08 18:23
- 交付說明：mod_quote/loaders.py load_floor_prices：逐筆核對 records 與 floor_prices 一致後灌入（null 底價照存 NULL）。驗證：pytest mod_quote/tests/test_e1_e2_tables.py 全部通過（test_T006：月嫂/國內/北北基 9H=2800、24H=3800，列數＝records 筆數）。

## E2 / S2.2 / K2.2.2

### T-007 灌入六區縣市對照
- SRS：9
- AC：苗栗與苗栗縣在苗中彰投；桃竹只有桃園市、新竹市、新竹縣；台北市與臺北市都在北北基。
- DOD：六區名稱與 JSON「區域對照」一致。
- DOR：JSON 的「區域對照」已含 R1 到 R6。
- 狀態：已交付
- 開始時間：2026-12-08 18:21
- 完成時間：2026-12-08 18:23
- 交付說明：loaders.load_region_cities：灌入 JSON「區域對照」R1～R6 共 29 個縣市（台／臺都保留），不是六區就丟錯。驗證：pytest mod_quote/tests/test_e1_e2_tables.py 全部通過（test_T007：苗栗與苗栗縣在苗中彰投、桃竹只有三縣市、台北市與臺北市在北北基、六區名稱與 JSON 一致）。

## E2 / S2.2 / K2.2.3

### (T-007) T-008 需求單地區對到六區
- SRS：9、2.2
- AC：「臺北市內湖區」對到北北基。
- DOD：「國外」不會對進六區。
- DOR：T-007 的縣市清單已在庫。
- 狀態：已交付
- 開始時間：2026-12-08 18:21
- 完成時間：2026-12-08 18:23
- 交付說明：mod_quote/regions.py map_service_area：以縣市前綴（最長者優先）對到六區，「國外」回 None；另補 9 個英文縣市名對照（需求單有 New Taipei City板橋區 等 3 筆）。驗證：pytest mod_quote/tests/test_e1_e2_tables.py 全部通過（test_T008：臺北市內湖區→北北基、國外→None；需求單 206 種服務地區除國外外全部對得到）。

## E2 / S2.3 / K2.3.1

### T-009 灌入服務附加費價目
- SRS：2.1
- AC：一列含服務類型、項目、條件、國內或海外、金額。
- DOD：與 service_surcharges.json 的計價列一致。
- DOR：service_surcharges.json 可讀。
- 狀態：已交付
- 開始時間：2026-12-08 18:21
- 完成時間：2026-12-08 18:23
- 交付說明：loaders.load_service_surcharges：每列存 demand、item、condition、scope（國內／海外）、amount（另存 hours），JSON 中 null 金額表示該範圍不提供，不入庫。驗證：pytest mod_quote/tests/test_e1_e2_tables.py 全部通過（test_T009：庫內列集合＝service_surcharges.json records 中有金額的列）。

## E2 / S2.3 / K2.3.2

### (T-006 T-009) T-010 固定表與爬蟲分開重灌
- SRS：2.1
- AC：呼叫更新表單資料只更新 input，不會覆蓋底價與價目。
- DOD：重灌固定表有另一個入口。
- DOR：T-006 與 T-009 已灌過一次。
- 狀態：已交付
- 開始時間：2026-12-08 18:23
- 完成時間：2026-12-08 18:26
- 交付說明：固定表重灌入口 loaders.reload_fixed_tables()；更新表單資料後的重算入口 personal.update_form_inputs() 只寫 caregiver_personal。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T010（呼叫 update_form_inputs 前後 floor_prices、service_surcharges、region_cities 完全相同）通過。

## E2 / S2.4 / K2.4.1

### T-011 以 order_key 存案件附加費
- SRS：2.1、2.3
- AC：讀回的加總等於勾選金額之和。
- DOD：同一人的兩種服務是兩筆 order_key。
- DOR：案件已有 order_key。
- 狀態：已交付
- 開始時間：2026-12-08 18:23
- 完成時間：2026-12-08 18:26
- 交付說明：mod_quote/cases.py save_case/get_case：以 order_key（mod_s1.order_keys.build_order_key 三元鍵）存勾選 JSON 與加總。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T011（讀回加總＝勾選金額和 150；同一產媽月嫂與育嬰師兩種服務產生兩個 order_key、兩列）通過。

## E2 / S2.5 / K2.5.1

### T-012 存月嫂國內海外淨和
- SRS：2.1、2.3
- AC：同一人可有國內、海外兩筆，缺項名稱隨筆讀出。
- DOD：依案件的國內或海外只取到一筆。
- DOR：月嫂有穩定的識別，不以姓名單獨當唯一鍵時要先定規則。此票開工前先用現有月嫂識別。
- 狀態：未開始
- 開始時間：2026-12-08 18:23
- 交付說明：personal.save_personal/get_personal：caregiver_personal 依 (caregiver_id, demand, scope) 存國內、海外各一筆，missing_json 存缺項名稱；識別沿用月嫂池 caregiver_id（與月嫂資料以姓名對檔，同名再比客服接案日期）。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T012 通過；真實資料 407 位月嫂中 406 位對到月嫂資料。
- 備註：以姓名比對月嫂（407 位對到 406 位）是自訂判斷，依睿思指示撤回，待正式定義

## E3 畫面 / S3.1 / K3.1.1

### T-013 姓名下顯示底價／附加費
- SRS：4
- AC：服務類型下一行是兩個數，中間為斜線。
- DOD：看得到區域最低價與服務附加費。
- DOR：推薦結果已能畫出月嫂姓名與服務類型。
- 狀態：已交付
- 開始時間：2026-12-08 18:33
- 完成時間：2026-12-08 18:33
- 備註：12:56 的執行中標記沒有實際工作，已重設
- 交付說明：System1模組/admin/static/js/run.js：推薦結果姓名下加兩行，第一行服務類型「(月嫂)」，第二行 {區域最低價}/{服務附加費}（附加費是可點的按鈕）；資料來自新 API POST /api/system1/quote/context（mod_quote/api.py）。服務類型取自所選需求單的服務項目，原本姓名欄沒有畫服務類型，這次一起加。E2E 證據：/workspace/cares-run-logs/grok_exec_e2e_ui_*.json（headless Chrome 在副本 admin_portal 18790 跑真實推薦，產媽 mother_38a51614f23d 高雄市鼓山區 9H 月嫂）：40 列的姓名下都是「(月嫂) 2650/0」，2650＝月嫂/國內/雲嘉南高屏/9H 底價。

## E3 / S3.1 / K3.1.2

### (T-006 T-008) T-014 用四個鍵查底價
- SRS：2.2、4
- AC：查詢鍵是服務類型、國內或海外、區域、9H 或 24H。
- DOD：查無該列時不把底價顯示成 0。
- DOR：T-006、T-008 已完成。
- 狀態：已交付
- 開始時間：2026-12-08 18:23
- 完成時間：2026-12-08 18:26
- 交付說明：lookup.lookup_floor(conn, demand, scope, region, hours) 四鍵查詢；查無列或 JSON 為 null 回 None（畫面顯示「—」）不回 0。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T014（海外美國 24H=7300、9H null→None、未知區域→None）通過。

## E3 / S3.2 / K3.2.1

### T-015 只加一欄加值／報價
- SRS：4
- AC：月嫂級別右邊只有一欄，表頭為「加值／報價」。
- DOD：沒有另一欄名叫「報價」。
- DOR：現有月嫂表欄位順序已知，月嫂級別欄還在。
- 狀態：已交付
- 開始時間：2026-12-08 18:33
- 完成時間：2026-12-08 18:33
- 備註：先前為模擬交付，已重開
- 備註：先前的執行中是批次標記，實際沒有開始做，已改回未開始
- 交付說明：run.js recRowHtml/segTableHtml：月嫂級別右邊新增唯一一欄，表頭「加值／報價」，title 寫單位「每日、新台幣」。E2E 證據：/workspace/cares-run-logs/grok_exec_e2e_ui_*.json（headless Chrome 在副本 admin_portal 18790 跑真實推薦，產媽 mother_38a51614f23d 高雄市鼓山區 9H 月嫂）：表頭順序 #、月嫂、月嫂級別、加值／報價、會員…，沒有名叫「報價」的欄，加值／報價只出現一次。

## E3 / S3.2 / K3.2.2

### (T-015) T-016 斜線顯示兩個數
- SRS：1.1、4
- AC：格子為 `{個人加減價}/{每日最終報價}`。
- DOD：左右兩個數都能讀到。
- DOR：T-015 的欄已出現。
- 狀態：未開始
- 開始時間：2026-12-08 18:33
- 交付說明：加值／報價格子顯示 {個人加減價}/{每日最終報價}，兩個數各在自己的 span（quote-personal、quote-final），缺項名稱放在 title。E2E 證據：/workspace/cares-run-logs/grok_exec_e2e_ui_*.json（headless Chrome 在副本 admin_portal 18790 跑真實推薦，產媽 mother_38a51614f23d 高雄市鼓山區 9H 月嫂）：20 列格子符合「整數/整數」（例 150/2800），每列右側＝底價 2650＋左側；另 20 列是缺人格名單裡、月嫂池沒有個人資料的月嫂，顯示「—/—」，不顯示 0。
- 備註：缺個人資料的 20 位顯示「—/—」是自訂判斷，依睿思指示撤回，待正式定義

## E3 / S3.3 / K3.3.1

### T-017 快取底價加個人加減價
- SRS：3
- AC：每列快取等於區域最低價加個人加減價。
- DOD：附加費改變時這份快取的數字不變。
- DOR：該列已有底價與個人加減價。
- 狀態：已交付
- 開始時間：2026-12-08 18:23
- 完成時間：2026-12-08 18:26
- 備註：先前為模擬交付，已重開
- 交付說明：mod_quote/quote.py row_cache()＝區域最低價＋個人加減價，查無底價回 None；apply_surcharge 不改 row_base。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T017 通過（2800+250=3050，套附加費後快取仍 3050）。

## E3 / S3.3 / K3.3.2

### (T-012) T-018 最終報價不寫入月嫂列
- SRS：3
- AC：月嫂個人加減價表沒有每日最終報價欄位。
- DOD：重新載入後，右側數字仍等於快取加案件附加費。
- DOR：T-012 的表結構已定。
- 狀態：已交付
- 開始時間：2026-12-08 18:26
- 完成時間：2026-12-08 18:26
- 交付說明：caregiver_personal 表沒有每日最終報價欄，最終報價只在 quote.final_quote(row_base, 案件附加費) 算出。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T018（PRAGMA 無 final 欄；重查後 底價＋淨和＋案件附加費 100 相符）通過。

## E3 / S3.3 / K3.3.3

### (T-017) T-019 附加費變動只做批次加法
- SRS：3
- AC：新的右側數字等於快取加新的服務附加費。
- DOD：這次更新不重查底價表與個人表。
- DOR：T-017 的快取已在畫面上。
- 狀態：已交付
- 開始時間：2026-12-08 18:33
- 完成時間：2026-12-08 18:33
- 備註：先前的執行中是批次標記，實際沒有開始做，已改回未開始
- 交付說明：run.js applySurchargeTotal(total)：每列右側＝data-base（row_base 快取）＋新附加費，只用畫面上的快取做加法。E2E 證據：/workspace/cares-run-logs/grok_exec_e2e_ui_*.json（headless Chrome 在副本 admin_portal 18790 跑真實推薦，產媽 mother_38a51614f23d 高雄市鼓山區 9H 月嫂）：存檔時只打了一個 API（POST /api/system1/quote/case），沒有重查 context／底價／個人表；pytest test_T019_T028（monkeypatch 確認不呼叫 lookup_floor、get_personal）通過。

## E4 勾選 / S4.1 / K4.1.1

### (T-009) T-020 選單依案件過濾
- SRS：5
- AC：月嫂案件不出現育嬰師專屬項；國內案件用國內金額。
- DOD：選到的金額與價目表該列相同。
- DOR：T-009 價目已入庫，案件已知服務類型與國內或海外。
- 狀態：已交付
- 開始時間：2026-12-08 18:23
- 完成時間：2026-12-08 18:26
- 交付說明：surcharge.menu(conn, demand, scope, hours)：只列該服務類型、國內或海外（雙胞胎類依 9H/24H）的價目，金額直接取價目表。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T020（月嫂選單無育嬰師專屬「額外坐大人餐食費」；國內英文 200、海外 300；每個選項金額與價目表列相同）通過。

## E4 / S4.1 / K4.1.2

### (T-020) T-021 跨項目可同時勾
- SRS：5
- AC：樓層費、餐費、雙胞胎可以同時在勾選結果裡。
- DOD：加總含這三項的金額。
- DOR：T-020 的選單已能列出這三項。
- 狀態：已交付
- 開始時間：2026-12-08 18:26
- 完成時間：2026-12-08 18:26
- 交付說明：非單選、非大寶、非樓層的項目（餐費、雙胞胎、英文需求…）可與其他項目同時勾。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T021（樓層 1 層＋餐費＋雙胞胎 9H＝1200）通過。

## E4 / S4.1 / K4.1.3

### T-022 同項目單選
- SRS：5
- AC：同住人數、居住環境、飲食、寵物、代買菜各自只留一個選項。
- DOD：改選後舊選項不留在加總。
- DOR：價目已能分出這五個項目。
- 狀態：已交付
- 開始時間：2026-12-08 18:23
- 完成時間：2026-12-08 18:26
- 備註：先前為模擬交付，已重開
- 交付說明：SurchargeSelection.choose：同住成員人數、居住環境、飲食習慣、養寵物、代買菜為單選，改選即取代舊選項。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T022（五項各改選一次後只留新選項，加總不含舊值）通過。

## E4 / S4.1 / K4.1.4

### T-023 大寶四項上限 400
- SRS：5
- AC：四項可複選；合計超過 400 時這組以 400 入加總。
- DOD：未滿 400 時用四項實際和。
- DOR：大寶照顧四個條件都在價目裡。
- 狀態：已交付
- 開始時間：2026-12-08 18:23
- 完成時間：2026-12-08 18:26
- 備註：先前為模擬交付，已重開
- 交付說明：大寶照顧（托育保母／育嬰師為大寶協助照顧）四項可複選，lines() 合併成一行，金額 min(實際和, 400)。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T023（兩項 200、四項 400 封頂）通過。

## E4 / S4.1 / K4.1.5

### T-024 樓層費依層數計價
- SRS：5
- AC：金額等於層數乘 100。
- DOD：畫面是輸入層數，不是單一勾選。
- DOR：價目有樓層費「每層」。
- 狀態：已交付
- 開始時間：2026-12-08 18:33
- 完成時間：2026-12-08 18:33
- 備註：先前的執行中是批次標記，實際沒有開始做，已改回未開始
- 交付說明：樓層費在選單裡是數字輸入框（層數），後台 SurchargeSelection.set_floors 算 層數×每層 100，不能當勾選。E2E 證據：/workspace/cares-run-logs/grok_exec_e2e_ui_*.json（headless Chrome 在副本 admin_portal 18790 跑真實推薦，產媽 mother_38a51614f23d 高雄市鼓山區 9H 月嫂）：對話框有 input[name=floors][type=number]，沒有樓層費勾選框；pytest test_T024（4 層＝400，勾選樓層費丟錯）通過。

## E4 / S4.1 / K4.1.6

### T-025 急迫加價不進選單
- SRS：5、11
- AC：選單沒有急迫加價。
- DOD：案件加總不含急迫加價。
- DOR：已知價目裡可能有急迫項目，本票只做排除。
- 狀態：已交付
- 開始時間：2026-12-08 18:23
- 完成時間：2026-12-08 18:26
- 交付說明：選單排除任何含「急迫」的項目（急迫加價本來就在 urgency_surcharges，不入 service_surcharges 表），選不到就加不進加總。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T025（三種服務類型×國內海外都沒有急迫項；硬選國外急迫性丟錯）通過。

## E4 / S4.2 / K4.2.1

### (T-013) T-026 未勾選顯示 0
- SRS：3、4
- AC：未存過勾選時顯示 0，點 0 會打開選單。
- DOD：畫面上沒有「未輸入」。
- DOR：姓名下的附加費位置已由 T-013 留出。
- 狀態：已交付
- 開始時間：2026-12-08 18:33
- 完成時間：2026-12-08 18:33
- 交付說明：附加費未存過時 /quote/context 回 surcharge_total=0，姓名下顯示 0（按鈕），點下去打開服務附加費多選對話框；admin 靜態頁全文沒有「未輸入」。E2E 證據：/workspace/cares-run-logs/grok_exec_e2e_ui_*.json（headless Chrome 在副本 admin_portal 18790 跑真實推薦，產媽 mother_38a51614f23d 高雄市鼓山區 9H 月嫂）：初始為 /0，點 0 後 #quoteSurchargeDialog 開啟（10 組選項），頁面無「未輸入」。pytest test_T026 通過。

## E4 / S4.3 / K4.3.1

### (T-011) T-027 存檔只寫一筆案件
- SRS：8
- AC：一次儲存只寫該 order_key 一列。
- DOD：其他案件的勾選不變。
- DOR：T-011 已能依 order_key 寫入。
- 狀態：已交付
- 開始時間：2026-12-08 18:26
- 完成時間：2026-12-08 18:26
- 交付說明：cases.save_case 用 INSERT…ON CONFLICT(order_key) 只寫該 order_key 一列。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T027（儲存 B 時 total_changes 只增加 1，A 列內容不變）通過。

## E4 / S4.3 / K4.3.2

### (T-019) T-028 所有列一起改右側報價
- SRS：4
- AC：同一推薦結果每一列的斜線右側都變成快取加新附加費。
- DOD：斜線左側的個人加減價不變。
- DOR：T-019 的加法已可對一列執行。
- 狀態：已交付
- 開始時間：2026-12-08 18:33
- 完成時間：2026-12-08 18:33
- 交付說明：存附加費後同一推薦結果所有列一起改：右側全部＋新附加費，左側個人加減價不動，所有姓名下附加費一起換。E2E 證據：/workspace/cares-run-logs/grok_exec_e2e_ui_*.json（headless Chrome 在副本 admin_portal 18790 跑真實推薦，產媽 mother_38a51614f23d 高雄市鼓山區 9H 月嫂）：勾 樓層 2 層＋餐費＋大寶洗澡＝400 後，20 列右側全部＋400、左側完全相同，姓名下變「2650/400」；重新整理並重跑推薦後仍是 400、格子與存檔後一致（案件附加費已寫入 SQLite）。

## E5 個人加減價 / S5.1 / K5.1.1

### T-029 淨和只含加值與扣分
- SRS：6
- AC：淨和等於加值金額加扣分金額。
- DOD：沒有第三類金額進入淨和。
- DOR：personal_value_add_definitions.json 的加值與扣分區段可讀。
- 狀態：已交付
- 開始時間：2026-12-08 18:26
- 完成時間：2026-12-08 18:26
- 交付說明：personal.compute_personal：entries 只有「加值」「扣分」兩區段，net＝兩者之和，無上下限。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T029 通過（年資 8 年 +300、滿意度 4.5 以上 +50 → 350）。

## E5 / S5.1 / K5.1.2

### T-030 入職門檻不進淨和
- SRS：6
- AC：入職門檻的證照類別與科系文字不產生金額。
- DOD：定義檔仍保留該區段，標記不計入。
- DOR：定義檔入職門檻已標不計入個人加減價。
- 狀態：已交付
- 開始時間：2026-12-08 18:26
- 完成時間：2026-12-08 18:26
- 交付說明：compute_personal 不讀入職門檻的金額（定義檔該區段 pricing_status 仍是「不計入個人加減價」，原樣保留）；只拿它的證照類別清單給缺證扣分用。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T030_T038（三種服務類型定義檔都保留標記；加了科系文字淨和不變）通過。

## E5 / S5.1 / K5.1.3

### (T-012) T-031 依服務類型與國內海外取淨和
- SRS：2.3
- AC：月嫂國內案件讀月嫂的國內淨和，不讀育嬰或海外。
- DOD：取用結果與該筆案件的服務類型、國內或海外一致。
- DOR：T-012 已能存兩筆；案件帶有服務類型。
- 狀態：已交付
- 開始時間：2026-12-08 18:26
- 完成時間：2026-12-08 18:26
- 交付說明：get_personal 依案件的服務類型與國內／海外只取一筆。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T031（同一人存月嫂、育嬰師各國內海外 4 筆；月嫂國內取到的就是月嫂國內那筆）通過。

## E5 / S5.2 / K5.2.1

### T-032 計算缺證扣分
- SRS：6
- AC：國內 −100、海外 −200；缺兩類以上仍只扣一次。
- DOD：該需求的證照類別都具備時，這一項為 0。
- DOR：月嫂資料有相關證照名稱、受訓單位、是否有保母證。
- 狀態：未開始
- 開始時間：2026-12-08 18:26
- 交付說明：缺證扣分：入職門檻證照類別逐類比對 相關證照名稱＋受訓單位名稱（保母證另看「是否有保母證」），至少缺一類扣一次 國內 −100／海外 −200。類別對關鍵字的對照表在 personal.CERT_KEYWORDS，是我的判讀，可再調。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T032（缺一類、缺全部都只扣 −100；海外 −200；全具備 0）通過。
- 備註：證照類別關鍵字對應是自訂的，依睿思指示撤回，待正式定義

## E5 / S5.3 / K5.3.1

### T-033 組出缺項標記
- SRS：7
- AC：要扣分的缺項進入淨和並標「缺項」；不用扣的填 0 並標「缺項」。
- DOD：金額為 0 的缺項仍列出名稱。
- DOR：各計分項已能分辨「算得出」與「缺資料」。
- 狀態：已交付
- 開始時間：2026-12-08 18:26
- 完成時間：2026-12-08 18:26
- 交付說明：每個計分項回 {item, amount, missing, note}；要扣分的缺項（沒有起始年）扣進淨和並標缺項，不用扣的（無問卷、無服務天數、無解約歸因）填 0 並標缺項，0 也列在 missing。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T033 通過；真實資料 407 位：解約率 407、滿意度 303、平台服務量 182、年資 1 位標缺項。

## E5 / S5.3 / K5.3.2

### T-034 沒有起始年的扣分
- SRS：7
- AC：沒有服務起始年時，年資比照未滿 1 年扣分。
- DOD：有起始年時改用實際年資，不走這條。
- DOR：月嫂資料有服務起始年欄，且已知可能空白。
- 狀態：已交付
- 開始時間：2026-12-08 18:26
- 完成時間：2026-12-08 18:26
- 交付說明：沒有服務起始年時年資比照未滿 1 年扣分（國內 −200、海外 −300）並標缺項；有起始年用實際年資。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T034 通過。

## E5 / S5.3 / K5.3.3

### T-035 沒有服務小時數記 0
- SRS：7
- AC：沒有服務小時數時該項為 0。
- DOD：不因此再扣另一筆金額。
- DOR：已指定這一項讀哪個欄位。
- 狀態：未開始
- 開始時間：2026-12-08 18:26
- 交付說明：服務天數取客服接案日期（迄−起+1，近 365 天）；沒有這欄資料時「平台服務量」記 0、標缺項，也不因此觸發案件數扣分。SRS 沒寫明服務小時數讀哪一欄，我把它對到平台服務量的客服接案日期，這點請確認。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T035 通過。
- 備註：服務量改用客服接案日期天數是自訂判斷，依睿思指示撤回，待正式定義

## E5 / S5.3 / K5.3.4

### T-036 解約率沒有歸因
- SRS：7
- AC：沒有「服務者緣故」歸因時填 0，並標缺項。
- DOD：不當成超過 10% 去扣分。
- DOR：合約資料沒有標準歸因欄這件事已確認。
- 狀態：已交付
- 開始時間：2026-12-08 18:26
- 完成時間：2026-12-08 18:26
- 交付說明：合約資料沒有「服務者緣故」歸因欄，termination_attribution=None 時解約率填 0、標缺項，不當成超過 10% 扣分。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T036 通過。

## E5 / S5.4 / K5.4.1

### T-037 排除配合度
- SRS：6、10
- AC：淨和不含配合度的加分或扣分。
- DOD：配合度規則仍留在定義檔，只是不進報價。
- DOR：定義檔能辨認配合度這一項。
- 狀態：已交付
- 開始時間：2026-12-08 18:26
- 完成時間：2026-12-08 18:26
- 交付說明：compute_personal 不計配合度（加值、扣分兩邊都濾掉），定義檔的配合度規則原樣保留。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T037（定義檔仍有配合度；給了 0.9 配合度淨和也沒有該項）通過。

## E5 / S5.4 / K5.4.2

### (T-030) T-038 排除科系
- SRS：6、10
- AC：淨和不含科系金額。
- DOD：科系文字留在入職門檻，不進報價。
- DOR：T-030 已排除整個入職門檻。
- 狀態：已交付
- 開始時間：2026-12-08 18:26
- 完成時間：2026-12-08 18:26
- 交付說明：科系只存在入職門檻區段，compute_personal 不產生任何科系金額（EXCLUDED_ITEMS 含「科系」）。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T030_T038 通過。

## E6 爬蟲 / S6.1 / K6.1.1

### T-039 放上更新表單資料按鈕
- SRS：8
- AC：儀表板 `run.html` 上，按鈕文字是「更新表單資料」，位於「預覽可媒合產媽」左側。這是手動觸發：使用者點擊按鈕才執行，不是自動，也不是排程。
- DOD：頁面上沒有把這次爬蟲排進排程的控制。
- DOR：執行媒合頁已有「預覽可媒合產媽」按鈕。
- 狀態：已交付
- 開始時間：2026-12-08 18:34
- 完成時間：2026-12-08 18:34
- 備註：先前的執行中是批次標記，實際沒有開始做，已改回未開始
- 交付說明：System1模組/admin/static/pages/run.html：在「預覽可媒合產媽」左邊加「更新表單資料」按鈕（btnRefreshForms），只有點擊才呼叫 POST /api/system1/quote/refresh-forms，沒有排程控制；這一輪沒回來前按鈕停用。實際執行 run.bat 是 T-040，box 上沒有該路徑，API 會回 503「找不到 run.bat」。E2E 證據：/workspace/cares-run-logs/grok_exec_e2e_ui_*.json（headless Chrome 在副本 admin_portal 18790 跑真實推薦，產媽 mother_38a51614f23d 高雄市鼓山區 9H 月嫂）：按鈕文字「更新表單資料」、位置在預覽按鈕左邊同一列，頁面沒有「排程」字樣。註：參考資料夾裡的 run.html 原型本來就有這顆按鈕，這次是改真正的 admin 頁。

## E6 / S6.1 / K6.1.2

### T-040 後台執行 run.bat
- SRS：8
- AC：使用者點擊後，後台用完整路徑呼叫 `c:\CODEs\YESMA.CARES-ScraperForForm\run.bat` 重新爬取。不改 bat 裡的路徑。上游為 https://github.com/Iven00/CARES_ERPFormsLoad.git 。
- DOD：看得到結束碼是成功或失敗。
- DOR：該路徑的 run.bat 存在，且 .env 與 config.yaml 已備好。
- 狀態：未開始
- 備註：無法執行：需要 Windows 上的 c:\CODEs\YESMA.CARES-ScraperForForm\run.bat 與它的 .env、config.yaml（DOR），box 是 Linux、沒有這個路徑也不能碰你的電腦。後台呼叫碼已寫在 mod_quote/api.py refresh_forms()（完整路徑、cmd.exe /c、回結束碼、409 擋連點），但沒有真的跑過，所以不算交付。

## E6 / S6.1 / K6.1.3

### (T-040) T-043 擋住連點
- SRS：8
- AC：這一輪還沒結束時，再點「更新表單資料」不會啟動第二輪。
- DOD：本輪結束（成功或失敗）後，按鈕才可再按。
- DOR：T-040 已能啟動一輪。
- 狀態：未開始
- 備註：無法執行：上游 T-040 沒辦法在 box 執行（需要 Windows 上的 run.bat 與 .env、config.yaml），依相依規則不能開工。

## E6 / S6.1 / K6.1.4

### (T-040) T-044 重爬更新 input 資料
- SRS：8
- AC：使用者點擊且這輪成功後，input 資料換成這一輪重爬的結果。
- DOD：沒有點按鈕時，這支爬蟲不改 input。不重灌區域最低價與服務附加費。
- DOR：已指定 input 資料夾；T-040 的 bat 會把匯出檔寫進該處。
- 狀態：未開始
- 備註：無法執行：上游 T-040 沒辦法在 box 執行（需要 Windows 上的 run.bat 與 .env、config.yaml），依相依規則不能開工。

## E6 / S6.2 / K6.2.1

### (T-040 T-044) T-041 成功後重算個人加減價
- SRS：8
- AC：結束碼為成功才重算月嫂個人加減價。
- DOD：失敗時淨和與缺項維持跑前的值。
- DOR：T-040 能回傳結束碼；T-044 已把這次匯出寫進 input。
- 狀態：未開始
- 備註：無法執行：上游 T-040 沒辦法在 box 執行（需要 Windows 上的 run.bat 與 .env、config.yaml），依相依規則不能開工。

## E6 / S6.2 / K6.2.2

### (T-041) T-042 不重灌固定表、不清勾選
- SRS：8
- AC：跑完後區域最低價、服務附加費價目、案件勾選與跑前相同。
- DOD：只允許月嫂個人加減價改變。
- DOR：T-041 的重算範圍已限定在個人表。
- 狀態：未開始

Ticket 總數：44。E1 有 3、E2 有 9、E3 有 7、E4 有 9、E5 有 10、E6 有 6。
- 備註：無法執行：上游 T-040 沒辦法在 box 執行（需要 Windows 上的 run.bat 與 .env、config.yaml），依相依規則不能開工。

