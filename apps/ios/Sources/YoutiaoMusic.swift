import SwiftUI

@main
struct YoutiaoMusic: App {
  @StateObject private var model = Player()
  var body: some Scene {
    WindowGroup { Library(model: model).tint(.pink) }
  }
}

struct Library: View {
  @ObservedObject var model: Player
  @State private var expanded = false
  @Environment(\.horizontalSizeClass) private var size

  var body: some View {
    HStack {
      NavigationStack {
        List {
          if !model.message.isEmpty { Text(model.message).foregroundStyle(.secondary) }
          ForEach(model.results) { song in
            Button { model.select(song) } label: {
              HStack {
                artwork(song, 46)
                VStack(alignment: .leading) {
                  Text(song.name).foregroundColor(song.id == model.selected?.id ? .pink : .primary)
                  Text(song.artists).font(.caption).foregroundStyle(.secondary)
                }.lineLimit(1)
              }
            }
          }
        }
        .navigationTitle("油条音乐")
        .searchable(text: $model.query, prompt: "搜索歌曲、艺人")
        .onSubmit(of: .search) { model.search() }
        .safeAreaInset(edge: .bottom) {
          if let song = model.selected, size != .regular {
            HStack {
              Button { expanded = true } label: {
                HStack {
                  artwork(song, 42)
                  Text(song.name).lineLimit(1)
                  Spacer()
                  Image(systemName: "music.note.list")
                }
              }
              playButton
            }.padding().background(.ultraThinMaterial)
          }
        }
      }
      if size == .regular, let song = model.selected { details(song) }
    }
    .sheet(isPresented: $expanded) {
      if let song = model.selected { details(song).presentationDragIndicator(.visible) }
    }
  }

  private func artwork(_ song: Song, _ dimension: CGFloat) -> some View {
    AsyncImage(url: song.cover) { image in image.resizable().scaledToFill() }
      placeholder: { Color.secondary.opacity(0.1) }
      .frame(width: dimension, height: dimension).clipShape(RoundedRectangle(cornerRadius: dimension / 7))
  }

  private var playButton: some View {
    Button(action: model.toggle) { Image(systemName: model.playing ? "pause.fill" : "play.fill").frame(width: 44, height: 44) }
      .accessibilityLabel(model.playing ? "暂停" : "播放")
  }

  private func details(_ song: Song) -> some View {
    VStack(spacing: 14) {
      artwork(song, 144)
      Text(song.name).font(.title2.bold()).lineLimit(2)
      Text(song.artists).foregroundStyle(.secondary)
      ScrollView { Text(model.lyrics).lineSpacing(10).multilineTextAlignment(.center) }.id(song.id)
      Slider(value: Binding(get: { model.elapsed }, set: model.seek), in: 0...max(1, model.duration))
      HStack(spacing: 40) {
        Button { model.move(-1) } label: { Image(systemName: "backward.end.fill") }.accessibilityLabel("上一首")
        playButton
        Button { model.move(1) } label: { Image(systemName: "forward.end.fill") }.accessibilityLabel("下一首")
      }.font(.title2)
    }.padding(24).frame(maxWidth: .infinity)
  }
}
