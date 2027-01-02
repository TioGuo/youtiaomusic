import Darwin
import Foundation
import Network

let syncDefaultPort: UInt16 = 41826
let syncDiscoveryPort: UInt16 = 41825
let syncMagic = "youtiao-sync-v1"

struct SyncTrackDto: Codable, Equatable {
  let id: String
  let title: String
  let artists: String
  let album: String
  let cover: String?
  let durationMs: Int64
  let explicit: Bool

  init(id: String, title: String, artists: String, album: String, cover: String?, durationMs: Int64, explicit: Bool = false) {
    self.id = id
    self.title = title
    self.artists = artists
    self.album = album
    self.cover = cover
    self.durationMs = durationMs
    self.explicit = explicit
  }
}

struct SyncLikeEventDto: Equatable {
  let trackId: String
  let liked: Bool
  let seq: Int
}

struct SyncRoomStateDto: Equatable {
  let revision: Int
  let hostId: String
  let hostName: String
  let playing: Bool
  let track: SyncTrackDto?
  let queue: [SyncTrackDto]
  let currentIndex: Int
  let positionMs: Int64
  let positionAtMs: Int64
  let playMode: PlayMode
  let heartbeat: Bool
  var fmActive: Bool = false
  var fmChannelId: String? = nil
  let quality: AudioQuality?
  let liked: Bool?
  let likeSync: SyncLikeEventDto?
  let volume: Double
}

struct SyncPeerDto: Identifiable, Equatable {
  let id: String
  let name: String
  let platform: String
  let listenTogether: Bool
  let rttMs: Int64
  let hostUrl: String
  let quickToken: String
}

struct SyncDiscoveredHostDto: Identifiable, Equatable {
  var id: String { hostId }
  let hostId: String
  let hostName: String
  let platform: String
  let address: String
  let port: Int
  let wsUrl: String
  let quickToken: String
  let trackTitle: String
  let playing: Bool
  let lastSeenMs: Int64
}

struct SyncCommandDto {
  let action: String
  var positionMs: Int64?
  var index: Int?
  var mode: PlayMode?
  var heartbeat: Bool?
  var fmActive: Bool?
  var fmChannelId: String?
  var quality: AudioQuality?
  var volume: Double?
  var trackId: String?
  var liked: Bool?
  var syncedToCloud: Bool?
  var hostUrl: String?
  var quickToken: String?
  var hostName: String?
  var track: SyncTrackDto?
  var tracks: [SyncTrackDto]?
}

struct SyncHostStartInfo {
  let hostName: String
  let hostUrl: String
  let roomCode: String
  let shareLink: String
  let port: Int
  let broadcasts: [String]
}

enum SyncProtocol {
  static func nowMs() -> Int64 {
    Int64(Date().timeIntervalSince1970 * 1000)
  }

  static func normalizeCode(_ raw: String) -> String {
    String(raw.filter { $0.isLetter || $0.isNumber }.prefix(16))
  }

  static func generateCode() -> String {
    String(Int.random(in: 100_000...999_999))
  }

  static func isPrivateLanHost(_ hostname: String) -> Bool {
    let clean = hostname.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    if clean.isEmpty { return false }
    if clean == "localhost" || clean == "::1" { return true }
    let parts = clean.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 4 else { return false }
    let nums = parts.compactMap { part in Int(part).flatMap { String($0) == String(part) ? $0 : nil } }
    guard nums.count == 4, nums.allSatisfy({ $0 >= 0 && $0 <= 255 }) else { return false }
    return nums[0] == 10 || nums[0] == 127 || (nums[0] == 192 && nums[1] == 168) || (nums[0] == 172 && nums[1] >= 16 && nums[1] <= 31)
  }

  private static func lanOrigin(_ rawUrl: String) -> String? {
    guard let comps = URLComponents(string: rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)),
          comps.scheme?.lowercased() == "ws",
          comps.user == nil, comps.password == nil, comps.query == nil, comps.fragment == nil,
          ["", "/", "/sync"].contains(comps.percentEncodedPath),
          let host = comps.host?.lowercased(), isPrivateLanHost(host) else { return nil }
    let port = comps.port ?? 80
    guard (1...65535).contains(port) else { return nil }
    return "ws://\(host == "::1" ? "[::1]" : host):\(port)"
  }

  static func isAllowedRedirectUrl(_ rawUrl: String, expectedPeerHostUrl: String = "") -> Bool {
    guard let origin = lanOrigin(rawUrl) else { return false }
    return expectedPeerHostUrl.isEmpty || lanOrigin(expectedPeerHostUrl) == origin
  }

  static func playModeWire(_ mode: PlayMode) -> String {
    switch mode {
    case .sequential: return "sequential"
    case .loop: return "loop"
    case .repeatOne: return "repeat"
    case .shuffle: return "shuffle"
    }
  }

  static func parsePlayMode(_ raw: String?) -> PlayMode {
    switch raw {
    case "sequential": return .sequential
    case "repeat": return .repeatOne
    case "shuffle": return .shuffle
    default: return .loop
    }
  }

  static func formatShareLink(wsUrl: String, token: String, hostName: String) -> String {
    var comps = URLComponents()
    comps.scheme = "youtiaosync"
    comps.host = "join"
    var items = [URLQueryItem(name: "url", value: wsUrl)]
    let clean = normalizeCode(token)
    if !clean.isEmpty { items.append(URLQueryItem(name: "token", value: clean)) }
    if !hostName.isEmpty { items.append(URLQueryItem(name: "name", value: hostName)) }
    comps.queryItems = items
    return comps.string ?? "youtiaosync://join?url=\(wsUrl)"
  }

  static func parseTarget(_ rawInput: String, fallbackToken: String = "") -> (wsUrl: String, token: String)? {
    let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    var token = normalizeCode(fallbackToken)
    var target = trimmed

    if trimmed.lowercased().hasPrefix("youtiaosync://"),
       let comps = URLComponents(string: trimmed) {
      let items = comps.queryItems ?? []
      guard let urlVal = items.first(where: { $0.name == "url" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines),
            !urlVal.isEmpty else { return nil }
      if let t = items.first(where: { $0.name == "token" })?.value, !t.isEmpty {
        token = normalizeCode(t)
      }
      target = urlVal
    }

    if target.lowercased().hasPrefix("http://") {
      target = "ws://" + target.dropFirst(7)
    } else if !target.lowercased().hasPrefix("ws://") {
      guard !target.contains("://") else { return nil }
      if let slash = target.firstIndex(of: "/") {
        let hostPart = String(target[..<slash])
        let pathPart = String(target[slash...])
        target = "ws://\(hostPart)\(hostPart.contains(":") ? "" : ":\(syncDefaultPort)")\(pathPart)"
      } else {
        target = "ws://\(target)\(target.contains(":") ? "" : ":\(syncDefaultPort)")/sync"
      }
    }

    guard var comps = URLComponents(string: target) else { return nil }
    if let items = comps.queryItems {
      for item in items {
        if (item.name == "token" || item.name == "room"), let v = item.value, !v.isEmpty, token.isEmpty {
          token = normalizeCode(v)
        }
      }
      comps.query = nil
    }
    guard let cleanUrl = comps.string, let origin = lanOrigin(cleanUrl) else { return nil }
    return (origin + "/sync", token)
  }

  static func buildConnectUrl(baseWsUrl: String, token: String) -> URL? {
    guard var comps = URLComponents(string: baseWsUrl) else { return nil }
    let clean = normalizeCode(token)
    if !clean.isEmpty { comps.queryItems = [URLQueryItem(name: "token", value: clean)] }
    return comps.url
  }

  static func syncQueueStart(_ currentIndex: Int) -> Int {
    max(0, currentIndex - 15)
  }

  static func syncQueueIndex(_ queue: [Song], currentIndex: Int, relativeIndex: Int, trackId: String? = nil) -> Int {
    guard relativeIndex >= 0 && relativeIndex < 80 else { return -1 }
    let target = syncQueueStart(currentIndex) + relativeIndex
    guard queue.indices.contains(target) else { return -1 }
    if let tid = trackId, !tid.isEmpty, String(queue[target].id) != tid { return -1 }
    return target
  }

  static func syncSelection(
    _ tracks: [SyncTrackDto],
    index: Int = 0,
    current: SyncTrackDto? = nil,
    maxCount: Int = 60
  ) -> (tracks: [SyncTrackDto], index: Int) {
    var selected = index
    if let cur = current, (!tracks.indices.contains(selected) || tracks[selected].id != cur.id) {
      if let found = tracks.firstIndex(where: { $0.id == cur.id }) {
        selected = found
      } else {
        return ([cur], 0)
      }
    }
    guard !tracks.isEmpty else { return ([], 0) }
    if !tracks.indices.contains(selected) { selected = 0 }
    let start = selected < maxCount ? 0 : min(syncQueueStart(selected), tracks.count - maxCount)
    let end = min(tracks.count, start + maxCount)
    return (Array(tracks[start..<end]), selected - start)
  }

  static func estimatePositionMs(_ state: SyncRoomStateDto, nowMs: Int64, clockOffsetMs: Int64) -> Int64 {
    var pos = state.positionMs
    if state.playing && state.positionAtMs > 0 {
      let elapsed = max(0, nowMs + clockOffsetMs - state.positionAtMs)
      pos += elapsed
    }
    let dur = state.track?.durationMs ?? 0
    if dur > 0 { return min(dur, max(0, pos)) }
    return max(0, pos)
  }

  static func songToSync(_ song: Song, fallbackDurationMs: Int64 = 0) -> SyncTrackDto {
    SyncTrackDto(
      id: String(song.id),
      title: song.name,
      artists: song.artists,
      album: song.album,
      cover: song.coverString,
      durationMs: song.durationMs > 0 ? song.durationMs : fallbackDurationMs,
      explicit: song.explicit
    )
  }

  static func syncToSong(_ track: SyncTrackDto) -> Song {
    Song(
      id: Int64(track.id) ?? 0,
      name: track.title,
      artists: track.artists,
      primaryArtistId: 0,
      album: track.album,
      coverString: track.cover,
      durationMs: track.durationMs,
      explicit: track.explicit
    )
  }

  static func trackDict(_ t: SyncTrackDto) -> [String: Any] {
    [
      "id": t.id,
      "title": t.title,
      "artists": t.artists,
      "album": t.album,
      "cover": t.cover ?? NSNull(),
      "durationMs": t.durationMs,
      "explicit": t.explicit
    ]
  }

  static func parseTrack(_ raw: Any?) -> SyncTrackDto? {
    guard let dict = raw as? [String: Any] else { return nil }
    let id = dict["id"] as? String ?? ""
    let title = dict["title"] as? String ?? ""
    if id.isEmpty && title.isEmpty { return nil }
    let cover = (dict["cover"] as? String)?.isEmpty == false ? (dict["cover"] as? String) : nil
    let dur = (dict["durationMs"] as? NSNumber)?.int64Value ?? 0
    return SyncTrackDto(
      id: id,
      title: title,
      artists: dict["artists"] as? String ?? "",
      album: dict["album"] as? String ?? "",
      cover: cover,
      durationMs: dur,
      explicit: (dict["explicit"] as? Bool) ?? false
    )
  }

  static func stateDict(_ s: SyncRoomStateDto) -> [String: Any] {
    var dict: [String: Any] = [
      "revision": s.revision,
      "hostId": s.hostId,
      "hostName": s.hostName,
      "playing": s.playing,
      "track": s.track.map { trackDict($0) } ?? NSNull(),
      "queue": s.queue.map { trackDict($0) },
      "currentIndex": s.currentIndex,
      "positionMs": s.positionMs,
      "positionAtMs": s.positionAtMs,
      "playMode": playModeWire(s.playMode),
      "heartbeat": s.heartbeat,
      "fmActive": s.fmActive,
      "volume": s.volume
    ]
    if let ch = s.fmChannelId, !ch.isEmpty { dict["fmChannelId"] = ch }
    if let q = s.quality { dict["quality"] = q.rawValue }
    if let l = s.liked { dict["liked"] = l }
    if let ls = s.likeSync {
      dict["likeSync"] = ["trackId": ls.trackId, "liked": ls.liked, "seq": ls.seq]
    }
    return dict
  }

  static func parseState(_ raw: Any?) -> SyncRoomStateDto? {
    guard let dict = raw as? [String: Any] else { return nil }
    let qRaw = dict["queue"] as? [Any] ?? []
    let queue = qRaw.compactMap { parseTrack($0) }
    let qStr = dict["quality"] as? String
    let quality = qStr.flatMap { AudioQuality(rawValue: $0) }
    let liked = dict["liked"] as? Bool
    var likeSync: SyncLikeEventDto?
    if let ls = dict["likeSync"] as? [String: Any],
       let lsTid = ls["trackId"] as? String, !lsTid.isEmpty,
       let lsLiked = ls["liked"] as? Bool,
       let lsSeq = (ls["seq"] as? NSNumber)?.intValue, lsSeq > 0 {
      likeSync = SyncLikeEventDto(trackId: lsTid, liked: lsLiked, seq: lsSeq)
    }
    return SyncRoomStateDto(
      revision: (dict["revision"] as? NSNumber)?.intValue ?? 0,
      hostId: dict["hostId"] as? String ?? "",
      hostName: dict["hostName"] as? String ?? "",
      playing: dict["playing"] as? Bool ?? false,
      track: parseTrack(dict["track"]),
      queue: queue,
      currentIndex: (dict["currentIndex"] as? NSNumber)?.intValue ?? -1,
      positionMs: (dict["positionMs"] as? NSNumber)?.int64Value ?? 0,
      positionAtMs: (dict["positionAtMs"] as? NSNumber)?.int64Value ?? 0,
      playMode: parsePlayMode(dict["playMode"] as? String),
      heartbeat: dict["heartbeat"] as? Bool ?? false,
      fmActive: dict["fmActive"] as? Bool ?? false,
      fmChannelId: (dict["fmChannelId"] as? String)?.isEmpty == false ? (dict["fmChannelId"] as? String) : nil,
      quality: quality,
      liked: liked,
      likeSync: likeSync,
      volume: (dict["volume"] as? NSNumber)?.doubleValue ?? 1.0
    )
  }

  static func peersArray(_ peers: [SyncPeerDto]) -> [[String: Any]] {
    peers.map { p in
      var d: [String: Any] = [
        "id": p.id,
        "name": p.name,
        "platform": p.platform,
        "listenTogether": p.listenTogether,
        "rttMs": p.rttMs
      ]
      if !p.hostUrl.isEmpty { d["hostUrl"] = p.hostUrl }
      if !p.quickToken.isEmpty { d["quickToken"] = p.quickToken }
      return d
    }
  }

  static func parsePeers(_ raw: Any?) -> [SyncPeerDto] {
    guard let arr = raw as? [[String: Any]] else { return [] }
    return arr.map { o in
      SyncPeerDto(
        id: o["id"] as? String ?? "",
        name: (o["name"] as? String)?.isEmpty == false ? (o["name"] as? String ?? "??") : "??",
        platform: o["platform"] as? String ?? "desktop",
        listenTogether: o["listenTogether"] as? Bool ?? false,
        rttMs: (o["rttMs"] as? NSNumber)?.int64Value ?? 0,
        hostUrl: o["hostUrl"] as? String ?? "",
        quickToken: normalizeCode(o["quickToken"] as? String ?? "")
      )
    }
  }

  static func commandDict(_ cmd: SyncCommandDto) -> [String: Any] {
    var d: [String: Any] = ["type": "cmd", "action": cmd.action]
    if let v = cmd.positionMs { d["positionMs"] = v }
    if let v = cmd.index { d["index"] = v }
    if let v = cmd.mode { d["mode"] = playModeWire(v) }
    if let v = cmd.heartbeat { d["heartbeat"] = v }
    if let v = cmd.fmActive { d["fmActive"] = v }
    if let v = cmd.fmChannelId, !v.isEmpty { d["fmChannelId"] = v }
    if let v = cmd.quality { d["quality"] = v.rawValue }
    if let v = cmd.volume { d["volume"] = v }
    if let v = cmd.trackId { d["trackId"] = v }
    if let v = cmd.liked { d["liked"] = v }
    if let v = cmd.syncedToCloud { d["syncedToCloud"] = v }
    if let v = cmd.hostUrl { d["hostUrl"] = v }
    if let v = cmd.quickToken { d["quickToken"] = v }
    if let v = cmd.hostName { d["hostName"] = v }
    if let v = cmd.track { d["track"] = trackDict(v) }
    if let v = cmd.tracks { d["tracks"] = v.map { trackDict($0) } }
    return d
  }

  static func parseCommand(_ dict: [String: Any]) -> SyncCommandDto? {
    guard let action = dict["action"] as? String, !action.isEmpty else { return nil }
    let tracksArr = (dict["tracks"] as? [Any])?.compactMap { parseTrack($0) }
    return SyncCommandDto(
      action: action,
      positionMs: (dict["positionMs"] as? NSNumber)?.int64Value,
      index: (dict["index"] as? NSNumber)?.intValue,
      mode: (dict["mode"] as? String).map { parsePlayMode($0) },
      heartbeat: dict["heartbeat"] as? Bool,
      fmActive: dict["fmActive"] as? Bool,
      fmChannelId: (dict["fmChannelId"] as? String)?.isEmpty == false ? (dict["fmChannelId"] as? String) : nil,
      quality: (dict["quality"] as? String).flatMap { AudioQuality(rawValue: $0) },
      volume: (dict["volume"] as? NSNumber)?.doubleValue,
      trackId: (dict["trackId"] as? String)?.isEmpty == false ? (dict["trackId"] as? String) : nil,
      liked: dict["liked"] as? Bool,
      syncedToCloud: dict["syncedToCloud"] as? Bool,
      hostUrl: (dict["hostUrl"] as? String)?.isEmpty == false ? (dict["hostUrl"] as? String) : nil,
      quickToken: (dict["quickToken"] as? String).map { normalizeCode($0) },
      hostName: (dict["hostName"] as? String)?.isEmpty == false ? (dict["hostName"] as? String) : nil,
      track: parseTrack(dict["track"]),
      tracks: tracksArr?.isEmpty == false ? tracksArr : nil
    )
  }

  static func jsonString(_ obj: Any) -> String? {
    guard let data = try? JSONSerialization.data(withJSONObject: obj, options: []),
          let str = String(data: data, encoding: .utf8) else { return nil }
    return str
  }

  static func pickLanNetwork() -> (ip: String, broadcasts: [String]) {
    var bestIp = "127.0.0.1"
    var bestScore = -100
    var broadcasts = ["255.255.255.255"]
    var ifaddr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return (bestIp, broadcasts) }
    defer { freeifaddrs(ifaddr) }

    var ptr: UnsafeMutablePointer<ifaddrs>? = first
    while let cur = ptr {
      let flags = Int32(cur.pointee.ifa_flags)
      if (flags & IFF_UP) != 0 && (flags & IFF_LOOPBACK) == 0,
         let sa = cur.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
        let name = String(cString: cur.pointee.ifa_name)
        var hostBuf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &hostBuf, socklen_t(hostBuf.count), nil, 0, NI_NUMERICHOST) == 0 {
          let ip = String(cString: hostBuf)
          if isPrivateLanHost(ip) {
            var score = name.hasPrefix("en") ? 15 : 0
            if ip.hasPrefix("192.168.") { score += 30 }
            else if ip.hasPrefix("10.") { score += 20 }
            else if ip.hasPrefix("172.") { score += 15 }
            if score > bestScore {
              bestScore = score
              bestIp = ip
            }
            if let bsa = cur.pointee.ifa_dstaddr, bsa.pointee.sa_family == UInt8(AF_INET) {
              var bBuf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
              if getnameinfo(bsa, socklen_t(bsa.pointee.sa_len), &bBuf, socklen_t(bBuf.count), nil, 0, NI_NUMERICHOST) == 0 {
                let bIp = String(cString: bBuf)
                if !broadcasts.contains(bIp) { broadcasts.append(bIp) }
              }
            }
          }
        }
      }
      ptr = cur.pointee.ifa_next
    }
    return (bestIp, broadcasts)
  }

  static func sendUdpPacket(_ data: Data, host: String, port: UInt16, sockFd: Int32) {
    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = port.bigEndian
    guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else { return }
    data.withUnsafeBytes { rawBuf in
      guard let base = rawBuf.baseAddress else { return }
      withUnsafePointer(to: &addr) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
          _ = sendto(sockFd, base, data.count, 0, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
      }
    }
  }
}

final class IOSSyncHost {
  let hostId: String = "ioshost-\(Int(Date().timeIntervalSince1970) % 1_000_000)"
  private let queue = DispatchQueue(label: "com.youtiaomusic.synchost")
  private var listener: NWListener?
  private var clients: [String: (conn: NWConnection, peer: SyncPeerDto)] = [:]
  private var beaconFd: Int32 = -1
  private var beaconTimer: DispatchSourceTimer?
  private var running = false
  private var hostName = "iPhone"
  private var roomCode = SyncProtocol.generateCode()
  private var allowLanQuick = false
  private var lanIp = "127.0.0.1"
  private var lanBroadcasts = ["255.255.255.255"]
  private var boundPort: Int = Int(syncDefaultPort)
  private var latestState: SyncRoomStateDto?

  var onPeersChanged: (([SyncPeerDto]) -> Void)?
  var onCommand: ((SyncCommandDto, SyncPeerDto) -> Void)?

  var isRunning: Bool { running }

  func start(
    hostName: String,
    roomCode: String,
    allowLanQuickJoin: Bool,
    completion: @escaping (SyncHostStartInfo?) -> Void
  ) {
    queue.async {
      self.stopLocked()
      self.hostName = String((hostName.isEmpty ? "iPhone" : hostName).prefix(32))
      let clean = SyncProtocol.normalizeCode(roomCode)
      self.roomCode = clean.isEmpty ? SyncProtocol.generateCode() : clean
      self.allowLanQuick = allowLanQuickJoin

      let wsOpts = NWProtocolWebSocket.Options()
      wsOpts.autoReplyPing = true
      let params = NWParameters.tcp
      params.acceptLocalOnly = true
      params.defaultProtocolStack.applicationProtocols.insert(wsOpts, at: 0)

      let created: NWListener
      if let p = NWEndpoint.Port(rawValue: syncDefaultPort), let l = try? NWListener(using: params, on: p) {
        created = l
      } else if let l = try? NWListener(using: params) {
        created = l
      } else {
        DispatchQueue.main.async { completion(nil) }
        return
      }

      self.listener = created
      var reported = false
      created.stateUpdateHandler = { [weak self] state in
        guard let self else { return }
        switch state {
        case .ready:
          self.running = true
          self.boundPort = Int(created.port?.rawValue ?? syncDefaultPort)
          let net = SyncProtocol.pickLanNetwork()
          self.lanIp = net.ip
          self.lanBroadcasts = net.broadcasts
          self.startBeaconLocked()
          let hostUrl = "ws://\(self.lanIp):\(self.boundPort)/sync"
          let shareLink = SyncProtocol.formatShareLink(wsUrl: hostUrl, token: self.roomCode, hostName: self.hostName)
          let info = SyncHostStartInfo(
            hostName: self.hostName,
            hostUrl: hostUrl,
            roomCode: self.roomCode,
            shareLink: shareLink,
            port: self.boundPort,
            broadcasts: self.lanBroadcasts
          )
          if !reported {
            reported = true
            DispatchQueue.main.async { completion(info) }
          }
        case .failed:
          if !reported {
            reported = true
            DispatchQueue.main.async { completion(nil) }
          }
        default:
          break
        }
      }
      created.newConnectionHandler = { [weak self] conn in
        self?.acceptConnection(conn)
      }
      created.start(queue: self.queue)
    }
  }

  private func acceptConnection(_ conn: NWConnection) {
    let cid = "c-\(UUID().uuidString.prefix(6))"
    let peer = SyncPeerDto(id: cid, name: "???", platform: "desktop", listenTogether: false, rttMs: 0, hostUrl: "", quickToken: "")
    clients[cid] = (conn, peer)
    conn.stateUpdateHandler = { [weak self] state in
      guard let self else { return }
      switch state {
      case .ready:
        self.sendWelcome(to: cid)
        self.notifyPeers()
        self.receiveNext(cid: cid, conn: conn)
      case .failed, .cancelled:
        if self.clients.removeValue(forKey: cid) != nil {
          self.notifyPeers()
          self.broadcastPeers()
        }
      default:
        break
      }
    }
    conn.start(queue: queue)
  }

  private func receiveNext(cid: String, conn: NWConnection) {
    conn.receiveMessage { [weak self] data, _, _, err in
      guard let self else { return }
      if err != nil {
        conn.cancel()
        return
      }
      if let data, let text = String(data: data, encoding: .utf8) {
        self.handleClientText(cid: cid, raw: text)
      }
      if self.clients[cid] != nil {
        self.receiveNext(cid: cid, conn: conn)
      }
    }
  }

  private func sendText(_ text: String, to conn: NWConnection) {
    guard let data = text.data(using: .utf8) else { return }
    let meta = NWProtocolWebSocket.Metadata(opcode: .text)
    let ctx = NWConnection.ContentContext(identifier: "ws-text", metadata: [meta])
    conn.send(content: data, contentContext: ctx, isComplete: true, completion: .idempotent)
  }

  private func allPeers() -> [SyncPeerDto] {
    clients.values.map(\.peer)
  }

  private func notifyPeers() {
    let list = allPeers()
    DispatchQueue.main.async { [weak self] in self?.onPeersChanged?(list) }
  }

  private func sendWelcome(to cid: String) {
    guard let entry = clients[cid] else { return }
    var dict: [String: Any] = [
      "type": "welcome",
      "hostId": hostId,
      "hostName": hostName,
      "serverNowMs": SyncProtocol.nowMs(),
      "peers": SyncProtocol.peersArray(allPeers())
    ]
    if let state = latestState { dict["state"] = SyncProtocol.stateDict(state) }
    if let text = SyncProtocol.jsonString(dict) { sendText(text, to: entry.conn) }
  }

  private func broadcastPeers() {
    guard let text = SyncProtocol.jsonString(["type": "peers", "peers": SyncProtocol.peersArray(allPeers())]) else { return }
    for entry in clients.values { sendText(text, to: entry.conn) }
  }

  private func handleClientText(cid: String, raw: String) {
    guard let data = raw.data(using: .utf8),
          let msg = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let type = msg["type"] as? String,
          var entry = clients[cid] else { return }
    switch type {
    case "hello":
      let nextPeer = SyncPeerDto(
        id: String(((msg["clientId"] as? String) ?? cid).prefix(24)),
        name: String(((msg["name"] as? String) ?? "????").prefix(32)),
        platform: (msg["platform"] as? String) ?? "desktop",
        listenTogether: msg["listenTogether"] as? Bool ?? false,
        rttMs: entry.peer.rttMs,
        hostUrl: msg["hostUrl"] as? String ?? "",
        quickToken: SyncProtocol.normalizeCode(msg["quickToken"] as? String ?? "")
      )
      entry.peer = nextPeer
      clients[cid] = entry
      sendWelcome(to: cid)
      notifyPeers()
      broadcastPeers()
    case "listenMode":
      entry.peer = SyncPeerDto(
        id: entry.peer.id,
        name: entry.peer.name,
        platform: entry.peer.platform,
        listenTogether: msg["listenTogether"] as? Bool ?? false,
        rttMs: entry.peer.rttMs,
        hostUrl: entry.peer.hostUrl,
        quickToken: entry.peer.quickToken
      )
      clients[cid] = entry
      notifyPeers()
      broadcastPeers()
    case "ping":
      let sent = (msg["clientSentMs"] as? NSNumber)?.int64Value ?? SyncProtocol.nowMs()
      if let text = SyncProtocol.jsonString(["type": "pong", "clientSentMs": sent, "serverNowMs": SyncProtocol.nowMs()]) {
        sendText(text, to: entry.conn)
      }
    case "cmd":
      guard let cmd = SyncProtocol.parseCommand(msg) else { return }
      if cmd.action == "followHost" {
        let nextUrl = cmd.hostUrl ?? ""
        guard SyncProtocol.isAllowedRedirectUrl(nextUrl, expectedPeerHostUrl: entry.peer.hostUrl) else {
          return
        }
        let redirDict: [String: Any] = [
          "type": "redirect",
          "hostUrl": nextUrl,
          "quickToken": SyncProtocol.normalizeCode(cmd.quickToken ?? ""),
          "hostName": String((cmd.hostName ?? "").prefix(32))
        ]
        if let redirText = SyncProtocol.jsonString(redirDict) {
          for (otherId, other) in clients where otherId != cid {
            sendText(redirText, to: other.conn)
          }
        }
      }
      let peer = entry.peer
      DispatchQueue.main.async { [weak self] in self?.onCommand?(cmd, peer) }
    default:
      break
    }
  }

  private func startBeaconLocked() {
    let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
    guard fd >= 0 else { return }
    var yes: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size))
    beaconFd = fd
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now(), repeating: 1.8)
    timer.setEventHandler { [weak self] in self?.sendBeaconLocked() }
    beaconTimer = timer
    timer.resume()
  }

  func sendBeaconNow() {
    queue.async { self.sendBeaconLocked() }
  }

  private func sendBeaconLocked() {
    guard running, beaconFd >= 0 else { return }
    let payload: [String: Any] = [
      "magic": syncMagic,
      "hostId": hostId,
      "hostName": hostName,
      "platform": "ios",
      "ip": lanIp,
      "port": boundPort,
      "quickToken": allowLanQuick ? roomCode : "",
      "trackTitle": latestState?.track?.title ?? "",
      "playing": latestState?.playing ?? false
    ]
    guard let text = SyncProtocol.jsonString(payload), let data = text.data(using: .utf8) else { return }
    for b in lanBroadcasts {
      SyncProtocol.sendUdpPacket(data, host: b, port: syncDiscoveryPort, sockFd: beaconFd)
    }
  }

  func publishState(_ state: SyncRoomStateDto) {
    queue.async {
      let stamped = SyncRoomStateDto(
        revision: state.revision,
        hostId: self.hostId,
        hostName: self.hostName,
        playing: state.playing,
        track: state.track,
        queue: state.queue,
        currentIndex: state.currentIndex,
        positionMs: state.positionMs,
        positionAtMs: state.positionAtMs > 0 ? state.positionAtMs : SyncProtocol.nowMs(),
        playMode: state.playMode,
        heartbeat: state.heartbeat,
        fmActive: state.fmActive,
        fmChannelId: state.fmChannelId,
        quality: state.quality,
        liked: state.liked,
        likeSync: state.likeSync,
        volume: state.volume
      )
      self.latestState = stamped
      guard self.running else { return }
      let dict: [String: Any] = [
        "type": "state",
        "serverNowMs": SyncProtocol.nowMs(),
        "state": SyncProtocol.stateDict(stamped)
      ]
      guard let text = SyncProtocol.jsonString(dict) else { return }
      for entry in self.clients.values { self.sendText(text, to: entry.conn) }
    }
  }

  func stop() {
    queue.async { self.stopLocked() }
  }

  private func stopLocked() {
    running = false
    beaconTimer?.cancel()
    beaconTimer = nil
    if beaconFd >= 0 {
      close(beaconFd)
      beaconFd = -1
    }
    for entry in clients.values { entry.conn.cancel() }
    clients.removeAll()
    listener?.cancel()
    listener = nil
  }
}

final class IOSSyncClient {
  private let clientId = "ios-\(Int(Date().timeIntervalSince1970) % 1_000_000)"
  private let queue = DispatchQueue(label: "com.youtiaomusic.syncclient")
  private var discoveryFd: Int32 = -1
  private var discoveryRunning = false
  private var pruneTimer: DispatchSourceTimer?
  private var discovered: [String: SyncDiscoveredHostDto] = [:]
  private var onDiscoveryChange: (([SyncDiscoveredHostDto]) -> Void)?
  private var selfHostId = ""
  private var selfHostUrl = ""
  private var selfQuickToken = ""
  private var probeBroadcasts = ["255.255.255.255"]
  private var onProbe: (() -> Void)?

  private var wsTask: URLSessionWebSocketTask?
  private var pingTimer: DispatchSourceTimer?
  private var reconnectAttempt = 0
  private var intentionalClose = true
  private var connected = false
  private var activeUrl = ""
  private var activeToken = ""
  private var activeName = "iPhone"
  private var listenTogether = false
  private var pendingInitCmd: SyncCommandDto?
  private var hasClockSample = false
  private var clockOffsetMs: Int64 = 0
  private var rttMs: Int64 = 0

  var onConnected: ((String) -> Void)?
  var onDisconnected: ((String, Bool) -> Void)?
  var onState: ((SyncRoomStateDto, Int64) -> Void)?
  var onPeers: (([SyncPeerDto]) -> Void)?
  var onMetrics: ((Int64, Int64) -> Void)?
  var onRedirect: ((String, String, String) -> Void)?

  func setSelfHost(_ hostId: String, onProbe: (() -> Void)?) {
    queue.async {
      self.selfHostId = hostId
      self.onProbe = onProbe
    }
  }

  func setSelfAdvertise(hostUrl: String, quickToken: String, broadcasts: [String]) {
    queue.async {
      self.selfHostUrl = hostUrl
      self.selfQuickToken = quickToken
      self.probeBroadcasts = broadcasts.isEmpty ? ["255.255.255.255"] : broadcasts
    }
  }

  func startDiscovery(onChange: @escaping ([SyncDiscoveredHostDto]) -> Void) {
    queue.async {
      self.onDiscoveryChange = onChange
      if self.discoveryRunning && self.discoveryFd >= 0 {
        self.sendProbeLocked()
        let list = self.sortedDiscovered()
        DispatchQueue.main.async { onChange(list) }
        return
      }
      let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
      guard fd >= 0 else { return }
      var yes: Int32 = 1
      setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
      setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &yes, socklen_t(MemoryLayout<Int32>.size))
      setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size))

      var bindAddr = sockaddr_in()
      bindAddr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
      bindAddr.sin_family = sa_family_t(AF_INET)
      bindAddr.sin_port = syncDiscoveryPort.bigEndian
      bindAddr.sin_addr.s_addr = INADDR_ANY.bigEndian
      let bound = withUnsafePointer(to: &bindAddr) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
          Darwin.bind(fd, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
      }
      guard bound == 0 else {
        close(fd)
        return
      }

      self.discoveryFd = fd
      self.discoveryRunning = true
      self.sendProbeLocked()

      let pTimer = DispatchSource.makeTimerSource(queue: self.queue)
      pTimer.schedule(deadline: .now() + 3, repeating: 3)
      pTimer.setEventHandler { [weak self] in
        guard let self else { return }
        let now = SyncProtocol.nowMs()
        let before = self.discovered.count
        self.discovered = self.discovered.filter { now - $0.value.lastSeenMs <= 9000 }
        if self.discovered.count != before {
          let list = self.sortedDiscovered()
          DispatchQueue.main.async { self.onDiscoveryChange?(list) }
        }
      }
      self.pruneTimer = pTimer
      pTimer.resume()

      DispatchQueue.global(qos: .utility).async { [weak self] in
        var buf = [UInt8](repeating: 0, count: 8192)
        while let self, self.discoveryRunning {
          var srcAddr = sockaddr_in()
          var srcLen = socklen_t(MemoryLayout<sockaddr_in>.size)
          let count = withUnsafeMutablePointer(to: &srcAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
              recvfrom(fd, &buf, buf.count, 0, saPtr, &srcLen)
            }
          }
          if count <= 0 { break }
          let data = Data(buf[0..<count])
          var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
          inet_ntop(AF_INET, &srcAddr.sin_addr, &ipBuf, socklen_t(INET_ADDRSTRLEN))
          let srcIp = String(cString: ipBuf)
          self.queue.async { self.handleDiscoveryData(data, srcIp: srcIp) }
        }
      }
    }
  }

  func sendProbe() {
    queue.async { self.sendProbeLocked() }
  }

  private func sendProbeLocked() {
    guard discoveryFd >= 0 else { return }
    let payload: [String: Any] = ["magic": syncMagic, "kind": "probe", "senderId": clientId]
    guard let text = SyncProtocol.jsonString(payload), let data = text.data(using: .utf8) else { return }
    for b in probeBroadcasts {
      SyncProtocol.sendUdpPacket(data, host: b, port: syncDiscoveryPort, sockFd: discoveryFd)
    }
  }

  private func handleDiscoveryData(_ data: Data, srcIp: String) {
    guard SyncProtocol.isPrivateLanHost(srcIp),
          let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          (obj["magic"] as? String) == syncMagic else { return }
    if (obj["kind"] as? String) == "probe" {
      if (obj["senderId"] as? String) != clientId { onProbe?() }
      return
    }
    let hostId = obj["hostId"] as? String ?? ""
    guard !hostId.isEmpty, hostId != selfHostId else { return }
    let ipRaw = obj["ip"] as? String ?? ""
    let ip = (!ipRaw.isEmpty && ipRaw != "127.0.0.1") ? ipRaw : srcIp
    let port = (obj["port"] as? NSNumber)?.intValue ?? Int(syncDefaultPort)
    guard SyncProtocol.isPrivateLanHost(ip) else { return }
    let validPort = (1...65535).contains(port) ? port : Int(syncDefaultPort)
    let host = SyncDiscoveredHostDto(
      hostId: hostId,
      hostName: (obj["hostName"] as? String)?.isEmpty == false ? (obj["hostName"] as? String ?? ip) : ip,
      platform: (obj["platform"] as? String)?.isEmpty == false ? (obj["platform"] as? String ?? "desktop") : "desktop",
      address: ip,
      port: validPort,
      wsUrl: "ws://\(ip):\(validPort)/sync",
      quickToken: SyncProtocol.normalizeCode(obj["quickToken"] as? String ?? ""),
      trackTitle: obj["trackTitle"] as? String ?? "",
      playing: obj["playing"] as? Bool ?? false,
      lastSeenMs: SyncProtocol.nowMs()
    )
    discovered[hostId] = host
    let list = sortedDiscovered()
    DispatchQueue.main.async { self.onDiscoveryChange?(list) }
  }

  private func sortedDiscovered() -> [SyncDiscoveredHostDto] {
    discovered.values.sorted { $0.lastSeenMs > $1.lastSeenMs }
  }

  func connect(
    rawTarget: String,
    token: String,
    clientName: String,
    listenTogether: Bool,
    initialCmd: SyncCommandDto? = nil
  ) -> Bool {
    guard let parsed = SyncProtocol.parseTarget(rawTarget, fallbackToken: token) else { return false }
    queue.async {
      self.disconnectLocked()
      self.activeUrl = parsed.wsUrl
      self.activeToken = parsed.token
      self.activeName = clientName.isEmpty ? "iPhone" : clientName
      self.listenTogether = listenTogether
      self.pendingInitCmd = initialCmd
      self.intentionalClose = false
      self.reconnectAttempt = 0
      self.hasClockSample = false
      self.clockOffsetMs = 0
      self.rttMs = 0
      self.openSocketLocked()
    }
    return true
  }

  private func openSocketLocked() {
    guard !intentionalClose, let url = SyncProtocol.buildConnectUrl(baseWsUrl: activeUrl, token: activeToken) else { return }
    let task = URLSession.shared.webSocketTask(with: url)
    wsTask = task
    task.resume()
    connected = true
    reconnectAttempt = 0

    var hello: [String: Any] = [
      "type": "hello",
      "clientId": clientId,
      "name": activeName,
      "platform": "ios",
      "listenTogether": listenTogether
    ]
    if !selfHostUrl.isEmpty { hello["hostUrl"] = selfHostUrl }
    if !selfQuickToken.isEmpty { hello["quickToken"] = selfQuickToken }
    if let text = SyncProtocol.jsonString(hello) { sendRawLocked(text, task: task) }
    if let ping = SyncProtocol.jsonString(["type": "ping", "clientSentMs": SyncProtocol.nowMs()]) {
      sendRawLocked(ping, task: task)
    }
    if let initCmd = pendingInitCmd {
      pendingInitCmd = nil
      if let text = SyncProtocol.jsonString(SyncProtocol.commandDict(initCmd)) {
        sendRawLocked(text, task: task)
      }
    }

    pingTimer?.cancel()
    let pt = DispatchSource.makeTimerSource(queue: queue)
    pt.schedule(deadline: .now() + 4, repeating: 4)
    pt.setEventHandler { [weak self, weak task] in
      guard let self, let task, self.wsTask === task, self.connected,
            let ping = SyncProtocol.jsonString(["type": "ping", "clientSentMs": SyncProtocol.nowMs()]) else { return }
      self.sendRawLocked(ping, task: task)
    }
    pingTimer = pt
    pt.resume()

    DispatchQueue.main.async { [weak self] in self?.onConnected?("") }
    receiveNextLocked(task: task)
  }

  private func receiveNextLocked(task: URLSessionWebSocketTask) {
    task.receive { [weak self] result in
      guard let self else { return }
      self.queue.async {
        guard self.wsTask === task else { return }
        switch result {
        case .success(let message):
          switch message {
          case .string(let text): self.handleMessageLocked(text)
          case .data(let data):
            if let text = String(data: data, encoding: .utf8) { self.handleMessageLocked(text) }
          @unknown default: break
          }
          self.receiveNextLocked(task: task)
        case .failure:
          self.wsTask = nil
          self.connected = false
          self.pingTimer?.cancel()
          self.pingTimer = nil
          guard !self.intentionalClose else { return }
          self.scheduleReconnectLocked("????????????")
        }
      }
    }
  }

  private func scheduleReconnectLocked(_ reason: String) {
    reconnectAttempt += 1
    if reconnectAttempt > 2 {
      intentionalClose = true
      activeUrl = ""
      DispatchQueue.main.async { [weak self] in self?.onDisconnected?("协同连接已断开，已自动切回本机并暂停播放", false) }
      return
    }
    DispatchQueue.main.async { [weak self] in self?.onDisconnected?(reason, true) }
    let delaySec = 0.8 * Double(reconnectAttempt)
    queue.asyncAfter(deadline: .now() + delaySec) { [weak self] in
      guard let self, !self.intentionalClose else { return }
      self.openSocketLocked()
    }
  }

  private func handleMessageLocked(_ raw: String) {
    guard let data = raw.data(using: .utf8),
          let msg = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let type = msg["type"] as? String else { return }
    switch type {
    case "welcome":
      let hostName = msg["hostName"] as? String ?? ""
      let serverNow = (msg["serverNowMs"] as? NSNumber)?.int64Value ?? 0
      if !hasClockSample && serverNow > 0 {
        clockOffsetMs = serverNow - SyncProtocol.nowMs()
      }
      if !hostName.isEmpty { DispatchQueue.main.async { self.onConnected?(hostName) } }
      let peers = SyncProtocol.parsePeers(msg["peers"])
      DispatchQueue.main.async { self.onPeers?(peers) }
      if let state = SyncProtocol.parseState(msg["state"]) {
        let offset = clockOffsetMs
        DispatchQueue.main.async { self.onState?(state, offset) }
      }
    case "state":
      if let state = SyncProtocol.parseState(msg["state"]) {
        let offset = clockOffsetMs
        DispatchQueue.main.async { self.onState?(state, offset) }
      }
    case "peers":
      let peers = SyncProtocol.parsePeers(msg["peers"])
      DispatchQueue.main.async { self.onPeers?(peers) }
    case "redirect":
      let nextUrl = msg["hostUrl"] as? String ?? ""
      let nextToken = SyncProtocol.normalizeCode(msg["quickToken"] as? String ?? "")
      let nextName = msg["hostName"] as? String ?? ""
      if !nextUrl.isEmpty && SyncProtocol.isAllowedRedirectUrl(nextUrl) {
        DispatchQueue.main.async { self.onRedirect?(nextUrl, nextToken, nextName) }
      }
    case "pong":
      let sent = (msg["clientSentMs"] as? NSNumber)?.int64Value ?? 0
      let serverNow = (msg["serverNowMs"] as? NSNumber)?.int64Value ?? 0
      if sent > 0 && serverNow > 0 {
        let recv = SyncProtocol.nowMs()
        let rtt = max(0, recv - sent)
        let sampleOffset = serverNow + rtt / 2 - recv
        if !hasClockSample {
          clockOffsetMs = sampleOffset
          rttMs = rtt
          hasClockSample = true
        } else {
          clockOffsetMs = Int64(Double(clockOffsetMs) * 0.7 + Double(sampleOffset) * 0.3)
          rttMs = Int64(Double(rttMs) * 0.7 + Double(rtt) * 0.3)
        }
        let off = clockOffsetMs
        let r = rttMs
        DispatchQueue.main.async { self.onMetrics?(off, r) }
      }
    default:
      break
    }
  }

  private func sendRawLocked(_ text: String, task: URLSessionWebSocketTask) {
    task.send(.string(text)) { _ in }
  }

  func sendCommand(_ cmd: SyncCommandDto) {
    queue.async {
      guard let task = self.wsTask, self.connected,
            let text = SyncProtocol.jsonString(SyncProtocol.commandDict(cmd)) else { return }
      self.sendRawLocked(text, task: task)
    }
  }

  func setListenTogether(_ enabled: Bool) {
    queue.async {
      self.listenTogether = enabled
      guard let task = self.wsTask, self.connected,
            let text = SyncProtocol.jsonString(["type": "listenMode", "listenTogether": enabled]) else { return }
      self.sendRawLocked(text, task: task)
    }
  }

  func disconnect() {
    queue.async { self.disconnectLocked() }
  }

  private func disconnectLocked() {
    intentionalClose = true
    connected = false
    pendingInitCmd = nil
    pingTimer?.cancel()
    pingTimer = nil
    wsTask?.cancel(with: .normalClosure, reason: nil)
    wsTask = nil
  }
}
