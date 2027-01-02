package com.youtiaomusic.app

import android.app.Application
import android.content.ComponentName
import android.net.Uri
import android.os.Bundle
import android.webkit.CookieManager
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.VideoView
import androidx.compose.ui.viewinterop.AndroidView
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.Spring
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.basicMarquee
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
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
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
internal fun DynamicCoverVideo(
  url: String?,
  playing: Boolean,
  modifier: Modifier = Modifier,
  fallback: @Composable () -> Unit
) {
  var failed by remember(url) { mutableStateOf(false) }
  var prepared by remember(url) { mutableStateOf(false) }
  var ready by remember(url) { mutableStateOf(false) }
  var viewRef by remember { mutableStateOf<VideoView?>(null) }
  val videoAlpha by animateFloatAsState(
    targetValue = if (playing && ready && !failed) 1f else 0f,
    animationSpec = tween(durationMillis = 700),
    label = "dynamicCoverAlpha"
  )

  LaunchedEffect(url, playing, prepared) {
    val view = viewRef ?: return@LaunchedEffect
    if (!prepared || failed || url.isNullOrBlank()) return@LaunchedEffect
    if (playing) {
      if (!view.isPlaying) view.start()
      if (!ready) {
        delay(260)
        if (playing) ready = true
      }
    } else {
      delay(740)
      if (!playing && view.isPlaying) view.pause()
    }
  }

  Box(modifier) {
    fallback()
    if (!url.isNullOrBlank() && !failed) {
      AndroidView(
        factory = { context ->
          VideoView(context).apply {
            alpha = 0f
            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
              setAudioFocusRequest(android.media.AudioManager.AUDIOFOCUS_NONE)
            }
            setOnPreparedListener { player ->
              player.isLooping = true
              player.setVolume(0f, 0f)
              player.setOnInfoListener { _, what, _ ->
                if (what == android.media.MediaPlayer.MEDIA_INFO_VIDEO_RENDERING_START) {
                  ready = true
                }
                false
              }
              prepared = true
              if (playing) start()
            }
            setOnErrorListener { _, _, _ ->
              failed = true
              true
            }
            viewRef = this
          }
        },
        update = { view ->
          viewRef = view
          view.alpha = videoAlpha
          if (view.tag != url) {
            view.tag = url
            prepared = false
            ready = false
            view.setVideoURI(Uri.parse(url))
          }
        },
        modifier = Modifier.fillMaxSize()
      )
    }
  }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun SyncedLyricList(
  model: MusicModel,
  activeIdx: Int,
  accent: Color,
  compact: Boolean,
  modifier: Modifier = Modifier
) {
  BoxWithConstraints(modifier) {
    val listState = rememberLazyListState()
    var manualUntil by remember { mutableLongStateOf(0L) }
    val topPad = (maxHeight * 0.42f).coerceAtLeast(100.dp)
    val bottomPad = (maxHeight * 0.46f).coerceAtLeast(120.dp)

    LaunchedEffect(listState) {
      listState.interactionSource.interactions.collect { interaction ->
        if (interaction is androidx.compose.foundation.interaction.DragInteraction.Start) {
          manualUntil = System.currentTimeMillis() + 2200L
        }
      }
    }
    LaunchedEffect(activeIdx, model.lyricLines.size) {
      if (model.lyricLines.isNotEmpty() && System.currentTimeMillis() >= manualUntil) {
        val target = activeIdx.coerceAtLeast(0)
        val info = listState.layoutInfo
        val item = info.visibleItemsInfo.firstOrNull { it.index == target }
        if (item != null) {
          val anchor = info.viewportStartOffset + (info.viewportEndOffset - info.viewportStartOffset) * 0.42f
          val delta = item.offset + item.size / 2f - anchor
          if (abs(delta) > 1.5f) {
            runCatching { listState.animateScrollBy(delta, tween(640, easing = CubicBezierEasing(0.22f, 1f, 0.36f, 1f))) }
          }
        } else {
          runCatching { listState.animateScrollToItem(target, 0) }
        }
      }
    }

    LazyColumn(
      state = listState,
      modifier = Modifier
        .fillMaxSize()
        .graphicsLayer(compositingStrategy = CompositingStrategy.Offscreen)
        .drawWithContent {
          drawContent()
          drawRect(
            brush = Brush.verticalGradient(
              0f to Color.Transparent,
              0.14f to Color.Black,
              0.84f to Color.Black,
              1f to Color.Transparent
            ),
            blendMode = BlendMode.DstIn
          )
        },
      contentPadding = PaddingValues(top = topPad, bottom = bottomPad),
      verticalArrangement = Arrangement.spacedBy(if (compact) 14.dp else 18.dp)
    ) {
      itemsIndexed(model.lyricLines, key = { idx, l -> "ly-$idx-${l.timeMs}" }) { idx, line ->
        val isCurrent = idx == activeIdx
        val right = line.agent == "v2"
        val align = if (right) TextAlign.End else TextAlign.Start
        val lineScale by animateFloatAsState(
          targetValue = if (isCurrent) 1f else 0.85f,
          animationSpec = spring(stiffness = Spring.StiffnessLow, dampingRatio = 0.82f),
          label = "lyricLineScale"
        )
        val lineAlpha by animateFloatAsState(
          targetValue = when {
            isCurrent -> 1f
            activeIdx >= 0 && abs(idx - activeIdx) == 1 -> 0.56f
            else -> 0.34f
          },
          animationSpec = tween(420),
          label = "lyricLineAlpha"
        )
        val nextTimeMs = model.lyricLines.getOrNull(idx + 1)?.timeMs ?: -1L
        val introDots = idx == 0 && line.timeMs >= 3000L
        val postWindow = if (nextTimeMs > 0L) interludeWindow(line, nextTimeMs) else null
        Column(
          Modifier
            .fillMaxWidth()
            .graphicsLayer {
              scaleX = lineScale
              scaleY = lineScale
              alpha = lineAlpha
              transformOrigin = TransformOrigin(if (right) 1f else 0f, 0.5f)
            }
            .clickable {
              manualUntil = 0L
              model.seekTo(line.timeMs)
            }
            .padding(vertical = 4.dp)
        ) {
          if (introDots) {
            val introEnd = line.timeMs - 380L
            val p = if (activeIdx == -1 && introEnd - 300L >= 1200L && model.elapsedMs in 300L until introEnd) {
              ((model.elapsedMs - 300L).toFloat() / (introEnd - 300L).coerceAtLeast(1L)).coerceIn(0f, 1f)
            } else -1f
            InterludeDots(p, right, accent)
          }
          if (isCurrent && line.words.isNotEmpty()) {
            FlowRow(
              modifier = Modifier.fillMaxWidth().padding(top = 6.dp, bottom = 4.dp, start = 2.dp, end = 2.dp),
              horizontalArrangement = if (right) Arrangement.End else Arrangement.Start
            ) {
              line.words.forEach { w ->
                val dur = (w.endMs - w.startMs).coerceAtLeast(140L).toFloat()
                val p = ((model.elapsedMs - w.startMs) / dur).coerceIn(0f, 1f)
                val sinP = sin(p * PI).toFloat()
                val wordAlpha = 0.36f + 0.64f * p
                val liftPx = if (p > 0f) (-7f * sinP - 2f * p) else 0f
                val popScale = 1f + 0.045f * sinP
                Text(
                  text = w.text,
                  color = (if (line.isBackground) appColors().textSecondary else appColors().textPrimary).copy(alpha = wordAlpha),
                  fontSize = if (line.isBackground) (if (compact) 15.sp else 17.sp) else (if (compact) 21.sp else 24.sp),
                  fontWeight = if (line.isBackground) FontWeight.Medium else FontWeight.Bold,
                  lineHeight = if (line.isBackground) (if (compact) 22.sp else 25.sp) else (if (compact) 30.sp else 35.sp),
                  modifier = Modifier.graphicsLayer {
                    translationY = liftPx
                    scaleX = popScale
                    scaleY = popScale
                  }
                )
              }
            }
          } else {
            Text(
              line.text,
              color = if (line.isBackground) appColors().textSecondary else appColors().textPrimary,
              fontSize = if (line.isBackground) (if (compact) 15.sp else 17.sp) else (if (compact) 21.sp else 24.sp),
              fontWeight = if (line.isBackground) FontWeight.Medium else FontWeight.Bold,
              lineHeight = if (line.isBackground) (if (compact) 22.sp else 25.sp) else (if (compact) 30.sp else 35.sp),
              textAlign = align,
              modifier = Modifier.fillMaxWidth()
            )
          }
          if (model.showRomanization && line.romanization.isNotEmpty()) {
            Text(line.romanization, color = if (isCurrent) appColors().textSecondary else appColors().textLyricInactive, fontSize = 12.sp, textAlign = align, modifier = Modifier.fillMaxWidth())
          }
          if (model.showTranslation && line.translation.isNotEmpty()) {
            Text(line.translation, color = if (isCurrent) accent else appColors().textLyricInactive, fontSize = 14.sp, textAlign = align, modifier = Modifier.fillMaxWidth())
          }
          if (postWindow != null) {
            val p = if (isCurrent && model.elapsedMs >= postWindow.first && model.elapsedMs < postWindow.last) {
              ((model.elapsedMs - postWindow.first).toFloat() / (postWindow.last - postWindow.first).coerceAtLeast(1L)).coerceIn(0f, 1f)
            } else -1f
            InterludeDots(p, right, accent)
          }
        }
      }
    }
  }
}

// Returns the idle window after a line, or null when the gap is too short for dots.
internal fun interludeWindow(line: LyricLine, nextTimeMs: Long): LongRange? {
  if (nextTimeMs <= line.timeMs) return null
  val hasRealEnd = line.words.isNotEmpty() || (line.endMs > line.timeMs && line.endMs < nextTimeMs - 300L)
  val singEnd = if (hasRealEnd) {
    maxOf(line.endMs, line.words.lastOrNull()?.endMs ?: line.endMs)
  } else {
    line.timeMs + (line.text.length * 250L).coerceIn(2200L, 5200L)
  }
  if (nextTimeMs - singEnd < 3000L) return null
  val start = singEnd + 200L
  val end = nextTimeMs - 380L
  if (end - start < 1200L) return null
  return start..end
}

@Composable
private fun InterludeDots(progress: Float, right: Boolean, accent: Color) {
  val visible = progress >= 0f
  val reveal by animateFloatAsState(if (visible) 1f else 0f, tween(220), label = "interludeReveal")
  if (reveal <= 0.01f) return
  Row(
    Modifier
      .fillMaxWidth()
      .height((38f * reveal).dp)
      .padding(horizontal = 4.dp)
      .graphicsLayer {
        alpha = reveal
        scaleX = 0.65f + 0.35f * reveal
        scaleY = 0.65f + 0.35f * reveal
        transformOrigin = TransformOrigin(if (right) 1f else 0f, 0.5f)
      },
    horizontalArrangement = Arrangement.spacedBy(10.dp, if (right) Alignment.End else Alignment.Start),
    verticalAlignment = Alignment.CenterVertically
  ) {
    val p = progress.coerceAtLeast(0f)
    repeat(3) { i ->
      val fill = ((p - i / 3f) * 3f).coerceIn(0f, 1f)
      val sinFill = sin(fill * PI).toFloat()
      val liftPx = if (fill > 0f) (-7f * sinFill - 2f * fill) else 0f
      val dotScale = 0.85f + 0.22f * fill + 0.14f * sinFill
      Box(
        Modifier
          .size(9.dp)
          .graphicsLayer {
            translationY = liftPx
            scaleX = dotScale
            scaleY = dotScale
            alpha = 0.22f + 0.78f * fill
          }
          .shadow((8f * sinFill + 3f * fill).dp, CircleShape, false, accent, accent)
          .clip(CircleShape)
          .background(appColors().textPrimary)
      )
    }
  }
}

@Composable
private fun PlayModeIcon(model: MusicModel, accent: Color, compact: Boolean) {
  val colors = appColors()
  if (model.heartbeatActive) {
    val tint = accent.copy(alpha = if (colors == DarkAppColors) 0.42f else 0.27f)
    Box(
      Modifier.size(if (compact) 32.dp else 36.dp).background(tint, CircleShape),
      contentAlignment = Alignment.Center
    ) {
      Icon(
        painterResource(R.drawable.ic_heartbeat), "心动模式",
        modifier = Modifier.size(if (compact) 18.dp else 21.dp),
        tint = tint.compositeOver(colors.textPrimary)
      )
    }
  } else {
    val loopTint = if (compact) colors.textMuted else colors.textSecondary
    Icon(
      when (model.playMode) {
        PlayMode.REPEAT -> Icons.Rounded.RepeatOne
        PlayMode.SHUFFLE -> Icons.Rounded.Shuffle
        PlayMode.SEQUENTIAL -> Icons.Rounded.PlaylistPlay
        PlayMode.LOOP -> Icons.Rounded.Repeat
      },
      null,
      tint = if (model.playMode == PlayMode.LOOP) loopTint else accent
    )
  }
}

@Composable
internal fun LandscapeNowPlayingContent(
  model: MusicModel,
  song: Song,
  activeIdx: Int,
  accent: Color,
  coverScale: Float,
  onArtistTap: () -> Unit
) {
  var dragging by remember { mutableStateOf(false) }
  var dragPos by remember { mutableFloatStateOf(0f) }
  val shownPos = if (dragging) dragPos else model.elapsedMs.toFloat()

  Row(
    Modifier
      .fillMaxSize()
      .displayCutoutPadding()
      .statusBarsPadding()
      .navigationBarsPadding()
      .padding(horizontal = 22.dp, vertical = 10.dp),
    horizontalArrangement = Arrangement.spacedBy(16.dp)
  ) {
    // Left Column (46%): Collapse + Vertically Centered Minimalist Cover + Controls
    Column(Modifier.weight(0.46f).fillMaxHeight()) {
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        IconButton(onClick = { model.expanded = false }, modifier = Modifier.size(34.dp)) {
          Icon(Icons.Rounded.KeyboardArrowDown, null, tint = appColors().textSecondary)
        }
        Spacer(Modifier.weight(1f))
        CommentButton(model, song, accent)
        val remoteActive = model.syncRole == "client" && model.syncConnected
        val syncActive = remoteActive || model.syncPeers.isNotEmpty()
        Row(
          Modifier
            .clip(RoundedCornerShape(16.dp))
            .background(if (remoteActive) appColors().surfaceCard else Color.Transparent)
            .clickable { model.openSyncSheet() }
            .padding(horizontal = 8.dp, vertical = 5.dp),
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.spacedBy(5.dp)
        ) {
          Icon(
            Icons.Rounded.Devices,
            null,
            tint = if (syncActive) appColors().statusSuccess else appColors().textSecondary,
            modifier = Modifier.size(18.dp)
          )
          if (remoteActive) {
            Text(
              model.syncHostName.ifBlank { "其他设备" },
              color = appColors().statusSuccess,
              fontSize = 11.sp,
              fontWeight = FontWeight.Bold,
              maxLines = 1,
              overflow = TextOverflow.Ellipsis,
              modifier = Modifier.widthIn(max = 96.dp)
            )
          }
        }
      }
      Column(
        Modifier.weight(1f).fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically)
      ) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
          AsyncImage(
            song.cover,
            null,
            Modifier.size(112.dp).scale(coverScale).clip(RoundedCornerShape(16.dp)).background(appColors().surfaceSolid),
            contentScale = ContentScale.Crop
          )
          Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
              Text(song.title, color = appColors().textPrimary, fontSize = 18.sp, fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
              if (song.explicit) ExplicitBadge(compact = false)
            }
            Text(
              song.artists,
              color = appColors().textSecondary,
              fontSize = 13.sp,
              maxLines = 1,
              overflow = TextOverflow.Ellipsis,
              modifier = Modifier.clickable { onArtistTap() }
            )
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.padding(top = 4.dp)) {
              Icon(
                if (model.isLiked(song.id)) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder,
                null,
                tint = if (model.isLiked(song.id)) accent else appColors().textSecondary,
                modifier = Modifier.size(20.dp).clickable { model.toggleLike(song) }
              )
              Icon(
                Icons.Rounded.PlaylistAdd,
                null,
                tint = appColors().textSecondary,
                modifier = Modifier.size(20.dp).clickable { model.openPlaylistPicker(song) }
              )
              if (song.id in model.downloadingIds) {
                CircularProgressIndicator(Modifier.size(16.dp), color = accent, strokeWidth = 2.dp)
              } else {
                Icon(
                  if (model.findDownload(song.id) != null) Icons.Rounded.CheckCircle else Icons.Rounded.Download,
                  null,
                  tint = if (model.findDownload(song.id) != null) appColors().statusSuccess else appColors().textSecondary,
                  modifier = Modifier.size(20.dp).clickable { model.downloadSong(song) }
                )
              }
              Box(
                Modifier.clip(RoundedCornerShape(10.dp)).background(appColors().surfaceCard).clickable { model.qualitySheetOpen = true }.padding(horizontal = 8.dp, vertical = 3.dp)
              ) {
                Text((if (model.isLocalPlayback) "本地 · ${model.actualQuality.label}" else model.actualQuality.label) + " ▾", color = accent, fontSize = 11.sp, fontWeight = FontWeight.Medium)
              }
            }
          }
        }

        Column {
          if (model.mixing) Text("AutoMix", color = accent, fontSize = 12.sp, fontWeight = FontWeight.Bold)
          Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
            if (model.mixing) {
              Box(
                Modifier
                  .fillMaxWidth()
                  .padding(horizontal = 10.dp)
                  .height(4.dp)
                  .shadow(14.dp, CircleShape, false, accent, accent)
                  .background(accent.copy(alpha = 0.7f), CircleShape)
              )
            }
            Slider(
              value = shownPos.coerceIn(0f, model.durationMs.coerceAtLeast(1L).toFloat()),
              onValueChange = { dragging = true; dragPos = it },
              valueRange = 0f..model.durationMs.coerceAtLeast(1L).toFloat(),
              onValueChangeFinished = { model.seekTo(dragPos.toLong()); dragging = false },
              colors = SliderDefaults.colors(thumbColor = appColors().textPrimary, activeTrackColor = if (model.mixing) accent else appColors().textPrimary, inactiveTrackColor = appColors().surfaceElevated)
            )
          }
          Row(Modifier.fillMaxWidth()) {
            Text(Catalog.formatTime(shownPos.toLong()), color = appColors().textMuted, fontSize = 10.sp)
            Spacer(Modifier.weight(1f))
            Text(Catalog.formatTime(model.durationMs), color = appColors().textMuted, fontSize = 10.sp)
          }
        }

        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
          IconButton(onClick = { model.cyclePlayMode() }, modifier = Modifier.size(38.dp)) {
            PlayModeIcon(model, accent, compact = true)
          }
          IconButton(onClick = { model.stepTrack(-1) }, modifier = Modifier.size(44.dp)) {
            Icon(Icons.Rounded.SkipPrevious, null, tint = appColors().textPrimary, modifier = Modifier.size(28.dp))
          }
          IconButton(onClick = { model.togglePlay() }, modifier = Modifier.size(50.dp).clip(CircleShape).background(appColors().textPrimary)) {
            Icon(if (model.playing) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, null, tint = appColors().onAccent, modifier = Modifier.size(26.dp))
          }
          IconButton(onClick = { model.stepTrack(1) }, modifier = Modifier.size(44.dp)) {
            Icon(Icons.Rounded.SkipNext, null, tint = appColors().textPrimary, modifier = Modifier.size(28.dp))
          }
          IconButton(onClick = { model.queueSheetOpen = true }, modifier = Modifier.size(38.dp)) {
            Icon(Icons.AutoMirrored.Rounded.QueueMusic, null, tint = if (model.queueSheetOpen) accent else appColors().textMuted)
          }
        }
      }
    }

    // Right Column (54%): Minimalist Centered Live Lyrics
    Column(Modifier.weight(0.54f).fillMaxHeight(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Spacer(Modifier.weight(1f))
        Text(
          "译",
          color = if (model.showTranslation) accent else appColors().textFaint,
          fontSize = 12.sp,
          fontWeight = if (model.showTranslation) FontWeight.Bold else FontWeight.Normal,
          modifier = Modifier.clickable { model.toggleTranslation() }.padding(horizontal = 5.dp, vertical = 4.dp)
        )
        Text(
          "音",
          color = if (model.showRomanization) accent else appColors().textFaint,
          fontSize = 12.sp,
          fontWeight = if (model.showRomanization) FontWeight.Bold else FontWeight.Normal,
          modifier = Modifier.clickable { model.toggleRomanization() }.padding(horizontal = 5.dp, vertical = 4.dp)
        )
      }
      if (model.lyricsLoading) {
        Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = accent) }
      } else if (model.lyricsSynced && model.lyricLines.isNotEmpty()) {
        SyncedLyricList(model, activeIdx, accent, compact = true, modifier = Modifier.weight(1f).fillMaxWidth().padding(horizontal = 8.dp))
      } else {
        Box(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(12.dp)) {
          Text(model.plainLyric.ifBlank { "暂无歌词" }, color = appColors().textSecondary, fontSize = 16.sp, lineHeight = 28.sp)
        }
      }
    }
  }
}

@Composable
internal fun NowPlayingStage(
  model: MusicModel,
  accent: Color,
  glowTop: Color,
  glowMid: Color,
  glassTint: Color,
  dockTint: Color,
  isSplitPane: Boolean,
  isLandscapePhone: Boolean = false
) {
  val song = model.currentSong
  LaunchedEffect(song?.id, model.account?.id) {
    song?.let { model.loadDynamicCover(it) }
  }
  var showArtistPicker by remember { mutableStateOf(false) }
  val handleArtistTap: () -> Unit = {
    val list = song?.resolvedArtists().orEmpty()
    if (list.size == 1) {
      if (!isSplitPane || isLandscapePhone) model.expanded = false
      model.openArtist(list[0].id, list[0].name)
    } else if (list.size > 1) {
      showArtistPicker = true
    }
  }
  val activeIdx = Catalog.activeLyricIndex(model.lyricLines, model.elapsedMs)
  val coverScale by animateFloatAsState(
    targetValue = if (model.playing) 1f else 0.91f,
    animationSpec = spring(stiffness = Spring.StiffnessLow, dampingRatio = 0.72f),
    label = "coverScale"
  )
  val pillOffset by animateDpAsState(
    targetValue = if (model.lyricsMode) 58.dp else 0.dp,
    animationSpec = spring(stiffness = Spring.StiffnessMediumLow, dampingRatio = 0.78f),
    label = "playerPillOffset"
  )

  Box(
    Modifier
      .fillMaxSize()
      .background(Brush.verticalGradient(listOf(glowTop, glowMid, appColors().bgSecondary)))
  ) {
    if (isLandscapePhone && !isSplitPane && song != null) {
      LandscapeNowPlayingContent(model, song, activeIdx, accent, coverScale, onArtistTap = handleArtistTap)
    } else {
    Column(
      Modifier
        .fillMaxSize()
        .statusBarsPadding()
        .navigationBarsPadding()
        .padding(horizontal = 20.dp, vertical = 12.dp),
      verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        if (!isSplitPane) {
          IconButton(onClick = { model.expanded = false }, modifier = Modifier.size(38.dp).clip(CircleShape).background(appColors().borderStrong)) {
            Icon(Icons.Rounded.KeyboardArrowDown, null, tint = appColors().textPrimary)
          }
        } else {
          Spacer(Modifier.size(38.dp))
        }
        Spacer(Modifier.weight(1f))
        Box(
          Modifier
            .width(124.dp)
            .height(36.dp)
            .clip(RoundedCornerShape(18.dp))
            .background(appColors().borderStrong)
            .padding(4.dp)
        ) {
          Box(
            Modifier
              .offset(x = pillOffset)
              .width(58.dp)
              .height(28.dp)
              .clip(RoundedCornerShape(14.dp))
              .background(appColors().textPrimary)
          )
          Row(Modifier.fillMaxSize()) {
            listOf(false to "封面", true to "歌词").forEach { (isLyric, label) ->
              val selected = model.lyricsMode == isLyric
              Box(
                Modifier
                  .width(58.dp)
                  .height(28.dp)
                  .clickable { model.lyricsMode = isLyric },
                contentAlignment = Alignment.Center
              ) {
                Text(label, color = if (selected) appColors().onAccent else appColors().textBody, fontSize = 13.sp, fontWeight = FontWeight.Bold)
              }
            }
          }
        }
        Spacer(Modifier.weight(1f))
        if (song != null) CommentButton(model, song, accent)
        val remoteActive = model.syncRole == "client" && model.syncConnected
        val syncActive = remoteActive || model.syncPeers.isNotEmpty()
        IconButton(
          onClick = { model.openSyncSheet() },
          modifier = Modifier
            .size(38.dp)
            .clip(CircleShape)
            .background(appColors().borderStrong)
        ) {
          Icon(
            Icons.Rounded.Devices,
            null,
            tint = if (syncActive) appColors().statusSuccess else appColors().textPrimary,
            modifier = Modifier.size(19.dp)
          )
        }
      }

      if (song == null) {
        Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
          Text("选择一首喜欢的歌开始播放", color = appColors().textSecondary)
        }
      } else {
        val pagerState = rememberPagerState(initialPage = if (model.lyricsMode) 1 else 0, pageCount = { 2 })
        LaunchedEffect(model.lyricsMode) {
          val target = if (model.lyricsMode) 1 else 0
          if (pagerState.currentPage != target) pagerState.animateScrollToPage(target)
        }
        LaunchedEffect(pagerState.currentPage) {
          model.lyricsMode = pagerState.currentPage == 1
        }
        HorizontalPager(state = pagerState, modifier = Modifier.weight(1f).fillMaxWidth()) { page ->
          if (page == 0) {
            Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) {
              BoxWithConstraints(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                val maxCap = if (isSplitPane) 250.dp else 290.dp
                val coverSize = minOf(maxWidth - 32.dp, maxHeight - 12.dp, maxCap).coerceAtLeast(96.dp)
                DynamicCoverVideo(
                  model.dynamicCoverUrl(song),
                  model.playing,
                  Modifier
                    .size(coverSize)
                    .scale(coverScale)
                    .clip(RoundedCornerShape(24.dp))
                    .background(appColors().surfaceSolid)
                    .clickable { model.lyricsMode = true }
                ) {
                  AsyncImage(song.cover, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                }
              }
              Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Column(Modifier.weight(1f)) {
                  Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.fillMaxWidth()) {
                    Text(song.title, color = appColors().textPrimary, fontSize = 22.sp, fontWeight = FontWeight.Bold, maxLines = 1, modifier = Modifier.weight(1f, fill = false).basicMarquee())
                    if (song.explicit) ExplicitBadge(compact = false)
                  }
                  Text(
                    song.artists,
                    color = appColors().textSecondary,
                    fontSize = 14.sp,
                    maxLines = 1,
                    modifier = Modifier.clickable { handleArtistTap() }
                  )
                }
                IconButton(
                  onClick = { model.openPlaylistPicker(song) },
                  modifier = Modifier.size(38.dp).clip(CircleShape).background(appColors().surfaceElevated)
                ) {
                  Icon(Icons.Rounded.PlaylistAdd, null, tint = appColors().textPrimary)
                }
                IconButton(
                  onClick = { model.downloadSong(song) },
                  modifier = Modifier.size(38.dp).clip(CircleShape).background(appColors().surfaceElevated)
                ) {
                  if (song.id in model.downloadingIds) {
                    CircularProgressIndicator(Modifier.size(18.dp), color = accent, strokeWidth = 2.dp)
                  } else {
                    Icon(
                      if (model.findDownload(song.id) != null) Icons.Rounded.CheckCircle else Icons.Rounded.Download,
                      null,
                      tint = if (model.findDownload(song.id) != null) appColors().statusSuccess else appColors().textPrimary
                    )
                  }
                }
                IconButton(
                  onClick = { model.toggleLike(song) },
                  modifier = Modifier.size(38.dp).clip(CircleShape).background(appColors().surfaceElevated)
                ) {
                  Icon(if (model.isLiked(song.id)) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder, null, tint = if (model.isLiked(song.id)) accent else appColors().textPrimary)
                }
              }

              Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(
                  Modifier
                    .clip(RoundedCornerShape(12.dp))
                    .background(appColors().surfaceElevated)
                    .clickable { model.qualitySheetOpen = true }
                    .padding(horizontal = 10.dp, vertical = 4.dp)
                ) {
                  Text(
                    (if (model.isLocalPlayback) "本地 · ${model.actualQuality.label}" else model.actualQuality.label) + " ▾",
                    color = accent,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold
                  )
                }
                if (model.syncRole == "client" && model.syncConnected) {
                  Row(
                    Modifier
                      .clip(RoundedCornerShape(12.dp))
                      .background(appColors().surfaceElevated)
                      .clickable { model.openSyncSheet() }
                      .padding(horizontal = 9.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                  ) {
                    Icon(Icons.Rounded.Devices, null, tint = appColors().statusSuccess, modifier = Modifier.size(13.dp))
                    Text(
                      "正在 ${model.syncHostName.ifBlank { "其他设备" }} 播放 ▾",
                      color = appColors().statusSuccess,
                      fontSize = 11.sp,
                      fontWeight = FontWeight.Bold,
                      maxLines = 1,
                      overflow = TextOverflow.Ellipsis
                    )
                  }
                }
                if (model.isTrialStream) {
                  Box(Modifier.clip(RoundedCornerShape(12.dp)).background(appColors().statusWarningBg).padding(horizontal = 9.dp, vertical = 4.dp)) {
                    Text("试听片段", color = appColors().statusWarning, fontSize = 11.sp)
                  }
                }
              }

              val preview = when {
                model.lyricsLoading -> "正在同步歌词…"
                model.lyricsSynced && model.lyricLines.isNotEmpty() -> model.lyricLines[activeIdx.coerceAtLeast(0)].text
                else -> model.plainLyric.lineSequence().firstOrNull().orEmpty().ifBlank { "点击查看歌词" }
              }
              Column(
                Modifier
                  .fillMaxWidth()
                  .clip(RoundedCornerShape(16.dp))
                  .background(glassTint)
                  .border(0.7.dp, appColors().surfaceElevated, RoundedCornerShape(16.dp))
                  .clickable { model.lyricsMode = true }
                  .padding(horizontal = 16.dp, vertical = 10.dp)
              ) {
                Text(preview, color = appColors().textPrimary, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                val trans = if (model.showTranslation && activeIdx in model.lyricLines.indices) model.lyricLines[activeIdx].translation else ""
                if (trans.isNotEmpty()) Text(trans, color = accent, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
              }
            }
          } else {
            // AMLL Word-by-Word + Duet Lyrics Stage
            Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
              Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                AsyncImage(song.cover, null, Modifier.size(40.dp).clip(RoundedCornerShape(10.dp)).clickable { model.lyricsMode = false }, contentScale = ContentScale.Crop)
                Column(Modifier.weight(1f).clickable { model.lyricsMode = false }) {
                  Text(song.title, color = appColors().textPrimary, fontWeight = FontWeight.Bold, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                  Text(song.artists, color = appColors().textSecondary, fontSize = 12.sp, maxLines = 1)
                }
                MiniToggle("译", model.showTranslation, accent) { model.toggleTranslation() }
                MiniToggle("音", model.showRomanization, accent) { model.toggleRomanization() }
              }

              if (model.lyricsLoading) {
                Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = accent) }
              } else if (model.lyricsSynced && model.lyricLines.isNotEmpty()) {
                SyncedLyricList(model, activeIdx, accent, compact = false, modifier = Modifier.weight(1f).fillMaxWidth())
              } else {
              Box(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(vertical = 20.dp)) {
                Text(model.plainLyric.ifBlank { "暂无歌词" }, color = appColors().textBody, fontSize = 18.sp, lineHeight = 32.sp)
              }
            }
          }
          }
        }

        // Slider & Transport Controls
        var dragging by remember { mutableStateOf(false) }
        var dragPos by remember { mutableFloatStateOf(0f) }
        val shownPos = if (dragging) dragPos else model.elapsedMs.toFloat()

        Column {
          if (model.mixing) Text("AutoMix", color = accent, fontSize = 12.sp, fontWeight = FontWeight.Bold)
          Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
            if (model.mixing) {
              Box(
                Modifier
                  .fillMaxWidth()
                  .padding(horizontal = 10.dp)
                  .height(4.dp)
                  .shadow(14.dp, CircleShape, false, accent, accent)
                  .background(accent.copy(alpha = 0.7f), CircleShape)
              )
            }
            Slider(
              value = shownPos.coerceIn(0f, model.durationMs.coerceAtLeast(1L).toFloat()),
              onValueChange = { dragging = true; dragPos = it },
              valueRange = 0f..model.durationMs.coerceAtLeast(1L).toFloat(),
              onValueChangeFinished = { model.seekTo(dragPos.toLong()); dragging = false },
              colors = SliderDefaults.colors(thumbColor = appColors().textPrimary, activeTrackColor = accent, inactiveTrackColor = appColors().borderStrong)
            )
          }
          Row(Modifier.fillMaxWidth()) {
            Text(Catalog.formatTime(shownPos.toLong()), color = appColors().textSecondary, fontSize = 11.sp)
            Spacer(Modifier.weight(1f))
            Text(Catalog.formatTime(model.durationMs), color = appColors().textSecondary, fontSize = 11.sp)
          }
        }

        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
          IconButton(onClick = { model.cyclePlayMode() }) {
            PlayModeIcon(model, accent, compact = false)
          }
          IconButton(onClick = { model.stepTrack(-1) }, modifier = Modifier.size(52.dp)) {
            Icon(Icons.Rounded.SkipPrevious, null, tint = appColors().textPrimary, modifier = Modifier.size(34.dp))
          }
          IconButton(
            onClick = { model.togglePlay() },
            modifier = Modifier.size(66.dp).clip(CircleShape).background(appColors().textPrimary)
          ) {
            Icon(if (model.playing) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, null, tint = appColors().onAccent, modifier = Modifier.size(34.dp))
          }
          IconButton(onClick = { model.stepTrack(1) }, modifier = Modifier.size(52.dp)) {
            Icon(Icons.Rounded.SkipNext, null, tint = appColors().textPrimary, modifier = Modifier.size(34.dp))
          }
          IconButton(onClick = { model.queueSheetOpen = true }) {
            Icon(Icons.AutoMirrored.Rounded.QueueMusic, null, tint = if (model.queueSheetOpen) accent else appColors().textSecondary)
          }
        }
      }
    }
    }

    if (model.queueSheetOpen) {
      Box(Modifier.fillMaxSize().background(appColors().shadowColor).clickable { model.queueSheetOpen = false }) {
        Column(
          Modifier
            .align(Alignment.BottomCenter)
            .fillMaxWidth()
            .fillMaxHeight(0.62f)
            .clip(RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp))
            .background(dockTint)
            .clickable(enabled = false) {}
            .navigationBarsPadding()
            .padding(16.dp)
        ) {
          Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("播放队列 · ${model.queue.size} 首", color = appColors().textPrimary, fontWeight = FontWeight.Bold, fontSize = 17.sp, modifier = Modifier.weight(1f))
            val badge = model.sleepTimerBadge()
            if (badge.isNotEmpty()) {
              Box(
                Modifier.clip(RoundedCornerShape(10.dp)).background(appColors().surfaceCard).clickable { model.settingsOpen = true }.padding(horizontal = 8.dp, vertical = 4.dp)
              ) {
                Text(badge, color = accent, fontSize = 11.sp, fontWeight = FontWeight.Bold)
              }
            }
            if (!model.heartbeatActive && (model.queue.size > 2 || model.autoSmartOrder)) {
              Box(
                Modifier
                  .clip(RoundedCornerShape(10.dp))
                  .background(if (model.autoSmartOrder) accent else appColors().surfaceCard)
                  .clickable { model.enableAutoSmartOrder(!model.autoSmartOrder) }
                  .padding(horizontal = 8.dp, vertical = 4.dp)
              ) {
                Text(
                  if (model.autoSmartOrder) "自动顺滑" else "顺滑排歌",
                  color = if (model.autoSmartOrder) appColors().onAccent else accent,
                  fontSize = 11.sp,
                  fontWeight = FontWeight.Bold
                )
              }
            }
            if (model.queue.size > 1) {
              Box(
                Modifier.clip(RoundedCornerShape(10.dp)).background(appColors().surfaceCard).clickable { model.clearUpcomingQueue() }.padding(horizontal = 8.dp, vertical = 4.dp)
              ) {
                Text("清空待播", color = appColors().textMuted, fontSize = 12.sp)
              }
            }
            IconButton(onClick = { model.queueSheetOpen = false }) { Icon(Icons.Rounded.Close, null, tint = appColors().textPrimary) }
          }
          LazyColumn(Modifier.weight(1f)) {
            itemsIndexed(model.queue, key = { idx, s -> "qd-$idx-${s.id}" }) { idx, s ->
              Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.weight(1f)) { TrackRow(s, idx, model.queue, showIndex = true, model = model, accent = accent) }
                if (idx != model.currentIndex) {
                  IconButton(onClick = { model.removeQueueAt(idx) }, modifier = Modifier.size(32.dp)) {
                    Icon(Icons.Rounded.Close, null, tint = appColors().textFaint, modifier = Modifier.size(16.dp))
                  }
                }
              }
            }
          }
        }
      }
    }

    if (showArtistPicker && song != null) {
      val artistList = song.resolvedArtists()
      Box(
        Modifier.fillMaxSize().background(appColors().scrimOverlay).clickable { showArtistPicker = false },
        contentAlignment = Alignment.BottomCenter
      ) {
        Column(
          Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp))
            .background(dockTint)
            .border(0.8.dp, appColors().borderStrong, RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp))
            .clickable(enabled = false) {}
            .navigationBarsPadding()
            .padding(horizontal = 18.dp, vertical = 16.dp),
          verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
          Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text("选择歌手", color = appColors().textPrimary, fontWeight = FontWeight.Bold, fontSize = 17.sp, modifier = Modifier.weight(1f))
            IconButton(onClick = { showArtistPicker = false }) {
              Icon(Icons.Rounded.Close, null, tint = appColors().textPrimary)
            }
          }
          LazyColumn(
            Modifier.fillMaxWidth().heightIn(max = 320.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
          ) {
            itemsIndexed(artistList, key = { idx, c -> "ap-$idx-${c.id}-${c.name}" }) { _, credit ->
              Row(
                Modifier
                  .fillMaxWidth()
                  .clip(RoundedCornerShape(14.dp))
                  .background(appColors().surfaceCard)
                  .clickable {
                    showArtistPicker = false
                    if (!isSplitPane || isLandscapePhone) model.expanded = false
                    model.openArtist(credit.id, credit.name)
                  }
                  .padding(horizontal = 12.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)
              ) {
                Box(
                  Modifier.size(38.dp).clip(CircleShape).background(appColors().surfaceElevated),
                  contentAlignment = Alignment.Center
                ) {
                  Icon(Icons.Rounded.Person, null, tint = accent, modifier = Modifier.size(19.dp))
                }
                Text(credit.name, color = appColors().textPrimary, fontSize = 15.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                Icon(Icons.Rounded.ChevronRight, null, tint = appColors().textFaint, modifier = Modifier.size(18.dp))
              }
            }
          }
        }
      }
    }
  }
}

@Composable
internal fun MiniToggle(label: String, active: Boolean, accent: Color, onClick: () -> Unit) {
  Box(
    Modifier
      .clip(RoundedCornerShape(12.dp))
      .background(if (active) accent else appColors().surfaceElevated)
      .clickable(onClick = onClick)
      .padding(horizontal = 9.dp, vertical = 5.dp)
  ) {
    Text(label, color = if (active) appColors().onAccent else appColors().textBody, fontSize = 11.sp, fontWeight = FontWeight.Bold)
  }
}

