#!/usr/bin/env bash
# E1-Android on the research AOSP image (WebView 145, framework instrumentation OFF): non-tuple origins
# (sandbox/srcdoc/nested) through the public-API a11ydump collector. Ground truth = Origin header + self.origin.
set +e
ADB=~/aosp/out/host/linux-x86/bin/adb; export ANDROID_SERIAL=emulator-5554
SHELL_PKG=org.chromium.webview_shell; SHELL_ACT=$SHELL_PKG/.WebViewBrowserActivity
A11Y=com.example.a11ydump/com.example.a11ydump.WebOriginDumpService
D=~/cf-exp/e1a; OUT=$D/out_aosp.txt; : > $OUT; : > $D/origin_log.jsonl
log(){ echo "$@" | tee -a $OUT; }
sp(){ $ADB shell setprop "$1" "$2" >/dev/null 2>&1; }
for p in srcref web_stamp os_provenance bind confirm capability handles extras; do sp debug.pcaf.$p 0; done
$ADB install -r -g ~/apks/a11ydump.apk 2>&1 | tail -1
pkill -f "srv.py 890" 2>/dev/null; pkill -f "http.server 890" 2>/dev/null; sleep 1
for p in 8900 8901 8902; do case $p in 8900) dir=host;; 8901) dir=a;; 8902) dir=b;; esac; setsid python3 $D/srv.py $p $D/$dir $D/origin_log.jsonl </dev/null >/dev/null 2>&1 & disown; done
sleep 2
for p in 8900 8901 8902; do $ADB reverse tcp:$p tcp:$p >/dev/null 2>&1; done
$ADB shell settings put secure enabled_accessibility_services "$A11Y" >/dev/null 2>&1
$ADB shell settings put secure accessibility_enabled 1 >/dev/null 2>&1; sleep 2
log "================= E1-Android (research image, instrumentation OFF): non-tuple origins ================="
log "WebView provider: $($ADB shell dumpsys webviewupdate 2>/dev/null | grep -i 'Current WebView package' | tr -d '\r')"
log "Android: release=$($ADB shell getprop ro.build.version.release|tr -d '\r') sdk=$($ADB shell getprop ro.build.version.sdk|tr -d '\r') fingerprint=$($ADB shell getprop ro.build.fingerprint|tr -d '\r')"
log "pcaf props: $(for p in srcref web_stamp os_provenance handles; do echo -n "$p=$($ADB shell getprop debug.pcaf.$p|tr -d '\r') "; done)"
$ADB shell am force-stop $SHELL_PKG >/dev/null 2>&1; sleep 1
$ADB shell am start -n $SHELL_ACT -d "http://127.0.0.1:8900/host.html" >/dev/null 2>&1; sleep 8
$ADB logcat -c
$ADB shell am start -n $SHELL_ACT -d "http://127.0.0.1:8900/host.html" >/dev/null 2>&1; sleep 10
$ADB shell uiautomator dump /sdcard/e1a.xml >/dev/null 2>&1; $ADB pull /sdcard/e1a.xml $D/uiautomator_aosp.xml >/dev/null 2>&1
log ""; log "--- A11YDUMP marker nodes ---"
$ADB logcat -d 2>/dev/null | grep "A11YDUMP" | grep -iE "MARKP|MARKQ|MARKS|MARKD|MARKN|HOSTMARK" | sed -E 's/^.*A11YDUMP: //' | sort -u | tee -a $OUT
log ""; log "--- iframe/rootWebArea boundary nodes ---"
$ADB logcat -d 2>/dev/null | grep "A11YDUMP" | grep -iE "chromeRole=(iframe|rootWebArea)" | sed -E 's/^.*A11YDUMP: //' | sort -u | tee -a $OUT | head -30
HITS=$($ADB logcat -d 2>/dev/null | grep "A11YDUMP" | grep -icE "weborigin|srcref|securityorigin|documenturl|[^a-z]origin=")
log ""; log "origin-key occurrences across dumped webview_shell nodes: $HITS"
log "--- distinct extras keys on webview_shell nodes ---"
$ADB logcat -d 2>/dev/null | grep "A11YDUMP" | grep -oE "extras\{[^}]*\}" | grep -oE "[A-Za-z_:.]+=" | sort -u | tr '\n' ' ' | tee -a $OUT; echo
log ""; log "--- URL-bearing values in any dumped node ---"
$ADB logcat -d 2>/dev/null | grep "A11YDUMP" | grep -oE "https?://[^ |}]+" | sort | uniq -c | tee -a $OUT
log ""; log "--- ground truth: server-side Origin header + in-document self.origin ---"
cat $D/origin_log.jsonl | tee -a $OUT
$ADB logcat -d 2>/dev/null | grep "A11YDUMP" > $D/a11ydump_full_aosp.log
log "================= DONE E1-Android (research image) ================="
