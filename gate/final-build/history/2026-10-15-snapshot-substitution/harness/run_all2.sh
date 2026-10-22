#!/usr/bin/env bash
cd ~/cf-exp/final2
freeports(){ for pid in $(ss -ltnp 2>/dev/null | grep -E ":890[0-2] " | grep -oE "pid=[0-9]+" | cut -d= -f2 | sort -u); do kill $pid 2>/dev/null; done; sleep 1; }
for e in onoff identical b1b2 finalize inplace auth nontuple; do
  freeports
  echo "### START $e $(date -Iseconds) ports_busy=$(ss -ltn | grep -cE ":890[0-2] ")"; bash f_$e.sh > run_$e.log 2>&1; echo "### END $e rc=$? $(date -Iseconds)"
done
freeports
echo "### ALL DONE $(date -Iseconds)"
