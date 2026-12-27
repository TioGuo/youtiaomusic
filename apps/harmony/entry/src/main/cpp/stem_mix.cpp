#include "stem_mix.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#ifdef HAS_ONNXRUNTIME
#include <dlfcn.h>
#define ORT_API_MANUAL_INIT
#include "onnxruntime_cxx_api.h"
#endif

namespace {
constexpr int kSampleRate = 44100;
constexpr int kNFft = 6144;
constexpr int kHop = 1024;
constexpr int kDimF = 2048;
constexpr int kDimT = 256;
constexpr int kTrim = kNFft / 2;
constexpr int kChunkSize = (kDimT - 1) * kHop; // 261120 samples (~5.921 s)
constexpr float kCompensate = 1.035f;
constexpr int kChunkOverlap = 16384;
constexpr double kPi = 3.14159265358979323846;

struct FftTables {
  static constexpr int kSub = 2048;
  uint16_t bitrev[kSub];
  float cos2048[kSub / 2];
  float sin2048[kSub / 2];
  float tw1Re[kSub], tw1Im[kSub];
  float tw2Re[kSub], tw2Im[kSub];
  float hann[kNFft];

  FftTables() {
    for (int i = 0; i < kSub; i++) {
      int x = i, r = 0;
      for (int b = 0; b < 11; b++) {
        r = (r << 1) | (x & 1);
        x >>= 1;
      }
      bitrev[i] = static_cast<uint16_t>(r);
    }
    for (int i = 0; i < kSub / 2; i++) {
      double a = -2.0 * kPi * i / kSub;
      cos2048[i] = static_cast<float>(std::cos(a));
      sin2048[i] = static_cast<float>(std::sin(a));
    }
    for (int k = 0; k < kSub; k++) {
      double a1 = -2.0 * kPi * k / kNFft;
      double a2 = -4.0 * kPi * k / kNFft;
      tw1Re[k] = static_cast<float>(std::cos(a1));
      tw1Im[k] = static_cast<float>(std::sin(a1));
      tw2Re[k] = static_cast<float>(std::cos(a2));
      tw2Im[k] = static_cast<float>(std::sin(a2));
    }
    for (int i = 0; i < kNFft; i++) {
      hann[i] = static_cast<float>(0.5 - 0.5 * std::cos((2.0 * kPi * i) / kNFft));
    }
  }
};

const FftTables& GetTables() {
  static const FftTables tables;
  return tables;
}

void Fft2048(float* re, float* im, bool inverse) {
  const auto& t = GetTables();
  constexpr int N = FftTables::kSub;
  for (int i = 0; i < N; i++) {
    int j = t.bitrev[i];
    if (j > i) {
      std::swap(re[i], re[j]);
      std::swap(im[i], im[j]);
    }
  }
  const float sign = inverse ? -1.0f : 1.0f;
  for (int size = 2; size <= N; size <<= 1) {
    int half = size >> 1;
    int step = N / size;
    for (int i = 0; i < N; i += size) {
      for (int j = 0; j < half; j++) {
        int ti = j * step;
        float wr = t.cos2048[ti];
        float wi = sign * t.sin2048[ti];
        int a = i + j;
        int b = a + half;
        float tr = re[b] * wr - im[b] * wi;
        float tiVal = re[b] * wi + im[b] * wr;
        re[b] = re[a] - tr;
        im[b] = im[a] - tiVal;
        re[a] += tr;
        im[a] += tiVal;
      }
    }
  }
  if (inverse) {
    constexpr float invN = 1.0f / N;
    for (int i = 0; i < N; i++) {
      re[i] *= invN;
      im[i] *= invN;
    }
  }
}

void Fft6144(float* re, float* im, bool inverse, float* buf) {
  const auto& t = GetTables();
  constexpr int M = FftTables::kSub;
  float* r0 = buf;
  float* i0 = buf + M;
  float* r1 = buf + 2 * M;
  float* i1 = buf + 3 * M;
  float* r2 = buf + 4 * M;
  float* i2 = buf + 5 * M;

  for (int m = 0; m < M; m++) {
    int idx = m * 3;
    r0[m] = re[idx];     i0[m] = im[idx];
    r1[m] = re[idx + 1]; i1[m] = im[idx + 1];
    r2[m] = re[idx + 2]; i2[m] = im[idx + 2];
  }
  Fft2048(r0, i0, inverse);
  Fft2048(r1, i1, inverse);
  Fft2048(r2, i2, inverse);

  constexpr float c3 = -0.5f;
  const float s3 = inverse ? 0.8660254037844386f : -0.8660254037844386f;
  const float twSign = inverse ? -1.0f : 1.0f;
  const float scale = inverse ? (1.0f / 3.0f) : 1.0f;

  for (int k = 0; k < M; k++) {
    float w1r = t.tw1Re[k], w1i = twSign * t.tw1Im[k];
    float w2r = t.tw2Re[k], w2i = twSign * t.tw2Im[k];
    float a0r = r0[k], a0i = i0[k];
    float a1r = r1[k] * w1r - i1[k] * w1i;
    float a1i = r1[k] * w1i + i1[k] * w1r;
    float a2r = r2[k] * w2r - i2[k] * w2i;
    float a2i = r2[k] * w2i + i2[k] * w2r;

    float sum12r = a1r + a2r, sum12i = a1i + a2i;
    float diff12r = a1r - a2r, diff12i = a1i - a2i;

    re[k] = (a0r + sum12r) * scale;
    im[k] = (a0i + sum12i) * scale;

    float baseR = a0r + c3 * sum12r;
    float baseI = a0i + c3 * sum12i;
    re[k + M] = (baseR - s3 * diff12i) * scale;
    im[k + M] = (baseI + s3 * diff12r) * scale;

    re[k + 2 * M] = (baseR + s3 * diff12i) * scale;
    im[k + 2 * M] = (baseI - s3 * diff12r) * scale;
  }
}

void MdxStftChunk(const float* left, const float* right, int len, std::vector<float>& spec,
                  std::vector<float>& re, std::vector<float>& im, std::vector<float>& scratch) {
  const auto& t = GetTables();
  const int paddedLen = kChunkSize + 2 * kTrim;
  std::vector<float> pad(paddedLen, 0.0f);
  const int copyLen = std::min(len, kChunkSize);
  constexpr int chStride = kDimF * kDimT;

  for (int ch = 0; ch < 2; ch++) {
    const float* src = (ch == 0) ? left : right;
    std::fill(pad.begin(), pad.end(), 0.0f);
    std::memcpy(pad.data() + kTrim, src, copyLen * sizeof(float));
    int reOff = (ch * 2) * chStride;
    int imOff = (ch * 2 + 1) * chStride;
    for (int fIdx = 0; fIdx < kDimT; fIdx++) {
      int start = fIdx * kHop;
      for (int i = 0; i < kNFft; i++) {
        re[i] = pad[start + i] * t.hann[i];
        im[i] = 0.0f;
      }
      Fft6144(re.data(), im.data(), false, scratch.data());
      for (int b = 0; b < kDimF; b++) {
        int outPos = b * kDimT + fIdx;
        spec[reOff + outPos] = re[b];
        spec[imOff + outPos] = im[b];
      }
    }
  }
}

void MdxIstftChunk(const float* spec, std::vector<float>& outLeft, std::vector<float>& outRight,
                   std::vector<float>& re, std::vector<float>& im, std::vector<float>& scratch) {
  const auto& t = GetTables();
  const int paddedLen = kChunkSize + 2 * kTrim;
  std::vector<float> acc(paddedLen, 0.0f);
  std::vector<float> winSum(paddedLen, 0.0f);
  constexpr int chStride = kDimF * kDimT;

  for (int ch = 0; ch < 2; ch++) {
    std::fill(acc.begin(), acc.end(), 0.0f);
    std::fill(winSum.begin(), winSum.end(), 0.0f);
    int reOff = (ch * 2) * chStride;
    int imOff = (ch * 2 + 1) * chStride;

    for (int fIdx = 0; fIdx < kDimT; fIdx++) {
      std::fill(re.begin(), re.end(), 0.0f);
      std::fill(im.begin(), im.end(), 0.0f);
      for (int b = 0; b < kDimF; b++) {
        int pos = b * kDimT + fIdx;
        float vr = spec[reOff + pos];
        float vi = spec[imOff + pos];
        re[b] = vr;
        im[b] = vi;
        if (b > 0) {
          re[kNFft - b] = vr;
          im[kNFft - b] = -vi;
        }
      }
      Fft6144(re.data(), im.data(), true, scratch.data());
      int start = fIdx * kHop;
      for (int i = 0; i < kNFft; i++) {
        float w = t.hann[i];
        acc[start + i] += re[i] * w;
        winSum[start + i] += w * w;
      }
    }

    auto& dst = (ch == 0) ? outLeft : outRight;
    dst.resize(kChunkSize);
    for (int i = 0; i < kChunkSize; i++) {
      float denom = winSum[kTrim + i];
      dst[i] = denom > 1e-8f ? (acc[kTrim + i] / denom) * kCompensate : 0.0f;
    }
  }
}

bool WriteStereoWav(const std::string& path, const std::vector<int16_t>& pcm, int frames) {
  std::string tmp = path + ".tmp";
  std::ofstream out(tmp, std::ios::binary | std::ios::trunc);
  if (!out) return false;
  uint32_t dataSize = static_cast<uint32_t>(frames * 4);
  uint32_t riffSize = 36 + dataSize;
  uint16_t audioFormat = 1;
  uint16_t numChannels = 2;
  uint32_t sampleRate = kSampleRate;
  uint32_t byteRate = kSampleRate * 4;
  uint16_t blockAlign = 4;
  uint16_t bitsPerSample = 16;

  out.write("RIFF", 4);
  out.write(reinterpret_cast<const char*>(&riffSize), 4);
  out.write("WAVEfmt ", 8);
  uint32_t fmtSize = 16;
  out.write(reinterpret_cast<const char*>(&fmtSize), 4);
  out.write(reinterpret_cast<const char*>(&audioFormat), 2);
  out.write(reinterpret_cast<const char*>(&numChannels), 2);
  out.write(reinterpret_cast<const char*>(&sampleRate), 4);
  out.write(reinterpret_cast<const char*>(&byteRate), 4);
  out.write(reinterpret_cast<const char*>(&blockAlign), 2);
  out.write(reinterpret_cast<const char*>(&bitsPerSample), 2);
  out.write("data", 4);
  out.write(reinterpret_cast<const char*>(&dataSize), 4);
  out.write(reinterpret_cast<const char*>(pcm.data()), dataSize);
  out.close();
  if (!out.good()) {
    std::remove(tmp.c_str());
    return false;
  }
  std::remove(path.c_str());
  return std::rename(tmp.c_str(), path.c_str()) == 0;
}

#ifdef HAS_ONNXRUNTIME
std::mutex gOrtMutex;
void* gOrtHandle = nullptr;
bool gOrtInited = false;
std::unique_ptr<Ort::Env> gOrtEnv;
std::unique_ptr<Ort::Session> gOrtSession;
std::string gLoadedModelPath;

bool EnsureOrtApiLocked() {
  if (gOrtInited) return true;
  if (!gOrtHandle) {
    gOrtHandle = dlopen("libonnxruntime.so", RTLD_NOW | RTLD_LOCAL);
    if (!gOrtHandle) {
      gOrtHandle = dlopen("/data/storage/el1/bundle/libs/arm64/libonnxruntime.so", RTLD_NOW | RTLD_LOCAL);
    }
    if (!gOrtHandle) return false;
  }
  using GetApiBaseFn = const OrtApiBase* (ORT_API_CALL *)();
  auto getApiBase = reinterpret_cast<GetApiBaseFn>(dlsym(gOrtHandle, "OrtGetApiBase"));
  if (!getApiBase) return false;
  const OrtApiBase* base = getApiBase();
  if (!base) return false;
  const OrtApi* api = base->GetApi(ORT_API_VERSION);
  if (!api) return false;
  Ort::InitApi(api);
  gOrtInited = true;
  return true;
}

struct StemJob {
  napi_async_work work = nullptr;
  napi_deferred deferred = nullptr;
  std::string modelPath;
  std::string outWavPath;
  std::vector<int16_t> pcmIn;
  double vocalFadeSec = 3.0;
  std::string resultJson;
  std::string error;
};

void ExecuteStemJob(napi_env, void* data) {
  auto* job = static_cast<StemJob*>(data);
  try {
    auto tStart = std::chrono::steady_clock::now();
    int frames = static_cast<int>(job->pcmIn.size() / 2);
    if (frames < kSampleRate) {
      job->error = "Audio segment too short";
      return;
    }

    std::vector<float> origL(frames), origR(frames);
    constexpr float inv32768 = 1.0f / 32768.0f;
    for (int i = 0; i < frames; i++) {
      origL[i] = job->pcmIn[i * 2] * inv32768;
      origR[i] = job->pcmIn[i * 2 + 1] * inv32768;
    }

    long long loadMs = 0;
    long long inferMs = 0;
    int chunks = 0;

    std::vector<float> vocL(frames, 0.0f), vocR(frames, 0.0f);
    std::vector<float> wAcc(frames, 0.0f);
    std::vector<float> spec(4 * kDimF * kDimT);
    std::vector<float> re(kNFft), im(kNFft), scratch(6 * FftTables::kSub);
    std::vector<float> chunkVocL, chunkVocR;
    const std::vector<int64_t> shape = {1, 4, kDimF, kDimT};
    const char* inNames[] = {"input"};
    const char* outNames[] = {"output"};

    {
      std::lock_guard<std::mutex> lock(gOrtMutex);
      if (!EnsureOrtApiLocked()) {
        job->error = "Failed to initialize libonnxruntime.so";
        return;
      }
      if (!gOrtSession || gLoadedModelPath != job->modelPath) {
        auto tl0 = std::chrono::steady_clock::now();
        if (!gOrtEnv) gOrtEnv = std::make_unique<Ort::Env>(ORT_LOGGING_LEVEL_WARNING, "youtiao-stem");
        Ort::SessionOptions opts;
        opts.SetIntraOpNumThreads(4);
        opts.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_ENABLE_ALL);
        gOrtSession = std::make_unique<Ort::Session>(*gOrtEnv, job->modelPath.c_str(), opts);
        gLoadedModelPath = job->modelPath;
        auto tl1 = std::chrono::steady_clock::now();
        loadMs = std::chrono::duration_cast<std::chrono::milliseconds>(tl1 - tl0).count();
      }

      auto mem = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
      const int step = kChunkSize - kChunkOverlap;
      for (int offset = 0; offset < frames; offset += step) {
        int len = std::min(kChunkSize, frames - offset);
        MdxStftChunk(origL.data() + offset, origR.data() + offset, len, spec, re, im, scratch);

        auto ti0 = std::chrono::steady_clock::now();
        auto inTensor = Ort::Value::CreateTensor<float>(mem, spec.data(), spec.size(), shape.data(), shape.size());
        auto outs = gOrtSession->Run(Ort::RunOptions{nullptr}, inNames, &inTensor, 1, outNames, 1);
        auto ti1 = std::chrono::steady_clock::now();
        inferMs += std::chrono::duration_cast<std::chrono::milliseconds>(ti1 - ti0).count();
        chunks++;

        const float* outSpec = outs[0].GetTensorData<float>();
        MdxIstftChunk(outSpec, chunkVocL, chunkVocR, re, im, scratch);

        bool hasLeft = offset > 0;
        bool hasRight = offset + kChunkSize < frames;
        for (int i = 0; i < len; i++) {
          float w = 1.0f;
          if (hasLeft && i < kChunkOverlap) {
            w = 0.5f * (1.0f - std::cos(static_cast<float>(kPi) * i / kChunkOverlap));
          } else if (hasRight && i >= len - kChunkOverlap) {
            int r = len - 1 - i;
            w = 0.5f * (1.0f - std::cos(static_cast<float>(kPi) * r / kChunkOverlap));
          }
          vocL[offset + i] += chunkVocL[i] * w;
          vocR[offset + i] += chunkVocR[i] * w;
          wAcc[offset + i] += w;
        }
        if (offset + kChunkSize >= frames) break;
      }
    }

    int blendFrames = std::min(static_cast<int>(0.06 * kSampleRate), frames / 4);
    int fadeFrames = std::max(1, std::min(static_cast<int>(job->vocalFadeSec * kSampleRate), frames));
    std::vector<int16_t> outPcm(frames * 2);
    double instSq = 0.0, vocSq = 0.0;

    for (int i = 0; i < frames; i++) {
      float invW = wAcc[i] > 1e-8f ? 1.0f / wAcc[i] : 1.0f;
      float vl = vocL[i] * invW;
      float vr = vocR[i] * invW;
      float il = origL[i] - vl;
      float ir = origR[i] - vr;
      instSq += static_cast<double>(il) * il;
      vocSq += static_cast<double>(vl) * vl;

      float u = std::min(1.0f, static_cast<float>(i) / static_cast<float>(fadeFrames));
      float vocGain = std::cos(u * static_cast<float>(kPi * 0.5));
      float sl = il + vl * vocGain;
      float sr = ir + vr * vocGain;
      if (i < blendFrames && blendFrames > 0) {
        float t = static_cast<float>(i) / static_cast<float>(blendFrames);
        sl = origL[i] * (1.0f - t) + sl * t;
        sr = origR[i] * (1.0f - t) + sr * t;
      }
      sl = std::max(-1.0f, std::min(1.0f, sl));
      sr = std::max(-1.0f, std::min(1.0f, sr));
      outPcm[i * 2] = static_cast<int16_t>(sl < 0 ? std::lround(sl * 32768.0f) : std::lround(sl * 32767.0f));
      outPcm[i * 2 + 1] = static_cast<int16_t>(sr < 0 ? std::lround(sr * 32768.0f) : std::lround(sr * 32767.0f));
    }

    if (!WriteStereoWav(job->outWavPath, outPcm, frames)) {
      job->error = "Failed to write separated WAV";
      return;
    }

    auto tEnd = std::chrono::steady_clock::now();
    long long totalMs = std::chrono::duration_cast<std::chrono::milliseconds>(tEnd - tStart).count();
    double instRms = std::sqrt(instSq / std::max(1, frames));
    double vocRms = std::sqrt(vocSq / std::max(1, frames));
    char buf[256];
    std::snprintf(buf, sizeof(buf),
                  "{\"ok\":true,\"loadMs\":%lld,\"inferMs\":%lld,\"totalMs\":%lld,\"chunks\":%d,\"instRms\":%.5f,\"vocRms\":%.5f}",
                  loadMs, inferMs, totalMs, chunks, instRms, vocRms);
    job->resultJson = buf;
  } catch (const std::exception& e) {
    job->error = e.what();
  } catch (...) {
    job->error = "Unknown native stem error";
  }
}

void CompleteStemJob(napi_env env, napi_status status, void* data) {
  auto* job = static_cast<StemJob*>(data);
  if (status != napi_ok || !job->error.empty()) {
    napi_value msg;
    std::string err = job->error.empty() ? "Stem job failed" : job->error;
    napi_create_string_utf8(env, err.c_str(), err.size(), &msg);
    napi_reject_deferred(env, job->deferred, msg);
  } else {
    napi_value res;
    napi_create_string_utf8(env, job->resultJson.c_str(), job->resultJson.size(), &res);
    napi_resolve_deferred(env, job->deferred, res);
  }
  napi_delete_async_work(env, job->work);
  delete job;
}
#endif

std::string ReadStringArg(napi_env env, napi_value val) {
  size_t len = 0;
  if (napi_get_value_string_utf8(env, val, nullptr, 0, &len) != napi_ok) return "";
  std::string out(len, '\0');
  napi_get_value_string_utf8(env, val, out.data(), len + 1, &len);
  return out;
}
} // namespace

napi_value StemAvailable(napi_env env, napi_callback_info) {
  napi_value result;
#ifdef HAS_ONNXRUNTIME
  std::lock_guard<std::mutex> lock(gOrtMutex);
  napi_get_boolean(env, EnsureOrtApiLocked(), &result);
#else
  napi_get_boolean(env, false, &result);
#endif
  return result;
}

napi_value SeparateStemWav(napi_env env, napi_callback_info info) {
  napi_deferred deferred = nullptr;
  napi_value promise = nullptr;
  napi_create_promise(env, &deferred, &promise);

#ifndef HAS_ONNXRUNTIME
  napi_value msg;
  const char* err = "ONNX Runtime not bundled in this build";
  napi_create_string_utf8(env, err, std::strlen(err), &msg);
  napi_reject_deferred(env, deferred, msg);
  return promise;
#else
  size_t argc = 4;
  napi_value args[4];
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 4) {
    napi_value msg;
    const char* err = "Expected (modelPath, pcmBuffer, vocalFadeSec, outWavPath)";
    napi_create_string_utf8(env, err, std::strlen(err), &msg);
    napi_reject_deferred(env, deferred, msg);
    return promise;
  }

  void* rawData = nullptr;
  size_t rawLen = 0;
  if (napi_get_arraybuffer_info(env, args[1], &rawData, &rawLen) != napi_ok || !rawData || rawLen < 4) {
    napi_value msg;
    const char* err = "Invalid PCM ArrayBuffer";
    napi_create_string_utf8(env, err, std::strlen(err), &msg);
    napi_reject_deferred(env, deferred, msg);
    return promise;
  }

  double vocalFadeSec = 3.0;
  napi_get_value_double(env, args[2], &vocalFadeSec);
  if (!std::isfinite(vocalFadeSec) || vocalFadeSec < 0.5) vocalFadeSec = 3.0;

  auto* job = new StemJob();
  job->deferred = deferred;
  job->modelPath = ReadStringArg(env, args[0]);
  job->outWavPath = ReadStringArg(env, args[3]);
  job->vocalFadeSec = vocalFadeSec;
  size_t sampleCount = (rawLen / 4) * 2;
  job->pcmIn.resize(sampleCount);
  std::memcpy(job->pcmIn.data(), rawData, sampleCount * sizeof(int16_t));

  napi_value workName;
  napi_create_string_utf8(env, "YoutiaoStemSeparate", NAPI_AUTO_LENGTH, &workName);
  napi_create_async_work(env, nullptr, workName, ExecuteStemJob, CompleteStemJob, job, &job->work);
  napi_queue_async_work(env, job->work);
  return promise;
#endif
}
