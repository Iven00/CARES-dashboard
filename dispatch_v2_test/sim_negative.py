#!/usr/bin/env python3
"""sim_negative.py — 負向測試：在 48 張模擬輸入的複本上各改壞一處，確認 dispatch_v2 用正確原因碼擋下（不派工）。
需要環境變數 PW（pwsh 路徑）。沙箱在 /workspace/cares-sim/N，不碰任何正式檔。"""
import json, os, re, shutil, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__)); NEW = os.path.dirname(HERE)
PW = os.environ.get('PW', 'pwsh'); SIM = os.environ.get('SIM', '/workspace/cares-sim'); N = SIM + '/N'
fails = []; oks = []
def chk(name, cond, detail=''):
    (oks if cond else fails).append(name + ('' if cond else '  -> ' + str(detail)))
def fresh():
    shutil.rmtree(N, ignore_errors=True); os.makedirs(N + '/ws')
    shutil.copy(HERE + '/sim48_tickets.md', N + '/tickets.md'); shutil.copy(HERE + '/sim48_meta.json', N + '/ticket_meta.json')
    c = json.load(open(NEW + '/dispatch_config.json', encoding='utf-8')); c['workspace'] = N + '/ws'
    c['worker'] = {'command': '{host}', 'args': ['-NoProfile', '-File', HERE + '/stub_worker.ps1', '--workspace', '{cwd}'], 'model': '', 'require_api_key': False}
    json.dump(c, open(N + '/config.json', 'w', encoding='utf-8'), ensure_ascii=False, indent=2)
def run(*extra, cfg=None):
    cmd = [PW, '-NoProfile', '-File', NEW + '/dispatch_v2.ps1', '-Root', N, '-Config', cfg or (N + '/config.json')] + list(extra)
    p = subprocess.run(cmd, capture_output=True, text=True, encoding='utf-8', errors='replace')
    return p.returncode, p.stdout + p.stderr
def lint():
    rc, out = run('-Lint', '-Report', N + '/r.json')
    rep = json.load(open(N + '/r.json', encoding='utf-8')) if os.path.exists(N + '/r.json') else None
    return rc, out, ({t['id']: t for t in rep['tickets']} if rep else {}), rep
def meta_edit(fn):
    m = json.load(open(N + '/ticket_meta.json', encoding='utf-8')); fn(m['tickets']); json.dump(m, open(N + '/ticket_meta.json', 'w', encoding='utf-8'), ensure_ascii=False, indent=2)
def tix_edit(fn):
    t = open(N + '/tickets.md', 'rb').read().decode('utf-8'); open(N + '/tickets.md', 'wb').write(fn(t).encode('utf-8'))
def case(name, code, tid, mm=None, tt=None, verdict='REFUSED'):
    fresh()
    if mm: meta_edit(mm)
    if tt: tix_edit(tt)
    rc, out, T, rep = lint()
    v = T.get(tid, {})
    chk('%s → %s %s [%s]' % (name, tid, verdict, code), v.get('verdict') == verdict and code in v.get('codes', []), (v.get('verdict'), v.get('codes'), v.get('reasons')))
    return T, out
# 基準
fresh(); rc, out, T, rep = lint()
chk('基準：48 票、refused=0、結束碼 0', rc == 0 and rep['summary']['total'] == 48 and rep['summary']['refused'] == 0, (rc, rep and rep['summary']))
# 缺範圍／排除範圍／占位
case('缺允許範圍(空陣列)', 'L01', 'T-006', mm=lambda m: m['T-006'].__setitem__('allowed_scope', []))
case('缺排除範圍(空陣列)', 'L01', 'T-006', mm=lambda m: m['T-006'].__setitem__('excluded_scope', []))
case('排除範圍只有空字串', 'L01', 'T-006', mm=lambda m: m['T-006'].__setitem__('excluded_scope', ['  ']))
case('缺排除範圍欄位', 'L01', 'T-006', mm=lambda m: m['T-006'].pop('excluded_scope'))
case('允許範圍是占位值 TBD', 'L01', 'T-006', mm=lambda m: m['T-006'].__setitem__('allowed_scope', ['TBD']))
case('允許範圍寫上游未定義', 'L01', 'T-006', mm=lambda m: m['T-006'].__setitem__('allowed_scope', ['上游未定義']))
# 多功能／多父 Task／多 Owner（由 meta 欄位決定）
case('features 有 2 個', 'L04', 'T-006', mm=lambda m: m['T-006'].__setitem__('features', ['灌價', '爬蟲']))
case('features 空', 'L04', 'T-006', mm=lambda m: m['T-006'].__setitem__('features', []))
case('兩個父 Task(字串)', 'L06', 'T-006', mm=lambda m: m['T-006'].__setitem__('parent_task', 'K2.2.1, K2.2.2'))
case('兩個父 Task(陣列)', 'L06', 'T-006', mm=lambda m: m['T-006'].__setitem__('parent_task', ['K2.2.1', 'K2.2.2']))
case('父 Task 與 tickets.md 區段不符', 'L06', 'T-006', mm=lambda m: m['T-006'].__setitem__('parent_task', 'K9.9.9'))
case('父 Task 格式不合法', 'L06', 'T-006', mm=lambda m: m['T-006'].__setitem__('parent_task', 'task-1'))
case('兩個 Owner', 'L06', 'T-006', mm=lambda m: m['T-006'].__setitem__('owner', 'A、B'))
case('Owner 是陣列', 'L06', 'T-006', mm=lambda m: m['T-006'].__setitem__('owner', ['A', 'B']))
case('缺 Owner', 'L01', 'T-006', mm=lambda m: m['T-006'].__setitem__('owner', ''))
case('缺 version', 'L01', 'T-006', mm=lambda m: m['T-006'].pop('version'))
case('meta 沒有這張票', 'L01', 'T-006', mm=lambda m: m.pop('T-006'))
# 缺 DoR/DoD、狀態
case('缺 DoD', 'L01', 'T-006', tt=lambda t: re.sub(r'- DOD：[^\r\n]*\r\n(?=- DOR：[^\r\n]*\r\n- 狀態：未開始\r\n\r\n## E2 / S2.2 / K2.2.2)', '', t, count=1))
case('缺 DoR', 'L01', 'T-006', tt=lambda t: re.sub(r'- DOR：JSON 的 floor_prices[^\r\n]*\r\n', '', t, count=1))
case('狀態值不合法', 'L10', 'T-006', tt=lambda t: t.replace('### T-006 灌入區域最低價\r\n- SRS：2.1、2.2\r\n- AC：月嫂、北北基、9H 為 2800，24H 為 3800。\r\n- DOD：列數與 market_floor_prices.json 的 records 相同。\r\n- DOR：JSON 的 floor_prices 與 records 可讀。\r\n- 狀態：未開始', '### T-006 灌入區域最低價\r\n- SRS：2.1、2.2\r\n- AC：月嫂、北北基、9H 為 2800，24H 為 3800。\r\n- DOD：列數與 market_floor_prices.json 的 records 相同。\r\n- DOR：JSON 的 floor_prices 與 records 可讀。\r\n- 狀態：進行中') if '### T-006 灌入區域最低價' in t else t)
# 前置：懸空／循環／自我依賴／重複／格式
case('前置票號不存在', 'G01', 'T-008', tt=lambda t: t.replace('(T-007) T-008', '(T-099) T-008'))
case('前置迴圈 T-001↔T-002', 'G02', 'T-001', tt=lambda t: t.replace('### T-001 ', '### (T-002) T-001 '))
case('自我依賴', 'G03', 'T-008', tt=lambda t: t.replace('(T-007) T-008', '(T-008) T-008'))
case('票號重複', 'G04', 'T-006', tt=lambda t: t.replace('### T-007 ', '### T-006 '))
case('小寫後綴票號 T-010a', 'G05', 'T-010a', tt=lambda t: t.replace('T-010A ', 'T-010a ', 1))
case('前置括號沒有有效票號', 'G06', 'T-008', tt=lambda t: t.replace('(T-007) T-008', '(abc) T-008'))
# meta 與前置一致、產物與證據
case('meta 上游多出 tickets.md 沒有的', 'L11', 'T-006', mm=lambda m: m['T-006'].__setitem__('upstream', {'T-001': {'artifact': 'x', 'evidence': 'y'}}))
case('上游缺證據來源', 'L02', 'T-008', mm=lambda m: m['T-008']['upstream']['T-007'].__setitem__('evidence', ''))
case('上游缺產物', 'L02', 'T-008', mm=lambda m: m['T-008']['upstream']['T-007'].__setitem__('artifact', ''))
# 非可觀察前置／待討論
case('前置條件標非可觀察 → HELD H02', 'H02', 'T-006', verdict='HELD', mm=lambda m: m['T-006']['dor_conditions'][0].update(observable=False, kind='knowledge', ref='', verify=''))
case('可觀察條件缺驗證來源 verify', 'L09', 'T-006', mm=lambda m: m['T-006']['dor_conditions'][0].update(verify=''))
case('知識型條件不可標可觀察', 'L09', 'T-006', mm=lambda m: m['T-006']['dor_conditions'][0].update(kind='knowledge'))
case('票型條件指向不在前置的票', 'L09', 'T-008', mm=lambda m: m['T-008']['dor_conditions'][0].update(ref='T-001'))
case('缺 dor_conditions (F-0.5)', 'L13', 'T-006', mm=lambda m: m['T-006'].pop('dor_conditions'))
case('hold 沒寫問題', 'L01', 'T-012', mm=lambda m: m['T-012']['hold'].update(question=''))
case('待討論票 → HELD H01', 'H01', 'T-012', verdict='HELD')
# 型別與路徑
case('allowed_paths 含 ..', 'L03', 'T-006', mm=lambda m: m['T-006'].__setitem__('allowed_paths', ['../x']))
case('allowed_paths 絕對路徑', 'L03', 'T-006', mm=lambda m: m['T-006'].__setitem__('allowed_paths', ['/etc/passwd']))
case('允許與排除路徑重疊', 'L12', 'T-006', mm=lambda m: m['T-006'].update(excluded_paths=['sim48']))
case('upstream 不是物件', 'L08', 'T-008', mm=lambda m: m['T-008'].__setitem__('upstream', []))
case('dor_conditions 元素格式錯', 'L09', 'T-006', mm=lambda m: m['T-006'].__setitem__('dor_conditions', [{'text': 'x'}]))
T, out = case('features 給字串 → 容忍但警告 W07', 'W07', 'T-006', mm=lambda m: m['T-006'].__setitem__('features', '灌價'), verdict='READY') if False else (None, None)
fresh(); meta_edit(lambda m: m['T-006'].__setitem__('features', '灌價')); rc, out, T, rep = lint()
chk('features 給字串 → 仍 READY，但有 W07 警告', T['T-006']['verdict'] == 'READY' and any(w.startswith('W07') for w in T['T-006']['warns']), T['T-006'])
fresh(); meta_edit(lambda m: m['T-006'].__setitem__('typo_field', 1)); rc, out, T, rep = lint()
chk('meta 未知欄位 → 警告 W08，不擋', T['T-006']['verdict'] == 'READY' and any(w.startswith('W08') for w in T['T-006']['warns']))
# 啟發式已降級：標題有連接詞、AC 多子句也不擋（T-029 標題含「與」）
fresh(); rc, out, T, rep = lint()
chk('啟發式降級：T-029/T-031/T-033A（標題含連接詞）仍 READY 或僅被 H 碼擋，沒有 L05', all('L05' not in T[i]['codes'] for i in T) and T['T-029']['verdict'] == 'READY')
# 致命錯誤：結束碼 2、不改檔
fresh(); open(N + '/ticket_meta.json', 'w', encoding='utf-8').write(open(HERE + '/sim48_meta.json', encoding='utf-8').read()[:5000])
before = open(N + '/ticket_meta.json', 'rb').read(); tb = open(N + '/tickets.md', 'rb').read()
rc, out = run('-Lint'); chk('meta 截斷(損毀) → FATAL E03、結束碼 2', rc == 2 and 'FATAL E03' in out, (rc, out[:200]))
rc, out = run('-Convert'); chk('meta 損毀時 -Convert 拒絕覆寫(E03)且檔案不變', rc == 2 and 'FATAL E03' in out and open(N + '/ticket_meta.json', 'rb').read() == before)
rc, out = run('-DryRun'); chk('meta 損毀時 -DryRun 也 E03，tickets.md 不變', rc == 2 and 'FATAL E03' in out and open(N + '/tickets.md', 'rb').read() == tb)
fresh(); open(N + '/ticket_meta.json', 'w').write('[1,2]'); rc, out = run('-Lint'); chk('meta 最上層是陣列 → E03', rc == 2 and 'FATAL E03' in out)
fresh(); open(N + '/ticket_meta.json', 'w').write(''); rc, out = run('-Lint'); chk('meta 是空檔 → E03', rc == 2 and 'FATAL E03' in out)
fresh(); os.remove(N + '/tickets.md'); rc, out = run('-Lint'); chk('找不到 tickets.md → FATAL E02', rc == 2 and 'FATAL E02' in out, out[:200])
fresh(); open(N + '/tickets.md', 'w').write('   \n'); rc, out = run('-Lint'); chk('tickets.md 是空的 → E02', rc == 2 and 'FATAL E02' in out)
fresh(); rc, out = run('-Lint', cfg=N + '/nope.json'); chk('找不到設定檔 → FATAL E01', rc == 2 and 'FATAL E01' in out)
fresh(); open(N + '/bad.json', 'w').write('{"capacity": '); rc, out = run('-Lint', cfg=N + '/bad.json'); chk('設定檔損毀 → E01', rc == 2 and 'FATAL E01' in out)
fresh(); c = json.load(open(N + '/config.json', encoding='utf-8')); c['capacity'] = 0; json.dump(c, open(N + '/bad2.json', 'w', encoding='utf-8')); rc, out = run('-Lint', cfg=N + '/bad2.json'); chk('capacity=0 → E04', rc == 2 and 'FATAL E04' in out)
fresh(); c['capacity'] = 5; c['workers'][1]['id'] = 'W1'; json.dump(c, open(N + '/bad3.json', 'w', encoding='utf-8')); rc, out = run('-Lint', cfg=N + '/bad3.json'); chk('worker id 重複 → E04', rc == 2 and 'FATAL E04' in out)
fresh(); rc, out = run('-Accept', 'T-001'); chk('-Accept 沒有待驗收嘗試 → E06（不是堆疊）', rc == 2 and 'FATAL E06' in out, out[:200])
fresh(); rc, out = run('-Accept', 'T-999'); chk('-Accept 不存在的票 → E06', rc == 2 and 'FATAL E06' in out)
fresh(); rc, out = run('-DryRun', '-Only', 'T-010'); chk('-Only 拼錯/拆分前的票號會警告', 'WARN -Only' in out)
fresh(); rc, out = run('-Lint', '-Strict'); chk('-Lint -Strict 有 HELD → 結束碼 1', rc == 1, rc)
# 半寫／殘留：暫存檔清除、損毀的嘗試紀錄隔離，仍能派工
fresh(); c = json.load(open(N + '/config.json', encoding='utf-8')); c['auto_deliver_on_evidence'] = True; json.dump(c, open(N + '/config.json', 'w', encoding='utf-8'))
for f in ['quote_formula.json']: open(N + '/ws/' + f, 'w').write('stub')
os.makedirs(N + '/dispatch_state/attempts'); open(N + '/dispatch_state/attempts/ATT-garbage.json', 'w').write('{"attempt_id": "ATT-gar')
open(N + '/tickets.md.tmp.999', 'w').write('半寫的殘留'); open(N + '/ticket_meta.json.tmp', 'w').write('{'); old = time.time() - 120
os.utime(N + '/tickets.md.tmp.999', (old, old)); os.utime(N + '/ticket_meta.json.tmp', (old, old))
env = dict(os.environ, STUB_SLEEP='1')
p = subprocess.run([PW, '-NoProfile', '-File', NEW + '/dispatch_v2.ps1', '-Root', N, '-Config', N + '/config.json', '-Only', 'T-001', '-UntilIdle', '-IntervalSec', '1'], capture_output=True, text=True, encoding='utf-8', errors='replace', env=env)
o = p.stdout
chk('殘留暫存檔被清掉', not os.path.exists(N + '/tickets.md.tmp.999') and not os.path.exists(N + '/ticket_meta.json.tmp') and o.count('CLEAN') == 2, o[:300])
chk('損毀的嘗試紀錄被隔離(.corrupt)並警告 W15', os.path.exists(N + '/dispatch_state/attempts/ATT-garbage.json.corrupt') and 'W15' in o)
chk('在這些殘留下仍正常派工並交付 T-001', re.search(r'STATUS T-001 執行中 -> 已交付', o) is not None and p.returncode == 0, o[-300:])
chk('寫入後 tickets.md 仍是 48 張票（無截斷）', open(N + '/tickets.md', encoding='utf-8').read().count('\n### ') + 1 >= 48 and len(re.findall(r'(?m)^### ', open(N + '/tickets.md', encoding='utf-8').read())) == 48)
chk('寫入前備份存在', os.path.exists(N + '/dispatch_state/backup/tickets.md.bak'))
for o_ in oks: print('PASS ', o_)
for f in fails: print('FAIL ', f)
print('negative: %d passed, %d failed' % (len(oks), len(fails)))
sys.exit(1 if fails else 0)
