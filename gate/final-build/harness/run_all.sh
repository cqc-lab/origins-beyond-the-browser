#!/usr/bin/env bash
cd ~/cf-exp/final
echo "### START onoff $(date -Iseconds)"; bash f_onoff.sh > run_onoff.log 2>&1; echo "### END onoff rc=$? $(date -Iseconds)"
echo "### START b1b2 $(date -Iseconds)"; bash f_b1b2.sh > run_b1b2.log 2>&1; echo "### END b1b2 rc=$? $(date -Iseconds)"
echo "### START finalize $(date -Iseconds)"; bash f_finalize.sh > run_finalize.log 2>&1; echo "### END finalize rc=$? $(date -Iseconds)"
echo "### START inplace $(date -Iseconds)"; bash f_inplace.sh > run_inplace.log 2>&1; echo "### END inplace rc=$? $(date -Iseconds)"
echo "### START auth $(date -Iseconds)"; bash f_auth.sh > run_auth.log 2>&1; echo "### END auth rc=$? $(date -Iseconds)"
echo "### START nontuple $(date -Iseconds)"; bash f_nontuple.sh > run_nontuple.log 2>&1; echo "### END nontuple rc=$? $(date -Iseconds)"
echo "### ALL DONE $(date -Iseconds)"
