#!/usr/bin/env python3
"""assert_legacy.py <simulation_output.txt>：舊 A/B 模擬的負向測試仍要通過（多功能、缺範圍、循環、範圍互斥、worker 失敗、容量 5）。"""
import re, sys
t = open(sys.argv[1], encoding='utf-8', errors='replace').read()
fails = []; oks = []
def chk(n, c):
    (oks if c else fails).append(n)
chk('T-S05 多功能被拒 L04', re.search(r'REFUSED T-S05 \[L04\]', t) is not None)
chk('T-S06 缺範圍被拒 L01', re.search(r'REFUSED T-S06 \[L01\]', t) is not None)
chk('T-S07/T-S08 循環被拒 G02', len(re.findall(r'REFUSED T-S0[78] \[G02\]', t)) >= 2)
chk('T-S09 範圍與 T-S01 互斥被擋 P5', 'P5 範圍 sim/a.txt 與執行中的 T-S01' in t)
chk('T-S03 worker 失敗 → 錯誤', re.search(r'STATUS T-S03 執行中 -> 錯誤 \(結束碼 1', t) is not None)
chk('T-S04 因 T-S03 失敗而未開始（Run A 最後剩 5 張）', 'IDLE 無執行中、無可派 (剩 5 張未開始' in t and not re.search(r'STATUS T-S04 未開始 -> 執行中', t))
chk('T-S01、T-S02、T-S09 交付', all(re.search(r'STATUS %s 執行中 -> 已交付' % i, t) for i in ('T-S01', 'T-S02', 'T-S09')))
chk('Run B：5 張同時開始、T-B6/T-B7 等容量', all(re.search(r'STATUS T-B%d 未開始 -> 執行中' % i, t) for i in range(1, 8)) and 'WAIT T-B6: 容量已滿 (5)' in t and 'WAIT T-B7: 容量已滿 (5)' in t)
chk('Run B：-Accept 後 T-B1 已交付、其餘待驗收不是 orphan', re.search(r'STATUS T-B1 執行中 -> 已交付 \(人工 -Accept\)', t) is not None and 'ORPHAN_RUNNING' not in t)
chk('沒有 FATAL', 'FATAL' not in t)
for o in oks: print('PASS ', o)
for f in fails: print('FAIL ', f)
print('legacy A/B: %d passed, %d failed' % (len(oks), len(fails)))
sys.exit(1 if fails else 0)
