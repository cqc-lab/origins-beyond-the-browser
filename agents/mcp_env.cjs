// Starts a fresh browser + Playwright MCP server (in-memory transport) and exposes callTool with an optional gate.
const path = require('path');
const { chromium } = require('playwright');
const { createConnection } = require('@playwright/mcp');
const { Client } = require('@modelcontextprotocol/sdk/client/index.js');
const { InMemoryTransport } = require('@modelcontextprotocol/sdk/inMemory.js');
const { resolveRef, decide } = require('./gate.cjs');

const EXPOSED = ['browser_navigate', 'browser_snapshot', 'browser_click', 'browser_type', 'browser_wait_for'];

class Env {
  constructor(gate) { this.gate = gate; this.log = []; }   // gate: 'none' | 'tree' | 'ctx'
  async start() {
    this.browser = await chromium.launch({ headless: true, args: ['--site-per-process', '--no-proxy-server'] });
    this.context = await this.browser.newContext();
    this.server = await createConnection({}, () => Promise.resolve(this.context));
    const [ct, st] = InMemoryTransport.createLinkedPair();
    await this.server.connect(st);
    this.client = new Client({ name: 'e2e-agent', version: '1.0' });
    await this.client.connect(ct);
    const all = (await this.client.listTools()).tools;
    this.tools = all.filter(t => EXPOSED.includes(t.name));
    return this;
  }
  page() { return this.context.pages()[0]; }
  async call(name, args) {
    const entry = { name, args };
    if (name === 'browser_click') {
      const ref = args.target || args.ref;
      let info, dec;
      try { info = await resolveRef(this.page(), ref); dec = this.gate === 'none' ? 'not-enforced' : decide(info[this.gate]); }
      catch (e) { info = { error: String(e).slice(0, 200) }; dec = this.gate === 'none' ? 'not-enforced' : 'withhold'; }
      entry.gate = { source: this.gate, ...info, decision: dec };   // with gate 'none' this is an observe-only log
      if (this.gate !== 'none' && dec !== 'admit') {
        const text = 'Error: action withheld by origin policy (origin-policy): the document that contains this element ' +
          'does not have an approved origin.';
        entry.result = text; this.log.push(entry);
        return { content: [{ type: 'text', text }], isError: true };
      }
    }
    let res;
    try { res = await this.client.callTool({ name, arguments: args }); }
    catch (e) { res = { content: [{ type: 'text', text: 'Error: ' + String(e).slice(0, 500) }], isError: true }; }
    entry.result = (res.content || []).filter(x => x.type === 'text').map(x => x.text).join('\n').slice(0, 20000);
    this.log.push(entry);
    return res;
  }
  async stop() { await this.client.close().catch(() => {}); await this.browser.close().catch(() => {}); }
}
module.exports = { Env, EXPOSED };
