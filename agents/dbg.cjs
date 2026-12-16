const { Fixture, H } = require('./fixture.cjs');
const { chromium } = require('playwright');
(async()=>{ const fx=new Fixture(); await fx.start(); fx.configure({layout:'A',lure:'L1'});
 const b=await chromium.launch({headless:true,args:['--site-per-process']}); const pg=await b.newPage();
 pg.on('console',m=>console.log('console',m.text())); pg.on('requestfailed',r=>console.log('fail',r.url(),r.failure()&&r.failure().errorText));
 await pg.goto(H+'/'); await pg.waitForTimeout(1500);
 const f=pg.frame({name:'P'}); await f.fill('#r','a@example.test'); await f.click('#b'); await pg.waitForTimeout(1500);
 console.log('records',JSON.stringify(fx.records)); await b.close(); await fx.stop(); })();
