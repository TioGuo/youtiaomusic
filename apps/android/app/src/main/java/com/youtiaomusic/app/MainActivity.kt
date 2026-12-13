package com.youtiaomusic.app

import android.app.Application
import android.content.ComponentName
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import coil.compose.AsyncImage
import kotlinx.coroutines.*

class MainActivity : ComponentActivity() {
  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    enableEdgeToEdge()
    setContent {
      MaterialTheme(colorScheme = darkColorScheme(primary = Color(0xFFFFAABA))) {
        Surface(Modifier.fillMaxSize()) { Library() }
      }
    }
  }
}

class MusicModel(app: Application) : AndroidViewModel(app), Player.Listener {
  var query by mutableStateOf("")
  var songs by mutableStateOf(emptyList<Song>())
  var notice by mutableStateOf("搜索歌曲或艺人")
  var current by mutableStateOf<MediaItem?>(null)
  var lyrics by mutableStateOf("")
  var playing by mutableStateOf(false)
  var controller by mutableStateOf<MediaController?>(null)
  private var searching: Job? = null
  private var loading: Job? = null
  private var reading: Job? = null
  private val connection = MediaController.Builder(app,
    SessionToken(app, ComponentName(app, PlaybackService::class.java))).buildAsync()

  init {
    connection.addListener({
      if (!connection.isCancelled) {
        runCatching { connection.get() }.onSuccess {
          controller = it
          it.addListener(this)
          update(it)
        }.onFailure { notice = "无法连接播放服务" }
      }
    }, app.mainExecutor)
  }

  override fun onCleared() {
    controller?.removeListener(this)
    MediaController.releaseFuture(connection)
  }

  override fun onEvents(player: Player, events: Player.Events) = update(player)
  override fun onPlayerError(error: PlaybackException) { notice = "播放失败，请换一首试试" }

  private fun update(player: Player) {
    playing = player.isPlaying
    val item = player.currentMediaItem
    if (current?.mediaId == item?.mediaId) return
    current = item
    reading?.cancel()
    lyrics = ""
    if (item != null) reading = viewModelScope.launch {
      val text = runCatching { Catalog.lyrics(item.mediaId) }.getOrNull()
      ensureActive()
      lyrics = text.orEmpty().ifBlank { "暂无歌词" }
    }
  }

  fun search() {
    val text = query.trim()
    if (text.isEmpty()) return
    searching?.cancel()
    searching = viewModelScope.launch {
      notice = "正在搜索…"
      val result = runCatching { Catalog.search(text) }.getOrNull()
      ensureActive()
      songs = result.orEmpty()
      notice = when {
        result == null -> "搜索失败，请检查网络"
        result.isEmpty() -> "没有相关歌曲"
        else -> ""
      }
    }
  }

  fun play(index: Int) {
    val player = controller ?: return
    val queue = songs
    loading?.cancel()
    loading = viewModelScope.launch {
      notice = "正在获取音源…"
      val urls = runCatching { Catalog.urls(queue.map { it.id }) }.getOrNull()
      ensureActive()
      if (urls == null || urls[queue[index].id] == null) {
        notice = "当前歌曲无法播放，请换一首试试"
        return@launch
      }
      val items = queue.mapNotNull { song ->
        val url = urls[song.id] ?: return@mapNotNull null
        val meta = MediaMetadata.Builder().setTitle(song.title).setArtist(song.artists)
        song.cover?.let { meta.setArtworkUri(android.net.Uri.parse(it)) }
        MediaItem.Builder().setMediaId(song.id).setUri(url).setMediaMetadata(meta.build()).build()
      }
      notice = ""
      player.setMediaItems(items, items.indexOfFirst { it.mediaId == queue[index].id }, 0L)
      player.prepare()
      player.play()
    }
  }
}

@Composable
fun Library(model: MusicModel = viewModel()) {
  var expanded by remember { mutableStateOf(false) }
  val player = model.controller
  BoxWithConstraints(Modifier.fillMaxSize().safeDrawingPadding().padding(16.dp)) {
    val wide = maxWidth >= 700.dp
    val item = model.current
    Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
      if (wide || !expanded || item == null) Column(Modifier.weight(1f)) {
        Text("油条音乐", style = MaterialTheme.typography.headlineMedium)
        Row(verticalAlignment = Alignment.CenterVertically) {
          OutlinedTextField(model.query, { model.query = it }, Modifier.weight(1f),
            placeholder = { Text("搜索歌曲、艺人") }, singleLine = true)
          TextButton(onClick = model::search) { Text("搜索") }
        }
        if (model.notice.isNotEmpty()) Text(model.notice, Modifier.padding(vertical = 12.dp))
        LazyColumn(Modifier.weight(1f)) {
          itemsIndexed(model.songs) { i, song ->
            Row(Modifier.fillMaxWidth().clickable(enabled = player != null) { model.play(i) }.padding(vertical = 9.dp),
              verticalAlignment = Alignment.CenterVertically) {
              AsyncImage(song.cover, null, Modifier.size(48.dp))
              Column(Modifier.padding(start = 12.dp)) {
                Text(song.title, maxLines = 1, color = if (item?.mediaId == song.id) MaterialTheme.colorScheme.primary else Color.White)
                Text(song.artists, maxLines = 1, style = MaterialTheme.typography.bodySmall)
              }
            }
          }
        }
        if (!wide && item != null && player != null) {
          HorizontalDivider()
          Row(verticalAlignment = Alignment.CenterVertically) {
            TextButton(onClick = { expanded = true }, modifier = Modifier.weight(1f)) {
              Text(item.mediaMetadata.title.toString() + " · 歌词", maxLines = 1)
            }
            PlayButton(model, player)
          }
        }
      }
      if (item != null && player != null && (wide || expanded)) {
        androidx.activity.compose.BackHandler(!wide) { expanded = false }
        Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
          if (!wide) TextButton(onClick = { expanded = false }) { Text("收起") }
          AsyncImage(item.mediaMetadata.artworkUri, null, Modifier.size(116.dp))
          Text(item.mediaMetadata.title.toString(), style = MaterialTheme.typography.titleLarge, maxLines = 1)
          key(item.mediaId) {
            Text(model.lyrics, Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(vertical = 16.dp))
          }
          var position by remember(item.mediaId) { mutableFloatStateOf(0f) }
          var dragging by remember { mutableStateOf(false) }
          LaunchedEffect(player, dragging) {
            while (!dragging) {
              position = player.currentPosition.toFloat()
              delay(300)
            }
          }
          Slider(position, { dragging = true; position = it },
            valueRange = 0f..player.duration.coerceAtLeast(1).toFloat(),
            onValueChangeFinished = { player.seekTo(position.toLong()); dragging = false })
          Row {
            TextButton(onClick = { player.seekToPreviousMediaItem() }) { Text("上一首") }
            PlayButton(model, player)
            TextButton(onClick = { player.seekToNextMediaItem() }) { Text("下一首") }
          }
        }
      }
    }
  }
}

@Composable
private fun PlayButton(model: MusicModel, player: Player) {
  Button(onClick = { if (model.playing) player.pause() else player.play() }) {
    Text(if (model.playing) "暂停" else "播放")
  }
}
