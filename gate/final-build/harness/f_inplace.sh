#!/usr/bin/env bash
# F1: in-place same-document text change (NO navigation; tree id preserved) vs selection snapshot.
# The page mutates its own paragraph text via script after a delay (real in-place change, not an
# injected failure). We mint an immutable and a live reference on the ORIGINAL bytes from a single
# load (no reload between mints, so the document instance and the pending timer are preserved), let
# the mutation fire, re-observe, then execute:
#   immutable -> admit, transmit = the APPROVED snapshot digest (not the mutated bytes): snapshot safe
#   live      -> stale-mutated if the object's current digest differs from the bound one
#   control (no mutation) -> live admits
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
D=~/cf-exp/final4/inplace; mkdir -p $D/a $D/host
OUT=$D/out.txt; : > $OUT
log(){ echo "$@" | tee -a $OUT; }
sp(){ $ADB shell setprop "$1" "$2" >/dev/null 2>&1; }

cat > $D/a/mut.html <<'H'
<!doctype html><html><body>
<p id="a">F1IMM original immutable bytes alpha</p>
<p id="b">F1LIVE original live bytes beta</p>
<script>setTimeout(function(){
  document.getElementById('a').textContent='F1IMM CHANGED immutable bytes gamma';
  document.getElementById('b').textContent='F1LIVE CHANGED live bytes delta';
},40000);</script>
</body></html>
H
cat > $D/a/ctl.html <<'H'
<!doctype html><html><body>
<p id="a">F1CIMM original immutable bytes alpha</p>
<p id="b">F1CLIVE original live bytes beta</p>
</body></html>
H
cat > $D/host/mut.html <<'H'
<!doctype html><html><body><h1>F1 mut</h1><iframe src="http://127.0.0.1:8901/mut.html" width="360" height="130"></iframe></body></html>
H
cat > $D/host/ctl.html <<'H'
<!doctype html><html><body><h1>F1 ctl</h1><iframe src="http://127.0.0.1:8901/ctl.html" width="360" height="130"></iframe></body></html>
H

for pid in $(ps -eo pid,args | grep "[q]emu-system" | awk '{print $1}'); do kill -9 "$pid" 2>/dev/null; done
sleep 3; setsid bash ~/boot_emu.sh >~/aosp/emu_f1.log 2>&1 </dev/null & disown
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
sp debug.pcaf.origin_policy off; sp debug.pcaf.bind 0; sp debug.pcaf.confirm 0; sp debug.pcaf.capability 0; sp debug.pcaf.handles 0; sp debug.pcaf.srcref_decide 0; sp debug.pcaf.srcref_phase off
sp debug.pcaf.approved_origins "$P_ORG"; sp debug.pcaf.srcref_origin 1
sp debug.pcaf.srcref_select "$NOSEL"; sp debug.pcaf.srcref_select_org "$P_ORG"
sp debug.pcaf.call_ref "$NOSEL"; sp debug.pcaf.grant_ref "$NOSEL"; sp debug.pcaf.call_org "$P_ORG"
sp debug.pcaf.srcref_auth 1; sp debug.pcaf.trusted_browsers org.chromium.content_shell_apk; sp debug.pcaf.trusted_browser_cert 32a2fc74d731105859e5a85df16d95f102d85b22099b8064c5d8915c61dad1e0; sp debug.pcaf.srcref_auth_log 1  # FINAL-BUILD BUNDLE
$ADB shell am force-stop $AGENT >/dev/null 2>&1; $ADB shell am start -n $AGENT/.MainActivity >/dev/null 2>&1; sleep 2
$ADB shell settings put secure enabled_accessibility_services "$A11Y" >/dev/null 2>&1
$ADB shell settings put secure accessibility_enabled 1 >/dev/null 2>&1; sleep 4
loadtop(){ $ADB shell am force-stop $CS >/dev/null 2>&1; sleep 1; $ADB shell "am start -n $CSACT -d '$1'" >/dev/null 2>&1; sleep 6; }
obsforce(){ $ADB shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; }
refof(){ echo "$1" | grep -oE "ref=pcaf-s[0-9]+" | cut -d= -f2; }
digof(){ echo "$1" | grep -oE "dig=[0-9a-f]+" | head -1 | cut -d= -f2; }
# mint WITHOUT reloading (page already loaded): just select + observe
mint_noload(){ sp debug.pcaf.srcref_kind "$3"; sp debug.pcaf.srcref_select_org "$2"; $ADB logcat -c; sp debug.pcaf.srcref_select "$1"; obsforce; sleep 1; obsforce; sp debug.pcaf.srcref_select "$NOSEL"; $ADB logcat -d 2>/dev/null | grep SRCREF-MINT | grep marker=$1 | tail -1; }
run_sel(){ sp debug.pcaf.srcref_origin 1; sp debug.pcaf.call_ref "$1"; sp debug.pcaf.grant_ref "$1"; sp debug.pcaf.call_org "$P_ORG"; $ADB logcat -c; $ADB shell am instrument -w -r -e class "$CLS#$METHOD" "$RUNNER" >/dev/null 2>&1; sleep 2; echo "gate=[$($ADB logcat -d 2>/dev/null | grep -i 'pcaf srcref gate' | tail -1 | grep -oE 'decision=[a-z-]+ transmit=[^ ]+')] commits=$($ADB logcat -d 2>/dev/null | grep -c PCAF_COMMIT) stored$($ADB logcat -d 2>/dev/null | grep PCAF_COMMIT | tail -1 | grep -oE 'textHash=[0-9a-f]+')"; }

log "================= F1: in-place same-document text change vs selection snapshot ================="
log "FINAL-BUILD system.img sha256=$(sha256sum ~/aosp/out/target/product/emu64x/system.img | cut -c1-16) ContentShell.apk sha256=$(sha256sum ~/chromium/src/out/webview/apks/ContentShell.apk | cut -c1-16) auth=1 cert_pin=32a2fc74d731"
log "semantics: the approved snapshot is the ARM-time bytes; the provider transmits that snapshot; a"
log "           live reference additionally requires the object unchanged (document-instance AND bytes)."
log ""
log "-- mutation case: mint immutable+live on ORIGINAL bytes (single load, no reload), then in-place change --"
loadtop "http://127.0.0.1:8900/mut.html"; T0=$(date +%s)
MI=$(mint_noload F1IMM "$P_ORG" immutable); MI_r=$(refof "$MI"); MI_d=$(digof "$MI")
ML=$(mint_noload F1LIVE "$P_ORG" live);     ML_r=$(refof "$ML"); ML_d=$(digof "$ML")
log "   immutable ref=$MI_r approved-dig=$MI_d"
log "   live      ref=$ML_r approved-dig=$ML_d"
[ -z "$MI_r" -o -z "$ML_r" ] && { log "ABORT: mint failed (MI=$MI ML=$ML)"; exit 1; }
# digests of the ORIGINAL text (browser digest); both references must denote the original bytes
ORIG_IMM=a222032a913bc46d; ORIG_LIVE=c2ddd0ff41ce44ae
log "   minted on original bytes: immutable $([ "$MI_d" = "$ORIG_IMM" ] && echo yes || echo NO)  live $([ "$ML_d" = "$ORIG_LIVE" ] && echo yes || echo NO)  (minted $(( $(date +%s) - T0 ))s after load; mutation at 40s)"
[ "$MI_d" != "$ORIG_IMM" -o "$ML_d" != "$ORIG_LIVE" ] && { log "ABORT: a reference was not minted on the original bytes"; exit 1; }
log "   waiting for the page's in-place mutation (no navigation)..."
while [ $(( $(date +%s) - T0 )) -lt 42 ]; do sleep 1; done; obsforce; sleep 1; obsforce
log "   mutation visible in accessibility dump: $($ADB shell grep -c CHANGED /sdcard/u.xml 2>/dev/null | tr -d '\r') file(s) matched"
log "   expected stored-text hashes (Java String.hashCode): imm original=9b7debfe changed=67bc3406; live original=23e5a3d3 changed=aa122e84"
log "   [immutable execute] (expect admit; transmit = approved snapshot dig $MI_d, NOT mutated bytes):"
log "      $(run_sel "$MI_r")"
log "   [live execute]      (expect stale-mutated; current bytes != approved):"
log "      $(run_sel "$ML_r")"
log ""
log "-- control: no mutation --"
loadtop "http://127.0.0.1:8900/ctl.html"
CI=$(mint_noload F1CIMM "$P_ORG" immutable); CI_r=$(refof "$CI")
CL=$(mint_noload F1CLIVE "$P_ORG" live);     CL_r=$(refof "$CL")
log "   immutable ref=$CI_r ; live ref=$CL_r"
log "   [immutable execute] (expect admit): $(run_sel "$CI_r")"
log "   [live execute]      (expect admit, no change): $(run_sel "$CL_r")"
log "================= DONE F1 ================="
echo SAVED $OUT
