// Adapter-level origin gate for Playwright MCP clicks.
// Resolves an MCP snapshot reference to its element and owning frame, then reads that frame's origin from one source:
//   tree : CDP Page.getFrameTree securityOrigin (own session for out-of-process frames, else the page session)
//   ctx  : CDP Runtime execution-context origin of the frame's current default context (same session choice)
// Policy (fixed, same as the paper's Table 4): approved = {H, P}; an opaque origin is never approved.
const { H, P } = require('./fixture.cjs');
const APPROVED = new Set([H, P]);
const opaque = o => o == null || o === '' || o === 'null' || o === '://';
const decide = o => (!opaque(o) && APPROVED.has(o)) ? 'admit' : 'withhold';

function findByName(node, name) {
  const f = node.frame;
  if ((f.name || '') === name) return f;
  for (const c of node.childFrames || []) { const r = findByName(c, name); if (r) return r; }
  return null;
}

async function frameOrigins(page, frame) {
  // Returns {tree, ctx, frameId, oopif}. Uses the frame's own CDP session if it is a separate target.
  const ctxEvents = [];
  let sess, oopif = false, fr;
  try {
    if (frame === page.mainFrame()) throw new Error('main');
    sess = await page.context().newCDPSession(frame);  // succeeds only for out-of-process frames
    oopif = true;
  } catch {
    sess = await page.context().newCDPSession(page);
  }
  try {
    await sess.send('Page.enable');
    const tree = (await sess.send('Page.getFrameTree')).frameTree;
    fr = oopif ? tree.frame : (frame === page.mainFrame() ? tree.frame : findByName(tree, frame.name()));
    sess.on('Runtime.executionContextCreated', e => ctxEvents.push(e.context));
    await sess.send('Runtime.enable');
    await new Promise(r => setTimeout(r, 150));
    const def = ctxEvents.filter(c => c.auxData && c.auxData.isDefault && fr && c.auxData.frameId === fr.id);
    return { tree: fr ? fr.securityOrigin : null, ctx: def.length ? def[def.length - 1].origin : null,
             frameId: fr ? fr.id : null, oopif };
  } finally { await sess.detach().catch(() => {}); }
}

async function resolveRef(page, ref) {
  // MCP 0.0.83 'target' is a snapshot reference or a selector; resolve it the same way.
  const loc = /^(f\d+)?e\d+$/.test(ref) ? page.locator(`aria-ref=${ref}`) : page.locator(ref);
  const handle = await loc.elementHandle({ timeout: 3000 });
  const frame = await handle.ownerFrame();
  const o = await frameOrigins(page, frame);
  return { frameName: frame === page.mainFrame() ? '(main)' : frame.name(), frameURL: frame.url(), ...o };
}

module.exports = { resolveRef, decide, APPROVED, opaque };
