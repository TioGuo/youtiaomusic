package com.youtiaomusic.app

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.graphics.Color

@Immutable
data class AppColors(
  val bgPrimary: Color,
  val bgSecondary: Color,
  val bgSurface: Color,
  val bgModal: Color,
  val bgBanner: Color,
  val bgScrimMid: Color,
  val bgScrimBottom: Color,
  val surfaceSubtle: Color,
  val surfaceCard: Color,
  val surfaceElevated: Color,
  val surfaceSolid: Color,
  val borderSubtle: Color,
  val borderStrong: Color,
  val textPrimary: Color,
  val textBody: Color,
  val textSecondary: Color,
  val textMuted: Color,
  val textFaint: Color,
  val textLyricInactive: Color,
  val onAccent: Color,
  val scrimOverlay: Color,
  val shadowColor: Color,
  val statusSuccess: Color,
  val statusDanger: Color,
  val statusDangerBg: Color,
  val statusWarning: Color,
  val statusWarningBg: Color,
  val brandAccentFallback: Color
)

internal val DarkAppColors = AppColors(
  bgPrimary = Color(0xFF0B0A0E),
  bgSecondary = Color(0xFF0A090E),
  bgSurface = Color(0xFF14121A),
  bgModal = Color(0xF016131D),
  bgBanner = Color(0xD81A1522),
  bgScrimMid = Color(0xCC0B0A0E),
  bgScrimBottom = Color(0xF50B0A0E),
  surfaceSubtle = Color(0x14FFFFFF),
  surfaceCard = Color(0x1CFFFFFF),
  surfaceElevated = Color(0x28FFFFFF),
  surfaceSolid = Color(0xFF221E2A),
  borderSubtle = Color(0x22FFFFFF),
  borderStrong = Color(0x38FFFFFF),
  textPrimary = Color.White,
  textBody = Color(0xFFEAE6F2),
  textSecondary = Color(0xFFC6C0D2),
  textMuted = Color(0xFF9E98AA),
  textFaint = Color(0xFF8A8497),
  textLyricInactive = Color(0x78FFFFFF),
  onAccent = Color(0xFF141018),
  scrimOverlay = Color(0x4D000000),
  shadowColor = Color(0x80000000),
  statusSuccess = Color(0xFF5EDB99),
  statusDanger = Color(0xFFFF9E9E),
  statusDangerBg = Color(0x28FF5252),
  statusWarning = Color(0xFFFFD180),
  statusWarningBg = Color(0x28FFB74D),
  brandAccentFallback = Color(0xFF6E2D4C)
)

internal val LightAppColors = AppColors(
  bgPrimary = Color(0xFFF6F6F7),
  bgSecondary = Color(0xFFF3F2F6),
  bgSurface = Color(0xFFFFFFFF),
  bgModal = Color(0xF7FCFBFC),
  bgBanner = Color(0xF2FFFFFF),
  bgScrimMid = Color(0xD0F6F6F7),
  bgScrimBottom = Color(0xF6F6F6F7),
  surfaceSubtle = Color(0x0D16161A),
  surfaceCard = Color(0x1216161A),
  surfaceElevated = Color(0x1A16161A),
  surfaceSolid = Color(0xFFE8E6EE),
  borderSubtle = Color(0x1516161A),
  borderStrong = Color(0x2416161A),
  textPrimary = Color(0xFF16161A),
  textBody = Color(0xFF1C1A24),
  textSecondary = Color(0xFF565262),
  textMuted = Color(0xFF6E6A7A),
  textFaint = Color(0xFF807C8D),
  textLyricInactive = Color(0x6E16161A),
  onAccent = Color.White,
  scrimOverlay = Color(0x28000000),
  shadowColor = Color(0x22000000),
  statusSuccess = Color(0xFF137D4B),
  statusDanger = Color(0xFFC62828),
  statusDangerBg = Color(0x1FD32F2F),
  statusWarning = Color(0xFFB26A00),
  statusWarningBg = Color(0x22E69500),
  brandAccentFallback = Color(0xFFE06D8D)
)

internal val LocalAppColors = compositionLocalOf { DarkAppColors }

@Composable
internal fun appColors(): AppColors = LocalAppColors.current
