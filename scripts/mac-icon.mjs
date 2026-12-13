// Keep the original PNG pixels in the two matching ICNS slots (256 and 128@2x).
import { mkdir, readFile, writeFile } from 'node:fs/promises'

function chunk(type, data) {
  const header = Buffer.alloc(8)
  header.write(type, 0, 'ascii')
  header.writeUInt32BE(data.length + 8, 4)
  return Buffer.concat([header, data])
}

const icon = await readFile('docs/icon.png')
if (icon.readUInt32BE(16) !== 256 || icon.readUInt32BE(20) !== 256) {
  throw new Error('Expected a 256px PNG for the ic08 and ic13 icon slots')
}
await mkdir('out/icons', { recursive: true })
await writeFile('out/icons/mac.icns', chunk('icns', Buffer.concat([chunk('ic08', icon), chunk('ic13', icon)])))
