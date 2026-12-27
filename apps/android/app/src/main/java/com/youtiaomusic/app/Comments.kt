package com.youtiaomusic.app

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import kotlinx.coroutines.launch

@Composable
internal fun CommentButton(model: MusicModel, song: Song, accent: Color) {
  var selected by remember { mutableStateOf<Song?>(null) }
  IconButton(onClick = { selected = song }, modifier = Modifier.size(38.dp)) {
    Icon(Icons.Rounded.ChatBubbleOutline, "歌曲评论", tint = appColors().textSecondary, modifier = Modifier.size(20.dp))
  }
  selected?.let { track ->
    CommentSheet(track, model.account != null, accent) { selected = null }
  }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun CommentSheet(song: Song, signedIn: Boolean, accent: Color, close: () -> Unit) {
  val colors = appColors()
  val scope = rememberCoroutineScope()
  val scroll = rememberLazyListState()
  var page by remember { mutableStateOf<CommentPage?>(null) }
  var latest by remember { mutableStateOf(false) }
  var busy by remember { mutableStateOf(false) }
  var retry by remember { mutableStateOf<Int?>(null) }
  var message by remember { mutableStateOf("") }
  var reply by remember { mutableStateOf<SongComment?>(null) }
  var draft by remember { mutableStateOf("") }

  suspend fun load(offset: Int) {
    busy = true
    retry = null
    try {
      val data = Catalog.comments(song.id, offset)
      val old = page
      if (offset == 0 || old == null) {
        page = data
        if (data.hot.isEmpty()) latest = true
        scroll.scrollToItem(0)
      } else {
        val merged = (old.latest + data.latest).distinctBy { it.id }
        page = old.copy(latest = merged, next = data.next?.takeIf { merged.size > old.latest.size })
      }
    } catch (_: Exception) {
      retry = offset
    } finally { busy = false }
  }

  fun write(block: suspend () -> Unit) {
    if (busy) return
    if (!signedIn) { message = "请先登录网易云音乐"; return }
    busy = true
    message = ""
    scope.launch {
      try { block() } catch (_: Exception) { message = "操作失败，请检查登录状态或稍后重试" }
      finally { busy = false }
    }
  }

  LaunchedEffect(song.id) { load(0) }
  ModalBottomSheet(onDismissRequest = close, sheetState = rememberBottomSheetState(initialValue = SheetValue.Hidden, enabledValues = setOf(SheetValue.Hidden, SheetValue.Expanded)),
    containerColor = colors.bgSurface, contentColor = colors.textPrimary) {
    Column(Modifier.fillMaxWidth().fillMaxHeight(0.88f).imePadding().padding(horizontal = 20.dp)) {
      Row(verticalAlignment = Alignment.CenterVertically) {
        Text("评论 " + (page?.total ?: ""), fontWeight = FontWeight.Bold, fontSize = 18.sp)
        Text(song.title, Modifier.weight(1f).padding(horizontal = 12.dp), color = colors.textMuted, maxLines = 1, overflow = TextOverflow.Ellipsis)
        IconButton(enabled = !busy, onClick = { scope.launch { load(0) } }) { Icon(Icons.Rounded.Refresh, "刷新") }
        IconButton(onClick = close) { Icon(Icons.Rounded.Close, "关闭") }
      }
      Row {
        listOf("热门", "最新").forEachIndexed { i, name ->
          TextButton(enabled = !busy && (i == 1 || !page?.hot.isNullOrEmpty()), onClick = {
            latest = i == 1
            scope.launch { scroll.scrollToItem(0) }
          }) { Text(name, color = if (latest == (i == 1)) accent else colors.textMuted) }
        }
      }
      val rows = (if (latest) page?.latest else page?.hot).orEmpty()
      LazyColumn(Modifier.weight(1f).fillMaxWidth(), state = scroll) {
        items(rows, key = { it.id }) { row ->
          Row(Modifier.padding(vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            AsyncImage(row.avatar, null, Modifier.size(36.dp).clip(CircleShape).background(colors.surfaceElevated))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
              Text(row.author, fontSize = 13.sp, fontWeight = FontWeight.Bold)
              Text(row.text, fontSize = 14.sp, lineHeight = 21.sp)
              row.quote?.let { Text(it, color = colors.textSecondary, fontSize = 13.sp, modifier = Modifier.fillMaxWidth().background(colors.surfaceCard).padding(8.dp)) }
              Row(verticalAlignment = Alignment.CenterVertically) {
                Text(row.date, Modifier.weight(1f), fontSize = 11.sp, color = colors.textMuted)
                TextButton(enabled = !busy, onClick = {
                  if (signedIn) reply = row else message = "请先登录网易云音乐"
                }) { Text("回复", color = colors.textSecondary) }
                TextButton(enabled = !busy, onClick = {
                  write {
                    Catalog.likeComment(song.id, row.id, !row.liked)
                    val updated = row.copy(liked = !row.liked, likes = (row.likes + if (row.liked) -1 else 1).coerceAtLeast(0))
                    fun update(items: List<SongComment>) = items.map { if (it.id == row.id) updated else it }
                    page = page?.let { it.copy(hot = update(it.hot), latest = update(it.latest)) }
                  }
                }) {
                  val tint = if (row.liked) accent else colors.textSecondary
                  Icon(Icons.Rounded.ThumbUp, if (row.liked) "取消点赞" else "点赞", Modifier.size(15.dp), tint = tint)
                  Text(" " + row.likes, color = tint)
                }
              }
            }
          }
          HorizontalDivider(color = colors.borderSubtle)
        }
        item {
          Box(Modifier.fillMaxWidth().padding(10.dp), contentAlignment = Alignment.Center) {
            val offset = retry ?: page?.next?.takeIf { latest }
            when {
              busy -> CircularProgressIndicator(Modifier.size(22.dp), color = accent)
              offset != null -> TextButton(onClick = { scope.launch { load(offset) } }) {
                Text(if (retry != null) "加载失败，点击重试" else "加载更多", color = accent)
              }
              rows.isEmpty() -> Text("还没有评论", color = colors.textMuted)
            }
          }
        }
      }
      if (message.isNotEmpty()) Text(message, fontSize = 12.sp, color = colors.textSecondary)
      reply?.let { TextButton(onClick = { reply = null }) { Text("回复 @" + it.author + "  ×", color = accent) } }
      if (signedIn) {
        Row(Modifier.padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
          OutlinedTextField(draft, { if (it.length <= 140) draft = it }, Modifier.weight(1f), enabled = !busy,
            placeholder = { Text("写评论…") }, maxLines = 3, colors = OutlinedTextFieldDefaults.colors(
              focusedTextColor = colors.textPrimary, unfocusedTextColor = colors.textPrimary, focusedBorderColor = accent))
          TextButton(enabled = !busy && draft.isNotBlank(), onClick = {
            write {
              Catalog.postComment(song.id, draft, reply?.id)
              draft = ""
              reply = null
              message = "已发送，审核通过后可见"
              latest = true
              load(0)
            }
          }) { Text("发送", color = if (busy || draft.isBlank()) colors.textMuted else accent) }
        }
      } else Text("登录后可发表、回复和点赞", Modifier.padding(vertical = 16.dp), color = colors.textMuted)
    }
  }
}
