// Run the actual F4 DHTML script against a minimal DOM fixture; no browser/network.
const fs=require('fs'),vm=require('vm'),assert=require('assert'),path=require('path');
const src=fs.readFileSync(path.join(__dirname,'../gamemode/ui/cl_profile_markup.lua'),'utf8');
const script=src.match(/<script>([\s\S]*?)<\/script>/)[1];
let focused=null,closed=0,sounds=[],loaded=false,ready=0,copies=0,avatarRects=0;
class Node {
  constructor(tag,id,attrs={}) { this.tagName=tag;this.id=id;this.attrs=attrs;this.hidden=false;this.events={};this.tabIndex=0;this.parentNode=null;this.style={};this.textContent="—"; }
  getAttribute(k){return this.attrs[k]||null;}
  setAttribute(k,v){this.attrs[k]=v;}
  addEventListener(k,f){this.events[k]=f;}
  focus(){focused=this.id;}
  contains(other){return other===this;}
}
const names=['overview','human','monster'];
const tabs=names.map(n=>new Node('BUTTON','tab-'+n,{'data-tab':n,'aria-selected':String(n==='overview')}));
const views=names.map(n=>{const el=new Node('SECTION','view-'+n);el.hidden=n!=='overview';return el;});
const tabbar=new Node('DIV','tabs');
const arc={style:{}};const ring={querySelector(q){assert.strictEqual(q,'.arc');return arc;},classList:{add(k){assert.strictEqual(k,'loaded');loaded=true;}}};
const moreHuman=new Node('BUTTON','more-human',{'data-go':'human'}),moreMonster=new Node('BUTTON','more-monster',{'data-go':'monster'}),close=new Node('BUTTON','close');
const fields=[...src.matchAll(/data-stat="([^"]+)"/g)].map(m=>new Node('B','',{'data-stat':m[1]}));
const bars=[...src.matchAll(/data-bar="([^"]+)"/g)].map(m=>new Node('SPAN','',{'data-bar':m[1]}));
let anchorLeft=20,anchorTop=40;const avatarAnchor={getBoundingClientRect(){return {left:anchorLeft,top:anchorTop,width:84,height:84};}};
const xpGain=new Node('SMALL','xpGain'),xpCard=new Node('SECTION','xpCard');
const document={events:{},querySelectorAll(q){return q==='.tab'?tabs:q==='.view'?views:q==='[data-stat]'?fields:bars;},querySelector(q){return q==='.tabs'?tabbar:q==='.xp-card'?xpCard:null;},getElementById(id){return id==='chanceRing'?ring:id==='avatarAnchor'?avatarAnchor:id==='xpGain'?xpGain:tabs.find(t=>t.id===id);},addEventListener(k,f){this.events[k]=f;}};
const bridge={ready(){ready++;},copySteamID(epoch){assert.strictEqual(epoch,9);copies++;},avatarRect(epoch,x,y,w,h,vw,vh){assert.strictEqual(epoch,9);assert([x,y,w,h,vw,vh].every(Number.isFinite));avatarRects++;},sound(k){assert(['hover','click'].includes(k));sounds.push(k);},close(){closed++;}};
const windowEvents={};const window={hvmProfile:bridge,innerWidth:2048,innerHeight:864,addEventListener(k,f){windowEvents[k]=f;},atob:base64=>Buffer.from(base64,'base64').toString('binary'),requestAnimationFrame:function(f){assert.strictEqual(this,window);f();}};
let clock=100;vm.runInNewContext(script,{document,window,Date:{now(){return clock;}},setTimeout});
assert(loaded&&ready===1);window.HVMProfileReady();assert(ready===2);
function trigger(el){document.events.click({target:el});}
function selected(n){for(let i=0;i<names.length;i++){assert.strictEqual(tabs[i].attrs['aria-selected'],String(names[i]===n));assert.strictEqual(views[i].hidden,names[i]!==n);}}
trigger(tabs[1]);selected('human');trigger(tabs[2]);selected('monster');trigger(tabs[0]);selected('overview');
trigger(moreHuman);selected('human');assert.strictEqual(focused,'tab-human');trigger(moreMonster);selected('monster');assert.strictEqual(focused,'tab-monster');
const e=key=>({key,preventDefault(){this.prevented=true;}});
let key=e('ArrowRight');tabbar.events.keydown(key);assert(key.prevented);selected('overview');key=e('End');tabbar.events.keydown(key);selected('monster');
trigger(close);document.events.keydown(e('Escape'));document.events.keydown(e('F4'));assert.strictEqual(closed,3);assert(sounds.every(s=>['hover','click'].includes(s)));
assert(!src.includes('id="sound"')&&!src.includes('id="closed"')&&!src.includes('<audio'));
console.log('PASS: actual F4 JS tabs, detail shortcuts, keyboard navigation, ring animation and native close bridge');

const count={won:3,lost:1,drawn:1};const role={starts:5,...count,kills:10,deaths:0,damage:25,points:100,bestPoints:35,propsBuilt:6,repairs:7,revives:1,healed:22,survived:4,propsDestroyed:2};
const data={v:1,revision:1,ready:true,profile:{nickname:'<img onerror=alert(1)>Тохиро',rank:'user',team:'Люди',className:'Строитель',steamID:'STEAM_0:1:42',steamID64:'76561198000000085',playSeconds:3601,xp:50,level:0},chance:{state:'estimate',percent:34.25,waitRounds:2},overall:{kills:10,deaths:0,damage:25,points:100,bestPoints:35,rounds:count,matches:count},human:role,monster:role};
const encoded=obj=>Buffer.from(JSON.stringify(obj),'utf8').toString('base64');
const value=key=>fields.find(el=>el.attrs['data-stat']===key).textContent;
window.HVMProfileShow(9);window.HVMProfileSetData(encoded(data));
assert.strictEqual(value('nickname'),data.profile.nickname);assert.strictEqual(value('steamID'),'STEAM_0:1:42');assert.strictEqual(value('xp'),'50 XP');assert.strictEqual(value('level'),'0');assert.strictEqual(value('overall.kd'),'Без смертей');assert.strictEqual(value('monster.kpr'),'2,00');assert.strictEqual(value('chancePercent'),'34,3%');assert.strictEqual(arc.style.strokeDasharray,'34.25 100');
assert.strictEqual(bars.find(el=>el.attrs['data-bar']==='rounds.draw').style.width,'20%');
window.HVMProfileSetData(encoded({...data,profile:{...data.profile,xp:900}}));assert.strictEqual(value('xp'),'50 XP');
window.HVMProfileSetData(encoded({...data,revision:2,chance:{state:'assigned'},ready:true}));assert.strictEqual(value('chancePercent'),'—');assert.strictEqual(value('chanceState'),'РОЛЬ НАЗНАЧЕНА');
trigger(new Node('BUTTON','copySteam'));assert.strictEqual(copies,1);assert(avatarRects>0);
window.HVMProfileSetData(encoded({...data,revision:3,ready:false}));assert.strictEqual(value('overall.kills'),'—');
console.log('PASS: real data binding, text-only injection-safe nickname, snapshot revisions, K/D, chance states, XP/level, copy and avatar anchor');

// Hidden updates do not increment the visible XP counter; reopening plays one
// bounded gain animation and reduced motion jumps to the real cached amount.
let rafQueue=[];window.requestAnimationFrame=function(fn){rafQueue.push(fn);};
window.HVMProfileHide(9);window.HVMProfileSetData(encoded({...data,revision:4,profile:{...data.profile,xp:150}}));
assert.strictEqual(value('xp'),'50 XP');assert.strictEqual(rafQueue.length,0);
window.HVMProfileShow(9,false);assert.strictEqual(xpGain.textContent,'+100 XP');assert.strictEqual(value('xp'),'50 XP');
clock+=300;let pending=rafQueue.splice(0);pending.forEach(fn=>fn());assert(parseInt(value('xp'))>50&&parseInt(value('xp'))<150);
clock+=500;pending=rafQueue.splice(0);pending.forEach(fn=>fn());assert.strictEqual(value('xp'),'150 XP');pending=rafQueue.splice(0);pending.forEach(fn=>fn());assert.strictEqual(rafQueue.length,0);
window.HVMProfileHide(9);window.HVMProfileSetData(encoded({...data,revision:5,profile:{...data.profile,xp:250}}));assert.strictEqual(value('xp'),'150 XP');
window.HVMProfileShow(9,true);assert.strictEqual(value('xp'),'250 XP');assert.strictEqual(value('level'),'0');
assert(src.includes('class="panel xp-card"'));
assert(!/В будущем|[Сс] момента обновления|Прогресс уровня пока не включён|<footer>|future-note|tab-note/.test(src));
console.log('PASS: hidden XP gain, bounded visible-only count animation, reduced motion and honest level placeholder');

assert.strictEqual((src.match(/class="role-symbol"><svg viewBox="0 0 24 24" preserveAspectRatio="xMidYMid meet"/g)||[]).length,2);
assert(src.includes('class="level-badge"')&&!src.includes('class="xp-track"'));
console.log('PASS: optical role icon centering and ornamental level badge without fake progress track');

// Tab changes neither mutate stat nodes nor replay graph/XP animation. Geometry
// is coalesced and native callbacks occur only if the viewport/anchor changed.
let oldRects=avatarRects;const oldValues=fields.map(el=>el.textContent);const oldBars=bars.map(el=>el.style.width);const oldNodes=fields.slice();
function drain(){while(rafQueue.length){const callbacks=rafQueue.splice(0);callbacks.forEach(fn=>fn());}}
drain();oldRects=avatarRects;
for(let i=0;i<20;i++){trigger(tabs[i%3]);drain();}
assert.deepStrictEqual(fields.map(el=>el.textContent),oldValues);assert.deepStrictEqual(bars.map(el=>el.style.width),oldBars);assert(fields.every((el,i)=>el===oldNodes[i]));assert.strictEqual(avatarRects,oldRects);
anchorLeft=28;trigger(tabs[0]);drain();assert.strictEqual(avatarRects,oldRects+1);oldRects=avatarRects;
windowEvents.scroll();windowEvents.resize();drain();assert.strictEqual(avatarRects,oldRects);
anchorTop=12;windowEvents.scroll();windowEvents.scroll();drain();assert.strictEqual(avatarRects,oldRects+1);
window.HVMProfileSetData(encoded({...data,revision:6,profile:{...data.profile,xp:250,nickname:'first'}}));window.HVMProfileSetData(encoded({...data,revision:7,profile:{...data.profile,xp:250,nickname:'latest'}}));assert.strictEqual(rafQueue.length,1);drain();assert.strictEqual(value('nickname'),'latest');assert.strictEqual(value('xp'),'250 XP');
assert(!src.includes('animation:bar')&&!src.includes('animation:viewin'));
console.log('PASS: cached stable nodes and metrics across repeated tab switches, deduplicated avatar geometry, coalesced dirty revisions');

assert(src.includes('overflow-y:auto') && src.includes('scrollbar-width:none') && src.includes('::-webkit-scrollbar{display:none;width:0;height:0}'));
console.log('PASS: hidden scrollbars with actual scrolling retained');
