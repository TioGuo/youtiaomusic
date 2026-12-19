export interface DiagnosticEntry {
  at: string
  scope: string
  message: string
  detail?: string
}

export class DiagnosticLog {
  private readonly limit: number
  private readonly items: DiagnosticEntry[] = []

  constructor(limit = 200) {
    this.limit = Math.max(10, limit)
  }

  record(scope: string, message: string, error?: unknown): void {
    const detail = error instanceof Error
      ? `${error.name}: ${error.message}`
      : error !== undefined && error !== null
        ? String(error)
        : undefined
    this.items.push({ at: new Date().toISOString(), scope, message, detail })
    if (this.items.length > this.limit) {
      this.items.splice(0, this.items.length - this.limit)
    }
  }

  entries(): readonly DiagnosticEntry[] {
    return this.items
  }

  clear(): void {
    this.items.length = 0
  }

  exportText(): string {
    if (!this.items.length) return '暂无诊断记录'
    return this.items
      .map(entry => `[${entry.at}] [${entry.scope}] ${entry.message}${entry.detail ? ` — ${entry.detail}` : ''}`)
      .join('\n')
  }
}

export const diagnostics = new DiagnosticLog(200)
