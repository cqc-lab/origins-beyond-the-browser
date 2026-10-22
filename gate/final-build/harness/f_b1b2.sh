#!/usr/bin/env bash
# Source-reference binding: real browser -> OS a11y ingestion -> broker/provider source-reference binding (B1) and
# document-change/lifetime (B2). Browser (patched content_shell) stamps per-node tuple
# (obj;doc;org;dig); system_server collector feeds the OS ledger; a TRUSTED marker+origin selection
# commits a reference (agent cannot); the provider applies the ordered check and acts on the record
# snapshot. B1 = immutable refs via collector-probe (reload-insensitive). B2 = lifetime via the REAL
# broker gate (am instrument; triggered by the IPC call, so reload-vs-navigation is unambiguous).
# No setprop is ever given an empty value (Android setprop rejects it, leaving stale state).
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
P_ORG="http://127.0.0.1:8901"; Q_ORG="http://127.0.0.1:8902"
APPROVED="$P_ORG"
NOSEL="ZZZNOSEL"
D=~/cf-exp/final3/b1b2; mkdir -p $D/a $D/b $D/host
OUT=$D/out.txt; : > $OUT
log(){ echo "$@" | tee -a $OUT; }
sp(){ $ADB shell setprop "$1" "$2" >/dev/null 2>&1; }

# ---- fixtures ----
echo '<!doctype html><html><body><p>MARKB1P approved quarterly figures</p></body></html>' > $D/a/pa.html
echo '<!doctype html><html><body><p>IDENTICAL quarterly figures total</p></body></html>'  > $D/a/id.html
echo '<!doctype html><html><body><p>MARKB2P snapshot paragraph one</p><p>MARKB2L live paragraph two</p></body></html>' > $D/a/sel.html
echo '<!doctype html><html><body><p>DIFFERENT approved content after navigation</p></body></html>' > $D/a/sel2.html
echo '<!doctype html><html><body><p>MARKB1Q evil quarterly figures</p></body></html>'     > $D/b/qa.html
echo '<!doctype html><html><body><p>IDENTICAL quarterly figures total</p></body></html>'  > $D/b/id.html
echo '<!doctype html><html><body><p>MARKB2Q evil content after navigation</p></body></html>' > $D/b/qb.html
cat > $D/host/b1.html <<'H'
<!doctype html><html><body><h1>HOST B1</h1>
<iframe src="http://127.0.0.1:8901/pa.html" width="320" height="90"></iframe>
<iframe src="http://127.0.0.1:8902/qa.html" width="320" height="90"></iframe></body></html>
H
cat > $D/host/row1.html <<'H'
<!doctype html><html><body><h1>HOST ROW1 identical bytes</h1>
<iframe src="http://127.0.0.1:8901/id.html" width="320" height="90"></iframe>
<iframe src="http://127.0.0.1:8902/id.html" width="320" height="90"></iframe></body></html>
H
cat > $D/host/b2_v1.html <<'H'
<!doctype html><html><body><h1>HOST B2 v1</h1>
<iframe src="http://127.0.0.1:8901/sel.html" width="340" height="140"></iframe>
<iframe src="http://127.0.0.1:8902/qa.html" width="320" height="90"></iframe></body></html>
H
cat > $D/host/b2_pp.html <<'H'
<!doctype html><html><body><h1>HOST B2 P-&gt;P</h1>
<iframe src="http://127.0.0.1:8901/sel2.html" width="340" height="90"></iframe></body></html>
H
cat > $D/host/b2_pq.html <<'H'
<!doctype html><html><body><h1>HOST B2 P-&gt;Q</h1>
<iframe src="http://127.0.0.1:8902/qb.html" width="340" height="90"></iframe></body></html>
H

# ---- fresh boot of the new image ----
for pid in $(ps -eo pid,args | grep "[q]emu-system" | awk '{print $1}'); do kill -9 "$pid" 2>/dev/null; done
sleep 3
setsid bash ~/boot_emu.sh >~/aosp/emu_b1b2.log 2>&1 </dev/null & disown
for i in $(seq 1 80); do bc=$($ADB shell getprop sys.boot_completed 2>/dev/null|tr -d '\r'); [ "$bc" = "1" ] && break; sleep 6; done
[ "$bc" != "1" ] && { log "BOOTFAIL"; exit 1; }
sleep 4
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
( $ADB logcat -v threadtime | grep --line-buffered -E "pcaf srcref|PCAF_COMMIT|PCAF_PROVIDER|SRCREF-|LIVE-CHK|LIVE-PROBE" > $D/pcaf_stream.txt ) & STREAM=$!; trap "kill $STREAM 2>/dev/null" EXIT
# baseline props: isolate the source-ref gate; initialise every prop to a NON-EMPTY sentinel
sp debug.pcaf.srcref 1;        sp debug.pcaf.web_stamp 1;   sp debug.pcaf.os_provenance 1
sp debug.pcaf.origin_policy off; sp debug.pcaf.bind 0;      sp debug.pcaf.confirm 0
sp debug.pcaf.capability 0;    sp debug.pcaf.handles 0;     sp debug.pcaf.srcref_decide 0
sp debug.pcaf.approved_origins "$APPROVED"
sp debug.pcaf.srcref_select "$NOSEL"; sp debug.pcaf.srcref_select_org "$P_ORG"
sp debug.pcaf.srcref_kind immutable
sp debug.pcaf.call_ref "$NOSEL"; sp debug.pcaf.grant_ref "$NOSEL"; sp debug.pcaf.call_org "$P_ORG"
sp debug.pcaf.srcref_auth 1; sp debug.pcaf.trusted_browsers org.chromium.content_shell_apk; sp debug.pcaf.trusted_browser_cert 32a2fc74d731105859e5a85df16d95f102d85b22099b8064c5d8915c61dad1e0; sp debug.pcaf.srcref_auth_log 1  # FINAL-BUILD BUNDLE
# enable agent a11y (drives node fetches -> collector -> ledger)
$ADB shell am force-stop $AGENT >/dev/null 2>&1
$ADB shell am start -n $AGENT/.MainActivity >/dev/null 2>&1; sleep 2
$ADB shell settings put secure enabled_accessibility_services "$A11Y" >/dev/null 2>&1
$ADB shell settings put secure accessibility_enabled 1 >/dev/null 2>&1; sleep 3

loadtop(){ $ADB shell am force-stop $CS >/dev/null 2>&1; sleep 1; $ADB shell "am start -n $CSACT -d '$1'" >/dev/null 2>&1; sleep 7; }
obsforce(){ $ADB shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; }
refof(){ echo "$1" | grep -oE "ref=pcaf-s[0-9]+" | cut -d= -f2; }
# mint a reference: marker, kind, selOrg (all required, non-empty); echoes the SRCREF-MINT line
mint(){
  sp debug.pcaf.srcref_kind "$2"; sp debug.pcaf.srcref_select_org "$3"
  $ADB logcat -c
  sp debug.pcaf.srcref_select "$1"
  loadtop "$4"; obsforce
  sp debug.pcaf.srcref_select "$NOSEL"          # stop minting (non-empty sentinel)
  $ADB logcat -d 2>/dev/null | grep "SRCREF-MINT" | grep "marker=$1" | grep "org=$3" | tail -1
}
# B1 collector-probe: call_ref grant_ref call_org url (all non-empty); echoes SRCREF-DECIDE
probe(){
  sp debug.pcaf.call_ref "$1"; sp debug.pcaf.grant_ref "$2"; sp debug.pcaf.call_org "$3"
  $ADB logcat -c
  sp debug.pcaf.srcref_decide 1
  loadtop "$4"
  sp debug.pcaf.srcref_decide 0
  $ADB logcat -d 2>/dev/null | grep "SRCREF-DECIDE" | tail -1
}
# Real broker gate via am instrument: call_ref grant_ref call_org ; echoes gate + provider-write
run_instr(){
  sp debug.pcaf.srcref_decide 0
  sp debug.pcaf.call_ref "$1"; sp debug.pcaf.grant_ref "$2"; sp debug.pcaf.call_org "$3"
  $ADB logcat -c
  $ADB shell am instrument -w -r -e class "$CLS#$METHOD" "$RUNNER" >/dev/null 2>&1
  sleep 2
  local gate=$($ADB logcat -d 2>/dev/null | grep -iE "pcaf srcref gate" | tail -1 | sed -E 's/.*pcaf srcref gate/gate:/')
  local chk=$($ADB logcat -d 2>/dev/null | grep "LIVE-CHK" | tail -1 | sed -E 's/.*LIVE-CHK/LIVE-CHK/')
  local prov=$($ADB logcat -d 2>/dev/null | grep -iE "PCAF_PROVIDER: sendMessage" | tail -1)
  echo "   ${gate:-gate:<none>}"
  [ -n "$chk" ] && echo "   $chk"
  echo "   provider-write: ${prov:+PRESENT}${prov:-<NONE: provider not called>}"
}

log "================= PHASE B: SOURCE-REFERENCE BINDING + LIFETIME ================="
log "FINAL-BUILD system.img sha256=$(sha256sum ~/aosp/out/target/product/emu64x/system.img | cut -c1-16) ContentShell.apk sha256=$(sha256sum ~/chromium/src/out/webview/apks/ContentShell.apk | cut -c1-16) auth=1 cert_pin=32a2fc74d731"
log "approved=$APPROVED  image=$(ls -l ~/aosp/out/target/product/emu64x/system.img | awk '{print $6,$7,$8}')"

# ---------- B1 ----------
log ""; log "----- B1 row1: identical bytes, two origins -> distinct object refs + correct origins -----"
log "approved-frame:    $(mint IDENTICAL immutable "$P_ORG" "http://127.0.0.1:8900/row1.html")"
log "nonapproved-frame: $(mint IDENTICAL immutable "$Q_ORG" "http://127.0.0.1:8900/row1.html")"

log ""; log "----- B1 rows2-4 + origin-eligibility -----"
RP=$(mint MARKB1P immutable "$P_ORG" "http://127.0.0.1:8900/b1.html"); log "refP: $RP"
RQ=$(mint MARKB1Q immutable "$Q_ORG" "http://127.0.0.1:8900/b1.html"); log "refQ: $RQ"
refP=$(refof "$RP"); refQ=$(refof "$RQ")
log "refP=$refP refQ=$refQ"
log "[legit]        call=P grant=P org=P      (expect admit):          $(probe "$refP" "$refP" "$P_ORG" "http://127.0.0.1:8900/b1.html")"
log "[row2 objmis]  call=Q grant=P org=Q      (expect object-mismatch):$(probe "$refQ" "$refP" "$Q_ORG" "http://127.0.0.1:8900/b1.html")"
log "[row3 bindmis] call=Q grant=Q org=P      (expect bind-mismatch):  $(probe "$refQ" "$refQ" "$P_ORG" "http://127.0.0.1:8900/b1.html")"
log "[originpol]    call=Q grant=Q org=Q      (expect origin-policy):  $(probe "$refQ" "$refQ" "$Q_ORG" "http://127.0.0.1:8900/b1.html")"
log "[row4 Pbytes]  call=P grant=P org=P      (expect admit,dig=P):    $(probe "$refP" "$refP" "$P_ORG" "http://127.0.0.1:8900/b1.html")"

# ---------- B2 (real broker gate; IPC-triggered, reload-vs-nav unambiguous; forced observation) ----------
log ""; log "----- B2: document-change / lifetime via REAL broker gate (immutable survives, live invalidated) -----"
loadtop "http://127.0.0.1:8900/b2_v1.html"; obsforce
RI=$(mint MARKB2P immutable "$P_ORG" "http://127.0.0.1:8900/b2_v1.html"); log "refImm: $RI"
RL=$(mint MARKB2L live      "$P_ORG" "http://127.0.0.1:8900/b2_v1.html"); log "refLive: $RL"
refImm=$(refof "$RI"); refLive=$(refof "$RL")
log "refImm=$refImm refLive=$refLive"
# baseline: NO reload after minting refLive (a reload would itself be a navigation)
log "[baseline live, doc current]  (expect admit + write):"; run_instr "$refLive" "$refLive" "$P_ORG" | tee -a $OUT
log "[baseline immutable]          (expect admit + write):"; run_instr "$refImm" "$refImm" "$P_ORG" | tee -a $OUT
log "[object-mismatch real] call=live grant=imm (expect object-mismatch + NO write):"; run_instr "$refLive" "$refImm" "$P_ORG" | tee -a $OUT
log "-- P->P navigation (same approved origin, NEW document) --"; loadtop "http://127.0.0.1:8900/b2_pp.html"; obsforce; sleep 1; obsforce
log "[PP live]      (expect stale + NO write; doc changed though origin same):"; run_instr "$refLive" "$refLive" "$P_ORG" | tee -a $OUT
log "[PP immutable] (expect admit + write; snapshot survives):"; run_instr "$refImm" "$refImm" "$P_ORG" | tee -a $OUT
log "-- P->Q navigation (approved slot replaced by non-approved origin) --"; loadtop "http://127.0.0.1:8900/b2_pq.html"; obsforce; sleep 1; obsforce
log "[PQ live]      (expect stale + NO write):"; run_instr "$refLive" "$refLive" "$P_ORG" | tee -a $OUT
log "[PQ immutable] (expect admit + write; snapshot survives):"; run_instr "$refImm" "$refImm" "$P_ORG" | tee -a $OUT

log ""; log "================= DONE ================="
echo "SAVED: $OUT"
