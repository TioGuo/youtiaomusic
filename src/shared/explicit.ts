/** NetEase's song `mark` bit for the explicit/dirty-version badge (🅴). */
export const EXPLICIT_MARK = 1_048_576

export function isExplicitMark(value: unknown): boolean {
  if (typeof value === 'number' && Number.isSafeInteger(value) && value >= 0) {
    return (value & EXPLICIT_MARK) === EXPLICIT_MARK
  }
  if (typeof value === 'bigint' && value >= 0n) return (value & BigInt(EXPLICIT_MARK)) === BigInt(EXPLICIT_MARK)
  if (typeof value === 'string' && /^\d+$/.test(value)) {
    try {
      return (BigInt(value) & BigInt(EXPLICIT_MARK)) === BigInt(EXPLICIT_MARK)
    } catch { return false }
  }
  return false
}
