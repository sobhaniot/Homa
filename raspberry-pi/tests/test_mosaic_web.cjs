// فقط DOM و API ساختگی؛ تغییر چیدمان نباید فرمانی به دستگاه ارسال کند.
const fs=require('fs'),assert=require('assert/strict');
const {JSDOM}=require('C:/Users/Sobhan/node_modules/jsdom');
const dom=new JSDOM('<div id="root"><article class="module-card"><div class="heading">A</div></article><article class="module-card"><div class="heading">B</div></article></div>',{runScripts:'outside-only',url:'http://homa.test/'});
const w=dom.window,root=w.document.getElementById('root'),calls=[];
w.eval(fs.readFileSync(require('path').join(__dirname,'../web/mosaic.js'),'utf8'));
const modules=[{id:'a',name:'A',order:0},{id:'b',name:'B',order:1}];
function api(method,path,data,done){calls.push({method,path,data});done(null,method==='GET'?modules.map(m=>({...m})):{});}
w.HomaMosaic.attach(root,modules,api,error=>{throw Error(error);});
assert.equal(calls.length,0);
const cards=root.children;
let resized=false;
cards[0].getBoundingClientRect=()=>({width:resized?700:560,height:resized?800:500});
cards[0].onmousedown();resized=true;w.document.dispatchEvent(new w.Event('mouseup'));
let saved=JSON.parse(w.localStorage.getItem('homa-panel-layout-v1'));
assert.equal(saved.a.tile_width,700);assert.equal(saved.a.tile_height,800);
assert.equal(calls.length,0);assert.equal(w.HomaMosaic.busy(),false);
calls.length=0;
cards[1].querySelector('.heading').ondragstart({dataTransfer:{setData(){}}});
cards[0].ondrop({preventDefault(){}});
assert.equal(root.children[0].getAttribute('data-module'),'b');
saved=JSON.parse(w.localStorage.getItem('homa-panel-layout-v1'));
assert.equal(saved.b.order,0);assert.equal(saved.a.order,1);
assert.equal(calls.length,0);assert.equal(modules[0].tile_width,undefined);
assert.equal(modules[0].order,0);dom.window.close();
console.log('Mosaic: local resize/order persisted; zero server writes');
