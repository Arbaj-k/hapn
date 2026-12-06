'use strict';
const assert=require('node:assert/strict');
const http=require('node:http');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require('playwright');
const root=path.join(__dirname,'..');
const pwaSource=fs.readFileSync(path.join(root,'js/pwa.js'),'utf8');
assert.match(pwaSource,/waitingWorker\\.addEventListener\\('statechange'/,'update flow must observe worker activation');
assert.match(pwaSource,/state === 'activated'/,'already-activated workers must trigger a reload');
assert.match(pwaSource,/textContent = 'Retry update'/,'failed updates must restore a usable retry button');
const server=http.createServer((req,res)=>{
  const pathname=new URL(req.url,'http://localhost').pathname;
  const file=path.join(root,pathname.replace(/^\//,''));
  if(!file.startsWith(root)){res.writeHead(403).end();return;}
  fs.readFile(file,(error,body)=>{
    if(error){res.writeHead(404).end('Not found');return;}
    res.writeHead(200,{'content-type':path.extname(file)==='.js'?'text/javascript':'text/html'});res.end(body);
  });
});
(async()=>{
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  const browser=await chromium.launch({headless:true});
  try{
    const page=await browser.newPage({viewport:{width:390,height:844}});
    await page.setContent('<header class="site-header"><div class="header-inner"><button class="nav-toggle">Menu</button></div></header>');
    await page.evaluate(()=>{
      const worker={postMessage(message){window.__hapnPostedMessage=message;},state:'installed',addEventListener(){}};
      const registration={waiting:worker,installing:null,addEventListener(){},update:async()=>{}};
      const serviceWorker={controller:{},addEventListener(){},register:async(url,options)=>{window.__hapnRegistration={url,options};return registration;}};
      Object.defineProperty(navigator,'serviceWorker',{configurable:true,value:serviceWorker});
    });
    await page.addScriptTag({url:'http://127.0.0.1:'+server.address().port+'/js/pwa.js'});
    await page.evaluate(()=>window.dispatchEvent(new Event('load')));
    await page.waitForFunction(()=>!!window.__hapnRegistration);
    await page.getByRole('button',{name:'Install Hapn on your device'}).waitFor();
    await page.locator('#hapn-update-notice').waitFor();
    const registration=await page.evaluate(()=>window.__hapnRegistration);
    assert.equal(registration.url,'/sw.js');
    assert.equal(registration.options.updateViaCache,'none');
    await page.getByRole('button',{name:'Update',exact:true}).click();
    const message=await page.evaluate(()=>window.__hapnPostedMessage);
    assert.equal(message.type,'HAPN_SKIP_WAITING');
    await page.getByRole('button',{name:'Dismiss update notice'}).click();
    assert.equal(await page.locator('#hapn-update-notice').count(),0);
    console.log('Phase 9 PWA install/update browser smoke passed.');
  }finally{await browser.close();server.close();}
})().catch(error=>{console.error(error);process.exitCode=1;});
