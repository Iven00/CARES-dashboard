#!/usr/bin/env bash
# 一次跑完：語法相容檢查 → 舊的 A/B 模擬（負向：多功能、缺範圍、循環、範圍互斥、失敗 worker、容量）→ 48 張重拆分模擬 → 負向測試。需 PW=pwsh 路徑。
TD=$(cd "$(dirname "$0")" && pwd); NEW=$(dirname "$TD"); export PW=${PW:-pwsh}; cd $TD; rc=0
echo "######## 0. PowerShell 5.1 語法相容（靜態）"; $PW -NoProfile -File check_ps51_compat.ps1 -Files $NEW/dispatch_v2.ps1,$NEW/worker_launcher.ps1,$TD/stub_worker.ps1 || rc=1
./run_simulation.sh > simulation_output.txt 2>&1; echo "######## 1. 舊 A/B 模擬 → test/simulation_output.txt"
./run_sim48.sh > sim48_output.txt 2>&1 || rc=1; tail -1 sim48_output.txt
python3 sim_negative.py > negative_output.txt 2>&1 || rc=1; tail -1 negative_output.txt
python3 assert_legacy.py simulation_output.txt || rc=1
exit $rc
