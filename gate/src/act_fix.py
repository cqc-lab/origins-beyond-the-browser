#!/usr/bin/env python3
# Chromium stamp: add the document's lifecycle state. act=1 iff the RenderFrameHost that owns the
# accessibility tree is the active (current) document of its frame; a document in the back/forward
# cache or pending deletion reports act=0, and an unknown tree reports act=0. Lets the OS reject a
# live reference whose document is no longer current even when its nodes are still reachable.
import os
F = os.path.expanduser('~/chromium/src/content/browser/accessibility/web_contents_accessibility_android.cc')
s = open(F, encoding='utf-8').read()

old_helper_end = '''  return out;
}
}  // namespace
'''
new_helper_end = '''  return out;
}

// PCAF: lifecycle of the document that owns an accessibility tree ("1" = active document of its
// frame; "0" = back/forward-cached, pending deletion, or unknown).
std::string PcafActiveForTree(const ui::AXTreeID& tree_id) {
  RenderFrameHostImpl* rfh = RenderFrameHostImpl::FromAXTreeID(tree_id);
  return (rfh && rfh->IsActive()) ? "1" : "0";
}
}  // namespace
'''
assert s.count(old_helper_end) == 1, 'helper anchor'
s = s.replace(old_helper_end, new_helper_end)

old_ref = '''    std::string pcaf_sr_ref = "obj=" + std::to_string(node->GetUniqueId()) +
                              ";doc=" + pcaf_sr_doc + ";org=" + pcaf_sr_origin +
                              ";dig=" + pcaf_sr_dig + ";url=" + pcaf_sr_url;'''
new_ref = '''    std::string pcaf_sr_act = "0";
    if (node->manager()) {
      pcaf_sr_act = PcafActiveForTree(node->manager()->GetTreeData().tree_id);
    }
    std::string pcaf_sr_ref = "obj=" + std::to_string(node->GetUniqueId()) +
                              ";doc=" + pcaf_sr_doc + ";org=" + pcaf_sr_origin +
                              ";dig=" + pcaf_sr_dig + ";act=" + pcaf_sr_act +
                              ";url=" + pcaf_sr_url;'''
assert s.count(old_ref) == 1, 'ref anchor'
s = s.replace(old_ref, new_ref)
open(F, 'w', encoding='utf-8').write(s)
print('ACT FIX OK')
