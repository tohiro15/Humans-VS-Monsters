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
const copySteam=new Node('BUTTON','copySteam'),copyFeedback=new Node('SPAN','copyFeedback'),copyGlyph=new Node('svg','copyGlyph');copySteam.disabled=true;copyGlyph.parentNode=copySteam;
const fields=[...src.matchAll(/data-stat="([^"]+)"/g)].map(m=>new Node('B','',{'data-stat':m[1]}));
const bars=[...src.matchAll(/data-bar="([^"]+)"/g)].map(m=>new Node('SPAN','',{'data-bar':m[1]}));
let anchorLeft=20,anchorTop=40;const avatarAnchor={getBoundingClientRect(){return {left:anchorLeft,top:anchorTop,width:84,height:84};}};
const xpGain=new Node('SMALL','xpGain'),xpCard=new Node('SECTION','xpCard'),levelBadge=new Node('DIV','levelBadge'),levelArc=new Node('CIRCLE','levelArc');
const document={events:{},querySelectorAll(q){return q==='.tab'?tabs:q==='.view'?views:q==='[data-stat]'?fields:bars;},querySelector(q){return q==='.tabs'?tabbar:q==='.xp-card'?xpCard:null;},getElementById(id){return id==='chanceRing'?ring:id==='avatarAnchor'?avatarAnchor:id==='xpGain'?xpGain:id==='levelBadge'?levelBadge:id==='levelArc'?levelArc:id==='copySteam'?copySteam:id==='copyFeedback'?copyFeedback:tabs.find(t=>t.id===id);},addEventListener(k,f){this.events[k]=f;}};
const bridge={ready(){ready++;},copySteamID(epoch){assert.strictEqual(epoch,9);copies++;},avatarRect(epoch,x,y,w,h,vw,vh){assert.strictEqual(epoch,9);assert([x,y,w,h,vw,vh].every(Number.isFinite));avatarRects++;},sound(k){assert(['hover','click'].includes(k));sounds.push(k);},close(){closed++;}};
const windowEvents={};const window={hvmProfile:bridge,innerWidth:2048,innerHeight:864,addEventListener(k,f){windowEvents[k]=f;},atob:base64=>Buffer.from(base64,'base64').toString('binary'),requestAnimationFrame:function(f){assert.strictEqual(this,window);f();}};
let clock=100,timerID=0;const timers=new Map();vm.runInNewContext(script,{document,window,Date:{now(){return clock;}},setTimeout(fn){timers.set(++timerID,fn);return timerID;},clearTimeout(id){timers.delete(id);}});
assert(loaded&&ready===1);window.HVMProfileReady();assert(ready===2);assert(copySteam.disabled);document.events.click({target:copyGlyph});assert.strictEqual(copies,0);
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
const data={v:1,revision:1,ready:true,profile:{nickname:'<img onerror=alert(1)>Тохиро',rank:'user',team:'Люди',className:'Строитель',steamID:'STEAM_0:1:42',steamID64:'76561198000000085',playSeconds:3601,xp:50,level:0,maxLevel:100,levelXP:50,nextLevelXP:100},chance:{state:'estimate',percent:34.25,waitRounds:2},overall:{kills:10,deaths:0,damage:25,points:100,bestPoints:35,rounds:count,matches:count},human:role,monster:role};
const encoded=obj=>Buffer.from(JSON.stringify(obj),'utf8').toString('base64');
const value=key=>fields.find(el=>el.attrs['data-stat']===key).textContent;
window.HVMProfileShow(9);window.HVMProfileSetData(encoded(data));
assert.strictEqual(value('nickname'),data.profile.nickname);assert.strictEqual(value('steamID'),'STEAM_0:1:42');assert.strictEqual(value('xp'),'50 XP');assert.strictEqual(value('level'),'0');assert.strictEqual(value('levelProgress'),'50 / 100 XP');assert.strictEqual(bars.find(el=>el.attrs['data-bar']==='levelProgress').style.width,'50%');assert.strictEqual(levelArc.style.strokeDasharray,'50 100');assert.strictEqual(value('overall.kd'),'Без смертей');assert.strictEqual(value('monster.kpr'),'2,00');assert.strictEqual(value('chancePercent'),'34,3%');assert.strictEqual(arc.style.strokeDasharray,'34.25 100');
assert.strictEqual(bars.find(el=>el.attrs['data-bar']==='rounds.draw').style.width,'20%');
window.HVMProfileSetData(encoded({...data,profile:{...data.profile,xp:900}}));assert.strictEqual(value('xp'),'50 XP');
window.HVMProfileSetData(encoded({...data,revision:2,chance:{state:'assigned'},ready:true}));assert.strictEqual(value('chancePercent'),'—');assert.strictEqual(value('chanceState'),'РОЛЬ НАЗНАЧЕНА');
assert.strictEqual(copySteam.disabled,false);document.events.mouseover({target:copyGlyph});assert.strictEqual(copies,0);
trigger(copyGlyph);assert.strictEqual(copies,1);assert.strictEqual(copySteam.attrs['data-copied'],'false');
window.HVMProfileCopied(8);assert.strictEqual(copySteam.attrs['data-copied'],'false');
window.HVMProfileCopied(9);assert.strictEqual(copySteam.attrs['data-copied'],'true');assert.strictEqual(copySteam.attrs.title,'Скопировано');assert.strictEqual(value('steamID'),'STEAM_0:1:42');assert.strictEqual(copyFeedback.textContent,'SteamID скопирован');
for(const fn of [...timers.values()])fn();assert.strictEqual(copySteam.attrs['data-copied'],'false');assert.strictEqual(copyFeedback.textContent,'');
trigger(copySteam);assert.strictEqual(copies,2);window.HVMProfileCopied(9);assert.strictEqual(copySteam.attrs['data-copied'],'true');assert(avatarRects>0);
assert(src.includes('class="copy-glyph"')&&src.includes('class="copy-outline"')&&src.includes('class="copy-check"')&&src.includes('aria-label="Скопировать SteamID"'));
window.HVMProfileSetData(encoded({...data,revision:3,ready:false}));assert.strictEqual(value('overall.kills'),'—');
console.log('PASS: real data binding, injection-safe text, cached revisions, private SteamID glyph/click/epoch ack/timeout/disabled, avatar anchor');

// Hidden updates do not increment the visible XP counter; reopening plays one
// bounded gain animation and reduced motion jumps to the real cached amount.
let rafQueue=[];window.requestAnimationFrame=function(fn){rafQueue.push(fn);};
window.HVMProfileHide(9);assert.strictEqual(copySteam.attrs['data-copied'],'false');window.HVMProfileCopied(9);assert.strictEqual(copySteam.attrs['data-copied'],'false');window.HVMProfileSetData(encoded({...data,revision:4,profile:{...data.profile,xp:150,level:1,levelXP:50,nextLevelXP:200}}));
assert.strictEqual(value('xp'),'50 XP');assert.strictEqual(rafQueue.length,0);
window.HVMProfileShow(9,false);assert.strictEqual(xpGain.textContent,'+100 XP');assert.strictEqual(value('xp'),'50 XP');
const progressBar=bars.find(el=>el.attrs['data-bar']==='levelProgress');
function frame(ms){clock+=ms;const callbacks=rafQueue.splice(0);callbacks.forEach(fn=>fn());}
function synchronizedRing(){assert.strictEqual(parseFloat(levelArc.style.strokeDasharray),parseFloat(progressBar.style.width));}
frame(210);assert(parseInt(value('xp'))>50&&parseInt(value('xp'))<100);assert.strictEqual(value('level'),'0');synchronizedRing();
frame(590);assert.strictEqual(value('xp'),'100 XP');assert.strictEqual(progressBar.style.width,'100%');assert.strictEqual(levelBadge.attrs['data-flash'],'true');assert.strictEqual(value('level'),'0');
frame(120);assert.strictEqual(value('level'),'1');assert.strictEqual(progressBar.style.width,'0%');assert.strictEqual(levelArc.style.strokeDasharray,'0 100');assert.strictEqual(levelBadge.attrs['data-flash'],'true');
frame(200);assert(parseFloat(progressBar.style.width)>0&&parseFloat(progressBar.style.width)<25);synchronizedRing();assert.strictEqual(levelBadge.attrs['data-flash'],'false');
frame(800);assert.strictEqual(value('xp'),'150 XP');assert.strictEqual(progressBar.style.width,'25%');assert.strictEqual(levelArc.style.strokeDasharray,'25 100');frame(0);assert.strictEqual(rafQueue.length,0);
window.HVMProfileHide(9);window.HVMProfileSetData(encoded({...data,revision:5,profile:{...data.profile,xp:250,level:3,levelXP:0,nextLevelXP:300}}));assert.strictEqual(value('xp'),'150 XP');
window.HVMProfileShow(9,true);assert.strictEqual(value('xp'),'250 XP');assert.strictEqual(value('level'),'3');assert.strictEqual(value('levelProgress'),'0 / 300 XP');assert.strictEqual(levelArc.style.strokeDasharray,'0 100');assert.strictEqual(levelBadge.attrs['data-flash'],'false');
assert(src.includes('class="panel xp-card"'));
assert(!/В будущем|[Сс] момента обновления|Прогресс уровня пока не включён|<footer>|future-note|tab-note/.test(src));
console.log('PASS: hidden XP gain, bounded visible-only count animation, reduced motion and honest level placeholder');

assert.strictEqual((src.match(/class="role-symbol"><svg viewBox="0 0 24 24" preserveAspectRatio="xMidYMid meet"/g)||[]).length,2);
assert(src.includes('class="level-badge"')&&src.includes('class="xp-progress-track"'));
console.log('PASS: optical role icon centering and actual level progress track');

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
window.HVMProfileSetData(encoded({...data,revision:6,profile:{...data.profile,xp:250,level:3,levelXP:0,nextLevelXP:300,nickname:'first'}}));window.HVMProfileSetData(encoded({...data,revision:7,profile:{...data.profile,xp:250,level:3,levelXP:0,nextLevelXP:300,nickname:'latest'}}));assert.strictEqual(rafQueue.length,1);drain();assert.strictEqual(value('nickname'),'latest');assert.strictEqual(value('xp'),'250 XP');
assert(!src.includes('animation:bar')&&!src.includes('animation:viewin'));
console.log('PASS: cached stable nodes and metrics across repeated tab switches, deduplicated avatar geometry, coalesced dirty revisions');

assert(src.includes('overflow-y:auto') && src.includes('scrollbar-width:none') && src.includes('::-webkit-scrollbar{display:none;width:0;height:0}'));
console.log('PASS: hidden scrollbars with actual scrolling retained');

window.HVMProfileSetData(encoded({...data,revision:8,profile:{...data.profile,xp:10000,level:100,maxLevel:100,levelXP:0,nextLevelXP:0}}));drain();assert.strictEqual(value('level'),'100');assert.strictEqual(value('levelProgress'),'MAX');assert.strictEqual(value('levelProgressLabel'),'Максимальный уровень');assert.strictEqual(bars.find(el=>el.attrs['data-bar']==='levelProgress').style.width,'100%');assert.strictEqual(levelArc.style.strokeDasharray,'100 100');
window.HVMProfileSetData(encoded({...data,revision:9,profile:{nickname:'Unknown'},ready:false}));drain();assert(copySteam.disabled);trigger(copySteam);assert.strictEqual(copies,2);assert.strictEqual(value('xp'),'—');assert.strictEqual(value('level'),'—');assert.strictEqual(value('levelProgress'),'—');assert.strictEqual(bars.find(el=>el.attrs['data-bar']==='levelProgress').style.width,'0%');assert.strictEqual(levelArc.style.strokeDasharray,'0 100');
console.log('PASS: known max level and unknown baseline presentation');

window.HVMProfileSetData(encoded({...data,revision:10,profile:{...data.profile,xp:100000000000,level:42,maxLevel:100,levelXP:4294967296,nextLevelXP:8589934592}}));drain();assert.strictEqual(value('xp'),'100 000 000 000 XP');assert.strictEqual(value('levelProgress'),'4 294 967 296 / 8 589 934 592 XP');assert.strictEqual(bars.find(el=>el.attrs['data-bar']==='levelProgress').style.width,'50%');
window.HVMProfileSetData(encoded({...data,revision:11,profile:{...data.profile,xp:9007199254740991,level:100,maxLevel:100,levelXP:0,nextLevelXP:0}}));drain();assert.strictEqual(value('xp'),'9 007 199 254 740 991 XP');
window.HVMProfileSetData(encoded({...data,revision:12,profile:{xp:100000000000},ready:true}));drain();assert.strictEqual(value('xp'),'100 000 000 000 XP');assert.strictEqual(value('level'),'—');assert.strictEqual(value('levelProgress'),'—');
console.log('PASS: 64-bit safe XP formatting, above uint32 level thresholds, invalid-config fallback with known XP');

// Bounded multi-level gain: only the old and final authoritative tuples exist.
// No invented level costs, no repeated flash on a tab switch or same reopen.
window.HVMProfileHide(9);
window.HVMProfileSetData(encoded({...data,revision:13,profile:{...data.profile,xp:80,level:0,levelXP:80,nextLevelXP:100}}));
window.HVMProfileShow(9,false);drain();
assert.strictEqual(value('xp'),'80 XP');assert.strictEqual(xpGain.textContent,'');assert.strictEqual(levelBadge.attrs['data-flash'],'false');
window.HVMProfileSetData(encoded({...data,revision:14,profile:{...data.profile,xp:440,level:3,levelXP:40,nextLevelXP:200}}));
frame(0);assert.strictEqual(value('level'),'0');
const beforeLevelSounds=sounds.length;
frame(800);assert.strictEqual(value('level'),'0');assert.strictEqual(progressBar.style.width,'100%');assert.strictEqual(levelBadge.attrs['data-flash'],'true');
frame(120);assert.strictEqual(value('level'),'1');assert.strictEqual(value('xp'),'100 XP');assert.strictEqual(value('levelProgress'),'—');assert.strictEqual(progressBar.style.width,'0%');synchronizedRing();
frame(400);assert.strictEqual(value('levelProgressLabel'),'Переход уровня');assert(parseFloat(progressBar.style.width)>0&&parseFloat(progressBar.style.width)<100);
trigger(tabs[1]);trigger(tabs[0]);assert.strictEqual(value('level'),'1');
frame(520);assert.strictEqual(value('level'),'2');assert.strictEqual(value('levelProgress'),'—');synchronizedRing();
frame(900);assert.strictEqual(value('level'),'3');assert.strictEqual(value('xp'),'400 XP');assert.strictEqual(progressBar.style.width,'0%');synchronizedRing();
assert.strictEqual(sounds.length,beforeLevelSounds+2); // only two deliberate tab clicks
frame(320);assert(parseFloat(progressBar.style.width)>0&&parseFloat(progressBar.style.width)<20);synchronizedRing();
frame(800);frame(0);assert.strictEqual(value('xp'),'440 XP');assert.strictEqual(value('levelProgress'),'40 / 200 XP');assert.strictEqual(progressBar.style.width,'20%');assert.strictEqual(levelBadge.attrs['data-flash'],'false');
window.HVMProfileHide(9);window.HVMProfileShow(9,false);drain();assert.strictEqual(xpGain.textContent,'');assert.strictEqual(rafQueue.length,0);
window.HVMProfileSetData(encoded({...data,revision:15,profile:{...data.profile,xp:460,level:3,levelXP:60,nextLevelXP:200}}));
frame(0);frame(300);assert(parseFloat(progressBar.style.width)>20&&parseFloat(progressBar.style.width)<30);synchronizedRing();
window.HVMProfileHide(9);assert.strictEqual(value('xp'),'460 XP');assert.strictEqual(progressBar.style.width,'30%');window.HVMProfileShow(9,false);drain();assert.strictEqual(xpGain.textContent,'');
window.HVMProfileSetData(encoded({...data,revision:16,profile:{...data.profile,xp:420,level:3,levelXP:20,nextLevelXP:200}}));frame(0);drain();
assert.strictEqual(value('xp'),'420 XP');assert.strictEqual(progressBar.style.width,'10%');assert.strictEqual(xpGain.textContent,'');assert.strictEqual(levelBadge.attrs['data-flash'],'false');
console.log('PASS: synchronized actual level ring/bar, white flash and number swap, multi-level coalescing, interrupted hide, no replay or decrease celebration');

// A correction while the animated counter is still below the new total
// must compare to the previous authoritative target, not celebrate again.
window.HVMProfileSetData(encoded({...data,revision:17,profile:{...data.profile,xp:480,level:3,levelXP:80,nextLevelXP:200}}));
frame(0);frame(100);assert(parseInt(value('xp'))<470);
window.HVMProfileSetData(encoded({...data,revision:18,profile:{...data.profile,xp:470,level:3,levelXP:70,nextLevelXP:200}}));
frame(0);drain();
assert.strictEqual(value('xp'),'470 XP');assert.strictEqual(progressBar.style.width,'35%');assert.strictEqual(xpGain.textContent,'');assert.strictEqual(levelBadge.attrs['data-flash'],'false');
console.log('PASS: mid-animation authoritative decrease snaps without false reward');


// First F4 open after a closed-session gain: native primes the earlier real
// snapshot, queues latest snapshot, then Show. No level/XP cue for the seed.
window.HVMProfileHide(9);
const seed={...data,revision:19,profile:{...data.profile,xp:500,level:4,levelXP:100,nextLevelXP:1000}};
window.HVMProfilePrimeXP(encoded(seed));
window.HVMProfileSetData(encoded({...seed,revision:20,profile:{...seed.profile,xp:501,levelXP:101}}));
assert.strictEqual(value('xp'),'500 XP');window.HVMProfileShow(9,false);
assert.strictEqual(xpGain.textContent,'+1 XP');const beforeCue=sounds.length;
frame(300);assert(parseFloat(progressBar.style.width)>10&&parseFloat(progressBar.style.width)<10.1);assert.strictEqual(value('xp'),'500 XP');synchronizedRing();
frame(650);frame(0);assert.strictEqual(value('xp'),'501 XP');assert(Math.abs(parseFloat(progressBar.style.width)-10.1)<1e-10);assert.strictEqual(sounds.length,beforeCue);
window.HVMProfileHide(9);window.HVMProfileShow(9,false);drain();assert.strictEqual(xpGain.textContent,'');
// A huge jump runs the real level counter through intermediate reached
// integers with one smooth bounded visual sweep; no private costs, no audio.
window.HVMProfileSetData(encoded({...seed,revision:21,profile:{...seed.profile,xp:5000,level:100,maxLevel:100,levelXP:0,nextLevelXP:0}}));
frame(0);frame(920);assert.strictEqual(value('level'),'5');assert.strictEqual(progressBar.style.width,'0%');
frame(400);const lv1=Number(value('level'));assert(lv1>5&&lv1<30);assert.strictEqual(value('levelProgressLabel'),'Переход уровня');assert.strictEqual(value('levelProgress'),'—');synchronizedRing();
const ring1=parseFloat(progressBar.style.width);frame(700);const lv2=Number(value('level'));assert(lv2>lv1&&lv2<80&&parseFloat(progressBar.style.width)>ring1);synchronizedRing();
frame(1000);const lv3=Number(value('level'));assert(lv3>lv2&&lv3<100);synchronizedRing();
frame(500);assert.strictEqual(value('level'),'99');assert.strictEqual(progressBar.style.width,'100%');
frame(150);assert.strictEqual(value('level'),'100');assert.strictEqual(progressBar.style.width,'0%');synchronizedRing();
frame(1000);frame(0);assert.strictEqual(value('xp'),'5 000 XP');assert.strictEqual(value('levelProgress'),'MAX');assert.strictEqual(progressBar.style.width,'100%');
assert.strictEqual(sounds.length,beforeCue);window.HVMProfileHide(9);window.HVMProfileShow(9,false);drain();assert.strictEqual(rafQueue.length,0);assert.strictEqual(xpGain.textContent,'');
console.log('PASS: native prime-before-show, fractional one-XP fill, actual small level steps, smooth 4→100 counter, no fake costs, audio or replay');
