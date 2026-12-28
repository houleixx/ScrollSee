// Run after render-design.cjs from the repository root.
const fs=require('node:fs')
const {execFileSync}=require('node:child_process')
const read=name=>fs.readFileSync('Design/'+name,'utf8')
const icons={}
function add(name,format){
  icons[name]='data:image/'+format+';base64,'+fs.readFileSync('Design/'+name).toString('base64')
}
add('AppIcon/ScrollSee.svg','svg+xml')
for(const theme of ['Standard','Dark','Tinted']){
  const folder='AppIcon/'+theme+'/'
  for(const name of fs.readdirSync('Design/'+folder))if(/^\d+\.png$/.test(name))add(folder+name,'png')
}
if(Object.keys(icons).length!==55) throw Error('Expected 54 PNGs and one SVG')
const html=read('index.html')
  .replace(/<link rel="stylesheet" href="([^"]+)">/g,(_,file)=>'<style>'+read(file)+'</style>')
  .replace(/<script src="([^"]+)"><\/script>/g,(_,file)=>'<script>'+read(file)+'</script>')
  .replace('<body>',()=>'<body><!--\n'+read('Prototype/Lucide-LICENSE.txt')+'\n--><script>globalThis.iconFiles='+JSON.stringify(icons)+'</script>')
fs.mkdirSync('Deliverables',{recursive:true})
fs.writeFileSync('Deliverables/ScrollSee.html',html)
function archive(name,files){
  const path='Deliverables/ScrollSee-'+name+'.zip'
  fs.rmSync(path,{force:true})
  execFileSync('zip',['-qrX',path,...files,'-x','*/.*'])
}
const files=['Design/AppIcon','Scripts/export-icons.cjs','Sources/ScrollSee/Assets.xcassets/AppIcon.appiconset']
archive('Icons',files)
archive('Design',[...files,'Design/index.html','Design/Prototype','Design/README.md','Design/Overview.png','Design/Screenshots',
 'Scripts/design-symbols.cjs','Scripts/render-design.cjs','Scripts/package-design.cjs',
 'Deliverables/ScrollSee.html','Deliverables/ScrollSee.pdf','Deliverables/Screens'])
