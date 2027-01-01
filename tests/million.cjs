const {spawn} = require('node:child_process')
const path = require('node:path')
const {once} = require('node:events')
const assert = require('node:assert/strict')
const {chromium, webkit} = require('playwright')
const pkg = path.resolve(__dirname, '..')

async function test(engine) {
  const child = spawn(path.join(pkg,'ui'), ['web',path.join(pkg,'desktop/million.vel')], {stdio:['ignore','pipe','inherit']})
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
    const rows = page.locator('[data-key="rows"]')
    const first = page.locator('[data-key="row.0"]')
    const last = page.locator('[data-key="row.999999"]')
    await first.waitFor()
    await rows.evaluate(el => {el.scrollTop = el.scrollHeight})
    await last.waitFor()
    const box = await last.boundingBox()
    assert.equal(box.y + box.height, 600)
    assert.equal(box.height, 24)
    assert.ok(await rows.locator('[data-key]').count() < 32)
    await rows.evaluate(el => {el.scrollTop = 0})
    await first.waitFor()
    assert.equal((await first.boundingBox()).y, 0)
    assert.deepEqual(errors,[])
    console.log(engine.name(), 'million-row round trip passed')
  } finally {
    if(browser) await browser.close()
    child.kill('SIGINT')
  }
}
(async () => {for (const engine of [chromium,webkit]) await test(engine)})().catch(err=>{
  console.error(err)
  process.exitCode = 1
})
