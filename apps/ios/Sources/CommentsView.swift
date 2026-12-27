import SwiftUI

struct CommentsView: View {
  let song: Song
  let signedIn: Bool
  @Environment(\.dismiss) private var dismiss
  @State private var page: CommentPage?
  @State private var latest = false
  @State private var busy = false
  @State private var retry: Int?
  @State private var message = ""
  @State private var draft = ""
  @State private var reply: SongComment?
  @FocusState private var editing: Bool

  private var rows: [SongComment] {
    (latest ? page?.latest : page?.hot) ?? []
  }

  var body: some View {
    NavigationStack {
      VStack(spacing: 8) {
        Text(song.name + " · " + song.artists).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        if page?.hot.isEmpty == false {
          Picker("评论排序", selection: $latest) {
            Text("热门").tag(false)
            Text("最新").tag(true)
          }.pickerStyle(.segmented).padding(.horizontal)
        }
        List {
          ForEach(rows) { row in comment(row) }
          HStack {
            Spacer()
            if busy {
              ProgressView()
            } else if let offset = retry {
              Button("加载失败，点击重试") { Task { await load(offset) } }
            } else if latest, let offset = page?.next {
              Button("加载更多") { Task { await load(offset) } }
            } else if rows.isEmpty {
              Text("还没有评论").foregroundStyle(.secondary)
            }
            Spacer()
          }.listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .id(latest)
        .scrollDismissesKeyboard(.interactively)
        if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.secondary) }
        if signedIn {
          if let target = reply {
            Button("回复 @\(target.author)  ×") { reply = nil }.font(.caption).disabled(busy)
          }
          HStack {
            TextField("写评论…", text: $draft, axis: .vertical)
              .lineLimit(1...3).textFieldStyle(.roundedBorder).focused($editing).disabled(busy)
            Text("\(draft.utf16.count)/140").font(.caption).foregroundStyle(.secondary)
            Button("发送") { Task { await send() } }
              .disabled(busy || draft.utf16.count > 140 || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }.padding(.horizontal).padding(.bottom, 8)
        } else {
          Text("登录后可发表、回复和点赞").font(.footnote).foregroundStyle(.secondary).padding(.bottom)
        }
      }
      .navigationTitle("评论 " + (page.map { String($0.total) } ?? ""))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
        ToolbarItem(placement: .primaryAction) {
          Button("刷新", systemImage: "arrow.clockwise") { Task { await load(0) } }.disabled(busy)
        }
      }
      .task { await load(0) }
    }
  }

  private func comment(_ row: SongComment) -> some View {
    HStack(alignment: .top, spacing: 12) {
      AsyncImage(url: row.avatar) { image in image.resizable().scaledToFill() }
        placeholder: { Color.secondary.opacity(0.12) }
        .frame(width: 36, height: 36).clipShape(Circle())
      VStack(alignment: .leading, spacing: 7) {
        Text(row.author).font(.subheadline.bold())
        Text(row.text).font(.body).textSelection(.enabled)
        if let quote = row.quote {
          Text(quote).font(.footnote).foregroundStyle(.secondary).padding(8)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        }
        HStack {
          Text(row.date, format: .dateTime.year().month().day().hour().minute()).foregroundStyle(.secondary)
          Spacer()
          if signedIn { Button("回复") { reply = row; editing = true } }
          Button { Task { await like(row) } } label: {
            Label(String(row.likes), systemImage: row.liked ? "hand.thumbsup.fill" : "hand.thumbsup")
          }.disabled(!signedIn)
        }.font(.caption).buttonStyle(.borderless).disabled(busy)
      }
    }.padding(.vertical, 6)
  }

  @MainActor private func load(_ offset: Int) async {
    guard !busy else { return }
    busy = true
    retry = nil
    defer { busy = false }
    do {
      let data = try await Catalog.comments(id: song.id, offset: offset)
      if offset > 0, var previous = page {
        let ids = Set(previous.latest.map(\.id))
        let more = data.latest.filter { !ids.contains($0.id) }
        previous.latest.append(contentsOf: more)
        previous.next = more.isEmpty ? nil : data.next
        page = previous
      } else {
        page = data
        if data.hot.isEmpty { latest = true }
      }
    } catch { retry = offset }
  }

  @MainActor private func like(_ row: SongComment) async {
    guard signedIn, !busy, var updated = page else { return }
    busy = true
    message = ""
    defer { busy = false }
    do {
      try await Catalog.likeComment(id: song.id, cid: row.id, liked: !row.liked)
      var changed = row
      changed.liked.toggle()
      changed.likes = max(0, row.likes + (row.liked ? -1 : 1))
      updated.hot = updated.hot.map { $0.id == row.id ? changed : $0 }
      updated.latest = updated.latest.map { $0.id == row.id ? changed : $0 }
      page = updated
    } catch { message = "点赞失败，请检查登录状态或稍后重试" }
  }

  @MainActor private func send() async {
    guard signedIn, !busy else { return }
    busy = true
    do {
      try await Catalog.postComment(id: song.id, text: draft, reply: reply?.id)
      draft = ""
      reply = nil
      editing = false
      message = "已发送，审核通过后可见"
      latest = true
      busy = false
      await load(0)
    } catch {
      message = "发送失败，请检查登录状态或评论内容"
      busy = false
    }
  }
}
