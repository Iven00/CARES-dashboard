#!/usr/bin/env bash
# 48 張重拆分模擬（stub worker，不啟動任何真 worker）。沙箱在 /workspace/cares-sim/D，不碰 CARES 正式檔。
set -u
TD=$(cd "$(dirname "$0")" && pwd); NEW=$(dirname "$TD"); PW=${PW:-pwsh}; SIM=${SIM:-/workspace/cares-sim}; D=$SIM/D
# 提案檔在的話重新產生輸入；不在就用已隨補丁附上的 sim48_*.md/json
[ -f /workspace/cares-resplit/proposal.md ] && { python3 $TD/build_sim48.py --out $TD >/dev/null || exit 9; }
rm -rf $D; mkdir -p $D/ws; cp $TD/sim48_tickets.md $D/tickets.md; cp $TD/sim48_meta.json $D/ticket_meta.json
for f in quote_formula.json market_floor_prices.json service_surcharges.json personal_value_add_definitions.json run.bat; do echo stub > $D/ws/$f; done
python3 - "$D" "$NEW" "$TD" <<'PY'
import json,sys
d,new,td=sys.argv[1:4]
c=json.load(open(new+'/dispatch_config.json',encoding='utf-8'))
c['workspace']=d+'/ws'; c['auto_deliver_on_evidence']=True; c['accept_timeout_sec']=15
c['worker']={'command':'{host}','args':['-NoProfile','-File',td+'/stub_worker.ps1','--workspace','{cwd}'],'model':'','require_api_key':False}
json.dump(c,open(d+'/config.json','w',encoding='utf-8'),ensure_ascii=False,indent=2)
PY
cp $D/tickets.md /tmp/sim48_before.md
echo "=== 1. LINT（48 張）"; $PW -NoProfile -File $NEW/dispatch_v2.ps1 -Root $D -Config $D/config.json -Lint -Report $D/report.json | tee $D/lint.log | cut -c1-210
echo "=== 2. DRY-RUN"; $PW -NoProfile -File $NEW/dispatch_v2.ps1 -Root $D -Config $D/config.json -DryRun > $D/dry.log 2>&1; grep -a "DRYRUN\|WAIT.*dry-run\|W11" $D/dry.log | cut -c1-200
cmp $D/tickets.md /tmp/sim48_before.md && echo "dry-run 沒有改動 tickets.md；沙箱檔案：$(ls $D | tr '\n' ' ')（沒有 dispatch_state）"
echo "=== 3. 受容量限制的實跑（capacity=5，stub，每張 3 秒）"
STUB_SLEEP=3 $PW -NoProfile -File $NEW/dispatch_v2.ps1 -Root $D -Config $D/config.json -UntilIdle -IntervalSec 1 > $D/run.log 2>&1
grep -a "STATUS\|IDLE\|容量已滿\|WARN\|FATAL" $D/run.log | cut -c1-175
echo "=== 4. 斷言"; python3 $TD/assert_sim48.py $D $D/dry.log $D/run.log
