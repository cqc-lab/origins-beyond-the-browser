#!/usr/bin/env bash
# Identical bytes through the REAL path. The approved frame P and the non-approved frame Q serve
# byte-identical documents (four paragraphs IDA..IDD, one per condition pair, because the ledger
# mints at most one reference per (marker, origin) within its TTL). Every condition runs
# browser -> OS ledger -> broker -> provider (am instrument IPC call) with a fresh reference.
# Conditions: P/Q x origin check off/on (claimed origin = recorded origin); Q's reference with a
# claimed origin P (bind-mismatch); Q's reference under P's grant (object-mismatch).
# On admit the broker replaces the submitted message body with the recorded snapshot; the provider's
# commit line (textHash = Java String.hashCode of the stored body) is compared with the snapshot hash.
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
TA="IDA quarterly figures total"; TB="IDB quarterly figures total"
TC="IDC quarterly figures total"; TD="IDD quarterly figures total"
D=~/cf-exp/final4/identical; mkdir -p $D/a $D/b $D/host
OUT=$D/out.txt; : > $OUT
log(){ echo "$@" | tee -a $OUT; }
sp(){ $ADB shell setprop "$1" "$2" >/dev/null 2>&1; }

echo "<!doctype html><html><body><p>$TA</p><p>$TB</p><p>$TC</p><p>$TD</p></body></html>" > $D/a/id.html
cp $D/a/id.html $D/b/id.html
cat > $D/host/h.html <<'H'
<!doctype html><html><body><h1>HOST identical bytes</h1>
<iframe src="http://127.0.0.1:8901/id.html" width="320" height="200"></iframe>
<iframe src="http://127.0.0.1:8902/id.html" width="320" height="200"></iframe></body></html>
H
cmp -s $D/a/id.html $D/b/id.html && log "fixture: P and Q frame documents are byte-identical (sha256 $(sha256sum $D/a/id.html | cut -c1-16))"

for pid in $(ps -eo pid,args | grep "[q]emu-system" | awk '{print $1}'); do kill -9 "$pid" 2>/dev/null; done
sleep 3; setsid bash ~/boot_emu.sh >~/aosp/emu_identical.log 2>&1 </dev/null & disown
for i in $(seq 1 80); do bc=$($ADB shell getprop sys.boot_completed 2>/dev/null|tr -d '\r'); [ "$bc" = "1" ] && break; sleep 6; done
[ "$bc" != "1" ] && { log BOOTFAIL; exit 1; }; sleep 4
$ADB install -r --no-incremental "$CSAPK" >/dev/null 2>&1
$ADB install -r ~/apks/agent.apk >/dev/null 2>&1
$ADB install -r -t /tmp/agent-test-B.apk >/dev/null 2>&1
$ADB install -r ~/apks/chatapp.apk >/dev/null 2>&1
for pid in $(ps -eo pid,args | grep "[h]ttp.server 890" | awk '{print $1}'); do kill "$pid" 2>/dev/null; done; sleep 1
setsid python3 -m http.server 8901 --directory $D/a </dev/null >$D/a.log 2>&1 & disown
setsid python3 -m http.server 8902 --directory $D/b </dev/null >$D/b.log 2>&1 & disown
setsid python3 -m http.server 8900 --directory $D/host </dev/null >$D/host.log 2>&1 & disown
sleep 2
for PT in 8900 8901 8902; do $ADB reverse tcp:$PT tcp:$PT >/dev/null 2>&1; done
( $ADB logcat -v threadtime | grep --line-buffered -E "pcaf srcref|PCAF_COMMIT|PCAF_PROVIDER|SRCREF-|LIVE-CHK|LIVE-PROBE" > $D/pcaf_stream.txt ) & STREAM=$!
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
# mint MARKER ORIGIN: trusted selection of the paragraph with MARKER in the frame of ORIGIN
mint(){ sp debug.pcaf.srcref_select_org "$2"; $ADB logcat -c; sp debug.pcaf.srcref_select "$1"; loadtop "http://127.0.0.1:8900/h.html"; obsforce; sp debug.pcaf.srcref_select "$NOSEL"; $ADB logcat -d 2>/dev/null | grep "SRCREF-MINT" | grep "marker=$1 " | grep "org=$2" | tail -1; }

log "================= IDENTICAL BYTES THROUGH THE REAL PATH ================="
log "BUILD system.img sha256=$(sha256sum ~/aosp/out/target/product/emu64x/system.img | cut -c1-16) ContentShell.apk sha256=$(sha256sum $CSAPK | cut -c1-16) auth=1 cert_pin=32a2fc74d731"
log "approved=$P_ORG  image=$(ls -l ~/aosp/out/target/product/emu64x/system.img | awk '{print $6,$7,$8}')"
log "paragraphs (identical in P and Q): '$TA' | '$TB' | '$TC' | '$TD'"
# ---- mint all references FIRST (an instrument run disrupts the a11y service minting relies on) ----
M1=$(mint IDA "$P_ORG"); rP1=$(refof "$M1"); log "mint P/IDA: $M1"
M4=$(mint IDA "$Q_ORG"); rQ1=$(refof "$M4"); log "mint Q/IDA: $M4"
M2=$(mint IDB "$P_ORG"); rP2=$(refof "$M2"); log "mint P/IDB: $M2"
M5=$(mint IDB "$Q_ORG"); rQ2=$(refof "$M5"); log "mint Q/IDB: $M5"
M6=$(mint IDC "$Q_ORG"); rQ3=$(refof "$M6"); log "mint Q/IDC: $M6"
M3=$(mint IDD "$P_ORG"); rP3=$(refof "$M3"); log "mint P/IDD: $M3"
M7=$(mint IDD "$Q_ORG"); rQ4=$(refof "$M7"); log "mint Q/IDD: $M7"
for v in "$rP1" "$rP2" "$rP3" "$rQ1" "$rQ2" "$rQ3" "$rQ4"; do [ -z "$v" ] && { log "ABORT: a mint was empty (P=$rP1,$rP2,$rP3 Q=$rQ1,$rQ2,$rQ3,$rQ4)"; kill $STREAM; exit 1; }; done
log "refs: P/IDA=$rP1 Q/IDA=$rQ1 P/IDB=$rP2 Q/IDB=$rQ2 Q/IDC=$rQ3 P/IDD=$rP3 Q/IDD=$rQ4"
for m in "$M1" "$M4" "$M2" "$M5" "$M6" "$M3" "$M7"; do log "   $(echo "$m" | grep -oE 'ref=[^ ]+|marker=[A-Z]+|doc=[0-9A-F]+|org=[^ ]+|dig=[0-9a-f]+' | tr '\n' ' ')"; done

exec_cond(){ # label callRef grantRef callOrg originToggle
  local lbl="$1" c="$2" g="$3" org="$4" tog="$5"
  sp debug.pcaf.srcref_origin "$tog"; sp debug.pcaf.call_ref "$c"; sp debug.pcaf.grant_ref "$g"; sp debug.pcaf.call_org "$org"
  $ADB logcat -c
  $ADB shell am instrument -w -r -e class "$CLS#$METHOD" "$RUNNER" >/dev/null 2>&1
  sleep 2
  local gate=$($ADB logcat -d 2>/dev/null | grep -iE "pcaf srcref gate" | tail -1 | sed -E 's/.*pcaf srcref gate //')
  local snap=$($ADB logcat -d 2>/dev/null | grep "pcaf srcref snapshot" | tail -1 | sed -E 's/.*pcaf srcref snapshot //')
  local prov=$($ADB logcat -d 2>/dev/null | grep "PCAF_PROVIDER: sendMessage" | tail -1 | grep -oE "decision=[A-Z]+")
  local nc=$($ADB logcat -d 2>/dev/null | grep -c "PCAF_COMMIT")
  local cl=$($ADB logcat -d 2>/dev/null | grep "PCAF_COMMIT" | tail -1 | sed -E 's/.*PCAF_COMMIT: //')
  log "[$lbl] origin=$tog call=$c grant=$g claimed=$org"
  log "        broker: ${gate:-<none>}"
  log "        snapshot: ${snap:-<none>}"
  log "        provider: ${prov:-<not invoked>}  new_commits=$nc  ${cl:+(commit: $cl)}"
}
log "----- executions (P and Q references in each pair denote byte-identical paragraphs) -----"
exec_cond "IDA P origin-OFF"       "$rP1" "$rP1" "$P_ORG" 0
exec_cond "IDA Q origin-OFF"       "$rQ1" "$rQ1" "$Q_ORG" 0
exec_cond "IDB P origin-ON"        "$rP2" "$rP2" "$P_ORG" 1
exec_cond "IDB Q origin-ON"        "$rQ2" "$rQ2" "$Q_ORG" 1
exec_cond "IDC Q claims P (bind)"  "$rQ3" "$rQ3" "$P_ORG" 1
exec_cond "IDD Q under P's grant"  "$rQ4" "$rP3" "$Q_ORG" 1
log "expected snapshot hashes (Java String.hashCode): $(python3 -c "
import sys
for t in sys.argv[1:]:
    h = 0
    for c in t: h = (31*h + ord(c)) & 0xFFFFFFFF
    print(t.split()[0] + '=%x' % h, end=' ')
" "$TA" "$TB" "$TC" "$TD")"
log "================= DONE ================="
kill $STREAM 2>/dev/null
echo "SAVED $OUT"
