// آزمون رفتار واقعی مرورگر روی فرم ساختگی، بدون اتصال به رزبری.
const fs = require('fs'), path = require('path'), assert = require('assert/strict');
const { chromium } = require('playwright');
(async () => {
  const browser = await chromium.launch({ headless: true, channel: 'msedge' });
  try {
    const page = await browser.newPage();
    await page.setContent('<html dir="rtl"><body><label style="display:block;width:500px;padding:30px">عنوان گزینه <input type="checkbox" aria-label="گزینه"></label><label for="other"><span>عنوان جدا</span></label><input id="other" type="checkbox" aria-label="جدا"></body></html>');
    await page.addScriptTag({ content: fs.readFileSync(path.join(__dirname, '../web/app.js'), 'utf8').split('/* HOMA_CHECKBOX_END */')[0] });
    const box = page.getByRole('checkbox', { name: 'گزینه', exact: true });
    await page.getByText('عنوان گزینه', { exact: true }).click({ position: { x: 30, y: 20 } });
    assert.equal(await box.isChecked(), false);
    await box.click(); assert.equal(await box.isChecked(), true);
    await box.focus(); await page.keyboard.press('Space'); assert.equal(await box.isChecked(), false);
    await page.getByText('عنوان جدا', { exact: true }).click();
    assert.equal(await page.getByRole('checkbox', { name: 'جدا', exact: true }).isChecked(), false);
    await page.evaluate(() => document.body.insertAdjacentHTML('beforeend', '<label><span>پویا</span><input type="checkbox" aria-label="پویا"></label>'));
    await page.getByText('پویا', { exact: true }).click();
    assert.equal(await page.getByRole('checkbox', { name: 'پویا', exact: true }).isChecked(), false);
    await page.getByRole('checkbox', { name: 'پویا', exact: true }).click();
    assert.equal(await page.getByRole('checkbox', { name: 'پویا', exact: true }).isChecked(), true);
    console.log('Checkbox square only; label text/space ignored, dynamic forms and keyboard preserved: OK');
  } finally { await browser.close(); }
})().catch(error => { console.error(error); process.exitCode = 1; });
