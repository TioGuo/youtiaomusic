export async function writePlaylistTracks(
  ids: string[],
  op: 'add' | 'del',
  existing: Set<string>,
  write: (batch: string[]) => Promise<'ok' | 'exists'>,
) {
  const unique = [...new Set(ids)]
  const pending = op === 'add' ? unique.filter(id => !existing.has(id)) : unique
  let changed = 0
  try {
    for (let start = 0; start < pending.length; start += 100) {
      const batch = pending.slice(start, start + 100)
      const result = await write(batch)
      if (result === 'ok') changed += batch.length
      // 多首提交时的重复提示不能证明整批都已存在，重新读取歌单后才可重试。
      else if (batch.length > 1) throw new Error('歌单内容已变化，请重新收藏所选歌曲。')
    }
  } catch (reason) {
    if (!changed) throw reason
    const detail = reason instanceof Error ? reason.message : '请稍后重试。'
    throw new Error((op === 'add' ? '已收藏 ' : '已移除 ') + changed + ' 首，剩余歌曲未确认。' + detail)
  }
  return { changed, skipped: unique.length - changed }
}
