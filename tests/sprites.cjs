const {spawn} = require('node:child_process')
const path = require('node:path')
const {once} = require('node:events')
const assert = require('node:assert/strict')
const {chromium, webkit} = require('playwright')
const pkg = path.resolve(__dirname, '..')

async function test(engine) {
  const child = spawn(path.join(pkg,'ui'), ['web',path.join(pkg,'desktop/sprites.vel')], {stdio:['ignore','pipe','inherit']})
  let browser
  try {
    const url = await Promise.race([
      once(child.stdout, 'data').then(([data]) => data.toString().trim()),
      once(child,'exit').then(() => { throw Error('Vela exited before opening a session') })
    ])
    browser = await engine.launch()
    const page = await browser.newPage({viewport:{width:480,height:600}})
    const errors = []
    page.on('pageerror', e => errors.push(e.message))
    await page.goto(url)
    page.setDefaultTimeout(7500)
    for (const [key,label,ratio] of [['wide','Green banner',2],['tall','Orange flag',0.5]]) {
      const sprite = page.getByRole('img',{name:label})
      await sprite.waitFor()
      const dims = await sprite.evaluate(async img=>{
        await img.decode()
        return [img.naturalWidth/img.naturalHeight,img.width,img.height,getComputedStyle(img).objectFit]
      })
      assert.deepEqual(dims,[ratio,160,160,'contain'],key)
    }
    assert.deepEqual(errors,[])
    console.log(engine.name(), 'embedded PNG and SVG passed')
  } finally {
    if(browser) await browser.close()
    child.kill('SIGINT')
  }
}
(async () => {for (const engine of [chromium,webkit]) await test(engine)})().catch(err=>{
  console.error(err)
  process.exitCode = 1
})
