/* چیدمان موزاییکی با موس؛ تغییر اندازه/ترتیب هیچ فرمان دستگاهی ندارد. */
var HomaMosaic=(function(){
  'use strict';var active=false,saving=0,layouts={};
  try{layouts=JSON.parse(localStorage.getItem('homa-panel-layout-v1')||'{}')||{};}catch(ignore){}
  function attach(root,modules,api,notify){
    root.className='mosaic-board';
    var cards=root.querySelectorAll('.module-card'),source=null;
    function save(changes,done){
      // چیدمان فقط در همین مرورگر می‌ماند؛ هیچ درخواست API ارسال نمی‌شود.
      for(var i=0;i<changes.length;i++){
        var change=changes[i],value=layouts[change.id]||{};
        ['order','tile_width','tile_height'].forEach(function(key){if(change[key]!==undefined)value[key]=change[key];});
        layouts[change.id]=value;
      }
      try{localStorage.setItem('homa-panel-layout-v1',JSON.stringify(layouts));if(done)done();}
      catch(error){notify('ذخیرهٔ چیدمان در این مرورگر ممکن نشد');}
    }
    for(var i=0;i<cards.length;i++)(function(card,m){
      if(!m)return;card.setAttribute('data-module',m.id);
      var local=layouts[m.id]||{};
      card.style.width=(local.tile_width||560)+'px';card.style.height=(local.tile_height||500)+'px';
      var handle=card.querySelector('.heading');handle.draggable=true;handle.title='برای جابه‌جایی بکشید؛ برای اندازه، گوشهٔ پایین بلوک را بکشید';
      handle.ondragstart=function(e){active=true;source=card;e.dataTransfer.setData('text/plain',m.id);};
      handle.ondragend=function(){active=false;source=null;};
      card.ondragover=function(e){e.preventDefault();};
      card.ondrop=function(e){
        e.preventDefault();if(!source||source===card)return;
        root.insertBefore(source,card);source=null;
        var changes=[],ordered=root.querySelectorAll('.module-card');
        for(var n=0;n<ordered.length;n++)changes.push({id:ordered[n].getAttribute('data-module'),order:n});
        save(changes);
      };
      card.onmousedown=function(){
        var before=card.getBoundingClientRect();active=true;
        function finish(){
          document.removeEventListener('mouseup',finish);active=false;
          var after=card.getBoundingClientRect();
          if(Math.abs(after.width-before.width)>4||Math.abs(after.height-before.height)>4)
            save([{id:m.id,tile_width:Math.max(320,Math.min(1800,Math.round(after.width))),tile_height:Math.max(320,Math.min(1800,Math.round(after.height)))}]);
        }document.addEventListener('mouseup',finish);
      };
    }(cards[i],modules[i]));
    var ordered=Array.prototype.slice.call(root.querySelectorAll('.module-card'));
    ordered.sort(function(a,b){var ai=a.getAttribute('data-module'),bi=b.getAttribute('data-module');return ((layouts[ai]||{}).order===undefined?10000:(layouts[ai]||{}).order)-((layouts[bi]||{}).order===undefined?10000:(layouts[bi]||{}).order);});
    ordered.forEach(function(card){root.appendChild(card);});
  }
  return {attach:attach,busy:function(){return active||saving>0;}};
}());
