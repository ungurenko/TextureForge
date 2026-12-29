// Build a portable file:// catalog from Blood exports. No external resources.
import { readFileSync, writeFileSync, mkdirSync, readdirSync, existsSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { join,resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
process.chdir(fileURLToPath(new URL('.',import.meta.url)));
const dest=resolve(process.argv[2]||'Library');
mkdirSync(dest,{recursive:true});
const read=p=>JSON.parse(readFileSync(p,'utf8'));
const language=process.argv[3] || process.env.TEXTUREFORGE_LANGUAGE || 'en';
if(!['en','ru'].includes(language)) throw Error('Use en or ru');
const english=language==='en';
const labels=english ? read('locales/en.json').presets : {};
const items=[];
const sections=english
 ? {metal:'Metals',leather:'Leather',fabric:'Fabric',stone:'Stone',wood:'Wood',nature:'Terrain',fantasy:'Fantasy',skin:'Skin',eye:'Eyes',hair:'Hair',noise:'Noise',pattern:'Patterns'}
 : {metal:'Металлы',leather:'Кожа',fabric:'Ткань',stone:'Камень',wood:'Дерево',nature:'Природа',fantasy:'Фэнтези',skin:'Лицо',eye:'Глаза',hair:'Волосы',noise:'Шумы',pattern:'Узоры'};
const esc=s=>s.replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('"','&quot;');
function build(id,r,custom){
 const dir=join(dest,id);
 const recipe=join(dest,id+'.json');
 if(custom)writeFileSync(recipe,JSON.stringify(r,null,2));
 if(!existsSync(join(dir,'quality.json')))execFileSync('bin/textureforge',['generate','--language',language,...(custom?['--recipe',recipe]:['--material',id]),'--size','256','--out',dir]);
 const actual=read(join(dir,'recipe.json'));
 const q=read(join(dir,'quality.json'));
 if(q.nonfinite||actual.name!==(labels[id]?.name ?? r.name)||!existsSync(join(dir,'metallic_smoothness.png')))throw Error(id);
 items.push({id,...actual});
}
for(const cat of Object.keys(sections)){
 for(const file of readdirSync('presets').filter(f=>f.endsWith('.json')).sort()){
  const r=read(join('presets',file));
  if(r.category===cat)build(file.slice(0,-5),r,false);
 }
}
const registry=JSON.parse(execFileSync('bin/textureforge',['patterns']));
for(const cat of ['noise','pattern']){
 for(const pattern of registry[cat])build(cat+'-'+pattern,{version:1,name:pattern,category:cat,generator:cat,pattern,seed:42,color:'#111520',accent:'#eadfc5',scale:pattern==='brick'?8:6,depth:.18,micro:0},true);
}
const maps=english
 ? {preview:'Lit plane',basecolor:'Base color',normal:'Normal',roughness:'Roughness',height:'Height',metallic:'Metallic',emission:'Emission',mask:'Mask',opacity:'Opacity'}
 : {preview:'Освещённая плоскость',basecolor:'Цвет',normal:'Нормали',roughness:'Шероховатость',height:'Рельеф',metallic:'Металл',emission:'Свечение',mask:'Маска',opacity:'Прозрачность'};
const count=items.filter(item=>!['pattern','noise'].includes(item.category)).length;
const rows=items.map(r=>'<article data-c="'+r.category+'"><a href="'+r.id+'/preview.png"><img alt="'+esc(r.name)+'" width="256" height="256" loading="lazy" src="'+r.id+'/preview.png"></a><div><small>'+sections[r.category]+' · '+r.seed+'</small><h2>'+esc(r.name)+'</h2><p>'+esc(r.description||r.pattern)+'</p><footer><a href="'+r.id+'/recipe.json">'+(english?'Recipe':'Рецепт')+'</a><a href="'+r.id+'/quality.json">'+(english?'Quality':'Проверка')+'</a><a href="'+r.id+'/">'+(english?'Maps':'Карты')+' ↗</a></footer></div></article>').join('');
writeFileSync(join(dest,'index.html'),`<!doctype html><html lang="${language}"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>TextureForge · ${english?"Library":"Библиотека"}</title><style>
*{box-sizing:border-box}body{max-width:1700px;margin:auto;padding:3vw;background:#10171d;color:#eef6fa;font:16px -apple-system,system-ui}h1{font-size:clamp(28px,4vw,48px);letter-spacing:-.04em;margin:8px 0}main{display:grid;grid-template-columns:repeat(auto-fill,minmax(225px,1fr));gap:20px}article{display:flex;flex-direction:column;background:#19242c;border-radius:14px;overflow:hidden}article div{display:flex;flex:1;flex-direction:column;padding:17px}img{width:100%;height:auto;display:block}h2{font-size:19px;margin:6px 0}p,small{color:#b4c6cf;line-height:1.45}p{margin:0 0 16px}footer{margin-top:auto;display:flex;justify-content:space-between;font-size:14px}a{color:#62dfd0;text-decoration:none}a:hover{text-decoration:underline}nav{display:flex;flex-wrap:wrap;gap:8px;padding:12px 0 24px}button,select{font:inherit;border:0;border-radius:8px;color:inherit;background:#253843;padding:9px 14px;cursor:pointer}button.active{background:#65dbce;color:#0b2426}article[hidden]{display:none}header{display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap}</style><header><h1>TextureForge</h1><select aria-label="${english?'Show map':'Показать карту'}">${Object.entries(maps).map(([v,n])=>'<option value="'+v+'">'+n+'</option>').join('')}</select></header><p>${count} ${english?'materials':'материала'} · 256 × 256 · ${english?'Open a recipe to edit it or choose a map to compare materials.':'Откройте рецепт для редактирования или выберите карту для сравнения.'}</p><nav>${Object.entries({all:english?'Materials':'Материалы',...sections}).map(([v,n])=>'<button data-c="'+v+'">'+n+'</button>').join('')}</nav><main>${rows}</main><script>
const all=s=>document.querySelectorAll(s);for(const b of all('button'))b.onclick=()=>{for(const t of all('button'))t.classList.toggle('active',t===b);for(const a of all('article'))a.hidden=b.dataset.c==='all'?['pattern','noise'].includes(a.dataset.c):a.dataset.c!==b.dataset.c};document.querySelector('button').click();document.querySelector('select').onchange=e=>{for(const i of all('img')){i.src=i.parentElement.href=i.src.replace(/[^/]+.png$/,e.target.value+'.png')}};</script></html>`);
writeFileSync(join(dest,'index.json'),JSON.stringify(items,null,2));
console.log(items.length+' exports');
