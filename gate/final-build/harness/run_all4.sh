#!/usr/bin/env bash
# All gate experiments cited in the paper, on one build. Default list = the cited runs, in a valid order
# (auth must precede nontuple, which reuses the emulator auth booted). Superseded harnesses
# (f_finalize.sh, f_b1b2.sh) are kept for the record but are not run by default.
cd ~/cf-exp/final4
freeports(){ for pid in $(ss -ltnp 2>/dev/null | grep -E ":890[0-2] " | grep -oE "pid=[0-9]+" | cut -d= -f2 | sort -u); do kill $pid 2>/dev/null; done; sleep 1; }
killstreams(){ for p in $(ps -eo pid,args | grep -E "[a]db logcat -v threadtime" | awk '{print $1}'); do kill $p 2>/dev/null; done; }
for e in ${EXPS:-live inplace onoff identical finalize2 auth nontuple mediation}; do
  freeports; killstreams
  echo "### START $e $(date -u -Iseconds) ports_busy=$(ss -ltn | grep -cE ':890[0-2] ')"; bash f_$e.sh > run_$e.log 2>&1; echo "### END $e rc=$? $(date -u -Iseconds)"
done
freeports; killstreams
echo "### ALL DONE $(date -u -Iseconds)"
