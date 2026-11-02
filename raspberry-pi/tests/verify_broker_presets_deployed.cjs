// بررسی نصب فقط با GET؛ تغییر گزینه‌ها پیش‌نویس است و ذخیرهٔ واقعی ممنوع است.
const assert=require('assert/strict'),{chromium}=require('playwright');
(async()=>{
  const browser=await chromium.launch({channel:'msedge',headless:true});
  try{
    const page=await browser.newPage({viewport:{width:1300,height:1000}}),writes=[],errors=[];
    const base=process.env.HOMA_PANEL_URL;if(!base)throw Error('HOMA_PANEL_URL required');
    await page.route('**/api/**',route=>{if(route.request().method()!=='GET'){writes.push(route.request().url());return route.abort();}return route.continue();});
    page.on('pageerror',e=>errors.push(e.message));
    const before=await (await page.request.get(base+'/api/config')).json();
    await page.goto(base);await page.locator('nav [data-tab="settings"]').click();
    await page.waitForFunction(host=>document.getElementById('brokerHost').value===host,before.external.host);
    await page.locator('#brokerPreset').selectOption('emqx');
    assert.equal(await page.locator('#brokerHost').inputValue(),'broker.emqx.io');
    assert.equal(await page.locator('#brokerTLS').isChecked(),true);
    if(process.env.HOMA_BROKER_SCREENSHOT)await page.locator('#brokerForm').screenshot({path:process.env.HOMA_BROKER_SCREENSHOT});
    await page.locator('#brokerPreset').selectOption('manual');await page.locator('#brokerHost').fill('draft.example.test');
    await page.reload();await page.locator('nav [data-tab="settings"]').click();
    await page.waitForFunction(host=>document.getElementById('brokerHost').value===host,before.external.host);
    const after=await (await page.request.get(base+'/api/config')).json();
    assert.deepEqual(before,after);assert.deepEqual(writes,[]);assert.deepEqual(errors,[]);
    console.log('Deployed: presets/manual work; unsaved changes discarded; production configuration unchanged: OK');
  }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
