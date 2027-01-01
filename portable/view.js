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
let local, state, modal, returnFocus, queue = Promise.resolve()
const reduced = () => matchMedia('(prefers-reduced-motion: reduce)').matches
// Reconcile focused inputs once their last edit has reached Vela. An
// older reply must never roll back newer typing or an IME preedit.
const edits=new Map()
function send(action, key='', value='') {
  const edit=action===1 ? Symbol() : null
  if(edit)edits.set(key,edit)
  function apply(next){
    if(edit&&edits.get(key)===edit)edits.delete(key)
    render(next)
  }
  queue = queue.then(async () => {
    const body = JSON.stringify({version:state.version, action,key,value:String(value),
      width:innerWidth,height:innerHeight,reduced:reduced()})
    if(local){apply(local.event(JSON.parse(body)));return}
    const r = await fetch('state',{method:'POST',headers:{'Content-Type':'application/json'},body})
    if (!r.ok && r.status !== 409) throw Error(await r.text())
    apply(await r.json())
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
    if(op==='stroke'){
      c.lineCap=['butt','round','square'][Number(ink)]
      c.lineJoin=['miter','round','bevel'][a[0]]
      continue
    }
    if(op==='width'){c.lineWidth=Math.max(.1,Math.min(256,+ink));continue}
    if(op==='alpha'){c.globalAlpha=Math.max(0,Math.min(1,+ink));continue}
    if(op==='clip'){
      c.beginPath();c.rect(ink*sx,a[0]*sy,a[1]*sx,a[2]*sy);c.clip();continue
    }
    if(a.length<4||!color(ink)||!a.every(Number.isFinite))continue
    const points=a.map((v,i)=>v*(i%2?sy:sx))
    const [x,y,w,h]=points
    c.fillStyle=c.strokeStyle=color(ink); c.beginPath()
    if(op==='ring'){
      const scale=Math.min(sx,sy)
      c.arc(x,y,Math.abs(a[2])*scale,0,Math.PI*2)
      c.moveTo(x+Math.abs(a[3])*scale,y)
      c.arc(x,y,Math.abs(a[3])*scale,0,Math.PI*2,true)
    }else if(op==='E')c.ellipse(x+w/2,y+h/2,Math.abs(w/2),Math.abs(h/2),0,0,2*Math.PI)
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
const segmenter=typeof Intl.Segmenter==='function'?new Intl.Segmenter(undefined,{granularity:'grapheme'}):null
function changed(el,key) {
  const max=Number(el.dataset.limit)
  if(max>0&&el.value.length>max){
    if(segmenter){
      let count=0
      for(const item of segmenter.segment(el.value)){
        if(count++===max){el.value=el.value.slice(0,item.index);break}
      }
    } else el.value=Array.from(el.value).slice(0,max).join('')
  }
  if(el.type==='range'){
    const {floor,ceiling}=el.dataset
    if(floor)el.value=Math.max(Number(floor),Number(el.value))
    if(ceiling)el.value=Math.min(Number(ceiling),Number(el.value))
  }
  send(1,key,el.value)
}
function pointer(el,key){
  const report=(action,phase,e)=>{
    const rect=el.getBoundingClientRect()
    const mask=(e.shiftKey?1:0)|(e.ctrlKey?2:0)|(e.altKey?4:0)|(e.metaKey?8:0)
    send(action,key,[phase,e.clientX-rect.x,e.clientY-rect.y,mask,e.timeStamp/1000,e.detail,0,0,1,e.button,e.buttons].join(' '))
  }
  el.onpointerdown=e=>{
    const button=[0,2,1][e.button]??e.button
    if(el.dataset.buttons&&!(Number(el.dataset.buttons)&1<<button))return
    el.setPointerCapture(e.pointerId)
    report(9,['down','middle','right'][e.button]||'down',e)
  }
  el.onpointermove=e=>{if(!e.buttons||el.hasPointerCapture(e.pointerId))report(e.buttons?10:11,e.buttons?'drag':'move',e)}
  el.onpointerup=e=>{if(el.hasPointerCapture(e.pointerId))report(9,'up',e)}
  el.onpointerleave=e=>{if(!el.hasPointerCapture(e.pointerId))report(11,'leave',e)}
  el.onpointercancel=e=>report(10,'cancel',e)
  el.onwheel=e=>send(12,key,'wheel '+e.deltaX+' '+e.deltaY)
}
function create(n) {
  const {kind,key}=n
  const tag=({button:'button',primary:'button',action:'button',menu:'button',segments:'div',
    select:'button',choice:'button',editor:'textarea',field:'input',password:'input',search:'input',slider:'input',
    checkbox:'label',toggle:'label',radio:'label',image:'img',canvas:'canvas',progress:'progress',spinner:'progress',meter:'meter'})[kind] ||
    (n.style.click?'button':'div')
  const el=document.createElement(tag)
  el.className='node'; el.dataset.key=key; el.dataset.kind=kind
  if(tag==='button') el.onclick=ev=>{ev.stopPropagation();send(0,key)}
  if(tag==='input'||tag==='textarea') {
    if(tag==='input') el.type=({slider:'range',search:'search',password:'password'})[kind]||'text'
    el.oncompositionstart=()=>{el.composing=true}
    el.oncompositionend=()=>{el.composing=false;changed(el,key)}
    if(n.style.composition&&kind!=='password')el.oncompositionupdate=e=>send(18,key,'preedit '+e.data)
    el.oninput=e=>{if(!e.isComposing&&!el.composing) changed(el,key)}
    el.onkeydown=e=>{
      if(!e.isComposing&&e.key==='Enter'&&tag==='input'){
        e.preventDefault();e.stopPropagation();send(2,key,el.value)
      }
    }
  }
  if(tag==='label'){
    const box=document.createElement('input')
    box.type=kind==='radio'?'radio':'checkbox'
    box.onchange=()=>send(1,key,box.checked?'1':'0')
    el.append(box,document.createTextNode(''))
  }

  if(kind==='scroll') el.onscroll=()=>{
    if(el.virtual)send(6,key,Math.round(el.scrollTop*el.logicalScale))
  }
  if(n.style.modal) el.onclick=e=>{
    if(e.target===el&&!['1','3'].includes(el.dataset.dismiss))send(7,key,'backdrop')
  }
  if(n.style.pointer)pointer(el,key)
  return el
}
// Only skip patches to passive leaves. Form controls can have live platform
// state that diverges from the model while the user is editing them.
function patch(el,n) {
  if(['label','caption','canvas','type','title','divider','space','icon','image'].includes(n.kind)){
    const key=JSON.stringify(n)
    const environment=state.theme+'|'+devicePixelRatio+'|'+reduced()
    if(el.lastNode===key && el.environment===environment)return
    update(el,n)
    el.lastNode=key
    el.environment=environment
  }else update(el,n)
}
function update(el,n) {
  const {style:s,kind,title,value}=n
  const text=s.label||title||n.key
  el.setAttribute('aria-label',text)
  if(s.counter)el.setAttribute('role','img')
  if(s.within){
    el.style.setProperty('--within', color(s.within))
    el.dataset.within='1'
  }else delete el.dataset.within
  for (let i=0;i<4;i++){
    const paint=s['paint'+i]
    el.toggleAttribute('data-paint'+i,!!paint)
    if(!paint)continue
    const [ink,fill,edge,opacity]=paint.split(' ')
    el.style.setProperty('--ink'+i,color(ink))
    el.style.setProperty('--fill'+i,color(fill))
    el.style.setProperty('--edge'+i,color(edge))
    el.style.setProperty('--opacity'+i,opacity)
  }
  if(s.roll && !reduced() && el.textContent && el.textContent!==title)
    el.animate([{transform:'translateY(-42%)',opacity:0},{transform:'none',opacity:1}],{duration:180,easing:'ease-out'})
  if(s.modal){el.setAttribute('role','dialog');el.setAttribute('aria-modal','true')}
  el.title=n.tip
  el.dataset.dismiss=s.dismiss||''
  el.dataset.buttons=s.buttons||''
  el.dataset.chords=s.keys||''
  el.dataset.bubble=s.bubble||''
  el.dataset.repeat=s.repeat||''
  if(s.decorative)el.setAttribute('aria-hidden','true')
  if(s.locale)el.lang=s.locale
  if(s.level){el.setAttribute('role','heading');el.setAttribute('aria-level',s.level)}
  if(s.selected)el.setAttribute('aria-pressed',String(s.selected==='1'))
  if(s.expanded)el.setAttribute('aria-expanded',String(s.expanded==='1'))
  if(s.order)el.tabIndex=Number(s.order)
  if(s.pass)el.style.pointerEvents='none'
  if(s.pointer)el.style.cursor=s.pointer==='resize'?'ew-resize':s.pointer==='crosshair'?'crosshair':'pointer'
  if(s.fade)el.style.maskImage='linear-gradient(transparent,black '+s.fade+'px)'
  if(s.bounce)el.style.overscrollBehavior=s.bounce==='1'?'auto':'none'
  if(s.plain)el.dataset.plain='1'
  el.toggleAttribute('data-reading',!!s.reading)
  if(s.duration)el.style.setProperty('--duration',s.duration+'ms')
  if(s.compact)el.dataset.compact=s.compact
  if(s.thumb)el.dataset.thumb=s.thumb
  const align=({left:'start',center:'center',right:'end'})[s.text]||''
  const fill=color(n.fill)||({primary:'#126856',divider:'#8998a5',action:'transparent'})[kind]||''
  Object.assign(el.style,{left:px(n.x),top:px(n.y),width:px(n.w),height:px(n.h),
    backgroundColor:fill,backgroundImage:s.from&&s.to?'linear-gradient('+color(s.from)+','+color(s.to)+')':kind==='search'?searchImage:'',
    color:color(n.tint)||(kind==='primary'?'white':''),
    border:s.border?'1px solid '+color(s.border):(kind==='action'||s.click)?'none':'',
    cornerShape:s.curve==='continuous'?'squircle':'',
    borderRadius:s.curve==='capsule'?'999px':s.corners?s.corners.split(' ').map(px).join(' '):s.radius!=null?px(s.radius):n.fill?'14px':'',justifyContent:['choice','select','menu'].includes(kind)?'space-between':align,
    paddingInline:s.flush?'2px':'',
    overflow:kind==='scroll'?'auto':'hidden',fontSize:s.points?px(s.points):kind==='title'?px(value):kind==='caption'?'12px':'',
    lineHeight:+s.pitch?px(s.pitch):'',letterSpacing:s.tracking?px(s.tracking):'',
    direction:['','ltr','rtl'][+s.bidi]||'',fontVariantLigatures:s.ligatures==='0'?'none':'',
    fontVariantNumeric:s.face==='digits'?'tabular-nums':'',
    fontFamily:s.face==='mono'?'monospace':s.face?.startsWith('family:')?s.face.slice(7):'',
    fontWeight:s.face==='bold'||kind==='title'?700:s.face==='medium'?500:'',
    whiteSpace:s.lines?'normal':'nowrap',boxShadow:s.glow?'0 0 '+px(s.blur)+' '+color(s.glow):s.shadow?'0 12px 40px #0002':'',opacity:s.opacity||'',
    transformOrigin:s.pivotX?100*s.pivotX+'% '+100*s.pivotY+'%':'',
    transform:s.matrix?'matrix('+s.matrix+')':s.scale?'scale('+s.scale+') rotate('+s.angle+'rad)':'',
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
      if(kind==='slider'){
        el.min=s.min||0;el.max=s.max||100;el.step=s.step||1
        el.dataset.floor=s.floor||'';el.dataset.ceiling=s.ceiling||''
        if(s.thumb==='low'){
          const span=Number(el.max)-Number(el.min)
          el.style.setProperty('--left',100*(Number(value)-Number(el.min))/span+'%')
          el.style.setProperty('--right',100*(Number(s.ceiling)-Number(el.min))/span+'%')
        }
      }
      el.dataset.limit=s.limit||''
      el.placeholder=title
      if(!el.composing&&kind!=='password'&&el.value!==value&&!edits.has(n.key))el.value=value
      // The final read-only article scrolls with the rest of the page.
      if(s.reading && n.disabled && el.parentElement.dataset.kind==='scroll'){
        el.style.height=px(Math.max(n.h,el.scrollHeight))
      }
      break
    case 'LABEL':
      el.toggleAttribute('data-empty',!title)
      el.firstChild.checked=value==='1';el.firstChild.indeterminate=value==='-1'
      el.firstChild.disabled=!!n.disabled;el.firstChild.setAttribute('aria-label',text)
      el.lastChild.nodeValue=kind==='toggle'?'':title
      if(kind==='toggle')el.firstChild.setAttribute('role','switch')
      break
    case 'METER':case 'PROGRESS':
      el.max=100;if(kind!=='spinner') el.value=value
      break
    case 'IMG':
      el.alt=text
      el.style.objectFit='contain'
      if(/^data:image\/(png|svg\+xml);base64,/.test(value)){
        if(el.getAttribute('src')!==value)el.src=value
      }else el.removeAttribute('src')
      break
    case 'CANVAS':draw(el,n);break
    case 'DIV':
      if(s.pulse)el.dataset.pulse=s.pulse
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
          if(face.startsWith('icon/')){
            span.setAttribute('aria-label',span.textContent)
            span.setAttribute('role','img')
            span.replaceChildren(icon(face.slice(5),Number(s.points)||14))
          }
          at+=Number(length)
          el.append(span)
        }
      } else if(['type','label','caption','title'].includes(kind)){
        // A bare flex text node clips both ends of tall paragraphs and
        // cannot show a tail ellipsis for a single-line title.
        const first=el.firstElementChild
        const span=first?.hasAttribute('data-caption')?first:document.createElement('span')
        span.textContent=title
        span.style.cssText='min-width:0;overflow:hidden;text-overflow:ellipsis'
        if(s.lines){
          span.style.overflowWrap='anywhere'
          span.style.alignSelf='safe center'
          if(+s.lines>0)Object.assign(span.style,{display:'-webkit-box',webkitBoxOrient:'vertical',webkitLineClamp:s.lines})
        }
        if(!span.parentElement){span.dataset.caption='';el.style.display='';el.replaceChildren(span)}
      }
      break
  }
}
// Only keep a beforeunload handler while the application has unsaved edits.
// Clean views remain eligible for browser back/forward caching.
function warnUnsaved(e) {
  e.preventDefault()
  e.returnValue=true
}
function render(next) {
  const before = new Map()
  if(!reduced())for(const el of views.values()){
    if(el.dataset.shared)before.set(el.dataset.shared,el.getBoundingClientRect())
  }
  state=next
  if(state.nodes.some(n=>n.style.unsaved==='1'))addEventListener('beforeunload',warnUnsaved)
  else removeEventListener('beforeunload',warnUnsaved)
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
    if(n.kind==='scroll'){
      el.virtual=n.value==='virtual'
      el.logicalScale=el.virtual&&n.extent>8000000?(n.extent-n.h)/(8000000-n.h):1
      el.style.overflowAnchor=el.virtual?'none':''
    }
    if(parent.logicalScale>1){
      // Keep visible controls at their original sizes. Only the unused
      // spacer range is compressed to fit browser layout coordinate limits.
      const offset=parent.scrollTop
      const start=n.y-Math.round(offset*parent.logicalScale)+offset
      const y=Math.min(8000000,Math.max(0,start))
      patch(el,{...n,y,h:Math.max(0,Math.min(start+n.h,8000000)-y)})
    }else patch(el,n)
    if((el.dataset.shared||'')!==(n.style.shared||''))el.dataset.shared=n.style.shared||''
    const old=before.get(n.style.shared)
    if(old && n.style.animate){
      const box=el.getBoundingClientRect()
      if(box.width && box.height && (old.left!==box.left || old.top!==box.top || old.width!==box.width || old.height!==box.height)){
        const x=old.left-box.left+(old.width-box.width)/2
        const y=old.top-box.top+(old.height-box.height)/2
        el.animate([{transform:'translate('+x+'px,'+y+'px) scale('+old.width/box.width+','+old.height/box.height+')'},
          {transform:'none'}],{duration:Number(n.style.animate),easing:'ease-out'})
      }
    }
  }
  for(const [key,el] of views)if(!keep.has(key)){el.remove();views.delete(key)}
  if(modal||prior)for(const el of views.values()){
    const inert=!!modal&&!el.contains(modal)&&!modal.contains(el)
    if(el.inert!==inert)el.inert=inert
  }
  if(modal!==prior)dismiss(false)
  if(modal&&!prior){returnFocus=focused;modal.querySelector('input,button,select')?.focus()}
  if(!modal&&prior)returnFocus?.focus()
  for(const [op,key,value] of state.effects){
    if(op==='focus'||op==='axFocus'){const target=views.get(key);if(target){if(op==='axFocus')target.tabIndex=-1;target.focus()}}
    if(op==='announce')news.textContent=value
    if(op==='fullscreen')root.requestFullscreen().catch(()=>{})
    if(op==='scroll')views.get(key)?.scrollTo(0,+value/(views.get(key).logicalScale||1))
    if(['cancel','frame','after'].includes(op)) {
      clearTimeout(timers.get(key))
      if(op==='after')timers.set(key,setTimeout(()=>send(3,key),+value))
      if(op==='frame')timers.set(key,setInterval(()=>send(16,key,Math.round(performance.now())),1000/Math.max(1,Math.min(+value,120))))
    }
  }
}
function intercept(e) {
  if(e.isComposing||e.defaultPrevented)return
  let chord=e.key.toLowerCase().replace(/^arrow/,'').replace(/^enter$/,'return').replace(/^ $/,'space')
  if(e.shiftKey)chord='shift+'+chord
  if(e.altKey)chord='alt+'+chord
  if(e.ctrlKey)chord='ctrl+'+chord
  if(e.metaKey)chord='cmd+'+chord
  if(e.type==='keyup')chord='release+'+chord
  for(let el=e.target;el&&el!==root;el=el.parentElement){
    if(!el.dataset?.chords?.split(' ').includes(chord))continue
    if(!e.repeat||el.dataset.repeat!=='0')send(13,el.dataset.key,chord)
    if(el.dataset.bubble!=='1'){e.preventDefault();e.stopPropagation();return}
  }
}
document.addEventListener('keydown',intercept,true)
document.addEventListener('keyup',intercept,true)
document.addEventListener('keydown',e=>{
  if(e.isComposing||e.defaultPrevented)return
  if(e.key==='Enter'&&['BUTTON','TEXTAREA'].includes(e.target.tagName))return
  const k=e.key.toLowerCase(), ctrl=e.metaKey||e.ctrlKey
  if(k==='escape'&&modal){e.preventDefault();if(!['2','3'].includes(modal.dataset.dismiss))send(7,modal.dataset.key,'escape');return}
  if(k==='tab'&&modal){
    const focusable=[...modal.querySelectorAll('button:enabled,input:enabled,select:enabled,textarea:enabled')].filter(el=>el.tabIndex>=0)
    if(focusable.length){e.preventDefault();const i=focusable.indexOf(document.activeElement)
      focusable[(i+focusable.length+(e.shiftKey?-1:1))%focusable.length].focus()}
    return
  }
  const chord=ctrl?k:k==='escape'?'escape':k==='enter'?'return':'key+'+k.replace('arrow','')
  if(!state)return
  const inScope=n=>n.shortcut===chord&&(!modal||modal.contains(views.get(n.key)))
  const match=state.nodes.find(n=>!n.disabled&&inScope(n))
  if(match){e.preventDefault();send(0,match.key)}
  // A disabled editor shortcut must not fall through to the browser's Save Page.
  else if(ctrl&&modal&&state.nodes.some(inScope))e.preventDefault()
  else if(state.bindings[chord]&&!modal){e.preventDefault();send(13,state.bindings[chord])}
})
if(document.querySelector('meta[name=vela-wasm]'))local=await (await import('./model.js')).standalone(send)
render(local?local.initial:await (await fetch('state')).json())
let resizing
addEventListener('resize',()=>{cancelAnimationFrame(resizing);resizing=requestAnimationFrame(()=>send(4))})
send(4)
