// Paths share a 24-point view box and an optical stroke weight. Text labels
// live outside the icon, so the button can shrink without distorting it.
// Keep this literal valid JSON. The Qt host reads it without executing JS.
const paths = {
  "info.circle": "M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0M12 11v5m0-9v.5",
  "checkmark.circle": "M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0m-13 0 3 3 5-6",
  "exclamationmark.triangle": "M12 3 22 21H2ZM12 10v4m0 3v.2",
  "xmark.circle": "M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0M9 9l6 6M9 15l6-6",
  "plus": "M5 12h14 M12 5v14",
  "xmark": "M6 6l12 12M18 6 6 18",
  "chevron.left": "m14.5 6-6 6 6 6",
  "chevron.right": "m9.5 6 6 6-6 6",
  "chevron.down": "m6 9 6 6 6-6",
  "chevron.up.chevron.down": "m8 9 4-4 4 4m-8 6 4 4 4-4",
  "rectangle.split.3x1": "M5 4.5h14a2 2 0 0 1 2 2v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-11a2 2 0 0 1 2-2ZM9 5v14m6-14v14",
  "square.grid.2x2": "M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h6v6h-6z",
  "doc.text": "M6 3h8l5 5v11q0 2-2 2H6q-2 0-2-2V5q0-2 2-2Zm7 0v6h6M8 13h7M8 17h5",
  "archivebox": "M4 4h16q1 0 1 1v3H3V5q0-1 1-1ZM5 8v10q0 2 2 2h10q2 0 2-2V8M10 12h4",
  "arrow.uturn.backward": "m9 4-6 6 6 6M3 10h11a6 6 0 0 1 6 6v4",
  "magnifyingglass": "M16.5 10a6.5 6.5 0 1 1-13 0 6.5 6.5 0 1 1 13 0Zm-1.6 4.9 5.6 5.6",
  "clock": "M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0ZM12 7v5l3 2",
  "pencil": "m4 16 12-12q1.5-1.5 3 0l1 1q1.5 1.5 0 3L8 20l-5 1zM14 6l4 4",
  "bookmark.fill": "M6 21V5q0-2 2-2h8q2 0 2 2v16l-6-4z",
  "command": "M9 9H6a3 3 0 1 1 3-3v12a3 3 0 1 1-3-3h12a3 3 0 1 1-3 3V6a3 3 0 1 1 3 3z",
  "gearshape": "M9.5 4 10 2h4l.5 2 2 1.2 2.2-.5 2 3.4-1.5 1.8v4.2l1.5 1.8-2 3.4-2.2-.5-2 1.2-.5 2h-4l-.5-2-2-1.2-2.2.5-2-3.4 1.5-1.8V10L3.3 8l2-3.4 2.2.5ZM15.5 12a3.5 3.5 0 1 1-7 0 3.5 3.5 0 1 1 7 0Z",
  "checkmark": "m5 12 4.5 4.5L19 7",
  "check": "m5 12 4.5 4.5L19 7",
  "filter": "M3 7h9m4 0h5M3 17h4m4 0h10M12 5v4m-5 6v4",
  "line.3.horizontal": "M3 6h18M3 12h18M3 18h18",
  "arrow.up.arrow.down": "M8 20V4m-4 4 4-4 4 4m4-4v16m-4-4 4 4 4-4",
  "arrow.up": "M12 20V4m-6 6 6-6 6 6",
  "arrow.down": "M12 4v16m-6-6 6 6 6-6"
}
export function icon(name, size=17) {
  if(!Object.hasOwn(paths,name))return document.createTextNode('')
  const svg=document.createElementNS('http://www.w3.org/2000/svg','svg')
  const path=document.createElementNS(svg.namespaceURI,'path')
  const attrs={viewBox:'0 0 24 24',width:size,height:size,fill:'none',stroke:'currentColor',
    'stroke-width':1.75,'stroke-linecap':'round','stroke-linejoin':'round','aria-hidden':'true'}
  for(const [k,v] of Object.entries(attrs))svg.setAttribute(k,v)
  path.setAttribute('d',paths[name])
  svg.append(path)
  return svg
}
export function action(el,n) {
  const caption=document.createElement('span')
  caption.textContent=n.title
  el.replaceChildren()
  if(n.value&&!n.style.trailing)el.append(icon(n.value))
  if(n.style.text!=='hidden')el.append(caption)
  if(n.style.trailing){
    el.style.justifyContent='space-between'
    el.append(icon(n.value,14))
  }
  if(n.style.sort)el.append(icon(n.style.sort,14))
}

let popup, anchor
export function dismiss(restore=true) {
  if(!popup)return
  popup.remove()
  anchor.setAttribute('aria-expanded','false')
  if(restore)anchor.focus({preventScroll:true})
  anchor=popup=null
}
addEventListener('pointerdown',e=>{
  if(popup&&!popup.contains(e.target)&&!anchor.contains(e.target))dismiss(false)
},true)
addEventListener('resize',()=>dismiss(false))
addEventListener('scroll',e=>{if(popup&&!popup.contains(e.target))dismiss(false)},true)

// Keep the menu in the top layer so scroll view clipping never cuts it off.
function open(el,n,items,selected,send) {
  if(anchor===el){dismiss();return}
  dismiss(false)
  anchor=el
  el.setAttribute('aria-expanded','true')
  popup=document.createElement('div')
  popup.className='options'
  popup.setAttribute('role','listbox')
  popup.setAttribute('aria-label',el.getAttribute('aria-label'))
  document.body.append(popup)
  items.forEach((value,i)=>{
    const row=document.createElement('button')
    row.type='button'
    row.setAttribute('role','option')
    row.disabled=n.style.disabledItems?.[i]==='1'
    row.setAttribute('aria-selected',String(selected===i))
    row.textContent=value
    if(i===selected)row.append(icon('check',16))
    row.onclick=()=>{dismiss();send(n.kind==='menu'?8:1,n.key,i)}
    popup.append(row)
  })
  const rect=el.getBoundingClientRect()
  popup.style.minWidth= Math.max(rect.width,174)+'px'
  const {width,height}=popup.getBoundingClientRect()
  popup.style.left=Math.max(8,Math.min(innerWidth-width-8,rect.right-width))+'px'
  const y=rect.bottom+6+height<=innerHeight?rect.bottom+6:rect.top-height-6
  popup.style.top=Math.max(6,y)+'px'
  let pos=Math.max(0,selected),prefix='',stamp=0
  const activate=(idx,direction=1)=>{
    pos=(idx+items.length)%items.length
    let tries=0
    while(popup.children[pos].disabled){
      if(++tries===items.length){dismiss();return}
      pos=(pos+direction+items.length)%items.length
    }
    popup.children[pos].focus({preventScroll:true})
    popup.children[pos].scrollIntoView({block:'nearest'})
  }
  activate(pos)
  if(!popup)return
  popup.onkeydown=e=>{
    e.stopPropagation()
    if(e.key==='Tab'){dismiss();return}
    if(['Enter',' '].includes(e.key))return
    e.preventDefault()
    if(e.key==='Escape')dismiss()
    else if(e.key==='ArrowDown')activate(pos+1)
    else if(e.key==='ArrowUp')activate(pos-1,-1)
    else if(e.key==='Home')activate(0)
    else if(e.key==='End')activate(items.length-1,-1)
    else if(e.key.length===1){
      prefix=(performance.now()-stamp<600?prefix:'')+e.key.toLowerCase()
      stamp=performance.now()
      const idx=items.findIndex((v,i)=>!popup.children[i].disabled&&v.toLowerCase().startsWith(prefix))
      if(idx>=0)activate(idx)
    }
  }
}
export function choice(el,n,send) {
  const items=(n.kind==='menu'?n.value:n.title).split('\n')
  const selected=n.kind==='menu'?-1:Number(n.value)
  const label=items[selected]??n.title
  el.setAttribute('aria-label',n.style.label?n.style.label+', '+label:label)
  el.setAttribute('aria-haspopup','listbox')
  el.setAttribute('aria-expanded',String(anchor===el))
  const caption=document.createElement('span')
  caption.textContent=label
  el.replaceChildren(caption,icon('chevron.down',16))
  el.onclick=()=>open(el,n,items,selected,send)
  el.onkeydown=e=>{
    if(['ArrowDown','ArrowUp','Enter',' '].includes(e.key)){
      e.preventDefault();e.stopPropagation();open(el,n,items,selected,send)
    }
  }
}
// Keep focus on the same DOM button as Vela confirms each selection.
export function segments(el,n,send) {
  const values=n.title.split('\n'), index=Number(n.value)
  el.style.setProperty('--count',values.length)
  el.style.setProperty('--selection',index)
  el.setAttribute('role','radiogroup')
  while(el.childElementCount>values.length)el.lastElementChild.remove()
  values.forEach((value,i)=>{
    const part=el.children[i]||el.appendChild(document.createElement('button'))
    part.type='button'
    part.setAttribute('role','radio')
    part.setAttribute('aria-checked',String(i===index))
    part.tabIndex=i===index?0:-1
    if(part.textContent!==value)part.textContent=value
    part.disabled=!!n.disabled
    part.onclick=()=>send(1,n.key,i)
    part.onkeydown=e=>{
      const delta={ArrowLeft:-1,ArrowRight:1,ArrowUp:-1,ArrowDown:1}[e.key]
      if(!delta)return
      e.preventDefault()
      const next=(i+values.length+delta)%values.length
      el.children[next].focus()
      send(1,n.key,next)
    }
  })
}
