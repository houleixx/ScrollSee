const fs=require('fs'),lucide=require('lucide')
const files=['screens.js','viewer.js'].map(f=>'Design/Prototype/'+f).filter(f=>fs.existsSync(f))
const src=files.map(f=>fs.readFileSync(f,'utf8')).join('')
let glyphs={}
for(const name of new Set(src.match(/\b[A-Z][A-Za-z0-9]*\b/g))) {
  const parts=lucide[name]?.[2]
  if (Array.isArray(parts)) glyphs[name]=parts.map(([tag,attrs])=>'<'+tag+' '+Object.entries(attrs).map(([k,v])=>k+'="'+v+'"').join(' ')+'/>').join('')
}
fs.writeFileSync('Design/Prototype/glyphs.js','// Lucide, ISC license in Lucide-LICENSE.txt\nconst glyphs='+JSON.stringify(glyphs,null,2)+';\n')
