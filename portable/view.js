// The Vela process owns the model, geometry, keys and commands. The browser
// owns focus, native text composition and drawing. Reconcile by key and kind.
const root = document.querySelector('main'), news = document.querySelector('#news')
const views = new Map(), timers = new Map()
const px = n => n + 'px'
const color = s => ({surface:'Canvas', secondary:'GrayText', accent:'AccentColor'})[s] ||
  (/^[\da-f]{6}([\da-f]{2})?$/i.test(s) ? '#' + s : '')
import {icon, action, choice, segments, dismiss} from './controls.js'
const lens=icon('magnifyingglass')
lens.setAttribute('xmlns',lens.namespaceURI)
lens.setAttribute('stroke','#7a8996')
const searchImage='url("data:image/svg+xml,'+encodeURIComponent(lens.outerHTML)+'")'
let state, modal, returnFocus, queue = Promise.resolve()
const reduced = () => matchMedia('(prefers-reduced-motion: reduce)').matches
function send(action, key='', value='') {
  queue = queue.then(async () => {
    const body = JSON.stringify({version:state.version, action,key,value:String(value),
      width:innerWidth,height:innerHeight,reduced:reduced()})
    const r = await fetch('state',{method:'POST',headers:{'Content-Type':'application/json'},body})
    if (!r.ok && r.status !== 409) throw Error(await r.text())
    render(await r.json())
  }).catch(error => { news.textContent = error.message; console.error(error) })
}
function draw(el,n) {
  el.width=n.w*devicePixelRatio; el.height=n.h*devicePixelRatio
  const c=el.getContext('2d')
  c.scale(devicePixelRatio,devicePixelRatio)
  const sx=n.w/1000, sy=n.h/1000
  c.lineWidth=1.5
  c.lineJoin=c.lineCap='round'
  for(const line of n.value.trim().split('\n')) {
    const [op,ink,...coords]=line.split(' '), a=coords.map(Number)
    if(op==='save'){c.save();continue}
    if(op==='restore'){c.restore();continue}
    if(op==='width'){c.lineWidth=Math.max(.1,Math.min(256,+ink));continue}
    if(op==='alpha'){c.globalAlpha=Math.max(0,Math.min(1,+ink));continue}
    if(op==='clip'){
      c.beginPath();c.rect(ink*sx,a[0]*sy,a[1]*sx,a[2]*sy);c.clip();continue
    }
    if(a.length<4||!color(ink)||!a.every(Number.isFinite))continue
    const points=a.map((v,i)=>v*(i%2?sy:sx))
    const [x,y,w,h]=points
    c.fillStyle=c.strokeStyle=color(ink); c.beginPath()
    if(op==='E')c.ellipse(x+w/2,y+h/2,Math.abs(w/2),Math.abs(h/2),0,0,2*Math.PI)
    else if(op==='R')c.rect(x,y,w,h)
    else if(op==='A'&&a.length===5)c.arc(x,y,Math.abs(a[2])*Math.min(sx,sy),a[3]*Math.PI/180,a[4]*Math.PI/180)
    else {
      c.moveTo(x,y)
      if(op==='C'&&a.length===8)c.bezierCurveTo(...points.slice(2))
      else if(op==='Q'&&a.length===6)c.quadraticCurveTo(...points.slice(2))
      else if(op==='P'||op==='L')for(let j=2;j<a.length;j+=2)c.lineTo(points[j],points[j+1])
      else continue
    }
    if(['L','C','Q','A'].includes(op))c.stroke()
    else c.fill()
  }
}
function create(n) {
  const {kind,key}=n
  const tag=({button:'button',primary:'button',action:'button',menu:'button',segments:'div',
    select:'button',choice:'button',editor:'textarea',field:'input',password:'input',search:'input',slider:'input',
    checkbox:'label',toggle:'label',radio:'label',canvas:'canvas',progress:'progress',spinner:'progress',meter:'meter'})[kind] ||
    (n.style.click?'button':'div')
  const el=document.createElement(tag)
  el.className='node'; el.dataset.key=key; el.dataset.kind=kind
  if(tag==='button') el.onclick=ev=>{ev.stopPropagation();send(0,key)}
  if(tag==='input'||tag==='textarea') {
    if(tag==='input') el.type=({slider:'range',search:'search',password:'password'})[kind]||'text'
    el.oncompositionstart=()=>{el.composing=true}
    el.oncompositionend=()=>{el.composing=false;send(1,key,el.value)}
    el.oninput=e=>{if(!e.isComposing) send(1,key,el.value)}
    el.onkeydown=e=>{
      if(!e.isComposing&&e.key==='Enter'&&tag==='input'){
        e.stopPropagation();send(2,key,el.value)
      }
    }
  }
  if(tag==='label'){
    const box=document.createElement('input')
    box.type=kind==='radio'?'radio':'checkbox'
    box.onchange=()=>send(1,key,box.checked?'1':'0')
    el.append(box,document.createTextNode(''))
  }

  if(kind==='scroll'&&n.value==='virtual') el.onscroll=()=>send(6,key,Math.round(el.scrollTop))
  if(n.style.modal) el.onclick=e=>{if(e.target===el)send(7,key,'backdrop')}
  if(n.style.pointer) {
    el.onpointerdown=e=>{el.setPointerCapture(e.pointerId);send(9,key,'down '+e.offsetX+' '+e.offsetY)}
    el.onpointermove=e=>send(e.buttons?10:11,key,(e.buttons?'drag ':'move ')+e.offsetX+' '+e.offsetY)
    el.onpointerup=e=>send(9,key,'up '+e.offsetX+' '+e.offsetY)
  }
  return el
}
function update(el,n) {
  const {style:s,kind,title,value}=n
  const text=s.label||title||n.key
  el.setAttribute('aria-label',text)
  if(s.modal){el.setAttribute('role','dialog');el.setAttribute('aria-modal','true')}
  el.title=n.tip
  const align=({left:'start',center:'center',right:'end'})[s.text]||''
  const fill=color(n.fill)||({primary:'#126856',divider:'#8998a5',action:'transparent'})[kind]||''
  Object.assign(el.style,{left:px(n.x),top:px(n.y),width:px(n.w),height:px(n.h),
    backgroundColor:fill,backgroundImage:s.from&&s.to?'linear-gradient('+color(s.from)+','+color(s.to)+')':kind==='search'?searchImage:'',
    color:color(n.tint)||(kind==='primary'?'white':''),
    border:s.border?'1px solid '+color(s.border):(kind==='action'||s.click)?'none':'',
    borderRadius:s.radius!=null?px(s.radius):n.fill?'14px':'',justifyContent:['choice','select','menu'].includes(kind)?'space-between':align,
    paddingInline:s.flush?'2px':'',
    overflow:kind==='scroll'?'auto':'hidden',fontSize:s.points?px(s.points):kind==='title'?px(value):kind==='caption'?'12px':'',
    fontWeight:s.face==='bold'||kind==='title'?700:s.face==='medium'?500:'',
    whiteSpace:s.lines?'normal':'nowrap',boxShadow:s.shadow?'0 12px 40px #0002':'',opacity:s.opacity||'',
    transform:s.scale?'scale('+s.scale+') rotate('+s.angle+'rad)':'',
    transition:s.animate&&!reduced()?'all '+s.animate+'ms':''})
  if(kind==='material'){
    el.style.backdropFilter='blur(18px) saturate(1.4)'
    el.style.backgroundColor=value==='2'?'#19242dcc':'color-mix(in srgb,var(--hover) 76%, transparent)'
  }
  el.disabled=!!n.disabled
  switch(el.tagName) {
    case 'BUTTON':
      if(s.click)break
      el.toggleAttribute('data-icon-only',s.text==='hidden')
      if(['menu','select','choice'].includes(kind))choice(el,n,send)
      else action(el,n)
      break
    case 'INPUT': case 'TEXTAREA':
      if(kind==='slider'){el.min=s.floor||s.min||0;el.max=s.ceiling||s.max||100;el.step=s.step||1}
      if(s.limit)el.maxLength=+s.limit
      el.placeholder=title
      if(!el.composing&&kind!=='password'&&el.value!==value&&document.activeElement!==el)el.value=value
      break
    case 'LABEL':
      el.toggleAttribute('data-empty',!title)
      el.firstChild.checked=value==='1';el.firstChild.indeterminate=value==='-1'
      el.firstChild.disabled=!!n.disabled;el.firstChild.setAttribute('aria-label',text)
      el.lastChild.nodeValue=title
      break
    case 'METER':case 'PROGRESS':
      el.max=100;if(kind!=='spinner') el.value=value
      break
    case 'CANVAS':draw(el,n);break
    case 'DIV':
      if(kind==='segments')segments(el,n,send)
      if(kind==='icon')el.replaceChildren(icon(value,n.h))
      if(s.rich){
        const bytes=new TextEncoder().encode(title)
        let at=0
        el.replaceChildren()
        el.style.display='block'
        for(const run of value.split(',').filter(Boolean)){
          const [length,face,ink]=run.split(':')
          const span=document.createElement('span')
          span.style.color=color(ink)
          if(face==='bold')span.style.fontWeight='bold'
          if(face==='mono')span.style.fontFamily='monospace'
          span.textContent=new TextDecoder().decode(bytes.slice(at,at+Number(length)))
          at+=Number(length)
          el.append(span)
        }
      } else if(['type','label','caption','title'].includes(kind))el.textContent=title
      break
  }
}
function render(next) {
  state=next
  document.title=state.title
  document.documentElement.style.colorScheme=['light dark','light','dark'][state.theme]
  root.style.width=px(state.width);root.style.height=px(state.height)
  const keep=new Set(), parents=new Map()
  const prior=modal, focused=document.activeElement
  modal=null
  for(const n of state.nodes){
    let el=views.get(n.key)
    if(el?.dataset.kind!==n.kind){el?.remove();el=create(n);views.set(n.key,el)}
    keep.add(n.key)
    const parent=views.get(n.parent)||root
    const index=parents.get(parent)||0
    if(parent.children[index]!==el)parent.insertBefore(el,parent.children[index]||null)
    parents.set(parent,index+1)
    if(n.style.modal)modal=el
    update(el,n)
  }
  for(const [key,el] of views)if(!keep.has(key)){el.remove();views.delete(key)}
  for(const el of views.values())el.inert=!!modal&&!el.contains(modal)&&!modal.contains(el)
  if(modal!==prior)dismiss(false)
  if(modal&&!prior){returnFocus=focused;modal.querySelector('input,button,select')?.focus()}
  if(!modal&&prior)returnFocus?.focus()
  for(const [op,key,value] of state.effects){
    if(op==='focus')views.get(key)?.focus()
    if(op==='announce')news.textContent=value
    if(op==='fullscreen')root.requestFullscreen().catch(()=>{})
    if(op==='scroll')views.get(key)?.scrollTo(0,+value)
    if(['cancel','frame','after'].includes(op)) {
      clearTimeout(timers.get(key))
      if(op==='after')timers.set(key,setTimeout(()=>send(3,key),+value))
      if(op==='frame')timers.set(key,setInterval(()=>send(16,key,Math.round(performance.now())),1000/Math.max(1,Math.min(+value,120))))
    }
  }
}
document.addEventListener('keydown',e=>{
  if(e.isComposing||e.defaultPrevented)return
  if(e.key==='Enter'&&e.target.tagName==='BUTTON')return
  const k=e.key.toLowerCase(), ctrl=e.metaKey||e.ctrlKey
  if(k==='escape'&&modal){e.preventDefault();send(7,modal.dataset.key,'escape');return}
  if(k==='tab'&&modal){
    const focusable=[...modal.querySelectorAll('button:enabled,input:enabled,select:enabled,textarea:enabled')].filter(el=>el.tabIndex>=0)
    if(focusable.length){e.preventDefault();const i=focusable.indexOf(document.activeElement)
      focusable[(i+focusable.length+(e.shiftKey?-1:1))%focusable.length].focus()}
    return
  }
  const chord=ctrl?k:k==='enter'?'return':'key+'+k.replace('arrow','')
  if(!state)return
  const match=state.nodes.find(n=>n.shortcut===chord&&!n.disabled&&(!modal||modal.contains(views.get(n.key))))
  if(match){e.preventDefault();send(0,match.key)}
  else if(state.bindings[chord]&&!modal){e.preventDefault();send(13,state.bindings[chord])}
})
render(await (await fetch('state')).json())
let resizing
addEventListener('resize',()=>{cancelAnimationFrame(resizing);resizing=requestAnimationFrame(()=>send(4))})
send(4)
