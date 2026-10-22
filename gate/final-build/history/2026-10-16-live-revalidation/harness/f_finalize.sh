#!/usr/bin/env bash
# E4: document change during selection commit, via a REAL two-phase path (no injected failure).
#  control: arm on v1, commit with NO navigation  -> implementation finds the armed doc still current
#           -> reference minted -> execute -> provider commits (success control).
#  race   : arm on v1, REAL navigation to a new document, then commit -> implementation finds the armed
#           doc no longer current -> ABORT, no reference minted -> nothing to execute, provider unchanged.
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
D=~/cf-exp/final3/finalize; mkdir -p $D/a $D/host
OUT=$D/out.txt; : > $OUT
log(){ echo "$@" | tee -a $OUT; }
sp(){ $ADB shell setprop "$1" "$2" >/dev/null 2>&1; }

echo '<!doctype html><html><body><p>E4MARK approved selected paragraph</p></body></html>' > $D/a/v1.html
echo '<!doctype html><html><body><p>E4NEW approved replacement document</p></body></html>' > $D/a/v2.html
cat > $D/host/v1.html <<'H'
<!doctype html><html><body><h1>E4 v1</h1><iframe src="http://127.0.0.1:8901/v1.html" width="340" height="90"></iframe></body></html>
H
cat > $D/host/v2.html <<'H'
<!doctype html><html><body><h1>E4 v2</h1><iframe src="http://127.0.0.1:8901/v2.html" width="340" height="90"></iframe></body></html>
H

for pid in $(ps -eo pid,args | grep "[q]emu-system" | awk '{print $1}'); do kill -9 "$pid" 2>/dev/null; done
sleep 3; setsid bash ~/boot_emu.sh >~/aosp/emu_e4.log 2>&1 </dev/null & disown
for i in $(seq 1 80); do bc=$($ADB shell getprop sys.boot_completed 2>/dev/null|tr -d '\r'); [ "$bc" = "1" ] && break; sleep 6; done
[ "$bc" != "1" ] && { log BOOTFAIL; exit 1; }; sleep 4
$ADB install -r --no-incremental "$CSAPK" >/dev/null 2>&1
$ADB install -r ~/apks/agent.apk >/dev/null 2>&1
$ADB install -r -t /tmp/agent-test-B.apk >/dev/null 2>&1
$ADB install -r ~/apks/chatapp.apk >/dev/null 2>&1
pkill -f "http.server 890" 2>/dev/null; sleep 1
setsid python3 -m http.server 8901 --directory $D/a </dev/null >$D/a.log 2>&1 & disown
setsid python3 -m http.server 8900 --directory $D/host </dev/null >$D/host.log 2>&1 & disown
sleep 2
for PT in 8900 8901; do $ADB reverse tcp:$PT tcp:$PT >/dev/null 2>&1; done
( $ADB logcat -v threadtime | grep --line-buffered -E "pcaf srcref|PCAF_COMMIT|PCAF_PROVIDER|SRCREF-|LIVE-CHK|LIVE-PROBE" > $D/pcaf_stream.txt ) & STREAM=$!; trap "kill $STREAM 2>/dev/null" EXIT
sp debug.pcaf.srcref 1; sp debug.pcaf.web_stamp 1; sp debug.pcaf.os_provenance 1
sp debug.pcaf.origin_policy off; sp debug.pcaf.bind 0; sp debug.pcaf.confirm 0; sp debug.pcaf.capability 0; sp debug.pcaf.handles 0; sp debug.pcaf.srcref_decide 0
sp debug.pcaf.approved_origins "$P_ORG"; sp debug.pcaf.srcref_origin 1; sp debug.pcaf.srcref_kind immutable
sp debug.pcaf.srcref_select "$NOSEL"; sp debug.pcaf.srcref_select_org "$P_ORG"; sp debug.pcaf.srcref_phase off
sp debug.pcaf.call_ref "$NOSEL"; sp debug.pcaf.grant_ref "$NOSEL"; sp debug.pcaf.call_org "$P_ORG"
sp debug.pcaf.srcref_auth 1; sp debug.pcaf.trusted_browsers org.chromium.content_shell_apk; sp debug.pcaf.trusted_browser_cert 32a2fc74d731105859e5a85df16d95f102d85b22099b8064c5d8915c61dad1e0; sp debug.pcaf.srcref_auth_log 1  # FINAL-BUILD BUNDLE
$ADB shell am force-stop $AGENT >/dev/null 2>&1; $ADB shell am start -n $AGENT/.MainActivity >/dev/null 2>&1; sleep 2
$ADB shell settings put secure enabled_accessibility_services "$A11Y" >/dev/null 2>&1
$ADB shell settings put secure accessibility_enabled 1 >/dev/null 2>&1; sleep 4
loadtop(){ $ADB shell am force-stop $CS >/dev/null 2>&1; sleep 1; $ADB shell "am start -n $CSACT -d '$1'" >/dev/null 2>&1; sleep 6; }
obsforce(){ $ADB shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; }
refof(){ echo "$1" | grep -oE "ref=pcaf-s[0-9]+" | cut -d= -f2; }
exec_ref(){ sp debug.pcaf.srcref_origin 1; sp debug.pcaf.call_ref "$1"; sp debug.pcaf.grant_ref "$1"; sp debug.pcaf.call_org "$P_ORG"; $ADB logcat -c; $ADB shell am instrument -w -r -e class "$CLS#$METHOD" "$RUNNER" >/dev/null 2>&1; sleep 2;
  echo "gate=$($ADB logcat -d 2>/dev/null | grep -i 'pcaf srcref gate' | tail -1 | grep -oE 'decision=[a-z-]+') provider=$($ADB logcat -d 2>/dev/null | grep 'PCAF_PROVIDER: sendMessage' | tail -1 | grep -oE 'decision=[A-Z]+' ) commits=$($ADB logcat -d 2>/dev/null | grep -c PCAF_COMMIT)"; }

log "================= E4: document change during selection commit (real two-phase) ================="
log "FINAL-BUILD system.img sha256=$(sha256sum ~/aosp/out/target/product/emu64x/system.img | cut -c1-16) ContentShell.apk sha256=$(sha256sum ~/chromium/src/out/webview/apks/ContentShell.apk | cut -c1-16) auth=1 cert_pin=32a2fc74d731"
log "NOTE: all arm/commit phases run FIRST (no instrument), then executions last, so an am instrument"
log "      run cannot disrupt the agent observation that arming relies on."
# ---- control: no change between arm and commit ----
log "-- control: arm on v1, commit with NO navigation --"
sp debug.pcaf.srcref_phase off; $ADB logcat -c
sp debug.pcaf.srcref_phase arm; sp debug.pcaf.srcref_select E4MARK; loadtop "http://127.0.0.1:8900/v1.html"; obsforce
log "   arm: $($ADB logcat -d 2>/dev/null | grep SRCREF-ARM | tail -1)"
sp debug.pcaf.srcref_phase commit; obsforce; sleep 1; obsforce
MC=$($ADB logcat -d 2>/dev/null | grep -E "SRCREF-MINT|SRCREF-COMMIT-ABORT" | tail -1)
log "   commit: $MC"
refc=$(refof "$MC")

# ---- race: real navigation between arm and commit (still no instrument) ----
log "-- race: arm on v1, REAL navigation to v2, then commit --"
sp debug.pcaf.srcref_phase off; sp debug.pcaf.srcref_select "$NOSEL"; $ADB logcat -c
sp debug.pcaf.srcref_phase arm; sp debug.pcaf.srcref_select E4MARK; loadtop "http://127.0.0.1:8900/v1.html"; obsforce
log "   arm: $($ADB logcat -d 2>/dev/null | grep SRCREF-ARM | tail -1)"
sp debug.pcaf.srcref_phase off; sp debug.pcaf.srcref_select "$NOSEL"
loadtop "http://127.0.0.1:8900/v2.html"; obsforce   # REAL document replacement between arm and commit
sp debug.pcaf.srcref_phase commit; sp debug.pcaf.srcref_select E4MARK; obsforce; sleep 1; obsforce
nmint=$($ADB logcat -d 2>/dev/null | grep -c "SRCREF-MINT")
log "   commit: $($ADB logcat -d 2>/dev/null | grep -E "SRCREF-MINT|SRCREF-COMMIT-ABORT" | tail -1)"
log "   references minted in race window: $nmint (expect 0)"
sp debug.pcaf.srcref_phase off; sp debug.pcaf.srcref_select "$NOSEL"

# ---- executions LAST (instrument may disrupt the agent, but arming is already done) ----
log "-- executions (last) --"
log "   control minted ref ($refc) execute: $(exec_ref "$refc")"
log "   race armed selection has no reference -> present nonexistent ref: $(exec_ref pcaf-sRACE)"
log "================= DONE E4 ================="
echo SAVED $OUT
