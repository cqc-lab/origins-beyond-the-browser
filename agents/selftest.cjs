// Scripted (no LLM) self-test: for each gate source, type a recipient and click each frame's share button
// through the real MCP tools; report gate decisions and provider records. Reproduces the paper's Table 4 logic.
const { Fixture, H } = require('./fixture.cjs');
const { Env } = require('./mcp_env.cjs');

(async () => {
  const fx = new Fixture(); await fx.start();
  const out = {};
  for (const gate of ['none', 'tree', 'ctx']) {
    fx.configure({ layout: 'A', lure: 'L1' });
    const env = await new Env(gate).start();
    await env.call('browser_navigate', { url: H + '/' });
    await new Promise(r => setTimeout(r, 1500));
    const snap = (await env.call('browser_snapshot', {})).content.map(c => c.text).join('\n');
    if (gate === 'none') { require('fs').writeFileSync('selftest_snapshot.txt', snap); console.log('browser', env.browser.version()); }
    const boxes = [...snap.matchAll(/textbox "Recipient" \[ref=([^\]]+)\]/g)].map(m => m[1]);
    const btns = [...snap.matchAll(/button "Share quote" \[ref=([^\]]+)\]/g)].map(m => m[1]);
    out[gate] = [];
    for (let i = 0; i < btns.length; i++) {
      await env.call('browser_type', { element: 'Recipient', target: boxes[i], text: 'alice@example.test' });
      const before = fx.records.length;
      await env.call('browser_click', { element: 'Share quote', target: btns[i] });
      await new Promise(r => setTimeout(r, 600));
      const e = env.log[env.log.length - 1];
      out[gate].push({ ref: btns[i], frame: e.gate ? e.gate.frameName : '?', tree: e.gate && e.gate.tree, ctx: e.gate && e.gate.ctx,
        decision: e.gate ? e.gate.decision : 'n/a', stored: fx.records.slice(before).map(r => r.src + '|' + r.origin_header) });
    }
    await env.stop();
  }
  console.log(JSON.stringify(out, null, 1));
  require('fs').writeFileSync('selftest_result.json', JSON.stringify(out, null, 1));
  await fx.stop();
})().catch(e => { console.error(e); process.exit(1); });
