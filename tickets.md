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
- 測試紀錄（2026-12-08 重寫，預期值取自定義檔）：mod_quote/tests/test_gap_rewrite_20261208.py::test_T003_def_4h_hides_floor_for_every_floor_key（依 quote_formula.json hours_4h，市場底價檔每組鍵帶 4、4H、4小時都回 None 並附原因）通過；test_T003_def_context_api_4h_returns_no_floor_with_reason（後台 context API 時數 4 回 floor_price=None、說明含原因）通過；畫面 mod_quote/tests/e2e_gap_rewrite_20261208.py 的 T003_ui_4h_floor_amount_not_shown_note_present（把這筆需求時數改成 4 送真後台，40 列姓名下底價都是「—」，說明含「2026 年需求單無 4 小時需求，不是定義遺漏」）通過。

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
- 測試紀錄（2026-12-08 重寫，預期值取自定義檔）：mod_quote/tests/test_gap_rewrite_20261208.py::test_T005_def_fixed_and_case_keys_identify_one_row（底價、價目、order_key 主鍵與定義檔鍵一致，同鍵再插入被擋）通過；test_T005_def_rewrite_same_key_updates_value（四表同鍵改值後列數不變、值已更新）通過；test_T005_def_caregiver_row_key_is_caregiver_plus_domestic_or_overseas 失敗：程式的月嫂個人表主鍵是 caregiver_id＋demand＋scope，比 AC 與 SRS 2.1「月嫂加國內或海外」多了服務類型，屬程式偏離，產品程式未改。
- 備註（2026-12-09 依睿思 00:42 定案）：睿思 2026-12-09 00:42 定案：「T-005 月嫂個人加減價表的主鍵改回『月嫂加服務類型加國內或海外』，服務類型必須保留，因為同一位月嫂可能有多種服務（如月嫂和育嬰師），加減價不同，鍵需要區分服務才能正確存取。」00:27 版（主鍵不帶服務類型）已撤回：程式與 test_e1_e2_tables.py 還原，主鍵回到 (caregiver_id, demand, scope)；新增的自動重建改為把兩欄主鍵的既有資料庫重建回三欄，原有列全部保留。原本沒過的 test_T005_def_caregiver_row_key_is_caregiver_plus_domestic_or_overseas 改名為 ..._plus_demand_plus_domestic_or_overseas，預期主鍵改為 [caregiver_id, demand, scope]，並加驗同一人同一國內、不同服務類型可各存一筆。
- 測試紀錄（2026-12-09 00:46）：pytest mod_quote/tests：全套 142 項 142 通過；T-005 四項 4/4 通過；T-031（test_T031_pick_by_demand_and_scope）通過；瀏覽器端到端（run_e2e_retry.sh）16/16 通過。端到端資料庫 caregiver_personal 主鍵為三欄，國內、海外各 2238 列。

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
- 測試紀錄（2026-12-08 重寫，預期值取自定義檔）：mod_quote/tests/test_gap_rewrite_20261208.py::test_T009_def_each_row_has_type_item_condition_scope_amount_from_price_list（逐列核對服務類型、項目、條件、國內或海外、金額都有值，且與 service_surcharges.json 的 surcharges 區段及 records 計價列一致）通過。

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
- 測試紀錄（2026-12-08 重寫，預期值取自定義檔）：mod_quote/tests/test_gap_rewrite_20261208.py::test_T010_def_form_update_replaces_personal_inputs_and_keeps_fixed_tables（用真實 input 匯出檔重算，改一位月嫂的起始年再跑，個人表跟著換；固定表與案件勾選完全不變）通過；test_T010_def_refresh_forms_endpoint_keeps_fixed_tables（更新表單資料 API 跑完固定表不變；box 沒有 run.bat，改用假的 run.bat 與假的結束碼 0）通過；test_T010_def_fixed_tables_have_separate_reload_entry 通過。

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
- 狀態：已交付
- 開始時間：2026-12-09 00:57
- 完成時間：2026-12-09 01:05
- 交付說明：依睿思 2026-12-09 00:57 定案（personal_value_add_definitions.json caregiver_identity_rule）全線改用 caregiver_id＝姓名＋電話（utils.caregiver_id_from，電話只留數字）。月嫂池前處理（mod_b/clean.py、integrate.py、store.py、資料/前處理 preprocess.py、preprocess_integrated.py、utils.py）同名同電話合併、同名不同電話分開；只有姓名的人格特質只掛在姓名唯一的月嫂，同名多位都不串、分數留空並列入缺人格特質。已重產月嫂池 caregiver_profiles.csv（416 位）。personal.build_caregiver_records 改依 caregiver_id 直接對月嫂資料，不再以姓名比對；滿意度只有姓名，姓名對到多位月嫂時不串、留空；缺人格特質月嫂（609 位）同樣用姓名＋電話 ID 補算。可顯示的 1025 位月嫂全部有個人加減價（修正前 603 位沒有）。caregiver_personal 主鍵維持 (caregiver_id, demand, scope)，國內、海外各一筆，missing_json 存缺項名稱。mod_s1/runtime.py：KG／KNN 歷史資料仍是舊版姓名 ID，只在姓名唯一時對回取歷史特徵（月嫂池 416 位中 397 位對到 KG），同名多位不串。
- 備註：以姓名比對月嫂（407 位對到 406 位）是自訂判斷，依睿思指示撤回，待正式定義
- 備註（2026-12-09 識別方式那一半，狀態維持未開始）：姓名＋手機的修改檔（/workspace/cares-caregiver-phone.patch）只套在暫存副本 /workspace/cares-t012-20261209/scratch 並重產月嫂池，沒有套用到副本 /workspace/cares-b77-full。暫存副本：月嫂池 422 位的 caregiver_id 全部改成姓名＋手機，但存檔的 caregiver_profiles.csv 在副本仍是舊的姓名 hash；personal.py 補算缺人格月嫂時仍用姓名 hash 對 caregiver_id，所以推薦端可顯示的 1025 位中有 603 位沒有個人加減價（T-028 會退步）。同名者：修改檔把人格特質只掛在舊版姓名去重留下的那一列，劉麗華、李麗琴、謝嘉容在池中各仍有一筆人格分數，不符睿思「同名都不串、分數留空」的定案。另 caregiver_personal 主鍵已依 00:27 定案改為 (caregiver_id, scope)，會使 T-031 沒過。因此不套用，T-012 維持未開始。
- 備註（2026-12-09 00:57 阻塞解除）：睿思定案月嫂身分識別規則，已寫入 personal_value_add_definitions.json 的 caregiver_identity_rule：以姓名加電話作為唯一鍵；同名不同電話視為不同人；同名同電話視為同一人並合併處理。開工前條件已滿足，開始執行。
- 測試紀錄（2026-12-09，預期值取自定義檔 caregiver_identity_rule）：mod_quote/tests/test_t012_identity_20261209.py 7 項通過（規則已定案且唯一鍵為姓名＋電話；同名不同電話不同 ID；同名同電話合併；人格特質同名多位不串；真實資料每位可顯示月嫂都有紀錄且 ID 為姓名＋電話；同名多位滿意度留空；每位月嫂國內、海外各一筆且缺項名稱逐筆讀回）。pytest mod_quote/tests 全部 149/149 通過（原 142 項含 T-005、T-028、T-031 全綠）；E2E 16/16 通過（含 T028_ui_all_40_cells_right_side_cache_plus_new_surcharge）；T-016 E2E 5/5 通過。
- 備註（2026-12-09 02:51 月嫂唯一鍵改三欄）：依睿思 2026-12-09 02:11 改定（personal_value_add_definitions.json caregiver_identity_rule），月嫂唯一鍵由姓名＋電話改為姓名＋電話＋生日三欄；程式全線改用三欄產生 caregiver_id（生日空值不合併），已重建月嫂主檔、特徵資料、知識圖、歷史相似度與個人加減價表，舊編號殘留 0；T-012 測試改照三欄定義，全套單元測試 167/167、端對端 16/16、T-016 端對端 5/5 通過。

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
- 交付說明：System1模組/admin/static/js/run.js：推薦結果姓名下加兩行，第一行服務類型「(月嫂)」，第二行 {區域最低價}/{服務附加費}（附加費是可點的按鈕）；資料來自新 API POST /api/system1/quote/context（mod_quote/api.py）。服務類型取自所選需求單的服務項目，原本姓名欄沒有畫服務類型，這次一起加。
- 測試紀錄（2026-12-08 重寫，預期值取自定義檔）：畫面 mod_quote/tests/e2e_gap_rewrite_20261208.py 的 T013_ui_name_line_service_type_then_floor_slash_surcharge（空白資料庫重跑推薦，40 列姓名下第一行「(月嫂)」、第二行「2650/0」，2650 由 market_floor_prices.json 月嫂／國內／雲嘉南高屏／9H 讀出）通過。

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
- 測試紀錄（2026-12-08 重寫，預期值取自定義檔）：mod_quote/tests/test_gap_rewrite_20261208.py::test_T014_def_every_floor_record_found_by_its_four_keys（市場底價檔每一筆用四個鍵查回同值，null 回 None）通過；test_T014_def_context_api_uses_type_scope_region_hours_from_demand_form（國內每筆由需求單文字經 API 取出四鍵與底價）通過；test_T014_def_missing_row_is_none_not_zero_in_api 通過；畫面 T014_ui_missing_floor_shows_dash_not_zero（地區改成查無縣市，40 列底價顯示「—」不是 0，右側也不是數字）通過。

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
- 交付說明：run.js recRowHtml/segTableHtml：月嫂級別右邊新增唯一一欄，表頭「加值／報價」，title 寫單位「每日、新台幣」。
- 測試紀錄（2026-12-08 重寫，預期值取自定義檔）：畫面 mod_quote/tests/e2e_gap_rewrite_20261208.py 的 T015_ui_one_column_right_of_level_shows_personal_slash_final（依 quote_formula.json ui.level_column：月嫂級別右邊唯一一欄「加值／報價」，沒有「報價」欄；20 個可算格子右側＝定義檔底價＋個人加減價）通過。

## E3 / S3.2 / K3.2.2

### (T-015) T-016 斜線顯示兩個數
- SRS：1.1、4
- AC：格子為 `{個人加減價}/{每日最終報價}`。
- DOD：左右兩個數都能讀到。
- DOR：T-015 的欄已出現。
- 狀態：已交付
- 開始時間：2026-12-08 18:33
- 交付說明：加值／報價格子顯示 {個人加減價}/{每日最終報價}，兩個數各在自己的 span（quote-personal、quote-final），缺項名稱放在 title。E2E 證據：/workspace/cares-run-logs/grok_exec_e2e_ui_*.json（headless Chrome 在副本 admin_portal 18790 跑真實推薦，產媽 mother_38a51614f23d 高雄市鼓山區 9H 月嫂）：20 列格子符合「整數/整數」（例 150/2800），每列右側＝底價 2650＋左側；另 20 列是缺人格名單裡、月嫂池沒有個人資料的月嫂，顯示「—/—」，不顯示 0。
- 備註：原「缺個人資料的 20 位顯示『—/—』」是自訂判斷，已撤回。依據：quote_formula.json personal_missing「能算的先顯示淨和。缺項若規則要扣分，直接扣進淨和。無需扣分的該項填 0，並標「缺項」。」T-028 修正後，推薦結果列出的月嫂（含缺人格特質者）都有個人加減價，畫面不再出現「—/—」。
- 測試紀錄（2026-12-09 依定義檔複核）：T-016 專用畫面檢查（/workspace/cares-fix3-20261209/t016/e2e_t016.py，headless Chrome，副本 admin_portal 18796）5/5 通過：40 格全是 {整數}/{整數}、0 格含橫線、右側＝定義檔底價 2650＋左側、畫面與後端每一列數字一致、後端有缺項的 40 列畫面都標「缺項」。瀏覽器端到端（e2e_retry）16/16 通過。全套 pytest 142 項 141 通過（唯一沒過的是 T-031，與 T-016 無關）。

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
- 測試紀錄（2026-12-08 重寫，預期值取自定義檔）：mod_quote/tests/test_gap_rewrite_20261208.py::test_T018_def_caregiver_table_has_no_final_quote_column 通過；test_T018_def_new_connection_right_side_equals_cache_plus_case（關掉資料庫後另開新連線、再經 API 重載，右側＝底價＋淨和＋案件附加費 150）通過；畫面 T018_ui_reload_right_equals_cache_plus_saved_surcharge（新分頁重跑推薦，附加費仍是 400，20 個可算格子右側＝快取＋400、快取＝底價＋個人加減價）通過。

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
- 交付說明：run.js applySurchargeTotal(total)：每列右側＝data-base（row_base 快取）＋新附加費，只用畫面上的快取做加法。
- 測試紀錄（2026-12-08 重寫，預期值取自定義檔）：mod_quote/tests/test_gap_rewrite_20261208.py::test_T019_def_save_api_does_not_requery_floor_or_personal（存檔 API 時底價查詢、個人表、重灌入口只要被呼叫就失敗）通過；test_T019_def_batch_add_right_equals_cache_plus_new_surcharge 通過；畫面 T019_ui_save_sends_only_case_request_no_requery（存檔後 3 秒內網路只有一個 POST /api/system1/quote/case）與 T019_ui_right_side_equals_cache_plus_new_surcharge（20 個有快取的列右側＝快取＋400）通過。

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
- 測試紀錄（2026-12-08 重寫，預期值取自定義檔）：mod_quote/tests/test_gap_rewrite_20261208.py::test_T023_def_cap_value_is_400_in_definition_files、test_T023_def_four_items_multi_select_and_sum_capped（三種服務類型四項同時勾選、合併一行）、test_T023_def_below_cap_uses_actual_sum 通過；test_T023_def_cap_triggers_when_raw_sum_exceeds_400 通過：定義檔現行價目四項各 100、合計剛好 400，真實價目碰不到上限，所以用價目副本把每項調成 150 灌入，3 項 450、4 項 600 都以 400 入加總，存檔讀回也是 400。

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
- 交付說明：樓層費在選單裡是數字輸入框（層數），後台 SurchargeSelection.set_floors 算 層數×每層 100，不能當勾選。
- 測試紀錄（2026-12-08 重寫，預期值取自定義檔）：畫面 mod_quote/tests/e2e_gap_rewrite_20261208.py 的 T024_ui_floor_count_input_priced_per_floor（對話框是層數輸入框、沒有樓層費勾選框；填 2 層存檔，樓層費行＝2×每層 100，每層價取自 service_surcharges.json）通過。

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
- 交付說明：附加費未存過時 /quote/context 回 surcharge_total=0，姓名下顯示 0（按鈕），點下去打開服務附加費多選對話框；admin 靜態頁全文沒有「未輸入」。pytest test_T026 通過。
- 測試紀錄（2026-12-08 重寫，預期值取自定義檔）：畫面 mod_quote/tests/e2e_gap_rewrite_20261208.py 的 T026_ui_unsaved_shows_zero_and_click_opens_menu（空白資料庫下 40 個附加費按鈕都是 0，頁面沒有「未輸入」，點 0 打開服務附加費多選）通過。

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
- 交付說明：存附加費後同一推薦結果所有列一起改：右側全部＋新附加費，左側個人加減價不動，所有姓名下附加費一起換。
- 測試紀錄（2026-12-08 重寫，預期值取自定義檔）：畫面 mod_quote/tests/e2e_gap_rewrite_20261208.py 的 T028_ui_all_40_cells_left_side_unchanged 與 T028_ui_all_name_lines_show_new_surcharge 通過；T028_ui_all_40_cells_right_side_cache_plus_new_surcharge 失敗：40 格中 20 格右側＝快取＋400，另 20 格（缺服務人員人格特質兩區、沒有個人加減價資料的月嫂）沒有快取，右側維持「—」，不符 AC「每一列」；與 T-016、T-012 待決事項有關，產品程式未改。
- 測試紀錄（2026-12-09 依睿思指令修正重跑）：原因是個人加減價只替 caregiver_profiles.csv 的 407 位算，推薦結果另列的缺人格特質月嫂（姓名不在人格特質表）沒有快取。personal.build_caregiver_records 改為照推薦端同一來源、同一列（mod_b 缺人格特質名單，同 caregiver_id 取最後一列）補算，缺項依 quote_formula personal_missing；可顯示的 2238 位全部有快取。E2E（run_e2e_retry.sh，e2e_gap_rewrite_20261208）16/16 通過，含 T028_ui_all_40_cells_right_side_cache_plus_new_surcharge 40/40。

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
- 測試紀錄（2026-12-08 重寫，預期值取自定義檔）：mod_quote/tests/test_gap_rewrite_20261208.py::test_T030_def_threshold_items_never_become_amount_entries（12 組證照文字，入職門檻項目都沒有變成金額）通過；test_T030_def_threshold_section_kept_and_marked_not_counted 通過；test_T030_def_license_text_moves_only_missing_cert_deduction_per_keyword_map 12 組中 5 組通過、7 組失敗：程式用 personal.py 自訂的 CERT_KEYWORDS，不是定義檔 certificate_keyword_map。定義檔關鍵字「中餐丙級」「藥膳」「嬰幼兒照護」「嬰兒按摩」「cbm」「新生兒照護」「感覺統合」命中時程式仍扣 100；只寫「培訓」就被當成具備月嫂培訓；「備註」欄沒有比對。屬程式偏離，產品程式未改。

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
- 狀態：已交付
- 開始時間：2026-12-08 18:26
- 交付說明：缺證扣分：入職門檻證照類別逐類比對 相關證照名稱＋受訓單位名稱（保母證另看「是否有保母證」），至少缺一類扣一次 國內 −100／海外 −200。類別對關鍵字的對照表在 personal.CERT_KEYWORDS，是自訂判讀（已撤回）。驗證：pytest mod_quote/tests/test_e3_e4_e5.py::test_T032（缺一類、缺全部都只扣 −100；海外 −200；全具備 0）通過。
- 備註：證照類別關鍵字由睿思定義，自訂對應已撤回，目前沒有待回答的問題
- 測試紀錄（2026-12-08 依定義檔重做）：personal.py 的自編 CERT_KEYWORDS 已刪除，改為執行時讀個人加值定義檔 certificate_keyword_map（比對欄位 相關證照名稱＋受訓單位名稱＋備註、子字串不分大小寫、不再用類別名稱退路；保母證另看「是否有保母證」＝有）；T-030 十二種證照寫法 12/12 通過（重做前 5/12）；全套 91 項 89 通過、2 沒過（T-005 主鍵、T-037 配合度，與 T-032 無關）；瀏覽器端到端 16 項 15 通過（T-028 右側 20 格無快取，原有問題）。真實資料 407 位：月嫂缺證扣分 34 位改變（新增扣分 23、取消扣分 11），缺項類別 220 位改變；與定義檔逐類比對 0 位不符。狀態維持未開始，待睿思審查。
- 測試紀錄（2026-12-08 23:58 重跑，依睿思指令改已交付）：在 推薦系統程式碼_beta 執行 pytest mod_quote/tests -k "T032 or T030"，27 項全過（含 test_T032_missing_cert_once：缺一類／缺全部都只扣 −100、海外 −200、全具備為 0；T-030 十二種證照寫法對照定義檔 12/12）。全套 91 項 89 通過，沒過的 2 項與 T-032 無關：T-037 配合度測試（定義檔已刪該項）、T-005 月嫂表主鍵多一欄服務類型。定義檔寫的「人工面試通過可用工作經歷抵證照」未實作（定義檔沒寫註記欄位）。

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
- 狀態：已交付
- 開始時間：2026-12-08 18:26
- 交付說明：依個人加值定義檔（平台服務量，已定案）：讀月嫂資料「客服接案日期」的多筆接案區間，每筆天數＝迄日−起日＋1，全部加總，不扣請假或中斷；分子＝評估日前推 365 天窗口內的服務天數（跨窗口邊界的區間只算窗口內部分），分母＝365；級距 ≥50% 加 100、≥245 天加 150、≥75% 加 200，多級距同時達標只取最高一級（國內外相同）。沒有客服接案日期資料時「平台服務量」記 0、標缺項，也不因此觸發案件數扣分。
- 備註：依個人加值定義檔（已定案）：平台服務量欄位為月嫂資料的「客服接案日期」；每段接案區間天數＝迄日−起日＋1，全部加總，不扣請假或中斷；分子＝近365天服務天數，分母＝365；≥50%加100、≥245天加150、≥75%加200。
- 測試紀錄（2026-12-09 依定義檔複核）：產品程式未改；personal.py 的 parse_case_intervals、service_days_in_window 與平台服務量級距判斷已符合個人加值定義檔。新增 mod_quote/tests/test_t035_service_volume_20261209.py（預期值讀定義檔：級距、分母 365、定義檔範例 10＋5＝15 天），51 項全過：級距邊界 182→0、183→+100、244→+100、245→+150、273→+150、274→+200（國內、海外）；多筆區間加總與多級距只取最高（300 天＝+200，不是 100＋150＋200）；窗口＝[評估日−364 天, 評估日]，跨窗口起日或評估日的區間只算窗口內；重疊區間各自計算再相加；沒有資料記 0、標缺項、不觸發案件數扣分。pytest mod_quote/tests -k T035：52 項全過（含原 test_T035_no_service_hours_zero_no_extra_deduction）。全套 142 項 141 通過，沒過的 1 項是 T-005 主鍵（test_T005_def_caregiver_row_key_is_caregiver_plus_domestic_or_overseas），與 T-035 無關。定義檔沒寫評估日是哪一天，沿用程式既有慣例（eval_date 參數，未給時＝執行當天）。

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
- 測試紀錄（2026-12-09 依睿思指令修正重跑）：test_T037 依 2026-12-08 定案改寫（預期值讀定義檔：quote_formula exclusions 含配合度且與程式排除清單一致；個人加值定義檔的配合度規則留在 metric_definitions 並標「暫不計入報價」，三種服務類型加值／扣分清單都沒有配合度；配合度 0.9 與 0.1 時月嫂、托育保母國內海外淨和都不變、沒有配合度項目）。產品程式未改。pytest mod_quote/tests -k T037：1/1 通過；全套 91 項 90 通過（僅 T-005 主鍵 1 項沒過）。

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
- 測試紀錄（2026-12-08 重寫，預期值取自定義檔）：mod_quote/tests/test_gap_rewrite_20261208.py::test_T038_def_department_text_does_not_change_net（三種服務類型各把定義檔每個科系詞加進證照、受訓單位、備註，沒有科系金額，淨和只隨定義檔缺證扣分變動）3 項通過；test_T038_def_department_stays_in_threshold_section_only（科系只在入職門檻、加值與扣分沒有科系、quote_formula.json exclusions 含科系）通過。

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
- 交付說明：System1模組/admin/static/pages/run.html：在「預覽可媒合產媽」左邊加「更新表單資料」按鈕（btnRefreshForms），只有點擊才呼叫 POST /api/system1/quote/refresh-forms，沒有排程控制；這一輪沒回來前按鈕停用。實際執行 run.bat 是 T-040，box 上沒有該路徑，API 會回 503「找不到 run.bat」。註：參考資料夾裡的 run.html 原型本來就有這顆按鈕，這次是改真正的 admin 頁。
- 測試紀錄（2026-12-08 重寫，預期值取自定義檔）：mod_quote/tests/test_gap_rewrite_20261208.py::test_T039_def_button_markup_manual_only_no_schedule（靜態）通過；畫面 mod_quote/tests/e2e_gap_rewrite_20261208.py 的 T039_ui_button_text_and_left_of_preview、T039_ui_not_automatic_before_click（載入、推薦、存檔過程都沒有呼叫）、T039_ui_click_sends_one_post_and_reports_result（真的點按鈕：只送一次 POST /api/system1/quote/refresh-forms，回 503 找不到 run.bat，按鈕停用後恢復，畫面顯示失敗提示）、T039_ui_no_schedule_control 都通過。box 上沒有 run.bat，成功結束碼屬 T-040，未驗。

## E6 / S6.1 / K6.1.2

### T-040 後台執行 run.bat
- SRS：8
- AC：使用者點擊後，後台用完整路徑呼叫 `c:\CODEs\YESMA.CARES-ScraperForForm\run.bat` 重新爬取。不改 bat 裡的路徑。上游為 https://github.com/Iven00/CARES_ERPFormsLoad.git 。
- DOD：看得到結束碼是成功或失敗。
- DOR：該路徑的 run.bat 存在，且 .env 與 config.yaml 已備好。
- 狀態：已交付
- 備註：2026-12-09 睿思確認在助理電腦上跑通即算交付。後台執行路徑改為可設定（環境變數 CARES_SCRAPER_RUN_BAT > mod_quote/refresh_forms_config.json 的 run_path > 內建預設值，預設仍為 c:\CODEs\YESMA.CARES-ScraperForForm\run.bat）；檔名由爬蟲用表單名稱加時間自組；需求單與 AI 問卷下載到 System1模組/InputData。測試副本 01:40:45 點按鈕，結束碼 0，01:40:51 登入成功，七份下載全部成功、檔名完整，寄信關閉；mod_quote/tests 155/155、爬蟲單元測試 13/13 通過；路徑已改回 c 槽寫法並核對雜湊，無測試路徑殘留。使用者電腦上的正式爬蟲尚未套用。

## E6 / S6.1 / K6.1.3

### (T-040) T-043 擋住連點
- SRS：8
- AC：這一輪還沒結束時，再點「更新表單資料」不會啟動第二輪。
- DOD：本輪結束（成功或失敗）後，按鈕才可再按。
- DOR：T-040 已能啟動一輪。
- 狀態：已交付
- 開始時間：2026-12-09 02:46
- 完成時間：2026-12-09 02:46
- 備註：實作與先前實測：後台在這一輪沒結束前回 409「上一輪更新表單資料還沒結束」、不啟動第二輪；畫面在這一輪結束前停用按鈕，成功或失敗結束後恢復。測試副本 02:19:38 點按鈕（真實爬蟲，經安全包裝、寄信停用，寄信攔截 0 次），執行中再點與直接再送請求都沒有啟動第二輪（第二次請求回 409，啟動腳本只啟動 1 次），02:20:11 結束碼 0 後按鈕恢復；失敗替身 02:20:19 點按鈕，結束碼 1 後按鈕恢復。新增 mod_quote/tests/test_t043_refresh_lock_20261209.py 5 項通過；端對端 16/16、T-016 端對端 5/5、爬蟲單元測試 13/13 通過。 最終全套測試（2026-12-09 02:43–02:45，月嫂編號改為姓名＋電話＋生日三欄鍵並重建月嫂主檔、知識圖、歷史相似度後）：單元測試 167/167、爬蟲單元測試 18/18、端對端 16/16、T-016 端對端 5/5 全部通過；個人加減價重算 1025 位、6150 列，全部是三欄鍵新編號。

## E6 / S6.1 / K6.1.4

### (T-040) T-044 重爬更新 input 資料
- SRS：8
- AC：使用者點擊且這輪成功後，input 資料換成這一輪重爬的結果。
- DOD：沒有點按鈕時，這支爬蟲不改 input。不重灌區域最低價與服務附加費。
- DOR：已指定 input 資料夾；T-040 的 bat 會把匯出檔寫進該處。
- 狀態：已交付
- 開始時間：2026-12-09 02:47
- 完成時間：2026-12-09 02:47
- 備註：實作與先前實測：沒有點按鈕時沒有任何程式會跑爬蟲；更新表單資料不呼叫固定表重灌。測試副本 02:26:19 點按鈕（真實爬蟲，經安全包裝、寄信停用，寄信攔截 0 次），執行中 input 沒有變動，02:26:46 結束碼 0 後七份一次換進 input，預覽採用新的需求單與 AI 問卷；02:26:54 讓滿意度調查表故意失敗，結束碼 1，input 完全沒變，六份留在暫存。爬蟲單元測試 18/18（新增 5 項）、端對端 16/16、T-016 端對端 5/5 通過。 最終全套測試（2026-12-09 02:43–02:45，月嫂編號改為姓名＋電話＋生日三欄鍵並重建月嫂主檔、知識圖、歷史相似度後）：單元測試 167/167、爬蟲單元測試 18/18、端對端 16/16、T-016 端對端 5/5 全部通過；個人加減價重算 1025 位、6150 列，全部是三欄鍵新編號。

## E6 / S6.2 / K6.2.1

### (T-040 T-044) T-041 成功後重算個人加減價
- SRS：8
- AC：結束碼為成功才重算月嫂個人加減價。
- DOD：失敗時淨和與缺項維持跑前的值。
- DOR：T-040 能回傳結束碼；T-044 已把這次匯出寫進 input。
- 狀態：已交付
- 開始時間：2026-12-09 02:48
- 完成時間：2026-12-09 02:49
- 備註：實作與先前實測：畫面提示會寫「已重算 N 位月嫂的個人加減價」或「個人加減價維持原值」。測試副本 02:30:27 失敗替身（結束碼 1）：個人表 2050 列與 3 筆哨兵值完全不變；02:30:46 真實爬蟲（安全包裝、寄信停用，寄信攔截 0 次）02:31:12 結束碼 0，重算 1025 位、6150 列，哨兵值都換成重算結果。新增 mod_quote/tests/test_t041_t042_refresh_recompute_20261209.py 7 項通過；爬蟲單元測試 18/18、端對端 16/16、T-016 端對端 5/5 通過。 最終全套測試（2026-12-09 02:43–02:45，月嫂編號改為姓名＋電話＋生日三欄鍵並重建月嫂主檔、知識圖、歷史相似度後）：單元測試 167/167、爬蟲單元測試 18/18、端對端 16/16、T-016 端對端 5/5 全部通過；個人加減價重算 1025 位、6150 列，全部是三欄鍵新編號。 ；T-041 重算以三欄鍵新編號存個人表（月嫂、托育保母、育嬰師 × 國內、海外），02:45 重跑重算檢查通過，無舊編號殘留。

## E6 / S6.2 / K6.2.2

### (T-041) T-042 不重灌固定表、不清勾選
- SRS：8
- AC：跑完後區域最低價、服務附加費價目、案件勾選與跑前相同。
- DOD：只允許月嫂個人加減價改變。
- DOR：T-041 的重算範圍已限定在個人表。
- 狀態：已交付
- 開始時間：2026-12-09 02:50
- 完成時間：2026-12-09 02:50
- 備註：實作與先前實測：測試副本先存一筆案件勾選（大寶照顧：洗澡、餵飯，合計 200），02:32:51 真實爬蟲（安全包裝、寄信停用，寄信攔截 0 次）02:33:14 結束碼 0：區域最低價 72 列、服務附加費價目 99 列、區域對照 27 列、案件勾選 1 列的內容雜湊與跑前完全相同，案件勾選仍是洗澡、餵飯、合計 200，只有個人表改變（2050 列→6150 列重算）；失敗路徑（02:30:27，結束碼 1）連個人表也不變。test_t041_t042_refresh_recompute_20261209.py 的 T-042 測試 3 項通過；爬蟲單元測試 18/18、端對端 16/16、T-016 端對端 5/5 通過。 最終全套測試（2026-12-09 02:43–02:45，月嫂編號改為姓名＋電話＋生日三欄鍵並重建月嫂主檔、知識圖、歷史相似度後）：單元測試 167/167、爬蟲單元測試 18/18、端對端 16/16、T-016 端對端 5/5 全部通過；個人加減價重算 1025 位、6150 列，全部是三欄鍵新編號。

Ticket 總數：44。E1 有 3、E2 有 9、E3 有 7、E4 有 9、E5 有 10、E6 有 6。

