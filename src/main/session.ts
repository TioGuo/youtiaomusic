import { randomUUID } from 'node:crypto'
import { readFile, rename, rm, writeFile } from 'node:fs/promises'
import { join } from 'node:path'
import { app, safeStorage } from 'electron'
import type { Account, LoginCheck } from '../shared/music'
import { accountOf, bodyOf, callNetease, list, neteaseMedia, record, string, upstreamId } from './netease'

let cookie: string | undefined
let account: Account | null = null
let login: { id: string; key: string } | null = null
let loginGeneration = 0
let sessionWrite = Promise.resolve()

function writeSession<Result>(write: () => Promise<Result>): Promise<Result> {
  // 登录和退出可能紧接发生，串行写入避免晚完成的操作覆盖最新会话。
  const result = sessionWrite.then(write)
  sessionWrite = result.then(() => {}, () => {})
  return result
}

const sessionPath = () => join(app.getPath('userData'), 'netease-session.bin')

function parseStoredSession(raw: string): { cookie?: string; account: Account | null } {
  const trimmed = raw.trim()
  if (!trimmed) return { account: null }
  if (!trimmed.startsWith('{')) return { cookie: trimmed, account: null }
  try {
    const parsed = record(JSON.parse(trimmed))
    const savedCookie = string(parsed.cookie).trim()
    const savedAccount = record(parsed.account)
    const id = upstreamId(savedAccount.id)
    const name = string(savedAccount.name)
    return {
      cookie: savedCookie || undefined,
      account: id && name ? {
        id,
        name,
        avatar: neteaseMedia(savedAccount.avatar),
        isVip: savedAccount.isVip === true,
      } : null,
    }
  } catch {
    return { account: null }
  }
}

async function saveStoredSession(nextCookie: string, nextAccount: Account, isValid: () => boolean): Promise<boolean> {
  if (!await safeStorage.isAsyncEncryptionAvailable()) return false
  const encrypted = await safeStorage.encryptStringAsync(JSON.stringify({ cookie: nextCookie, account: nextAccount }))
  const target = sessionPath()
  const pending = target + '.' + randomUUID() + '.tmp'
  try {
    await writeFile(pending, encrypted)
    return await writeSession(async () => {
      if (!isValid()) return false
      await rename(pending, target)
      if (!isValid()) {
        await rm(target, { force: true })
        return false
      }
      return true
    })
  } finally {
    await rm(pending, { force: true }).catch(() => {})
  }
}

function cookieFrom(response: Record<string, unknown>): string {
  const fromHeaders = list(response.cookie).map(value => string(value).split(';', 1)[0])
  const fromBody = string(record(response.body).cookie).split(';')
  const keys = new Set(['MUSIC_U', '__csrf', 'MUSIC_R_T'])
  const pairs = new Map<string, string>()
  for (const fragment of [...fromHeaders, ...fromBody]) {
    const pair = fragment.trim()
    const separator = pair.indexOf('=')
    const key = pair.slice(0, separator)
    if (separator > 0 && keys.has(key) && !pairs.has(key)) pairs.set(key, pair)
  }
  if (!pairs.get('MUSIC_U')?.slice('MUSIC_U='.length)) return ''
  return [...pairs.values()].join('; ')
}

export function currentCookie(): string | undefined {
  return cookie
}

export function currentAccount(): Account | null {
  return account
}

export async function session(): Promise<Account | null> {
  const generation = loginGeneration
  let hasSavedProfile = Boolean(account)
  if (!cookie) {
    let encrypted: Buffer
    try {
      if (!await safeStorage.isAsyncEncryptionAvailable()) return null
      encrypted = await readFile(sessionPath())
    } catch {
      return null
    }
    const decrypted = await safeStorage.decryptStringAsync(encrypted)
    if (generation !== loginGeneration) return account
    const stored = parseStoredSession(decrypted.result)
    cookie = stored.cookie
    if (stored.account) {
      account = stored.account
      hasSavedProfile = true
    }
  }
  if (!cookie) return null

  let response: Record<string, unknown>
  try {
    response = await callNetease('user_account', {}, cookie)
    if (Number(record(response.body).code ?? response.status) >= 500) {
      await new Promise(resolve => setTimeout(resolve, 800))
      response = await callNetease('user_account', {}, cookie)
    }
  } catch {
    // 启动时若遇到瞬时断连或代理抖动，自动重试一次并保留本地登录态。
    await new Promise(resolve => setTimeout(resolve, 800))
    try {
      response = await callNetease('user_account', {}, cookie)
    } catch (retryError) {
      if (generation !== loginGeneration) return account
      if (account) return account
      throw retryError
    }
  }
  if (generation !== loginGeneration) return account
  const body = record(response.body)
  const code = Number(body.code ?? response.status)
  if ([301, 302, 401, 403].includes(code)) {
    await logout()
    return null
  }
  if (response.status !== 200 || (body.code !== undefined && body.code !== 200)) {
    if (account) return account
    bodyOf(response)
  }

  const verified = accountOf(bodyOf(response))
  if (!verified) {
    await logout()
    return null
  }
  const activeCookie = cookie
  const changed = !hasSavedProfile || account?.id !== verified.id || account.name !== verified.name
    || account.avatar !== verified.avatar || account.isVip !== verified.isVip
  account = verified
  if (changed && activeCookie) {
    void saveStoredSession(activeCookie, verified, () => generation === loginGeneration && cookie === activeCookie).catch(() => {})
  }
  return account
}

export async function beginLogin(): Promise<{ id: string; image: string }> {
  const generation = ++loginGeneration
  login = null
  const keyData = record(bodyOf(await callNetease('login_qr_key')).data)
  const key = string(keyData.unikey)
  if (!key) throw new Error('没有收到登录二维码，请重试。')
  const qrData = record(bodyOf(await callNetease('login_qr_create', { key, qrimg: true })).data)
  const image = string(qrData.qrimg)
  if (!/^data:image\/png;base64,[A-Za-z0-9+/=]+$/.test(image)) throw new Error('无法显示二维码，请重试。')
  if (generation !== loginGeneration) throw new Error('二维码已更新，请重试。')
  login = { id: randomUUID(), key }
  return { id: login.id, image }
}

export async function checkLogin(id: string): Promise<LoginCheck> {
  if (!login || login.id !== id) return { status: 'expired' }
  const issued = login
  const response = await callNetease('login_qr_check', { key: issued.key })
  if (login !== issued) return { status: 'expired' }
  const code = record(response.body).code
  if (code === 800) {
    login = null
    return { status: 'expired' }
  }
  if (code === 801) return { status: 'waiting' }
  if (code === 802) return { status: 'scanned' }
  if (code !== 803) throw new Error('暂时无法确认扫码状态，请重试。')

  const nextCookie = cookieFrom(response)
  if (!nextCookie) {
    login = null
    throw new Error('登录已确认，但未收到会话，请刷新二维码。')
  }
  const nextAccount = accountOf(bodyOf(await callNetease('user_account', {}, nextCookie)))
  if (login !== issued) return { status: 'expired' }
  if (!nextAccount) {
    login = null
    throw new Error('暂时无法读取登录账号，请刷新二维码。')
  }
  if (!await safeStorage.isAsyncEncryptionAvailable()) {
    throw new Error('本机加密存储暂不可用，请重试。')
  }
  const saved = await saveStoredSession(nextCookie, nextAccount, () => login === issued)
  if (!saved) return { status: 'expired' }
  cookie = nextCookie
  account = nextAccount
  login = null
  return { status: 'authorized', account: nextAccount }
}

export async function cancelLogin(id: string): Promise<void> {
  if (login?.id === id) {
    ++loginGeneration
    login = null
  }
}

export async function logout(): Promise<void> {
  ++loginGeneration
  login = null
  await writeSession(async () => {
    await rm(sessionPath(), { force: true })
    cookie = undefined
    account = null
  })
}
