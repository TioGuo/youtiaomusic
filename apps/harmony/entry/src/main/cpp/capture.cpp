#include <napi/native_api.h>
#include <multimedia/player_framework/native_avscreen_capture.h>
#include <multimedia/player_framework/native_avbuffer.h>
#include "stem_mix.h"
#include <algorithm>
#include <atomic>
#include <cstring>
#include <mutex>
#include <vector>

namespace {
constexpr size_t target = 48000 * 2 * 12;
std::vector<uint8_t> audio;
std::mutex dataMutex;
std::mutex sessionMutex;
std::atomic<bool> accepting{false};
std::atomic<bool> interrupted{false};
OH_AVScreenCapture *session = nullptr;

void OnAudio(OH_AVScreenCapture *, OH_AVBuffer *buffer, OH_AVScreenCaptureBufferType type, int64_t, void *) {
  if (!accepting.load() || type != OH_SCREEN_CAPTURE_BUFFERTYPE_AUDIO_INNER || !buffer) return;
  OH_AVCodecBufferAttr attr{};
  auto data = OH_AVBuffer_GetAddr(buffer);
  int32_t capacity = OH_AVBuffer_GetCapacity(buffer);
  if (!data || capacity <= 0 || OH_AVBuffer_GetBufferAttr(buffer, &attr) != AV_ERR_OK ||
      attr.size <= 0 || attr.offset < 0 || attr.size > capacity || attr.offset > capacity - attr.size) return;
  std::lock_guard<std::mutex> guard(dataMutex);
  if (!accepting.load() || audio.size() >= target) return;
  auto begin = data + attr.offset;
  size_t take = std::min(target - audio.size(), static_cast<size_t>(attr.size));
  if (take > 0) audio.insert(audio.end(), begin, begin + take);
}

void CloseLocked() {
  accepting.store(false);
  if (!session) return;
  OH_AVScreenCapture *cur = session;
  session = nullptr;
  OH_AVScreenCapture_StopScreenCapture(cur);
  OH_AVScreenCapture_Release(cur);
}

napi_value Start(napi_env env, napi_callback_info) {
  std::lock_guard<std::mutex> sGuard(sessionMutex);
  CloseLocked();
  interrupted.store(false);
  {
    std::lock_guard<std::mutex> guard(dataMutex);
    audio.clear();
    audio.reserve(target);
  }
  session = OH_AVScreenCapture_Create();
  OH_AVScreenCaptureConfig config{};
  config.captureMode = OH_CAPTURE_HOME_SCREEN;
  config.dataType = OH_ORIGINAL_STREAM;
  // Zero microphone and video dimensions disable those streams.
  config.audioInfo.innerCapInfo = {48000, 1, OH_ALL_PLAYBACK};
  accepting.store(true);
  bool ok = session &&
    OH_AVScreenCapture_SetStateCallback(session, [](OH_AVScreenCapture *, OH_AVScreenCaptureStateCode state, void *) {
      if (state >= OH_SCREEN_CAPTURE_STATE_CANCELED && state <= OH_SCREEN_CAPTURE_STATE_STOPPED_BY_CALL) {
        accepting.store(false);
        interrupted.store(true);
      }
    }, nullptr) == 0 &&
    OH_AVScreenCapture_SetErrorCallback(session, [](OH_AVScreenCapture *, int32_t, void *) {
      accepting.store(false);
      interrupted.store(true);
    }, nullptr) == 0 &&
    OH_AVScreenCapture_SetDataCallback(session, OnAudio, nullptr) == 0 &&
    OH_AVScreenCapture_Init(session, config) == 0 &&
    OH_AVScreenCapture_SetMicrophoneEnabled(session, false) == 0 &&
    OH_AVScreenCapture_StartScreenCapture(session) == 0;
  if (!ok) CloseLocked();
  napi_value result;
  napi_get_boolean(env, ok, &result);
  return result;
}

napi_value Poll(napi_env env, napi_callback_info) {
  std::lock_guard<std::mutex> guard(dataMutex);
  napi_value result;
  napi_create_int32(env, interrupted.load() ? -1 : audio.size() >= target ? 1 : 0, &result);
  return result;
}

napi_value Stop(napi_env env, napi_callback_info) {
  {
    std::lock_guard<std::mutex> sGuard(sessionMutex);
    CloseLocked();
  }
  std::lock_guard<std::mutex> guard(dataMutex);
  napi_value result;
  void *dest = nullptr;
  napi_create_arraybuffer(env, audio.size(), &dest, &result);
  if (dest && !audio.empty()) std::memcpy(dest, audio.data(), audio.size());
  audio.clear();
  return result;
}

napi_value Init(napi_env env, napi_value exports) {
  napi_property_descriptor methods[] = {
    {"start", nullptr, Start, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"poll", nullptr, Poll, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"stop", nullptr, Stop, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"stemAvailable", nullptr, StemAvailable, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"separateStemWav", nullptr, SeparateStemWav, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"renderFourStemBridgeWav", nullptr, RenderFourStemBridgeWav, nullptr, nullptr, nullptr, napi_default, nullptr}
  };
  napi_define_properties(env, exports, 6, methods);
  return exports;
}
napi_module module = {1, 0, nullptr, Init, "capture", nullptr, {0}};
__attribute__((constructor)) void Register() { napi_module_register(&module); }
}
