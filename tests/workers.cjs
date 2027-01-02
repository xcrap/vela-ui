// Pass the output directory from "ui wasm desktop/tasks_test.vel -o DIR".
const {chromium, webkit} = require('playwright')
const assert = require('node:assert/strict')
const http = require('node:http')
const fs = require('node:fs')
const path = require('node:path')
const {once} = require('node:events')
const files = {'/':'index.html','/view.js':'view.js','/controls.js':'controls.js','/model.js':'model.js','/model.wasm':'model.wasm'}
const types = {'.html':'text/html','.js':'text/javascript','.wasm':'application/wasm'}
const server = http.createServer((request,response)=>{
  const file = files[request.url]
  if (!file) return response.writeHead(404).end()
  const data = fs.readFileSync(path.join(process.argv[2],file))
  response.writeHead(200,{'Content-Type':types[path.extname(file)]})
  response.end(data)
})
async function run(){
  server.listen(0,'127.0.0.1')
  await once(server,'listening')
  try {
    for(const engine of [chromium,webkit]){
      const browser=await engine.launch()
      try {
        const page=await browser.newPage()
        const errors=[]
        page.on('pageerror',e=>errors.push(e.message))
        page.on('console',m=>{ if(m.type()==='error')errors.push(m.text()) })
        const download=page.waitForResponse(r=>r.url().endsWith('/model.wasm'))
        await page.goto('http://127.0.0.1:'+server.address().port)
        await (await download).finished()
        await page.context().setOffline(true)
        try{
          await page.locator('[data-key="result"]',{hasText:process.argv[3]==='text'?'Reviewed São Jorge שלום 🌊':'4999950000'}).waitFor({timeout:15000})
        } catch(e) {throw Error(errors.join('\n')+'\n'+await page.locator('body').innerText()+'\n'+e.message)}
        assert.deepEqual(errors,[])
        console.log(engine.name(),'Web Worker cancellation and completion passed')
      } finally {await browser.close()}
    }
  } finally {server.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1})
