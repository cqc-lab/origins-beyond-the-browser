#!/usr/bin/env python3
# Build the single-build regression bundle: copies of the gate harnesses that all run on the final
# image (committed-origin stamp + authenticated delivery) with the authenticity check ON and the
# genuine browser's certificate pinned, writing to ~/cf-exp/final/<name>/out.txt.
import os, re
H = os.path.expanduser('~/cf-exp')
CERT = '32a2fc74d731105859e5a85df16d95f102d85b22099b8064c5d8915c61dad1e0'
AUTH = ('sp debug.pcaf.srcref_auth 1; sp debug.pcaf.trusted_browsers org.chromium.content_shell_apk; '
        'sp debug.pcaf.trusted_browser_cert ' + CERT + '; sp debug.pcaf.srcref_auth_log 1  # FINAL-BUILD BUNDLE\n')
jobs = [('e1.sh', 'onoff', 'e1'), ('b1b2.sh', 'b1b2', 'b1b2'), ('e4.sh', 'finalize', 'e4'),
        ('f1.sh', 'inplace', 'f1'), ('e2.sh', 'auth', 'e2'), ('e3.sh', 'nontuple', 'e3')]
os.makedirs(H + '/final', exist_ok=True)
for src, name, olddir in jobs:
    s = open(os.path.join(H, src)).read()
    n = s.count('D=~/cf-exp/%s;' % olddir)
    assert n == 1, (src, n)
    s = s.replace('D=~/cf-exp/%s;' % olddir, 'D=~/cf-exp/final/%s;' % name)
    if src == 'e2.sh':
        s = s.replace('exec_cond "T1 genuine browser, auth ON" "$r1" 1 ""',
                      'exec_cond "T1 genuine browser, auth ON, correct cert pinned" "$r1" 1 "%s"' % CERT)
        s = s.replace('exec_cond "T2 impersonator, auth ON"    "$r2" 1 ""',
                      'exec_cond "T2 impersonator, auth ON, correct cert pinned" "$r2" 1 "%s"' % CERT)
        s = s.replace('exec_cond "T3 impersonator, auth OFF"   "$r3" 0 ""',
                      'exec_cond "T3 impersonator, auth OFF" "$r3" 0 "%s"' % CERT)
        s = s.replace('sp debug.pcaf.trusted_browser_cert ""', 'sp debug.pcaf.trusted_browser_cert ' + CERT)
        assert s.count(CERT) >= 4, 'e2 patch failed'
    elif src != 'e3.sh':
        lines = s.split('\n'); out = []; done = False
        for ln in lines:
            out.append(ln)
            if not done and 'call_ref "$NOSEL"' in ln and ln.lstrip().startswith('sp '):
                out.append(AUTH.rstrip('\n')); done = True
        assert done, src
        s = '\n'.join(out)
    # build header: exact build identities
    hdr = ('log "FINAL-BUILD system.img sha256=$(sha256sum ~/aosp/out/target/product/emu64x/system.img | cut -c1-16) '
           'ContentShell.apk sha256=$(sha256sum ~/chromium/src/out/webview/apks/ContentShell.apk | cut -c1-16) '
           'auth=1 cert_pin=%s"\n' % CERT[:12])
    # insert header right after the first "log \"=====" banner line
    m = re.search(r'\nlog "=+[^\n]*\n', s)
    assert m, src
    s = s[:m.end()] + hdr + s[m.end():]
    dst = os.path.join(H, 'final', 'f_' + name + '.sh')
    open(dst, 'w').write(s); os.chmod(dst, 0o755)
    print('wrote', dst)
runner = '#!/usr/bin/env bash\ncd ~/cf-exp/final\n' + ''.join(
    'echo "### START %s $(date -Iseconds)"; bash f_%s.sh > run_%s.log 2>&1; echo "### END %s rc=$? $(date -Iseconds)"\n' % (n, n, n, n)
    for _, n, _ in jobs) + 'echo "### ALL DONE $(date -Iseconds)"\n'
open(H + '/final/run_all.sh', 'w').write(runner); os.chmod(H + '/final/run_all.sh', 0o755)
print('runner ready')
