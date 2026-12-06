import { randomUUID } from 'node:crypto'
import { readFile, rename, rm, writeFile } from 'node:fs/promises'
import { join } from 'node:path'
import { app, safeStorage } from 'electron'
import type { Account, LoginCheck } from '../shared/music'
import { accountOf, bodyOf, callNetease, list, record, string } from './netease'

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
    cookie = decrypted.result || undefined
  }
  if (!cookie) return null

  const response = await callNetease('user_account', {}, cookie)
  if (generation !== loginGeneration) return account
  const body = record(response.body)
  if ([301, 302, 401, 403].includes(Number(body.code ?? response.status))) {
    await logout()
    return null
  }

  account = accountOf(bodyOf(response))
  if (!account) await logout()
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
  const encrypted = await safeStorage.encryptStringAsync(nextCookie)
  const target = sessionPath()
  const pending = target + '.' + issued.id + '.tmp'
  try {
    await writeFile(pending, encrypted)
    return await writeSession(async () => {
      if (login !== issued) return { status: 'expired' }
      await rename(pending, target)
      if (login !== issued) {
        await rm(target, { force: true })
        return { status: 'expired' }
      }
      cookie = nextCookie
      account = nextAccount
      login = null
      return { status: 'authorized', account: nextAccount }
    })
  } finally {
    await rm(pending, { force: true })
  }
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
