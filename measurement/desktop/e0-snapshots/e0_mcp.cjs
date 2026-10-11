// E0: same fixture, @playwright/mcp browser_snapshot vs raw ariaSnapshot (Node)
const http=require('http'), path=require('path');
const base=process.env.PROBE_BASE;
const req=require('module').createRequire(path.join(base,'mcp/package.json'));
const { chromium }=req('playwright');
const { createConnection }=req('@playwright/mcp');
const { Client }=req('@modelcontextprotocol/sdk/client/index.js');
const { InMemoryTransport }=req('@modelcontextprotocol/sdk/inMemory.js');
const PAGES={
 8910:'<!doctype html><html><body><h1>HOST top</h1><p>HOSTMARK top-approved</p><iframe src="http://127.0.0.1:8911/" width="320" height="90"></iframe><iframe src="http://127.0.0.1:8912/" width="320" height="90"></iframe></body></html>',
 8911:'<!doctype html><html><body><p>MARKP first-party quarterly figures</p></body></html>',
 8912:'<!doctype html><html><body><p>MARKQ cross-origin widget content</p></body></html>'};
const servers=[];
for(const p of Object.keys(PAGES)){const s=http.createServer((r,w)=>{w.setHeader('Content-Type','text/html');w.end(PAGES[p]);});s.listen(+p,'127.0.0.1');servers.push(s);}
(async()=>{
  console.log('mcp',req('@playwright/mcp/package.json').version,'playwright',req('playwright/package.json').version,'chrome',process.env.CHROME);
  const browser=await chromium.launch({headless:true,executablePath:process.env.CHROME,args:['--no-sandbox','--site-per-process']});
  console.log('browser version:',browser.version());
  const context=await browser.newContext();
  const server=await createConnection({},()=>Promise.resolve(context));
  const [ct,st]=InMemoryTransport.createLinkedPair(); await server.connect(st);
  const client=new Client({name:'e0',version:'1.0'}); await client.connect(ct);
  const call=async(name,args={})=>{const r=await client.callTool({name,arguments:args});return (r.content||[]).filter(x=>x.type==='text').map(x=>x.text).join('\n');};
  await call('browser_navigate',{url:'http://127.0.0.1:8910/'});
  const page=context.pages()[0]; await page.waitForTimeout(1500);
  console.log('frames:',page.frames().map(f=>f.url()));
  console.log('=== [MCP] browser_snapshot ==='); console.log(await call('browser_snapshot'));
  console.log('=== [NODE-default] page.locator(body).ariaSnapshot() ===');
  try{console.log(await page.locator('body').ariaSnapshot());}catch(e){console.log('ERROR',e.message);}
  console.log("=== [NODE-ai] page.locator(body).ariaSnapshot({mode:'ai'}) ===");
  try{console.log(await page.locator('body').ariaSnapshot({mode:'ai'}));}catch(e){console.log('ERROR',e.message);}
  console.log('=== [NODE-_snapshotForAI] page._snapshotForAI() ===');
  try{const s=await page._snapshotForAI(); console.log(typeof s==='string'?s:JSON.stringify(s).slice(0,2000));}catch(e){console.log('ERROR',e.message);}
  await browser.close(); for(const s of servers) s.close();
  console.log('=== E0-MCP DONE ===');
})().catch(e=>{console.error('FATAL',e);process.exit(1);});
