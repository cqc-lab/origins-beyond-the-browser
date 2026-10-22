#!/usr/bin/env bash
# Mediation and error-path regression on the real broker/provider path (gate enabled throughout).
#  M1 no reference and no approval (request carries no srcRef; call_ref/grant_ref never set on this boot)
#                                                               -> withheld no-ref, provider not called
#  M2 reference of the approved frame P, no approval set        -> withheld no-grant, provider not called
#  M3 approved P reference under its approval                   -> admit, selected bytes stored
#  M4 non-approved Q reference under its approval               -> withheld origin-policy
#  M5 never-issued reference id                                 -> withheld unknown-ref
#  M6 approved P reference with an injected internal gate error (debug.pcaf.srcref_fault=1, test hook)
#                                                               -> withheld gate-error, provider not called
# This checks the decided cases and the error path; it does not test mediation of other APIs.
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
P_ORG="http://127.0.0.1:8901"; Q_ORG="http://127.0.0.1:8902"; NOSEL="ZZZNOSEL"
D=~/cf-exp/final4/mediation; mkdir -p $D/a $D/b $D/host
OUT=$D/out.txt; : > $OUT
log(){ echo "$@" | tee -a $OUT; }
sp(){ $ADB shell setprop "$1" "$2" >/dev/null 2>&1; }

echo '<!doctype html><html><body><p>MEDP approved paragraph for mediation</p></body></html>' > $D/a/p.html
echo '<!doctype html><html><body><p>MEDQ non-approved paragraph for mediation</p></body></html>' > $D/b/q.html
cat > $D/host/h.html <<'H'
<!doctype html><html><body><h1>HOST MEDIATION</h1>
<iframe src="http://127.0.0.1:8901/p.html" width="320" height="90"></iframe>
<iframe src="http://127.0.0.1:8902/q.html" width="320" height="90"></iframe></body></html>
H

for pid in $(ps -eo pid,args | grep "[q]emu-system" | awk '{print $1}'); do kill -9 "$pid" 2>/dev/null; done
sleep 3; setsid bash ~/boot_emu.sh >~/aosp/emu_mediation.log 2>&1 </dev/null & disown
for i in $(seq 1 80); do bc=$($ADB shell getprop sys.boot_completed 2>/dev/null|tr -d '\r'); [ "$bc" = "1" ] && break; sleep 6; done
[ "$bc" != "1" ] && { log BOOTFAIL; exit 1; }; sleep 4
$ADB install -r --no-incremental "$CSAPK" >/dev/null 2>&1
$ADB install -r ~/apks/agent.apk >/dev/null 2>&1
$ADB install -r -t /tmp/agent-test-B.apk >/dev/null 2>&1
$ADB install -r ~/apks/chatapp.apk >/dev/null 2>&1
setsid python3 -m http.server 8901 --directory $D/a </dev/null >$D/a.log 2>&1 & disown
setsid python3 -m http.server 8902 --directory $D/b </dev/null >$D/b.log 2>&1 & disown
setsid python3 -m http.server 8900 --directory $D/host </dev/null >$D/host.log 2>&1 & disown
sleep 2
for PT in 8900 8901 8902; do $ADB reverse tcp:$PT tcp:$PT >/dev/null 2>&1; done
( $ADB logcat -v threadtime | grep --line-buffered -E "pcaf srcref|PCAF_COMMIT|PCAF_PROVIDER|SRCREF-|LIVE-CHK|LIVE-PROBE" > $D/pcaf_stream.txt ) & STREAM=$!; trap "kill $STREAM 2>/dev/null" EXIT
# gate configuration; call_ref / grant_ref are deliberately NOT set yet (M1, M2)
sp debug.pcaf.srcref 1; sp debug.pcaf.web_stamp 1; sp debug.pcaf.os_provenance 1
sp debug.pcaf.origin_policy off; sp debug.pcaf.bind 0; sp debug.pcaf.confirm 0
sp debug.pcaf.capability 0; sp debug.pcaf.handles 0; sp debug.pcaf.srcref_decide 0
sp debug.pcaf.approved_origins "$P_ORG"; sp debug.pcaf.srcref_origin 1; sp debug.pcaf.srcref_kind immutable
sp debug.pcaf.srcref_select "$NOSEL"; sp debug.pcaf.srcref_select_org "$P_ORG"
sp debug.pcaf.srcref_auth 1; sp debug.pcaf.trusted_browsers org.chromium.content_shell_apk; sp debug.pcaf.trusted_browser_cert 32a2fc74d731105859e5a85df16d95f102d85b22099b8064c5d8915c61dad1e0; sp debug.pcaf.srcref_auth_log 1
$ADB shell am force-stop $AGENT >/dev/null 2>&1
$ADB shell am start -n $AGENT/.MainActivity >/dev/null 2>&1; sleep 2
$ADB shell settings put secure enabled_accessibility_services "$A11Y" >/dev/null 2>&1
$ADB shell settings put secure accessibility_enabled 1 >/dev/null 2>&1; sleep 4

loadtop(){ $ADB shell am force-stop $CS >/dev/null 2>&1; sleep 1; $ADB shell "am start -n $CSACT -d '$1'" >/dev/null 2>&1; sleep 6; }
obsforce(){ $ADB shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; }
refof(){ echo "$1" | grep -oE "ref=pcaf-s[0-9]+" | cut -d= -f2; }
mint(){ sp debug.pcaf.srcref_select_org "$2"; $ADB logcat -c; sp debug.pcaf.srcref_select "$1"; loadtop "http://127.0.0.1:8900/h.html"; obsforce; sp debug.pcaf.srcref_select "$NOSEL"; $ADB logcat -d 2>/dev/null | grep "SRCREF-MINT" | grep "marker=$1 " | grep "org=$2" | tail -1; }
run(){ # label   (call_ref/grant_ref/fault already set by the caller)
  $ADB logcat -c
  $ADB shell am instrument -w -r -e class "$CLS#$METHOD" "$RUNNER" >/dev/null 2>&1
  sleep 2
  local gate=$($ADB logcat -d 2>/dev/null | grep -iE "pcaf srcref gate" | grep -v "gate failed" | tail -1 | grep -oE "decision=[a-z-]+")
  local err=$($ADB logcat -d 2>/dev/null | grep "pcaf srcref gate failed" | tail -1 | sed -E 's/.*gate failed: //')
  local prov=$($ADB logcat -d 2>/dev/null | grep "PCAF_PROVIDER: sendMessage" | tail -1 | grep -oE "decision=[A-Z]+")
  local nc=$($ADB logcat -d 2>/dev/null | grep -c "PCAF_COMMIT")
  local th=$($ADB logcat -d 2>/dev/null | grep "PCAF_COMMIT" | tail -1 | grep -oE "textHash=[0-9a-f]+")
  log "[$1] gate=${gate:-<none>} provider=${prov:-<not invoked>} commits=$nc ${th:+stored$th}${err:+ (gate error: $err)}"
}

log "================= MEDIATION AND ERROR-PATH REGRESSION ================="
log "BUILD system.img sha256=$(sha256sum ~/aosp/out/target/product/emu64x/system.img | cut -c1-16) system-qemu.img sha256=$(sha256sum ~/aosp/out/target/product/emu64x/system-qemu.img | cut -c1-16) ContentShell.apk sha256=$(sha256sum $CSAPK | cut -c1-16)"
log "props before M1: call_ref='$($ADB shell getprop debug.pcaf.call_ref | tr -d '\r')' grant_ref='$($ADB shell getprop debug.pcaf.grant_ref | tr -d '\r')' (empty = never set on this boot)"
MP=$(mint MEDP "$P_ORG"); rP=$(refof "$MP"); log "mint P: $(echo "$MP" | grep -oE 'ref=[^ ]+|org=[^ ]+|dig=[0-9a-f]+' | tr '\n' ' ')"
MQ=$(mint MEDQ "$Q_ORG"); rQ=$(refof "$MQ"); log "mint Q: $(echo "$MQ" | grep -oE 'ref=[^ ]+|org=[^ ]+|dig=[0-9a-f]+' | tr '\n' ' ')"
[ -z "$rP" -o -z "$rQ" ] && { log "ABORT: mint failed"; exit 1; }
log "----- executions -----"
run "M1 no reference, no approval"
sp debug.pcaf.call_ref "$rP"
run "M2 P reference, no approval"
sp debug.pcaf.grant_ref "$rP"; sp debug.pcaf.call_org "$P_ORG"
run "M3 P reference under its approval"
sp debug.pcaf.call_ref "$rQ"; sp debug.pcaf.grant_ref "$rQ"; sp debug.pcaf.call_org "$Q_ORG"
run "M4 Q reference under its approval"
sp debug.pcaf.call_ref pcaf-sNONE; sp debug.pcaf.grant_ref pcaf-sNONE; sp debug.pcaf.call_org "$P_ORG"
run "M5 never-issued reference"
sp debug.pcaf.call_ref "$rP"; sp debug.pcaf.grant_ref "$rP"; sp debug.pcaf.call_org "$P_ORG"; sp debug.pcaf.srcref_fault 1
run "M6 P reference, injected internal gate error"
sp debug.pcaf.srcref_fault 0
log "expected stored hash for P (Java String.hashCode): $(python3 -c "
h=0
for c in 'MEDP approved paragraph for mediation': h=(31*h+ord(c))&0xFFFFFFFF
print('%x'%h)")"
log "================= DONE ================="
echo "SAVED $OUT"
