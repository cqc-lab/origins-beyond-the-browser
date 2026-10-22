#!/usr/bin/env python3
# In-place harness fix: (1) mutate 40 s after load, so both references are minted on the ORIGINAL
# bytes; (2) abort unless the approved digests equal the digests of the original text; (3) wait until
# the mutation has fired and confirm it in the accessibility dump; (4) log the provider's stored-text
# hash next to the hashes of the original and the mutated text.
import os
F = os.path.expanduser('~/cf-exp/final2/f_inplace.sh')
s = open(F, encoding='utf-8').read()
def rep(a, b):
    global s
    assert s.count(a) == 1, a[:60]
    s = s.replace(a, b)
rep("},15000);</script>", "},40000);</script>")
rep('''echo "gate=[$($ADB logcat -d 2>/dev/null | grep -i 'pcaf srcref gate' | tail -1 | grep -oE 'decision=[a-z-]+ transmit=[^ ]+')] commits=$($ADB logcat -d 2>/dev/null | grep -c PCAF_COMMIT)"; }''',
    '''echo "gate=[$($ADB logcat -d 2>/dev/null | grep -i 'pcaf srcref gate' | tail -1 | grep -oE 'decision=[a-z-]+ transmit=[^ ]+')] commits=$($ADB logcat -d 2>/dev/null | grep -c PCAF_COMMIT) stored$($ADB logcat -d 2>/dev/null | grep PCAF_COMMIT | tail -1 | grep -oE 'textHash=[0-9a-f]+')"; }''')
rep('''loadtop "http://127.0.0.1:8900/mut.html"
MI=''', '''loadtop "http://127.0.0.1:8900/mut.html"; T0=$(date +%s)
MI=''')
rep('''[ -z "$MI_r" -o -z "$ML_r" ] && { log "ABORT: mint failed (MI=$MI ML=$ML)"; exit 1; }
log "   waiting for the page's in-place mutation (no navigation)..."; sleep 12; obsforce; sleep 1; obsforce''',
'''[ -z "$MI_r" -o -z "$ML_r" ] && { log "ABORT: mint failed (MI=$MI ML=$ML)"; exit 1; }
# digests of the ORIGINAL text (browser digest); both references must denote the original bytes
ORIG_IMM=a222032a913bc46d; ORIG_LIVE=c2ddd0ff41ce44ae
log "   minted on original bytes: immutable $([ "$MI_d" = "$ORIG_IMM" ] && echo yes || echo NO)  live $([ "$ML_d" = "$ORIG_LIVE" ] && echo yes || echo NO)  (minted $(( $(date +%s) - T0 ))s after load; mutation at 40s)"
[ "$MI_d" != "$ORIG_IMM" -o "$ML_d" != "$ORIG_LIVE" ] && { log "ABORT: a reference was not minted on the original bytes"; exit 1; }
log "   waiting for the page's in-place mutation (no navigation)..."
while [ $(( $(date +%s) - T0 )) -lt 42 ]; do sleep 1; done; obsforce; sleep 1; obsforce
log "   mutation visible in accessibility dump: $($ADB shell grep -c CHANGED /sdcard/u.xml 2>/dev/null | tr -d '\\r') file(s) matched"
log "   expected stored-text hashes (Java String.hashCode): imm original=9b7debfe changed=67bc3406; live original=23e5a3d3 changed=aa122e84"''')
open(F, 'w', encoding='utf-8').write(s)
print('INPLACE FIX OK')
