#!/usr/bin/env python3
"""assert_sim48.py <sandbox> <dryrun.log> <run.log>：驗證 48 張重拆分模擬的結果（lint 報告、dry-run、受容量限制的實跑）。"""
import json, re, sys, os, datetime, collections
sb, dry, run = sys.argv[1:4]
fails = []; oks = []
def chk(name, cond, detail=''):
    (oks if cond else fails).append(name + ('' if cond else '  -> ' + str(detail)))
rep = json.load(open(os.path.join(sb, 'report.json'), encoding='utf-8'))
S = rep['summary']; T = {t['id']: t for t in rep['tickets']}
DISC = {'T-012', 'T-013', 'T-035', 'T-038', 'T-042'}
NONOBS = {'T-003', 'T-004', 'T-015', 'T-017', 'T-020A', 'T-020B', 'T-022', 'T-023', 'T-024', 'T-025', 'T-026B', 'T-031', 'T-033A', 'T-033B', 'T-036', 'T-044'}
chk('48 張票', S['total'] == 48, S['total'])
chk('refused=0（填好的票全部通過規則，沒有 L/G 錯誤）', S['refused'] == 0, [t for t in T.values() if t['verdict'] == 'REFUSED'])
chk('held=21（5 待討論 H01 + 16 非可觀察 H02）', S['held'] == 21, S['held'])
chk('pass=27', S['ready'] == 27, S['ready'])
chk('H01 恰為 5 張待討論票', {i for i, t in T.items() if 'H01' in t['codes']} == DISC)
chk('H02 恰為 16 張 ⚠ 票', {i for i, t in T.items() if 'H02' in t['codes']} == NONOBS, {i for i, t in T.items() if 'H02' in t['codes']} ^ NONOBS)
chk('只出現 H01/H02 原因碼（無 G/L 碼）', set(S['codes']) <= {'H01', 'H02'}, S['codes'])
chk('沒有 G02 循環、沒有 G01/G03/G04/G05', not any(c.startswith('G') for c in S['codes']))
chk('T-010A、T-010B 被接受（後綴票號 OK）', T['T-010A']['verdict'] == 'READY' and T['T-010B']['verdict'] == 'READY')
chk('T-021 前置 = T-020A + T-020B', T['T-021']['upstream'] == ['T-020A', 'T-020B'], T['T-021']['upstream'])
meta = json.load(open(os.path.join(sb, 'ticket_meta.json'), encoding='utf-8'))['tickets']
chk('T-021 meta.upstream 鍵 = {T-020A,T-020B}', set(meta['T-021']['upstream']) == {'T-020A', 'T-020B'})
chk('T-021 被擋原因指向 T-020A/T-020B', {b.split('[')[0] for b in T['T-021']['blocked_by']} == {'T-020A', 'T-020B'}, T['T-021']['blocked_by'])
chk('每張 H01 有具體問題文字', all('？' in ' '.join(T[i]['reasons']) for i in DISC))
# dry-run
d = open(dry, encoding='utf-8', errors='replace').read()
planned = re.findall(r'DRYRUN would dispatch (T-\w+)', d)
chk('dry-run 計畫 ≤5 張（容量）', 0 < len(planned) <= 5, planned)
chk('dry-run 沒有排入任何 HELD 票', not (set(planned) & (DISC | NONOBS)), set(planned) & (DISC | NONOBS))
chk('dry-run 對每張 HELD 票印出原因碼', all(re.search(r'HELD %s[^\[\n]*\[(H01|H02)\]' % i, d) for i in DISC | NONOBS))
chk('dry-run 有容量等待訊息', '容量已滿 (5) [dry-run]' in d)
# 實跑
r = open(run, encoding='utf-8', errors='replace').read()
att = [json.load(open(os.path.join(sb, 'dispatch_state', 'attempts', f), encoding='utf-8')) for f in os.listdir(os.path.join(sb, 'dispatch_state', 'attempts')) if f.endswith('.json')]
iv = []
for a in att:
    if a['created'] and a['finished']:   # 以保留槽位(created)到結束(finished)為佔用區間；started 只有秒精度會讓重疊誤判
        iv.append((datetime.datetime.fromisoformat(a['created']).replace(tzinfo=None), 1)); iv.append((datetime.datetime.fromisoformat(a['finished']).replace(tzinfo=None), -1))
cur = mx = 0
for t, dlt in sorted(iv, key=lambda x: (x[0], x[1])):
    cur += dlt; mx = max(mx, cur)
chk('實跑最大並行 ≤5（槽位占用區間）', 0 < mx <= 5, mx)
byslot = collections.defaultdict(list)
for a in att: byslot[a['slot']].append((a['created'], a['finished']))
chk('同一槽位的占用區間沒有重疊', all(sorted(v)[i][1] <= sorted(v)[i + 1][0] for v in byslot.values() for i in range(len(v) - 1)))
chk('只用到設定檔的 5 個槽位', set(byslot) <= {'W1', 'W2', 'W3', 'W4', 'W5'}, set(byslot))
chk('實跑確實撞到容量上限（出現「容量已滿 (5)」）', len(re.findall(r'WAIT T-\w+: 容量已滿 \(5\)', r)) > 0)
txt = open(os.path.join(sb, 'tickets.md'), encoding='utf-8').read().replace('\r', '')
st = {}
for m in re.finditer(r'^### (?:\([^)]*\) )?(T-\w+) .*?\n((?:(?!^##).*\n)*)', txt, re.M):
    st[m.group(1)] = dict(re.findall(r'^- (狀態|開始時間|結束時間|嘗試)：(.*)$', m.group(2), re.M))
exp = {i for i, t in T.items() if t['verdict'] == 'READY' and not t['blocked_by']}
deliv = {i for i, v in st.items() if v.get('狀態') == '已交付'}
chk('已交付集合 = 預期（READY 且整條上游鏈都 READY）= %d 張' % len(exp), deliv == exp, (deliv ^ exp))
untouched = {i for i, v in st.items() if v.get('狀態') == '未開始'}
chk('所有 HELD 票沒被派（仍未開始，T-013 仍是原本的執行中）', (DISC | NONOBS) - {'T-013'} <= untouched and st['T-013']['狀態'] == '執行中' and st['T-013']['開始時間'] == '2026-12-08 12:56', {i: st[i]['狀態'] for i in DISC | NONOBS if st[i]['狀態'] != '未開始'})
chk('READY 但上游被擋的 8 張沒開始', {i for i, t in T.items() if t['verdict'] == 'READY' and t['blocked_by']} <= untouched)
chk('已交付的票都有 嘗試／開始時間／結束時間', all(all(k in st[i] and st[i][k] for k in ('嘗試', '開始時間', '結束時間')) for i in deliv))
chk('T-021 與其前置 T-020A/B 都沒被派', st['T-021']['狀態'] == '未開始' and st['T-020A']['狀態'] == '未開始' and st['T-020B']['狀態'] == '未開始')
chk('實跑 log 沒有 FATAL', 'FATAL' not in r)
chk('實跑以 IDLE 結束', re.search(r'IDLE 無執行中', r) is not None)
print('mx_concurrency=%d expected_delivered=%d delivered=%d held=%d untouched=%d' % (mx, len(exp), len(deliv), S['held'], len(untouched)))
for o in oks: print('PASS ', o)
for f in fails: print('FAIL ', f)
print('sim48: %d passed, %d failed' % (len(oks), len(fails)))
sys.exit(1 if fails else 0)
