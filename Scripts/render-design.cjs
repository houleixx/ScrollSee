// Run from the repository root. See Design/README.md for prerequisites.
const fs=require('node:fs'),path=require('node:path'),{pathToFileURL}=require('node:url')
const {chromium}=require('playwright-core')
const out='Design/Deliverables', dir='Design/Prototype'
const read=file=>fs.readFileSync(file,'utf8')
const url=pathToFileURL(path.resolve('Design/index.html')).href
const ensure=folder=>fs.mkdirSync(folder,{recursive:true})
ensure(out)
async function board(page){
 await page.addStyleTag({path:path.join(dir,'print.css')})
 await page.evaluate(()=>{
  document.body.className='book'
  function device(n,dark=false){return '<div class="device">'+screen(n,dark)+'</div>'}
  const hi=(size,theme='Standard')=>logo(size,theme).replace('180.png','1024.png')
  const pages=[]
  for(const [name,steps] of routes)steps.slice(1).forEach((to,i)=>{
    if(!flows[steps[i]-1].next.includes(to))throw Error(name+" missing transition "+steps[i]+" -> "+to)
  })
  function add(title,inside,theme='',caption='ScrollSee　 /　 界面与操作流程'){
    pages.push('<section class="board '+theme+'" id="sheet'+(pages.length+1)+'"><div class="boardTop"><span>'+logo(34)+' ScrollSee</span><a href="#sheet3">'+title+'</a></div>'+inside+'<div class="foot"><a href="#sheet3">'+caption+'</a><b>'+num(pages.length+1)+' / 40</b></div></section>')
  }
  add('iPhone　 •　 UI DESIGN　 /　 02','<div class="halo"></div><div class="coverText">'+hi(144)+'<h1>ScrollSee</h1><h2>界面与操作流程</h2><p>从第一次录屏到分享长图<br>54 个界面状态　 /　 浅色与深色</p><strong>01　品牌　　02　流程　　03　界面</strong></div>'+device(4)+device(20,true),'cover','设计提案　 /　 系统与第三方界面为流程示意')
  add('01　 /　 品牌与组件','<h1 class="introTitle">长页下拉 · ScrollSee</h1><p class="lead">用长颈表现纵向延伸，用长页和向下箭头表现滚动截图。杏黄背鳍、薄荷绿轮廓和深蓝底色构成识别特征。</p><div class="styleRow">'+['Standard','Dark','Tinted'].map((t,i)=>'<div>'+hi(235,t)+'<h3>'+['标准','深色','着色底图'][i]+'</h3></div>').join('')+'</div><div class="swatches">'+['#081D31','#007564','#48E9BC','#FFB75F','#FFF5D6'].map((hex,i)=>'<div style="background:'+hex+';color:'+(i<2?'white':'#103339')+'">'+hex+'</div>').join('')+'</div><div class="specs"><div><h3>图标交付</h3><p>SVG 矢量母版。三种外观各 18 种尺寸。1024 px 母图不预切圆角，着色底图由系统应用用户选择的颜色。</p></div><div><h3>排版与布局</h3><p>390 × 844 pt 设计基准。使用系统字体，正文 16–17 pt，说明 13–14 pt。页面边距 20 pt，关键操作采用高对比度实色。</p></div><div><h3>交互约定</h3><p>绿色表示主操作与选中，红色表示停止或清除。系统弹窗、第三方应用和模拟数据仅解释操作路径。</p></div></div>')
  for(let k of [0,1])add('02　 /　 流程索引　 '+(k+1)+' of 2','<h1 class="introTitle">'+(k?'编辑、分享与恢复':'从采集到长图')+'</h1><p class="lead">节点数字是界面编号。点击节点跳到对应的浅色设计页。完整分支可在交互原型中查看。</p>'+routeView(routes.slice(6*k,6*k+6)).replace(/<button [^>]*data-go="(\d+)"[^>]*>(.*?)<\/button>/g,(_,n,t)=>'<a style="text-decoration:none" href="#sheet'+(5+Math.floor((+n-1)/3))+'">'+t+'</a>'))
  for(let dark of [false,true])for(let i=0;i<flows.length;i+=3){
    add('03　 /　 '+(dark?'深色':'浅色')+'界面　 ·　 '+num(i+1)+' – '+num(i+3),'<div class="boardHead"><h2>'+num(Math.floor(i/6)+1)+'　'+chapters[Math.floor(i/6)]+'</h2><span>'+(dark?'深色模式':'浅色模式')+'</span></div><div class="spread">'+flows.slice(i,i+3).map(f=>'<div class="column">'+device(f.id,dark)+'<h3><span>'+num(f.id)+'</span>'+f.title+'<small>'+f.kind+'</small></h3><p>'+f.help+'</p></div>').join('')+'</div>',dark?'bdark':'','返回流程索引　 /　 系统和第三方界面为示意')
  }
  root.innerHTML=pages.join('')
  document.querySelectorAll('.s22 .canvas .scroll').forEach(s=>s.scrollTop=84)
  document.querySelectorAll('.s27 .canvas .scroll').forEach(s=>s.scrollTop=scrollBoundary(s))
  document.querySelectorAll('.s28 .canvas .scroll').forEach(s=>s.scrollTop=136)
 })
 await page.evaluate(async()=>{await document.fonts.ready;await Promise.all([...document.images].map(i=>i.decode()))})
 const problems=await page.evaluate(()=>[...document.querySelectorAll('.column>p,.route,.specs')].filter(n=>n.getBoundingClientRect().bottom>n.closest('.board').getBoundingClientRect().bottom-55).map(n=>n.innerText.slice(0,30)))
 if(problems.length)throw Error('Layout overflow '+problems)
 await page.locator('.cover').screenshot({path:'Design/Overview.png'})
 await page.pdf({path:out+'/ScrollSee.pdf',printBackground:true,preferCSSPageSize:true,outline:true,tagged:false})
}
;(async()=>{
 const browser=await chromium.launch({channel:'chrome',headless:true})
 try {
  const page=await browser.newPage({viewport:{width:1500,height:1230},reducedMotion:'reduce'})
  page.on('pageerror',e=>{throw e})
  await page.goto(url)
  if(!process.argv.includes('--png'))await board(page)
  if(process.argv.includes('--pdf'))return
  const single=await browser.newPage({viewport:{width:390,height:844},deviceScaleFactor:3,reducedMotion:'reduce'})
  await single.goto(url)
  for(let dark of [false,true]){
   const folder=out+'/Screens/'+(dark?'Dark':'Light')
   ensure(folder)
   for(let i=1;i<=54;i++){
    const name=await single.evaluate(async([i,dark])=>{
     root.innerHTML=screen(i,dark)
     const sc=document.querySelector('.canvas .scroll')
     if(i===22)sc.scrollTop=84
     if(i===27)sc.scrollTop=scrollBoundary(sc)
     if(i===28)sc.scrollTop=136
     await Promise.all([...document.images].map(img=>img.decode()))
     let frame=root.firstChild
     if(frame.scrollWidth>390||frame.scrollHeight>844||frame.innerHTML.includes('undefined'))throw Error('Broken page '+i)
     return num(i)+'-'+flows[i-1].title
    },[i,dark])
    await single.screenshot({path:folder+'/'+name+'.png'})
   }
   console.log('Rendered '+folder)
  }
 }finally{await browser.close()}
})()
