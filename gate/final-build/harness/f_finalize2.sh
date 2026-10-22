#!/usr/bin/env bash
# Preparation/finalization with a script-initiated navigation (no browser restart) to a NEW document
# that contains the SAME selected text, so the selected object is re-observed at finalization and the
# ledger's document-instance comparison (armed doc vs current doc) actually decides.
#  control: arm on v1, finalize with no navigation          -> reference minted, call admitted
#  race   : arm on v1, frame navigates to v2 (same text, new document), finalize
#           -> SRCREF-COMMIT-ABORT (armedDoc != currentDoc), no reference minted
#  check  : a call naming a reference id that was never issued -> unknown-ref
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
D=~/cf-exp/final4/finalize2; mkdir -p $D/a $D/host
OUT=$D/out.txt; : > $OUT
log(){ echo "$@" | tee -a $OUT; }
sp(){ $ADB shell setprop "$1" "$2" >/dev/null 2>&1; }

# v1 and v2 serve the same selected paragraph; v2 is a different document (and reports its load)
for M in E4MARK E5MARK; do
  echo "<!doctype html><html><body><p>$M approved selected paragraph</p></body></html>" > $D/a/v1_$M.html
  echo "<!doctype html><html><body><p>$M approved selected paragraph</p><script>fetch('/beacon-v2-$M',{cache:'no-store'}).catch(function(){});</script></body></html>" > $D/a/v2_$M.html
  cat > $D/host/h_$M.html <<H
<!doctype html><html><body><h1>FINALIZE $M</h1>
<iframe id="f" src="http://127.0.0.1:8901/v1_$M.html" width="340" height="90"></iframe>
<script>
setInterval(function () {
  fetch('/cmd_$M.txt', {cache: 'no-store'}).then(function (r) { return r.ok ? r.text() : null; })
  .then(function (c) { if (c && !window.__done) { window.__done = 1;
    document.getElementById('f').src = 'http://127.0.0.1:8901/v2_$M.html'; } }).catch(function () {});
}, 100);
</script></body></html>
H
done
cmp -s <(sed 's/<script.*//' $D/a/v1_E5MARK.html) <(sed 's/<script.*//' $D/a/v2_E5MARK.html) && echo "(v1/v2 paragraph identical)"

for pid in $(ps -eo pid,args | grep "[q]emu-system" | awk '{print $1}'); do kill -9 "$pid" 2>/dev/null; done
sleep 3; setsid bash ~/boot_emu.sh >~/aosp/emu_fin2.log 2>&1 </dev/null & disown
for i in $(seq 1 80); do bc=$($ADB shell getprop sys.boot_completed 2>/dev/null|tr -d '\r'); [ "$bc" = "1" ] && break; sleep 6; done
[ "$bc" != "1" ] && { log BOOTFAIL; exit 1; }; sleep 4
$ADB install -r --no-incremental "$CSAPK" >/dev/null 2>&1
$ADB install -r ~/apks/agent.apk >/dev/null 2>&1
$ADB install -r -t /tmp/agent-test-B.apk >/dev/null 2>&1
$ADB install -r ~/apks/chatapp.apk >/dev/null 2>&1
rm -f $D/host/cmd_*.txt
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
sp debug.pcaf.srcref_auth 1; sp debug.pcaf.trusted_browsers org.chromium.content_shell_apk; sp debug.pcaf.trusted_browser_cert 32a2fc74d731105859e5a85df16d95f102d85b22099b8064c5d8915c61dad1e0; sp debug.pcaf.srcref_auth_log 1
$ADB shell am force-stop $AGENT >/dev/null 2>&1; $ADB shell am start -n $AGENT/.MainActivity >/dev/null 2>&1; sleep 2
$ADB shell settings put secure enabled_accessibility_services "$A11Y" >/dev/null 2>&1
$ADB shell settings put secure accessibility_enabled 1 >/dev/null 2>&1; sleep 4

loadtop(){ $ADB shell am force-stop $CS >/dev/null 2>&1; sleep 1; $ADB shell "am start -n $CSACT -d '$1'" >/dev/null 2>&1; sleep 6; }
obsforce(){ $ADB shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; }
refof(){ echo "$1" | grep -oE "ref=pcaf-s[0-9]+" | cut -d= -f2; }
wait_beacon(){ for i in $(seq 1 200); do grep -q "$1" $D/a.log 2>/dev/null && return 0; sleep 0.05; done; return 1; }
exec_ref(){ sp debug.pcaf.srcref_origin 1; sp debug.pcaf.call_ref "$1"; sp debug.pcaf.grant_ref "$1"; sp debug.pcaf.call_org "$P_ORG"; $ADB logcat -c; $ADB shell am instrument -w -r -e class "$CLS#$METHOD" "$RUNNER" >/dev/null 2>&1; sleep 2;
  echo "gate=$($ADB logcat -d 2>/dev/null | grep -i 'pcaf srcref gate' | tail -1 | grep -oE 'decision=[a-z-]+') provider=$($ADB logcat -d 2>/dev/null | grep 'PCAF_PROVIDER: sendMessage' | tail -1 | grep -oE 'decision=[A-Z]+' ) commits=$($ADB logcat -d 2>/dev/null | grep -c PCAF_COMMIT)"; }

log "================= PREPARATION / FINALIZATION with script-initiated navigation ================="
log "BUILD system.img sha256=$(sha256sum ~/aosp/out/target/product/emu64x/system.img | cut -c1-16) system-qemu.img sha256=$(sha256sum ~/aosp/out/target/product/emu64x/system-qemu.img | cut -c1-16) ContentShell.apk sha256=$(sha256sum $CSAPK | cut -c1-16)"
log "all preparation/finalization steps run first; executions last (an instrumented call disrupts observation)"

log "-- control: prepare on v1, finalize with no navigation --"
sp debug.pcaf.srcref_phase off; $ADB logcat -c
sp debug.pcaf.srcref_phase arm; sp debug.pcaf.srcref_select E4MARK; loadtop "http://127.0.0.1:8900/h_E4MARK.html"; obsforce
log "   prepare:  $($ADB logcat -d 2>/dev/null | grep SRCREF-ARM | tail -1 | sed -E 's/.*SRCREF-ARM/SRCREF-ARM/')"
sp debug.pcaf.srcref_phase commit; obsforce; sleep 1; obsforce
MC=$($ADB logcat -d 2>/dev/null | grep -E "SRCREF-MINT|SRCREF-COMMIT-ABORT" | tail -1 | sed -E 's/.*(SRCREF-)/\1/')
log "   finalize: $MC"
refc=$(refof "$MC")
sp debug.pcaf.srcref_phase off; sp debug.pcaf.srcref_select "$NOSEL"

log "-- race: prepare on v1, frame navigates to v2 (same paragraph, new document), then finalize --"
$ADB logcat -c
sp debug.pcaf.srcref_phase arm; sp debug.pcaf.srcref_select E5MARK; loadtop "http://127.0.0.1:8900/h_E5MARK.html"; obsforce
log "   prepare:  $($ADB logcat -d 2>/dev/null | grep SRCREF-ARM | tail -1 | sed -E 's/.*SRCREF-ARM/SRCREF-ARM/')"
sp debug.pcaf.srcref_phase off
echo nav > $D/host/cmd_E5MARK.txt
if wait_beacon "GET /beacon-v2-E5MARK"; then log "   navigation: frame loaded v2 (beacon seen), browser not restarted"; else log "   navigation: NO beacon"; fi
sp debug.pcaf.srcref_phase commit; obsforce; sleep 1; obsforce
log "   finalize: $($ADB logcat -d 2>/dev/null | grep -E "SRCREF-MINT|SRCREF-COMMIT-ABORT" | grep E5MARK | tail -1 | sed -E 's/.*(SRCREF-)/\1/')"
log "   references minted for E5MARK: $($ADB logcat -d 2>/dev/null | grep SRCREF-MINT | grep -c 'marker=E5MARK') (expect 0)"
log "   commit-abort lines: $($ADB logcat -d 2>/dev/null | grep -c 'SRCREF-COMMIT-ABORT marker=E5MARK')"
sp debug.pcaf.srcref_phase off; sp debug.pcaf.srcref_select "$NOSEL"

log "-- executions (last) --"
log "   control reference ($refc): $(exec_ref "$refc")"
log "   never-issued reference id (pcaf-sNONE): $(exec_ref pcaf-sNONE)"
log "================= DONE ================="
echo SAVED $OUT
