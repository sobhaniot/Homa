// آزمون تصویری مستقل با API ساختگی؛ هرگز به رزبری یا ماژول واقعی وصل نمی‌شود.
const fs=require('fs'),path=require('path'),assert=require('assert/strict');
const {chromium}=require('playwright');
(async()=>{
  const browser=await chromium.launch({headless:true,channel:'msedge'});
  try {
    const page=await browser.newPage({viewport:{width:1280,height:960}}),errors=[];
    page.on('pageerror',e=>errors.push(e.message));
    await page.setContent('<html dir="rtl" lang="fa"><head><meta charset="utf-8"></head><body><div id="notices"></div></body></html>');
    await page.addStyleTag({content:fs.readFileSync(path.join(__dirname,'../web/style.css'),'utf8')});
    await page.addScriptTag({content:fs.readFileSync(path.join(__dirname,'../web/alerts.js'),'utf8')});
    await page.evaluate(()=>{
      window.HomaDate={format:()=> '۱۴۰۵/۰۸/۰۸ · ۱۰:۳۰'};
      window.calls=[];window.saved={revision:0,rules:[],events:[]};
      const module={id:'fridge',name:'یخچال',ui:{fields:[{key:'TempIn',label:'دمای داخل',type:'number'}]}};
      HomaAlerts.open(module,(method,url,data,done)=>{
        calls.push({method,url,data});
        if(method==='PUT'){saved={...saved,revision:saved.revision+1,rules:data.rules};done(null,saved);}
        else if(url.includes('/history'))done(null,{items:[],next_after:0});
        else done(null,saved);
      },message=>document.getElementById('notices').textContent=message);
    });
    await page.getByRole('button',{name:'+ افزودن قانون',exact:true}).click();
    await page.getByLabel('نام هشدار',{exact:true}).fill('دمای بالای یخچال');
    await page.getByLabel('حد آستانه / پایین بازه',{exact:true}).fill('12');
    assert.equal(await page.getByLabel('قانون فعال',{exact:true}).isChecked(),false);
    await page.getByRole('button',{name:'ذخیرهٔ قوانین هشدار',exact:true}).click();
    assert.equal(await page.evaluate(()=>saved.rules[0].enabled),false);
    assert.equal(await page.evaluate(()=>saved.rules[0].threshold),12);
    await page.getByLabel('شرط',{exact:true}).selectOption('offline');
    assert.equal(await page.getByLabel('مدت بدون پاسخ (ثانیه)',{exact:true}).isVisible(),true);
    assert.equal(await page.getByLabel('حد آستانه / پایین بازه',{exact:true}).isVisible(),false);
    await page.getByLabel('شرط',{exact:true}).selectOption('above');
    if(process.env.HOMA_ALERT_SCREENSHOT)await page.screenshot({path:process.env.HOMA_ALERT_SCREENSHOT,fullPage:true});
    await page.setViewportSize({width:390,height:844});
    assert.equal(await page.evaluate(()=>document.querySelector('.alert-editor').scrollWidth<=document.querySelector('.alert-editor').clientWidth),true);
    await page.getByRole('button',{name:'رخدادها و تاریخچه',exact:true}).click();
    assert.equal(await page.getByText('هنوز رخدادی ثبت نشده است.',{exact:true}).isVisible(),true);
    assert.deepEqual(errors,[]);
    assert.equal(await page.evaluate(()=>calls.some(c=>/settings|parameters|request/.test(c.url))),false);
    console.log('Alert menu: separate, disabled by default, numeric rule saved, offline controls, mobile layout, no device commands: OK');
  } finally {await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
