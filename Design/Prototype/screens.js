const num=n=>String(n).padStart(2,'0'), icon=(name,size=22)=>'<svg aria-hidden="true" width="'+size+'" height="'+size+'" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">'+glyphs[name]+'</svg>';
const asset=path=>globalThis.iconFiles?.[path]||path
const logo=(size=36,theme='Standard')=>'<img class="logo" alt="ScrollSee" width="'+size+'" height="'+size+'" src="'+asset('AppIcon/'+theme+'/180.png')+'">';
const b=(n,s,c='')=>'<button class="'+c+'" data-go="'+n+'">'+s+'</button>', round=(n,i)=>b(n,icon(i),'round'),cta=(n,s)=>b(n,s,'cta');
function scene(i=0){
 const sky=['#94d4e5','#ffbd9e','#b0d9cc','#758dc2'][i%4],far=['#579da7','#d7795c','#759876','#5b6aa0'][i%4],near=['#155a63','#783649','#295a46','#192b59'][i%4];
 return `<svg class="scene" viewBox="0 0 360 192" preserveAspectRatio="xMidYMid slice"><path fill="${sky}" d="M0 0H360V192H0Z"/><circle cx="${i%2?88:262}" cy="58" r="30" fill="#fff0b6"/>
 <path d="M10 53h96m-50 8h61m95 13h130" stroke="#fff" opacity=".5" stroke-width="3" stroke-linecap="round"/>
 <path fill="${far}" d="M0 112L39 92L85 110L154 34L175 56L190 52L252 112L312 74L360 101V192H0Z"/>
 <path fill="#fff8de" d="M118 74L154 34L175 56L190 52L219 80L191 65L174 71L153 54Z"/>
 <path fill="${near}" opacity=".67" d="M0 70L77 114L147 86L239 123L360 81V155H0Z"/>
 <path fill="#e4f1cf" d="M0 132H360V192H0Z"/><path fill="${sky}" d="M0 135H360V192H0Z"/>
 <path stroke="#fff8df" stroke-width="2" d="M145 143h96m-185 7h114m24 8h70m-127 9h58"/>
 <path fill="${near}" d="M0 100Q80 130 121 153L0 178ZM360 103Q289 136 223 153L360 169ZM0 156Q90 178 214 185Q298 142 360 144V192H0Z"/>
 ${[0,18,41,60,77,271,291,315,338,356].map((x,k)=>'<path transform="translate('+x+' '+(k>4?167:148)+') scale('+(0.58+((k*7+i*3)%10)/11)+')" fill="'+near+'" d="M-3 0V-14H-16L-7-32H-13L0-62L13-32H7L16-14H3V0Z"/>').join('')}
 <path d="M189 150v-28l-12 24h12m2-19v19h9z" fill="#fffdf1"/><path fill="#e36643" d="M174 148h28l-5 5h-18z"/></svg>`
}
const status=rec=>`<div class="status">${rec?b(12,'9:41','rec'):'9:41'}<em></em><span>${icon('Signal',17)}${icon('Wifi',17)}${icon('BatteryFull',23)}</span></div>`;
const nav=(title,left=round(4,'ChevronLeft'),right='<i></i>')=>`<div class="nav">${left}<b>${title}</b>${right}</div>`;
function article(){
 return `<article><div class="pub">${icon('MountainSnow',19)} 山野来信 <small>VOL. 08</small></div><h1>在山与湖之间<br>慢慢走一天</h1><p class="by">撰文　木南　 ·　 6 分钟阅读</p>${scene()}
 <h3>01　清晨，沿着湖岸走</h3><p>七点半，第一班车还没到。湖面没有风，只有一只白色的小船慢慢划过对岸的松林。</p><blockquote>集合地点　北岸木栈道入口</blockquote>
 <p>沿湖向西走，越过第二座木桥，路边会出现一座小小的观景台。记得带上水和一件薄外套。</p>
 <h3>02　午后，等一阵山风</h3>${scene(2)}<p>山顶有一片缓坡，午后适合把野餐垫铺在树下。阳光从叶片之间落下来，松枝的影子在晃动。</p>
 <h3>03　傍晚，坐船返程</h3>${scene(1)}<p>回程的小船沿湖心画了一道弧。再回头时，山尖已经染成了浅橘色。</p><p class="by">山野来信　 ·　 下次见</p></article>`
}
const mini=i=>`<div class="mini"><b></b><i></i>${scene(i)}<i></i><i></i><i></i><b></b><i></i><i></i></div>`;
const recDot='<span class="target"><i></i></span>';
function cc(){
 return `<div class="ccgrid">${['Plane','Wifi','Bluetooth','Radio','Moon','Sun','Volume2','Flashlight','Camera','CircleDot','Timer','Calculator'].map((name,i)=>i===9?b(8,recDot,'hot'):'<i>'+icon(name,27)+'</i>').join('')}</div>`
}
function service(){
 return `<div class="service">${icon('CircleDot',29)}<h3>屏幕录制</h3><div class="pick">${icon('Flower2',25)} 照片</div><div class="pick">${logo(27)} ScrollSee ${icon('CircleCheck',22)}</div>${b(10,'开始直播')}</div>`
}
function guide(n){
 let k=flows[n-1];return `<header>${logo(34)}<strong>ScrollSee</strong>${b(4,'跳过','muted')}</header>
 <div class="poster p${n}">${n===1?cc()+'<div class="hand">'+icon('Hand',51)+'</div>':n===2?service():'<div class="sheetpic">'+mini(0)+'</div><div class="arrow">'+icon('ArrowUp',48)+icon('Hand',38)+'</div>'}</div>
 <div class="guideText"><div class="kicker">使用教程　0${n} / 03</div><h1>${['','长按屏幕录制','选择 ScrollSee','慢慢向上滑动'][n]}</h1><p>${['','打开要截取的页面，从右上角下拉控制中心。长按屏幕录制按钮。','勾选 ScrollSee，轻点「开始直播」。在倒计时结束前收起控制中心。','滚动后停留 2 秒即完成采集。点红色标记结束系统录屏，再点通知查看长图。'][n]}</p><small>${['','没找到？先在控制中心添加「屏幕录制」。','画面仅在本机处理，不录音。请先隐藏敏感信息。','返回应用或轻点通知，即可查看长截图。'][n]}</small></div>
 <div class="guideFoot"><div class="dots">${[1,2,3].map(x=>b(x,'',n===x?'on':'')).join('')}</div><div class="flex">${n>1?round(n-1,'ArrowLeft'):''}${cta(n+1,n===3?'开始使用':'下一步 '+icon('ArrowRight',18))}</div></div>`
}
function row(n,i,t,d){return b(n,'<i class="badge">'+icon(i,23)+'</i><div><b>'+t+'</b><small>'+d+'</small></div>'+icon('ChevronRight',18),'row')}
function home(pending=false,allowed=false){
 return `<header>${logo(41)}<strong>ScrollSee</strong>${b(1,icon('CircleHelp',20)+'教程','tutorialEntry')}${allowed?'':round(5,'Bell')}</header>
 <div class="body"><div class="hero"><h2>滚动截图</h2><p>点「开始直播」后，切换到要截图的 App，缓慢向上滑动。</p>
 ${b(8,recDot+'开始滚动截图','start')}<div class="sheetpic">${mini(0)}</div><div class="laser"></div></div>
 <h3>从相册导入</h3><div class="card">${row(16,'Images','拼接截图','按顺序选择，最多 12 张')}${row(17,'Film','导入录屏','选择 60 秒内的竖屏视频')}</div>
 ${pending?'<h3>最近截图</h3><div class="card">'+['今天  09:40','昨天  18:26'].map((t,i)=>'<div class="session">'+b(19,mini(i)+'<span><b>'+t+'</b><small>'+(i?'已保存':'已编辑')+'</small></span>'+icon('ChevronRight',18))+b(15,'删除','swipeDelete')+'</div>').join('')+'</div>':
 '<h3>从控制中心开始</h3>'+['长按屏幕录制，选择 ScrollSee。','向上慢滑，停留 2 秒自动完成采集。','点红色标记结束录屏，再点通知看长图。'].map((t,i)=>b([7,8,13][i],'<em>'+(i+1)+'</em>'+t,'step')).join('')}
 <div class="privacy">${icon('ShieldCheck',15)} 仅在本机处理，不录制声音</div></div>`
}
function library(video){
 return `<div class="sheetHead"></div>${nav(video?'视频':'选择截图',b(4,'取消'),video?'<i></i>':b(49,'添加 (3)','add'))}<div class="album">${icon('Clock3',17)} 最近项目 ${icon('ChevronDown',15)}</div>
 <div class="grid">${Array.from({length:15},(_,i)=>b(video?(i%5===1?39:47):0,((i%5===3||i%5===4)?scene(i):mini(i<3?0:i%4))+(video?'<label>'+icon('Video',15)+' '+['0:19','1:13','0:38','0:25','0:41'][i%5]+'</label>':'<em>'+(i<3?i+1:'')+'</em>'),(!video&&i<3?'sel ':'')+'thumb')).join('')}</div>
 <div class="pickerHint">${video?'选择一段竖屏录制':'建议相邻截图至少保留半屏重叠'}</div>`
}
function dialog(title,copy,choices,cls=''){
 return '<div class="shade '+cls+'"><div class="dialog"><h3>'+title+'</h3><div class="copytext">'+copy+'</div><div class="choices">'+choices.map(([n,t,c])=>b(n,t,c||'')).join('')+'</div></div></div>'
}
function progress(n){
 const a=n===18;return '<div class="shade"><button class="progress" data-go="'+(a?19:20)+'"><div class="stack">'+mini(2)+mini(0)+'</div><b>'+(a?'正在导入素材':'正在拼接画面')+'</b><div class="track"><i style="width:'+(a?35:70)+'%"></i></div><small>'+(a?'正在读取所选文件':'正在对齐相邻画面')+'</small></button></div>'
}
function reader(){return '<div class="reader">'+nav('山野来信',round(7,'ChevronLeft'),round(12,'Ellipsis'))+'<div class="scroll">'+article()+'</div></div>'}
function broadcast(n){
 if(n===7||n===8||n===10)return `<div class="system"><div class="systemtop">${icon('Signal',18)} 中国移动 <span>${icon('BatteryFull',23)}</span></div>
 ${n===7?'<div class="groupbox"><div>'+icon('Wifi',40)+'<p>无线局域网</p></div><div>'+icon('Music2',31)+'<p>未在播放</p>'+icon('Play',20)+'</div></div>'+cc()+'<div class="hint">'+icon('Hand',19)+' 长按屏幕录制</div>':
 '<div class="caution">屏幕上显示的所有内容，包括通知，都将被录制。建议开启专注模式。</div>'+service()+'<div class="mic">'+icon('MicOff',24)+'<p>麦克风已关闭</p></div>'+b(4,'取消')}
 ${n===10?'<div class="shade">'+b(11,'<b>3</b><p>收起控制中心，返回目标页面</p>','count')+'</div>':''}</div>`
 if(n===9)return '<div class="body help">'+nav('录制帮助',round(8,'ChevronLeft'))+'<div class="bigSymbol">'+icon('CircleDot',50)+'</div><h2>没找到 ScrollSee？</h2><p>先打开一次完整版本，再回到控制中心长按屏幕录制。</p><p>检查「屏幕使用时间」是否允许录屏。如仍未出现，可先用系统录屏，再从相册导入。</p>'+cta(8,'重新查看列表')+b(17,'导入已有录屏','simple')+'</div>'
 return reader()+(n===12?dialog('屏幕录制','要停止屏幕录制吗？',[[11,'取消'],[13,'停止','danger']]):n===13?b(19,logo(46)+'<div><b>滚动截图已采集</b><small>轻点以拼接和编辑长图</small></div><small>现在</small>','notice'):'')
}
function editor(n=20){
 const modes=[21,23,24,25],active=n===26?24:modes.includes(n)?n:null
 const switches=['底部指示条','滚动条'].map((t,i)=>'<button class="switch" role="switch" aria-checked="'+(i===1)+'" data-clean="'+i+'">'+t+'<i></i></button>').join('')
 const adjust=n===23?'<div class="drawBar"><span>拖动剪刀裁剪上下边缘</span><button class="simple" data-reset>重置裁剪</button></div>':
 !active?'':active===21?'<div class="toggles">'+switches+'</div><small class="tip">用相邻画面补全遮挡，效果取决于重叠范围。</small>':
 '<div class="drawBar"><span>拖动框选'+(active===24?'隐私信息':'重点内容')+'</span>'+b(26,icon('Undo2'),'round')+b(25,icon('Redo2'),'round')+'</div><small class="tip">再点当前工具可滚动长图。</small>'
 return `<div class="editor">${nav('长图预览',b(29,'关闭'),'<div class="exportIcons">'+(n===22?round(20,'MoveHorizontal'):'')+b(32,icon('Copy',20),'round copyImage')+b(33,icon('Share',20),'round shareImage')+'</div>')}
 <div class="canvas ${n===22?'zoom':''} ${[24,25,26].includes(n)?'draw':''} ${n===23?'crop':''}" data-mode="${active||0}">
 <div class="scroll">${n===52?'<div class="panorama">'+scene(0)+scene(1)+'</div>':article()}${n===28?'<button class="reviewPin" data-review aria-label="检查此处内容">!</button>':''}</div>
 ${[0,1].map(i=>'<div class="artifact a'+i+'" '+(n===21&&i===0?'':'hidden')+'></div>').join('')}
 ${[24,25,26].includes(n)?'<div class="coverMark"></div>':''}
 ${n===25?'<div class="redMark"></div>':''}
 ${n===23?'<div class="cropTop"><button class="snip" aria-label="顶部剪刀">'+icon('Scissors')+'</button></div><div class="cropBottom"><button class="snip" aria-label="底部剪刀">'+icon('Scissors')+'</button></div>':''}
 </div>
 ${n===27||n===28?'<div class="flag">'+icon('Info',16)+(n===27?'已移除 1 张重复截图。':'<button data-review>部分内容可能缺失，请检查长图　<b>定位</b></button>')+'</div>':''}
 <div class="panel">${adjust}<div class="tools">${[50,52].includes(n)?b(n+1,icon('Columns2')+'接缝'):''}${modes.map((m,i)=>b(active===m?20:m,icon(['WandSparkles','Scissors','RectangleHorizontal','PencilLine'][i],22)+['消除','裁剪','遮挡','标注'][i],active===m?'active':'')).join('')}${b(30,'保存','cta')}</div></div></div>`
}
function external(n){
 const users=['文件传输助手','山野同好会','陈晨','小林','周末徒步小组','一帆'];
 return '<div class="wechat">'+nav('选择一个聊天',b(33,'取消'))+'<section>搜索</section><h5>最近聊天</h5>'+users.map((name,i)=>b(35,'<i style="background:'+['#29ac78','#318a96','#bd775a','#6377a6','#779267','#b16e83'][i]+'">'+(i?name[0]:icon('Monitor',24))+'</i>'+name,'contact')).join('')+
 (n===35?dialog('发送给文件传输助手','<span class="sendPic">'+mini(0)+'<span>图片<br>ScrollSee 长截图</span></span>',[[34,'取消'],[20,'发送']]):'')+'</div>'
}
function share(){
 return '<div class="shade bottom"><div class="shareSheet"><div class="sheetHead"></div><div class="sendPic">'+mini(0)+'<div><b>长截图</b><small>1 张图片</small></div>'+round(20,'X')+'</div><div class="shareApps">'+
 ['隔空投送','微信','信息','邮件'].map((t,i)=>b(i===1?34:20,'<i style="background:'+['#1376ee','#10b759','#59bd65','#429af6'][i]+'">'+icon(['Radio','MessagesSquare','MessageCircle','Mail'][i],29)+'</i>'+t)).join('')+
 '</div><div class="card">'+row(32,'Copy','复制','')+row(30,'Download','存储图像','')+'</div>'+b(20,'取消','simple')+'</div></div>'
}
function failure(n){
 const data={37:['ImageOff','无法导入素材','文件可能已损坏或尚未下载。请确认相册中能打开原图，再重新选择。',16,'重新选择截图'],
 38:['Smartphone','请检查素材尺寸','图片过小，或录屏过程中改变了屏幕方向。请使用清晰的原图，录屏时保持竖屏。',16,'重新选择'],
 39:['Timer','请缩短录制时间','选择 60 秒以内的竖屏视频。控制中心采集达到上限时，请分段录制。',17,'选择其他录屏'],
 40:['ScanLine','没有找到重叠画面','录制时请缓慢向上滑动，尽量让相邻画面保留一半相同内容。',19,'重试'],
 41:['StretchVertical','长图超过处理上限','请分段处理。单张长图最高 16,000 像素，总量最多 1,400 万像素。',16,'减少图片数量']}[n]
 return '<div class="help body">'+nav('长图预览',round(4,'X'))+'<div class="bigSymbol">'+icon(data[0],50)+'</div><h2>'+data[1]+'</h2><p>'+data[2]+'</p>'+cta(data[3],data[4])+b(4,'返回首页','simple')+'</div>'
}
function joinPanel(horizontal){
 const back=horizontal?52:50
 const side=i=>'<div class="piece"><div class="stripArt">'+(horizontal?scene(i):article())+'</div><i>'+icon(horizontal?'MoveHorizontal':'MoveVertical')+'</i></div>'
 return nav('调整拼接',b(back,'取消'),b(back,'完成'))+'<div class="joinCount">接缝 1 / 1</div><div class="joinArea '+(horizontal?'across':'')+'">'+side(0)+side(1)+'</div><p class="tip">分别'+(horizontal?'左右':'上下')+'拖动两张图，让内容在绿线处衔接</p><button class="simple resetJoin">重置全部接缝</button>'
}
function render(n){
 if(n===49){
   const choice=(id,title,detail)=>b(id,'<div class="pair">'+scene(0)+scene(1)+'</div><div><strong>'+title+'</strong><small>'+detail+'</small></div>'+icon('ChevronRight',20),'joinChoice')
   return home()+'<div class="shade joinDialog"><div class="joinSheet"><div class="joinHeading"><div><h2>选择拼接方式</h2><small>已选 3 张 · 按选择顺序排列</small></div>'+round(4,'X')+'</div><div class="joinOptions">'+choice(50,'上下拼接','自动去除重叠')+choice(52,'左右拼接','等高并排保留')+'</div><small>拼接后可拖动微调接缝</small></div></div>'
 }
 if(n===50||n===52)return editor(n)
 if(n===51||n===53)return joinPanel(n===53)
 if(n===54)return joinPanel(false)+dialog('调整接缝？','图片位置会改变，并清除现有裁剪和标记。',[[50,'清除编辑并应用','danger'],[51,'取消']])

 if(n===43)return b(1,logo(124)+'<strong>ScrollSee</strong>','splash')
 if(n===44)return home(false,true)
 if(n===45)return nav('ScrollSee',round(44,'ChevronLeft'))+'<div class="body prefs">'+logo(78)+'<h3>允许 ScrollSee 访问</h3><div class="card">'+row(20,'Images','照片','仅添加照片')+row(44,'Bell','通知','允许通知 · 横幅')+'</div><p>返回应用后，再次尝试刚才的操作。</p>'+cta(44,'返回 ScrollSee')+'</div>'
 if(n===46)return nav('最近项目',b(4,'取消'))+'<div class="help body"><div class="bigSymbol">'+icon('Images',46)+'</div><h2>暂无可选素材</h2><p>先拍摄几张有重叠的截图，或录制一段屏幕视频，再回来选择。</p>'+b(4,'返回首页','simple')+'</div>'
 if(n===47)return nav('视频',b(17,'取消'),b(18,'选取'))+'<div class="videoCard">'+mini(0)+b(18,icon('Play',26),'videoPlay')+'</div><div class="time">00:00 <i></i> 00:19</div>'
 if(n===48)return editor(21).replace('<div class="scroll">',b(20,'<i></i>正在更新预览…','previewProgress')+'<div class="scroll">')
 if(n<=3)return guide(n)
 if(n===4||n===14||n===29)return home(n!==4)
 if(n===5)return home()+dialog('“ScrollSee”想给你发送通知','采集完成后，轻点通知即可查看长图。',[[6,'不允许'],[44,'允许']])
 if(n===6)return home()+dialog('通知未开启','你仍可直接返回应用查看长图。需要提醒时，请到系统设置中允许通知。',[[4,'好'],[45,'查看设置']])
 if(n<=13)return broadcast(n)
 if(n===15)return home(true)+dialog('删除这张截图？','本机素材和编辑记录将永久删除。相册里的原图、视频和已保存图片不受影响。',[[14,'取消'],[4,'删除','danger']])
 if(n<18)return library(n===17)
 if(n===18)return library(false)+progress(n)
 if(n===19)return home()+progress(n)
 if(n<29)return editor(n)
 if(n===33)return editor()+share()
 if(n===34||n===35)return external(n)
 if(n>=37&&n<=41)return failure(n)
 let msg={
 30:['允许“ScrollSee”添加照片？','仅将编辑好的长截图保存到你的相册。',[[36,'不允许'],[31,'允许']]],
 31:['已保存到相册','长截图已保存为 PNG 图片。',[[20,'好']]],
 32:['已复制图片','可在聊天或备忘录中粘贴。',[[20,'好']]],
 36:['未获得添加照片权限','请在系统设置中允许添加照片，或直接分享当前长图。',[[20,'好'],[33,'分享']]],
 42:['保存失败','请检查设备剩余空间。当前编辑仍保留在预览中。',[[20,'返回预览'],[30,'重试']]]}[n]
 return editor()+dialog(...msg)
}
function screen(n,night=false){
 return '<div class="phone '+(night?'night ':'')+'s'+n+'">'+status(n===11||n===12)+render(n)+'<div class="homebar"></div></div>'
}
