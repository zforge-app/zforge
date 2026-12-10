/* Shared building blocks of the Zforge iPad mock pages.
   Conventions (approved in ipad-mocks.html and checked against the HIG):
   - Regular width: sidebar, toolbar (leading navigation + title, centre view modes and common actions,
     trailing inspector + More, then search), content, path bar. Touch targets are 44 pt.
   - Compact width: the same interface as the iPhone mocks (../iPhoneMocks): navigation stack with a large
     title, a tab bar (Recents, Browse) with Search beside it, an item toolbar with one prominent action.
   - Menus: at most three groups, icons on every row, destructive action last. */

const SPRITE = `<svg width="0" height="0" style="position:absolute" aria-hidden="true">
<symbol id="i-sidebar" viewBox="0 0 24 24"><rect x="3" y="5" width="18" height="14" rx="3.5"/><path d="M9.5 5v14"/></symbol>
<symbol id="i-insp" viewBox="0 0 24 24"><rect x="3" y="5" width="18" height="14" rx="3.5"/><path d="M14.5 5v14"/></symbol>
<symbol id="i-chl" viewBox="0 0 24 24"><path d="M14.5 6l-6 6 6 6"/></symbol>
<symbol id="i-chr" viewBox="0 0 24 24"><path d="M9.5 6l6 6-6 6"/></symbol>
<symbol id="i-chd" viewBox="0 0 24 24"><path d="M6 9.5l6 6 6-6"/></symbol>
<symbol id="i-updown" viewBox="0 0 24 24"><path d="M8 9.5l4-4 4 4M8 14.5l4 4 4-4"/></symbol>
<symbol id="i-grid" viewBox="0 0 24 24"><rect x="4" y="4" width="6.5" height="6.5" rx="1.6"/><rect x="13.5" y="4" width="6.5" height="6.5" rx="1.6"/><rect x="4" y="13.5" width="6.5" height="6.5" rx="1.6"/><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="1.6"/></symbol>
<symbol id="i-list" viewBox="0 0 24 24"><path d="M9 7h11M9 12h11M9 17h11M4.5 7h.5M4.5 12h.5M4.5 17h.5"/></symbol>
<symbol id="i-cols" viewBox="0 0 24 24"><rect x="3" y="5" width="18" height="14" rx="3.5"/><path d="M9 5v14M15 5v14"/></symbol>
<symbol id="i-gal" viewBox="0 0 24 24"><rect x="3" y="5" width="18" height="14" rx="3.5"/><rect x="6" y="13.5" width="12" height="2.6" rx="1" fill="currentColor" stroke="none"/></symbol>
<symbol id="i-zip" viewBox="0 0 24 24"><path d="M4.5 8.5h15V18a2 2 0 0 1-2 2h-11a2 2 0 0 1-2-2z"/><rect x="3" y="4.5" width="18" height="4" rx="1.2"/><path d="M10 12.5h4"/></symbol>
<symbol id="i-ext" viewBox="0 0 24 24"><path d="M4.5 8.5h15V11M4.5 8.5V18a2 2 0 0 0 2 2H11"/><rect x="3" y="4.5" width="18" height="4" rx="1.2"/><circle cx="17" cy="17" r="5" fill="currentColor" stroke="none"/><path d="M17 19.5v-5M14.9 16.4l2.1-2.1 2.1 2.1" stroke="#fff" stroke-width="1.5"/></symbol>
<symbol id="i-cmp" viewBox="0 0 24 24"><path d="M4.5 8.5h15V11M4.5 8.5V18a2 2 0 0 0 2 2H11"/><rect x="3" y="4.5" width="18" height="4" rx="1.2"/><circle cx="17" cy="17" r="5" fill="currentColor" stroke="none"/><path d="M17 14.5v5M14.9 17.6l2.1 2.1 2.1-2.1" stroke="#fff" stroke-width="1.5"/></symbol>
<symbol id="i-add" viewBox="0 0 24 24"><path d="M4.5 8.5h15V18a2 2 0 0 1-2 2h-11a2 2 0 0 1-2-2z"/><rect x="3" y="4.5" width="18" height="4" rx="1.2"/><path d="M12 11.5v5M9.5 14h5"/></symbol>
<symbol id="i-share" viewBox="0 0 24 24"><path d="M12 15V3.5M8.5 7L12 3.5 15.5 7M8 10.5H6.5a2 2 0 0 0-2 2v6a2 2 0 0 0 2 2h11a2 2 0 0 0 2-2v-6a2 2 0 0 0-2-2H16"/></symbol>
<symbol id="i-tag" viewBox="0 0 24 24"><path d="M3.5 11.8V5.5a2 2 0 0 1 2-2h6.3a2 2 0 0 1 1.4.6l6.7 6.7a2 2 0 0 1 0 2.8l-6.3 6.3a2 2 0 0 1-2.8 0l-6.7-6.7a2 2 0 0 1-.6-1.4z"/><circle cx="8" cy="8" r="1.1"/></symbol>
<symbol id="i-more" viewBox="0 0 24 24"><g fill="currentColor" stroke="none"><circle cx="6" cy="12" r="1.6"/><circle cx="12" cy="12" r="1.6"/><circle cx="18" cy="12" r="1.6"/></g></symbol>
<symbol id="i-search" viewBox="0 0 24 24"><circle cx="10.5" cy="10.5" r="6"/><path d="M15 15l5 5"/></symbol>
<symbol id="i-clock" viewBox="0 0 24 24"><circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/></symbol>
<symbol id="i-cloud" viewBox="0 0 24 24"><path d="M7 18.5a4 4 0 0 1-.6-8 5.6 5.6 0 0 1 10.8 1.3A3.4 3.4 0 0 1 17 18.5z"/></symbol>
<symbol id="i-drive" viewBox="0 0 24 24"><rect x="3" y="13" width="18" height="6" rx="2"/><path d="M5 13l2.5-7h9L19 13M16.5 16h.2"/></symbol>
<symbol id="i-server" viewBox="0 0 24 24"><rect x="4" y="4" width="16" height="6" rx="2"/><rect x="4" y="14" width="16" height="6" rx="2"/><path d="M7.5 7h.2M7.5 17h.2M12 10v4"/></symbol>
<symbol id="i-ipad" viewBox="0 0 24 24"><rect x="5" y="3" width="14" height="18" rx="2.6"/><path d="M10.5 18.3h3"/></symbol>
<symbol id="i-plus" viewBox="0 0 24 24"><path d="M12 5v14M5 12h14"/></symbol>
<symbol id="i-minus" viewBox="0 0 24 24"><path d="M6 12h12" stroke-width="2.4"/></symbol>
<symbol id="i-down" viewBox="0 0 24 24"><circle cx="12" cy="12" r="8.5"/><path d="M12 8v8M8.8 12.8L12 16l3.2-3.2"/></symbol>
<symbol id="i-doc" viewBox="0 0 24 24"><path d="M7 3h7l4.5 4.5V19a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2z"/><path d="M14 3v4.5h4.5"/></symbol>
<symbol id="i-img" viewBox="0 0 24 24"><rect x="3.5" y="5" width="17" height="14" rx="2.6"/><circle cx="8.5" cy="10" r="1.5"/><path d="M4 17l5-4 3.5 2.5L16 12l4 4"/></symbol>
<symbol id="i-folder" viewBox="0 0 24 24"><path d="M2.5 7.5A2.5 2.5 0 0 1 5 5h3.9a2 2 0 0 1 1.5.7L11.6 7H19a2.5 2.5 0 0 1 2.5 2.5v7A2.5 2.5 0 0 1 19 19H5a2.5 2.5 0 0 1-2.5-2.5z" fill="#4aa9f2" stroke="none"/><path d="M2.5 10h19" stroke="#8dcbfa" stroke-width="1"/></symbol>
<symbol id="i-fold" viewBox="0 0 24 24"><path d="M3 7.5A2.5 2.5 0 0 1 5.5 5h3.4a2 2 0 0 1 1.5.7L11.6 7h6.9A2.5 2.5 0 0 1 21 9.5v7a2.5 2.5 0 0 1-2.5 2.5h-13A2.5 2.5 0 0 1 3 16.5z"/></symbol>
<symbol id="i-foldplus" viewBox="0 0 24 24"><path d="M21 12V9.5A2.5 2.5 0 0 0 18.5 7h-6.9l-1.2-1.3A2 2 0 0 0 8.9 5H5.5A2.5 2.5 0 0 0 3 7.5v9A2.5 2.5 0 0 0 5.5 19H13M18.5 15v6M15.5 18h6"/></symbol>
<symbol id="i-foldq" viewBox="0 0 24 24"><path d="M3 7.5A2.5 2.5 0 0 1 5.5 5h3.4a2 2 0 0 1 1.5.7L11.6 7h6.9A2.5 2.5 0 0 1 21 9.5v7a2.5 2.5 0 0 1-2.5 2.5h-13A2.5 2.5 0 0 1 3 16.5z"/><path d="M10.3 11.4a1.8 1.8 0 1 1 2.6 1.6c-.6.3-.9.7-.9 1.3M12 16.4v.1"/></symbol>
<symbol id="i-open" viewBox="0 0 24 24"><rect x="4" y="4" width="16" height="16" rx="3.5"/><path d="M9.5 14.5l5-5M10.5 9.5h4v4"/></symbol>
<symbol id="i-newwin" viewBox="0 0 24 24"><rect x="3" y="5" width="18" height="14" rx="3.5"/><path d="M12 9v6M9 12h6"/></symbol>
<symbol id="i-dup" viewBox="0 0 24 24"><rect x="8" y="8" width="12" height="12" rx="2.5"/><path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2M14 11.5v5M11.5 14h5"/></symbol>
<symbol id="i-check" viewBox="0 0 24 24"><path d="M5 12.5l4.5 4.5L19 7.5" stroke-width="2.6"/></symbol>
<symbol id="i-okc" viewBox="0 0 24 24"><circle cx="12" cy="12" r="8.5"/><path d="M8.3 12.3l2.5 2.5 4.8-5.2"/></symbol>
<symbol id="i-x" viewBox="0 0 24 24"><path d="M7 7l10 10M17 7L7 17"/></symbol>
<symbol id="i-xoct" viewBox="0 0 24 24"><path d="M8.3 3h7.4L21 8.3v7.4L15.7 21H8.3L3 15.7V8.3z" fill="currentColor" stroke="none"/><path d="M9 9l6 6M15 9l-6 6" stroke="#fff" stroke-width="2"/></symbol>
<symbol id="i-warn" viewBox="0 0 24 24"><path d="M12 3.5l9.5 16.5h-19z" fill="currentColor" stroke="none"/><path d="M12 10v4.5M12 17.2v.2" stroke="#fff" stroke-width="2"/></symbol>
<symbol id="i-eye" viewBox="0 0 24 24"><path d="M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z"/><circle cx="12" cy="12" r="3"/></symbol>
<symbol id="i-info" viewBox="0 0 24 24"><circle cx="12" cy="12" r="8.5"/><path d="M12 11v5.5M12 7.8v.2"/></symbol>
<symbol id="i-pencil" viewBox="0 0 24 24"><path d="M4 20l1-4L16.5 4.5a2 2 0 0 1 3 3L8 19z"/></symbol>
<symbol id="i-trash" viewBox="0 0 24 24"><path d="M5 7h14M9.5 7V4.5h5V7M7 7l1 13h8l1-13"/></symbol>
<symbol id="i-copy" viewBox="0 0 24 24"><rect x="8" y="8" width="12" height="12" rx="2.5"/><path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2"/></symbol>
<symbol id="i-shield" viewBox="0 0 24 24"><path d="M12 3l7.5 3v6c0 4.5-3.2 7.8-7.5 9-4.3-1.2-7.5-4.5-7.5-9V6z"/><path d="M8.8 12.2l2.3 2.3 4.2-4.6"/></symbol>
<symbol id="i-lock" viewBox="0 0 24 24"><rect x="5" y="10.5" width="14" height="10" rx="2.5"/><path d="M8 10.5V8a4 4 0 0 1 8 0v2.5"/></symbol>
<symbol id="i-gear" viewBox="0 0 24 24"><circle cx="12" cy="12" r="3"/><path d="M12 3v3M12 18v3M3 12h3M18 12h3M5.6 5.6l2.1 2.1M16.3 16.3l2.1 2.1M18.4 5.6l-2.1 2.1M7.7 16.3l-2.1 2.1"/></symbol>
<symbol id="i-link" viewBox="0 0 24 24"><path d="M9 7h8v8M17 7L7 17"/></symbol>
<symbol id="i-globe" viewBox="0 0 24 24"><circle cx="12" cy="12" r="8.5"/><path d="M3.5 12h17M12 3.5c-3 3-3 14 0 17M12 3.5c3 3 3 14 0 17"/></symbol>
<symbol id="i-bell" viewBox="0 0 24 24"><path d="M6 16.5V11a6 6 0 0 1 12 0v5.5l1.5 2h-15zM10 20.5h4"/></symbol>
<symbol id="i-grip" viewBox="0 0 24 24"><path d="M5 9h14M5 12h14M5 15h14"/></symbol>
<symbol id="i-layers" viewBox="0 0 24 24"><rect x="4" y="4" width="11" height="11" rx="3"/><rect x="9" y="9" width="11" height="11" rx="3"/></symbol>
<symbol id="i-sel" viewBox="0 0 24 24"><circle cx="12" cy="12" r="8.5"/><path d="M8.3 12.3l2.5 2.5 4.8-5.2"/></symbol>
<symbol id="i-sort" viewBox="0 0 24 24"><path d="M7 5v14m0 0l-3-3m3 3l3-3M17 19V5m0 0l-3 3m3-3l3 3"/></symbol>
<symbol id="i-star" viewBox="0 0 24 24"><path d="M12 4l2.5 5 5.5.8-4 3.9.9 5.5-4.9-2.6-4.9 2.6.9-5.5-4-3.9 5.5-.8z"/></symbol>
<symbol id="i-play" viewBox="0 0 24 24"><circle cx="12" cy="12" r="8.5"/><path d="M10 8.5l5 3.5-5 3.5z" fill="currentColor"/></symbol>
<symbol id="i-book" viewBox="0 0 24 24"><path d="M5 4.5h10a3 3 0 0 1 3 3V20H8a3 3 0 0 1-3-3zM5 17a3 3 0 0 1 3-3h10"/></symbol>
</svg>`;
document.body.insertAdjacentHTML('afterbegin', SPRITE);

const I=(n,s=22,c)=>`<svg class="i" width="${s}" height="${s}" viewBox="0 0 24 24"${c?` style="color:${c}"`:''}><use href="#i-${n}"/></svg>`;
const GR='var(--l2)', AC='var(--ac)', RED='var(--red)';
const TAGC={red:'#ff453a',orange:'#ff9f0a',yellow:'#ffd60a',green:'#30d158',blue:'#0a84ff',purple:'#bf5af2',gray:'#8e8e93'};
const G={
 aurora:'radial-gradient(circle at 28% 45%,#4fd1a5,transparent 42%),radial-gradient(circle at 76% 62%,#6a4fe0,transparent 46%),radial-gradient(circle at 60% 12%,#3aa0f0,transparent 42%),#0d1b3a',
 dunes:'linear-gradient(160deg,#f6d9a8,#e0a060 55%,#8a5a3a)',
 ember:'radial-gradient(circle at 40% 70%,#ffb347,transparent 50%),linear-gradient(200deg,#3a0f14,#c0392b)',
 meadow:'linear-gradient(180deg,#bfe8ff 0 40%,#7ac46a 40%,#2f7d3f)',
 tide:'linear-gradient(180deg,#0e4d7a,#2fa3c9 60%,#d6f1f5)'};
const fi=(t,s=22)=>t=='folder'?I('folder',s):I(t=='zip'?'zip':t=='img'?'img':'doc',s,GR);
const pin=(n,x,y)=>`<div class="pin" style="left:${x}px;top:${y}px">${n}</div>`;
const touch=(x,y)=>`<div class="touch" style="left:${x}px;top:${y}px"></div>`;
const ptr=(x,y)=>`<svg class="ptr" style="left:${x}px;top:${y}px" width="22" height="28" viewBox="0 0 22 28"><path d="M2 2v20l5.5-5 3.6 8.4 3.3-1.4-3.6-8.3H18z" fill="#1c1c1e" stroke="#fff" stroke-width="1.6" stroke-linejoin="round"/></svg>`;
const dot=(c)=>`<span class="dot${c?'':' none'}"${c?` style="background:${TAGC[c]||c}"`:''}></span>`;

/* ---------- status bar, sidebar, toolbar ---------- */
const status=(o={})=>`<div class="st${o.w?' w':''}"><span>9:41</span><span class="m">Tue Dec 8</span>${
 o.menu?['<b>Zforge</b>','File','Edit','View','Go','Window','Help'].map(m=>`<span class="m${m==o.menu?' on':''}">${m}</span>`).join(''):`<b>${o.app||'Zforge'}</b>`
 }<span class="sp"></span><span class="m">100%</span><span class="bat"></span></div>`;

const si=(ic,l,on,cls='')=>`<div class="si${on?' on':''} ${cls}">${I(ic,21,cls=='off'?'var(--l3)':AC)}<span>${l}</span></div>`;
const tg=(c,l,on)=>`<div class="si${on?' on':''}">${dot(c)}<span>${l}</span></div>`;
const TAGS=[['red','Client'],['orange','Review'],['green','Final']];
/* o.first: nothing authorized yet · o.off: the external drive is disconnected · o.ov: drawn over the content */
const sidebar=(on,o={})=>`<div class="sb${o.ov?' over':''}"><div class="sbh"><div class="cap"><div class="b">${I('sidebar')}</div></div><div class="cap"><div class="b">${I('foldplus')}</div></div></div>
 ${si('clock','Recents',on=='rec')}
 ${o.first?'':`<div class="sh">Favorites</div>${si('down','Downloads',on=='dl')}${si('doc','Documents')}${si('fold','Studio Handoff',on=='sh')}`}
 <div class="sh">Locations</div>${si('ipad','On My iPad',on=='ipad')}${o.first?'':si('cloud','iCloud Drive')+si('drive','SSD Felipe',on=='ssd',o.off?'off':'')+si('server','Projects',on=='smb')}
 <div class="sh">Tags</div>${o.first?`<div class="si off"><span>No tags</span></div>`:TAGS.map(t=>tg(t[0],t[1],on==t[1])).join('')}</div>`;

const MODES=['grid','list','cols','gal'];
function toolbar(o){
 let l='';
 if(o.wc) l+=`<div class="wc"><i></i><i></i><i></i></div>`;
 if(o.sidebarBtn) l+=`<div class="cap"><div class="b">${I('sidebar')}</div></div>`;
 l+=o.stack?`<div class="cap"><div class="b">${I('chl')}</div></div>`:`<div class="cap"><div class="b${o.noback?' dim':''}">${I('chl')}</div><div class="b dim">${I('chr')}</div></div>`;
 l+=`<div class="tt">${o.title}${o.stack?I('chd',14,GR):''}</div>`;
 const md=o.stage=='full'?`<div class="cap">${MODES.map(m=>`<div class="b${m==o.mode?' on':''}">${I(m)}</div>`).join('')}</div>`:`<div class="cap"><div class="b">${I(o.mode)}${I('updown',14,GR)}</div></div>`;
 const win=o.stage=='window', act=o.act||'ext';
 const c=md+(win?`<div class="cap"><div class="b">${I(act)}</div></div>`:`<div class="cap"><div class="b">${I(act)}</div><div class="b">${I('share')}</div><div class="b">${I('tag')}</div></div>`);
 let r=`<div class="cap">${win?'':`<div class="b${o.insp?' on':''}">${I('insp')}</div>`}<div class="b">${I('more')}</div></div>`;
 if(o.done) r+=`<div class="cap txt pri">Done</div>`;
 r+=o.query?`<div class="cap sf act">${I('search',19,GR)}<span class="sp">${o.query}</span>${I('x',17,GR)}</div>`:o.field?`<div class="cap sf">${I('search',19)}<span>Search</span></div>`:`<div class="cap"><div class="b">${I('search')}</div></div>`;
 return `<div class="tb">${l}<div class="sp"></div>${c}<div class="sp"></div>${r}</div>`;
}
const pathbar=(parts)=>`<div class="pb">${parts.map((p,i)=>`${i?I('chr',11,'var(--l3)'):''}${p[1]=='ipad'?I('ipad',15,GR):fi(p[1],15)}${i==parts.length-1?`<b>${p[0]}</b>`:`<span>${p[0]}</span>`}`).join('')}</div>`;
const PATH=[['On My iPad','ipad'],['Zforge','folder'],['Studio Handoff','folder']];

/* ---------- content: columns, inspector, list, icons, gallery ---------- */
const crow=(it)=>`<div class="r ${it[2]||''}">${fi(it[1])}<span class="n">${it[0]}</span>${it[1]=='folder'||it[3]?I('chr',14,GR):''}</div>`;
const column=(items)=>`<div class="col">${items.map(crow).join('')}</div>`;
const chip=(c,l)=>`<span class="chip">${dot(c)}${l}</span>`;
const inspector=(o={})=>`<div class="in${o.fl?' fl':''}"${o.style?` style="${o.style}"`:''}>${o.nohero?'':`<div class="hero" style="${o.h?`height:${o.h}px`:''}"><div style="background:${G.aurora}"></div></div>`}
 <h3>Aurora.png</h3><div class="k">PNG image · 2.4 MB</div>
 <h4>Information</h4><div class="kv"><span>Created</span><span>—</span></div><div class="kv"><span>Modified</span><span>Nov 18, 2026</span></div><div class="kv"><span>Last opened</span><span>—</span></div>
 <h4>Tags</h4>${o.tags?o.tags.map(t=>chip(t[0],t[1])).join(''):'<div class="k">No tags</div>'}</div>`;

const C1=[['Contracts','folder'],['Launch','folder'],['Website','folder'],['Brand Kit.7z','zip','par',1],['Handoff Notes.md','doc'],['Project Brief.pdf','doc']];
const C2=[['Fonts','folder'],['Logos','folder'],['Brand Guidelines.pdf','doc'],['Palette.json','doc'],['Read Me.txt','doc'],['Wallpapers.zip','zip','par',1]];
const C3=[['Mobile','folder'],['Aurora.png','img','sel'],['Credits.txt','doc'],['Dunes.png','img'],['Ember.png','img'],['Meadow.png','img'],['Tide.png','img']];

const ARC='Archive', SPL='Split archive';
/* row: [name, type, modified, size, kind, indent, disclosure(0 closed/1 open/null none), class] */
const LR=[
 ['Contracts','folder','Nov 12, 2026','—','Folder',0,0],
 ['Launch','folder','Nov 9, 2026','—','Folder',0,0],
 ['Website','folder','Nov 17, 2026','—','Folder',0,0],
 ['Brand Kit.7z','zip','Nov 18, 2026','48.2 MB',ARC,0,1,'sel'],
 ['Fonts','folder','Nov 18, 2026','—','Folder',1,0],
 ['Logos','folder','Nov 18, 2026','—','Folder',1,0],
 ['Brand Guidelines.pdf','doc','Nov 14, 2026','3.1 MB','PDF document',1],
 ['Palette.json','doc','Nov 14, 2026','2 KB','JSON',1],
 ['Read Me.txt','doc','Nov 14, 2026','1 KB','Plain text',1],
 ['Wallpapers.zip','zip','Nov 18, 2026','14.6 MB',ARC,1,0],
 ['Photos 2026.7z.001','zip','Dec 2, 2026','100 MB',SPL,0],
 ['Photos 2026.7z.002','zip','Dec 2, 2026','100 MB',SPL,0],
 ['Handoff Notes.md','doc','Nov 20, 2026','6 KB','Markdown',0],
 ['Legacy Assets.rar','zip','Oct 3, 2026','212 MB',ARC,0],
 ['Project Brief.pdf','doc','Nov 11, 2026','820 KB','PDF document',0]];
const plain=(rows)=>rows.map(r=>r.slice(0,7));
const lrow=(it,nar)=>`<div class="lr ${it[7]||''}" style="--in:${it[5]||0}">${it[6]!=null?I(it[6]?'chd':'chr',13,GR):'<span></span>'}${fi(it[1])}<span class="n">${it[0]}</span>${nar?'':`<span class="g">${it[2]}</span>`}<span class="g rt">${it[3]}</span><span class="g">${it[4]}</span></div>`;
const listView=(rows,nar,o={})=>`<div style="flex:1;min-width:0" class="${nar?'nar':''}"><div class="lh"><span></span><span></span><span style="display:flex;gap:4px;align-items:center">Name ${o.sortDate?'':I('chd',11)}</span>${nar?'':`<span style="display:flex;gap:4px;align-items:center">${o.dh||'Date Modified'}${o.sortDate?I('chd',11):''}</span>`}<span class="rt">Size</span><span>${o.kh||'Kind'}</span></div>${rows.map(r=>lrow(r,nar)).join('')}</div>`;

/* cell: [name, type, selected, gradient] */
const IC=[['Contracts','folder'],['Launch','folder'],['Website','folder'],['Brand Kit.7z','zip',1],
 ['Backup.tar.gz','zip',1],['Photos 2026.7z.001','zip'],['Photos 2026.7z.002','zip'],['Legacy Assets.rar','zip',1],
 ['Aurora.png','img',0,'aurora'],['Dunes.png','img',0,'dunes'],['Ember.png','img',0,'ember'],['Meadow.png','img',0,'meadow'],
 ['Tide.png','img',0,'tide'],['Handoff Notes.md','doc'],['Project Brief.pdf','doc'],['Read Me.txt','doc']];
const cell=(it,o={})=>`<div class="c${it[2]?' sel':''}"><div class="th"${o.h?` style="height:${o.h}px"`:''}>${it[3]?`<div class="im" style="background:${G[it[3]]}${o.im?`;width:${o.im}px;height:${o.im*.67}px`:''}"></div>`:fi(it[1],o.s||92)}${o.check?`<span class="ck${it[2]?' on':''}">${it[2]?I('check',14):''}</span>`:''}</div><div class="cn">${it[0]}</div></div>`;
const iconGrid=(items,cols,o={})=>`<div class="grid" style="grid-template-columns:repeat(${cols},1fr)${o.style?';'+o.style:''}">${items.map(x=>cell(x,o)).join('')}</div>`;

const STRIP=[['folder'],['aurora','cur'],['doc'],['dunes'],['ember'],['meadow'],['tide']];
const gallery=(strip=STRIP)=>`<div style="flex:1;display:flex;flex-direction:column;min-width:0"><div class="gh"><div style="background:${G.aurora}"></div></div>
 <div class="strip">${strip.map(s=>G[s[0]]?`<div class="${s[1]||''}" style="background:${G[s[0]]}"></div>`:`<div>${fi(s[0],40)}</div>`).join('')}</div></div>`;

/* ---------- menus ---------- */
const mi=(l,ic,c='',sc='')=>`<div class="mi ${c}">${ic=='-'?'<span class="ckm"></span>':ic?I(ic,19):''}<span>${l}</span><span class="sp"></span>${sc?`<span class="sc">${sc}</span>`:''}</div>`;
const SEP='<div class="ms"></div>';
/* items: '-' for a separator, or [label, icon, class, shortcut] */
const menu=(items,style='',stc)=>`<div class="menu${stc?' stc':''}" style="${style}">${items.map(m=>m=='-'?SEP:mi(...m)).join('')}</div>`;

/* ---------- devices and frames ---------- */
const device=(w,h,inner,extra='')=>`<div class="zm dev${extra.includes('dark')?' dark':''}" data-w="${w+28}" style="width:${w+28}px"><div class="scr${extra}" style="width:${w}px;height:${h}px">${inner}</div></div>`;
/* A full-screen regular-width app. o: side (sidebar item or false), sb (sidebar options), body, path, over (overlays
   above everything), scope (bar under the toolbar), plus every toolbar option. */
function app(o){
 const w=o.w||1210,h=o.h||834;
 const side=o.side===false?'':sidebar(o.side,o.sb);
 return device(w,h,`${status(o.st)}<div class="app" style="height:${h-26}px">${side}<div class="main">
 ${toolbar({stage:'full',mode:'list',sidebarBtn:o.side===false,...o})}${o.scope||''}<div class="body">${o.body}</div>${o.path?pathbar(o.path):''}</div>${o.inapp||''}</div>${o.over||''}`,o.cls||'');
}
/* Something centred over a dimmed screen (sheets, alerts). */
const over=(html,o={})=>`<div class="ov"${o.style?` style="${o.style}"`:''}>${o.nodim?'':'<div class="dimr"></div>'}${html}</div>`;

/* ---------- compact width (same interface as the iPhone mocks) ---------- */
const WC=`<div class="wc"><i></i><i></i><i></i></div>`;
const capg=(icons,cls='')=>`<div class="cap ${cls}">${icons.map(i=>`<div class="b">${I(i)}</div>`).join('')}</div>`;
const crumb=(parts)=>`<div class="crumb">${parts.map((p,i)=>(/\.(7z|zip)$/.test(p)?I('zip',13,GR):'')+(i==parts.length-1?`<b>${p}</b>`:`<span>${p}</span>${I('chr',10,'var(--l3)')}`)).join('')}</div>`;
/* row: [name, type or icon, subtitle, selected, options{nav, ic, c, dot}] */
const CL=[['Fonts','folder','Folder'],['Logos','folder','Folder'],['Brand Guidelines.pdf','doc','PDF document · 3.1 MB'],['Palette.json','doc','JSON · 2 KB'],['Read Me.txt','doc','Plain text · 1 KB'],['Wallpapers.zip','zip',ARC+' · 14.6 MB']];
const cl=(items)=>`<div class="cl">${items.map(x=>{const o=x[4]||{};return `<div class="cr${x[3]?' sel':''}">${o.dot!==undefined?`<span style="width:30px;display:grid;place-items:center">${dot(o.dot)}</span>`:o.ic?I(o.ic,26,o.c||AC):fi(x[1],30)}<div class="n"><div>${x[0]}</div>${x[2]?`<div class="g" style="font-size:12.5px">${x[2]}</div>`:''}</div>${o.nav||x[1]=='folder'||x[1]=='zip'?I('chr',14,'var(--l3)'):''}</div>`}).join('')}</div>`;
const tabBar=(on='exp')=>`<div class="fade"></div><div class="bb ctr"><div class="tbc"><div class="ti${on=='rec'?' on':''}">${I('clock',21)}Recents</div><div class="ti${on=='exp'?' on':''}">${I('fold',21)}Browse</div></div><div class="rnd">${I('search',23)}</div></div>`;
const itemBar=(act='ext')=>`<div class="bb">${capg(['share'])}${capg(['tag','info'])}${capg([act],'prom')}</div>`;
/* A compact-width window. o: title, crumb, body, root (no Back), mode, right (trailing bar items), bar ('tabs' | 'item' | html | false),
   tab, float (cards above the bar), over (sheets/alerts inside the window), pos (absolute position) or stc (in a board). */
function cwin(o){
 const nav=`<div class="cnav">${o.wc===false?'':WC}${o.root?'':capg(['chl'])}<div class="sp"></div>${o.right!==undefined?o.right:capg([o.mode||'list','more'])}</div>`;
 const bar=o.bar===false?'':o.bar=='item'?itemBar(o.act):o.bar&&o.bar!='tabs'?o.bar:tabBar(o.tab);
 return `<div class="win cw${o.pos?'':' stc'} ${o.cls||''}" style="${o.pos||''};width:${o.w||380}px;height:${o.h||772}px">${nav}${o.title?`<div class="lt">${o.title}</div>`:''}${o.crumb?crumb(o.crumb):''}<div class="cbody">${o.body||''}</div>${o.float||''}${bar}${o.over||''}</div>`;
}
const itemScreen=`<div class="ihero" style="height:230px;background:${G.aurora}"></div><div class="ittl"><b>Aurora.png</b><span class="g">PNG image · 2.4 MB · in Wallpapers.zip</span></div>
 <div class="icard"><h4>Information</h4><div class="kv"><span>Created</span><span>—</span></div><div class="kv"><span>Modified</span><span>Nov 18, 2026</span></div><div class="kv"><span>Last opened</span><span>—</span></div></div>
 <div class="icard"><h4>Tags</h4><span class="g">No tags</span></div>`;

/* ---------- dialogs ---------- */
/* buttons: [label, 'pri' | 'red' | 'dis'] · more than two are stacked */
const alertBox=(t,m,btns,extra='',w=320)=>`<div class="al" style="width:${w}px"><b>${t}</b>${m?`<p>${m}</p>`:''}${extra}<div class="ab${btns.length>2||btns.some(x=>x[0].length>13)?' v':''}">${btns.map(x=>`<div class="bt ${x[1]||''}">${x[0]}</div>`).join('')}</div></div>`;
const alrow=(l,on)=>`<div class="alrow"><span>${l}</span><span class="sw${on?'':' off'}"></span></div>`;
const inp=(v,f)=>`<div class="inp${f?' f':''}">${v}</div>`;
/* A sheet: o.l / o.r are the leading and trailing (prominent) buttons, o.t the title. */
const shd=(l,t,r,rc='pri')=>`<div class="shd">${l?`<div class="cap txt">${l}</div>`:'<span></span>'}<b>${t||''}</b>${r?`<div class="cap txt ${rc}">${r}</div>`:'<span></span>'}</div>`;
const fsheet=(o)=>`<div class="fs" style="width:${o.w}px;${o.h?`height:${o.h}px`:''}">${o.head!==undefined?o.head:shd(o.l,o.t,o.r,o.rc)}${o.body}</div>`;
/* form rows: kind = pop | sw | off | nav | txt (typed value) | ck | link */
const fr=(l,v,k,cls='')=>`<div class="fr ${cls}"><span>${l}</span>${k=='sw'?'<span class="sw"></span>':k=='off'?'<span class="sw off"></span>':`<span class="v${k=='txt'?' t':''}">${v||''}${k=='pop'?I('updown',13):k=='nav'?I('chr',13,'var(--l3)'):k=='ck'?I('check',17,AC):k=='link'?I('link',14):''}</span>`}</div>`;
const fg=(...rows)=>`<div class="fg">${rows.join('')}</div>`;
const fgh=(t)=>`<div class="fgh">${t}</div>`;
const fc=(t,cls='')=>`<div class="fc ${cls}">${t}</div>`;
const tile=(ic,c)=>`<span class="tile" style="background:${c}">${I(ic,18)}</span>`;
const sld=(p)=>`<span class="sld" style="--p:${p}%"></span>`;
const toast=(t,stc)=>`<div class="toast${stc?' stc':''}">${I('okc',19,'#34c759')}${t}</div>`;
/* progress card: one line of text, a bar and Cancel, as on the Mac */
const progress=(t,style='',stc)=>`<div class="glass${stc?' stc':''}" style="${style}"><div style="display:flex;align-items:center;gap:14px"><div style="flex:1;font-weight:600">${t}</div><div class="cap txt" style="height:36px">Cancel</div></div><div class="bar"><i></i></div></div>`;
const spin=(s=22)=>`<span class="spin" style="width:${s}px;height:${s}px"></span>`;
const ph=(ic,t,tx,btn)=>`<div class="ph">${I(ic,54,'var(--l3)')}<b>${t}</b>${tx?`<p>${tx}</p>`:''}${btn?`<div class="cap txt pri">${btn}</div>`:''}</div>`;

/* ---------- boards ---------- */
/* panels: [label, html] drawn at real point size on a neutral background */
const board=(panels,o={})=>`<div class="zm brd${o.wall?' wall':''}${o.dark?' dark':''}" data-w="${o.w}" style="width:${o.w}px">${panels.map(p=>`<div class="pn">${p[0]?`<div class="pl">${p[0]}</div>`:''}${p[1]}</div>`).join('')}</div>`;
const pane=(w,h,html,style='')=>`<div class="pane" style="width:${w}px;${h?`height:${h}px;`:''}${style}">${html}</div>`;

/* ---------- page ---------- */
function mount(mocks){
 Object.entries(mocks).forEach(([k,v])=>{const e=document.getElementById(k);if(e)e.innerHTML=v;});
 const fit=()=>document.querySelectorAll('.fit').forEach(f=>{const d=f.firstElementChild;if(!d)return;d.style.zoom=Math.min(1,f.clientWidth/ +d.dataset.w);});
 fit();new ResizeObserver(fit).observe(document.querySelector('.page'));
}
/* A sheet inside a compact window: o.top (distance from the window top) or o.h (height), o.head, o.body, o.grab. */
const csheet=(o)=>`<div class="dimr"></div><div class="sheet" style="${o.top!=null?`top:${o.top}px;`:''}${o.h?`height:${o.h}px;`:''}">${o.grab?'<div class="grab"></div>':''}${o.head||''}${o.body}</div>`;
const shdS=(l,t,r,rc='pri')=>shd(l,t,r,rc).replace('class="shd"','class="shd sm"');
