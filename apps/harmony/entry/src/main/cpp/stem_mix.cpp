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
  float hann2048[kSub];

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
    for (int i = 0; i < kSub; i++) {
      hann2048[i] = static_cast<float>(0.5 - 0.5 * std::cos((2.0 * kPi * i) / kSub));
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

inline float Clamp01(float v) {
  return v <= 0.0f ? 0.0f : (v >= 1.0f ? 1.0f : v);
}

inline float SmoothCos(float edge0, float edge1, float x) {
  if (edge1 <= edge0) return x >= edge1 ? 1.0f : 0.0f;
  float t = Clamp01((x - edge0) / (edge1 - edge0));
  return 0.5f * (1.0f - std::cos(static_cast<float>(kPi) * t));
}

inline float SoftLimit(float x) {
  float scaled = x * 0.94f;
  float over = std::abs(scaled) - 0.85f;
  if (over <= 0.0f) return scaled;
  float s = scaled < 0.0f ? -1.0f : 1.0f;
  return s * (0.85f + 0.15f * std::tanh(over / 0.15f));
}

struct FourStemGainSet {
  float drums;
  float bass;
  float vocals;
  float other;
};

struct FourStemHandover {
  FourStemGainSet out;
  FourStemGainSet in;
};

struct FourStemPlanSpec {
  std::string kind = "crossfade";
  double durationSec = 4.0;
  double outPlaybackRate = 1.0;
  double bassSwapProgress = 0.5;
  double loudnessRatio = 1.0;
  double vocalClash = 0.0;
  bool vocalDuck = false;
};

FourStemPlanSpec ParsePlanSpec(const std::string& raw) {
  FourStemPlanSpec spec;
  std::vector<std::string> parts;
  size_t start = 0;
  while (start <= raw.size()) {
    size_t comma = raw.find(',', start);
    if (comma == std::string::npos) {
      parts.push_back(raw.substr(start));
      break;
    }
    parts.push_back(raw.substr(start, comma - start));
    start = comma + 1;
  }
  if (!parts.empty() && !parts[0].empty()) spec.kind = parts[0];
  if (parts.size() > 1) spec.durationSec = std::max(1.2, std::min(14.5, std::atof(parts[1].c_str())));
  if (parts.size() > 2) spec.outPlaybackRate = std::max(0.88, std::min(1.12, std::atof(parts[2].c_str())));
  if (parts.size() > 3) spec.bassSwapProgress = std::max(0.25, std::min(0.75, std::atof(parts[3].c_str())));
  if (parts.size() > 4) spec.loudnessRatio = std::max(0.5, std::min(2.0, std::atof(parts[4].c_str())));
  if (parts.size() > 5) spec.vocalClash = std::max(0.0, std::min(1.0, std::atof(parts[5].c_str())));
  if (parts.size() > 6) spec.vocalDuck = (parts[6] == "1" || parts[6] == "true");
  return spec;
}

FourStemHandover ComputeFourStemHandover(const FourStemPlanSpec& plan, float progress) {
  float p = Clamp01(progress);
  float r = static_cast<float>(std::max(0.5, std::min(2.0, plan.loudnessRatio)));
  float outGain = 1.0f + (std::min(r, 1.0f) - 1.0f) * p;
  float rPrime = std::max(r, 1.0f);
  float inGain = (1.0f / rPrime) + (1.0f - 1.0f / rPrime) * p;
  float swap = static_cast<float>(std::max(0.25, std::min(0.75, plan.bassSwapProgress)));
  bool highVocalClash = plan.vocalClash >= 0.24 || plan.vocalDuck;

  float outVoc = 0.0f, inVoc = 0.0f;
  float outBass = 0.0f, inBass = 0.0f;
  float outDrums = 0.0f, inDrums = 0.0f;
  float outOther = std::cos(p * static_cast<float>(kPi * 0.5));
  float inOther = std::sin(p * static_cast<float>(kPi * 0.5));

  if (plan.kind == "beatmatch") {
    outVoc = 1.0f - SmoothCos(0.0f, highVocalClash ? 0.28f : 0.38f, p);
    inVoc = SmoothCos(highVocalClash ? 0.36f : 0.30f, highVocalClash ? 0.64f : 0.58f, p);
    outBass = 1.0f - SmoothCos(swap - 0.10f, swap + 0.08f, p);
    inBass = SmoothCos(swap - 0.08f, swap + 0.10f, p);
    outDrums = 1.0f - SmoothCos(swap - 0.08f, std::min(0.92f, swap + 0.28f), p);
    inDrums = SmoothCos(std::max(0.12f, swap - 0.26f), swap + 0.10f, p);
  } else if (plan.kind == "bridge") {
    outVoc = 1.0f - SmoothCos(0.0f, highVocalClash ? 0.24f : 0.32f, p);
    inVoc = SmoothCos(std::max(0.34f, swap - 0.04f), std::min(0.76f, swap + 0.26f), p);
    outDrums = 1.0f - SmoothCos(swap - 0.06f, swap + 0.04f, p);
    inDrums = SmoothCos(swap - 0.04f, swap + 0.06f, p);
    outBass = 1.0f - SmoothCos(swap - 0.08f, swap + 0.04f, p);
    inBass = SmoothCos(swap - 0.04f, swap + 0.08f, p);
  } else {
    outVoc = 1.0f - SmoothCos(0.04f, highVocalClash ? 0.42f : 0.56f, p);
    inVoc = SmoothCos(highVocalClash ? 0.42f : 0.34f, 0.82f, p);
    outBass = 1.0f - SmoothCos(0.28f, 0.64f, p);
    inBass = SmoothCos(0.36f, 0.72f, p);
    outDrums = outOther;
    inDrums = inOther;
  }

  return {
    { outGain * outDrums, outGain * outBass, outGain * outVoc, outGain * outOther },
    { inGain * inDrums, inGain * inBass, inGain * inVoc, inGain * inOther }
  };
}

float MedianSmall(float* buf, int len) {
  for (int i = 1; i < len; i++) {
    float v = buf[i];
    int k = i - 1;
    while (k >= 0 && buf[k] > v) {
      buf[k + 1] = buf[k];
      k--;
    }
    buf[k + 1] = v;
  }
  return buf[len >> 1];
}

struct FourStemAudio {
  std::vector<float> drumsL, drumsR;
  std::vector<float> bassL, bassR;
  std::vector<float> vocalsL, vocalsR;
  std::vector<float> otherL, otherR;
};

void SeparateFourStemsDspCpp(
    const float* left,
    const float* right,
    int total,
    const float* preVocL,
    const float* preVocR,
    FourStemAudio& out) {
  constexpr int kFft = FftTables::kSub; // 2048
  constexpr int kHop4 = 512;
  constexpr int kBins = kFft / 2 + 1;   // 1025
  constexpr int kHalf = kFft / 2;
  const auto& tables = GetTables();

  out.drumsL.assign(total, 0.0f);
  out.drumsR.assign(total, 0.0f);
  out.bassL.assign(total, 0.0f);
  out.bassR.assign(total, 0.0f);
  out.vocalsL.assign(total, 0.0f);
  out.vocalsR.assign(total, 0.0f);
  out.otherL.assign(total, 0.0f);
  out.otherR.assign(total, 0.0f);
  if (total <= 0) return;

  bool usePreVocals = (preVocL != nullptr && preVocR != nullptr);
  std::vector<float> srcL(total), srcR(total);
  if (usePreVocals) {
    for (int i = 0; i < total; i++) {
      out.vocalsL[i] = preVocL[i];
      out.vocalsR[i] = preVocR[i];
      srcL[i] = left[i] - preVocL[i];
      srcR[i] = right[i] - preVocR[i];
    }
  } else {
    std::memcpy(srcL.data(), left, total * sizeof(float));
    std::memcpy(srcR.data(), right, total * sizeof(float));
  }

  const int pad = kHalf;
  const int paddedLen = total + 2 * pad;
  const int numFrames = std::max(1, (paddedLen - kFft) / kHop4 + 1);
  const size_t totalBins = static_cast<size_t>(numFrames) * kBins;

  std::vector<float> lReAll(totalBins), lImAll(totalBins);
  std::vector<float> rReAll(totalBins), rImAll(totalBins);
  std::vector<float> magAll(totalBins);
  std::vector<float> re(kFft), im(kFft);

  auto readSample = [&](const std::vector<float>& arr, int pos) -> float {
    int idx = pos - pad;
    return (idx >= 0 && idx < total) ? arr[idx] : 0.0f;
  };

  for (int t = 0; t < numFrames; t++) {
    int origin = t * kHop4;
    size_t base = static_cast<size_t>(t) * kBins;
    for (int i = 0; i < kFft; i++) {
      re[i] = readSample(srcL, origin + i) * tables.hann2048[i];
      im[i] = 0.0f;
    }
    Fft2048(re.data(), im.data(), false);
    for (int b = 0; b < kBins; b++) {
      lReAll[base + b] = re[b];
      lImAll[base + b] = im[b];
    }
    for (int i = 0; i < kFft; i++) {
      re[i] = readSample(srcR, origin + i) * tables.hann2048[i];
      im[i] = 0.0f;
    }
    Fft2048(re.data(), im.data(), false);
    for (int b = 0; b < kBins; b++) {
      float rRe = re[b];
      float rIm = im[b];
      rReAll[base + b] = rRe;
      rImAll[base + b] = rIm;
      float lRe = lReAll[base + b];
      float lIm = lImAll[base + b];
      magAll[base + b] = std::sqrt(lRe * lRe + lIm * lIm + rRe * rRe + rIm * rIm);
    }
  }

  std::vector<float> bassW(kBins), drumW(kBins), vocW(kBins);
  const float binHz = static_cast<float>(kSampleRate) / static_cast<float>(kFft);
  for (int b = 0; b < kBins; b++) {
    float hz = b * binHz;
    bassW[b] = 1.0f - SmoothCos(150.0f, 230.0f, hz);
    drumW[b] = SmoothCos(30.0f, 50.0f, hz) * (1.0f - SmoothCos(14000.0f, 17500.0f, hz));
    vocW[b] = SmoothCos(220.0f, 320.0f, hz) * (1.0f - SmoothCos(3400.0f, 4800.0f, hz));
  }

  std::vector<float> accDrumsL(paddedLen, 0.0f), accDrumsR(paddedLen, 0.0f);
  std::vector<float> accBassL(paddedLen, 0.0f), accBassR(paddedLen, 0.0f);
  std::vector<float> accVoc(usePreVocals ? 0 : paddedLen, 0.0f);
  std::vector<float> norm(paddedLen, 0.0f);

  std::vector<float> dReL(kBins), dImL(kBins), dReR(kBins), dImR(kBins);
  std::vector<float> bReL(kBins), bImL(kBins), bReR(kBins), bImR(kBins);
  std::vector<float> vRe(usePreVocals ? 0 : kBins), vIm(usePreVocals ? 0 : kBins);
  float winBuf[9];

  auto synthAndAdd = [&](const std::vector<float>& specRe, const std::vector<float>& specIm,
                         std::vector<float>& acc, int origin) {
    re[0] = specRe[0];
    im[0] = 0.0f;
    re[kHalf] = specRe[kHalf];
    im[kHalf] = 0.0f;
    for (int b = 1; b < kHalf; b++) {
      float sr = specRe[b];
      float si = specIm[b];
      re[b] = sr;
      im[b] = si;
      re[kFft - b] = sr;
      im[kFft - b] = -si;
    }
    Fft2048(re.data(), im.data(), true);
    for (int i = 0; i < kFft; i++) {
      int pos = origin + i;
      if (pos < paddedLen) acc[pos] += re[i] * tables.hann2048[i];
    }
  };

  for (int t = 0; t < numFrames; t++) {
    size_t base = static_cast<size_t>(t) * kBins;
    int origin = t * kHop4;
    for (int i = 0; i < kFft; i++) {
      int pos = origin + i;
      if (pos < paddedLen) norm[pos] += tables.hann2048[i] * tables.hann2048[i];
    }
    for (int b = 0; b < kBins; b++) {
      int tCount = 0;
      for (int dt = -4; dt <= 4; dt++) {
        int ti = t + dt;
        if (ti >= 0 && ti < numFrames) winBuf[tCount++] = magAll[static_cast<size_t>(ti) * kBins + b];
      }
      float harm = MedianSmall(winBuf, tCount);
      int fCount = 0;
      for (int df = -4; df <= 4; df++) {
        int fi = b + df;
        if (fi >= 0 && fi < kBins) winBuf[fCount++] = magAll[base + fi];
      }
      float perc = MedianSmall(winBuf, fCount);
      float h2 = harm * harm;
      float p2 = perc * perc;
      float mPerc = p2 / (h2 + p2 + 1e-12f);
      float mHarm = 1.0f - mPerc;

      float lRe = lReAll[base + b], lIm = lImAll[base + b];
      float rRe = rReAll[base + b], rIm = rImAll[base + b];

      if (!usePreVocals) {
        float midRe = 0.5f * (lRe + rRe);
        float midIm = 0.5f * (lIm + rIm);
        float sideRe = 0.5f * (lRe - rRe);
        float sideIm = 0.5f * (lIm - rIm);
        float midPow = midRe * midRe + midIm * midIm;
        float sidePow = sideRe * sideRe + sideIm * sideIm;
        float centerMask = Clamp01((midPow - 0.35f * sidePow) / (midPow + sidePow + 1e-12f));
        float wVoc = mHarm * vocW[b] * centerMask;
        float vr = midRe * wVoc;
        float vi = midIm * wVoc;
        vRe[b] = vr;
        vIm[b] = vi;
        lRe -= vr;
        lIm -= vi;
        rRe -= vr;
        rIm -= vi;
      }

      float wB = mHarm * bassW[b];
      float wD = mPerc * drumW[b];
      bReL[b] = lRe * wB; bImL[b] = lIm * wB;
      bReR[b] = rRe * wB; bImR[b] = rIm * wB;
      dReL[b] = lRe * wD; dImL[b] = lIm * wD;
      dReR[b] = rRe * wD; dImR[b] = rIm * wD;
    }

    synthAndAdd(dReL, dImL, accDrumsL, origin);
    synthAndAdd(dReR, dImR, accDrumsR, origin);
    synthAndAdd(bReL, bImL, accBassL, origin);
    synthAndAdd(bReR, bImR, accBassR, origin);
    if (!usePreVocals) synthAndAdd(vRe, vIm, accVoc, origin);
  }

  for (int i = 0; i < total; i++) {
    float d = norm[i + pad];
    float inv = d > 1e-8f ? 1.0f / d : 0.0f;
    float dl = accDrumsL[i + pad] * inv;
    float dr = accDrumsR[i + pad] * inv;
    float bl = accBassL[i + pad] * inv;
    float br = accBassR[i + pad] * inv;
    out.drumsL[i] = dl;
    out.drumsR[i] = dr;
    out.bassL[i] = bl;
    out.bassR[i] = br;
    if (!usePreVocals) {
      float v = accVoc[i + pad] * inv;
      out.vocalsL[i] = v;
      out.vocalsR[i] = v;
    }
    out.otherL[i] = left[i] - out.vocalsL[i] - dl - bl;
    out.otherR[i] = right[i] - out.vocalsR[i] - dr - br;
  }
}

void WsolaTimeStretchStereoCpp(
    const std::vector<float>& inL,
    const std::vector<float>& inR,
    double rate,
    std::vector<float>& outL,
    std::vector<float>& outR) {
  int srcLen = static_cast<int>(std::min(inL.size(), inR.size()));
  if (srcLen <= 0 || std::abs(rate - 1.0) <= 0.002) {
    outL.assign(inL.begin(), inL.begin() + srcLen);
    outR.assign(inR.begin(), inR.begin() + srcLen);
    return;
  }
  double clamped = std::max(0.85, std::min(1.18, rate));
  int outLen = std::max(1, static_cast<int>(std::lround(srcLen / clamped)));
  int winSize = std::max(256, static_cast<int>(std::lround(kSampleRate * 0.028)) & ~1);
  int synHop = winSize >> 1;
  int searchRadius = std::max(32, static_cast<int>(std::lround(kSampleRate * 0.007)));

  std::vector<float> win(winSize);
  for (int i = 0; i < winSize; i++) {
    win[i] = static_cast<float>(0.5 - 0.5 * std::cos((2.0 * kPi * i) / (winSize - 1)));
  }

  outL.assign(outLen, 0.0f);
  outR.assign(outLen, 0.0f);
  std::vector<float> norm(outLen, 0.0f);
  std::vector<float> mono(srcLen);
  for (int i = 0; i < srcLen; i++) mono[i] = 0.5f * (inL[i] + inR[i]);

  int prevNaturalEnd = 0;
  for (int outPos = 0; outPos < outLen; outPos += synHop) {
    int targetIn = static_cast<int>(std::lround(outPos * clamped));
    int bestIn = std::max(0, std::min(srcLen - winSize, targetIn));
    if (outPos > 0 && prevNaturalEnd + synHop < srcLen && srcLen >= winSize) {
      int minCand = std::max(0, targetIn - searchRadius);
      int maxCand = std::min(srcLen - winSize, targetIn + searchRadius);
      float bestScore = -1e30f;
      for (int cand = minCand; cand <= maxCand; cand += 2) {
        float dot = 0.0f, eA = 1e-9f, eB = 1e-9f;
        for (int k = 0; k < synHop; k += 2) {
          int refIdx = prevNaturalEnd + k;
          if (refIdx >= srcLen) break;
          float a = mono[refIdx];
          float b = mono[cand + k];
          dot += a * b;
          eA += a * a;
          eB += b * b;
        }
        float score = dot / std::sqrt(eA * eB);
        if (score > bestScore) {
          bestScore = score;
          bestIn = cand;
        }
      }
    }
    prevNaturalEnd = std::min(srcLen - 1, bestIn + synHop);
    int copy = std::min(winSize, std::min(outLen - outPos, srcLen - bestIn));
    for (int k = 0; k < copy; k++) {
      float w = win[k];
      outL[outPos + k] += inL[bestIn + k] * w;
      outR[outPos + k] += inR[bestIn + k] * w;
      norm[outPos + k] += w;
    }
  }
  for (int i = 0; i < outLen; i++) {
    if (norm[i] > 1e-6f) {
      outL[i] /= norm[i];
      outR[i] /= norm[i];
    }
  }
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

#ifdef HAS_ONNXRUNTIME
bool RunMdxVocals(
    const std::string& modelPath,
    const std::vector<float>& origL,
    const std::vector<float>& origR,
    std::vector<float>& vocL,
    std::vector<float>& vocR,
    long long& inferMs) {
  int frames = static_cast<int>(std::min(origL.size(), origR.size()));
  if (frames < kSampleRate || modelPath.empty()) return false;
  vocL.assign(frames, 0.0f);
  vocR.assign(frames, 0.0f);
  std::vector<float> wAcc(frames, 0.0f);
  std::vector<float> spec(4 * kDimF * kDimT);
  std::vector<float> re(kNFft), im(kNFft), scratch(6 * FftTables::kSub);
  std::vector<float> chunkVocL, chunkVocR;
  const std::vector<int64_t> shape = {1, 4, kDimF, kDimT};
  const char* inNames[] = {"input"};
  const char* outNames[] = {"output"};

  std::lock_guard<std::mutex> lock(gOrtMutex);
  if (!EnsureOrtApiLocked()) return false;
  if (!gOrtSession || gLoadedModelPath != modelPath) {
    if (!gOrtEnv) gOrtEnv = std::make_unique<Ort::Env>(ORT_LOGGING_LEVEL_WARNING, "youtiao-stem");
    Ort::SessionOptions opts;
    opts.SetIntraOpNumThreads(4);
    opts.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_ENABLE_ALL);
    gOrtSession = std::make_unique<Ort::Session>(*gOrtEnv, modelPath.c_str(), opts);
    gLoadedModelPath = modelPath;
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
  for (int i = 0; i < frames; i++) {
    float invW = wAcc[i] > 1e-8f ? 1.0f / wAcc[i] : 1.0f;
    vocL[i] *= invW;
    vocR[i] *= invW;
  }
  return true;
}
#endif

struct FourStemBridgeJob {
  napi_async_work work = nullptr;
  napi_deferred deferred = nullptr;
  std::string modelPath;
  std::string planSpec;
  std::string outWavPath;
  double tailSec = 0.5;
  std::vector<int16_t> outPcmIn;
  std::vector<int16_t> inPcmIn;
  std::string resultJson;
  std::string error;
};

void ExecuteFourStemBridgeJob(napi_env, void* data) {
  auto* job = static_cast<FourStemBridgeJob*>(data);
  try {
    auto tStart = std::chrono::steady_clock::now();
    int outFramesRaw = static_cast<int>(job->outPcmIn.size() / 2);
    int inFramesRaw = static_cast<int>(job->inPcmIn.size() / 2);
    if (outFramesRaw < kSampleRate / 2 || inFramesRaw < kSampleRate / 2) {
      job->error = "Audio segment too short for 4-stem bridge";
      return;
    }

    FourStemPlanSpec plan = ParsePlanSpec(job->planSpec);
    constexpr float inv32768 = 1.0f / 32768.0f;
    std::vector<float> outL(outFramesRaw), outR(outFramesRaw);
    for (int i = 0; i < outFramesRaw; i++) {
      outL[i] = job->outPcmIn[i * 2] * inv32768;
      outR[i] = job->outPcmIn[i * 2 + 1] * inv32768;
    }
    std::vector<float> inL(inFramesRaw), inR(inFramesRaw);
    for (int i = 0; i < inFramesRaw; i++) {
      inL[i] = job->inPcmIn[i * 2] * inv32768;
      inR[i] = job->inPcmIn[i * 2 + 1] * inv32768;
    }

    std::vector<float> outStretchedL, outStretchedR;
    WsolaTimeStretchStereoCpp(outL, outR, plan.outPlaybackRate, outStretchedL, outStretchedR);

    int wantedMix = std::max(1, static_cast<int>(std::lround(plan.durationSec * kSampleRate)));
    int mixFrames = std::min(wantedMix, std::min(static_cast<int>(outStretchedL.size()), inFramesRaw));
    if (mixFrames < kSampleRate / 2) {
      job->error = "Insufficient overlap frames for 4-stem bridge";
      return;
    }
    outStretchedL.resize(mixFrames);
    outStretchedR.resize(mixFrames);

    bool aiUsed = false;
    long long inferMs = 0;
    std::vector<float> outPreVocL, outPreVocR, inPreVocL, inPreVocR;
#ifdef HAS_ONNXRUNTIME
    if (!job->modelPath.empty()) {
      try {
        aiUsed = RunMdxVocals(job->modelPath, outStretchedL, outStretchedR, outPreVocL, outPreVocR, inferMs);
        if (aiUsed && mixFrames <= kSampleRate * 10) {
          std::vector<float> inMixL(inL.begin(), inL.begin() + mixFrames);
          std::vector<float> inMixR(inR.begin(), inR.begin() + mixFrames);
          RunMdxVocals(job->modelPath, inMixL, inMixR, inPreVocL, inPreVocR, inferMs);
        }
      } catch (...) {
        aiUsed = false;
        outPreVocL.clear();
        outPreVocR.clear();
        inPreVocL.clear();
        inPreVocR.clear();
      }
    }
#endif

    FourStemAudio outStems, inStems;
    SeparateFourStemsDspCpp(
        outStretchedL.data(),
        outStretchedR.data(),
        mixFrames,
        (aiUsed && static_cast<int>(outPreVocL.size()) == mixFrames) ? outPreVocL.data() : nullptr,
        (aiUsed && static_cast<int>(outPreVocR.size()) == mixFrames) ? outPreVocR.data() : nullptr,
        outStems);
    SeparateFourStemsDspCpp(
        inL.data(),
        inR.data(),
        mixFrames,
        (aiUsed && static_cast<int>(inPreVocL.size()) == mixFrames) ? inPreVocL.data() : nullptr,
        (aiUsed && static_cast<int>(inPreVocR.size()) == mixFrames) ? inPreVocR.data() : nullptr,
        inStems);

    int extraTail = std::max(0, std::min(static_cast<int>(std::lround(job->tailSec * kSampleRate)), inFramesRaw - mixFrames));
    int totalFrames = mixFrames + extraTail;
    std::vector<int16_t> pcmOut(totalFrames * 2);
    float denom = static_cast<float>(std::max(1, mixFrames - 1));

    for (int i = 0; i < mixFrames; i++) {
      float p = static_cast<float>(i) / denom;
      FourStemHandover g = ComputeFourStemHandover(plan, p);
      float mixL =
          outStems.drumsL[i] * g.out.drums +
          outStems.bassL[i] * g.out.bass +
          outStems.vocalsL[i] * g.out.vocals +
          outStems.otherL[i] * g.out.other +
          inStems.drumsL[i] * g.in.drums +
          inStems.bassL[i] * g.in.bass +
          inStems.vocalsL[i] * g.in.vocals +
          inStems.otherL[i] * g.in.other;
      float mixR =
          outStems.drumsR[i] * g.out.drums +
          outStems.bassR[i] * g.out.bass +
          outStems.vocalsR[i] * g.out.vocals +
          outStems.otherR[i] * g.out.other +
          inStems.drumsR[i] * g.in.drums +
          inStems.bassR[i] * g.in.bass +
          inStems.vocalsR[i] * g.in.vocals +
          inStems.otherR[i] * g.in.other;
      float sl = SoftLimit(mixL);
      float sr = SoftLimit(mixR);
      pcmOut[i * 2] = static_cast<int16_t>(sl < 0.0f ? std::lround(sl * 32768.0f) : std::lround(sl * 32767.0f));
      pcmOut[i * 2 + 1] = static_cast<int16_t>(sr < 0.0f ? std::lround(sr * 32768.0f) : std::lround(sr * 32767.0f));
    }

    for (int i = 0; i < extraTail; i++) {
      float sl = SoftLimit(inL[mixFrames + i]);
      float sr = SoftLimit(inR[mixFrames + i]);
      int idx = (mixFrames + i) * 2;
      pcmOut[idx] = static_cast<int16_t>(sl < 0.0f ? std::lround(sl * 32768.0f) : std::lround(sl * 32767.0f));
      pcmOut[idx + 1] = static_cast<int16_t>(sr < 0.0f ? std::lround(sr * 32768.0f) : std::lround(sr * 32767.0f));
    }

    if (!WriteStereoWav(job->outWavPath, pcmOut, totalFrames)) {
      job->error = "Failed to write 4-stem bridge WAV";
      return;
    }

    auto tEnd = std::chrono::steady_clock::now();
    long long totalMs = std::chrono::duration_cast<std::chrono::milliseconds>(tEnd - tStart).count();
    char buf[256];
    std::snprintf(buf, sizeof(buf),
                  "{\"ok\":true,\"ai\":%s,\"inferMs\":%lld,\"totalMs\":%lld,\"mixFrames\":%d,\"totalFrames\":%d}",
                  aiUsed ? "true" : "false", inferMs, totalMs, mixFrames, totalFrames);
    job->resultJson = buf;
  } catch (const std::exception& e) {
    job->error = e.what();
  } catch (...) {
    job->error = "Unknown native 4-stem bridge error";
  }
}

void CompleteFourStemBridgeJob(napi_env env, napi_status status, void* data) {
  auto* job = static_cast<FourStemBridgeJob*>(data);
  if (status != napi_ok || !job->error.empty()) {
    napi_value msg;
    std::string err = job->error.empty() ? "4-stem bridge job failed" : job->error;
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

napi_value RenderFourStemBridgeWav(napi_env env, napi_callback_info info) {
  napi_deferred deferred = nullptr;
  napi_value promise = nullptr;
  napi_create_promise(env, &deferred, &promise);

  size_t argc = 6;
  napi_value args[6];
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 6) {
    napi_value msg;
    const char* err = "Expected (modelPath, outPcmBuf, inPcmBuf, planSpec, tailSec, outWavPath)";
    napi_create_string_utf8(env, err, std::strlen(err), &msg);
    napi_reject_deferred(env, deferred, msg);
    return promise;
  }

  void* outRaw = nullptr;
  size_t outLen = 0;
  void* inRaw = nullptr;
  size_t inLen = 0;
  if (napi_get_arraybuffer_info(env, args[1], &outRaw, &outLen) != napi_ok || !outRaw || outLen < 4 ||
      napi_get_arraybuffer_info(env, args[2], &inRaw, &inLen) != napi_ok || !inRaw || inLen < 4) {
    napi_value msg;
    const char* err = "Invalid stereo PCM ArrayBuffer";
    napi_create_string_utf8(env, err, std::strlen(err), &msg);
    napi_reject_deferred(env, deferred, msg);
    return promise;
  }

  double tailSec = 0.5;
  napi_get_value_double(env, args[4], &tailSec);
  if (!std::isfinite(tailSec) || tailSec < 0.1 || tailSec > 1.0) tailSec = 0.5;

  auto* job = new FourStemBridgeJob();
  job->deferred = deferred;
  job->modelPath = ReadStringArg(env, args[0]);
  job->planSpec = ReadStringArg(env, args[3]);
  job->tailSec = tailSec;
  job->outWavPath = ReadStringArg(env, args[5]);

  size_t outSamples = (outLen / 4) * 2;
  size_t inSamples = (inLen / 4) * 2;
  job->outPcmIn.resize(outSamples);
  job->inPcmIn.resize(inSamples);
  std::memcpy(job->outPcmIn.data(), outRaw, outSamples * sizeof(int16_t));
  std::memcpy(job->inPcmIn.data(), inRaw, inSamples * sizeof(int16_t));

  napi_value workName;
  napi_create_string_utf8(env, "YoutiaoFourStemBridge", NAPI_AUTO_LENGTH, &workName);
  napi_create_async_work(env, nullptr, workName, ExecuteFourStemBridgeJob, CompleteFourStemBridgeJob, job, &job->work);
  napi_queue_async_work(env, job->work);
  return promise;
}
