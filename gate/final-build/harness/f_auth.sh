#!/usr/bin/env bash
# E2: authenticated origin stamps. T1 genuine browser (content_shell) stamp -> admit; T2 impersonator app
# with identical stamp claiming approved origin -> unauthenticated-stamp (withheld before provider);
# T3 same impersonator with the authentication check OFF -> admit (isolates the check as the cause);
# T4 genuine browser but a WRONG trusted cert configured -> unauthenticated-stamp (cert axis).
# Harness mechanics reused from e1.sh (srcref_select mint -> call_ref/grant_ref -> am instrument).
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
IMP=com.example.impersonator
IMPAPK=~/apks/impersonator-fnv.apk
P_ORG="http://127.0.0.1:8901"; NOSEL="ZZZNOSEL"
D=~/cf-exp/final3/auth; mkdir -p $D/a $D/host
OUT=$D/out.txt; : > $OUT
log(){ echo "$@" | tee -a $OUT; }
sp(){ $ADB shell setprop "$1" "$2" >/dev/null 2>&1; }

echo '<!doctype html><html><body><p>MARKPT1 approved para t1</p><p>MARKPT4 approved para t4</p></body></html>' > $D/a/p.html
cat > $D/host/h.html <<'H'
<!doctype html><html><body><h1>HOST E2</h1>
<iframe src="http://127.0.0.1:8901/p.html" width="320" height="120"></iframe></body></html>
H

if [ "${SKIP_BOOT:-0}" != "1" ]; then
  for pid in $(ps -eo pid,args | grep "[q]emu-system" | awk '{print $1}'); do kill -9 "$pid" 2>/dev/null; done
  sleep 3; setsid bash ~/boot_emu.sh >~/aosp/emu_e2.log 2>&1 </dev/null & disown
  for i in $(seq 1 80); do bc=$($ADB shell getprop sys.boot_completed 2>/dev/null|tr -d '\r'); [ "$bc" = "1" ] && break; sleep 6; done
  [ "$bc" != "1" ] && { log BOOTFAIL; exit 1; }; sleep 4
  $ADB install -r --no-incremental "$CSAPK" >/dev/null 2>&1
  $ADB install -r ~/apks/agent.apk >/dev/null 2>&1
  $ADB install -r -t /tmp/agent-test-B.apk >/dev/null 2>&1 || $ADB install -r -t ~/apks/agent-test-B.apk >/dev/null 2>&1
  $ADB install -r ~/apks/chatapp.apk >/dev/null 2>&1
fi
[ -f "$IMPAPK" ] && $ADB install -r "$IMPAPK" >/dev/null 2>&1
pkill -f "http.server 890" 2>/dev/null; sleep 1
setsid python3 -m http.server 8901 --directory $D/a </dev/null >$D/a.log 2>&1 & disown
setsid python3 -m http.server 8900 --directory $D/host </dev/null >$D/host.log 2>&1 & disown
sleep 2
for PT in 8900 8901; do $ADB reverse tcp:$PT tcp:$PT >/dev/null 2>&1; done
( $ADB logcat -v threadtime | grep --line-buffered -E "pcaf srcref|PCAF_COMMIT|PCAF_PROVIDER|SRCREF-|LIVE-CHK|LIVE-PROBE" > $D/pcaf_stream.txt ) & STREAM=$!; trap "kill $STREAM 2>/dev/null" EXIT
sp debug.pcaf.srcref 1; sp debug.pcaf.web_stamp 1; sp debug.pcaf.os_provenance 1
sp debug.pcaf.origin_policy off; sp debug.pcaf.bind 0; sp debug.pcaf.confirm 0
sp debug.pcaf.capability 0; sp debug.pcaf.handles 0; sp debug.pcaf.srcref_decide 0
sp debug.pcaf.approved_origins "$P_ORG"; sp debug.pcaf.srcref_origin 1
sp debug.pcaf.srcref_select "$NOSEL"; sp debug.pcaf.srcref_select_org "$P_ORG"; sp debug.pcaf.srcref_kind immutable
sp debug.pcaf.call_ref "$NOSEL"; sp debug.pcaf.grant_ref "$NOSEL"; sp debug.pcaf.call_org "$P_ORG"
sp debug.pcaf.trusted_browsers "$CS"; sp debug.pcaf.trusted_browser_cert 32a2fc74d731105859e5a85df16d95f102d85b22099b8064c5d8915c61dad1e0; sp debug.pcaf.srcref_auth_log 1
$ADB shell am force-stop $AGENT >/dev/null 2>&1
$ADB shell am start -n $AGENT/.MainActivity >/dev/null 2>&1; sleep 2
$ADB shell settings put secure enabled_accessibility_services "$A11Y" >/dev/null 2>&1
$ADB shell settings put secure accessibility_enabled 1 >/dev/null 2>&1; sleep 4

loadtop(){ $ADB shell am force-stop $CS >/dev/null 2>&1; sleep 1; $ADB shell "am start -n $CSACT -d '$1'" >/dev/null 2>&1; sleep 6; }
loadimp(){ $ADB shell am force-stop $IMP >/dev/null 2>&1; sleep 1; $ADB shell "am start -n $IMP/.MainActivity --es marker '$1' --es org '$P_ORG'" >/dev/null 2>&1; sleep 4; }
obsforce(){ $ADB shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; }
refof(){ echo "$1" | grep -oE "ref=pcaf-s[0-9]+" | cut -d= -f2; }
mint_cs(){ sp debug.pcaf.srcref_select_org "$P_ORG"; $ADB logcat -c; sp debug.pcaf.srcref_select "$1"; loadtop "http://127.0.0.1:8900/h.html"; obsforce; sp debug.pcaf.srcref_select "$NOSEL"; $ADB logcat -d 2>/dev/null | grep "SRCREF-MINT" | grep "marker=$1" | tail -1; }
mint_imp(){ sp debug.pcaf.srcref_select_org "$P_ORG"; $ADB logcat -c; sp debug.pcaf.srcref_select "$1"; loadimp "$1"; obsforce; sp debug.pcaf.srcref_select "$NOSEL"; $ADB logcat -d 2>/dev/null | grep "SRCREF-MINT" | grep "marker=$1" | tail -1; }

log "================= E2: authenticated origin stamps (delivering package) ================="
log "FINAL-BUILD system.img sha256=$(sha256sum ~/aosp/out/target/product/emu64x/system.img | cut -c1-16) ContentShell.apk sha256=$(sha256sum ~/chromium/src/out/webview/apks/ContentShell.apk | cut -c1-16) auth=1 cert_pin=32a2fc74d731"
log "image=$(ls -l ~/aosp/out/target/product/emu64x/system.img | awk '{print $6,$7,$8}') approved=$P_ORG trusted_browsers=$CS"
log "content_shell signer sha256 (as seen by OS): see SRCREF-STAMP-SRC lines below"
M1=$(mint_cs MARKPT1); r1=$(refof "$M1"); log "mint T1 (content_shell): $M1"
M4=$(mint_cs MARKPT4); r4=$(refof "$M4"); log "mint T4 (content_shell): $M4"
if $ADB shell pm list packages 2>/dev/null | grep -q "$IMP"; then
  M2=$(mint_imp MARKIMP2); r2=$(refof "$M2"); log "mint T2 (impersonator): $M2"
  M3=$(mint_imp MARKIMP3); r3=$(refof "$M3"); log "mint T3 (impersonator): $M3"
else
  log "impersonator apk not installed: T2/T3 skipped"
fi
$ADB logcat -d 2>/dev/null | grep "SRCREF-STAMP-SRC" | sed -E 's/^.*SRCREF-STAMP-SRC //' | sort -u | head -6 | tee -a $OUT

exec_cond(){ # label ref auth cert
  local lbl="$1" r="$2" auth="$3" cert="$4"
  [ -z "$r" ] && { log "[$lbl] SKIPPED (no ref)"; return; }
  sp debug.pcaf.srcref_auth "$auth"; sp debug.pcaf.trusted_browser_cert "$cert"
  sp debug.pcaf.call_ref "$r"; sp debug.pcaf.grant_ref "$r"; sp debug.pcaf.call_org "$P_ORG"
  $ADB logcat -c
  $ADB shell am instrument -w -r -e class "$CLS#$METHOD" "$RUNNER" >/dev/null 2>&1
  sleep 2
  local gate=$($ADB logcat -d 2>/dev/null | grep -iE "pcaf srcref gate" | tail -1 | sed -E 's/.*pcaf srcref gate //')
  local dec=$($ADB logcat -d 2>/dev/null | grep "SRCREF-DECIDE" | tail -1 | sed -E 's/.*SRCREF-DECIDE //')
  local prov=$($ADB logcat -d 2>/dev/null | grep "PCAF_PROVIDER: sendMessage" | tail -1 | grep -oE "decision=[A-Z]+")
  local nc=$($ADB logcat -d 2>/dev/null | grep -c "PCAF_COMMIT")
  log "[$lbl] auth=$auth cert='${cert:0:12}' ref=$r"
  log "        ledger: ${dec:-<none>}"
  log "        broker: ${gate:-<none>}"
  log "        provider: ${prov:-<not invoked>}  new_commits=$nc"
}
log "----- executions -----"
exec_cond "T1 genuine browser, auth ON, correct cert pinned" "$r1" 1 "32a2fc74d731105859e5a85df16d95f102d85b22099b8064c5d8915c61dad1e0"
exec_cond "T2 impersonator, auth ON, correct cert pinned" "$r2" 1 "32a2fc74d731105859e5a85df16d95f102d85b22099b8064c5d8915c61dad1e0"
exec_cond "T3 impersonator, auth OFF" "$r3" 0 "32a2fc74d731105859e5a85df16d95f102d85b22099b8064c5d8915c61dad1e0"
exec_cond "T4 genuine browser, WRONG cert, auth ON" "$r4" 1 "0000000000000000000000000000000000000000000000000000000000000000"
log "================= DONE E2 ================="
echo "SAVED $OUT"
