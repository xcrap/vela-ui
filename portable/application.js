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
// The module is already available when the page goes offline. Instantiate
// it in a separate worker with a private stack and no access to the DOM.
function executeTask(){
  self.onmessage=async({data:{module,value}})=>{
    try{
      let output=''
      const wasi={
        fd_close:()=>8,fd_seek:()=>70,fd_fdstat_get:()=>8,
        proc_exit(){throw Error('worker exited')},
        fd_write(fd,ptr,n,written){
          const view=new DataView(exports.memory.buffer)
          let total=0
          for(let i=0;i<n;i++){
            const start=view.getUint32(ptr+i*8,true),length=view.getUint32(ptr+i*8+4,true)
            if(fd!==1||length+output.length>(value.startsWith('t')?8194:64))throw Error('unexpected worker output')
            output+=new TextDecoder().decode(new Uint8Array(view.buffer,start,length))
            total+=length
          }
          view.setUint32(written,total,true)
          return 0
        }
      }
      const {exports}=await WebAssembly.instantiate(module,{wasi_snapshot_preview1:wasi})
      exports._initialize()
      if(!exports.resume_app()||output!=='@vela 7:service11:task.input\n0:\n')throw Error('missing worker handshake')
      output=''
      const input=new TextEncoder().encode('1'+value)
      const address=exports.provide_input(input.length)
      new Uint8Array(exports.memory.buffer,address,input.length).set(input)
      const valid=value.startsWith('t')?/^t(?:[a-f0-9]{2}){0,4096}\n$/:/^\d{1,19}\n$/
      if(exports.resume_app()||!valid.test(output))throw Error('invalid worker result')
      self.postMessage(output.trim())
    }catch{self.postMessage('failed')}
  }
}

function workers(send,module){
  const active=new Map()
  let registered=false
  function cancel(key){
    const worker=active.get(key)
    active.delete(key)
    worker?.terminate()
  }
  function stop(){
    for(const key of active.keys())cancel(key)
  }
  function service(command,value){
    const split=command.indexOf('\n'),op=command.slice(0,split),key=command.slice(split+1)
    if(op==='task.input'){registered=true;return '1'}
    const enabled=registered && typeof Worker==='function' && typeof send==='function'
    if(op==='capabilities')return '1stream controls replay'+(enabled?' tasks':'')
    if(!enabled)return '0Service unavailable in standalone WebAssembly'
    if(op==='task.cancel'){cancel(key);return '1'}
    if(op!=='task.start')return '0Service unavailable in standalone WebAssembly'
    if(!key.startsWith('ui.task.')||active.has(key)||active.size>=8||!/^(?:\d{1,19}|t(?:[a-f0-9]{2}){0,4096})$/.test(value))
      return '0Invalid task or worker limit reached'
    const source=new Blob(['('+executeTask.toString()+')()'],{type:'text/javascript'})
    const url=URL.createObjectURL(source)
    try{
      const worker=new Worker(url)
      active.set(key,worker)
      function finish(result){
        if(active.get(key)!==worker)return
        cancel(key)
        send(18,key,result)
      }
      worker.onmessage=e=>finish(e.data)
      worker.onerror=e=>{e.preventDefault();finish('failed')}
      worker.postMessage({module,value})
      return '1'
    }catch{
      cancel(key)
      return '0Worker unavailable'
    }finally{URL.revokeObjectURL(url)}
  }
  return {service,stop}
}

export async function standalone(send){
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
  const module=await WebAssembly.compile(bytes)
  const {exports}=await WebAssembly.instantiate(module,{wasi_snapshot_preview1:wasi})
  const tasks=workers(send,module)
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
            reply=tasks.service(key,value)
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
      if(!waiting){tasks.stop();state.closed=true;return state}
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
