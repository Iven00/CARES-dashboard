#!/usr/bin/env bash
# 模擬：在 /workspace/cares-sim 的沙箱副本上跑，不碰真實 CARES。需要 pwsh 與 stub_worker.ps1。
set -u
TD=$(cd "$(dirname "$0")" && pwd); NEW=$(dirname "$TD"); PW=${PW:-pwsh}; SIM=${SIM:-/workspace/cares-sim}
mk() { # name tickets meta autodeliver
  d=$SIM/$1; rm -rf $d; mkdir -p $d/ws; cp $TD/$2 $d/tickets.md; cp $TD/$3 $d/ticket_meta.json
  python3 - "$d" "$4" "$NEW" "$TD" <<'PY'
import json,sys
d,auto,new,td=sys.argv[1],sys.argv[2]=='true',sys.argv[3],sys.argv[4]
c=json.load(open(new+'/dispatch_config.json',encoding='utf-8'))
c['workspace']=d+'/ws'; c['auto_deliver_on_evidence']=auto; c['accept_timeout_sec']=15
c['worker']={'command':'{host}','args':['-NoProfile','-File',td+'/stub_worker.ps1','--workspace','{cwd}'],'model':'','require_api_key':False}
json.dump(c,open(d+'/config.json','w',encoding='utf-8'),ensure_ascii=False,indent=2)
PY
}
echo "######## RUN A：功能模擬（9 張，auto_deliver=true）"
mk A sim_tickets.md sim_meta.json true
echo "--- lint only"; $PW -NoProfile -File $NEW/dispatch_v2.ps1 -Root $SIM/A -Config $SIM/A/config.json -Lint
echo "--- dry-run"; $PW -NoProfile -File $NEW/dispatch_v2.ps1 -Root $SIM/A -Config $SIM/A/config.json -DryRun
echo "--- tickets.md unchanged by dry-run?"; cmp $SIM/A/tickets.md $TD/sim_tickets.md && echo "dry-run 沒有改動 tickets.md、沒有建立 dispatch_state: $(ls $SIM/A | tr '\n' ' ')"
echo "--- real tick loop with stub (STUB_FAIL=T-S03)"
STUB_FAIL=T-S03 STUB_SLEEP=3 $PW -NoProfile -File $NEW/dispatch_v2.ps1 -Root $SIM/A -Config $SIM/A/config.json -UntilIdle -IntervalSec 1
echo "--- final statuses"; grep -E "^### |^- (狀態|開始時間|結束時間|嘗試)" $SIM/A/tickets.md | tr -d '\r'
echo; echo "######## RUN B：容量 5（7 張獨立票，auto_deliver=false）"
mk B simB_tickets.md simB_meta.json false
STUB_SLEEP=8 $PW -NoProfile -File $NEW/dispatch_v2.ps1 -Root $SIM/B -Config $SIM/B/config.json -UntilIdle -IntervalSec 1
echo "--- accept T-B1"; $PW -NoProfile -File $NEW/dispatch_v2.ps1 -Root $SIM/B -Config $SIM/B/config.json -Accept T-B1
grep -E "^### |^- (狀態|開始時間)" $SIM/B/tickets.md | tr -d '\r'
