import { randomUUID } from 'node:crypto'
import { readFile, rename, rm, writeFile } from 'node:fs/promises'
import { join } from 'node:path'
import { app, safeStorage } from 'electron'
import { restoreAccount } from './restore-account'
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

async function canStoreSession() {
  if (!await safeStorage.isAsyncEncryptionAvailable()) return false
  if (process.platform !== 'linux') return true
  const backend = safeStorage.getSelectedStorageBackend()
  return backend !== 'basic_text' && backend !== 'unknown'
}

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
  if (!await canStoreSession()) return false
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

export function requireSession(message = '请先登录网易云音乐。') {
  if (!account || !cookie) throw new Error(message)
  const generation = loginGeneration
  const auth = cookie
  const id = account.id
  return {
    auth,
    account,
    // 多步写入期间可能退出或更换账号，每次发起下一步前重新核对。
    assertCurrent() {
      if (generation !== loginGeneration || auth !== cookie || id !== account?.id) {
        throw new Error('登录状态已变化，请重新选择歌单。')
      }
    },
  }
}

export async function session(): Promise<Account | null> {
  const generation = loginGeneration
  if (!cookie) {
    let encrypted: Buffer
    try {
      if (!await canStoreSession()) return null
      encrypted = await readFile(sessionPath())
    } catch {
      return null
    }
    const decrypted = await safeStorage.decryptStringAsync(encrypted)
    if (generation !== loginGeneration) return account
    const stored = parseStoredSession(decrypted.result)
    cookie = stored.cookie
    if (cookie && stored.account) account = stored.account
  }
  if (!cookie) return null

  const activeCookie = cookie
  const isCurrent = () => generation === loginGeneration && cookie === activeCookie
  const verified = await restoreAccount(async () => {
    const response = await callNetease('user_account', {}, activeCookie)
    const body = record(response.body)
    const code = Number(body.code ?? response.status)
    const profile = response.status === 200 && code === 200 ? accountOf(body) : null
    return { code: code === 200 ? Number(response.status) : code, profile }
  }, account, isCurrent)
  if (!isCurrent()) return account
  if (!verified) {
    await logout()
    return null
  }
  const changed = account?.id !== verified.id || account.name !== verified.name
    || account.avatar !== verified.avatar || account.isVip !== verified.isVip
  account = verified
  if (changed) {
    void saveStoredSession(activeCookie, verified, isCurrent).catch(() => {})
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
  if (!await canStoreSession()) {
    throw new Error(process.platform === 'linux'
      ? '请启用并解锁系统密钥环后重新登录。'
      : '本机加密存储暂不可用，请重试。')
  }
  const saved = await saveStoredSession(nextCookie, nextAccount, () => login === issued)
  if (!saved) return { status: 'expired' }
  cookie = nextCookie
  account = nextAccount
  login = null
  return { status: 'authorized', account: nextAccount }
}

function normalizeRawCookie(raw: string): string {
  const trimmed = raw.trim()
  if (!trimmed) return ''
  const keys = new Set(['MUSIC_U', '__csrf', 'MUSIC_R_T'])
  const pairs = new Map<string, string>()
  for (const fragment of trimmed.split(/[;\r\n]+/)) {
    const pair = fragment.trim()
    const separator = pair.indexOf('=')
    const key = pair.slice(0, separator).trim()
    const value = pair.slice(separator + 1).trim()
    if (separator > 0 && keys.has(key) && value && !pairs.has(key)) pairs.set(key, `${key}=${value}`)
  }
  if (!pairs.has('MUSIC_U') && !trimmed.includes('=') && trimmed.length >= 24 && !/\s/.test(trimmed)) {
    pairs.set('MUSIC_U', `MUSIC_U=${trimmed}`)
  }
  if (!pairs.get('MUSIC_U')?.slice('MUSIC_U='.length)) return ''
  return [...pairs.values()].join('; ')
}

async function authorizeCookie(nextCookie: string, isCurrent: () => boolean): Promise<Account> {
  const nextAccount = accountOf(bodyOf(await callNetease('user_account', {}, nextCookie), '无法验证该登录会话，请检查后重试。'))
  if (!isCurrent()) throw new Error('登录状态已更新，请重试。')
  if (!nextAccount) throw new Error('暂时无法读取登录账号，请重试。')
  if (!await canStoreSession()) {
    throw new Error(process.platform === 'linux'
      ? '请启用并解锁系统密钥环后重新登录。'
      : '本机加密存储暂不可用，请重试。')
  }
  const saved = await saveStoredSession(nextCookie, nextAccount, isCurrent)
  if (!saved) throw new Error('登录状态已取消，请重试。')
  cookie = nextCookie
  account = nextAccount
  login = null
  return nextAccount
}

export async function sendSmsCaptcha(phone: string): Promise<void> {
  const clean = phone.replace(/\D/g, '')
  if (clean.length < 7 || clean.length > 15) throw new Error('请输入正确的手机号。')
  bodyOf(await callNetease('captcha_sent', { phone: clean, ctcode: '86' }), '验证码发送失败，请稍后重试。')
}

export async function loginWithSms(phone: string, captcha: string): Promise<Account> {
  const cleanPhone = phone.replace(/\D/g, '')
  const cleanCaptcha = captcha.trim()
  if (cleanPhone.length < 7 || cleanCaptcha.length < 4) throw new Error('请填写手机号和验证码。')
  const generation = ++loginGeneration
  login = null
  const response = await callNetease('login_cellphone', { phone: cleanPhone, countrycode: '86', captcha: cleanCaptcha })
  bodyOf(response, string(record(response.body).message || record(response.body).msg) || '验证码登录失败，请检查验证码或改用扫码登录。')
  const nextCookie = cookieFrom(response)
  if (!nextCookie) throw new Error('登录未返回有效凭证，请改用扫码或 Cookie 登录。')
  return authorizeCookie(nextCookie, () => generation === loginGeneration)
}

export async function loginWithCookie(rawCookie: string): Promise<Account> {
  const nextCookie = normalizeRawCookie(rawCookie)
  if (!nextCookie) throw new Error('未识别到有效的 MUSIC_U 凭证。')
  const generation = ++loginGeneration
  login = null
  return authorizeCookie(nextCookie, () => generation === loginGeneration)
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
