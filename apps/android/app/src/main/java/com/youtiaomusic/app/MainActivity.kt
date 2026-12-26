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

class MainActivity : ComponentActivity() {
  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    enableEdgeToEdge(
      statusBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
      navigationBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
    )
    setContent {
      YoutiaoApp()
    }
  }
}

internal fun formatBytes(bytes: Long): String = when {
  bytes >= 1024L * 1024L -> "%.1f MB".format(bytes / (1024.0 * 1024.0))
  bytes >= 1024L -> "${bytes / 1024L} KB"
  bytes > 0L -> "$bytes B"
  else -> "0 MB"
}

internal fun greeting(): String = when (Calendar.getInstance().get(Calendar.HOUR_OF_DAY)) {
  in 0..5 -> "夜深了"
  in 6..11 -> "上午好"
  in 12..17 -> "下午好"
  else -> "晚上好"
}

@Composable
fun YoutiaoApp(model: MusicModel = viewModel()) {
  val systemDark = isSystemInDarkTheme()
  val isDark = when (model.themeMode) {
    "light" -> false
    "dark" -> true
    else -> systemDark
  }
  val activity = LocalContext.current as? ComponentActivity
  LaunchedEffect(isDark) {
    activity?.enableEdgeToEdge(
      statusBarStyle = if (isDark) SystemBarStyle.dark(android.graphics.Color.TRANSPARENT) else SystemBarStyle.light(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT),
      navigationBarStyle = if (isDark) SystemBarStyle.dark(android.graphics.Color.TRANSPARENT) else SystemBarStyle.light(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT)
    )
  }

  val accent by animateColorAsState(if (isDark) model.palette.accent else model.palette.lightAccent, tween(450), label = "accent")
  val glowTop by animateColorAsState(if (isDark) model.palette.glowTop else model.palette.lightGlowTop, tween(550), label = "glowTop")
  val glowMid by animateColorAsState(if (isDark) model.palette.glowMid else model.palette.lightGlowMid, tween(550), label = "glowMid")
  val glassTint by animateColorAsState(if (isDark) model.palette.glassTint else model.palette.lightGlassTint, tween(450), label = "glassTint")
  val dockTint by animateColorAsState(if (isDark) model.palette.dockTint else model.palette.lightDockTint, tween(450), label = "dockTint")

  val scheme = if (isDark) {
    darkColorScheme(primary = accent, background = Color(0xFF0B0A0E), surface = Color(0xFF14121A))
  } else {
    lightColorScheme(primary = accent, background = Color(0xFFF6F6F7), surface = Color(0xFFFFFFFF))
  }

  CompositionLocalProvider(LocalAppColors provides if (isDark) DarkAppColors else LightAppColors) {
  MaterialTheme(colorScheme = scheme) {
    BoxWithConstraints(
      Modifier
        .fillMaxSize()
        .background(appColors().bgPrimary)
    ) {
      val isLandscapePhone = maxWidth > maxHeight && maxHeight < 520.dp
      val wide = maxWidth >= 700.dp && maxHeight >= 520.dp

      BackHandler(enabled = model.syncOpen || model.qualitySheetOpen || model.playlistPickerSong != null || model.playlistPickerBatch.isNotEmpty() || model.qrOpen || model.settingsOpen || model.queueSheetOpen || (!wide && model.expanded) || model.activeArtist != null || model.activePlaylist != null || (model.activeTab == 0 && model.query.isNotBlank()) || model.activeTab != 0) {
        when {
          model.syncOpen -> model.syncOpen = false
          model.qualitySheetOpen -> model.qualitySheetOpen = false
          model.playlistPickerSong != null || model.playlistPickerBatch.isNotEmpty() -> {
            model.playlistPickerSong = null
            model.playlistPickerBatch = emptyList()
          }
          model.qrOpen -> model.closeQrLogin()
          model.settingsOpen -> model.settingsOpen = false
          model.queueSheetOpen -> model.queueSheetOpen = false
          !wide && model.expanded -> model.expanded = false
          model.activeArtist != null -> model.activeArtist = null
          model.activePlaylist != null -> when {
            model.playlistSelectMode -> model.exitPlaylistSelectMode()
            model.playlistFilter.isNotBlank() -> model.playlistFilter = ""
            else -> model.activePlaylist = null
          }
          model.activeTab == 0 && model.query.isNotBlank() -> model.clearSearch()
          model.activeTab != 0 -> model.activeTab = 0
        }
      }

      if (wide) {
        Row(Modifier.fillMaxSize()) {
          Box(Modifier.weight(1f).fillMaxHeight()) {
            MainBrowser(model, accent, glowTop, glowMid, glassTint, dockTint, wide = true)
          }
          Box(
            Modifier
              .width(420.dp)
              .fillMaxHeight()
              .border(0.8.dp, appColors().borderSubtle)
          ) {
            NowPlayingStage(model, accent, glowTop, glowMid, glassTint, dockTint, isSplitPane = true, isLandscapePhone = false)
          }
        }
      } else {
        MainBrowser(model, accent, glowTop, glowMid, glassTint, dockTint, wide = false, isLandscapePhone = isLandscapePhone)
        if (model.expanded) {
          NowPlayingStage(model, accent, glowTop, glowMid, glassTint, dockTint, isSplitPane = false, isLandscapePhone = isLandscapePhone)
        }
      }

      if (model.settingsOpen) SettingsDialog(model, accent, dockTint)
      if (model.syncOpen) SyncDeviceDialog(model, accent, dockTint)
      if (model.qrOpen) QrLoginDialog(model, accent, dockTint)
      if (model.createPlaylistOpen) CreatePlaylistDialog(model, accent, dockTint)
      if (model.qualitySheetOpen) QualityPickerDialog(model, accent, dockTint)
      if (model.playlistPickerSong != null || model.playlistPickerBatch.isNotEmpty()) {
        PlaylistPickerDialog(model, model.playlistPickerSong, model.playlistPickerBatch, accent, dockTint)
      }

      if (model.banner.isNotEmpty()) {
        Box(
          Modifier
            .align(Alignment.TopCenter)
            .statusBarsPadding()
            .padding(top = 10.dp)
            .clip(RoundedCornerShape(20.dp))
            .background(appColors().bgBanner)
            .border(0.8.dp, appColors().borderStrong, RoundedCornerShape(20.dp))
            .padding(horizontal = 16.dp, vertical = 9.dp)
        ) {
          Text(model.banner, color = appColors().textPrimary, fontSize = 13.sp, fontWeight = FontWeight.Medium)
        }
      }
    }
  }
  }
}

@Composable
private fun MainBrowser(
  model: MusicModel,
  accent: Color,
  glowTop: Color,
  glowMid: Color,
  glassTint: Color,
  dockTint: Color,
  wide: Boolean,
  isLandscapePhone: Boolean = false
) {
  Box(Modifier.fillMaxSize()) {
    Box(
      Modifier
        .fillMaxWidth()
        .height(340.dp)
        .background(Brush.verticalGradient(listOf(glowTop, glowMid, Color.Transparent)))
    )

    val bottomPad = when {
      isLandscapePhone && !wide -> 80.dp
      !wide && model.currentSong != null -> 168.dp
      else -> 96.dp
    }
    val activeArtist = model.activeArtist
    val activePlaylist = model.activePlaylist
    when {
      activeArtist != null -> ArtistDetailScreen(model, activeArtist, accent, bottomPad)
      activePlaylist != null -> PlaylistDetailScreen(model, activePlaylist, accent, bottomPad)
      model.activeTab == 0 -> HomeTab(model, accent, glassTint, bottomPad, isLandscapePhone = isLandscapePhone)
      else -> LibraryTab(model, accent, bottomPad)
    }

    Box(
      Modifier
        .align(Alignment.BottomCenter)
        .fillMaxWidth()
        .height(if (isLandscapePhone && !wide) 86.dp else if (!wide && model.currentSong != null) 204.dp else 132.dp)
        .background(Brush.verticalGradient(listOf(Color.Transparent, appColors().bgScrimMid, appColors().bgScrimBottom)))
    )

    if (isLandscapePhone && !wide) {
      Row(
        Modifier
          .align(Alignment.BottomCenter)
          .fillMaxWidth()
          .displayCutoutPadding()
          .navigationBarsPadding()
          .padding(horizontal = 16.dp, vertical = 8.dp),
        horizontalArrangement = if (model.currentSong != null) Arrangement.spacedBy(10.dp) else Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically
      ) {
        Box(Modifier.width(if (model.currentSong != null) 196.dp else 220.dp)) {
          FloatingGlassDock(model, accent, dockTint, compact = true)
        }
        if (model.currentSong != null) {
          Box(Modifier.weight(1f)) {
            FloatingMiniPlayer(model, accent, glassTint, compact = true)
          }
        }
      }
    } else {
      Column(
        Modifier
          .align(Alignment.BottomCenter)
          .fillMaxWidth()
          .navigationBarsPadding()
          .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
      ) {
        if (!wide && model.currentSong != null) {
          FloatingMiniPlayer(model, accent, glassTint)
        }
        FloatingGlassDock(model, accent, dockTint)
      }
    }
  }
}

@Composable
private fun FloatingMiniPlayer(model: MusicModel, accent: Color, glassTint: Color, compact: Boolean = false) {
  val song = model.currentSong ?: return
  val ratio = (model.elapsedMs.toFloat() / model.durationMs.coerceAtLeast(1L)).coerceIn(0f, 1f)
  val barH = if (compact) 54.dp else 62.dp
  val radius = if (compact) 27.dp else 20.dp
  Box(
    Modifier
      .fillMaxWidth()
      .height(barH)
      .clip(RoundedCornerShape(radius))
      .background(glassTint)
      .border(0.9.dp, appColors().borderStrong, RoundedCornerShape(radius))
      .clickable { model.expanded = true }
  ) {
    Row(
      Modifier.fillMaxSize().padding(horizontal = if (compact) 9.dp else 10.dp),
      verticalAlignment = Alignment.CenterVertically,
      horizontalArrangement = Arrangement.spacedBy(if (compact) 8.dp else 10.dp)
    ) {
      AsyncImage(song.cover, null, Modifier.size(if (compact) 38.dp else 44.dp).clip(RoundedCornerShape(if (compact) 9.dp else 10.dp)), contentScale = ContentScale.Crop)
      Column(Modifier.weight(1f)) {
        Text(song.title, color = appColors().textPrimary, fontWeight = FontWeight.Bold, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(song.artists, color = appColors().textSecondary, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
      }
      IconButton(onClick = { model.toggleLike(song) }, modifier = Modifier.size(34.dp)) {
        Icon(if (model.isLiked(song.id)) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder, null, tint = if (model.isLiked(song.id)) accent else appColors().textPrimary, modifier = Modifier.size(20.dp))
      }
      IconButton(onClick = { model.togglePlay() }, modifier = Modifier.size(if (compact) 34.dp else 38.dp).clip(CircleShape).background(appColors().surfaceElevated)) {
        Icon(if (model.playing) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, null, tint = appColors().textPrimary)
      }
      IconButton(onClick = { model.stepTrack(1) }, modifier = Modifier.size(34.dp)) {
        Icon(Icons.Rounded.SkipNext, null, tint = appColors().textPrimary)
      }
    }
    Box(Modifier.align(Alignment.BottomStart).fillMaxWidth().padding(horizontal = 14.dp).height(2.5.dp).background(appColors().surfaceCard)) {
      Box(Modifier.fillMaxWidth(ratio).fillMaxHeight().background(accent, RoundedCornerShape(2.dp)))
    }
  }
}

@Composable
private fun FloatingGlassDock(model: MusicModel, accent: Color, dockTint: Color, compact: Boolean = false) {
  val tabs = listOf(
    Triple(0, "首页", Icons.Rounded.Home),
    Triple(1, "音乐库", Icons.Rounded.LibraryMusic)
  )
  val barH = if (compact) 54.dp else 62.dp
  val radius = if (compact) 27.dp else 31.dp
  Row(
    Modifier
      .fillMaxWidth()
      .height(barH)
      .clip(RoundedCornerShape(radius))
      .background(dockTint)
      .border(0.9.dp, appColors().borderStrong, RoundedCornerShape(radius))
      .padding(6.dp),
    verticalAlignment = Alignment.CenterVertically
  ) {
    tabs.forEach { (idx, label, icon) ->
      val active = model.activeTab == idx
      Column(
        Modifier
          .weight(1f)
          .fillMaxHeight()
          .clip(RoundedCornerShape(if (compact) 21.dp else 25.dp))
          .background(if (active) appColors().surfaceElevated else Color.Transparent)
          .clickable {
            model.activeTab = idx
            model.activePlaylist = null
            model.activeArtist = null
          },
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center
      ) {
        Icon(icon, null, tint = if (active) accent else appColors().textSecondary, modifier = Modifier.size(if (compact) 18.dp else 21.dp))
        Text(label, color = if (active) appColors().textPrimary else appColors().textSecondary, fontSize = 10.sp, fontWeight = if (active) FontWeight.Bold else FontWeight.Medium)
      }
    }
  }
}

