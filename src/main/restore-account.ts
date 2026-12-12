import type { Account } from '../shared/music'

interface Verification {
  code: number
  profile: Account | null
}

// 只重试网络异常和服务端错误。调用方在应用结果前再次核对登录代次。
export async function restoreAccount(
  verify: () => Promise<Verification>,
  cached: Account | null,
  isCurrent: () => boolean,
  wait = () => new Promise<void>(resolve => setTimeout(resolve, 800)),
): Promise<Account | null> {
  for (let attempt = 0; attempt < 2; attempt++) {
    if (attempt) await wait()
    if (!isCurrent()) return cached
    let result: Verification
    try {
      result = await verify()
    } catch (error) {
      if (!isCurrent()) return cached
      if (!attempt) continue
      if (cached) return cached
      throw error
    }
    if (!isCurrent()) return cached
    if (result.code === 200) return result.profile
    if ([301, 302, 401, 403].includes(result.code)) return null
    if (!(result.code >= 500)) break
  }
  if (cached) return cached
  throw new Error('网易云暂时无法处理请求，请稍后重试。')
}
