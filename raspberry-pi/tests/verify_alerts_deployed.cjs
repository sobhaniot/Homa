// تحقق از نصب: فقط GET و بازکردن منو؛ ذخیره/فرمان واقعی مجاز نیست.
const assert=require('assert/strict');
const {chromium}=require('playwright');
(async()=>{
  if(!process.env.HOMA_PANEL_URL)throw Error('HOMA_PANEL_URL required');
  const browser=await chromium.launch({channel:'msedge',headless:true});
  try{
    const page=await browser.newPage({viewport:{width:1400,height:1000}}),errors=[],writes=[];
    page.on('pageerror',e=>errors.push(e.message));
    page.on('request',r=>{if(r.method()!=='GET')writes.push(r.url());});
    await page.goto(process.env.HOMA_PANEL_URL,{waitUntil:'domcontentloaded'});
    const card=page.locator('.module-card').filter({has:page.getByRole('heading',{name:'یخچال',exact:true})});
    await card.getByRole('button',{name:'⚙ تنظیمات',exact:true}).click();
    await page.getByRole('button',{name:'هشدارها و سطح هشدار',exact:true}).click();
    await page.getByRole('heading',{name:'هشدارهای یخچال',exact:true}).waitFor();
    await page.getByRole('button',{name:'+ افزودن قانون',exact:true}).click();
    assert.equal(await page.getByLabel('قانون فعال',{exact:true}).isChecked(),false);
    assert.equal(await page.getByLabel('حد آستانه / پایین بازه',{exact:true}).inputValue(),'');
    await page.screenshot({path:process.env.HOMA_ALERT_SCREENSHOT||'homa-alerts-deployed.png',fullPage:true});
    assert.deepEqual(writes,[]);assert.deepEqual(errors,[]);
    console.log('Deployed menu opens, new rule disabled with blank threshold; no writes and no browser errors: OK');
  }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
