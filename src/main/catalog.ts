import type { Account, AlbumDetail, AlbumSummary, Artist, NeteaseLyrics, Page, Playlist, SearchPage, Track } from '../shared/music'
import { MemoryCache } from './memory-cache.ts'

const minute = 60_000

class Catalog {
  discovery = new MemoryCache<Playlist[]>(1, 10 * minute)
  daily = new MemoryCache<Track[]>(1, 30 * minute)
  search = new MemoryCache<SearchPage>(60, 5 * minute)
  artists = new MemoryCache<Artist>(80, 15 * minute)
  artistTracks = new MemoryCache<Page<Track>>(80, 10 * minute)
  artistAlbums = new MemoryCache<Page<AlbumSummary>>(80, 10 * minute)
  albums = new MemoryCache<AlbumDetail>(48, 10 * minute)
  library = new MemoryCache<Page<Playlist>>(32, 2 * minute)
  playlists = new MemoryCache<{ playlist: Playlist; trackIds: string[]; tracks: Track[] }>(24, 2 * minute)
  batches = new MemoryCache<Track[]>(64, 15 * minute)
  songs = new MemoryCache<Track>(2000, 30 * minute)
  lyrics = new MemoryCache<NeteaseLyrics>(100, 30 * minute)

  remember(tracks: Track[]) {
    for (const track of tracks) {
      if (track.title && track.artists.length && track.durationMs) {
        void this.songs.load(track.id, async () => track)
      }
    }
    return tracks
  }

  playlistsChanged() {
    this.library.clear()
    this.playlists.clear()
  }

  libraryChanged() {
    this.library.clear()
  }
}

// 每个登录会话独占一个缓存实例。退出或切换账号后，旧请求只能写入旧实例。
let owner: Account | null = null
let catalog = new Catalog()
export function catalogFor(account: Account | null) {
  if (owner !== account) {
    owner = account
    catalog = new Catalog()
  }
  return catalog
}
