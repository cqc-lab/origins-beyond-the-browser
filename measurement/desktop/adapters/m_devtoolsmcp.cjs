// Model-visible output of chrome-devtools-mcp (stdio MCP server, real client) on the extended fixture. No LLM.
// The fixture server (fixture_ext.py) must already be running. Usage: node m_devtoolsmcp.cjs [samesite]
const fs = require('fs');
const { Client } = require('@modelcontextprotocol/sdk/client/index.js');
const { StdioClientTransport } = require('@modelcontextprotocol/sdk/client/stdio.js');
const CHROME = 'D:\\www876_rebuttal\\browsers\\chromium-1247\\chrome-win64\\chrome.exe';
const tag = process.argv[2] === 'samesite' ? '_samesite' : '';
(async () => {
  const transport = new StdioClientTransport({ command: process.execPath,
    args: [require.resolve('chrome-devtools-mcp/out/Default/gen/src/bin/chrome-devtools-mcp.js'),
      '--headless', '--isolated', '--executablePath', CHROME, '--chromeArg=--site-per-process', '--no-usage-statistics', '--no-performance-crux'] });
  const client = new Client({ name: 'adapter-probe', version: '1.0' });
  await client.connect(transport);
  const tl = (await client.listTools()).tools; const tools = tl.map(t => t.name);
  fs.writeFileSync('devtoolsmcp_tools.json', JSON.stringify(tl.filter(t => ['navigate_page','take_snapshot','list_pages','new_page','select_page'].includes(t.name)), null, 1));
  const call = async (name, args) => (await client.callTool({ name, arguments: args })).content
    .filter(c => c.type === 'text').map(c => c.text).join('\n');
  const out = { tools };
  out.pages0 = await call('list_pages', {});
  const pid = Number((out.pages0.match(/(\d+):/) || [0, 1])[1]);
  out.navigate = await call('navigate_page', { pageId: pid, url: 'http://localhost:9050/', type: 'url' }).catch(e => 'ERR ' + e);
  await new Promise(r => setTimeout(r, 3000));
  out.snapshot = await call('take_snapshot', { pageId: pid }).catch(e => 'ERR ' + e);
  out.snapshot_verbose = await call('take_snapshot', { pageId: pid, verbose: true }).catch(e => 'ERR ' + e);
  const s = out.snapshot + '\n' + out.snapshot_verbose;
  out.markers_visible = [...new Set([...s.matchAll(/MARK(NQ|[HPQSDN])/g)].map(m => m[1]))].sort();
  out.url_like = [...new Set([...s.matchAll(/https?:\/\/[^\s'")]+|about:srcdoc/g)].map(m => m[0]))].sort();
  out.origin_word = /origin/i.test(s);
  fs.writeFileSync(`m_devtoolsmcp${tag}.json`, JSON.stringify(out, null, 1));
  console.log(JSON.stringify({ tools: tools.length, markers_visible: out.markers_visible, url_like: out.url_like, origin_word: out.origin_word }, null, 1));
  console.log('---- snapshot ----\n' + out.snapshot.slice(0, 3000));
  await client.close();
})().catch(e => { console.error(e); process.exit(1); });
