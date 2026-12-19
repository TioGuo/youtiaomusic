#include <napi/native_api.h>
#include <multimedia/player_framework/native_avscreen_capture.h>
#include <multimedia/player_framework/native_avbuffer.h>
#include <algorithm>
#include <atomic>
#include <cstring>
#include <mutex>
#include <vector>

namespace {
constexpr size_t target = 48000 * 2 * 12;
std::vector<uint8_t> audio;
std::mutex dataMutex;
std::atomic<bool> interrupted{false};
OH_AVScreenCapture *session = nullptr;

void OnAudio(OH_AVScreenCapture *, OH_AVBuffer *buffer, OH_AVScreenCaptureBufferType type, int64_t, void *) {
  if (type != OH_SCREEN_CAPTURE_BUFFERTYPE_AUDIO_INNER || !buffer) return;
  OH_AVCodecBufferAttr attr{};
  auto data = OH_AVBuffer_GetAddr(buffer);
  if (!data || OH_AVBuffer_GetBufferAttr(buffer, &attr) != AV_ERR_OK ||
      attr.size <= 0 || attr.offset < 0 || attr.offset > OH_AVBuffer_GetCapacity(buffer) - attr.size) return;
  std::lock_guard<std::mutex> guard(dataMutex);
  auto begin = data + attr.offset;
  audio.insert(audio.end(), begin, begin + std::min(target - audio.size(), size_t(attr.size)));
}

void Close() {
  if (!session) return;
  OH_AVScreenCapture_StopScreenCapture(session);
  OH_AVScreenCapture_Release(session);
  session = nullptr;
}

napi_value Start(napi_env env, napi_callback_info) {
  Close();
  interrupted = false;
  {
    std::lock_guard<std::mutex> guard(dataMutex);
    audio.clear();
  }
  session = OH_AVScreenCapture_Create();
  OH_AVScreenCaptureConfig config{};
  config.captureMode = OH_CAPTURE_HOME_SCREEN;
  config.dataType = OH_ORIGINAL_STREAM;
  // Zero microphone and video dimensions disable those streams.
  config.audioInfo.innerCapInfo = {48000, 1, OH_ALL_PLAYBACK};
  bool ok = session &&
    OH_AVScreenCapture_SetStateCallback(session, [](OH_AVScreenCapture *, OH_AVScreenCaptureStateCode state, void *) {
      if (state >= OH_SCREEN_CAPTURE_STATE_CANCELED && state <= OH_SCREEN_CAPTURE_STATE_STOPPED_BY_CALL)
        interrupted = true;
    }, nullptr) == 0 &&
    OH_AVScreenCapture_SetErrorCallback(session, [](OH_AVScreenCapture *, int32_t, void *) { interrupted = true; }, nullptr) == 0 &&
    OH_AVScreenCapture_SetDataCallback(session, OnAudio, nullptr) == 0 &&
    OH_AVScreenCapture_Init(session, config) == 0 &&
    OH_AVScreenCapture_SetMicrophoneEnabled(session, false) == 0 &&
    OH_AVScreenCapture_StartScreenCapture(session) == 0;
  if (!ok) Close();
  napi_value result;
  napi_get_boolean(env, ok, &result);
  return result;
}

napi_value Poll(napi_env env, napi_callback_info) {
  std::lock_guard<std::mutex> guard(dataMutex);
  napi_value result;
  napi_create_int32(env, interrupted ? -1 : audio.size() == target ? 1 : 0, &result);
  return result;
}

napi_value Stop(napi_env env, napi_callback_info) {
  Close();
  std::lock_guard<std::mutex> guard(dataMutex);
  napi_value result;
  void *dest;
  napi_create_arraybuffer(env, audio.size(), &dest, &result);
  if (!audio.empty()) std::memcpy(dest, audio.data(), audio.size());
  audio.clear();
  return result;
}

napi_value Init(napi_env env, napi_value exports) {
  napi_property_descriptor methods[] = {
    {"start", nullptr, Start, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"poll", nullptr, Poll, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"stop", nullptr, Stop, nullptr, nullptr, nullptr, napi_default, nullptr}
  };
  napi_define_properties(env, exports, 3, methods);
  return exports;
}
napi_module module = {1, 0, nullptr, Init, "capture", nullptr, {0}};
__attribute__((constructor)) void Register() { napi_module_register(&module); }
}
