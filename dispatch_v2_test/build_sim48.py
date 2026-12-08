#!/usr/bin/env python3
"""build_sim48.py — 由重拆分提案產生 48 張票的模擬輸入（tickets.md 副本 + ticket_meta.json，schema F-0.5）。
只輸出到 --out 目錄，不改任何來源檔。程式只做機械轉換；拆分判斷已在 proposal.md（由模型＋睿思確認）。
用法：build_sim48.py [--proposal P] [--tickets T] [--draft D] [--out DIR]"""
import re, json, argparse, os, sys
ap = argparse.ArgumentParser()
ap.add_argument('--proposal', default='/workspace/cares-resplit/proposal.md')
ap.add_argument('--tickets', default='/workspace/cares-b77/market/tickets.md')
ap.add_argument('--draft', default='/workspace/cares-ticket-scope-draft.md')
ap.add_argument('--out', default=os.path.join(os.path.dirname(os.path.abspath(__file__))))
a = ap.parse_args()
OWNER = 'Cursor worker pool'   # 模擬假設：睿思尚未回答 Q10（Owner 欄）。正式使用前必須由人填。
SPLIT = {'T-010': ('T-010A', 'T-010B'), 'T-020': ('T-020A', 'T-020B'), 'T-026': ('T-026A', 'T-026B'), 'T-033': ('T-033A', 'T-033B')}
DISC = ['T-012', 'T-013', 'T-035', 'T-038', 'T-042']
# --- 解析 proposal 的自動拆分表與待討論表 ---
prop = open(a.proposal, encoding='utf-8').read().split('\n')
rows = {}; disc_q = {}
sec = ''
for ln in prop:
    if ln.startswith('## '): sec = ln
    if not ln.startswith('| T-'): continue
    c = [x.strip() for x in ln.strip().strip('|').split('|')]
    if sec.startswith('## 2.'):
        rows[c[2]] = dict(orig=c[0], act=c[1], scope=c[3], preq=c[4], basis=c[5] if len(c) > 5 else '')
    elif sec.startswith('## 3.'):
        disc_q[c[0]] = dict(why=c[1], question=c[2])
# --- 解析原 tickets.md ---
raw = open(a.tickets, 'rb').read().decode('utf-8')
lines = raw.split('\r\n') if '\r\n' in raw else raw.split('\n')
orig = {}  # id -> dict(block lines, K, upstream, fields)
section = ''; cur = None
for ln in lines:
    if ln.startswith('## '): section = ln; cur = None; continue
    m = re.match(r'^###\s+(?:\(([^)]+)\)\s+)?(T-[0-9A-Za-z]+)\s+(.+)$', ln)
    if m:
        k = re.search(r'K\d+(?:\.\d+)+', section)
        cur = dict(id=m.group(2), title=m.group(3).strip(), up=re.findall(r'T-[0-9A-Za-z]+', m.group(1) or ''), K=k.group(0) if k else '', section=section, body=[], F={})
        orig[cur['id']] = cur; continue
    if cur is not None:
        cur['body'].append(ln)
        f = re.match(r'^- (SRS|AC|DOD|DOR|狀態|開始時間)：(.*)$', ln)
        if f: cur['F'][f.group(1)] = f.group(2).strip()
assert len(orig) == 44, len(orig)
# --- 草稿範圍（討論票沿用原內容） ---
draft = {}
for ln in open(a.draft, encoding='utf-8'):
    c = [x.strip() for x in ln.strip().strip('|').split('|')]
    if len(c) >= 3 and re.match(r'^T-\d{3}$', c[0]): draft[c[0]] = c[1]
# --- 8 張拆分票的 AC / DoD / DoR / 標題（機械切分原票文字；待人工複核） ---
SP = {
 'T-010A': dict(t='固定表與爬蟲分開重灌：只更新 input', AC='呼叫更新表單資料只更新 input，不會覆蓋底價與價目。', DOD='以本票 AC 為準（原票 DoD「重灌固定表有另一個入口」歸 T-010B）。', DOR='T-006 與 T-009 已灌過一次。'),
 'T-010B': dict(t='固定表與爬蟲分開重灌：固定表單獨重灌入口', AC='重灌固定表有另一個入口，不綁在爬蟲成功之後。', DOD='重灌固定表有另一個入口。', DOR='T-006 與 T-009 已灌過一次。'),
 'T-020A': dict(t='選單依案件過濾：依服務類型', AC='月嫂案件不出現育嬰師專屬項。', DOD='選到的金額與價目表該列相同。', DOR='T-009 價目已入庫，案件已知服務類型。'),
 'T-020B': dict(t='選單依案件過濾：依國內或海外', AC='國內案件用國內金額。', DOD='選到的金額與價目表該列相同。', DOR='T-009 價目已入庫，案件已知國內或海外。'),
 'T-026A': dict(t='未勾選顯示 0：顯示', AC='未存過勾選時顯示 0。', DOD='畫面上沒有「未輸入」。', DOR='姓名下的附加費位置已由 T-013 留出。'),
 'T-026B': dict(t='未勾選顯示 0：點 0 開選單', AC='點 0 會打開選單。', DOD='以本票 AC 為準（原票 DoD「畫面上沒有未輸入」歸 T-026A）。', DOR='T-026A 已把 0 顯示在畫面上。'),
 'T-033A': dict(t='組出缺項標記：要扣分的缺項', AC='要扣分的缺項進入淨和並標「缺項」。', DOD='以本票 AC 為準（原票 DoD「金額為 0 的缺項仍列出名稱」歸 T-033B）。', DOR='各計分項已能分辨「算得出」與「缺資料」。'),
 'T-033B': dict(t='組出缺項標記：不用扣分的缺項', AC='不用扣的填 0 並標「缺項」。', DOD='金額為 0 的缺項仍列出名稱。', DOR='各計分項已能分辨「算得出」與「缺資料」。'),
}
# --- 組出 48 張票的資料 ---
T = {}   # id -> dict
order = []
def add(i, **kw): T[i] = kw; order.append(i)
for oid in sorted(orig):
    o = orig[oid]
    if oid in SPLIT:
        for nid in SPLIT[oid]:
            r = rows[nid]; sc, ex = r['scope'].split('｜排除：')
            ids = re.match(r'^((?:T-[0-9A-Z]+(?:、)?)+)：', r['preq'])
            up = re.findall(r'T-[0-9A-Z]+', ids.group(1)) if ids else []
            add(nid, K=o['K'], section=o['section'], title=SP[nid]['t'], SRS=o['F']['SRS'], AC=SP[nid]['AC'], DOD=SP[nid]['DOD'], DOR=SP[nid]['DOR'],
                up=up, scope=sc.strip(), excl=[x.strip() for x in ex.split('；') if x.strip()], preq=r['preq'], split_from=oid, status='未開始', raw=None)
        continue
    if oid in DISC:
        add(oid, K=o['K'], section=o['section'], title=o['title'], SRS=o['F']['SRS'], AC=o['F']['AC'], DOD=o['F']['DOD'], DOR=o['F']['DOR'], up=o['up'],
            scope=draft[oid], excl=['上游未定義'], preq='', status=o['F'].get('狀態', '未開始'), raw=o, hold=disc_q[oid])
        continue
    r = rows[oid]
    up = o['up']
    dor = o['F']['DOR']
    if oid == 'T-021': up = ['T-020A', 'T-020B']; dor = dor.replace('T-020 的選單', 'T-020A、T-020B 的選單')   # T-020 已拆，前置同步更新（proposal §2 T-021）
    add(oid, K=o['K'], section=o['section'], title=o['title'], SRS=o['F']['SRS'], AC=o['F']['AC'], DOD=o['F']['DOD'], DOR=dor, up=up,
        scope=r['scope'], excl=['上游未定義'], preq=r['preq'], status='未開始', raw=o)
    # 提案前置與票面括號前置要一致
    pids = re.match(r'^((?:T-[0-9A-Z]+(?:、)?)+)：', r['preq'])
    pu = re.findall(r'T-[0-9A-Z]+', pids.group(1)) if pids else []
    if sorted(pu) != sorted(up): print('WARN 前置不一致', oid, pu, up, file=sys.stderr)
assert len(T) == 48, len(T)
for i, t in T.items():
    for u in t['up']: assert u in T, (i, u)
# --- 前置條件（DoR 逐條，標可觀察與否；⚠ 取自 proposal）---
def conds(i, t):
    p = t['preq']; out = []
    if not p: # 討論票：沿用原 DoR 文字當一條觀察條件，不判斷
        for u in t['up']: out.append(dict(text='上游 %s 已交付' % u, kind='ticket', ref=u, observable=True, verify='上游 %s 的 artifact 與 evidence（meta.upstream）' % u))
        out.append(dict(text=t['DOR'], kind='observation', ref=t['DOR'], observable=True, verify='DoR 原文；本票已列待討論，不派工'))
        return out
    m = re.match(r'^((?:T-[0-9A-Z]+(?:、)?)+)：(.*)$', p)
    if m:
        ids = re.findall(r'T-[0-9A-Z]+', m.group(1)); body = m.group(2)
        before, _, after = body.partition('⚠')
        before = re.sub(r'[；\s]*另\s*$', '', before).strip('；。 ')
        for u in ids: out.append(dict(text='上游 %s 已交付（DoR：%s）' % (u, before), kind='ticket', ref=u, observable=True, verify='上游 %s 的 artifact 與 evidence（meta.upstream）' % u))
        if after: out.append(dict(text=after.strip('；。 '), kind='knowledge', ref='', observable=False, verify=''))
        return out
    m = re.match(r'^無票前置；外部條件：(.*)$', p)
    if m:
        body = re.sub(r'（是否補 T-004/T-005 見 Q8）', '', m.group(1)).strip()
        before, _, after = body.partition('⚠')
        before = before.replace('`', '').strip('。 ')
        if after: out.append(dict(text=before + '（' + after.strip('；。 ') + '）', kind='knowledge', ref='', observable=False, verify=''))
        else:
            fm = re.search(r'([\w\-]+\.(?:json|bat|yaml))', before)
            if fm: out.append(dict(text=before, kind='file', ref=fm.group(1), observable=True, verify='檔案存在於工作區（派工前由程式檢查）'))
            else: out.append(dict(text=before, kind='observation', ref=before, observable=True, verify='DoR 原文所述事實（資料表／欄位／畫面）；程式不自動驗證，需外部確認'))
        return out
    m = re.match(r'^⚠(.*)$', p)
    if m: return [dict(text=m.group(1).strip('；。 '), kind='knowledge', ref='', observable=False, verify='')]
    raise SystemExit('無法解析前置: %s %s' % (i, p))
meta = {'schema': 'F-0.5', '_note': '由 build_sim48.py 從重拆分提案機械產生；Owner 為模擬假設（Q10 未答）；allowed_paths 為模擬用 sim48/<票>.txt。', 'tickets': {}}
for i in order:
    t = T[i]
    up = {}
    for u in t['up']:
        up[u] = {'artifact': '上游 %s 已交付：%s' % (u, T[u]['DOD']), 'artifact_path': 'sim48/%s.txt' % u, 'evidence': 'dispatch_state/evidence/%s.json' % u}
    m = {'version': '1', 'parent_task': t['K'], 'owner': OWNER, 'features': [t['title']], 'allowed_scope': [t['scope']], 'excluded_scope': t['excl'],
         'allowed_paths': ['sim48/%s.txt' % i], 'dor_conditions': conds(i, t), 'upstream': up}
    if t.get('split_from'): m['split_from'] = t['split_from']
    if t.get('hold'): m['hold'] = {'code': 'DISCUSSION', 'question': t['hold']['question'], 'why': t['hold']['why']}
    meta['tickets'][i] = m
# --- 輸出 tickets.md ---
out = ['# Ticket 清單（重拆分模擬輸入：48 張；由 build_sim48.py 產生，非 CARES 正式檔）', '',
       '編號 T-001 到 T-044，其中 T-010、T-020、T-026、T-033 各拆 A/B。有前置工單時，編號寫在同一行、本張編號前面的括號裡。', '']
cur_sec = None
for i in order:
    t = T[i]
    if t['section'] != cur_sec:
        out += [t['section'], ''] ; cur_sec = t['section']
    h = '### ' + ('(%s) ' % ' '.join(t['up']) if t['up'] else '') + i + ' ' + t['title']
    out.append(h)
    out += ['- SRS：' + t['SRS'], '- AC：' + t['AC'], '- DOD：' + t['DOD'], '- DOR：' + t['DOR'], '- 狀態：' + t['status']]
    if t['raw'] and t['raw']['F'].get('開始時間'): out.append('- 開始時間：' + t['raw']['F']['開始時間'])
    out.append('')
out.append('Ticket 總數：48（原 44，T-010／T-020／T-026／T-033 各拆 2）。')
open(os.path.join(a.out, 'sim48_tickets.md'), 'wb').write(('\r\n'.join(out) + '\r\n').encode('utf-8'))
json.dump(meta, open(os.path.join(a.out, 'sim48_meta.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=2)
nonobs = [i for i in order if any(not c['observable'] for c in meta['tickets'][i]['dor_conditions'])]
print('tickets', len(order), 'non-observable(⚠)', len(nonobs), nonobs, 'discussion', DISC)
