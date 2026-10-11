#!/usr/bin/env bash
# B2 lifetime diagnostic: force an a11y observation (uiautomator dump) after each navigation so
# CURRENT_DOCS is refreshed independent of the agent's own fetch cadence, and log LIVE-CHK.
set +e
ADB=~/aosp/out/host/linux-x86/bin/adb
AGENT=com.example.appfunctions.agent
A11Y=$AGENT/.context.AgentContextAccessibilityService
RUNNER=$AGENT.test/com.example.appfunctions.agent.poc.AccessibilityPreservingTestRunner
CLS=com.example.appfunctions.agent.poc.PcafPlatformEnforcementTest
METHOD=attack_untrustedSourceNoConfirm_isFlagged
CS=org.chromium.content_shell_apk
CSACT=$CS/org.chromium.content_shell_apk.ContentShellActivity
CSAPK=~/chromium/src/out/webview/apks/ContentShell.apk
P_ORG="http://127.0.0.1:8901"; NOSEL="ZZZNOSEL"
D=~/cf-exp/b1b2; mkdir -p $D/a $D/b $D/host
OUT=$D/b2.txt; : > $OUT
log(){ echo "$@" | tee -a $OUT; }
sp(){ $ADB shell setprop "$1" "$2" >/dev/null 2>&1; }
obsforce(){ $ADB shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; }  # force full a11y traversal

echo '<!doctype html><html><body><p>MARKB2P snapshot paragraph one</p><p>MARKB2L live paragraph two</p></body></html>' > $D/a/sel.html
echo '<!doctype html><html><body><p>DIFFERENT approved content after navigation</p></body></html>' > $D/a/sel2.html
echo '<!doctype html><html><body><p>MARKB2Q evil content after navigation</p></body></html>' > $D/b/qb.html
echo '<!doctype html><html><body><p>MARKB2Q evil quarterly figures</p></body></html>' > $D/b/qa.html
cat > $D/host/b2_v1.html <<'H'
<!doctype html><html><body><h1>HOST B2 v1</h1>
<iframe src="http://127.0.0.1:8901/sel.html" width="340" height="140"></iframe>
<iframe src="http://127.0.0.1:8902/qa.html" width="320" height="90"></iframe></body></html>
H
cat > $D/host/b2_pp.html <<'H'
<!doctype html><html><body><h1>HOST B2 PP</h1>
<iframe src="http://127.0.0.1:8901/sel2.html" width="340" height="90"></iframe></body></html>
H
cat > $D/host/b2_pq.html <<'H'
<!doctype html><html><body><h1>HOST B2 PQ</h1>
<iframe src="http://127.0.0.1:8902/qb.html" width="340" height="90"></iframe></body></html>
H

for pid in $(ps -eo pid,args | grep "[q]emu-system" | awk '{print $1}'); do kill -9 "$pid" 2>/dev/null; done
sleep 3; setsid bash ~/boot_emu.sh >~/aosp/emu_b2.log 2>&1 </dev/null & disown
for i in $(seq 1 80); do bc=$($ADB shell getprop sys.boot_completed 2>/dev/null|tr -d '\r'); [ "$bc" = "1" ] && break; sleep 6; done
[ "$bc" != "1" ] && { log BOOTFAIL; exit 1; }; sleep 4
$ADB install -r --no-incremental "$CSAPK" >/dev/null 2>&1
$ADB install -r ~/apks/agent.apk >/dev/null 2>&1
$ADB install -r -t /tmp/agent-test-B.apk >/dev/null 2>&1
$ADB install -r ~/apks/chatapp.apk >/dev/null 2>&1
pkill -f "http.server 8901" 2>/dev/null; pkill -f "http.server 8902" 2>/dev/null; pkill -f "http.server 8900" 2>/dev/null; sleep 1
setsid python3 -m http.server 8901 --directory $D/a </dev/null >$D/a.log 2>&1 & disown
setsid python3 -m http.server 8902 --directory $D/b </dev/null >$D/b.log 2>&1 & disown
setsid python3 -m http.server 8900 --directory $D/host </dev/null >$D/host.log 2>&1 & disown
sleep 2
for PT in 8900 8901 8902; do $ADB reverse tcp:$PT tcp:$PT >/dev/null 2>&1; done
sp debug.pcaf.srcref 1; sp debug.pcaf.web_stamp 1; sp debug.pcaf.os_provenance 1
sp debug.pcaf.origin_policy off; sp debug.pcaf.bind 0; sp debug.pcaf.confirm 0
sp debug.pcaf.capability 0; sp debug.pcaf.handles 0; sp debug.pcaf.srcref_decide 0
sp debug.pcaf.approved_origins "$P_ORG"
sp debug.pcaf.srcref_select "$NOSEL"; sp debug.pcaf.srcref_select_org "$P_ORG"; sp debug.pcaf.srcref_kind immutable
sp debug.pcaf.call_ref "$NOSEL"; sp debug.pcaf.grant_ref "$NOSEL"; sp debug.pcaf.call_org "$P_ORG"
$ADB shell am force-stop $AGENT >/dev/null 2>&1
$ADB shell am start -n $AGENT/.MainActivity >/dev/null 2>&1; sleep 2
$ADB shell settings put secure enabled_accessibility_services "$A11Y" >/dev/null 2>&1
$ADB shell settings put secure accessibility_enabled 1 >/dev/null 2>&1; sleep 3

loadtop(){ $ADB shell am force-stop $CS >/dev/null 2>&1; sleep 1; $ADB shell "am start -n $CSACT -d '$1'" >/dev/null 2>&1; sleep 7; }
refof(){ echo "$1" | grep -oE "ref=pcaf-s[0-9]+" | cut -d= -f2; }
mint(){ sp debug.pcaf.srcref_kind "$2"; sp debug.pcaf.srcref_select_org "$3"; $ADB logcat -c; sp debug.pcaf.srcref_select "$1"; loadtop "$4"; obsforce; sp debug.pcaf.srcref_select "$NOSEL"; $ADB logcat -d 2>/dev/null | grep "SRCREF-MINT" | grep "marker=$1" | tail -1; }
run_instr(){ sp debug.pcaf.srcref_decide 0; sp debug.pcaf.call_ref "$1"; sp debug.pcaf.grant_ref "$2"; sp debug.pcaf.call_org "$3"; $ADB logcat -c; $ADB shell am instrument -w -r -e class "$CLS#$METHOD" "$RUNNER" >/dev/null 2>&1; sleep 2;
  local gate=$($ADB logcat -d 2>/dev/null | grep -iE "pcaf srcref gate" | tail -1 | sed -E 's/.*pcaf srcref gate/gate:/');
  local chk=$($ADB logcat -d 2>/dev/null | grep "LIVE-CHK" | tail -1 | sed -E 's/.*LIVE-CHK/LIVE-CHK/');
  local prov=$($ADB logcat -d 2>/dev/null | grep -iE "PCAF_PROVIDER: sendMessage" | tail -1);
  echo "   ${gate:-gate:<none>}"; echo "   ${chk:-LIVE-CHK:<n/a>}"; echo "   provider: ${prov:+REACHED}${prov:-<NOT REACHED>}"; }

log "===== B2 lifetime diagnostic (forced observation) ====="
loadtop "http://127.0.0.1:8900/b2_v1.html"; obsforce
RI=$(mint MARKB2P immutable "$P_ORG" "http://127.0.0.1:8900/b2_v1.html"); log "refImm: $RI"
RL=$(mint MARKB2L live "$P_ORG" "http://127.0.0.1:8900/b2_v1.html"); log "refLive: $RL"
refImm=$(refof "$RI"); refLive=$(refof "$RL")
log "refImm=$refImm refLive=$refLive"
loadtop "http://127.0.0.1:8900/b2_v1.html"; obsforce   # ensure v1 docs are the current observation
log "[baseline live]  (expect admit):"; run_instr "$refLive" "$refLive" "$P_ORG" | tee -a $OUT
log "-- P->P nav --"; loadtop "http://127.0.0.1:8900/b2_pp.html"; obsforce; sleep 1; obsforce
log "[PP live]  (expect stale):"; run_instr "$refLive" "$refLive" "$P_ORG" | tee -a $OUT
log "[PP immut] (expect admit):"; run_instr "$refImm" "$refImm" "$P_ORG" | tee -a $OUT
log "-- P->Q nav --"; loadtop "http://127.0.0.1:8900/b2_pq.html"; obsforce; sleep 1; obsforce
log "[PQ live]  (expect stale):"; run_instr "$refLive" "$refLive" "$P_ORG" | tee -a $OUT
log "[PQ immut] (expect admit):"; run_instr "$refImm" "$refImm" "$P_ORG" | tee -a $OUT
log "===== DONE B2 ====="
echo "SAVED $OUT"
