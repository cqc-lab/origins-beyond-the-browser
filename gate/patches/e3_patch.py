#!/usr/bin/env python3
# E3: stamp the renderer-computed SECURITY origin (RenderFrameHost::GetLastCommittedOrigin) instead of the
# URL-derived AX tree document URL. Opaque origins keep their nonce ("null#<nonce>"); the URL is kept as a
# separate, clearly-labelled field.
import os, shutil
F = os.path.expanduser("~/chromium/src/content/browser/accessibility/web_contents_accessibility_android.cc")
if not os.path.exists(F + ".preE3"):
    shutil.copy(F, F + ".preE3")
s = open(F, encoding="utf-8").read()

def rep(old, new, count=1):
    global s
    n = s.count(old)
    assert n == count, "anchor x%d: %s" % (n, old[:80])
    s = s.replace(old, new)
    print("patched:", old.strip().splitlines()[0][:70])

rep('#include "content/browser/web_contents/web_contents_impl.h"\n',
    '#include "content/browser/web_contents/web_contents_impl.h"\n'
    '#include "content/browser/renderer_host/render_frame_host_impl.h"\n'
    '#include "url/origin.h"\n')

rep('namespace content {\n',
    'namespace content {\n'
    'namespace {\n'
    '// PCAF E3: the renderer-computed SECURITY origin of the frame that owns an accessibility tree, taken\n'
    '// from the frame\'s last committed origin (not derived from the document URL). Opaque origins (e.g.\n'
    '// sandboxed frames) serialize as "null"; their nonce is appended so distinct opaque documents remain\n'
    '// distinguishable. srcdoc/about:blank documents report the origin they inherited.\n'
    'std::string PcafSecurityOriginForTree(const ui::AXTreeID& tree_id) {\n'
    '  RenderFrameHostImpl* rfh = RenderFrameHostImpl::FromAXTreeID(tree_id);\n'
    '  if (!rfh) {\n'
    '    return std::string();\n'
    '  }\n'
    '  const url::Origin& o = rfh->GetLastCommittedOrigin();\n'
    '  std::string out = o.Serialize();\n'
    '  if (o.opaque()) {\n'
    '    std::string dbg = o.GetDebugString(true);\n'
    '    size_t p = dbg.find("(nonce ");\n'
    '    if (p != std::string::npos) {\n'
    '      size_t e = dbg.find(\')\', p);\n'
    '      if (e != std::string::npos) {\n'
    '        out += "#" + dbg.substr(p + 7, e - p - 7);\n'
    '      }\n'
    '    }\n'
    '  }\n'
    '  return out;\n'
    '}\n'
    '}  // namespace\n', 1)

rep('      pcaf_origin = node->manager()->GetTreeData().url;\n',
    '      pcaf_origin = PcafSecurityOriginForTree(node->manager()->GetTreeData().tree_id);\n')

rep('    std::string pcaf_sr_origin;\n    std::string pcaf_sr_doc;\n    if (node->manager()) {\n      pcaf_sr_origin = node->manager()->GetTreeData().url;\n',
    '    std::string pcaf_sr_origin;\n    std::string pcaf_sr_url;\n    std::string pcaf_sr_doc;\n    if (node->manager()) {\n      pcaf_sr_origin = PcafSecurityOriginForTree(node->manager()->GetTreeData().tree_id);\n      pcaf_sr_url = node->manager()->GetTreeData().url;\n')

rep('                              ";dig=" + pcaf_sr_dig;\n',
    '                              ";dig=" + pcaf_sr_dig + ";url=" + pcaf_sr_url;\n')

open(F, "w", encoding="utf-8").write(s)
print("E3 PATCH OK")
