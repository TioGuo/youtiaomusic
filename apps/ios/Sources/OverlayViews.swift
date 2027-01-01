import SwiftUI
import UIKit
import WebKit

struct QualityPickerSheet: View {
  @ObservedObject var model: Player

  var body: some View {
    NavigationStack {
      List {
        ForEach(AudioQuality.allCases, id: \.self) { q in
          Button {
            model.qualitySheetOpen = false
            if model.playQuality != q { model.setPlayQuality(q) }
          } label: {
            HStack {
              VStack(alignment: .leading, spacing: 2) {
                Text(q.label)
                  .font(.body.weight(model.playQuality == q ? .bold : .medium))
                  .foregroundStyle(model.playQuality == q ? model.palette.accent : .primary)
                Text(q.subtitle)
                  .font(.caption)
                  .foregroundStyle(.secondary)
              }
              Spacer()
              if model.playQuality == q {
                Image(systemName: "checkmark").foregroundStyle(model.palette.accent)
              }
            }
          }
        }
      }
      .navigationTitle("选择播放音质")
      .navigationBarTitleDisplayMode(.inline)
    }
  }
}

struct NeteaseLoginWebView: UIViewRepresentable {
  let onCookies: (String) -> Void

  func makeCoordinator() -> Coordinator { Coordinator(onCookies: onCookies) }

  func makeUIView(context: Context) -> WKWebView {
    let config = WKWebViewConfiguration()
    let webView = WKWebView(frame: .zero, configuration: config)
    webView.navigationDelegate = context.coordinator
    if let url = URL(string: "https://y.music.163.com/m/login") {
      webView.load(URLRequest(url: url))
    }
    return webView
  }

  func updateUIView(_ uiView: WKWebView, context: Context) {}

  final class Coordinator: NSObject, WKNavigationDelegate {
    let onCookies: (String) -> Void
    init(onCookies: @escaping (String) -> Void) { self.onCookies = onCookies }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
      webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
        let joined = cookies
          .filter { $0.domain.contains("music.163.com") }
          .map { "\($0.name)=\($0.value)" }
          .joined(separator: "; ")
        let normalized = Catalog.normalizeAuthCookie(joined)
        if !normalized.isEmpty {
          DispatchQueue.main.async { self.onCookies(normalized) }
        }
      }
    }
  }
}

struct QrLoginSheet: View {
  @ObservedObject var model: Player
  private let tabs = ["验证码", "网页", "扫码", "Cookie"]

  var body: some View {
    VStack(spacing: 14) {
      Text("登录网易云音乐").font(.title3.bold()).foregroundStyle(Color.adaptiveInk)

      HStack(spacing: 6) {
        ForEach(Array(tabs.enumerated()), id: \.offset) { idx, label in
          Button { model.switchLoginTab(idx) } label: {
            Text(label)
              .font(.caption.bold())
              .foregroundStyle(model.loginTab == idx ? AppTheme.onAccent : AppTheme.textBody)
              .frame(maxWidth: .infinity)
              .padding(.vertical, 8)
              .background(model.loginTab == idx ? model.palette.accent : Color.adaptiveInk.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
          }
        }
      }

      if model.loginTab == 0 {
        VStack(spacing: 12) {
          TextField("输入 11 位中国大陆手机号", text: $model.phoneInput)
            .keyboardType(.phonePad)
            .padding(12)
            .background(Color.adaptiveInk.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
          HStack(spacing: 8) {
            TextField("短信验证码", text: $model.captchaInput)
              .keyboardType(.numberPad)
              .padding(12)
              .background(Color.adaptiveInk.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            Button(model.smsCooldown > 0 ? "\(model.smsCooldown)s" : "获取验证码") {
              model.requestSmsCode()
            }
            .disabled(model.smsCooldown > 0 || model.loginBusy)
            .font(.caption.bold())
            .foregroundStyle(AppTheme.onAccent)
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(model.smsCooldown > 0 ? Color.adaptiveInk.opacity(0.2) : model.palette.accent, in: RoundedRectangle(cornerRadius: 12))
          }
          Button(model.loginBusy ? "正在登录…" : "验证码登录") { model.submitSmsLogin() }
            .disabled(model.loginBusy)
            .font(.subheadline.bold())
            .foregroundStyle(AppTheme.onAccent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(model.palette.accent, in: RoundedRectangle(cornerRadius: 14))
          Text("若遇滑块验证，可切到「网页」直接完成官方登录")
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
      } else if model.loginTab == 1 {
        VStack(spacing: 10) {
          NeteaseLoginWebView { cookie in
            Task { await model.completeLoginWithCookie(cookie) }
          }
          .frame(height: 360)
          .clipShape(RoundedRectangle(cornerRadius: 16))

          Button("我已完成登录 · 同步账号") {
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
              let joined = cookies
                .filter { $0.domain.contains("music.163.com") }
                .map { "\($0.name)=\($0.value)" }
                .joined(separator: "; ")
              let normalized = Catalog.normalizeAuthCookie(joined)
              Task { @MainActor in
                if normalized.isEmpty {
                  model.loginError = "暂未检测到登录状态，请先在网页中完成登录"
                } else {
                  await model.completeLoginWithCookie(normalized)
                }
              }
            }
          }
          .font(.subheadline.bold())
          .foregroundStyle(AppTheme.onAccent)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 11)
          .background(model.palette.accent, in: RoundedRectangle(cornerRadius: 14))
        }
      } else if model.loginTab == 2 {
        VStack(spacing: 14) {
          ZStack {
            RoundedRectangle(cornerRadius: 20).fill(Color.white).frame(width: 210, height: 210)
            if !model.qrUrl.isEmpty, let img = QrCodeRenderer.render(model.qrUrl) {
              Image(uiImage: img)
                .interpolation(.none)
                .resizable()
                .frame(width: 186, height: 186)
            } else {
              ProgressView().tint(model.palette.accent)
            }
          }
          Text(model.qrStatus).font(.footnote).foregroundStyle(AppTheme.textBody).multilineTextAlignment(.center)
          Button(model.qrExpired ? "刷新二维码" : "重新生成") { model.startQrFlow() }
            .buttonStyle(.borderedProminent)
        }
      } else {
        VStack(spacing: 12) {
          TextEditor(text: $model.cookieInput)
            .frame(height: 110)
            .padding(8)
            .scrollContentBackground(.hidden)
            .background(Color.adaptiveInk.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
          Text("粘贴 MUSIC_U 值或完整网易云 Cookie").font(.caption2).foregroundStyle(.secondary)
          Button(model.loginBusy ? "正在验证…" : "导入并登录") { model.submitCookieLogin() }
            .disabled(model.loginBusy)
            .font(.subheadline.bold())
            .foregroundStyle(AppTheme.onAccent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(model.palette.accent, in: RoundedRectangle(cornerRadius: 14))
        }
      }

      if !model.loginError.isEmpty {
        Text(model.loginError).font(.caption).foregroundStyle(.red).multilineTextAlignment(.center)
      }
      Spacer()
    }
    .padding(20)
  }
}

struct SettingsSheet: View {
  @ObservedObject var model: Player

  var body: some View {
    NavigationStack {
      Form {
        Section("账号") {
          HStack {
            VStack(alignment: .leading) {
              Text(model.account?.nickname ?? "未登录（游客模式）").font(.headline)
              Text(model.account != nil ? "已登录网易云账号" : "扫码同步每日推荐、歌单与红心")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if model.account != nil {
              Button("退出", role: .destructive) { model.logout() }
            } else {
              Button("扫码登录") { model.openQrLogin() }
            }
          }
        }
        Section("外观") {
          Picker("外观主题", selection: Binding(get: { model.themeMode }, set: { model.setThemeMode($0) })) {
            Text("跟随系统").tag("system")
            Text("浅色").tag("light")
            Text("深色").tag("dark")
          }
          .pickerStyle(.segmented)
        }
        Section("音质设置") {
          Picker("默认播放音质", selection: Binding(get: { model.playQuality }, set: { model.setPlayQuality($0) })) {
            ForEach(AudioQuality.allCases, id: \.self) { q in Text(q.label).tag(q) }
          }
          Picker("默认下载音质", selection: Binding(get: { model.downloadQuality }, set: { model.setDownloadQuality($0) })) {
            ForEach(AudioQuality.allCases, id: \.self) { q in Text(q.label).tag(q) }
          }
        }
        Section("歌词显示") {
          Toggle("显示译文", isOn: Binding(get: { model.showTranslation }, set: { _ in model.toggleTranslation() }))
          Toggle("显示罗马音", isOn: Binding(get: { model.showRomanization }, set: { _ in model.toggleRomanization() }))
        }
        Section("播放体验") {
          Toggle(isOn: $model.autoMix) {
            VStack(alignment: .leading, spacing: 2) {
              Text("AutoMix 智能衔接")
              Text("内置四轨分轨（鼓/贝斯/人声/其他）独立换手").font(.caption2).foregroundStyle(AppTheme.textMuted)
            }
          }
          Toggle("自动顺滑排歌", isOn: Binding(get: { model.autoSmartOrder }, set: { model.setAutoSmartOrder($0) }))
          Picker("平滑淡入淡出", selection: Binding(get: { model.fadeWindow }, set: { model.setFadeSeconds($0) })) {
            if !model.autoMix { Text("关闭").tag(0) }
            Text("2 秒").tag(2)
            Text("4 秒").tag(4)
            Text("6 秒").tag(6)
          }
          Picker("播放倍速", selection: Binding(get: { model.playbackSpeed }, set: { model.setPlaybackSpeed($0) })) {
            Text("0.75x").tag(Float(0.75))
            Text("1.0x").tag(Float(1.0))
            Text("1.25x").tag(Float(1.25))
            Text("1.5x").tag(Float(1.5))
          }
        }
        Section("定时关闭") {
          Picker(model.sleepTimerBadge().isEmpty ? "定时停止播放" : "剩余 \(model.sleepTimerBadge())", selection: Binding(get: { model.sleepMode }, set: { model.setSleepTimer($0) })) {
            Text("关闭").tag("off")
            Text("15 分钟").tag("15")
            Text("30 分钟").tag("30")
            Text("60 分钟").tag("60")
            Text("播完本首后").tag("track")
          }
        }
        Section("本地缓存") {
          HStack {
            VStack(alignment: .leading, spacing: 2) {
              Text("歌词与离线音频")
              Text("歌词 \(formatBytes(model.lyricCacheBytes)) · 离线 \(formatBytes(model.totalDownloadBytes()))")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Button("清理歌词") { model.clearLyricCache() }
          }
        }
      }
      .navigationTitle("设置与账号")
      .navigationBarTitleDisplayMode(.inline)
    }
  }
}

struct CreatePlaylistSheet: View {
  @ObservedObject var model: Player
  @State private var name = ""
  @State private var isPrivate = false

  var body: some View {
    NavigationStack {
      Form {
        TextField("输入歌单名称（最多 40 字）", text: $name)
        Toggle("设为隐私歌单", isOn: $isPrivate)
      }
      .navigationTitle("新建歌单")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("取消") { model.createPlaylistOpen = false }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(model.playlistActionBusy ? "创建中…" : "创建") {
            model.submitCreatePlaylist(name: name, isPrivate: isPrivate)
          }
          .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.playlistActionBusy)
        }
      }
    }
  }
}

struct PlaylistPickerSheet: View {
  @ObservedObject var model: Player
  let song: Song?
  let batch: [Song]

  var body: some View {
    let created = model.userPlaylists.filter { $0.group == "created" }
    NavigationStack {
      List {
        if created.isEmpty {
          Text("还没有自建歌单，点右上角「新建」创建一个").foregroundStyle(.secondary)
        } else {
          ForEach(created) { pl in
            Button {
              if !batch.isEmpty { model.addBatchToPlaylist(pl, songs: batch) }
              else if let song { model.addSongToPlaylist(pl, song: song) }
            } label: {
              HStack(spacing: 12) {
                CoverImage(url: pl.cover, size: 44, radius: 8)
                VStack(alignment: .leading, spacing: 2) {
                  Text(pl.name).foregroundStyle(.primary)
                  Text(pl.subtitle).font(.caption).foregroundStyle(.secondary)
                }
              }
            }
          }
        }
      }
      .navigationTitle(batch.isEmpty ? "添加到歌单" : "添加 \(batch.count) 首到歌单")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("关闭") {
            model.playlistPickerSong = nil
            model.playlistPickerBatch = []
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("新建") {
            model.playlistPickerSong = nil
            model.playlistPickerBatch = []
            model.createPlaylistOpen = true
          }
        }
      }
    }
  }
}

struct SyncDeviceSheet: View {
  @ObservedObject var model: Player
  @State private var showAdvanced = false

  private var isRemote: Bool {
    model.syncRole == "client" && (model.syncConnected || model.syncConnecting)
  }

  private var allRemoteDevices: [SyncDiscoveredHostDto] {
    var out: [SyncDiscoveredHostDto] = []
    var seen = Set<String>()
    for h in model.syncDiscovered where h.wsUrl != model.syncHostUrl && seen.insert(h.wsUrl).inserted {
      out.append(h)
    }
    for p in model.syncPeers where !p.hostUrl.isEmpty && p.hostUrl != model.syncHostUrl && seen.insert(p.hostUrl).inserted {
      out.append(SyncDiscoveredHostDto(
        hostId: "peer-\(p.id)",
        hostName: p.name,
        platform: p.platform,
        address: p.hostUrl,
        port: Int(syncDefaultPort),
        wsUrl: p.hostUrl,
        quickToken: p.quickToken,
        trackTitle: p.listenTogether ? "一起听中" : "已连接",
        playing: false,
        lastSeenMs: SyncProtocol.nowMs()
      ))
    }
    if isRemote && !model.syncActiveRemoteUrl.isEmpty && model.syncActiveRemoteUrl != model.syncHostUrl && seen.insert(model.syncActiveRemoteUrl).inserted {
      out.append(SyncDiscoveredHostDto(
        hostId: "active-remote",
        hostName: model.syncHostName.isEmpty ? model.syncActiveRemoteUrl : model.syncHostName,
        platform: "desktop",
        address: model.syncActiveRemoteUrl,
        port: Int(syncDefaultPort),
        wsUrl: model.syncActiveRemoteUrl,
        quickToken: model.syncCodeInput,
        trackTitle: model.syncRemoteState?.track?.title ?? "",
        playing: model.syncRemoteState?.playing ?? false,
        lastSeenMs: SyncProtocol.nowMs()
      ))
    }
    return out
  }

  private func platformLabel(_ p: String) -> String {
    switch p {
    case "harmony": return "鸿蒙"
    case "android": return "Android"
    case "ios": return "iOS"
    default: return "桌面端"
    }
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          Button {
            if isRemote { model.handoffSyncToLocal(pauseHost: true) }
            else { model.syncOpen = false }
          } label: {
            HStack(spacing: 12) {
              Image(systemName: "iphone")
                .font(.title3)
                .foregroundStyle(!isRemote ? .green : .secondary)
              VStack(alignment: .leading, spacing: 2) {
                Text("此设备（本机）")
                  .font(.subheadline.bold())
                  .foregroundStyle(!isRemote ? .green : .primary)
                Text(!isRemote ? (model.selected.map { "正在播放：\($0.name)" } ?? "准备就绪") : "点击将当前播放切回此设备")
                  .font(.caption)
                  .foregroundStyle(.secondary)
                  .lineLimit(1)
              }
              Spacer()
              Text(!isRemote ? "当前主设备" : "切回本机")
                .font(.caption2.bold())
                .foregroundStyle(!isRemote ? .green : model.palette.accent)
            }
          }

          ForEach(allRemoteDevices) { host in
            let active = isRemote && model.syncActiveRemoteUrl == host.wsUrl
            Button {
              if host.quickToken.isEmpty { showAdvanced = true }
              model.switchToDevice(host)
            } label: {
              HStack(spacing: 12) {
                Image(systemName: host.platform == "desktop" ? "laptopcomputer" : "smartphone")
                  .font(.title3)
                  .foregroundStyle(active ? .green : model.palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                  Text(host.hostName)
                    .font(.subheadline.bold())
                    .foregroundStyle(active ? .green : .primary)
                    .lineLimit(1)
                  Text("\(platformLabel(host.platform)) · \(host.trackTitle.isEmpty ? "同 Wi-Fi 待命" : "正在播：\(host.trackTitle)")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer()
                Text(active ? "当前主设备" : (host.quickToken.isEmpty ? "输码连接" : "设为主设备"))
                  .font(.caption2.bold())
                  .foregroundStyle(active ? .green : model.palette.accent)
              }
            }
          }

          if allRemoteDevices.isEmpty {
            Text("同 Wi-Fi 下打开电脑端或其他手机端油条音乐，会自动出现在这里，点一下即可切换主设备。")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        } header: {
          HStack {
            Text("可用设备（点击即可切换主设备）")
            Spacer()
            Button("刷新") { model.refreshSyncDiscovery() }.font(.caption)
          }
        }

        if isRemote {
          Section("播放输出") {
            Picker("输出模式", selection: Binding(
              get: { model.syncListenTogether },
              set: { model.toggleSyncListenTogether($0) }
            )) {
              Text("仅主设备出声").tag(false)
              Text("多端一起听").tag(true)
            }
            .pickerStyle(.segmented)

            Button("退出并本机独立续播") { model.handoffSyncToLocal(pauseHost: false) }
            Button("断开连接", role: .destructive) { model.disconnectSyncClientOnly(silent: false) }
          }
        }

        if !model.syncError.isEmpty {
          Section {
            Text(model.syncError).font(.caption).foregroundStyle(.red)
          }
        }

        Section {
          DisclosureGroup("二维码配对 / 局域网设置", isExpanded: $showAdvanced) {
            Toggle("允许同 Wi-Fi 设备发现本机", isOn: Binding(
              get: { model.syncLocalHostReady },
              set: { if $0 { model.startSyncHost(silent: false) } else { model.stopSyncHost(silent: false) } }
            ))
            Toggle("同 Wi-Fi 免输配对码一键切换", isOn: Binding(
              get: { model.syncHostAllowLanQuick },
              set: {
                model.syncHostAllowLanQuick = $0
                if model.syncLocalHostReady { model.startSyncHost(silent: true) }
              }
            ))
            if model.syncLocalHostReady && !model.syncHostShareLink.isEmpty {
              HStack(spacing: 12) {
                if let img = QrCodeRenderer.render(model.syncHostShareLink) {
                  Image(uiImage: img)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 88, height: 88)
                    .padding(6)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
                }
                VStack(alignment: .leading, spacing: 4) {
                  Text("配对码：\(model.syncHostRoomCode)").font(.headline.monospacedDigit())
                  Text(model.syncHostUrl).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                  Button("复制配对口令") { model.copySyncShareLink() }.font(.caption)
                }
              }
            }
            TextField("局域网 IP:端口 / 粘贴配对口令", text: $model.syncTargetInput)
              .textInputAutocapitalization(.never)
              .autocorrectionDisabled()
            HStack {
              TextField("6 位配对码", text: $model.syncCodeInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
              Button("连接") { model.connectSync() }
                .buttonStyle(.borderedProminent)
            }
          }
        }
      }
      .navigationTitle("选择播放设备")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("关闭") { model.syncOpen = false }
        }
      }
    }
  }
}
