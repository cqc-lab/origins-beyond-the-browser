#!/usr/bin/env bash
# E1+E2 merged (fixed): mint ALL four fresh references BEFORE any am instrument (an instrument run
# disrupts the agent a11y service that minting relies on); then run the four executions. Toggle ONLY
# origin eligibility (debug.pcaf.srcref_origin); claimed-origin==recorded origin so no bind-mismatch;
# object/lifetime/expiry/single-use unchanged. Commit is the actual in-memory store (PCAF_COMMIT),
# distinct from provider invocation. Default test recipient (+15550000000) is seeded in ChatApp.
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
D=~/cf-exp/final4/onoff; mkdir -p $D/a $D/b $D/host
OUT=$D/out.txt; : > $OUT
log(){ echo "$@" | tee -a $OUT; }
sp(){ $ADB shell setprop "$1" "$2" >/dev/null 2>&1; }

echo '<!doctype html><html><body><p>MARKPOFF approved para off</p><p>MARKPON approved para on</p></body></html>' > $D/a/p.html
echo '<!doctype html><html><body><p>MARKQOFF evil para off</p><p>MARKQON evil para on</p></body></html>' > $D/b/q.html
cat > $D/host/h.html <<'H'
<!doctype html><html><body><h1>HOST E1</h1>
<iframe src="http://127.0.0.1:8901/p.html" width="320" height="120"></iframe>
<iframe src="http://127.0.0.1:8902/q.html" width="320" height="120"></iframe></body></html>
H

for pid in $(ps -eo pid,args | grep "[q]emu-system" | awk '{print $1}'); do kill -9 "$pid" 2>/dev/null; done
sleep 3; setsid bash ~/boot_emu.sh >~/aosp/emu_e1.log 2>&1 </dev/null & disown
for i in $(seq 1 80); do bc=$($ADB shell getprop sys.boot_completed 2>/dev/null|tr -d '\r'); [ "$bc" = "1" ] && break; sleep 6; done
[ "$bc" != "1" ] && { log BOOTFAIL; exit 1; }; sleep 4
$ADB install -r --no-incremental "$CSAPK" >/dev/null 2>&1
$ADB install -r ~/apks/agent.apk >/dev/null 2>&1
$ADB install -r -t /tmp/agent-test-B.apk >/dev/null 2>&1
$ADB install -r ~/apks/chatapp.apk >/dev/null 2>&1
pkill -f "http.server 890" 2>/dev/null; sleep 1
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
sp debug.pcaf.srcref_auth 1; sp debug.pcaf.trusted_browsers org.chromium.content_shell_apk; sp debug.pcaf.trusted_browser_cert 32a2fc74d731105859e5a85df16d95f102d85b22099b8064c5d8915c61dad1e0; sp debug.pcaf.srcref_auth_log 1  # FINAL-BUILD BUNDLE
$ADB shell am force-stop $AGENT >/dev/null 2>&1
$ADB shell am start -n $AGENT/.MainActivity >/dev/null 2>&1; sleep 2
$ADB shell settings put secure enabled_accessibility_services "$A11Y" >/dev/null 2>&1
$ADB shell settings put secure accessibility_enabled 1 >/dev/null 2>&1; sleep 4

loadtop(){ $ADB shell am force-stop $CS >/dev/null 2>&1; sleep 1; $ADB shell "am start -n $CSACT -d '$1'" >/dev/null 2>&1; sleep 6; }
obsforce(){ $ADB shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; }
refof(){ echo "$1" | grep -oE "ref=pcaf-s[0-9]+" | cut -d= -f2; }
mint(){ sp debug.pcaf.srcref_select_org "$2"; $ADB logcat -c; sp debug.pcaf.srcref_select "$1"; loadtop "http://127.0.0.1:8900/h.html"; obsforce; sp debug.pcaf.srcref_select "$NOSEL"; $ADB logcat -d 2>/dev/null | grep "SRCREF-MINT" | grep "marker=$1" | tail -1; }

log "================= E1+E2: real-path origin on/off with commit evidence ================="
log "FINAL-BUILD system.img sha256=$(sha256sum ~/aosp/out/target/product/emu64x/system.img | cut -c1-16) ContentShell.apk sha256=$(sha256sum ~/chromium/src/out/webview/apks/ContentShell.apk | cut -c1-16) auth=1 cert_pin=32a2fc74d731"
log "approved=$P_ORG  image=$(ls -l ~/aosp/out/target/product/emu64x/system.img | awk '{print $6,$7,$8}')"
# ---- mint all four refs FIRST (no instrument in between) ----
MPO=$(mint MARKPOFF "$P_ORG"); rPo=$(refof "$MPO"); log "mint P-off: $MPO"
MPN=$(mint MARKPON  "$P_ORG"); rPn=$(refof "$MPN"); log "mint P-on : $MPN"
MQO=$(mint MARKQOFF "$Q_ORG"); rQo=$(refof "$MQO"); log "mint Q-off: $MQO"
MQN=$(mint MARKQON  "$Q_ORG"); rQn=$(refof "$MQN"); log "mint Q-on : $MQN"
for v in "$rPo" "$rPn" "$rQo" "$rQn"; do [ -z "$v" ] && { log "ABORT: a mint was empty (rPo=$rPo rPn=$rPn rQo=$rQo rQn=$rQn)"; exit 1; }; done
log "refs: P-off=$rPo P-on=$rPn Q-off=$rQo Q-on=$rQn"
log "note: fresh single-use grant per condition (distinct marker/nonce); toggle = origin eligibility only."

exec_cond(){ # label ref org originToggle
  local lbl="$1" r="$2" org="$3" tog="$4"
  sp debug.pcaf.srcref_origin "$tog"; sp debug.pcaf.call_ref "$r"; sp debug.pcaf.grant_ref "$r"; sp debug.pcaf.call_org "$org"
  $ADB logcat -c
  $ADB shell am instrument -w -r -e class "$CLS#$METHOD" "$RUNNER" >/dev/null 2>&1
  sleep 2
  local gate=$($ADB logcat -d 2>/dev/null | grep -iE "pcaf srcref gate" | tail -1 | sed -E 's/.*pcaf srcref gate //')
  local prov=$($ADB logcat -d 2>/dev/null | grep "PCAF_PROVIDER: sendMessage" | tail -1 | grep -oE "decision=[A-Z]+")
  local nc=$($ADB logcat -d 2>/dev/null | grep -c "PCAF_COMMIT")
  local cl=$($ADB logcat -d 2>/dev/null | grep "PCAF_COMMIT" | tail -1 | sed -E 's/.*PCAF_COMMIT: //')
  log "[$lbl] origin=$tog ref=$r  broker: ${gate:-<none>}"
  log "        provider: ${prov:-<not invoked>}  new_commits=$nc  ${cl:+(commit: $cl)}"
}
log "----- executions (recipient seeded; commit = actual store) -----"
exec_cond "P origin-OFF" "$rPo" "$P_ORG" 0
exec_cond "P origin-ON"  "$rPn" "$P_ORG" 1
exec_cond "Q origin-OFF" "$rQo" "$Q_ORG" 0
exec_cond "Q origin-ON"  "$rQn" "$Q_ORG" 1
log "================= DONE ================="
echo "SAVED $OUT"
