// 共享进行中的请求。过期或主动清除后，晚到的响应不能写回新条目。
export class MemoryCache<T> {
  private entries = new Map<string, { promise: Promise<T>; expires: number }>()

  private limit: number
  private ttl: number

  constructor(limit: number, ttl: number) {
    this.limit = limit
    this.ttl = ttl
  }

  get(key: string): Promise<T> | undefined {
    const cached = this.entries.get(key)
    this.entries.delete(key)
    if (cached && cached.expires > Date.now()) {
      this.entries.set(key, cached)
      return cached.promise
    }
  }

  load(key: string, fetchValue: () => Promise<T>): Promise<T> {
    const cached = this.get(key)
    if (cached) return cached
    const entry = { promise: fetchValue(), expires: Infinity }
    this.entries.set(key, entry)
    if (this.entries.size > this.limit) this.entries.delete(this.entries.keys().next().value!)
    const discard = () => {
      if (this.entries.get(key) === entry) this.entries.delete(key)
    }
    void entry.promise.then(value => {
      if (value == null) discard()
      else entry.expires = Date.now() + this.ttl
    }, discard)
    return entry.promise
  }

  clear() {
    this.entries.clear()
  }

  delete(key: string) {
    this.entries.delete(key)
  }
}
