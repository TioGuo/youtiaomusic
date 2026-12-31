import assert from 'node:assert/strict'
import { createRequire } from 'node:module'
import test from 'node:test'

// The provider eagerly loads its endpoints, including jsdom's CommonJS HTML parser.
test('the NetEase provider loads and generates a QR image offline', async () => {
  const require = createRequire(import.meta.url)
  const provider = require('@mf-creations/neteasecloudmusicapi')
  const result = await provider.login_qr_create({ key: 'offline-test', qrimg: true })
  assert.equal(result.body.code, 200)
  assert.match(result.body.data.qrimg, /^data:image\/png;base64,/)
})

test('the provider can parse documents and serialize HTML fragments with its resolved parse5', () => {
  const require = createRequire(import.meta.url)
  const fromProvider = createRequire(require.resolve('@mf-creations/neteasecloudmusicapi'))
  const { JSDOM } = fromProvider('jsdom')
  const dom = new JSDOM('<main><template>油条音乐</template></main>')
  try {
    const template = dom.window.document.querySelector('template')
    assert.equal(template.content.textContent, '油条音乐')
    template.innerHTML = '<b>甲 &amp; 乙</b>'
    assert.match(dom.serialize(), /<template><b>甲 &amp; 乙<\/b><\/template>/)
  } finally {
    dom.window.close()
  }
})

test('the desktop sync QR dependency is available directly', async () => {
  const require = createRequire(import.meta.url)
  const qr = require('qrcode') as { toDataURL: (value: string) => Promise<string> }
  const dataUrl = await qr.toDataURL('youtiaosync://join?url=ws%3A%2F%2F192.168.1.2%3A41826%2Fsync')
  assert.match(dataUrl, /^data:image\/png;base64,/)
})
