const root=document.getElementById('app')
let recipient="文件传输助手",night=false, mode='demo', current=4, historyStack=[], drawing, chosen=[0,1,2]
const keys=['demo','all','flow','brand']
const hz=(x,y)=>'<button data-mode="'+x+'" class="'+(mode===x?'chosen':'')+'">'+y+'</button>'
function phone(n){return '<div class="fit"><div class="device">'+screen(n,night)+'</div></div>'}
function topBar(){
 return '<div class="top"><a href="#4">'+logo(36)+'ScrollSee <small>设计稿</small></a><nav>'+keys.map((x,i)=>hz(x,['交互演示','全部界面','操作流程','应用图标'][i])).join('')+'</nav><button data-night>'+icon(night?'Sun':'Moon',18)+(night?'浅色':'深色')+'</button></div>'
}
function list(){return '<aside>'+chapters.map((c,i)=>'<details '+(i===flows[current-1].chapter?'open':'')+'><summary>'+num(i+1)+'　'+c+'</summary>'+flows.slice(i*6,i*6+6).map(f=>b(f.id,num(f.id)+'　'+f.title,f.id===current?'chosen':'')).join('')+'</details>').join('')+'</aside>'}
function deck(){
 let f=flows[current-1]
 return '<div class="demo">'+list()+'<div class="stage">'+phone(current)+'</div><div class="notes"><div class="overline">'+num(current)+' / 54　 ·　'+f.kind+'</div><h1>'+f.title+'</h1><p>'+f.help+'</p><h4>下一步与分支</h4>'+
 f.next.map(n=>b(n,'<small>'+num(n)+'</small>'+flows[n-1].title+icon('ArrowUpRight',16),'link')).join('')+
 '<div class="turn">'+b(current===1?54:current-1,icon('ArrowLeft',17)+'上一张')+b(current===54?1:current+1,'下一张'+icon('ArrowRight',17))+'</div><small>点击画面中的按钮，或用方向键浏览。所有数据均为演示内容，系统及微信界面为示意。</small></div></div>'
}
function indexView(){
 return '<div class="wide"><h1>全部界面</h1><p>共 9 组、54 个状态。点击画面进入对应操作。</p>'+
 chapters.map((c,i)=>'<h2>'+num(i+1)+'　'+c+'</h2><div class="gallery">'+flows.slice(i*6,i*6+6).map(f=>'<div data-go="'+f.id+'" tabindex="0" class="tile">'+phone(f.id)+'<b>'+num(f.id)+'　'+f.title+'</b></div>').join('')+'</div>').join('')+'</div>'
}
function routeView(part=routes){
 return part.map(([title,steps],i)=>'<div class="route"><b>'+title+'</b><div>'+steps.map(n=>b(n,'<small>'+num(n)+'</small>'+flows[n-1].title)).join('<span>→</span>')+'</div></div>').join('')
}
function brand(){
 return '<div class="wide"><div class="overline">SCROLLSEE　 /　 APP ICON</div><h1>长页下拉</h1><p>长颈向上，长页上的箭头指向下方。三枚杏黄色背鳍在小尺寸下仍形成清晰的侧面轮廓。</p><div class="variant">'+['Standard','Dark','Tinted'].map((t,i)=>'<section>'+logo(172,t)+'<h2>'+['标准','深色','着色底图'][i]+'</h2><div>'+[20,29,40,57,58,60,72,76,80,87,100,114,120,144,152,167,180,1024].map(n=>'<a download="'+t+'-'+n+'.png" href="'+asset('AppIcon/'+t+'/'+n+'.png')+'">'+n+'</a>').join('')+'</div></section>').join('')+'</div><a href="'+asset('AppIcon/ScrollSee.svg')+'" download="ScrollSee.svg">下载 SVG 母版</a><h2>基础色</h2><div class="swatches">'+['#081D31','#007564','#48E9BC','#FFB75F','#FFFDF6'].map(c=>'<div style="background:'+c+';color:'+(['#081D31','#007564'].includes(c)?'white':'#103339')+'">'+c+'</div>').join('')+'</div></div>'
}
function size(){
 document.querySelectorAll('.fit').forEach(w=>{
 let gallery=!!w.closest('.gallery')
 let scale=Math.min((gallery?w.parentNode.clientWidth-6:w.parentNode.clientWidth-32)/406,gallery?1:(Math.max(615,innerHeight-118))/860,1)
 w.style.width=406*scale+'px';w.style.height=860*scale+'px';w.firstChild.style.transform='scale('+scale+')'
 })
}
function refresh(){
 document.body.classList.toggle('dark',night)
 root.innerHTML=topBar()+[deck,indexView,()=>'<div class="wide"><h1>操作流程</h1><p>选择任意节点进入演示。恢复路径是独立场景，详细跳转见各页分支。</p>'+routeView()+'</div>',brand][keys.indexOf(mode)]()
 size();document.querySelector('aside .chosen')?.scrollIntoView({block:'nearest'})
 if(mode==='demo'){
   const sc=document.querySelector('.canvas .scroll')
   if(current===35)document.querySelector(".dialog h3").textContent="发送给"+recipient
   if(current===22)sc.scrollTop=84
   if(current===27)sc.scrollTop=scrollBoundary(sc)
   if(current===28)sc.scrollTop=136
 }
 window.scrollTo(0,0)
}
function scrollBoundary(sc){return (sc.querySelector('article')?.offsetHeight||0)-165}
function openRoute(){
 let hash=location.hash.slice(1)
 if(keys.includes(hash)) mode=hash
 else{current=Number(hash)>=1&&Number(hash)<=54&&Number.isInteger(+hash)?+hash:4;mode='demo'}
 chosen=[0,1,2];refresh()
}
function go(n){if(location.hash==='#'+n)openRoute();else location.hash=n}
addEventListener('hashchange',openRoute);addEventListener('resize',size)
let moving
document.addEventListener('pointerdown',e=>{
 const el=e.target.closest('.demo .snip,.demo .piece')
 if(!el)return
 el.setPointerCapture(e.pointerId)
 const art=el.querySelector('.stripArt')
 moving={el,art,startX:e.clientX,startY:e.clientY,offset:art?Number(art.dataset.offset||0):0}
})
document.addEventListener('pointermove',e=>{
 if(!moving)return
 const {el,art,startX,startY,offset}=moving
 const box=el.closest('.canvas,.joinArea').getBoundingClientRect()
 if(art){
   const horizontal=el.parentElement.classList.contains('across')
   const scale=box.width/el.parentElement.offsetWidth
   const delta=(horizontal?e.clientX-startX:e.clientY-startY)/scale
   const value=Math.min(120,Math.max(-120,offset+delta))
   art.dataset.offset=value
   art.style.transform=(horizontal?'translateX(':'translateY(')+value+'px)'
 }else{
   const top=el.parentElement.classList.contains('cropTop')
   const other=el.closest('.canvas').querySelector(top?'.cropBottom':'.cropTop')
   const cap=.98-other.getBoundingClientRect().height/box.height
   const y=(e.clientY-box.top)/box.height
   el.parentElement.style.height=100*Math.max(0,Math.min(cap,top?y:1-y))+'%'
 }
})
for(const event of ['pointerup','pointercancel'])document.addEventListener(event,()=>moving=null)
document.addEventListener('click',e=>{
 let t=e.target, a=t.closest('button,[data-go]')
 if(t.closest('.tile'))return go(t.closest('.tile').dataset.go)
 if(t.closest('.poster'))return go(current+1)
 if(t.closest('.count')){
    const phone=t.closest('.phone')
    phone.innerHTML=status(true)+home(false,true)+'<div class="homebar"></div>'
    const panel=phone.querySelector('.hero')
    panel.classList.add('live')
    panel.dataset.go='11'
    panel.innerHTML='<div class="liveLabel">'+icon('CircleDot',16)+'录制已开始</div><h2>请切换到要截图的 App</h2><p>从屏幕底部上滑并停顿，选择目标 App，再慢慢向上滑动。</p>'
    return
 }
 if(t.closest('.s16 .thumb')){
    const tiles=[...document.querySelectorAll('.s16 .thumb')],i=tiles.indexOf(a)
    if(chosen.includes(i))chosen=chosen.filter(x=>x!==i)
    else if(chosen.length<12)chosen.push(i)
    tiles.forEach((tile,j)=>{tile.classList.toggle('sel',chosen.includes(j));tile.querySelector('em').textContent=chosen.includes(j)?chosen.indexOf(j)+1:''})
    let add=document.querySelector('.add');add.disabled=!chosen.length;add.textContent='添加 ('+chosen.length+')';return
 }
 if(a?.hasAttribute('data-review')){
    document.querySelector('.reviewPin').scrollIntoView({block:'center',behavior:'smooth'})
    return
 }
 if(a?.hasAttribute('data-clean')){
    const on=a.getAttribute('aria-checked')==='true'
    a.setAttribute('aria-checked',String(!on));document.querySelector('.a'+a.dataset.clean).hidden=!on;return
 }
 if(a?.hasAttribute('data-reset')){document.querySelectorAll('.cropTop,.cropBottom').forEach(x=>x.style.height='0%');return}
 if(a?.matches('.resetJoin')){refresh();return}
 if(a?.matches('.add')&&chosen.length===1)return go(18)
 if(a?.hasAttribute('data-night')){night=!night;refresh();return}
 if(a?.matches(".contact"))recipient=a.lastChild.textContent
 if(a?.dataset.go)return go(a.dataset.go)
 if(a?.dataset.mode)return go(a.dataset.mode==='demo'?current:a.dataset.mode)
 if(t.closest('.canvas')&&[20,21,22].includes(current))go(current===22?20:22)
})
function coords(e,c){let r=c.getBoundingClientRect();return [Math.max(0,Math.min(1,(e.clientX-r.left)/r.width))*100,Math.max(0,Math.min(1,(e.clientY-r.top)/r.height))*100]}
document.addEventListener('pointerdown',e=>{
 let c=e.target.closest('.demo .draw');if(!c||e.target.closest('.shade'))return
 let mark=document.createElement('div');mark.className='userMark';mark.style.cssText=current===25?'border:3px solid #ef4646':'background:#111';c.append(mark);c.setPointerCapture(e.pointerId);drawing=[c,mark,...coords(e,c)]
})
document.addEventListener('pointermove',e=>{
 if(!drawing)return
 let [c,m,x,y]=drawing,[a,d]=coords(e,c)
 Object.assign(m.style,{left:Math.min(x,a)+'%',top:Math.min(y,d)+'%',width:Math.abs(x-a)+'%',height:Math.abs(y-d)+'%'})
})
for(let key of ['pointerup','pointercancel'])document.addEventListener(key,()=>drawing=null)
document.addEventListener('keydown',e=>{
 if(e.target.tagName==='INPUT')return
 if(e.key==='Enter'&&e.target.classList.contains('tile'))go(e.target.dataset.go)
 if(mode!=='demo')return
 if(e.key==='ArrowRight')go(current%54+1)
 if(e.key==='ArrowLeft')go((current+52)%54+1)
 if(e.key==='Escape')go('all')
})
openRoute()
