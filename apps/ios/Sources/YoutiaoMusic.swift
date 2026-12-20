import SwiftUI

@main
struct YoutiaoMusic: App {
  @StateObject private var model = Player()

  var body: some Scene {
    WindowGroup {
      RootShell(model: model)
        .preferredColorScheme(model.preferredColorScheme)
        .tint(model.palette.accent)
    }
  }
}

struct RootShell: View {
  @ObservedObject var model: Player
  @Environment(\.horizontalSizeClass) private var hSize

  var body: some View {
    let wide = hSize == .regular
    ZStack(alignment: .top) {
      AppTheme.bgPrimary.ignoresSafeArea()

      if wide {
        HStack(spacing: 0) {
          MainBrowser(model: model, wide: true)
          Divider().overlay(Color.adaptiveInk.opacity(0.14))
          NowPlayingStage(model: model, isSplitPane: true)
            .frame(width: 420)
        }
      } else {
        MainBrowser(model: model, wide: false)
          .fullScreenCover(isPresented: $model.expanded) {
            NowPlayingStage(model: model, isSplitPane: false)
          }
      }

      if !model.banner.isEmpty {
        Text(model.banner)
          .font(.subheadline.weight(.medium))
          .foregroundStyle(Color.adaptiveInk)
          .padding(.horizontal, 16)
          .padding(.vertical, 9)
          .background(.ultraThinMaterial, in: Capsule())
          .overlay(Capsule().stroke(Color.adaptiveInk.opacity(0.24), lineWidth: 0.8))
          .padding(.top, 10)
          .transition(.move(edge: .top).combined(with: .opacity))
      }
    }
    .sheet(isPresented: $model.settingsOpen) {
      SettingsSheet(model: model)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
    .sheet(isPresented: Binding(
      get: { model.syncOpen && (hSize == .regular || !model.expanded) },
      set: { if !$0 { model.syncOpen = false } }
    )) {
      SyncDeviceSheet(model: model)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
    .sheet(isPresented: $model.qrOpen, onDismiss: { model.closeQrLogin() }) {
      QrLoginSheet(model: model)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
    .sheet(isPresented: $model.createPlaylistOpen) {
      CreatePlaylistSheet(model: model)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
    .sheet(isPresented: Binding(
      get: { model.playlistPickerSong != nil || !model.playlistPickerBatch.isEmpty },
      set: { if !$0 { model.playlistPickerSong = nil; model.playlistPickerBatch = [] } }
    )) {
      PlaylistPickerSheet(model: model, song: model.playlistPickerSong, batch: model.playlistPickerBatch)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
    .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.banner)
  }
}

struct MainBrowser: View {
  @ObservedObject var model: Player
  let wide: Bool
  @Environment(\.verticalSizeClass) private var vSize
  @Namespace private var dockNamespace

  private var isLandscapePhone: Bool { !wide && vSize == .compact }

  var body: some View {
    ZStack(alignment: .bottom) {
      LinearGradient(
        colors: [model.palette.glowTop, model.palette.glowMid, AppTheme.bgPrimary],
        startPoint: .top,
        endPoint: .center
      )
      .ignoresSafeArea()

      Group {
        if let artist = model.activeArtist {
          ArtistDetailView(model: model, detail: artist, bottomPad: bottomPadding)
        } else if let playlist = model.activePlaylist {
          PlaylistDetailView(model: model, detail: playlist, bottomPad: bottomPadding)
        } else if model.activeTab == 0 {
          HomeTab(model: model, bottomPad: bottomPadding, isLandscapePhone: isLandscapePhone)
        } else {
          LibraryTab(model: model, bottomPad: bottomPadding)
        }
      }

      LinearGradient(
        colors: [Color.clear, AppTheme.bgPrimary.opacity(0.82), AppTheme.bgPrimary.opacity(0.96)],
        startPoint: .top,
        endPoint: .bottom
      )
      .frame(height: isLandscapePhone ? 84 : ((!wide && model.selected != nil) ? 196 : 124))
      .allowsHitTesting(false)
      .ignoresSafeArea(edges: .bottom)

      if isLandscapePhone {
        HStack(spacing: 10) {
          if model.selected != nil {
            FloatingGlassDock(model: model, namespace: dockNamespace, compact: true)
              .frame(width: 196)
            FloatingMiniPlayer(model: model, compact: true)
          } else {
            Spacer(minLength: 0)
            FloatingGlassDock(model: model, namespace: dockNamespace, compact: true)
              .frame(width: 220)
            Spacer(minLength: 0)
          }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
      } else {
        VStack(spacing: 10) {
          if !wide && model.selected != nil {
            FloatingMiniPlayer(model: model)
          }
          FloatingGlassDock(model: model, namespace: dockNamespace)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
      }
    }
  }

  private var bottomPadding: CGFloat {
    if isLandscapePhone { return 76 }
    return (!wide && model.selected != nil) ? 164 : 96
  }
}

struct FloatingMiniPlayer: View {
  @ObservedObject var model: Player
  var compact: Bool = false

  var body: some View {
    if let song = model.selected {
      let progress = min(1, max(0, model.elapsed / max(1, model.duration)))
      let barH: CGFloat = compact ? 54 : 62
      let radius: CGFloat = compact ? 27 : 20
      VStack(spacing: 0) {
        HStack(spacing: compact ? 8 : 10) {
          Button { model.expanded = true } label: {
            HStack(spacing: compact ? 8 : 10) {
              CoverImage(url: song.cover, size: compact ? 38 : 44, radius: compact ? 9 : 10)
              VStack(alignment: .leading, spacing: 2) {
                Text(song.name).font(.subheadline.bold()).foregroundStyle(Color.adaptiveInk).lineLimit(1)
                Text(song.artists).font(.caption).foregroundStyle(AppTheme.textSecondary).lineLimit(1)
              }
              Spacer()
            }
          }
          Button { model.toggleLike(song) } label: {
            Image(systemName: model.isLiked(song.id) ? "heart.fill" : "heart")
              .foregroundStyle(model.isLiked(song.id) ? model.palette.accent : Color.adaptiveInk)
              .frame(width: 32, height: 32)
          }
          Button { model.togglePlay() } label: {
            Image(systemName: model.playing ? "pause.fill" : "play.fill")
              .foregroundStyle(Color.adaptiveInk)
              .frame(width: compact ? 32 : 36, height: compact ? 32 : 36)
              .background(Color.adaptiveInk.opacity(0.16), in: Circle())
          }
          Button { model.stepTrack(1) } label: {
            Image(systemName: "forward.end.fill").foregroundStyle(Color.adaptiveInk).frame(width: 32, height: 32)
          }
        }
        .padding(.horizontal, compact ? 9 : 10)
        .frame(height: barH - 3)

        GeometryReader { geo in
          ZStack(alignment: .leading) {
            Capsule().fill(Color.adaptiveInk.opacity(0.15))
            Capsule().fill(model.palette.accent).frame(width: geo.size.width * progress)
          }
        }
        .frame(height: 2.5)
        .padding(.horizontal, 14)
      }
      .frame(height: barH)
      .background(AppTheme.bgSurface.opacity(0.76), in: RoundedRectangle(cornerRadius: radius))
      .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius))
      .overlay(RoundedRectangle(cornerRadius: radius).stroke(Color.adaptiveInk.opacity(0.24), lineWidth: 0.9))
    }
  }
}

struct FloatingGlassDock: View {
  @ObservedObject var model: Player
  let namespace: Namespace.ID
  var compact: Bool = false

  private let items: [(Int, String, String)] = [
    (0, "首页", "house.fill"),
    (1, "音乐库", "music.note.list")
  ]

  var body: some View {
    HStack(spacing: 4) {
      ForEach(items, id: \.0) { idx, title, icon in
        let active = model.activeTab == idx
        Button {
          withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
            model.activeTab = idx
            model.activePlaylist = nil
            model.activeArtist = nil
          }
        } label: {
          ZStack {
            if active {
              Capsule()
                .fill(Color.adaptiveInk.opacity(0.18))
                .matchedGeometryEffect(id: "dockPill", in: namespace)
            }
            VStack(spacing: compact ? 2 : 3) {
              Image(systemName: icon)
                .font(.system(size: compact ? 16 : 18, weight: .semibold))
                .foregroundStyle(active ? model.palette.accent : AppTheme.textSecondary)
              Text(title)
                .font(.system(size: 10, weight: active ? .bold : .medium))
                .foregroundStyle(active ? Color.adaptiveInk : AppTheme.textSecondary)
            }
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
    }
    .padding(6)
    .frame(height: compact ? 54 : 62)
    .background(AppTheme.bgSheet.opacity(0.82), in: Capsule())
    .background(.ultraThinMaterial, in: Capsule())
    .overlay(Capsule().stroke(Color.adaptiveInk.opacity(0.26), lineWidth: 0.9))
  }
}

