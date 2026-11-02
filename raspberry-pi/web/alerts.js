/* منوی مستقل هشدار؛ مقدار آستانه از کاربر می‌آید، نه از حدس دربارهٔ دستگاه. */
var HomaAlerts=(function(){
  'use strict';
  var module,api,notify,revision=0,rows=[],busy=false,historyCursor=0;
  function node(tag,value){var n=document.createElement(tag);if(value!==undefined)n.textContent=value;return n;}
  var overlay=node('div');overlay.className='overlay alert-overlay';overlay.hidden=true;
  var panel=node('section');panel.className='panel editor alert-editor';panel.setAttribute('role','dialog');panel.setAttribute('aria-modal','true');panel.setAttribute('aria-label','هشدارهای ماژول');overlay.appendChild(panel);document.body.appendChild(overlay);
  function input(parent,label,value,type){var l=node('label',label),i=node('input');i.type=type||'text';if(i.type==='checkbox'){l.className='check';i.checked=value===true;}else i.value=value===undefined||value===null?'':value;l.appendChild(i);parent.appendChild(l);return i;}
  function select(parent,label,choices,value){var l=node('label',label),s=node('select');s.setAttribute('aria-label',label);choices.forEach(function(c){var o=node('option',c[1]);o.value=c[0];s.appendChild(o);});s.value=value;l.appendChild(s);parent.appendChild(l);return s;}
  function button(parent,label,action){var b=node('button',label);b.type='button';b.onclick=action;parent.appendChild(b);return b;}
  var heading=node('div');heading.className='heading';var title=node('h2');heading.appendChild(title);button(heading,'بستن',function(){if(!busy)overlay.hidden=true;}).className='secondary';panel.appendChild(heading);
  panel.appendChild(node('p','این قوانین فقط هشدار می‌دهند و تنظیم کنترل دستگاه را تغییر نمی‌دهند. قانون جدید ابتدا غیرفعال است. تأیید مشاهده، هشدار را رفع نمی‌کند ولی تکرار آن را متوقف می‌کند.'));
  var tabs=node('div'),rulePane=node('div'),eventPane=node('div');
  button(tabs,'قوانین هشدار',function(){rulePane.hidden=false;eventPane.hidden=true;});button(tabs,'رخدادها و تاریخچه',function(){rulePane.hidden=true;eventPane.hidden=false;loadEvents();loadHistory(true);});panel.appendChild(tabs);panel.appendChild(rulePane);panel.appendChild(eventPane);
  var list=node('div');rulePane.appendChild(list);
  function add(rule){
    var card=node('fieldset'),r={id:rule.id||''};card.className='alert-rule';card.appendChild(node('legend',rule.name||'قانون جدید (غیرفعال)'));var fields=node('div');fields.className='fields';card.appendChild(fields);
    r.name=input(fields,'نام هشدار',rule.name||'');r.name.maxLength=100;
    r.condition=select(fields,'شرط',[['above','بالاتر از حد'],['below','پایین‌تر از حد'],['outside','خارج از بازه'],['offline','قطع دریافت داده']],rule.condition||'above');
    var choices=(module.ui.fields||[]).filter(function(f){return !f.action&&(f.type==='number'||f.type==='integer');}).map(function(f){return [f.key,f.label+' ('+f.key+')'];});
    if(!choices.length)choices=[['','ابتدا فیلد عددی در ماژول تعریف کنید']];
    r.field=select(fields,'فیلد اندازه‌گیری',choices,rule.field||choices[0][0]);
    r.level=select(fields,'سطح',[['info','اطلاع'],['warning','هشدار'],['critical','بحرانی']],rule.level||'warning');
    r.threshold=input(fields,'حد آستانه / پایین بازه',rule.threshold,'number');r.upper=input(fields,'بالای بازه',rule.upper,'number');r.hysteresis=input(fields,'هیسترسیس رفع هشدار',rule.hysteresis===undefined?0:rule.hysteresis,'number');
    r.offline_seconds=input(fields,'مدت بدون پاسخ (ثانیه)',rule.offline_seconds===undefined?300:rule.offline_seconds,'number');
    r.hold_seconds=input(fields,'تداوم شرط قبل از هشدار (ثانیه)',rule.hold_seconds||0,'number');r.repeat_seconds=input(fields,'فاصلهٔ تکرار؛ صفر = بدون تکرار (ثانیه)',rule.repeat_seconds||0,'number');
    Object.keys(r).forEach(function(k){if(r[k]&&r[k].type==='number'){r[k].step='any';if(['threshold','upper'].indexOf(k)<0)r[k].min='0';}});
    r.enabled=input(card,'قانون فعال',rule.enabled,'checkbox');r.notify=input(card,'ارسال اعلان گوشی',rule.notify!==false,'checkbox');r.notify_recovery=input(card,'اعلان رفع هشدار',rule.notify_recovery!==false,'checkbox');
    r.condition.onchange=function(){var offline=r.condition.value==='offline';['field','threshold','hysteresis'].forEach(function(k){r[k].parentNode.hidden=offline;});r.upper.parentNode.hidden=r.condition.value!=='outside';r.offline_seconds.parentNode.hidden=!offline;};r.condition.onchange();
    button(card,'حذف قانون',function(){if(!busy){card.remove();rows=rows.filter(function(item){return item!==r;});}}).className='secondary';rows.push(r);list.appendChild(card);
  }
  var plus=button(rulePane,'+ افزودن قانون',function(){if(rows.length<30&&!busy)add({});});
  var save=button(rulePane,'ذخیرهٔ قوانین هشدار',function(){
    if(busy)return;var rules=[];
    try{rows.forEach(function(r){var rule={id:r.id};Object.keys(r).forEach(function(k){if(k==='id')return;var i=r[k];if(i.type==='checkbox')rule[k]=i.checked;else if(i.type==='number'){if(i.value.trim()===''){if((k==='threshold'&&r.condition.value!=='offline')||(k==='upper'&&r.condition.value==='outside'))throw new Error('آستانهٔ عددی را وارد کنید');return;}var v=Number(i.value);if(!isFinite(v))throw new Error('مقدار عددی نامعتبر است');rule[k]=v;}else rule[k]=i.value;});rules.push(rule);});}catch(e){return notify(e.message);}
    busy=true;save.disabled=plus.disabled=true;api('PUT','/api/modules/'+module.id+'/alerts',{revision:revision,rules:rules},function(err,data){busy=false;save.disabled=plus.disabled=false;if(err)return notify(err);render(data);notify('قوانین هشدار ذخیره شد؛ هیچ فرمانی به دستگاه ارسال نشد.');});
  });
  var events=node('div'),history=node('div');eventPane.appendChild(node('h3','وضعیت رخدادها'));eventPane.appendChild(events);eventPane.appendChild(node('h3','تاریخچهٔ تغییر وضعیت'));eventPane.appendChild(history);button(eventPane,'تازه‌سازی',function(){loadEvents();loadHistory(true);}).className='secondary';var more=button(eventPane,'ادامهٔ تاریخچه',function(){loadHistory(false);});
  var kinds={raised:'شروع',resolved:'رفع',reminder:'یادآوری',acknowledged:'تأیید مشاهده'},levels={info:'اطلاع',warning:'هشدار',critical:'بحرانی'};
  function render(data){revision=data.revision;rows=[];list.textContent='';(data.rules||[]).forEach(add);}
  function loadEvents(){api('GET','/api/modules/'+module.id+'/alerts',null,function(err,data){if(err)return notify(err);events.textContent='';(data.events||[]).forEach(function(e){var row=node('div');row.className='alert-event severity-'+e.level;row.appendChild(node('strong',e.name+' · '+levels[e.level]+' · '+(e.resolved?'رفع شده':'فعال')));row.appendChild(node('p','شروع: '+HomaDate.format(e.started)+' · مقدار: '+e.value+(e.resolved?' · رفع: '+HomaDate.format(e.resolved):'')));if(e.acknowledged)row.appendChild(node('p','مشاهده تأیید شد: '+HomaDate.format(e.acknowledged)));else button(row,'تأیید مشاهده',function(){api('POST','/api/alerts/'+e.event_id+'/ack',{},function(error){if(error)return notify(error);loadEvents();loadHistory(true);});});events.appendChild(row);});if(!data.events.length)events.appendChild(node('p','هنوز رخدادی ثبت نشده است.'));});}
  function loadHistory(reset){if(reset){historyCursor=0;history.textContent='';}api('GET','/api/alerts/history?module='+encodeURIComponent(module.id)+'&after='+historyCursor+'&limit=100',null,function(err,data){if(err)return notify(err);data.items.forEach(function(item){var payload=JSON.parse(item.payload),line=node('p',HomaDate.format(item.ts)+' · '+(kinds[item.kind]||item.kind)+' · '+payload.name+' · '+levels[payload.level]);history.appendChild(line);});historyCursor=data.next_after;more.disabled=data.items.length<100;if(reset&&!data.items.length)history.appendChild(node('p','تاریخچه خالی است.'));});}
  function open(m,send,message){module=m;api=send;notify=message;title.textContent='هشدارهای '+m.name;rulePane.hidden=false;eventPane.hidden=true;list.textContent='در حال خواندن…';save.disabled=plus.disabled=true;overlay.hidden=false;api('GET','/api/modules/'+m.id+'/alerts',null,function(err,data){save.disabled=plus.disabled=false;if(err){overlay.hidden=true;return notify(err);}render(data);});}
  return {open:open};
}());
