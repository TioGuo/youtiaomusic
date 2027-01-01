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
internal fun QrLoginDialog(model: MusicModel, accent: Color, dockTint: Color) {
  val qrBitmap = remember(model.qrUrl) { if (model.qrUrl.isNotEmpty()) generateQrBitmap(model.qrUrl) else null }
  val tabs = listOf("验证码", "网页", "扫码", "Cookie")
  Dialog(onDismissRequest = { model.closeQrLogin() }) {
    Column(
      Modifier
        .fillMaxWidth()
        .clip(RoundedCornerShape(28.dp))
        .background(appColors().bgModal)
        .border(0.9.dp, appColors().borderStrong, RoundedCornerShape(28.dp))
        .padding(20.dp),
      horizontalAlignment = Alignment.CenterHorizontally,
      verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text("登录网易云音乐", color = appColors().textPrimary, fontWeight = FontWeight.Bold, fontSize = 18.sp, modifier = Modifier.weight(1f))
        IconButton(onClick = { model.closeQrLogin() }) { Icon(Icons.Rounded.Close, null, tint = appColors().textPrimary) }
      }

      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        tabs.forEachIndexed { idx, label ->
          val active = model.loginTab == idx
          Box(
            Modifier
              .weight(1f)
              .clip(RoundedCornerShape(14.dp))
              .background(if (active) accent else appColors().borderSubtle)
              .clickable { model.switchLoginTab(idx) }
              .padding(vertical = 8.dp),
            contentAlignment = Alignment.Center
          ) {
            Text(label, color = if (active) appColors().onAccent else appColors().textBody, fontSize = 12.sp, fontWeight = FontWeight.Bold)
          }
        }
      }

      when (model.loginTab) {
        0 -> {
          OutlinedTextField(
            value = model.phoneInput,
            onValueChange = { model.phoneInput = it },
            placeholder = { Text("输入 11 位中国大陆手机号") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
          )
          Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
              value = model.captchaInput,
              onValueChange = { model.captchaInput = it },
              placeholder = { Text("短信验证码") },
              singleLine = true,
              modifier = Modifier.weight(1f)
            )
            Button(
              onClick = { model.requestSmsCode() },
              enabled = model.smsCooldown == 0 && !model.loginBusy,
              colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = appColors().onAccent)
            ) {
              Text(if (model.smsCooldown > 0) "${model.smsCooldown}s" else "获取", fontWeight = FontWeight.Bold)
            }
          }
          Button(
            onClick = { model.submitSmsLogin() },
            enabled = !model.loginBusy,
            modifier = Modifier.fillMaxWidth(),
            colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = appColors().onAccent)
          ) {
            Text(if (model.loginBusy) "正在登录…" else "验证码登录", fontWeight = FontWeight.Bold)
          }
          Text("遇滑块风控时可切到「网页」直接完成官方登录", color = appColors().textMuted, fontSize = 11.sp)
        }
        1 -> {
          AndroidView(
            factory = { ctx ->
              WebView(ctx).apply {
                settings.javaScriptEnabled = true
                settings.domStorageEnabled = true
                CookieManager.getInstance().setAcceptCookie(true)
                CookieManager.getInstance().setAcceptThirdPartyCookies(this, true)
                webViewClient = object : WebViewClient() {
                  override fun onPageFinished(view: WebView?, url: String?) {
                    model.syncWebViewCookies(manual = false)
                  }
                }
                loadUrl("https://y.music.163.com/m/login")
              }
            },
            modifier = Modifier.fillMaxWidth().height(340.dp).clip(RoundedCornerShape(16.dp))
          )
          Button(
            onClick = { model.syncWebViewCookies(manual = true) },
            modifier = Modifier.fillMaxWidth(),
            colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = appColors().onAccent)
          ) {
            Text("我已完成登录 · 同步账号", fontWeight = FontWeight.Bold)
          }
        }
        2 -> {
          Box(
            Modifier.size(210.dp).clip(RoundedCornerShape(20.dp)).background(Color.White),
            contentAlignment = Alignment.Center
          ) {
            if (qrBitmap != null) Image(qrBitmap, null, Modifier.size(188.dp))
            else CircularProgressIndicator(color = accent)
          }
          Text(model.qrStatus, color = appColors().textBody, fontSize = 13.sp, textAlign = TextAlign.Center)
          Button(
            onClick = { model.startQrFlow() },
            colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = appColors().onAccent)
          ) {
            Text(if (model.qrExpired) "刷新二维码" else "重新生成", fontWeight = FontWeight.Bold)
          }
        }
        else -> {
          OutlinedTextField(
            value = model.cookieInput,
            onValueChange = { model.cookieInput = it },
            placeholder = { Text("粘贴 MUSIC_U 值或完整 Cookie") },
            minLines = 3,
            maxLines = 5,
            modifier = Modifier.fillMaxWidth()
          )
          Button(
            onClick = { model.submitCookieLogin() },
            enabled = !model.loginBusy,
            modifier = Modifier.fillMaxWidth(),
            colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = appColors().onAccent)
          ) {
            Text(if (model.loginBusy) "正在验证…" else "导入并登录", fontWeight = FontWeight.Bold)
          }
        }
      }

      if (model.loginError.isNotEmpty()) {
        Text(model.loginError, color = appColors().statusDanger, fontSize = 12.sp, textAlign = TextAlign.Center)
      }
    }
  }
}

@Composable
internal fun SettingsDialog(model: MusicModel, accent: Color, dockTint: Color) {
  Dialog(onDismissRequest = { model.settingsOpen = false }) {
    Column(
      Modifier
        .fillMaxWidth()
        .clip(RoundedCornerShape(28.dp))
        .background(dockTint)
        .border(0.9.dp, appColors().borderStrong, RoundedCornerShape(28.dp))
        .verticalScroll(rememberScrollState())
        .padding(20.dp),
      verticalArrangement = Arrangement.spacedBy(16.dp)
    ) {
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text("设置与账号", color = appColors().textPrimary, fontWeight = FontWeight.Bold, fontSize = 19.sp, modifier = Modifier.weight(1f))
        IconButton(onClick = { model.settingsOpen = false }) { Icon(Icons.Rounded.Close, null, tint = appColors().textPrimary) }
      }
      Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(appColors().surfaceCard).padding(12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
      ) {
        Column(Modifier.weight(1f)) {
          Text(model.account?.nickname ?: "未登录（游客模式）", color = appColors().textPrimary, fontWeight = FontWeight.Bold)
          Text(if (model.account != null) "已登录网易云账号" else "扫码同步日推、歌单与红心", color = appColors().textMuted, fontSize = 12.sp)
        }
        Button(
          onClick = { if (model.account != null) model.logout() else model.openQrLogin() },
          colors = ButtonDefaults.buttonColors(containerColor = if (model.account != null) appColors().statusDangerBg else accent, contentColor = if (model.account != null) appColors().statusDanger else appColors().onAccent)
        ) {
          Text(if (model.account != null) "退出" else "登录", fontWeight = FontWeight.Bold)
        }
      }

      Text("外观主题", color = appColors().textBody, fontWeight = FontWeight.Bold, fontSize = 14.sp)
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        listOf("system" to "跟随系统", "light" to "浅色", "dark" to "深色").forEach { (mode, label) ->
          val active = model.themeMode == mode
          Box(
            Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).background(if (active) accent else appColors().surfaceCard).clickable { model.updateThemeMode(mode) }.padding(vertical = 8.dp),
            contentAlignment = Alignment.Center
          ) {
            Text(label, color = if (active) appColors().onAccent else appColors().textPrimary, fontSize = 12.sp, fontWeight = FontWeight.Bold)
          }
        }
      }

      Text("默认播放音质", color = appColors().textBody, fontWeight = FontWeight.Bold, fontSize = 14.sp)
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        AudioQuality.entries.forEach { q ->
          val active = model.playQuality == q
          Box(
            Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).background(if (active) accent else appColors().surfaceCard).clickable { model.updatePlayQuality(q) }.padding(vertical = 8.dp),
            contentAlignment = Alignment.Center
          ) {
            Text(q.label, color = if (active) appColors().onAccent else appColors().textPrimary, fontSize = 12.sp, fontWeight = FontWeight.Bold)
          }
        }
      }

      Text("默认下载音质", color = appColors().textBody, fontWeight = FontWeight.Bold, fontSize = 14.sp)
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        AudioQuality.entries.forEach { q ->
          val active = model.downloadQuality == q
          Box(
            Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).background(if (active) accent else appColors().surfaceCard).clickable { model.updateDownloadQuality(q) }.padding(vertical = 8.dp),
            contentAlignment = Alignment.Center
          ) {
            Text(q.label, color = if (active) appColors().onAccent else appColors().textPrimary, fontSize = 12.sp, fontWeight = FontWeight.Bold)
          }
        }
      }

      Text("歌词显示", color = appColors().textBody, fontWeight = FontWeight.Bold, fontSize = 14.sp)
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Box(
          Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).background(if (model.showTranslation) accent else appColors().surfaceCard).clickable { model.toggleTranslation() }.padding(vertical = 8.dp),
          contentAlignment = Alignment.Center
        ) {
          Text(if (model.showTranslation) "显示译文：开" else "显示译文：关", color = if (model.showTranslation) appColors().onAccent else appColors().textPrimary, fontSize = 12.sp)
        }
        Box(
          Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).background(if (model.showRomanization) accent else appColors().surfaceCard).clickable { model.toggleRomanization() }.padding(vertical = 8.dp),
          contentAlignment = Alignment.Center
        ) {
          Text(if (model.showRomanization) "罗马音：开" else "罗马音：关", color = if (model.showRomanization) appColors().onAccent else appColors().textPrimary, fontSize = 12.sp)
        }
      }

      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
          Text("AutoMix 智能衔接", color = appColors().textPrimary)
          Text("内置四轨分轨（鼓/贝斯/人声/其他）独立换手", color = appColors().textMuted, fontSize = 11.sp)
        }
        Switch(checked = model.autoMix, onCheckedChange = model::enableAutoMix)
      }
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
          Text("自动顺滑排歌", color = appColors().textPrimary)
          Text("按 BPM 与 Camelot 调性自动重排待播队列", color = appColors().textMuted, fontSize = 11.sp)
        }
        Switch(checked = model.autoSmartOrder, onCheckedChange = model::enableAutoSmartOrder)
      }
      Text("平滑淡入淡出", color = appColors().textBody, fontWeight = FontWeight.Bold, fontSize = 14.sp)
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        listOf(0 to "关闭", 2 to "2秒", 4 to "4秒", 6 to "6秒").forEach { (sec, label) ->
          val active = model.fadeWindow == sec
          Box(
            Modifier.weight(1f).clip(RoundedCornerShape(12.dp)).background(if (active) accent else appColors().surfaceCard).clickable { model.updateFadeSeconds(sec) }.padding(vertical = 8.dp),
            contentAlignment = Alignment.Center
          ) {
            Text(label, color = if (active) appColors().onAccent else appColors().textPrimary, fontSize = 12.sp, fontWeight = FontWeight.Bold)
          }
        }
      }

      Text("播放倍速", color = appColors().textBody, fontWeight = FontWeight.Bold, fontSize = 14.sp)
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        listOf(0.75f to "0.75x", 1.0f to "1.0x", 1.25f to "1.25x", 1.5f to "1.5x").forEach { (rate, label) ->
          val active = model.playbackSpeed == rate
          Box(
            Modifier.weight(1f).clip(RoundedCornerShape(12.dp)).background(if (active) accent else appColors().surfaceCard).clickable { model.updatePlaybackSpeed(rate) }.padding(vertical = 8.dp),
            contentAlignment = Alignment.Center
          ) {
            Text(label, color = if (active) appColors().onAccent else appColors().textPrimary, fontSize = 12.sp, fontWeight = FontWeight.Bold)
          }
        }
      }

      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text("定时关闭", color = appColors().textBody, fontWeight = FontWeight.Bold, fontSize = 14.sp, modifier = Modifier.weight(1f))
        val slp = model.sleepTimerBadge()
        if (slp.isNotEmpty()) Text(slp, color = accent, fontSize = 12.sp, fontWeight = FontWeight.Bold)
      }
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        listOf("off" to "关闭", "15" to "15分", "30" to "30分", "60" to "60分", "track" to "本首后").forEach { (key, label) ->
          val active = model.sleepMode == key
          Box(
            Modifier.weight(1f).clip(RoundedCornerShape(12.dp)).background(if (active) accent else appColors().surfaceCard).clickable { model.setSleepTimer(key) }.padding(vertical = 8.dp),
            contentAlignment = Alignment.Center
          ) {
            Text(label, color = if (active) appColors().onAccent else appColors().textPrimary, fontSize = 11.sp, fontWeight = FontWeight.Bold)
          }
        }
      }

      Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(appColors().surfaceSubtle).padding(12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
      ) {
        Column(Modifier.weight(1f)) {
          Text("本地缓存", color = appColors().textBody, fontWeight = FontWeight.Bold, fontSize = 14.sp)
          Text("歌词 ${formatBytes(model.lyricCacheBytes)} · 离线 ${formatBytes(model.totalDownloadBytes())}", color = appColors().textMuted, fontSize = 11.sp)
        }
        Box(
          Modifier.clip(RoundedCornerShape(12.dp)).background(appColors().surfaceElevated).clickable { model.clearLyricCache() }.padding(horizontal = 12.dp, vertical = 6.dp)
        ) {
          Text("清理歌词", color = appColors().textPrimary, fontSize = 12.sp, fontWeight = FontWeight.Bold)
        }
      }
    }
  }
}

@Composable
internal fun QualityPickerDialog(model: MusicModel, accent: Color, dockTint: Color) {
  Dialog(onDismissRequest = { model.qualitySheetOpen = false }) {
    Column(
      Modifier
        .fillMaxWidth()
        .clip(RoundedCornerShape(24.dp))
        .background(dockTint)
        .border(0.9.dp, appColors().borderStrong, RoundedCornerShape(24.dp))
        .padding(18.dp),
      verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
          Text("选择播放音质", color = appColors().textPrimary, fontSize = 18.sp, fontWeight = FontWeight.Bold)
          Text(
            if (model.isLocalPlayback) "当前正在播放本地离线音频（${model.actualQuality.label}）" else "当前流媒体：${model.actualQuality.label}",
            color = appColors().textMuted,
            fontSize = 12.sp
          )
        }
        IconButton(onClick = { model.qualitySheetOpen = false }) {
          Icon(Icons.Rounded.Close, null, tint = appColors().textMuted)
        }
      }
      AudioQuality.entries.forEach { q ->
        val active = model.playQuality == q
        Row(
          Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(if (active) appColors().surfaceElevated else appColors().surfaceSubtle)
            .clickable {
              model.qualitySheetOpen = false
              if (model.playQuality != q) model.updatePlayQuality(q)
            }
            .padding(horizontal = 14.dp, vertical = 12.dp),
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
          Column(Modifier.weight(1f)) {
            Text(q.label, color = if (active) accent else appColors().textPrimary, fontSize = 15.sp, fontWeight = if (active) FontWeight.Bold else FontWeight.Medium)
            Text(q.subtitle, color = appColors().textMuted, fontSize = 12.sp)
          }
          if (active) {
            Icon(Icons.Rounded.Check, null, tint = accent, modifier = Modifier.size(18.dp))
          }
        }
      }
    }
  }
}

@Composable
internal fun CreatePlaylistDialog(model: MusicModel, accent: Color, dockTint: Color) {
  var name by remember { mutableStateOf("") }
  var isPrivate by remember { mutableStateOf(false) }
  Dialog(onDismissRequest = { model.createPlaylistOpen = false }) {
    Column(
      Modifier
        .fillMaxWidth()
        .clip(RoundedCornerShape(24.dp))
        .background(dockTint)
        .border(0.9.dp, appColors().borderStrong, RoundedCornerShape(24.dp))
        .padding(20.dp),
      verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
      Text("新建歌单", color = appColors().textPrimary, fontSize = 18.sp, fontWeight = FontWeight.Bold)
      OutlinedTextField(
        value = name,
        onValueChange = { if (it.length <= 40) name = it },
        singleLine = true,
        placeholder = { Text("输入歌单名称（最多 40 字）", color = appColors().textFaint) },
        modifier = Modifier.fillMaxWidth()
      )
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text("设为隐私歌单", color = appColors().textBody, fontSize = 14.sp, modifier = Modifier.weight(1f))
        Switch(checked = isPrivate, onCheckedChange = { isPrivate = it })
      }
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        OutlinedButton(onClick = { model.createPlaylistOpen = false }, modifier = Modifier.weight(1f)) {
          Text("取消", color = appColors().textSecondary)
        }
        Button(
          onClick = { model.submitCreatePlaylist(name, isPrivate) },
          enabled = !model.playlistActionBusy,
          colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = appColors().onAccent),
          modifier = Modifier.weight(1f)
        ) {
          Text(if (model.playlistActionBusy) "创建中…" else "创建", fontWeight = FontWeight.Bold)
        }
      }
    }
  }
}

@Composable
internal fun PlaylistPickerDialog(model: MusicModel, song: Song?, batch: List<Song>, accent: Color, dockTint: Color) {
  val created = model.userPlaylists.filter { it.group == "created" }
  Dialog(onDismissRequest = {
    model.playlistPickerSong = null
    model.playlistPickerBatch = emptyList()
  }) {
    Column(
      Modifier
        .fillMaxWidth()
        .clip(RoundedCornerShape(24.dp))
        .background(dockTint)
        .border(0.9.dp, appColors().borderStrong, RoundedCornerShape(24.dp))
        .padding(18.dp),
      verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
          Text("添加到歌单", color = appColors().textPrimary, fontSize = 18.sp, fontWeight = FontWeight.Bold)
          Text(
            if (batch.isNotEmpty()) "已选 ${batch.size} 首歌曲" else song?.title.orEmpty(),
            color = appColors().textMuted,
            fontSize = 12.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
          )
        }
        TextButton(onClick = {
          model.playlistPickerSong = null
          model.playlistPickerBatch = emptyList()
          model.createPlaylistOpen = true
        }) {
          Text("+ 新建", color = accent, fontWeight = FontWeight.Bold)
        }
      }
      if (created.isEmpty()) {
        Text("还没有自建歌单，点右上角「+ 新建」创建一个", color = appColors().textMuted, fontSize = 13.sp, modifier = Modifier.padding(vertical = 16.dp))
      } else {
        Column(Modifier.heightIn(max = 320.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(6.dp)) {
          created.forEach { pl ->
            Row(
              Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(12.dp))
                .background(appColors().surfaceSubtle)
                .clickable {
                  if (batch.isNotEmpty()) model.addBatchToPlaylist(pl, batch)
                  else if (song != null) model.addSongToPlaylist(pl, song)
                }
                .padding(horizontal = 10.dp, vertical = 8.dp),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
              AsyncImage(pl.cover, null, Modifier.size(44.dp).clip(RoundedCornerShape(8.dp)), contentScale = ContentScale.Crop)
              Column(Modifier.weight(1f)) {
                Text(pl.name, color = appColors().textPrimary, fontSize = 14.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(pl.subtitle, color = appColors().textMuted, fontSize = 11.sp)
              }
              Icon(Icons.Rounded.AddCircleOutline, null, tint = accent)
            }
          }
        }
      }
    }
  }
}

@Composable
internal fun SyncDeviceDialog(model: MusicModel, accent: Color, dockTint: Color) {
  var showAdvanced by remember { mutableStateOf(false) }
  val isRemote = model.syncRole == "client" && (model.syncConnected || model.syncConnecting)
  val qrImage = remember(model.syncHostShareLink) {
    if (model.syncHostShareLink.isNotBlank()) generateQrBitmap(model.syncHostShareLink, 280) else null
  }

  Dialog(onDismissRequest = { model.syncOpen = false }) {
    Column(
      Modifier
        .fillMaxWidth()
        .heightIn(max = 620.dp)
        .clip(RoundedCornerShape(24.dp))
        .background(dockTint)
        .border(0.9.dp, appColors().borderStrong, RoundedCornerShape(24.dp))
        .padding(18.dp),
      verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(
          Icons.Rounded.Devices,
          null,
          tint = if (isRemote || model.syncPeers.isNotEmpty()) appColors().statusSuccess else accent,
          modifier = Modifier.size(22.dp)
        )
        Column(Modifier.weight(1f)) {
          Text("选择播放设备", color = appColors().textPrimary, fontSize = 18.sp, fontWeight = FontWeight.Bold)
          Text(
            if (isRemote) "当前主设备：${model.syncHostName.ifBlank { "其他设备" }}${if (model.syncRttMs > 0L) " · ${model.syncRttMs}ms" else ""}"
            else "当前主设备：此手机（本机）",
            color = if (isRemote) appColors().statusSuccess else appColors().textMuted,
            fontSize = 12.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
          )
        }
        IconButton(onClick = { model.syncOpen = false }, modifier = Modifier.size(32.dp)) {
          Icon(Icons.Rounded.Close, null, tint = appColors().textMuted)
        }
      }

      Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
          Text("可用设备（点击即可切换主设备）", color = appColors().textMuted, fontSize = 12.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
          Text("刷新", color = accent, fontSize = 12.sp, fontWeight = FontWeight.Bold, modifier = Modifier.clickable { model.refreshSyncDiscovery() }.padding(horizontal = 6.dp, vertical = 2.dp))
        }

        // Row 1: This Android phone
        Row(
          Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(16.dp))
            .background(appColors().surfaceCard)
            .border(if (!isRemote) 1.dp else 0.dp, if (!isRemote) appColors().statusSuccess else Color.Transparent, RoundedCornerShape(16.dp))
            .clickable {
              if (isRemote) model.handoffSyncToLocal(pauseHost = true)
              else model.syncOpen = false
            }
            .padding(12.dp),
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
          Icon(
            Icons.Rounded.PhoneAndroid,
            null,
            tint = if (!isRemote) appColors().statusSuccess else appColors().textSecondary,
            modifier = Modifier.size(22.dp)
          )
          Column(Modifier.weight(1f)) {
            Text("此手机（本机）", color = if (!isRemote) appColors().statusSuccess else appColors().textPrimary, fontSize = 14.sp, fontWeight = FontWeight.Bold)
            Text(
              if (!isRemote) (model.currentSong?.title?.let { "正在播放：$it" } ?: "准备就绪") else "点击将当前播放切回此手机",
              color = appColors().textMuted,
              fontSize = 11.sp,
              maxLines = 1,
              overflow = TextOverflow.Ellipsis
            )
          }
          Box(
            Modifier
              .clip(RoundedCornerShape(12.dp))
              .background(if (!isRemote) appColors().surfaceSubtle else accent)
              .padding(horizontal = 10.dp, vertical = 5.dp)
          ) {
            Text(
              if (!isRemote) "当前主设备" else "切回本机",
              color = if (!isRemote) appColors().statusSuccess else appColors().onAccent,
              fontSize = 11.sp,
              fontWeight = FontWeight.Bold
            )
          }
        }

        // Rows 2..N: Discovered LAN devices + connected peers (excluding self) + active remote host
        val allRemoteDevices = buildList {
          val seen = LinkedHashSet<String>()
          model.syncDiscovered.forEach { if (it.wsUrl != model.syncHostUrl && seen.add(it.wsUrl)) add(it) }
          model.syncPeers.forEach { p ->
            if (p.hostUrl.isNotEmpty() && p.hostUrl != model.syncHostUrl && seen.add(p.hostUrl)) {
              add(SyncDiscoveredHostDto("peer-${p.id}", p.name, p.platform, p.hostUrl, SYNC_DEFAULT_PORT, p.hostUrl, p.quickToken, if (p.listenTogether) "一起听中" else "已连接", false, System.currentTimeMillis()))
            }
          }
          if (isRemote && model.syncActiveRemoteUrl.isNotEmpty() && model.syncActiveRemoteUrl != model.syncHostUrl && seen.add(model.syncActiveRemoteUrl)) {
            add(SyncDiscoveredHostDto("active-remote", model.syncHostName.ifBlank { model.syncActiveRemoteUrl }, "desktop", model.syncActiveRemoteUrl, SYNC_DEFAULT_PORT, model.syncActiveRemoteUrl, model.syncCodeInput, model.syncRemoteState?.track?.title.orEmpty(), model.syncRemoteState?.playing == true, System.currentTimeMillis()))
          }
        }
        allRemoteDevices.forEach { host ->
          val active = isRemote && model.syncActiveRemoteUrl == host.wsUrl
          Row(
            Modifier
              .fillMaxWidth()
              .clip(RoundedCornerShape(16.dp))
              .background(appColors().surfaceCard)
              .border(if (active) 1.dp else 0.dp, if (active) appColors().statusSuccess else Color.Transparent, RoundedCornerShape(16.dp))
              .clickable {
                if (host.quickToken.isEmpty()) showAdvanced = true
                model.switchToDevice(host)
              }
              .padding(12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
          ) {
            Icon(
              if (host.platform == "desktop") Icons.Rounded.Laptop else Icons.Rounded.Smartphone,
              null,
              tint = if (active) appColors().statusSuccess else accent,
              modifier = Modifier.size(22.dp)
            )
            Column(Modifier.weight(1f)) {
              Text(host.hostName, color = if (active) appColors().statusSuccess else appColors().textPrimary, fontSize = 14.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
              val plat = when (host.platform) {
                "harmony" -> "鸿蒙"
                "android" -> "Android"
                "ios" -> "iOS"
                else -> "桌面端"
              }
              Text(
                "$plat · ${if (host.trackTitle.isNotEmpty()) "正在播：${host.trackTitle}" else "同 Wi-Fi 待命"}",
                color = appColors().textMuted,
                fontSize = 11.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
              )
            }
            Box(
              Modifier
                .clip(RoundedCornerShape(12.dp))
                .background(if (active) appColors().surfaceSubtle else accent)
                .padding(horizontal = 10.dp, vertical = 5.dp)
            ) {
              Text(
                when {
                  active -> "当前主设备"
                  host.quickToken.isNotEmpty() -> "设为主设备"
                  else -> "输码连接"
                },
                color = if (active) appColors().statusSuccess else appColors().onAccent,
                fontSize = 11.sp,
                fontWeight = FontWeight.Bold
              )
            }
          }
        }

        if (allRemoteDevices.isEmpty()) {
          Text(
            "同 Wi-Fi 下打开电脑端或其他手机端油条音乐，会自动出现在这里，点一下即可切换主设备。",
            color = appColors().textMuted,
            fontSize = 11.sp,
            modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(appColors().surfaceSubtle).padding(10.dp)
          )
        }

        if (isRemote) {
          Column(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(appColors().surfaceCard).padding(10.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
          ) {
            Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(appColors().surfaceSubtle).padding(4.dp), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
              Box(
                Modifier.weight(1f).clip(RoundedCornerShape(10.dp)).background(if (!model.syncListenTogether) accent else Color.Transparent)
                  .clickable { if (model.syncListenTogether) model.toggleSyncListenTogether(false) }.padding(vertical = 8.dp),
                contentAlignment = Alignment.Center
              ) {
                Text("仅主设备出声", color = if (!model.syncListenTogether) appColors().onAccent else appColors().textSecondary, fontSize = 12.sp, fontWeight = FontWeight.Bold)
              }
              Box(
                Modifier.weight(1f).clip(RoundedCornerShape(10.dp)).background(if (model.syncListenTogether) accent else Color.Transparent)
                  .clickable { if (!model.syncListenTogether) model.toggleSyncListenTogether(true) }.padding(vertical = 8.dp),
                contentAlignment = Alignment.Center
              ) {
                Text("多端一起听", color = if (model.syncListenTogether) appColors().onAccent else appColors().textSecondary, fontSize = 12.sp, fontWeight = FontWeight.Bold)
              }
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
              Box(
                Modifier.weight(1f).clip(RoundedCornerShape(12.dp)).background(appColors().surfaceElevated)
                  .clickable { model.handoffSyncToLocal(pauseHost = false) }.padding(vertical = 9.dp),
                contentAlignment = Alignment.Center
              ) {
                Text("退出并独立续播", color = appColors().textPrimary, fontSize = 12.sp, fontWeight = FontWeight.Medium)
              }
              Box(
                Modifier.weight(1f).clip(RoundedCornerShape(12.dp)).background(appColors().statusDangerBg)
                  .clickable { model.disconnectSyncClientOnly(false) }.padding(vertical = 9.dp),
                contentAlignment = Alignment.Center
              ) {
                Text("断开连接", color = appColors().statusDanger, fontSize = 12.sp, fontWeight = FontWeight.Medium)
              }
            }
          }
        }

        if (model.syncError.isNotEmpty()) {
          Text(model.syncError, color = appColors().statusDanger, fontSize = 12.sp)
        }

        // Collapsible advanced / QR / privacy section
        Row(
          Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(appColors().surfaceSubtle)
            .clickable { showAdvanced = !showAdvanced }.padding(horizontal = 12.dp, vertical = 10.dp),
          verticalAlignment = Alignment.CenterVertically
        ) {
          Text("二维码配对 / 局域网设置", color = appColors().textMuted, fontSize = 12.sp, modifier = Modifier.weight(1f))
          Icon(if (showAdvanced) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore, null, tint = appColors().textMuted, modifier = Modifier.size(18.dp))
        }

        if (showAdvanced) {
          Column(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(appColors().surfaceCard).padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
          ) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
              Column(Modifier.weight(1f)) {
                Text("允许同 Wi-Fi 设备发现本机", color = appColors().textPrimary, fontSize = 13.sp, fontWeight = FontWeight.Medium)
                Text("开启后电脑端可直接看到并切到此手机", color = appColors().textMuted, fontSize = 11.sp)
              }
              Switch(
                checked = model.syncLocalHostReady,
                onCheckedChange = { if (it) model.startSyncHost(false) else model.stopSyncHost(false) }
              )
            }
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
              Column(Modifier.weight(1f)) {
                Text("同 Wi-Fi 免输配对码一键切", color = appColors().textPrimary, fontSize = 13.sp, fontWeight = FontWeight.Medium)
                Text("公共 Wi-Fi 可关闭，切入需 6 位配对码", color = appColors().textMuted, fontSize = 11.sp)
              }
              Switch(
                checked = model.syncHostAllowLanQuick,
                onCheckedChange = { model.setSyncAllowLanQuick(it) }
              )
            }
            if (model.syncLocalHostReady && qrImage != null) {
              Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(appColors().surfaceSubtle).padding(10.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Box(Modifier.clip(RoundedCornerShape(10.dp)).background(Color.White).padding(6.dp)) {
                  Image(qrImage, contentDescription = "协同配对二维码", modifier = Modifier.size(88.dp))
                }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                  Text("配对码", color = appColors().textMuted, fontSize = 11.sp)
                  Text(model.syncHostRoomCode, color = accent, fontSize = 20.sp, fontWeight = FontWeight.Bold, letterSpacing = 2.sp)
                  Text(model.syncHostUrl, color = appColors().textFaint, fontSize = 10.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                  Box(
                    Modifier.clip(RoundedCornerShape(10.dp)).background(appColors().surfaceElevated)
                      .clickable { model.copySyncShareLink() }.padding(horizontal = 10.dp, vertical = 5.dp)
                  ) {
                    Text("复制配对口令", color = appColors().textPrimary, fontSize = 11.sp)
                  }
                }
              }
            }
            OutlinedTextField(
              value = model.syncTargetInput,
              onValueChange = { model.syncTargetInput = it },
              singleLine = true,
              label = { Text("局域网 IP:端口 / 粘贴口令", fontSize = 12.sp) },
              modifier = Modifier.fillMaxWidth()
            )
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
              OutlinedTextField(
                value = model.syncCodeInput,
                onValueChange = { model.syncCodeInput = it },
                singleLine = true,
                label = { Text("6 位配对码", fontSize = 12.sp) },
                modifier = Modifier.weight(1f)
              )
              Button(
                onClick = { model.connectSync() },
                colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = appColors().onAccent)
              ) {
                Text("连接", fontWeight = FontWeight.Bold)
              }
            }
          }
        }
      }
    }
  }
}
