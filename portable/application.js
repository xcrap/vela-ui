// The same byte-counted protocol as host.py. A suspending read returns to
// this loop without unwinding the application's Vela frames.
const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true})
const encoder=new TextEncoder()
const fields='kind key parent title value x y w h extent tint fill shortcut tip disabled style'.split(' ')
function reader(data){
  let at=0
  function bytes(n){
    if(n>data.length-at)throw Error('Short Vela frame')
    const result=data.subarray(at,at+n)
    at+=n
    return result
  }
  function field(){
    let size=0
    while(data[at]!==58){
      if(at>=data.length||data[at]<48||data[at]>57||size>1e8)throw Error('Invalid Vela field')
      size=size*10+data[at++]-48
    }
    at++
    return bytes(size)
  }
  return {bytes,field,text:()=>decoder.decode(field()),more:()=>at<data.length}
}
function scene(data){
  const buf=reader(data),nodes=[]
  while(buf.more()){
    const n={}
    for(const k of fields)n[k]=buf.text()
    for(const k of ['x','y','w','h','extent'])n[k]=Number(n[k])
    n.style=Object.fromEntries(n.style.split('\n').filter(Boolean).map(line=>{
      const i=line.indexOf('=')
      return [line.slice(0,i),line.slice(i+1)]
    }))
    nodes.push(n)
  }
  return nodes
}
export async function standalone(){
  const state={bindings:Object.create(null),nodes:[],version:0,theme:0,title:'',minimum:[1,1]}
  const prefs=new Map(),pending=[]
  let output=[],reduced=false,error=''
  const wasi={
    fd_close:()=>8,fd_seek:()=>70,fd_fdstat_get:()=>8,
    proc_exit(code){throw Error(error||'Vela exited with status '+code)},
    fd_write(fd,ptr,n,written){
      const view=new DataView(exports.memory.buffer)
      let total=0
      for(let i=0;i<n;i++){
        const start=view.getUint32(ptr+i*8,true),length=view.getUint32(ptr+i*8+4,true)
        const bytes=new Uint8Array(view.buffer,start,length)
        if(fd===1)output.push(bytes.slice())
        else error+=decoder.decode(bytes)
        total+=length
      }
      view.setUint32(written,total,true)
      return 0
    }
  }
  const bytes=await (await fetch('model.wasm')).arrayBuffer()
  const {instance:{exports}}=await WebAssembly.instantiate(bytes,{wasi_snapshot_preview1:wasi})
  exports._initialize()
  function advance(reply){
    state.effects=[]
    for(let i=0;i<4096;i++){
      if(reply!==undefined){
        const data=encoder.encode(String(reply))
        const address=exports.provide_input(data.length)
        new Uint8Array(exports.memory.buffer,address,data.length).set(data)
        reply=undefined
      }
      const waiting=exports.resume_app()
      const data=new Uint8Array(output.reduce((n,chunk)=>n+chunk.length,0))
      let offset=0
      for(const chunk of output){data.set(chunk,offset);offset+=chunk.length}
      output=[]
      const stream=reader(data)
      while(stream.more()){
        if(decoder.decode(stream.bytes(6))!=='@vela ')throw Error('Invalid UI output')
        const op=stream.text(),key=stream.text(),raw=stream.field()
        if(stream.bytes(1)[0]!==10)throw Error('Missing record terminator')
        if(op==='show'){state.nodes=scene(raw);continue}
        const value=decoder.decode(raw)
        switch(op){
          case 'open': {
            const [width,height]=value.split(' ').map(Number)
            Object.assign(state,{title:key,width,height,minimum:[width,height]})
            break
          }
          case 'service':
            reply=key==='capabilities\n'?'1stream controls replay':'0Service unavailable in standalone WebAssembly'
            break
          case 'minimum': state.minimum=[Number(key),Number(value)];break
          case 'width': case 'height':reply=state[op];break
          case 'clock':reply=Math.floor(performance.now());break
          case 'reduced':reply=reduced?1:0;break
          case 'save':prefs.set(key,value);break
          case 'load':reply=prefs.get(key)||'';break
          case 'theme':state.theme=Number(value);break
          case 'title':state.title=value;break
          case 'bind':state.bindings[key]=value;break
          case 'send':pending.push('18\n'+key+'\n'+value);break
          case 'quit':pending.push('5\n\n');break
          case 'wait':
            if(pending.length){reply=pending.shift();break}
            state.version++
            return state
          default:state.effects.push([op,key,value])
        }
      }
      if(!waiting){state.closed=true;return state}
      if(reply===undefined)throw Error('Unmatched Vela input request')
    }
    throw Error('Vela frame made too many requests')
  }
  return {initial:advance(),event(event){
    if(state.closed)return state
    const {action,key,value,width,height}=event
    if(key.includes('\n')||key.includes('\0')||value.includes('\0'))throw Error('Invalid event')
    if(action===4){
      state.width=Math.max(state.minimum[0],Math.min(4096,width))
      state.height=Math.max(state.minimum[1],Math.min(4096,height))
    }
    reduced=event.reduced
    return advance(action+'\n'+key+'\n'+value)
  }}
}
