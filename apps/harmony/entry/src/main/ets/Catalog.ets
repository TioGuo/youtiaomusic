import { http } from '@kit.NetworkKit'

export interface Artist { name: string }
interface Album { name: string; picUrl: string }
export interface Song {
  id: number
  name: string
  ar: Artist[]
  al: Album
  dt: number
}
interface Result { songs?: Song[] }
interface SearchResult { result?: Result }
interface AudioSource { url?: string }
interface StreamResult { data?: AudioSource[] }
interface Lyric { lyric?: string }
interface LyricResult { lrc?: Lyric }

async function request(path: string): Promise<string> {
  const task = http.createHttp()
  try {
    const response = await task.request('https://music.163.com/api/' + path, {
      header: { 'Referer': 'https://music.163.com/' },
      connectTimeout: 8000, readTimeout: 12000, expectDataType: http.HttpDataType.STRING
    })
    if (response.responseCode !== 200) throw new Error('网络请求失败')
    return response.result as string
  } finally {
    task.destroy()
  }
}

export function mediaUrl(raw: string): string {
  if (!/^https?:\/\/([a-z0-9-]+\.)*music\.126\.net\//i.test(raw) &&
      !/^https?:\/\/([a-z0-9-]+\.)*music\.163\.com\//i.test(raw)) return ''
  return raw.replace(/^http:/, 'https:')
}

export async function searchSongs(query: string): Promise<Song[]> {
  const response = JSON.parse(await request('cloudsearch/pc?type=1&limit=30&s=' + encodeURIComponent(query))) as SearchResult
  return response.result?.songs ?? []
}

export async function songUrl(id: number): Promise<string> {
  const response = JSON.parse(await request('song/enhance/player/url?br=128000&ids=%5B' + id + '%5D')) as StreamResult
  return mediaUrl(response.data?.[0]?.url ?? '')
}

export async function lyrics(id: number): Promise<string> {
  const result = JSON.parse(await request('song/lyric?lv=-1&tv=-1&id=' + id)) as LyricResult
  return (result.lrc?.lyric ?? '').replace(/\[[^\]]*\]/g, '').trim()
}
