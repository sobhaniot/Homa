// تست فرم واقعی با سرور ساختگی؛ هیچ بروکر یا تنظیم تولیدی تغییر نمی‌کند.
const fs=require('fs'),path=require('path'),assert=require('assert/strict');
const {chromium}=require('playwright');
(async()=>{
  const browser=await chromium.launch({channel:'msedge',headless:true});
  try{
    const page=await browser.newPage({viewport:{width:1300,height:1000}}),writes=[],errors=[];
    let config={external:{enabled:true,host:'test.mosquitto.org',port:1883,tls:false,client_id:'test-client',username:'',has_password:false},retention_days:30,installation:'test-house'};
    page.on('pageerror',e=>errors.push(e.message));
    await page.route('http://homa.test/**',async route=>{
      const req=route.request(),url=new URL(req.url());let response;
      if(url.pathname==='/api/auth-mode')response={required:false};
      else if(url.pathname==='/api/config'){
        if(req.method()==='PUT'){const body=req.postDataJSON();writes.push(body);config={...config,...body};}
        response=config;
      }else if(url.pathname==='/api/modules')response=[];
      else if(url.pathname==='/api/status')response={brokers:{local:{connected:true},external:{connected:false}},disk_free:1e9,database_bytes:1024,uptime:100};
      else if(url.pathname.startsWith('/api/'))response={items:[],next_after:0};
      else {const name=url.pathname==='/'?'index.html':path.basename(url.pathname);return route.fulfill({body:fs.readFileSync(path.join(__dirname,'../web',name)),contentType:name.endsWith('.js')?'application/javascript':name.endsWith('.css')?'text/css':'text/html'});}
      return route.fulfill({json:response});
    });
    await page.goto('http://homa.test/');await page.locator('nav [data-tab="settings"]').click();
    await page.waitForFunction(()=>document.getElementById('brokerPreset').value==='mosquitto');
    await page.locator('#brokerUser').fill('private-user');await page.locator('#brokerPassword').fill('dummy-password');
    await page.locator('#brokerPreset').selectOption('emqx');
    assert.equal(await page.locator('#brokerHost').inputValue(),'broker.emqx.io');
    assert.equal(await page.locator('#brokerPort').inputValue(),'8883');assert.equal(await page.locator('#brokerTLS').isChecked(),true);
    assert.equal(await page.locator('#brokerUser').inputValue(),'');assert.equal(await page.locator('#brokerPassword').inputValue(),'');
    assert.equal(await page.locator('#clearBrokerPassword').isChecked(),true);assert.equal(writes.length,0);
    await page.locator('#brokerPreset').selectOption('hivemq');
    assert.equal(await page.locator('#brokerHost').inputValue(),'broker.hivemq.com');
    assert.equal(await page.locator('#brokerPort').inputValue(),'8883');
    assert.equal(await page.locator('#brokerTLS').isChecked(),true);
    assert.equal(await page.locator('#brokerUser').inputValue(),'');
    assert.equal(await page.locator('#brokerPassword').inputValue(),'');
    assert.equal(writes.length,0);
    if(process.env.HOMA_BROKER_SCREENSHOT)await page.locator('#brokerForm').screenshot({path:process.env.HOMA_BROKER_SCREENSHOT});
    await page.locator('#brokerForm button[type="submit"]').click();
    await page.waitForFunction(()=>document.getElementById('clearBrokerPassword').checked===false);
    assert.equal(writes.length,1);assert.equal(writes[0].external.password,'');assert.equal(writes[0].external.tls,true);
    assert.equal(writes[0].external.host,'broker.hivemq.com');
    assert.equal(await page.locator('#brokerPreset').inputValue(),'hivemq');
    await page.locator('#brokerPreset').selectOption('mosquitto');
    assert.equal(await page.locator('#brokerPort').inputValue(),'1883');assert.equal(await page.locator('#brokerTLS').isChecked(),false);
    await page.locator('#brokerPreset').selectOption('manual');await page.locator('#brokerHost').fill('mqtt.example.test');await page.locator('#brokerPort').fill('8884');
    assert.equal(await page.locator('#brokerPreset').inputValue(),'manual');
    await page.locator('#brokerForm button[type="submit"]').click();await page.waitForTimeout(100);
    assert.equal(writes.length,2);assert.equal(writes[1].external.host,'mqtt.example.test');assert.equal(writes[1].external.port,8884);
    await page.reload();await page.locator('nav [data-tab="settings"]').click();
    await page.waitForFunction(()=>document.getElementById('brokerHost').value==='mqtt.example.test');
    assert.equal(await page.locator('#brokerPreset').inputValue(),'manual');
    await page.setViewportSize({width:390,height:844});
    assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth),true);
    assert.deepEqual(errors,[]);console.log('Broker presets: fill-only, manual editing, TLS/ports, credentials cleared, save/reload, mobile layout: OK');
  }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
