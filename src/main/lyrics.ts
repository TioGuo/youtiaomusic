const lyricLimit = 512 * 1024

export async function fetchCommunityLyrics(id: string): Promise<string | null> {
  // 只向公开歌词库传歌曲 ID，网易云的账号会话留在原服务。
  const url = 'https://raw.githubusercontent.com/amll-dev/amll-ttml-db/refs/heads/main/ncm-lyrics/' + id + '.ttml'
  const response = await fetch(url, { redirect: 'error', signal: AbortSignal.timeout(4000) })
  if (response.status === 404) return null
  if (!response.ok || !response.body) throw new Error('暂时无法连接 AMLL 歌词库。')

  const reader = response.body.getReader()
  const decoder = new TextDecoder()
  let size = 0
  let xml = ''
  try {
    for (;;) {
      const { done, value } = await reader.read()
      if (done) return xml + decoder.decode()
      size += value.byteLength
      if (size > lyricLimit) throw new Error('AMLL 歌词文件过大。')
      xml += decoder.decode(value, { stream: true })
    }
  } finally {
    await reader.cancel().catch(() => {})
  }
}
