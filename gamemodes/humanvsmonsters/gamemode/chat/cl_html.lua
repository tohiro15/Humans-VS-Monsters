-- Self-contained DHTML layout adapted from design/chat-prototype.html.
-- No website, remote script, demo data, or Lua RunString bridge.
HVM.Chat.HTML=[==[
<!doctype html><html lang="ru"><head><meta charset="utf-8">
<style>
@font-face{font-family:PT;src:url('asset://garrysmod/resource/fonts/PT_Sans-Web-Regular.ttf')}
:root{color-scheme:dark;--bg:#1f2b3a;--surface:#273546;--raised:#314356;--line:#6c849b55;--text:#ebf1f5;--muted:#b4c3cf;--blue:#8bc9fa;--coral:#ff9c7f}
*{box-sizing:border-box}html,body{height:100%;margin:0;overflow:hidden;background:transparent;color:var(--text);font:14px PT,'Segoe UI',sans-serif}
button,input{font:inherit}button{color:inherit;border:1px solid var(--line);border-radius:8px;background:#ffffff06;padding:7px 10px;cursor:pointer}button:hover{background:#ffffff10;border-color:#8bc9fa77}button:focus,input:focus{outline:1px solid var(--blue)}[hidden]{display:none!important}
.chat{height:100%;display:flex;flex-direction:column;border:1px solid var(--line);border-radius:12px;background:#1f2b3aef;overflow:hidden}
.tabs{display:flex;justify-content:space-between;gap:12px;padding:0 12px;border-bottom:1px solid var(--line);flex:none}.tab{color:var(--muted);background:none;border:0;border-bottom:2px solid transparent;border-radius:0;padding:10px 0;white-space:nowrap;font-size:13px}.tab[aria-selected=true]{color:var(--blue);border-bottom-color:var(--blue)}
.log{overflow:auto;flex:1;min-height:0;padding:10px 10px 4px;scrollbar-width:thin;scrollbar-color:#6c849b66 transparent}
.message{padding:7px 8px;margin-bottom:5px;border:1px solid transparent;border-radius:8px;user-select:text}.message:hover{background:#ffffff04}
.meta{display:flex;align-items:center;gap:7px;min-height:16px;flex-wrap:wrap;font-size:12px}.nick{font-weight:bold;font-size:14px}.blue{color:var(--blue)}.coral{color:var(--coral)}.tag{font-size:9px;letter-spacing:.04em;border:1px solid #6c849b44;border-radius:4px;padding:2px 4px;color:var(--muted)}
time{color:#8e9faf;font-size:10px;margin-left:auto}.body{white-space:pre-wrap;overflow-wrap:anywhere;line-height:1.45;margin:3px 0 0;color:#fff}.announcement{background:#ff9c7f09;border-color:#ff9c7f33}.announcement .tag{color:var(--coral)}.system{color:var(--muted)}
.composer{position:relative;margin:6px 10px 10px;padding:9px;border:1px solid #6c849b44;border-radius:10px;background:#273546c9;flex:none}.input-row{display:flex;align-items:center;gap:8px}.field{min-width:0;flex:1;background:#17232fcc;border:1px solid #6c849b66;color:#fff;border-radius:8px;padding:9px;outline:none}
.send{background:#8bc9fa;color:#172939;border-color:#8bc9fa;font-weight:bold;white-space:nowrap}.hint-line{display:flex;gap:8px;margin-top:8px;font-size:11px;color:var(--muted);align-items:center}.counter{margin-left:auto;white-space:nowrap}.announce-button{color:var(--coral);padding:3px 6px;font-size:11px}
.suggestions{position:absolute;bottom:calc(100% + 6px);left:0;right:0;background:#273546;border:1px solid #6c849b88;border-radius:9px;padding:7px;z-index:2}.suggest-list{max-height:136px;overflow:auto}.suggestion{width:100%;text-align:left;display:flex;gap:8px;border:1px solid transparent;padding:6px}.suggestion strong{color:var(--blue)}.suggestion span{color:var(--muted);font-size:11px}.suggestion.active{background:#8bc9fa11;border-color:#8bc9fa66}
.copy-menu{position:fixed;z-index:10;padding:4px;border:1px solid #6c849b88;border-radius:8px;background:#273546}.copy-menu button{border:0}.empty{padding:20px;text-align:center;color:var(--muted)}.notice{margin:5px 0 0;font-size:11px;color:var(--blue)}.notice:empty{display:none}
@media(max-width:360px){.tabs{gap:4px;padding:0 6px}.tab{font-size:11px}.composer{margin:5px;padding:6px}.send{font-size:12px;padding:5px}.hint-line{gap:4px}}
</style></head><body>
<section class="chat">
<nav class="tabs" role="tablist" aria-label="Каналы чата"><button class="tab" aria-selected="true" data-filter="all">Все</button><button class="tab" aria-selected="false" data-filter="local">Локальный</button><button class="tab" aria-selected="false" data-filter="global">Глобальный</button><button class="tab" aria-selected="false" data-filter="announce">Объявления</button></nav>
<div class="log" id="log" role="region" aria-label="История сообщений" tabindex="0"></div>
<form class="composer" id="form" autocomplete="off">
<div class="suggestions" id="suggestions" hidden><div class="suggest-list" id="suggestList"></div></div>
<div class="input-row"><input class="field" id="input" aria-label="Сообщение" maxlength="1120" placeholder="Напишите тем, кто рядом…"><button type="submit" class="send">Отправить</button></div>
<div class="hint-line"><span>! команды · ↑ ↓ история</span><button type="button" class="announce-button" id="announce" hidden>Объявление</button><span class="counter" id="counter">0 / 280</span></div>
<div class="notice" id="notice"></div></form></section>
<div class="copy-menu" id="copyMenu" hidden><button type="button" id="copyMessage">Скопировать</button></div>
<script>
'use strict';
var input=document.getElementById('input'),log=document.getElementById('log'),form=document.getElementById('form'),
suggestions=document.getElementById('suggestions'),suggestList=document.getElementById('suggestList'),
copyMenu=document.getElementById('copyMenu'),counter=document.getElementById('counter'),notice=document.getElementById('notice');
var messages=[],history=[],commands=[],matches=[],at=0,draft='',active=0,dismissed=false,filter='all',limit=280,historyLimit=100,copyTarget=null;
function hvmText(tag,cls,value){var node=document.createElement(tag);node.className=cls||'';node.textContent=value||'';return node;}
function clear(node){while(node.firstChild)node.removeChild(node.firstChild);}
function channelName(channel){return {local:'ЛОКАЛЬНЫЙ',global:'ГЛОБАЛЬНЫЙ',announce:'ОБЪЯВЛЕНИЕ',system:'СИСТЕМА'}[channel]||'СИСТЕМА';}
function row(m){
 var row=hvmText('article','message'+(m.channel==='announce'?' announcement':'')+(m.channel==='system'?' system':''));
 row.tabIndex=0;
 var meta=hvmText('div','meta');meta.appendChild(hvmText('span','nick '+(m.monster?'coral':'blue'),m.nick));meta.appendChild(hvmText('span','tag',channelName(m.channel)));meta.appendChild(hvmText('time','',m.time));
 row.appendChild(meta);row.appendChild(hvmText('p','body',m.text));
 row.addEventListener('contextmenu',function(e){e.preventDefault();openCopy(m,e.clientX,e.clientY);});
 row.addEventListener('keydown',function(e){if(e.key==='ContextMenu'||(e.shiftKey&&e.key==='F10')){e.preventDefault();var r=row.getBoundingClientRect();openCopy(m,r.left+10,r.top+10);}});
 return row;
}
function render(){
 clear(log);var visible=messages.filter(function(m){return filter==='all'||m.channel===filter||m.channel==='system';});
 if(!visible.length)log.appendChild(hvmText('div','empty','В этом канале пока тихо.'));
 visible.forEach(function(m){log.appendChild(row(m));});log.scrollTop=log.scrollHeight;
}
function selectFilter(next){
 filter=next;
 Array.prototype.forEach.call(document.querySelectorAll('[data-filter]'),function(tab){tab.setAttribute('aria-selected',String(tab.dataset.filter===filter));});
 input.placeholder=filter==='global'?'Сообщение всему серверу…':'Напишите тем, кто рядом…';notice.textContent='';render();
}
Array.prototype.forEach.call(document.querySelectorAll('[data-filter]'),function(tab){tab.addEventListener('click',function(){selectFilter(tab.dataset.filter);});});
function openCopy(m,x,y){
 copyTarget=m;copyMenu.hidden=false;copyMenu.style.left=Math.max(0,Math.min(x,window.innerWidth-copyMenu.offsetWidth))+'px';copyMenu.style.top=Math.max(0,Math.min(y,window.innerHeight-copyMenu.offsetHeight))+'px';
}
function closeCopy(){copyMenu.hidden=true;copyTarget=null;}
document.getElementById('copyMessage').addEventListener('click',function(){if(copyTarget&&window.hvm)window.hvm.copy('['+copyTarget.time+'] ['+channelName(copyTarget.channel)+'] '+copyTarget.nick+': '+copyTarget.text);closeCopy();});
document.addEventListener('click',function(e){if(!copyMenu.contains(e.target))closeCopy();});
function update(){
 var n=Array.from(input.value).length;if(n>limit){input.value=Array.from(input.value).slice(0,limit).join('');n=limit;}
 counter.textContent=n+' / '+limit;
 var token=input.value.match(/^!([^\s]*)$/);matches=token&&!dismissed?commands.filter(function(c){return c.name.indexOf(token[1].toLowerCase())===0;}).slice(0,12):[];
 if(active>=matches.length)active=0;clear(suggestList);
 matches.forEach(function(c,index){var b=hvmText('button','suggestion'+(index===active?' active':''));b.type='button';b.appendChild(hvmText('strong','','!'+c.name));b.appendChild(hvmText('span','',c.args));b.addEventListener('click',function(){choose(index);});suggestList.appendChild(b);});
 suggestions.hidden=!matches.length;
}
function choose(index){if(!matches[index])return;input.value='!'+matches[index].name+' ';dismissed=true;update();input.focus();}
input.addEventListener('input',function(){dismissed=false;active=0;update();});
form.addEventListener('submit',function(e){
 e.preventDefault();var text=input.value.trim();if(!text||!window.hvm)return;
 if(Array.from(text).length>limit)return;
 history.push(text);if(history.length>50)history.shift();at=history.length;draft='';input.value='';dismissed=false;update();
 window.hvm.submit(text,filter==='global');if(filter==='announce'&&text.indexOf('/announce ')!==0)notice.textContent='Обычное сообщение отправлено в локальный канал.';else notice.textContent='';
 input.focus();
});
input.addEventListener('keydown',function(e){
 if(e.key==='Escape'){e.preventDefault();if(!copyMenu.hidden){closeCopy();return;}if(matches.length){dismissed=true;update();return;}if(window.hvm)window.hvm.close();return;}
 if(matches.length&&(e.key==='ArrowUp'||e.key==='ArrowDown'||e.key==='Tab')){
 e.preventDefault();if(e.key==='Tab'){choose(active);return;}active=(active+(e.key==='ArrowUp'?-1:1)+matches.length)%matches.length;update();return;}
 if(e.key==='ArrowUp'||e.key==='ArrowDown'){e.preventDefault();if(at===history.length)draft=input.value;at=Math.max(0,Math.min(history.length,at+(e.key==='ArrowUp'?-1:1)));input.value=at===history.length?draft:history[at];update();}
});
document.addEventListener('keydown',function(e){if(e.key==='Escape'&&e.target!==input){e.preventDefault();if(!copyMenu.hidden)closeCopy();else if(window.hvm)window.hvm.close();}});
document.getElementById('announce').addEventListener('click',function(){input.value='/announce '+input.value;input.focus();update();});
window.hvmSetMessages=function(value){messages=Array.isArray(value)?value.slice(-historyLimit):[];render();};
window.hvmAddMessage=function(m){if(messages.some(function(v){return v.id===m.id;}))return;messages.push(m);if(messages.length>historyLimit)messages.shift();render();};
window.hvmSetStaff=function(value){commands=value.commands||[];document.getElementById('announce').hidden=!value.announce;limit=value.limit||280;historyLimit=value.historyLimit||100;update();};
window.hvmFocus=function(global){if(global)selectFilter('global');input.focus();update();};
render();update();
</script></body></html>
]==]
