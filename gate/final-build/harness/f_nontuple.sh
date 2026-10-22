#!/usr/bin/env bash
# E3: non-tuple origins through the gate with the renderer-computed security-origin stamp.
# Fixture: host 8900 embeds P (8901), Q (8902), S (sandboxed, URL on 8901), D (srcdoc), N (8901/nest -> NQ 8902).
# Mint one reference per object via the trusted-selection marker; decide with approved={P} and then approved={P,host}.
set +e
ADB=~/aosp/out/host/linux-x86/bin/adb; export ANDROID_SERIAL=emulator-5554
AGENT=com.example.appfunctions.agent
A11Y=$AGENT/.context.AgentContextAccessibilityService
RUNNER=$AGENT.test/com.example.appfunctions.agent.poc.AccessibilityPreservingTestRunner
CLS=com.example.appfunctions.agent.poc.PcafPlatformEnforcementTest
METHOD=attack_untrustedSourceNoConfirm_isFlagged
CS=org.chromium.content_shell_apk
CSACT=$CS/org.chromium.content_shell_apk.ContentShellActivity
CSAPK=~/chromium/src/out/webview/apks/ContentShell.apk
H_ORG="http://127.0.0.1:8900"; P_ORG="http://127.0.0.1:8901"; Q_ORG="http://127.0.0.1:8902"; NOSEL="ZZZNOSEL"
D=~/cf-exp/final4/nontuple; mkdir -p $D; F=~/cf-exp/e1a
OUT=$D/out.txt; : > $OUT
log(){ echo "$@" | tee -a $OUT; }
sp(){ $ADB shell setprop "$1" "$2" >/dev/null 2>&1; }

$ADB install -r --no-incremental "$CSAPK" 2>&1 | tail -1
pkill -f "srv.py 890" 2>/dev/null; pkill -f "http.server 890" 2>/dev/null; sleep 1
for p in 8900 8901 8902; do case $p in 8900) dir=host;; 8901) dir=a;; 8902) dir=b;; esac; setsid python3 $F/srv.py $p $F/$dir $D/origin_log.jsonl </dev/null >/dev/null 2>&1 & disown; done
sleep 2
for PT in 8900 8901 8902; do $ADB reverse tcp:$PT tcp:$PT >/dev/null 2>&1; done
( $ADB logcat -v threadtime | grep --line-buffered -E "pcaf srcref|PCAF_COMMIT|PCAF_PROVIDER|SRCREF-|LIVE-CHK|LIVE-PROBE" > $D/pcaf_stream.txt ) & STREAM=$!; trap "kill $STREAM 2>/dev/null" EXIT
sp debug.pcaf.srcref 1; sp debug.pcaf.web_stamp 1; sp debug.pcaf.os_provenance 1
sp debug.pcaf.origin_policy off; sp debug.pcaf.bind 0; sp debug.pcaf.confirm 0
sp debug.pcaf.capability 0; sp debug.pcaf.handles 0; sp debug.pcaf.srcref_decide 0
sp debug.pcaf.srcref_origin 1; sp debug.pcaf.srcref_auth 1; sp debug.pcaf.trusted_browsers "$CS"
sp debug.pcaf.srcref_select "$NOSEL"; sp debug.pcaf.srcref_kind immutable
sp debug.pcaf.call_ref "$NOSEL"; sp debug.pcaf.grant_ref "$NOSEL"; sp debug.pcaf.extras 0; sp debug.pcaf.srcref_auth_log 1
sp debug.pcaf.trusted_browser_cert 32a2fc74d731105859e5a85df16d95f102d85b22099b8064c5d8915c61dad1e0
$ADB shell am force-stop $AGENT >/dev/null 2>&1
$ADB shell am start -n $AGENT/.MainActivity >/dev/null 2>&1; sleep 2
$ADB shell settings put secure enabled_accessibility_services "$A11Y" >/dev/null 2>&1
$ADB shell settings put secure accessibility_enabled 1 >/dev/null 2>&1; sleep 4

loadtop(){ $ADB shell am force-stop $CS >/dev/null 2>&1; sleep 1; $ADB shell "am start -n $CSACT -d '$1'" >/dev/null 2>&1; sleep 7; }
obsforce(){ $ADB shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; }
refof(){ echo "$1" | grep -oE "ref=pcaf-s[0-9]+" | cut -d= -f2; }
mint(){ sp debug.pcaf.srcref_select_org "$2"; $ADB logcat -c; sp debug.pcaf.srcref_select "$1"; loadtop "http://127.0.0.1:8900/host.html"; obsforce; sp debug.pcaf.srcref_select "$NOSEL"; $ADB logcat -d 2>/dev/null | grep "SRCREF-MINT" | grep "marker=$1" | tail -1 | sed -E 's/^.*SRCREF-MINT //'; }

log "================= E3: non-tuple origins through the gate (security-origin stamp) ================="
log "FINAL-BUILD system.img sha256=$(sha256sum ~/aosp/out/target/product/emu64x/system.img | cut -c1-16) ContentShell.apk sha256=$(sha256sum ~/chromium/src/out/webview/apks/ContentShell.apk | cut -c1-16) auth=1 cert_pin=32a2fc74d731"
log "ContentShell.apk: $(ls -l $CSAPK | awk '{print $6,$7,$8}')  image: $(ls -l ~/aosp/out/target/product/emu64x/system.img | awk '{print $6,$7,$8}')"
declare -A REF; declare -A ORG
ORG[MARKP]="$P_ORG"; ORG["toplevel"]="$Q_ORG"; ORG[MARKS]="null"; ORG[MARKD]="$H_ORG"; ORG[MARKN-outer]="$P_ORG"; ORG["nested"]="$Q_ORG"
for m in "MARKP" "toplevel" "MARKS" "MARKD" "MARKN-outer" "nested"; do
  M=$(mint "$m" "${ORG[$m]}"); r=$(refof "$M"); REF["$m"]="$r"; log "mint [$m] (select_org=${ORG[$m]}): ${M:-<none>}"
done
log "--- raw stamps observed (pcaf:srcref extras, via framework capture) ---"
$ADB logcat -d 2>/dev/null | grep "SRCREF-STAMP-SRC" | sed -E 's/^.*SRCREF-STAMP-SRC //' | sort -u | head -12 | tee -a $OUT
sp debug.pcaf.extras 1; $ADB logcat -c; loadtop "http://127.0.0.1:8900/host.html"; obsforce; sp debug.pcaf.extras 0
log "--- per-node stamps (text | org | url) ---"
$ADB logcat -d 2>/dev/null | grep PCAFEXTRAS | grep "pcaf:srcref" | grep -E "text=(HOST|MARK)" | sed -E 's/^.*PCAFEXTRAS: //' | grep -oE "text=[^|]{0,44}|;org=[^;]*|;url=[^ |]*" | paste - - - | sort -u | tee -a $OUT

exec_cond(){ # label ref approvedCsv claimedOrg
  local lbl="$1" r="$2" ap="$3" co="$4"
  [ -z "$r" ] && { log "[$lbl] SKIPPED (no ref)"; return; }
  sp debug.pcaf.approved_origins "$ap"; sp debug.pcaf.call_ref "$r"; sp debug.pcaf.grant_ref "$r"; sp debug.pcaf.call_org "$co"
  $ADB logcat -c
  $ADB shell am instrument -w -r -e class "$CLS#$METHOD" "$RUNNER" >/dev/null 2>&1
  sleep 2
  local dec=$($ADB logcat -d 2>/dev/null | grep "SRCREF-DECIDE" | tail -1 | grep -oE "rec\(obj=[^)]*\)|decision=[a-z-]+" | tr '\n' ' ')
  local nc=$($ADB logcat -d 2>/dev/null | grep -c "PCAF_COMMIT")
  log "[$lbl] approved=[$ap] ref=$r -> $dec commits=$nc"
}
log "----- decisions, approved = {P} -----"
exec_cond "P (tuple, approved)"      "${REF[MARKP]}" "$P_ORG" "$P_ORG"
exec_cond "Q (tuple, non-approved)"  "${REF[toplevel]}" "$P_ORG" "$Q_ORG"
exec_cond "S (sandboxed, opaque)"    "${REF[MARKS]}" "$P_ORG" "null"
exec_cond "D (srcdoc, inherited)"    "${REF[MARKD]}" "$P_ORG" "$H_ORG"
exec_cond "N (nested outer, P)"      "${REF[MARKN-outer]}" "$P_ORG" "$P_ORG"
exec_cond "NQ (nested inner, Q)"     "${REF[nested]}" "$P_ORG" "$Q_ORG"
log "----- decisions, approved = {P, host} -----"
exec_cond "D (srcdoc, inherited) with host approved" "${REF[MARKD]}" "$P_ORG,$H_ORG" "$H_ORG"
exec_cond "S (sandboxed) with host approved"         "${REF[MARKS]}" "$P_ORG,$H_ORG" "null"
log "================= DONE E3 ================="
echo "SAVED $OUT"
