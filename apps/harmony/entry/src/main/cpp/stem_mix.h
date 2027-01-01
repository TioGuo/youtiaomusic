#pragma once
#include <napi/native_api.h>

napi_value StemAvailable(napi_env env, napi_callback_info info);
napi_value SeparateStemWav(napi_env env, napi_callback_info info);
napi_value RenderFourStemBridgeWav(napi_env env, napi_callback_info info);
