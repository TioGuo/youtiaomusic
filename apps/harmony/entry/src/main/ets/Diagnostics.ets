import { hilog } from '@kit.PerformanceAnalysisKit'

const LOG_DOMAIN = 0x494D
const LOG_TAG = 'YoutiaoMusic'
const MAX_ENTRIES = 200

export interface DiagnosticEntry {
  at: number
  scope: string
  message: string
  detail: string
}

function formatDetail(error?: Object | null): string {
  if (error === undefined || error === null) return ''
  if (error instanceof Error) {
    return error.message || error.name || 'Error'
  }
  if (typeof error === 'string') return error
  try {
    return JSON.stringify(error) ?? ''
  } catch {
    return String(error)
  }
}

class HarmonyDiagnostics {
  private entries: DiagnosticEntry[] = []

  record(scope: string, message: string, error?: Object | null): void {
    const detail = formatDetail(error)
    this.entries.push({
      at: Date.now(),
      scope: scope,
      message: message,
      detail: detail
    })
    if (this.entries.length > MAX_ENTRIES) {
      this.entries.splice(0, this.entries.length - MAX_ENTRIES)
    }
    if (detail.length > 0) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, '[%{public}s] %{public}s: %{private}s', scope, message, detail)
    } else {
      hilog.warn(LOG_DOMAIN, LOG_TAG, '[%{public}s] %{public}s', scope, message)
    }
  }

  list(): DiagnosticEntry[] {
    return this.entries.slice()
  }

  clear(): void {
    this.entries = []
  }
}

export const diagnostics = new HarmonyDiagnostics()
