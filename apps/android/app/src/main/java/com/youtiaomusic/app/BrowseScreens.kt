package com.youtiaomusic.app

import android.app.Application
import android.content.ComponentName
import android.net.Uri
import android.os.Bundle
import android.webkit.CookieManager
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.ui.viewinterop.AndroidView
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import coil3.compose.AsyncImage
import java.io.File
import java.util.Calendar
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin
import kotlinx.coroutines.*

@Composable
internal fun HomeTab(
  model: MusicModel,
  accent: Color,
  glassTint: Color,
  bottomPad: androidx.compose.ui.unit.Dp,
  isLandscapePhone: Boolean = false
) {
  LazyColumn(
    Modifier.fillMaxSize().statusBarsPadding().let { if (isLandscapePhone) it.displayCutoutPadding() else it },
    contentPadding = PaddingValues(top = if (isLandscapePhone) 8.dp else 12.dp, bottom = bottomPad),
    verticalArrangement = Arrangement.spacedBy(if (isLandscapePhone) 14.dp else 18.dp)
  ) {
    if (isLandscapePhone) {
      item {
        Row(
          Modifier.fillMaxWidth().padding(horizontal = 20.dp),
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.spacedBy(14.dp)
        ) {
          Text(greeting(), color = appColors().textPrimary, fontSize = 22.sp, fontWeight = FontWeight.Bold)
          Row(
            Modifier
              .weight(1f)
              .widthIn(max = 420.dp)
              .height(38.dp)
              .clip(RoundedCornerShape(19.dp))
              .background(appColors().surfaceSubtle)
              .padding(horizontal = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
          ) {
            Icon(Icons.Rounded.Search, null, tint = appColors().textMuted, modifier = Modifier.size(17.dp))
            Box(Modifier.weight(1f)) {
              if (model.query.isEmpty()) Text("搜索歌曲、歌手或歌单", color = appColors().textFaint, fontSize = 13.sp)
              BasicTextField(
                value = model.query,
                onValueChange = {
                  model.query = it
                  if (it.isBlank()) {
                    model.songResults = emptyList()
                    model.artistResults = emptyList()
                    model.playlistResults = emptyList()
                    model.searchMessage = ""
                  }
                },
                singleLine = true,
                textStyle = TextStyle(color = appColors().textPrimary, fontSize = 13.sp),
                cursorBrush = SolidColor(accent),
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                keyboardActions = KeyboardActions(onSearch = { model.runSearch() }),
                modifier = Modifier.fillMaxWidth()
              )
            }
            RecognitionButton(model, accent)
            if (model.query.isNotEmpty()) {
              Icon(Icons.Rounded.Cancel, null, tint = appColors().textFaint, modifier = Modifier.size(17.dp).clickable { model.clearSearch() })
            }
          }
          val syncActive = (model.syncRole == "client" && model.syncConnected) || model.syncPeers.isNotEmpty()
          IconButton(
            onClick = { model.openSyncSheet() },
            modifier = Modifier.size(34.dp).clip(CircleShape).background(appColors().surfaceCard)
          ) {
            Icon(
              Icons.Rounded.Devices,
              null,
              tint = if (syncActive) appColors().statusSuccess else appColors().textPrimary,
              modifier = Modifier.size(18.dp)
            )
          }
          val currentAccount = model.account
          if (currentAccount != null) {
            IconButton(
              onClick = { model.settingsOpen = true },
              modifier = Modifier.size(34.dp).clip(CircleShape).background(appColors().surfaceCard)
            ) {
              val avatar = currentAccount.avatar
              if (avatar != null) {
                AsyncImage(avatar, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
              } else {
                Icon(Icons.Rounded.Settings, null, tint = appColors().textPrimary, modifier = Modifier.size(18.dp))
              }
            }
          } else {
            Box(
              Modifier.clip(RoundedCornerShape(16.dp)).background(accent).clickable { model.openQrLogin() }.padding(horizontal = 14.dp, vertical = 7.dp)
            ) {
              Text("登录", color = appColors().onAccent, fontSize = 13.sp, fontWeight = FontWeight.Bold)
            }
          }
        }
      }
    } else {
    item {
      Row(
        Modifier.fillMaxWidth().padding(horizontal = 20.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
      ) {
        Text(greeting(), color = appColors().textPrimary, fontSize = 28.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
        val syncActive = (model.syncRole == "client" && model.syncConnected) || model.syncPeers.isNotEmpty()
        IconButton(
          onClick = { model.openSyncSheet() },
          modifier = Modifier.size(34.dp).clip(CircleShape).background(appColors().surfaceCard)
        ) {
          Icon(
            Icons.Rounded.Devices,
            null,
            tint = if (syncActive) appColors().statusSuccess else appColors().textPrimary,
            modifier = Modifier.size(18.dp)
          )
        }
        val currentAccount = model.account
        if (currentAccount != null) {
          IconButton(
            onClick = { model.settingsOpen = true },
            modifier = Modifier.size(34.dp).clip(CircleShape).background(appColors().surfaceCard)
          ) {
            val avatar = currentAccount.avatar
            if (avatar != null) {
              AsyncImage(avatar, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            } else {
              Icon(Icons.Rounded.Settings, null, tint = appColors().textPrimary, modifier = Modifier.size(18.dp))
            }
          }
        } else {
          Box(
            Modifier.clip(RoundedCornerShape(16.dp)).background(accent).clickable { model.openQrLogin() }.padding(horizontal = 14.dp, vertical = 7.dp)
          ) {
            Text("登录", color = appColors().onAccent, fontSize = 13.sp, fontWeight = FontWeight.Bold)
          }
        }
      }
    }

    item {
      Row(
        Modifier
          .fillMaxWidth()
          .padding(horizontal = 20.dp)
          .height(42.dp)
          .clip(RoundedCornerShape(21.dp))
          .background(appColors().surfaceSubtle)
          .padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
      ) {
        Icon(Icons.Rounded.Search, null, tint = appColors().textMuted, modifier = Modifier.size(18.dp))
        Box(Modifier.weight(1f)) {
          if (model.query.isEmpty()) Text("搜索歌曲、歌手或歌单", color = appColors().textFaint, fontSize = 14.sp)
          BasicTextField(
            value = model.query,
            onValueChange = {
              model.query = it
              if (it.isBlank()) {
                model.songResults = emptyList()
                model.artistResults = emptyList()
                model.playlistResults = emptyList()
                model.searchMessage = ""
              }
            },
            singleLine = true,
            textStyle = TextStyle(color = appColors().textPrimary, fontSize = 14.sp),
            cursorBrush = SolidColor(accent),
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
            keyboardActions = KeyboardActions(onSearch = { model.runSearch() }),
            modifier = Modifier.fillMaxWidth()
          )
        }
        RecognitionButton(model, accent)
        if (model.query.isNotEmpty()) {
          Icon(Icons.Rounded.Cancel, null, tint = appColors().textFaint, modifier = Modifier.size(18.dp).clickable { model.clearSearch() })
        }
      }
    }
    }

    if (model.query.isNotBlank()) {
      item {
        Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          SearchKind.entries.forEach { kind ->
            val active = model.searchKind == kind
            Box(
              Modifier
                .clip(RoundedCornerShape(16.dp))
                .background(if (active) accent else appColors().surfaceCard)
                .clickable {
                  model.searchKind = kind
                  model.runSearch()
                }
                .padding(horizontal = 14.dp, vertical = 6.dp)
            ) {
              Text(kind.label, color = if (active) appColors().onAccent else appColors().textBody, fontSize = 13.sp, fontWeight = FontWeight.Bold)
            }
          }
        }
      }
      when {
        model.searching -> item {
          Box(Modifier.fillMaxWidth().padding(40.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = accent) }
        }
        model.searchMessage.isNotEmpty() -> item {
          Text(model.searchMessage, color = appColors().textMuted, fontSize = 13.sp, modifier = Modifier.fillMaxWidth().padding(32.dp), textAlign = TextAlign.Center)
        }
        model.searchKind == SearchKind.TRACKS && model.songResults.isNotEmpty() -> {
          itemsIndexed(model.songResults, key = { _, s -> "hs-${s.id}" }) { idx, song ->
            Box(Modifier.padding(horizontal = 10.dp)) {
              TrackRow(song, idx, model.songResults, showIndex = false, model = model, accent = accent)
            }
          }
        }
        model.searchKind == SearchKind.ARTISTS && model.artistResults.isNotEmpty() -> {
          items(model.artistResults, key = { "ha-${it.id}" }) { artist ->
            Row(
              Modifier.fillMaxWidth().clickable { model.openArtist(artist.id, artist.name, artist.cover) }.padding(horizontal = 20.dp, vertical = 6.dp),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
              AsyncImage(artist.cover, null, Modifier.size(48.dp).clip(CircleShape).background(appColors().surfaceSolid), contentScale = ContentScale.Crop)
              Text(artist.name, color = appColors().textPrimary, fontSize = 15.sp, fontWeight = FontWeight.Medium, modifier = Modifier.weight(1f), maxLines = 1)
              Icon(Icons.Rounded.ChevronRight, null, tint = appColors().textFaint)
            }
          }
        }
        model.searchKind == SearchKind.PLAYLISTS && model.playlistResults.isNotEmpty() -> {
          items(model.playlistResults, key = { "hp-${it.id}" }) { pl ->
            Row(
              Modifier.fillMaxWidth().clickable { model.openPlaylist(pl) }.padding(horizontal = 20.dp, vertical = 6.dp),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
              AsyncImage(pl.cover, null, Modifier.size(50.dp).clip(RoundedCornerShape(10.dp)), contentScale = ContentScale.Crop)
              Column(Modifier.weight(1f)) {
                Text(pl.name, color = appColors().textPrimary, fontSize = 15.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(pl.subtitle, color = appColors().textMuted, fontSize = 12.sp, maxLines = 1)
              }
              Icon(Icons.Rounded.ChevronRight, null, tint = appColors().textFaint)
            }
          }
        }
        else -> item {
          Text("按键盘搜索键开始查找", color = appColors().textFaint, fontSize = 13.sp, modifier = Modifier.fillMaxWidth().padding(32.dp), textAlign = TextAlign.Center)
        }
      }
    } else {
    item {
      Row(
        Modifier.fillMaxWidth().padding(horizontal = 20.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp)
      ) {
        Row(
          Modifier
            .weight(1f)
            .height(62.dp)
            .clip(RoundedCornerShape(16.dp))
            .background(appColors().surfaceSubtle)
            .clickable { if (model.account != null) model.openDailyPlaylist() else model.openQrLogin() }
            .padding(horizontal = 10.dp),
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
          if (model.dailySongs.isNotEmpty()) {
            AsyncImage(model.dailySongs.first().cover, null, Modifier.size(44.dp).clip(RoundedCornerShape(10.dp)), contentScale = ContentScale.Crop)
          } else {
            Box(Modifier.size(44.dp).clip(RoundedCornerShape(10.dp)).background(appColors().surfaceCard), contentAlignment = Alignment.Center) {
              Icon(Icons.AutoMirrored.Rounded.QueueMusic, null, tint = accent)
            }
          }
          Column(Modifier.weight(1f)) {
            Text(if (model.account != null) "每日推荐" else "登录网易云", color = appColors().textPrimary, fontWeight = FontWeight.Bold, fontSize = 14.sp, maxLines = 1)
            Text(
              if (model.account != null) "${model.dailySongs.size} 首专属日推" else "同步歌单与红心",
              color = appColors().textMuted,
              fontSize = 11.sp,
              maxLines = 1
            )
          }
        }

        Row(
          Modifier
            .height(62.dp)
            .clip(RoundedCornerShape(16.dp))
            .background(if (model.heartbeatActive) accent else appColors().surfaceSubtle)
            .clickable { model.startHeartbeat() }
            .padding(horizontal = 16.dp),
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
          Icon(Icons.Rounded.Favorite, null, tint = if (model.heartbeatActive) appColors().onAccent else accent, modifier = Modifier.size(18.dp))
          Text("心动", color = if (model.heartbeatActive) appColors().onAccent else appColors().textPrimary, fontSize = 14.sp, fontWeight = FontWeight.Bold)
        }
      }
    }

    if (model.homeLoading) {
      item {
        Box(Modifier.fillMaxWidth().padding(48.dp), contentAlignment = Alignment.Center) {
          CircularProgressIndicator(color = accent)
        }
      }
    } else if (model.homeError.isNotEmpty()) {
      item {
        Column(Modifier.fillMaxWidth().padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
          Text(model.homeError, color = appColors().textSecondary)
          Button(onClick = { model.loadHome() }, colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = appColors().onAccent)) {
            Text("重试")
          }
        }
      }
    } else {
      if (model.recommendedPlaylists.isNotEmpty()) {
        item { PlaylistShelf("推荐歌单", model.recommendedPlaylists, model::openPlaylist, compact = isLandscapePhone) }
      }
      if (model.topCharts.isNotEmpty()) {
        item { PlaylistShelf("热门榜单", model.topCharts, model::openPlaylist, compact = isLandscapePhone) }
      }
      if (model.newSongs.isNotEmpty()) {
        item {
          Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("新歌推荐", color = appColors().textPrimary, fontSize = if (isLandscapePhone) 17.sp else 19.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
            Text("播放全部", color = accent, fontSize = 13.sp, fontWeight = FontWeight.Medium, modifier = Modifier.clickable { model.playFromList(model.newSongs, 0) })
          }
        }
        val topNew = model.newSongs.take(8)
        if (isLandscapePhone) {
          val pairs = topNew.chunked(2)
          itemsIndexed(pairs, key = { idx, p -> "newp-$idx-${p.first().id}" }) { rowIdx, pair ->
            Row(Modifier.fillMaxWidth().padding(horizontal = 10.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
              Box(Modifier.weight(1f)) {
                TrackRow(pair[0], rowIdx * 2, model.newSongs, showIndex = false, model = model, accent = accent)
              }
              Box(Modifier.weight(1f)) {
                if (pair.size > 1) {
                  TrackRow(pair[1], rowIdx * 2 + 1, model.newSongs, showIndex = false, model = model, accent = accent)
                }
              }
            }
          }
        } else {
          itemsIndexed(topNew, key = { _, s -> "new-${s.id}" }) { idx, song ->
            Box(Modifier.padding(horizontal = 10.dp)) {
              TrackRow(song, idx, model.newSongs, showIndex = false, model = model, accent = accent)
            }
          }
        }
      }
    }
    }
  }
}

@Composable
internal fun PlaylistShelf(title: String, items: List<PlaylistSummary>, onClick: (PlaylistSummary) -> Unit, compact: Boolean = false) {
  val cardSize = if (compact) 116.dp else 142.dp
  Column(verticalArrangement = Arrangement.spacedBy(if (compact) 10.dp else 12.dp)) {
    Text(title, color = appColors().textPrimary, fontSize = if (compact) 17.sp else 19.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(horizontal = 20.dp))
    LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(if (compact) 12.dp else 14.dp)) {
      items(items, key = { it.id }) { pl ->
        Column(Modifier.width(cardSize).clickable { onClick(pl) }, verticalArrangement = Arrangement.spacedBy(if (compact) 6.dp else 8.dp)) {
          AsyncImage(
            pl.cover,
            null,
            Modifier.size(cardSize).clip(RoundedCornerShape(if (compact) 12.dp else 14.dp)).background(appColors().surfaceSolid),
            contentScale = ContentScale.Crop
          )
          Text(pl.name, color = appColors().textBody, fontSize = if (compact) 12.sp else 13.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
      }
    }
  }
}

@Composable
internal fun PlaylistDetailScreen(model: MusicModel, detail: PlaylistDetail, accent: Color, bottomPad: androidx.compose.ui.unit.Dp) {
  LazyColumn(
    Modifier.fillMaxSize().statusBarsPadding().displayCutoutPadding(),
    contentPadding = PaddingValues(top = 10.dp, bottom = bottomPad),
    verticalArrangement = Arrangement.spacedBy(12.dp)
  ) {
    item {
      Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        IconButton(onClick = { model.activePlaylist = null }, modifier = Modifier.size(38.dp).clip(CircleShape).background(appColors().borderStrong)) {
          Icon(Icons.AutoMirrored.Rounded.ArrowBack, null, tint = appColors().textPrimary)
        }
        Text(detail.name, color = appColors().textPrimary, fontWeight = FontWeight.Bold, fontSize = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
        if (detail.tracks.isNotEmpty()) {
          Box(
            Modifier
              .clip(RoundedCornerShape(16.dp))
              .background(if (model.playlistSelectMode) accent else appColors().surfaceCard)
              .clickable {
                if (model.playlistSelectMode) model.exitPlaylistSelectMode()
                else {
                  model.playlistSelectMode = true
                  model.selectedTrackIds = emptySet()
                }
              }
              .padding(horizontal = 12.dp, vertical = 7.dp)
          ) {
            Text(if (model.playlistSelectMode) "完成" else "多选", color = if (model.playlistSelectMode) appColors().onAccent else appColors().textBody, fontSize = 13.sp, fontWeight = FontWeight.Medium)
          }
        }
        if (model.isActiveCreatedPlaylist() && !model.playlistSelectMode) {
          IconButton(onClick = { model.deleteActivePlaylist() }, modifier = Modifier.size(38.dp).clip(CircleShape).background(appColors().borderStrong)) {
            Icon(Icons.Rounded.DeleteOutline, null, tint = appColors().statusDanger)
          }
        }
      }
    }
    item {
      Column(Modifier.fillMaxWidth().padding(horizontal = 24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        AsyncImage(detail.cover, null, Modifier.size(190.dp).clip(RoundedCornerShape(18.dp)).background(appColors().surfaceSolid), contentScale = ContentScale.Crop)
        Text(detail.name, color = appColors().textPrimary, fontSize = 22.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center, maxLines = 2)
        if (detail.description.isNotEmpty()) {
          Text(detail.description, color = appColors().textMuted, fontSize = 13.sp, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
          Button(onClick = { model.playFromList(detail.tracks, 0) }, colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = appColors().onAccent)) {
            Icon(Icons.Rounded.PlayArrow, null)
            Spacer(Modifier.width(4.dp))
            Text("播放全部", fontWeight = FontWeight.Bold)
          }
          OutlinedButton(onClick = { model.playFromList(detail.tracks, 0, shuffleStart = true) }) {
            Icon(Icons.Rounded.Shuffle, null, tint = appColors().textPrimary)
            Spacer(Modifier.width(4.dp))
            Text("随机播放", color = appColors().textPrimary)
          }
        }
      }
    }
    if (model.playlistLoading) {
      item { Box(Modifier.fillMaxWidth().padding(32.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = accent) } }
    } else {
      val visibleTracks = model.filteredActivePlaylistTracks()
      if (detail.tracks.size >= 6) {
        item {
          Row(
            Modifier
              .fillMaxWidth()
              .padding(horizontal = 16.dp)
              .height(38.dp)
              .clip(RoundedCornerShape(19.dp))
              .background(appColors().surfaceSubtle)
              .padding(horizontal = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
          ) {
            Icon(Icons.Rounded.Search, null, tint = appColors().textMuted, modifier = Modifier.size(16.dp))
            Box(Modifier.weight(1f)) {
              if (model.playlistFilter.isEmpty()) Text("在 ${detail.tracks.size} 首歌曲中筛选…", color = appColors().textFaint, fontSize = 13.sp)
              BasicTextField(
                value = model.playlistFilter,
                onValueChange = { model.playlistFilter = it },
                singleLine = true,
                textStyle = TextStyle(color = appColors().textPrimary, fontSize = 13.sp),
                cursorBrush = SolidColor(accent),
                modifier = Modifier.fillMaxWidth()
              )
            }
            if (model.playlistFilter.isNotEmpty()) {
              Icon(Icons.Rounded.Cancel, null, tint = appColors().textFaint, modifier = Modifier.size(16.dp).clickable { model.playlistFilter = "" })
            }
          }
        }
      }
      if (model.playlistSelectMode) {
        item {
          Row(
            Modifier.fillMaxWidth().padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
          ) {
            Text(
              if (model.selectedTrackIds.isNotEmpty()) "已选 ${model.selectedTrackIds.size} 首" else "点击多选",
              color = appColors().textPrimary,
              fontSize = 13.sp,
              fontWeight = FontWeight.Medium,
              modifier = Modifier.weight(1f)
            )
            MiniToggle("全选", false, accent) { model.toggleSelectAllFiltered() }
            MiniToggle("下一首", false, accent) { model.batchEnqueueSelected() }
            MiniToggle("加歌单", false, accent) { model.openBatchPlaylistPicker() }
            MiniToggle("下载", false, accent) { model.batchDownloadSelected() }
            if (model.isActiveCreatedPlaylist() || detail.id == -103L) {
              Box(
                Modifier.clip(RoundedCornerShape(12.dp)).background(appColors().statusDangerBg).clickable { model.batchRemoveSelected() }.padding(horizontal = 9.dp, vertical = 5.dp)
              ) {
                Text("移出", color = appColors().statusDanger, fontSize = 11.sp, fontWeight = FontWeight.Bold)
              }
            }
          }
        }
      }
      itemsIndexed(visibleTracks, key = { idx, s -> "pl-${detail.id}-$idx-${s.id}" }) { idx, song ->
        if (model.playlistSelectMode) {
          val picked = song.id in model.selectedTrackIds
          Row(
            Modifier
              .fillMaxWidth()
              .padding(horizontal = 12.dp)
              .clip(RoundedCornerShape(12.dp))
              .background(if (picked) appColors().surfaceCard else Color.Transparent)
              .clickable { model.toggleTrackSelection(song.id) }
              .padding(horizontal = 10.dp, vertical = 7.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
          ) {
            Icon(
              if (picked) Icons.Rounded.CheckCircle else Icons.Rounded.RadioButtonUnchecked,
              null,
              tint = if (picked) accent else appColors().textFaint,
              modifier = Modifier.size(20.dp)
            )
            AsyncImage(song.cover, null, Modifier.size(44.dp).clip(RoundedCornerShape(9.dp)).background(appColors().surfaceSolid), contentScale = ContentScale.Crop)
            Column(Modifier.weight(1f)) {
              Text(song.title, color = appColors().textPrimary, fontSize = 14.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
              Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                if (song.explicit) ExplicitBadge(compact = true)
                Text(song.artists, color = appColors().textMuted, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
              }
            }
          }
        } else {
          Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) {
              TrackRow(song, idx, visibleTracks, showIndex = true, model = model, accent = accent)
            }
            if (detail.id == -103L) {
              IconButton(onClick = { model.exportDownloadedSong(song) }, modifier = Modifier.size(34.dp)) {
                Icon(Icons.Rounded.IosShare, null, tint = accent, modifier = Modifier.size(17.dp))
              }
            }
            if (model.isActiveCreatedPlaylist() || detail.id == -103L) {
              IconButton(onClick = { model.removeSongFromActivePlaylist(song) }, modifier = Modifier.size(34.dp)) {
                Icon(Icons.Rounded.RemoveCircleOutline, null, tint = appColors().statusDanger, modifier = Modifier.size(18.dp))
              }
            }
          }
        }
      }
    }
  }
}

@Composable
internal fun ArtistDetailScreen(model: MusicModel, detail: ArtistDetail, accent: Color, bottomPad: androidx.compose.ui.unit.Dp) {
  LazyColumn(
    Modifier.fillMaxSize().statusBarsPadding().displayCutoutPadding(),
    contentPadding = PaddingValues(top = 10.dp, bottom = bottomPad),
    verticalArrangement = Arrangement.spacedBy(12.dp)
  ) {
    item {
      Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        IconButton(onClick = { model.activeArtist = null }, modifier = Modifier.size(38.dp).clip(CircleShape).background(appColors().borderStrong)) {
          Icon(Icons.AutoMirrored.Rounded.ArrowBack, null, tint = appColors().textPrimary)
        }
        Text(detail.name, color = appColors().textPrimary, fontWeight = FontWeight.Bold, fontSize = 16.sp, maxLines = 1, modifier = Modifier.weight(1f))
      }
    }
    item {
      Column(Modifier.fillMaxWidth().padding(horizontal = 24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        AsyncImage(detail.cover, null, Modifier.size(140.dp).clip(CircleShape).background(appColors().surfaceSolid), contentScale = ContentScale.Crop)
        Text(detail.name, color = appColors().textPrimary, fontSize = 24.sp, fontWeight = FontWeight.Bold)
        if (detail.description.isNotEmpty()) {
          Text(detail.description, color = appColors().textMuted, fontSize = 12.sp, maxLines = 3, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
          Button(onClick = { model.playFromList(detail.songs, 0) }, colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = appColors().onAccent)) {
            Icon(Icons.Rounded.PlayArrow, null)
            Text("播放热门单曲", fontWeight = FontWeight.Bold)
          }
          OutlinedButton(onClick = { model.playFromList(detail.songs, 0, shuffleStart = true) }) {
            Icon(Icons.Rounded.Shuffle, null, tint = appColors().textPrimary)
            Text("随机", color = appColors().textPrimary)
          }
        }
      }
    }
    if (model.artistLoading) {
      item { Box(Modifier.fillMaxWidth().padding(32.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = accent) } }
    } else {
      itemsIndexed(detail.songs, key = { idx, s -> "art-${detail.id}-$idx-${s.id}" }) { idx, song ->
        Box(Modifier.padding(horizontal = 8.dp)) {
          TrackRow(song, idx, detail.songs, showIndex = true, model = model, accent = accent)
        }
      }
    }
  }
}

@Composable
internal fun SearchTab(model: MusicModel, accent: Color, glassTint: Color, bottomPad: androidx.compose.ui.unit.Dp) {
  Column(Modifier.fillMaxSize().statusBarsPadding().padding(top = 12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
    Text("搜索", color = appColors().textPrimary, fontSize = 28.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(horizontal = 16.dp))

    Row(
      Modifier
        .fillMaxWidth()
        .padding(horizontal = 16.dp)
        .height(50.dp)
        .clip(RoundedCornerShape(25.dp))
        .background(glassTint)
        .border(0.8.dp, appColors().borderStrong, RoundedCornerShape(25.dp))
        .padding(start = 14.dp, end = 8.dp),
      verticalAlignment = Alignment.CenterVertically,
      horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
      Icon(Icons.Rounded.Search, null, tint = appColors().textSecondary)
      Box(Modifier.weight(1f)) {
        if (model.query.isEmpty()) Text("搜索歌曲、艺人或歌单", color = appColors().textFaint, fontSize = 15.sp)
        BasicTextField(
          value = model.query,
          onValueChange = {
            model.query = it
            if (it.isBlank()) {
              model.songResults = emptyList()
              model.artistResults = emptyList()
              model.playlistResults = emptyList()
              model.searchMessage = ""
            }
          },
          singleLine = true,
          textStyle = TextStyle(color = appColors().textPrimary, fontSize = 15.sp),
          cursorBrush = SolidColor(accent),
          keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
          keyboardActions = KeyboardActions(onSearch = { model.runSearch() }),
          modifier = Modifier.fillMaxWidth()
        )
      }
      if (model.query.isNotEmpty()) {
        Icon(Icons.Rounded.Cancel, null, tint = appColors().textFaint, modifier = Modifier.size(19.dp).clickable {
          model.query = ""
          model.songResults = emptyList()
          model.artistResults = emptyList()
          model.playlistResults = emptyList()
        })
      }
      Box(
        Modifier.clip(RoundedCornerShape(16.dp)).background(accent).clickable { model.runSearch() }.padding(horizontal = 14.dp, vertical = 7.dp)
      ) {
        Text("搜索", color = appColors().onAccent, fontSize = 13.sp, fontWeight = FontWeight.Bold)
      }
    }

    Row(Modifier.padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
      SearchKind.entries.forEach { kind ->
        val active = model.searchKind == kind
        Box(
          Modifier
            .clip(RoundedCornerShape(16.dp))
            .background(if (active) accent else appColors().surfaceCard)
            .clickable {
              model.searchKind = kind
              if (model.query.isNotBlank()) model.runSearch()
            }
            .padding(horizontal = 15.dp, vertical = 6.dp)
        ) {
          Text(kind.label, color = if (active) appColors().onAccent else appColors().textBody, fontSize = 13.sp, fontWeight = FontWeight.Bold)
        }
      }
    }

    when {
      model.searching -> Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = accent) }
      model.searchKind == SearchKind.TRACKS && model.songResults.isNotEmpty() -> {
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(start = 8.dp, end = 8.dp, bottom = bottomPad)) {
          itemsIndexed(model.songResults, key = { _, s -> "sr-${s.id}" }) { idx, song ->
            TrackRow(song, idx, model.songResults, showIndex = false, model = model, accent = accent)
          }
        }
      }
      model.searchKind == SearchKind.ARTISTS && model.artistResults.isNotEmpty() -> {
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(start = 12.dp, end = 12.dp, bottom = bottomPad), verticalArrangement = Arrangement.spacedBy(6.dp)) {
          items(model.artistResults, key = { it.id }) { artist ->
            Row(
              Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(14.dp))
                .background(appColors().surfaceSubtle)
                .clickable { model.openArtist(artist.id, artist.name, artist.cover) }
                .padding(10.dp),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
              AsyncImage(artist.cover, null, Modifier.size(52.dp).clip(CircleShape).background(appColors().surfaceSolid), contentScale = ContentScale.Crop)
              Column(Modifier.weight(1f)) {
                Text(artist.name, color = appColors().textPrimary, fontWeight = FontWeight.Bold, fontSize = 16.sp)
                Text("查看艺人热门作品", color = appColors().textMuted, fontSize = 12.sp)
              }
              Icon(Icons.Rounded.ChevronRight, null, tint = appColors().textFaint)
            }
          }
        }
      }
      model.searchKind == SearchKind.PLAYLISTS && model.playlistResults.isNotEmpty() -> {
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(start = 12.dp, end = 12.dp, bottom = bottomPad), verticalArrangement = Arrangement.spacedBy(6.dp)) {
          items(model.playlistResults, key = { it.id }) { pl ->
            Row(
              Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(14.dp))
                .background(appColors().surfaceSubtle)
                .clickable { model.openPlaylist(pl) }
                .padding(10.dp),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
              AsyncImage(pl.cover, null, Modifier.size(54.dp).clip(RoundedCornerShape(12.dp)), contentScale = ContentScale.Crop)
              Column(Modifier.weight(1f)) {
                Text(pl.name, color = appColors().textPrimary, fontWeight = FontWeight.Bold, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(pl.subtitle, color = appColors().textMuted, fontSize = 12.sp, maxLines = 1)
              }
              Icon(Icons.Rounded.ChevronRight, null, tint = appColors().textFaint)
            }
          }
        }
      }
      else -> {
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = bottomPad), verticalArrangement = Arrangement.spacedBy(16.dp)) {
          if (model.searchMessage.isNotEmpty()) {
            item { Text(model.searchMessage, color = appColors().textSecondary, modifier = Modifier.fillMaxWidth(), textAlign = TextAlign.Center) }
          }
          item {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
              Text("大家在搜 / 最近搜索", color = appColors().textPrimary, fontWeight = FontWeight.Bold, fontSize = 16.sp)
              Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                model.recentQueries.forEach { term ->
                  Box(
                    Modifier
                      .clip(RoundedCornerShape(18.dp))
                      .background(appColors().surfaceCard)
                      .clickable { model.runSearch(term) }
                      .padding(horizontal = 14.dp, vertical = 7.dp)
                  ) {
                    Text(term, color = appColors().textBody, fontSize = 13.sp)
                  }
                }
              }
            }
          }
          item {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
              Text("浏览全部风格", color = appColors().textPrimary, fontWeight = FontWeight.Bold, fontSize = 18.sp)
              BROWSE_CATEGORIES.chunked(2).forEach { pair ->
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                  pair.forEach { cat ->
                    Box(
                      Modifier
                        .weight(1f)
                        .height(92.dp)
                        .clip(RoundedCornerShape(16.dp))
                        .background(Brush.linearGradient(listOf(Color(cat.startColor), Color(cat.endColor))))
                        .clickable {
                          model.searchKind = SearchKind.TRACKS
                          model.runSearch(cat.query)
                        }
                        .padding(14.dp)
                    ) {
                      Column {
                        Text(cat.title, color = appColors().textPrimary, fontWeight = FontWeight.Bold, fontSize = 17.sp)
                        Text(cat.subtitle, color = appColors().textBody, fontSize = 11.sp, maxLines = 1)
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}

@Composable
internal fun LibraryTab(model: MusicModel, accent: Color, bottomPad: androidx.compose.ui.unit.Dp) {
  val cloudLiked = model.userPlaylists.firstOrNull { it.group == "liked" }
  val created = model.userPlaylists.filter { it.group == "created" }
  val saved = model.userPlaylists.filter { it.group == "saved" }

  LazyColumn(
    Modifier.fillMaxSize().statusBarsPadding().displayCutoutPadding(),
    contentPadding = PaddingValues(top = 12.dp, bottom = bottomPad, start = 16.dp, end = 16.dp),
    verticalArrangement = Arrangement.spacedBy(12.dp)
  ) {
    item {
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Text("音乐库", color = appColors().textPrimary, fontSize = 28.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
        if (model.account == null) {
          Box(
            Modifier.clip(RoundedCornerShape(16.dp)).background(accent).clickable { model.openQrLogin() }.padding(horizontal = 14.dp, vertical = 7.dp)
          ) {
            Text("登录", color = appColors().onAccent, fontSize = 13.sp, fontWeight = FontWeight.Bold)
          }
        } else {
          Row(
            Modifier.clip(RoundedCornerShape(16.dp)).background(appColors().surfaceCard).clickable { model.createPlaylistOpen = true }.padding(horizontal = 12.dp, vertical = 7.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp)
          ) {
            Icon(Icons.Rounded.Add, null, tint = appColors().textBody, modifier = Modifier.size(15.dp))
            Text("新建", color = appColors().textBody, fontSize = 13.sp, fontWeight = FontWeight.Medium)
          }
          val avatar = model.account?.avatar
          if (avatar != null) {
            AsyncImage(avatar, null, Modifier.size(34.dp).clip(CircleShape).clickable { model.settingsOpen = true }, contentScale = ContentScale.Crop)
          }
        }
      }
    }

    // 1. 我喜欢的音乐 + 一键心动
    item {
      Row(
        Modifier
          .fillMaxWidth()
          .clip(RoundedCornerShape(16.dp))
          .background(appColors().surfaceSubtle)
          .clickable {
            if (cloudLiked != null) model.openPlaylist(cloudLiked)
            else model.openVirtualPlaylist(-101L, "我喜欢的音乐", "本机收藏的红心歌曲", model.likedSongs)
          }
          .padding(12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
      ) {
        Box(
          Modifier.size(56.dp).clip(RoundedCornerShape(12.dp)).background(Brush.linearGradient(listOf(accent, appColors().brandAccentFallback))),
          contentAlignment = Alignment.Center
        ) {
          if (cloudLiked?.cover != null) {
            AsyncImage(cloudLiked.cover, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            Box(Modifier.fillMaxSize().background(appColors().scrimOverlay))
          }
          Icon(Icons.Rounded.Favorite, null, tint = Color.White)
        }
        Column(Modifier.weight(1f)) {
          Text("我喜欢的音乐", color = appColors().textPrimary, fontWeight = FontWeight.Bold, fontSize = 16.sp)
          Text(cloudLiked?.subtitle ?: "${model.likedSongs.size} 首本机红心", color = appColors().textMuted, fontSize = 12.sp)
        }
        Box(
          Modifier
            .clip(RoundedCornerShape(14.dp))
            .background(if (model.heartbeatActive) accent else appColors().surfaceCard)
            .clickable { model.startHeartbeat() }
            .padding(horizontal = 11.dp, vertical = 6.dp)
        ) {
          Text("心动", color = if (model.heartbeatActive) appColors().onAccent else appColors().textPrimary, fontSize = 12.sp, fontWeight = FontWeight.Bold)
        }
      }
    }

    // 2. 轻量单行快捷条：最近 / 下载
    item {
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(
          Modifier.weight(1f).height(38.dp).clip(RoundedCornerShape(12.dp)).background(appColors().surfaceSubtle).clickable {
            model.openVirtualPlaylist(-102L, "最近播放", "按最近播放时间排序（最多 100 首）", model.recentTracks)
          },
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.Center
        ) {
          Icon(Icons.Rounded.History, null, tint = accent, modifier = Modifier.size(15.dp))
          Spacer(Modifier.width(5.dp))
          Text("最近 ${model.recentTracks.size}", color = appColors().textBody, fontSize = 12.sp)
        }
        Row(
          Modifier.weight(1f).height(38.dp).clip(RoundedCornerShape(12.dp)).background(appColors().surfaceSubtle).clickable {
            model.openVirtualPlaylist(-103L, "离线下载", "已下载到本机的离线曲目", model.downloads.map { it.song })
          },
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.Center
        ) {
          Icon(Icons.Rounded.DownloadDone, null, tint = appColors().statusSuccess, modifier = Modifier.size(15.dp))
          Spacer(Modifier.width(5.dp))
          Text("下载 ${model.downloads.size}", color = appColors().textBody, fontSize = 12.sp)
        }
      }
    }

    if (created.isNotEmpty()) {
      item { Text("创建的歌单 (${created.size})", color = appColors().textMuted, fontSize = 15.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 6.dp)) }
      items(created, key = { "c-${it.id}" }) { pl ->
        LibraryPlaylistRow(pl) { model.openPlaylist(pl) }
      }
    }
    if (saved.isNotEmpty()) {
      item { Text("收藏的歌单 (${saved.size})", color = appColors().textMuted, fontSize = 15.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 6.dp)) }
      items(saved, key = { "s-${it.id}" }) { pl ->
        LibraryPlaylistRow(pl) { model.openPlaylist(pl) }
      }
    }
  }
}

@Composable
internal fun LibraryPlaylistRow(pl: PlaylistSummary, onClick: () -> Unit) {
  Row(
    Modifier
      .fillMaxWidth()
      .clip(RoundedCornerShape(12.dp))
      .clickable(onClick = onClick)
      .padding(horizontal = 4.dp, vertical = 6.dp),
    verticalAlignment = Alignment.CenterVertically,
    horizontalArrangement = Arrangement.spacedBy(12.dp)
  ) {
    AsyncImage(pl.cover, null, Modifier.size(54.dp).clip(RoundedCornerShape(10.dp)).background(appColors().surfaceSolid), contentScale = ContentScale.Crop)
    Column(Modifier.weight(1f)) {
      Text(pl.name, color = appColors().textPrimary, fontWeight = FontWeight.Bold, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
      Text(pl.subtitle, color = appColors().textMuted, fontSize = 12.sp, maxLines = 1)
    }
    Icon(Icons.Rounded.ChevronRight, null, tint = appColors().textFaint)
  }
}

@Composable
internal fun ColumnScope.TrackListOrEmpty(
  songs: List<Song>,
  showIndex: Boolean,
  empty: String,
  model: MusicModel,
  accent: Color,
  bottomPad: androidx.compose.ui.unit.Dp
) {
  if (songs.isEmpty()) {
    EmptyBox(empty)
  } else {
    LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(start = 8.dp, end = 8.dp, bottom = bottomPad)) {
      itemsIndexed(songs, key = { idx, s -> "lib-$idx-${s.id}" }) { idx, song ->
        TrackRow(song, idx, songs, showIndex = showIndex, model = model, accent = accent)
      }
    }
  }
}

@Composable
internal fun ColumnScope.EmptyBox(text: String) {
  Box(Modifier.fillMaxWidth().weight(1f).padding(bottom = 120.dp), contentAlignment = Alignment.Center) {
    Text(text, color = appColors().textMuted, fontSize = 15.sp)
  }
}

@Composable
internal fun ExplicitBadge(compact: Boolean = true) {
  val size = if (compact) 14.dp else 16.dp
  val radius = if (compact) 3.5.dp else 4.dp
  val fontSize = if (compact) 9.sp else 10.sp
  Box(
    modifier = Modifier
      .size(size)
      .clip(RoundedCornerShape(radius))
      .background(appColors().textMuted),
    contentAlignment = Alignment.Center
  ) {
    Text(
      "E",
      color = appColors().bgPrimary,
      fontSize = fontSize,
      fontWeight = FontWeight.Bold,
      lineHeight = fontSize,
      maxLines = 1,
      softWrap = false
    )
  }
}

@Composable
internal fun TrackRow(song: Song, index: Int, list: List<Song>, showIndex: Boolean, model: MusicModel, accent: Color) {
  val active = model.currentSong?.id == song.id
  Row(
    Modifier
      .fillMaxWidth()
      .clip(RoundedCornerShape(14.dp))
      .background(if (active) appColors().surfaceCard else Color.Transparent)
      .clickable { model.playFromList(list, index) }
      .padding(horizontal = 10.dp, vertical = 7.dp),
    verticalAlignment = Alignment.CenterVertically,
    horizontalArrangement = Arrangement.spacedBy(10.dp)
  ) {
    if (showIndex) {
      if (active) Icon(Icons.Rounded.GraphicEq, null, tint = accent, modifier = Modifier.width(36.dp))
      else Text("${index + 1}", color = appColors().textFaint, fontSize = 12.sp, maxLines = 1, softWrap = false, modifier = Modifier.width(36.dp), textAlign = TextAlign.Center)
    }
    AsyncImage(song.cover, null, Modifier.size(48.dp).clip(RoundedCornerShape(10.dp)).background(appColors().surfaceSolid), contentScale = ContentScale.Crop)
    Column(Modifier.weight(1f)) {
      Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(
          song.title,
          color = if (active) accent else appColors().textPrimary,
          fontWeight = if (active) FontWeight.Bold else FontWeight.Medium,
          fontSize = 15.sp,
          maxLines = 1,
          overflow = TextOverflow.Ellipsis,
          modifier = Modifier.weight(1f, fill = false)
        )
        if (model.findDownload(song.id) != null) {
          Icon(Icons.Rounded.CheckCircle, null, tint = appColors().statusSuccess, modifier = Modifier.size(14.dp))
        }
      }
      Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
        if (song.explicit) ExplicitBadge(compact = true)
        Text(
          if (song.album.isNotEmpty()) "${song.artists} · ${song.album}" else song.artists,
          color = appColors().textMuted,
          fontSize = 12.sp,
          maxLines = 1,
          overflow = TextOverflow.Ellipsis
        )
      }
    }
    IconButton(onClick = { model.enqueueNext(song) }, modifier = Modifier.size(32.dp)) {
      Icon(Icons.Rounded.AddCircleOutline, null, tint = appColors().textFaint, modifier = Modifier.size(19.dp))
    }
    IconButton(onClick = { model.toggleLike(song) }, modifier = Modifier.size(32.dp)) {
      Icon(
        if (model.isLiked(song.id)) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder,
        null,
        tint = if (model.isLiked(song.id)) accent else appColors().textFaint,
        modifier = Modifier.size(19.dp)
      )
    }
  }
}

