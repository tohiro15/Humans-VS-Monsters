// DOM mock for the actual in-game HTML's interactive logic (not pixel render).
const fs=require('fs'),vm=require('vm'),path=require('path'),assert=require('assert');
const code=fs.readFileSync(path.join(__dirname,'../gamemode/chat/cl_html.lua'),'utf8').match(/<script>([\s\S]*?)<\/script>/)[1];
function el(tag='div',id=''){
 return {tag,id,children:[],listeners:{},dataset:{},style:{},hidden:false,value:'',textContent:'',offsetWidth:100,offsetHeight:20,
 appendChild(n){this.children.push(n);return n},removeChild(n){this.children.splice(this.children.indexOf(n),1)},
 get firstChild(){return this.children[0]},addEventListener(e,fn){this.listeners[e]=fn},
 setAttribute(k,v){this[k]=v},focus(){this.focused=true},contains(){return false},
 getBoundingClientRect(){return {left:0,top:0}},scrollHeight:100,scrollTop:0};
}
const ids={};['input','log','form','suggestions','suggestList','copyMenu','counter','notice','copyMessage','announce'].forEach(id=>ids[id]=el('div',id));
const tabs=['all','local','global','announce'].map(filter=>{let b=el('button');b.dataset.filter=filter;return b});
const calls=[];
const ctx={document:{getElementById:id=>ids[id],createElement:tag=>el(tag),querySelectorAll:()=>tabs,addEventListener(){}},
 innerWidth:535,innerHeight:390,hvm:{submit:(text,global)=>calls.push(['submit',text,global]),copy:text=>calls.push(['copy',text]),close:()=>calls.push(['close'])}};
ctx.window=ctx;
vm.createContext(ctx);vm.runInContext(code,ctx);
ctx.hvmSetStaff({commands:[{name:'pm',args:'игрок текст'}],announce:false,limit:280,historyLimit:100});
assert(ids.announce.hidden);
ctx.hvmSetMessages([{id:'1',nick:'N',channel:'local',time:'00:00',text:'<img src=x>'},{id:'2',nick:'M',channel:'global',time:'00:01',text:'глобальное'}]);
assert.equal(ids.log.children.length,2);
assert.equal(ids.log.children[0].children[1].textContent,'<img src=x>');
tabs[2].listeners.click();assert.equal(ids.log.children.length,1);
ids.input.value='Привет';ids.form.listeners.submit({preventDefault(){}});assert.deepEqual(calls.pop(),['submit','Привет',true]);
tabs[3].listeners.click();ids.input.value='Обычное';ids.form.listeners.submit({preventDefault(){}});assert.deepEqual(calls.pop(),['submit','Обычное',false]);
ids.input.value='!p';ids.input.listeners.input();assert.equal(ids.suggestList.children.length,1);
ids.input.listeners.keydown({key:'Tab',preventDefault(){}});assert.equal(ids.input.value,'!pm ');
ctx.hvmSetStaff({commands:[],announce:true,limit:280,historyLimit:100});assert(!ids.announce.hidden);
ids.input.value='';ids.announce.listeners.click();assert.equal(ids.input.value,'/announce ');
ctx.hvmAddMessage({id:'3',nick:'A',channel:'announce',time:'00:02',text:'объявление'});
ctx.hvmAddMessage({id:'3',nick:'A',channel:'announce',time:'00:02',text:'объявление'});assert.equal(ids.log.children.length,1);
ids.log.children[0].listeners.contextmenu({preventDefault(){},clientX:10,clientY:10});
ids.copyMessage.listeners.click();assert.equal(calls.pop()[0],'copy');
ids.input.listeners.keydown({key:'Escape',preventDefault(){}});assert.deepEqual(calls.pop(),['close']);
console.log('PASS: actual game HTML channels, literal text, submission, command completion, permission, dedup/copy/close');
