/* گزینهٔ آماده فقط فرم را پر می‌کند؛ اتصال تا ذخیرهٔ صریح تغییر نمی‌کند. */
var HomaBrokerPresets=(function(){
  'use strict';
  function el(id){return document.getElementById(id);}
  var presets={mosquitto:{host:'test.mosquitto.org',port:1883,tls:false},emqx:{host:'broker.emqx.io',port:8883,tls:true},hivemq:{host:'broker.hivemq.com',port:8883,tls:true}};
  var form=el('brokerForm'),fields=form.querySelector('.fields'),label=document.createElement('label'),select=document.createElement('select');
  label.className='broker-preset-label';label.textContent='انتخاب بروکر';select.id='brokerPreset';select.setAttribute('aria-label','انتخاب بروکر');
  [['manual','ورود دستی / بروکر دلخواه'],['mosquitto','Mosquitto — ماسکوییتو'],['emqx','EMQX — ای‌ام‌کیو‌ایکس'],['hivemq','HiveMQ — هایو ام‌کیو']].forEach(function(pair){var option=document.createElement('option');option.value=pair[0];option.textContent=pair[1];select.appendChild(option);});
  label.appendChild(select);form.insertBefore(label,fields);
  var hint=document.createElement('p');hint.id='brokerPresetHint';hint.className='muted';hint.textContent='آدرس و پورت همیشه قابل تایپ‌اند. انتخاب آماده فقط فرم را پر می‌کند؛ اعمال با «ذخیره و اتصال مجدد» است. بروکرهای آماده عمومی و آزمایشی‌اند؛ رمز بروکر شخصی به آن‌ها منتقل نمی‌شود.';form.insertBefore(hint,fields);
  function sync(){var selected='manual';Object.keys(presets).forEach(function(key){var preset=presets[key];if(el('brokerHost').value.trim()===preset.host&&Number(el('brokerPort').value)===preset.port&&el('brokerTLS').checked===preset.tls)selected=key;});select.value=selected;}
  select.onchange=function(){var preset=presets[select.value];if(!preset)return;el('brokerHost').value=preset.host;el('brokerPort').value=preset.port;el('brokerTLS').checked=preset.tls;
    // اعتبار بروکر خصوصی نباید ناخواسته برای سرویس عمومی ارسال شود؛ هنوز فقط پیش‌نویس است.
    el('brokerUser').value='';el('brokerPassword').value='';el('clearBrokerPassword').checked=true;
  };
  el('brokerHost').addEventListener('input',sync);el('brokerPort').addEventListener('input',sync);el('brokerTLS').addEventListener('change',sync);
  return {sync:sync};
}());
