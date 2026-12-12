import { createHash, randomUUID } from 'node:crypto'
import { mkdir, readFile, readdir, rename, rm, stat, writeFile } from 'node:fs/promises'
import { join } from 'node:path'

export const day = 86_400_000

// 仅管理本目录里的哈希文件。缓存损坏、目录不可写都不应阻止在线加载。
export class DiskCache {
  private directory: string
  private maxBytes: number
  private writes = 0
  private pruning = false

  constructor(directory: string, maxBytes: number) {
    this.directory = directory
    this.maxBytes = maxBytes
  }

  private path(key: string) {
    return join(this.directory, createHash('sha256').update(key).digest('hex'))
  }

  async read(key: string, ttl: number, limit: number) {
    if (ttl <= 0) return
    try {
      const file = this.path(key)
      const info = await stat(file)
      if (info.size > limit || Date.now() - info.mtimeMs >= ttl) return
      return await readFile(file)
    } catch { return }
  }

  async write(key: string, data: string | Buffer) {
    if (!data.length || Buffer.byteLength(data) > this.maxBytes) return
    const file = this.path(key)
    const temp = file + '.' + randomUUID() + '.tmp'
    try {
      await mkdir(this.directory, { recursive: true })
      await writeFile(temp, data)
      await rename(temp, file)
      if (this.writes++ % 16 === 0) void this.prune()
    } catch {
      await rm(temp, { force: true }).catch(() => {})
    }
  }

  private async prune() {
    if (this.pruning) return
    this.pruning = true
    try {
      const names = await readdir(this.directory)
      const files = await Promise.all(names.filter(name => /^[a-f0-9]{64}$/.test(name)).map(async name => {
        const path = join(this.directory, name)
        const { size, mtimeMs } = await stat(path)
        return { path, size, mtimeMs }
      }))
      let total = 0
      for (const file of files.sort((a, b) => b.mtimeMs - a.mtimeMs)) {
        total += file.size
        if (total > this.maxBytes) await rm(file.path, { force: true })
      }
    } catch { /* 下次写入时继续清理。 */ }
    finally { this.pruning = false }
  }
}
