// Use a disposable static server. The Vela process exits before opening a page.
const assert=require('node:assert/strict')
const {execFileSync}=require('node:child_process')
const fs=require('node:fs')
const os=require('node:os')
const path=require('node:path')
const {createServer}=require('node:http')
const {once}=require('node:events')
const {chromium,webkit}=require('playwright')
const pkg=path.resolve(__dirname,'..')

async function test(){
  const temp=fs.mkdtempSync(path.join(os.tmpdir(),'vela-'))
  const assets=path.join(temp,'counter')
  const server=createServer((req,res)=>{
    const file=req.url==='/'?'index.html':req.url.slice(1)
    if(!fs.readdirSync(assets).includes(file)){res.writeHead(404).end();return}
    const type={'.html':'text/html','.js':'text/javascript','.wasm':'application/wasm','.json':'application/json'}
    res.writeHead(200,{'Content-Type':type[path.extname(file)]})
    res.end(fs.readFileSync(path.join(assets,file)))
  })
  try{
    execFileSync(path.join(pkg,'ui'),['wasm',path.join(pkg,'desktop/webcounter.vel'),'--model',
      path.join(pkg,'desktop/countmodel.vel'),'-o',assets])
    server.listen(0,'127.0.0.1')
    await once(server,'listening')
    for(const engine of [chromium,webkit]){
      const browser=await engine.launch()
      try{
        const page=await browser.newPage()
        page.setDefaultTimeout(5000)
        const errors=[]
        page.on('pageerror',e=>errors.push(e.message))
        await page.goto('http://127.0.0.1:'+server.address().port)
        await page.getByText('Count 0').waitFor()
        await page.context().setOffline(true)
        const reset=page.getByRole('button',{name:'Reset'})
        assert.ok(await reset.isDisabled())
        await page.getByRole('button',{name:'Add one'}).click()
        await page.getByText('Count 1').waitFor()
        await page.getByRole('slider').press('ArrowRight')
        await page.getByText('Count 2').waitFor()
        await reset.click()
        await page.getByText('Count 0').waitFor()
        assert.deepEqual(errors,[])
        console.log(engine.name(),'offline WebAssembly passed')
      }finally{await browser.close()}
    }
  }finally{
    server.close()
    fs.rmSync(temp,{recursive:true,force:true})
  }
}
test().catch(error=>{console.error(error);process.exitCode=1})
