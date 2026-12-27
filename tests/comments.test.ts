import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import test from 'node:test'
import type { CommentPage, SongComment } from '../src/shared/music.ts'

function section(path: string, from: string, until: string) {
  const code = readFileSync(path, 'utf8')
  const start = code.indexOf(from)
  const end = code.indexOf(until, start)
  assert.ok(start >= 0 && end > start)
  return stripTypeScriptTypes(code.slice(start, end).replace(/^export /gm, ''))
}

const rows = [
  { commentId: 123, user: { nickname: '甲', avatarUrl: 'http://p1.music.126.net/a.jpg' },
    content: '评论', liked: true, likedCount: 3, beReplied: [{ user: { nickname: '乙' }, content: '原文' }] },
  { commentId: 123, content: '评论', user: { nickname: '甲', avatarUrl: 'http://p1.music.126.net/a.jpg' },
    liked: true, likedCount: 3, beReplied: [{ user: { nickname: '乙' }, content: '原文' }] },
  { commentId: 124, content: '第二条', user: { avatarUrl: 'https://example.com/user.jpg' }, beReplied: [{ content: null }] },
  { commentId: 125, content: null },
]

test('desktop comments keep replies, remove duplicates and restrict avatars to NetEase', () => {
  const source = 'src/main/netease.ts'
  const parse = Function(section(source, 'export function record(', 'export async function callNetease(') +
    section(source, 'export function commentsOf(', 'export function trackOf(') + '\nreturn commentsOf')()
  const items: SongComment[] = parse(rows)
  assert.deepEqual(items.map(item => item.id), ['123', '124'])
  assert.equal(items[0].avatar, 'https://p1.music.126.net/a.jpg')
  assert.equal(items[0].liked, true)
  assert.equal(items[0].likes, 3)
  assert.deepEqual(items[0].quote, { author: '乙', text: '原文' })
  assert.equal(items[1].avatar, null)
  assert.equal(items[1].quote, null)
  assert.deepEqual(parse(undefined), [])
})

const catalog = 'apps/harmony/entry/src/main/ets/Catalog.ets'
function commentApi(cookie: string, code = 200) {
  const calls: { url: string; form: URLSearchParams }[] = []
  const api = Function('requestApi', 'requestFull', 'http', 'sessionCookie',
    section(catalog, 'export function mediaUrl(', 'export function artistText(') +
    section(catalog, 'function commentRows(', 'export async function createUserPlaylist(') +
    '\nreturn { fetchComments, postComment, likeComment }')(
    async () => JSON.stringify({ code, comments: rows, total: 10, more: true }),
    async (url: string, auth: boolean, _timeout: number, method: string, body: string) => {
      assert.equal(auth, true)
      assert.equal(method, 'POST')
      calls.push({ url, form: new URLSearchParams(body) })
      return { body: JSON.stringify({ code }) }
    },
    { RequestMethod: { POST: 'POST' } }, cookie)
  return { api, calls }
}

test('Harmony paginates by the raw comment count and rejects guest writes', async () => {
  const { api, calls } = commentApi('')
  const page: Pick<CommentPage, 'total' | 'next'> & { latest: { id: number }[] } = await api.fetchComments(42, 20)
  assert.deepEqual(page.latest.map(row => row.id), [123, 124])
  assert.equal(page.next, 24)
  await assert.rejects(api.postComment(42, 'test', 0))
  await assert.rejects(api.likeComment(42, 123, true))
  assert.equal(calls.length, 0)
})

test('Harmony comment writes encode form data and distinguish add, reply, like and unlike', async () => {
  const { api, calls } = commentApi('MUSIC_U=test; __csrf=sample')
  await assert.rejects(api.postComment(42, '  ', 0))
  await assert.rejects(api.postComment(42, 'a'.repeat(141), 0))
  await api.postComment(42, '甲 & 乙 + 1', 0)
  await api.postComment(42, '回复', 123)
  await api.likeComment(42, 123, true)
  await api.likeComment(42, 123, false)
  assert.deepEqual(calls.map(call => new URL(call.url).pathname), [
    '/api/resource/comments/add', '/api/resource/comments/reply', '/api/v1/comment/like', '/api/v1/comment/unlike',
  ])
  assert.equal(calls[0].form.get('content'), '甲 & 乙 + 1')
  assert.equal(calls[0].form.has('commentId'), false)
  for (const { form } of calls) {
    assert.equal(form.get('threadId'), 'R_SO_4_42')
    assert.equal(form.get('csrf_token'), 'sample')
  }
  for (const { form } of calls.slice(1)) assert.equal(form.get('commentId'), '123')
  const rejected = commentApi('MUSIC_U=test', 403).api
  await assert.rejects(rejected.fetchComments(42, 0))
  await assert.rejects(rejected.postComment(42, 'test', 0))
})
