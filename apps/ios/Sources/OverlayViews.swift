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
        Section("歌词设置") {
          Picker("歌词来源", selection: Binding(get: { model.lyricSourcePref }, set: { model.setLyricSource($0) })) {
            ForEach(LyricSourcePref.allCases, id: \.self) { s in Text(s.label).tag(s) }
          }
          Toggle("显示译文", isOn: Binding(get: { model.showTranslation }, set: { _ in model.toggleTranslation() }))
          Toggle("显示罗马音", isOn: Binding(get: { model.showRomanization }, set: { _ in model.toggleRomanization() }))
        }
        Section("播放体验") {
          Toggle("AutoMix 智能衔接", isOn: $model.autoMix)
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
