#!/usr/bin/env bash
# All gate experiments on the live-revalidation build (system.img + ContentShell with act field).
cd ~/cf-exp/final3
freeports(){ for pid in $(ss -ltnp 2>/dev/null | grep -E ":890[0-2] " | grep -oE "pid=[0-9]+" | cut -d= -f2 | sort -u); do kill $pid 2>/dev/null; done; sleep 1; }
killstreams(){ for p in $(ps -eo pid,args | grep -E "[a]db logcat -v threadtime" | awk '{print $1}'); do kill $p 2>/dev/null; done; }
for e in ${EXPS:-live inplace onoff identical b1b2 finalize auth nontuple}; do
  freeports; killstreams
  echo "### START $e $(date -Iseconds) ports_busy=$(ss -ltn | grep -cE ':890[0-2] ')"; bash f_$e.sh > run_$e.log 2>&1; echo "### END $e rc=$? $(date -Iseconds)"
done
freeports; killstreams
echo "### ALL DONE $(date -Iseconds)"
