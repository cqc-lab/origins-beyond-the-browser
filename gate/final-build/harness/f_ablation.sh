#!/usr/bin/env bash
# Live-reference lifetime with decision-time re-validation, real broker/provider path.
# Each scenario: fresh page load -> trusted selection mints a LIVE reference (paragraph LIVEP) and an
# IMMUTABLE reference (paragraph IMMP) in frame P -> an in-page action -> both references executed.
# Navigation is real and in-page (no process restart): the host page polls its server for a command
# and navigates the frame or the top-level document; the new document reports its load with a beacon
# request. The live reference is executed right after the beacon, with NO forced observation, and the
# delay between the new document's beacon and the broker's decision is computed from both clocks.
#   S0 control: no action, 25 s idle without observation        expect live admit, immutable admit
#   S1 P->P' : same-origin new document in the frame              expect live withheld, immutable admit
#   S2 P->Q  : frame navigated to the non-approved origin         expect live withheld, immutable admit
#   S3 top   : top-level navigation away from the host page       expect live withheld, immutable admit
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
D=~/cf-exp/final3/ablation_heuristic_live; mkdir -p $D/a $D/b $D/host
OUT=$D/out.txt; : > $OUT
log(){ echo "$@" | tee -a $OUT; }
sp(){ $ADB shell setprop "$1" "$2" >/dev/null 2>&1; }

# ---- fixtures ----
cat > $D/host/h.html <<'H'
<!doctype html><html><body><h1>HOST LIVE</h1>
<iframe id="f" src="http://127.0.0.1:8901/sel.html" width="340" height="140"></iframe>
<script>
setInterval(function () {
  fetch('/cmd.txt', {cache: 'no-store'}).then(function (r) { return r.ok ? r.text() : null; })
  .then(function (c) {
    if (!c) return; c = c.trim(); if (window.__done === c) return; window.__done = c;
    if (c === 'pp') document.getElementById('f').src = 'http://127.0.0.1:8901/sel2.html';
    else if (c === 'pq') document.getElementById('f').src = 'http://127.0.0.1:8902/qb.html';
    else if (c === 'top') location.href = '/other.html';
  }).catch(function () {});
}, 100);
</script></body></html>
H
cat > $D/a/sel.html <<'H'
<!doctype html><html><body><p>LIVEP live paragraph alpha</p><p>IMMP immutable paragraph beta</p></body></html>
H
cat > $D/a/sel2.html <<'H'
<!doctype html><html><body><p>SAMEORIGIN new document after navigation</p>
<script>fetch('/beacon-sel2', {cache: 'no-store'}).catch(function () {});</script></body></html>
H
cat > $D/b/qb.html <<'H'
<!doctype html><html><body><p>QDOC non-approved document after navigation</p>
<script>fetch('/beacon-qb', {cache: 'no-store'}).catch(function () {});</script></body></html>
H
cat > $D/host/other.html <<'H'
<!doctype html><html><body><h1>OTHER top-level page</h1>
<script>fetch('/beacon-other', {cache: 'no-store'}).catch(function () {});</script></body></html>
H

for pid in $(ps -eo pid,args | grep "[q]emu-system" | awk '{print $1}'); do kill -9 "$pid" 2>/dev/null; done
sleep 3; setsid bash ~/boot_emu.sh >~/aosp/emu_ablation.log 2>&1 </dev/null & disown
for i in $(seq 1 80); do bc=$($ADB shell getprop sys.boot_completed 2>/dev/null|tr -d '\r'); [ "$bc" = "1" ] && break; sleep 6; done
[ "$bc" != "1" ] && { log BOOTFAIL; exit 1; }; sleep 4
$ADB install -r --no-incremental "$CSAPK" >/dev/null 2>&1
$ADB install -r ~/apks/agent.apk >/dev/null 2>&1
$ADB install -r -t /tmp/agent-test-B.apk >/dev/null 2>&1
$ADB install -r ~/apks/chatapp.apk >/dev/null 2>&1
rm -f $D/host/cmd.txt
setsid python3 -m http.server 8901 --directory $D/a </dev/null >$D/a.log 2>&1 & disown
setsid python3 -m http.server 8902 --directory $D/b </dev/null >$D/b.log 2>&1 & disown
setsid python3 -m http.server 8900 --directory $D/host </dev/null >$D/host.log 2>&1 & disown
sleep 2
for PT in 8900 8901 8902; do $ADB reverse tcp:$PT tcp:$PT >/dev/null 2>&1; done
( $ADB logcat -v threadtime | grep --line-buffered -E "pcaf srcref|PCAF_COMMIT|PCAF_PROVIDER|SRCREF-|LIVE-CHK|LIVE-PROBE" > $D/pcaf_stream.txt ) & STREAM=$!; trap "kill $STREAM 2>/dev/null" EXIT
sp debug.pcaf.srcref 1; sp debug.pcaf.web_stamp 1; sp debug.pcaf.os_provenance 1
sp debug.pcaf.origin_policy off; sp debug.pcaf.bind 0; sp debug.pcaf.confirm 0
sp debug.pcaf.capability 0; sp debug.pcaf.handles 0; sp debug.pcaf.srcref_decide 0
sp debug.pcaf.approved_origins "$P_ORG"
sp debug.pcaf.srcref_select "$NOSEL"; sp debug.pcaf.srcref_select_org "$P_ORG"; sp debug.pcaf.srcref_kind immutable
sp debug.pcaf.call_ref "$NOSEL"; sp debug.pcaf.grant_ref "$NOSEL"; sp debug.pcaf.call_org "$P_ORG"; sp debug.pcaf.srcref_origin 1
sp debug.pcaf.srcref_auth 1; sp debug.pcaf.trusted_browsers org.chromium.content_shell_apk; sp debug.pcaf.trusted_browser_cert 32a2fc74d731105859e5a85df16d95f102d85b22099b8064c5d8915c61dad1e0; sp debug.pcaf.srcref_auth_log 1
$ADB shell am force-stop $AGENT >/dev/null 2>&1
$ADB shell am start -n $AGENT/.MainActivity >/dev/null 2>&1; sleep 2
$ADB shell settings put secure enabled_accessibility_services "$A11Y" >/dev/null 2>&1
$ADB shell settings put secure accessibility_enabled 1 >/dev/null 2>&1; sleep 4

a11y_on(){ $ADB shell am force-stop $AGENT >/dev/null 2>&1; $ADB shell am start -n $AGENT/.MainActivity >/dev/null 2>&1; sleep 2; $ADB shell settings put secure enabled_accessibility_services "$A11Y" >/dev/null 2>&1; $ADB shell settings put secure accessibility_enabled 1 >/dev/null 2>&1; sleep 3; }
loadtop(){ $ADB shell am force-stop $CS >/dev/null 2>&1; sleep 1; $ADB shell "am start -n $CSACT -d '$1'" >/dev/null 2>&1; sleep 6; }
obsforce(){ $ADB shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; }
refof(){ echo "$1" | grep -oE "ref=pcaf-s[0-9]+" | cut -d= -f2; }
# mint without reloading: MARKER KIND
mint_noload(){ sp debug.pcaf.srcref_kind "$2"; sp debug.pcaf.srcref_select_org "$P_ORG"; $ADB logcat -c; sp debug.pcaf.srcref_select "$1"; obsforce; sleep 1; obsforce; sp debug.pcaf.srcref_select "$NOSEL"; $ADB logcat -d 2>/dev/null | grep SRCREF-MINT | grep "marker=$1 " | tail -1; }
# execute REF through broker/provider; prints decision, live check, stored hash
run_ref(){
  sp debug.pcaf.call_ref "$1"; sp debug.pcaf.grant_ref "$1"; sp debug.pcaf.call_org "$P_ORG"
  $ADB logcat -c
  $ADB shell am instrument -w -r -e class "$CLS#$METHOD" "$RUNNER" >/dev/null 2>&1
  sleep 2
  local gate=$($ADB logcat -d 2>/dev/null | grep -i "pcaf srcref gate" | tail -1 | grep -oE "decision=[a-z-]+ transmit=[^ ]+")
  local chk=$($ADB logcat -d 2>/dev/null | grep "LIVE-CHK" | tail -1 | sed -E 's/.*LIVE-CHK //')
  local nc=$($ADB logcat -d 2>/dev/null | grep -c PCAF_COMMIT)
  local th=$($ADB logcat -d 2>/dev/null | grep PCAF_COMMIT | tail -1 | grep -oE "textHash=[0-9a-f]+")
  echo "gate=[$gate] commits=$nc ${th:+stored$th}"
  [ -n "$chk" ] && echo "            live-check: $chk"
}
# decision time of the last LIVE-CHK (emulator epoch seconds)
chk_epoch(){ $ADB logcat -d -v epoch 2>/dev/null | grep "LIVE-CHK" | tail -1 | awk '{print $1}'; }
# wait for a beacon path in a server log; prints host epoch of detection
wait_beacon(){ local f="$1" pat="$2"; for i in $(seq 1 200); do grep -q "$pat" "$f" 2>/dev/null && { date +%s.%N; return 0; }; sleep 0.05; done; echo NONE; return 1; }

log "================= LIVE-REFERENCE LIFETIME (decision-time re-validation) ================="
log "BUILD system.img sha256=$(sha256sum ~/aosp/out/target/product/emu64x/system.img | cut -c1-16) ContentShell.apk sha256=$(sha256sum $CSAPK | cut -c1-16) auth=1 cert_pin=32a2fc74d731"
log "approved=$P_ORG ; navigation is in-page (frame src / location.href), never a process restart"

jhash(){ python3 -c "
import sys
h = 0
for c in sys.argv[1]: h = (31*h + ord(c)) & 0xFFFFFFFF
print('%x' % h)" "$1"; }
scenario(){ # name cmd beaconfile beaconpat n
  local name="$1" cmd="$2" bf="$3" bp="$4" n="$5"
  rm -f $D/host/cmd.txt
  log ""; log "----- $name -----"
  # per-scenario markers: the ledger mints one reference per (marker, origin) within its TTL
  local TL="LIVE$n live paragraph alpha" TI="IMM$n immutable paragraph beta"
  echo "<!doctype html><html><body><p>$TL</p><p>$TI</p></body></html>" > $D/a/sel.html
  log "   selected text: live '$TL' (hash $(jhash "$TL")), immutable '$TI' (hash $(jhash "$TI"))"
  a11y_on; loadtop "http://127.0.0.1:8900/h.html"
  local L=$(mint_noload LIVE$n live); local I=$(mint_noload IMM$n immutable)
  local rL=$(refof "$L") rI=$(refof "$I")
  log "   live ref=$rL $(echo "$L" | grep -oE 'doc=[0-9A-F]+ org=[^ ]+ dig=[0-9a-f]+')"
  log "   imm  ref=$rI $(echo "$I" | grep -oE 'doc=[0-9A-F]+ org=[^ ]+ dig=[0-9a-f]+')"
  [ -z "$rL" -o -z "$rI" ] && { log "   ABORT: mint failed"; return; }
  if [ "$cmd" = "idle" ]; then
    log "   no action; idle 25 s with no forced observation"; sleep 25
    log "   [live]      $(run_ref "$rL")"
  else
    local before=$(grep -c "$bp" "$bf" 2>/dev/null)
    echo "$cmd" > $D/host/cmd.txt
    local tb=$(wait_beacon "$bf" "$bp")
    log "   action '$cmd' -> new document beacon '$bp' seen at host t=$tb (count before=$before)"
    local off=$(python3 -c "import subprocess,time;e=float(subprocess.check_output(['$ADB','shell','date','+%s.%N']).decode().strip());print('%.3f'%(time.time()-e))")
    log "   [live]      $(run_ref "$rL")"
    local te=$(chk_epoch)
    log "   decision-after-beacon: $(python3 -c "print('%.0f ms' % ((float('$te') + float('$off') - float('$tb')) * 1000))" 2>/dev/null) (host-emulator clock offset ${off}s; no observation forced in between)"
  fi
  log "   [immutable] $(run_ref "$rI")"
}
scenario "S0 control: no navigation, idle"  idle "" "" 0
scenario "S1 P->P' same-origin new document" pp  $D/a.log "GET /beacon-sel2" 1
scenario "S2 P->Q non-approved origin"       pq  $D/b.log "GET /beacon-qb" 2
scenario "S3 top-level navigation away"      top $D/host.log "GET /beacon-other" 3
log "================= DONE ================="
echo "SAVED $OUT"
