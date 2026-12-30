// No network after the initial static assets. Keep text in the browser so
// native IME and selection continue to work with the scalar Wasm target.
export async function standalone(){
  const [frame,module]=await Promise.all([
    fetch('scene.json').then(r=>r.json()),
    fetch('model.wasm').then(r=>r.arrayBuffer()).then(bytes=>WebAssembly.instantiate(bytes))
  ])
  const {start,update,read}=module.instance.exports
  if(!start||!update||!read)throw Error('Expected start, update and read exports')
  const byKey=new Map(frame.nodes.map(node=>[node.key,node]))
  const text=new Map()
  let state=start()
  function project(){
    const nodes=frame.nodes.map(node=>{
      const copy={...node}
      const get=i=>BigInt.asUintN(64,read(state,BigInt(node.style['read'+i])))
      if(text.has(node.key))copy.value=text.get(node.key)
      if(node.style.read0)copy.title=node.title.replaceAll('{value}',String(get(0)))
      if(node.style.read1)copy.value=String(get(1))
      if(node.style.read2)copy.disabled=get(2)?'1':''
      for(const [i,name] of ['x','y','w','h'].entries())
        if(node.style['read'+(i+3)])copy[name]=Number(get(i+3))
      return copy
    })
    const scene={...frame,nodes}
    frame.effects=[]
    return scene
  }
  return {
    initial:project(),
    event({action,key,value,width,height}){
      const node=byKey.get(key)
      if(node && ['field','search','editor'].includes(node.kind) && [1,2].includes(action))text.set(key,value)
      const scalar=action===4?BigInt(width)<<32n|BigInt(height):
        /^-?\d+$/.test(value)?BigInt(value):BigInt([...value].length)
      state=update(state,BigInt(action),BigInt(node?.style.event||0),scalar)
      return project()
    }
  }
}
