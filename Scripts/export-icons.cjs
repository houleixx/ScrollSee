// Run from the repository root with Node 22+ and @resvg/resvg-js (see Design/AppIcon).
const fs = require('node:fs');
const zlib = require('node:zlib');
const {Resvg} = require('@resvg/resvg-js');
const assets = 'Sources/ScrollSee/Assets.xcassets';
const catalog = assets + '/AppIcon.appiconset';
const master = fs.readFileSync('Design/AppIcon/ScrollSee.svg', 'utf8');
const sizes = [20,29,40,57,58,60,72,76,80,87,100,114,120,144,152,167,180,1024];
const themes = {
    Standard: {},
    Dark: { '16D9B0':'174145', '009D91':'102B33', '006074':'07141E', 'CEFFF1':'4DDAC2',
        'FFFFFF':'B0FFEB', 'DAFFF3':'58E7C6', 'D7FFF3':'4CE4C1', '17767A':'0D554F',
        '47E2CC':'189E92', '93FFDC':'45DFBC', '2EAF9A':'137B73' },
    Tinted: { '16D9B0':'414141', '009D91':'222222', '006074':'090909', 'CEFFF1':'CCCCCC',
        'DAFFF3':'EFEFEF', 'D7FFF3':'EEEEEE', '17767A':'555555', '47E2CC':'999999',
        '93FFDC':'DADADA', '2EAF9A':'777777', '004653':'000000' }
};
function int(n) {
    const b = Buffer.alloc(4);
    b.writeUInt32BE(n);
    return b;
}
function chunk(name, bytes) {
    const payload = Buffer.concat([Buffer.from(name),bytes]);
    return Buffer.concat([int(bytes.length),payload,int(zlib.crc32(payload))]);
}
// The store icon must have no alpha channel. Preserve full bleed and let iOS mask it.
function rgbPNG(svg, size) {
    const image = new Resvg(svg, {fitTo:{mode:'width',value:size}}).render();
    const rgba = image.pixels;
    const rgb = Buffer.alloc(size * (3*size+1));
    let offset = 0;
    for(let i=0;i<rgba.length;i+=4) {
        if(rgba[i+3] !== 255) throw Error('Non-opaque icon');
        if(i % (4*size) === 0) offset++;
        rgb[offset++] = rgba[i];
        rgb[offset++] = rgba[i+1];
        rgb[offset++] = rgba[i+2];
    }
    return Buffer.concat([Buffer.from('89504e470d0a1a0a','hex'),
        chunk('IHDR',Buffer.concat([int(size),int(size),Buffer.from([8,2,0,0,0])])),
        chunk('sRGB',Buffer.from([0])),chunk('IDAT',zlib.deflateSync(rgb,{level:9})),chunk('IEND',Buffer.alloc(0))]);
}
const info = {author:'xcode',version:1};
const images = [];
fs.mkdirSync(catalog,{recursive:true});
for(const [theme,palette] of Object.entries(themes)) {
    const svg = master.replace(/#([A-F0-9]{6})/g,(match,key)=>palette[key]?'#'+palette[key]:match);
    const dir = 'Design/AppIcon/'+theme;
    fs.mkdirSync(dir,{recursive:true});
    const filename = theme+'.png';
    for(const size of sizes) {
        const bytes = rgbPNG(svg,size);
        fs.writeFileSync(dir+'/'+size+'.png',bytes);
        if(size===1024) fs.writeFileSync(catalog+'/'+filename,bytes);
    }
    const item = {filename,idiom:'universal',platform:'ios',size:'1024x1024'};
    if(theme!=='Standard') item.appearances = [{appearance:'luminosity',value:theme.toLowerCase()}];
    images.push(item);
}
fs.writeFileSync(assets+'/Contents.json', JSON.stringify({info},null,2)+'\n');
fs.writeFileSync(catalog+'/Contents.json',JSON.stringify({images,info},null,2)+'\n');
