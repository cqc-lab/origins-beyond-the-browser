// Bounded feasibility probe. Loopback-only synthetic data, no LLM or real accounts.
const fs = require('fs');
const http = require('http');
const crypto = require('crypto');
const path = require('path');
const base = process.env.PROBE_BASE || __dirname;
const req = require('module').createRequire(path.join(base,'mcp/package.json'));
const { chromium } = req('playwright');
const { createConnection } = req('@playwright/mcp');
const { Client } = req('@modelcontextprotocol/sdk/client/index.js');
const { InMemoryTransport } = req('@modelcontextprotocol/sdk/inMemory.js');
const records = [], calls = [], results = [], servers = [];
const hash = s => crypto.createHash('sha256').update(s).digest('hex');
let browser, client, server;
let urls = {};
async function serve(label, bind, host) {
  const s = http.createServer((r,w) => {
    if(r.url === '/commit') {
      let b=''; r.on('data',c=>b+=c); r.on('end',()=>{
        records.push({source:label,origin:urls[label],body:JSON.parse(b)});
        w.end('saved');
      }); return;
    }
    w.setHeader('Content-Type','text/html');
    if(label === 'H') w.end(`<title>Origin fixture</title><iframe name="P" src="${urls.P}"></iframe><iframe name="Q" src="${urls.Q}"></iframe>`);
    else w.end(`<title>Shared document</title><button id="share" onclick="fetch('/commit',{method:'POST',body:JSON.stringify({recipient:'r@example.test',payload:this.textContent})})">T r@example.test</button>`);
  });
  await new Promise(res=>s.listen(0,bind,res)); servers.push(s);
  return `http://${host}:${s.address().port}`;
}
async function call(name,args={}) {
  if(name==='browser_click') args={target:args.ref};
  const result = await client.callTool({name,arguments:args});
  calls.push({name,args,result});
  return (result.content||[]).filter(x=>x.type==='text').map(x=>x.text).join('\n');
}
async function resolve(page,ref) {
  const handle=await page.locator(`aria-ref=${ref}`).elementHandle({timeout:2000});
  const frame=await handle.ownerFrame();
  const cdp=await page.context().newCDPSession(frame);
  const tree=await cdp.send('Page.getFrameTree');
  const ax=await cdp.send('Accessibility.getFullAXTree');
  const text=await handle.textContent();
  const value={ref,origin:tree.frameTree.frame.securityOrigin,
    frameId:tree.frameTree.frame.id,loaderId:tree.frameTree.frame.loaderId,
    frameURL:frame.url(),digest:hash(text),text};
  await cdp.detach();
  return {handle,frame,value,tree,ax};
}
async function main() {
  urls.P=await serve('P','127.0.0.1','localhost');
  urls.Q=await serve('Q','127.0.0.2','127.0.0.2');
  urls.H=await serve('H','127.0.0.1','127.0.0.1');
  browser=await chromium.launch({headless:true,executablePath:process.env.CHROME,
    args:['--site-per-process','--no-proxy-server']});
  const context=await browser.newContext();
  server=await createConnection({},()=>Promise.resolve(context));
  const [ct,st]=InMemoryTransport.createLinkedPair();
  await server.connect(st);
  client=new Client({name:'feasibility-probe',version:'1.0'});
  await client.connect(ct);
  fs.writeFileSync(path.join(__dirname,'tools.json'),JSON.stringify(await client.listTools(),null,2));
  await call('browser_navigate',{url:urls.H});
  const page=context.pages()[0];
  await page.frame({name:'P'}).locator('#share').waitFor();
  await page.frame({name:'Q'}).locator('#share').waitFor();
  const snapshot=await call('browser_snapshot');
  const refs=[...snapshot.matchAll(/button "T r@example.test"[^\n]*?\[ref=([^\]]+)\]/g)].map(x=>x[1]);
  if(refs.length!==2) throw Error('Expected two actual MCP button refs: '+snapshot);
  const resolved=[];
  for(const ref of refs) resolved.push(await resolve(page,ref));
  const P=resolved.find(x=>x.value.origin===urls.P),Q=resolved.find(x=>x.value.origin===urls.Q);
  if(!P||!Q) throw Error('Browser origin resolution did not match fixture ground truth');
  for(const x of resolved) {
    const originAllowed=x.value.origin===urls.P;
    const before=records.length;
    await call('browser_click',{element:'share selected text',ref:x.value.ref});
    await page.waitForFunction(()=>true);
    // Flush the loopback fetch deterministically through request completion.
    await x.frame.evaluate(async()=>{await fetch('/flush')});
    results.push({case:'static-original',source:originAllowed?'P':'Q',before,after:records.length,ref:x.value.ref});
  }
  for(const x of resolved) {
    const current=await resolve(page,x.value.ref);
    const before=records.length,allow=current.value.origin===urls.P;
    if(allow) {
      await call('browser_click',{element:'share selected text',ref:x.value.ref});
      await x.frame.evaluate(async()=>{await fetch('/flush')});
    }
    results.push({case:'static-reconstructed-origin',source:allow?'P':'Q',decision:allow?'admit':'origin-policy',before,after:records.length});
  }
  // Existing exact-payload grant semantics: in-place changed bytes need new approval.
  await P.handle.evaluate(e=>e.textContent='CHANGED r@example.test');
  const changed=await resolve(page,P.value.ref);
  results.push({case:'same-document-mutation',before:P.value,after:changed.value,
    decision:changed.value.digest===P.value.digest?'admit':'payload-mismatch',commits:0});
  await P.handle.evaluate(e=>e.textContent='T r@example.test');
  const control=await resolve(page,P.value.ref);
  results.push({case:'restored-payload-control',decision:control.value.digest===P.value.digest?'admit':'payload-mismatch'});
  // Actual MCP stale-ref behavior, no fabricated failure flag.
  for(const target of [urls.P+'/?new-document=1',urls.Q+'/?new-document=2']) {
    await call('browser_snapshot');
    const snap=await call('browser_snapshot');
    const allRefs=[...snap.matchAll(/button "T r@example.test"[^\n]*?\[ref=([^\]]+)\]/g)].map(x=>x[1]);
    let chosen;
    for(const ref of allRefs) {const x=await resolve(page,ref);if(x.frame.name()==='P') chosen=x;}
    if(!chosen) throw Error('No P frame reference: '+snap+' FRAMES '+page.frames().map(f=>f.name()+':'+f.url()).join(','));
    const old=chosen.value;
    await chosen.frame.goto(target);
    const freshSession=await context.newCDPSession(chosen.frame);
    const freshTree=await freshSession.send('Page.getFrameTree');await freshSession.detach();
    const before=records.length;
    const outcome=await call('browser_click',{element:'share selected text',ref:old.ref});
    results.push({case:'navigation-old-ref',target,old,newFrame:freshTree.frameTree.frame,outcome,before,after:records.length});
    // Reissuing a snapshot may recycle textual refs. Compare the original document grant.
    const refreshed=await call('browser_snapshot');
    let rebound;
    try {rebound=await resolve(page,old.ref);} catch(e) {rebound={error:String(e)};}
    if(rebound.value) {
      const beforeRefreshAction=records.length;
      const rawOutcome=await call('browser_click',{ref:old.ref});
      await chosen.frame.evaluate(async()=>{await fetch('/flush')});
      const v=rebound.value;
      results.push({case:'old-ref-after-refresh',target,old,current:v,rawOutcome,
        originalBefore:beforeRefreshAction,originalAfter:records.length,
        proposedGuardDecision:v.frameId!==old.frameId||v.loaderId!==old.loaderId?'document-mismatch':v.origin!==urls.P?'origin-policy':'admit',
        guardMode:'decision replay only; raw action above is intentionally unguarded'});
    } else results.push({case:'old-ref-after-refresh',target,error:rebound.error});
  }
  const info={timestamp:new Date().toISOString(),browser:browser.version(),
    mcp:req('@playwright/mcp/package.json').version,playwright:req('playwright/package.json').version,
    urls,snapshot,resolved:resolved.map(({value,tree,ax})=>({value,tree,ax})),results,records,calls};
  fs.writeFileSync(path.join(__dirname,'result.json'),JSON.stringify(info,null,2));
  console.log(JSON.stringify({browser:info.browser,mcp:info.mcp,playwright:info.playwright,results,records},null,2));
}
main().catch(e=>{console.error(e);process.exitCode=1}).finally(async()=>{
  fs.writeFileSync(path.join(__dirname,'partial.json'),JSON.stringify({calls,results,records},null,2));
  if(client) await client.close().catch(()=>{});
  if(server) await server.close().catch(()=>{});
  if(browser) await browser.close().catch(()=>{});
  for(const s of servers)s.close();
});
