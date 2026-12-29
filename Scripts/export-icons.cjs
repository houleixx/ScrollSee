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
    Dark: { '203F53':'0B1724', '081D31':'030910', 'A3FFDA':'79EFC5', '42E9BC':'22C8AB', '0BB59C':'00887D',
        'A0D9B5':'76BFA8', 'FFF9DE':'E0F7DB','FFF5D6':'D3F1DB','FFE18A':'FFD168','FF9749':'FA7A38','FFFDF6':'FFF9EA','0BA99A':'09998B','193F50':'102D3B','FFD27C':'FFC567' },
    Tinted: { '203F53':'242424','081D31':'070707','A3FFDA':'EAEAEA','42E9BC':'BDBDBD','0BB59C':'909090',
        'A0D9B5':'BEBEBE','FFF9DE':'FFFFFF','FFF5D6':'FFFFFF','FFE18A':'FEFEFE','FF9749':'969696',
        'FFFDF6':'FFFFFF','0BA99A':'636363','193F50':'242424','FFD27C':'CACACA','0A2639':'151515','146060':'343434' }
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
