// فهمت — تطبيق سطح المكتب (ملف ٣ — §6.1/§6.2)
//
// خط إنتاج التسجيل على ويندوز:
//   - الفريمات: التقاط الشاشة بـGDI BitBlt (نافذة التطبيق مستثناة من التسجيل
//     بـWDA_EXCLUDEFROMCAPTURE فبتظهر سوداء، وده مقصود: التسجيل بياخد المحتوى
//     المعروض على الشاشة من غير واجهة التطبيق نفسها).
//   - الصوت: WASAPI loopback لصوت النظام + WASAPI capture للمايك، بيتحوّلوا
//     لـ48kHz/16bit/stereo ويتخلطوا (جمع مع قص).
//   - الترميز والكتابة: Media Foundation SinkWriter — H.264 للفيديو وAAC للصوت
//     في ملف mp4 واحد.
//
// ملاحظة: القرار المعماري المسجّل في التقرير: الالتقاط من الشاشة (مش حقن جوه
// المشغّل)، لأن النافذة مستثناة أصلًا من التسجيل وmedia_kit مالوش خطّاف فريمات.
#include "session_recorder.h"

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <audioclient.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <mmdeviceapi.h>

#include <atomic>
#include <chrono>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#pragma comment(lib, "mfplat.lib")
#pragma comment(lib, "mfreadwrite.lib")
#pragma comment(lib, "mfuuid.lib")
#pragma comment(lib, "ole32.lib")

namespace {

constexpr int kFps = 15;
constexpr int kAudioRate = 48000;
constexpr int kAudioChannels = 2;
constexpr int kAudioBytesPerSample = 2;
constexpr int kAudioSamplesPerFrame = kAudioRate / kFps;
constexpr UINT32 kVideoBitrate = 4000000;
constexpr UINT32 kAudioBitrate = 128000;
constexpr int kMaxWidth = 1920;

LONGLONG SecondsToHns(double s) { return static_cast<LONGLONG>(s * 10000000.0); }

// قارئ صوت WASAPI واحد (loopback أو مايك).
class WasapiReader {
 public:
  ~WasapiReader() { Close(); }

  bool Open(bool loopback) {
    HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                  __uuidof(IMMDeviceEnumerator), (void**)&enumerator_);
    if (FAILED(hr)) return false;
    hr = enumerator_->GetDefaultAudioEndpoint(loopback ? eRender : eCapture, eConsole, &device_);
    if (FAILED(hr)) return false;
    hr = device_->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr, (void**)&client_);
    if (FAILED(hr)) return false;

    WAVEFORMATEX format = {};
    format.wFormatTag = WAVE_FORMAT_PCM;
    format.nChannels = kAudioChannels;
    format.nSamplesPerSec = kAudioRate;
    format.wBitsPerSample = kAudioBytesPerSample * 8;
    format.nBlockAlign = format.nChannels * format.wBitsPerSample / 8;
    format.nAvgBytesPerSec = format.nSamplesPerSec * format.nBlockAlign;

    DWORD flags = AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY;
    if (loopback) flags |= AUDCLNT_STREAMFLAGS_LOOPBACK;
    hr = client_->Initialize(AUDCLNT_SHAREMODE_SHARED, flags, 1000000, 0, &format, nullptr);
    if (FAILED(hr)) return false;
    hr = client_->GetService(__uuidof(IAudioCaptureClient), (void**)&capture_);
    if (FAILED(hr)) return false;
    return SUCCEEDED(client_->Start());
  }

  // بيضيف العينات المتاحة لميكس [mix] (frames*channels)، وبيرجّع عدد الفريمات المقروءة.
  UINT32 Drain(std::vector<int32_t>* mix, UINT32 frames) {
    if (capture_ == nullptr) return 0;
    UINT32 total = 0;
    BYTE* data = nullptr;
    UINT32 available = 0;
    DWORD status = 0;
    while (total < frames &&
           capture_->GetNextPacketSize(&available) == S_OK && available > 0) {
      if (FAILED(capture_->GetBuffer(&data, &available, &status, nullptr, nullptr))) break;
      const bool silent = (status & AUDCLNT_BUFFERFLAGS_SILENT) != 0;
      const UINT32 take = (available > (frames - total)) ? (frames - total) : available;
      if (!silent && data != nullptr) {
        const int16_t* pcm = reinterpret_cast<const int16_t*>(data);
        const size_t count = static_cast<size_t>(take) * kAudioChannels;
        for (size_t i = 0; i < count; i++) (*mix)[i] += pcm[i];
      }
      capture_->ReleaseBuffer(available);
      total += take;
    }
    return total;
  }

  void Close() {
    if (client_ != nullptr) client_->Stop();
    if (capture_ != nullptr) { capture_->Release(); capture_ = nullptr; }
    if (client_ != nullptr) { client_->Release(); client_ = nullptr; }
    if (device_ != nullptr) { device_->Release(); device_ = nullptr; }
    if (enumerator_ != nullptr) { enumerator_->Release(); enumerator_ = nullptr; }
  }

 private:
  IMMDeviceEnumerator* enumerator_ = nullptr;
  IMMDevice* device_ = nullptr;
  IAudioClient* client_ = nullptr;
  IAudioCaptureClient* capture_ = nullptr;
};

class SessionRecorder {
 public:
  static SessionRecorder& Instance() {
    static SessionRecorder instance;
    return instance;
  }

  bool Start(const std::wstring& path, bool with_mic) {
    if (running_.load()) return false;
    MFStartup(MF_VERSION, MFSTARTUP_FULL);
    path_ = path;
    output_path_ = path;
    CoInitializeEx(nullptr, COINIT_MULTITHREADED);

    if (!OpenWriter(path)) return false;
    if (!loopback_.Open(true)) return false;
    if (with_mic) mic_.Open(false);
    start_time_ = std::chrono::steady_clock::now();
    running_ = true;
    worker_ = std::thread([this] { Loop(); });
    return true;
  }

  // بيوقف التسجيل ويرجّع المسار والمدة بالمللي.
  bool Stop(std::wstring* out_path, int* duration_ms) {
    if (!running_.exchange(false)) return false;
    if (worker_.joinable()) worker_.join();
    loopback_.Close();
    mic_.Close();
    if (writer_ != nullptr) {
      writer_->Finalize();
      writer_->Release();
      writer_ = nullptr;
    }
    MFShutdown();
    CoUninitialize();
    const auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::steady_clock::now() - start_time_);
    if (out_path != nullptr) *out_path = path_;
    if (duration_ms != nullptr) *duration_ms = static_cast<int>(elapsed.count());
    return true;
  }

  bool running() const { return running_.load(); }

 private:
  bool OpenWriter(const std::wstring& path) {
    if (FAILED(MFCreateSinkWriterFromURL(path.c_str(), nullptr, nullptr, &writer_))) return false;

    width_ = GetSystemMetrics(SM_CXVIRTUALSCREEN);
    height_ = GetSystemMetrics(SM_CYVIRTUALSCREEN);
    if (width_ <= 0 || height_ <= 0) return false;
    if (width_ > kMaxWidth) {
      height_ = height_ * kMaxWidth / width_;
      width_ = kMaxWidth;
    }
    width_ &= ~1;
    height_ &= ~1;

    // تيار الفيديو (خارج): H.264.
    ComPtr<IMFMediaType> out_video;
    if (FAILED(MFCreateMediaType(&out_video))) return false;
    out_video->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
    out_video->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_H264);
    out_video->SetUINT32(MF_MT_AVG_BITRATE, kVideoBitrate);
    out_video->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
    MFSetAttributeSize(out_video.Get(), MF_MT_FRAME_SIZE, width_, height_);
    MFSetAttributeRatio(out_video.Get(), MF_MT_FRAME_RATE, kFps, 1);
    MFSetAttributeRatio(out_video.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
    if (FAILED(writer_->AddStream(out_video.Get(), &video_stream_))) return false;

    // تيار الفيديو (داخل): RGB32.
    ComPtr<IMFMediaType> in_video;
    if (FAILED(MFCreateMediaType(&in_video))) return false;
    in_video->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
    in_video->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_RGB32);
    in_video->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
    MFSetAttributeSize(in_video.Get(), MF_MT_FRAME_SIZE, width_, height_);
    MFSetAttributeRatio(in_video.Get(), MF_MT_FRAME_RATE, kFps, 1);
    MFSetAttributeRatio(in_video.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
    if (FAILED(writer_->SetInputMediaType(video_stream_, in_video.Get(), nullptr))) return false;

    // تيار الصوت (خارج): AAC.
    ComPtr<IMFMediaType> out_audio;
    if (FAILED(MFCreateMediaType(&out_audio))) return false;
    out_audio->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
    out_audio->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_AAC);
    out_audio->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, kAudioRate);
    out_audio->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, kAudioChannels);
    out_audio->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
    out_audio->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, kAudioBitrate / 8);
    if (FAILED(writer_->AddStream(out_audio.Get(), &audio_stream_))) return false;

    ComPtr<IMFMediaType> in_audio;
    if (FAILED(MFCreateMediaType(&in_audio))) return false;
    in_audio->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
    in_audio->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
    in_audio->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, kAudioRate);
    in_audio->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, kAudioChannels);
    in_audio->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
    in_audio->SetUINT32(MF_MT_AUDIO_BLOCK_ALIGNMENT, kAudioChannels * 2);
    in_audio->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, kAudioRate * kAudioChannels * 2);
    if (FAILED(writer_->SetInputMediaType(audio_stream_, in_audio.Get(), nullptr))) return false;

    return SUCCEEDED(writer_->BeginWriting());
  }

  void Loop() {
    HDC screen = GetDC(nullptr);
    HDC mem = CreateCompatibleDC(screen);
    HBITMAP bitmap = CreateCompatibleBitmap(screen, width_, height_);
    HGDIOBJ old = SelectObject(mem, bitmap);

    BITMAPINFO info = {};
    info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    info.bmiHeader.biWidth = width_;
    info.bmiHeader.biHeight = -height_;  // top-down
    info.bmiHeader.biPlanes = 1;
    info.bmiHeader.biBitCount = 32;
    info.bmiHeader.biCompression = BI_RGB;

    std::vector<uint8_t> pixels(static_cast<size_t>(width_) * height_ * 4);
    std::vector<int32_t> mix(static_cast<size_t>(kAudioSamplesPerFrame) * kAudioChannels, 0);
    std::vector<int16_t> pcm(static_cast<size_t>(kAudioSamplesPerFrame) * kAudioChannels, 0);

    int frame = 0;
    LONGLONG audio_hns = 0;
    const auto frame_duration = SecondsToHns(1.0 / kFps);
    const auto tick = std::chrono::milliseconds(1000 / kFps);

    while (running_.load()) {
      const auto loop_start = std::chrono::steady_clock::now();

      // فيديو: BitBlt للشاشة كلها.
      if (BitBlt(mem, 0, 0, width_, height_, screen, 0, 0, SRCCOPY | CAPTUREBLT)) {
        GetDIBits(mem, bitmap, 0, height_, pixels.data(), &info, DIB_RGB_COLORS);
        WriteVideo(pixels.data(), static_cast<LONGLONG>(frame) * frame_duration, frame_duration);
        frame++;
      }

      // صوت: خلط loopback + مايك لدفعة واحدة بحجم فريم الفيديو.
      std::fill(mix.begin(), mix.end(), 0);
      loopback_.Drain(&mix, kAudioSamplesPerFrame);
      mic_.Drain(&mix, kAudioSamplesPerFrame);
      for (size_t i = 0; i < mix.size(); i++) {
        int32_t v = mix[i];
        if (v > 32767) v = 32767;
        if (v < -32768) v = -32768;
        pcm[i] = static_cast<int16_t>(v);
      }
      const LONGLONG audio_duration = SecondsToHns(
          static_cast<double>(kAudioSamplesPerFrame) / kAudioRate);
      WriteAudio(pcm.data(), audio_hns, audio_duration);
      audio_hns += audio_duration;

      const auto spent = std::chrono::steady_clock::now() - loop_start;
      if (spent < tick) std::this_thread::sleep_for(tick - spent);
    }

    SelectObject(mem, old);
    DeleteObject(bitmap);
    DeleteDC(mem);
    ReleaseDC(nullptr, screen);
  }

  void WriteVideo(const uint8_t* data, LONGLONG time, LONGLONG duration) {
    const DWORD size = static_cast<DWORD>(width_) * height_ * 4;
    ComPtr<IMFMediaBuffer> buffer;
    if (FAILED(MFCreateMemoryBuffer(size, &buffer))) return;
    BYTE* dst = nullptr;
    if (FAILED(buffer->Lock(&dst, nullptr, nullptr))) return;
    memcpy(dst, data, size);
    buffer->Unlock();
    buffer->SetCurrentLength(size);

    ComPtr<IMFSample> sample;
    if (FAILED(MFCreateSample(&sample))) return;
    sample->AddBuffer(buffer.Get());
    sample->SetSampleTime(time);
    sample->SetSampleDuration(duration);
    writer_->WriteSample(video_stream_, sample.Get());
  }

  void WriteAudio(const int16_t* data, LONGLONG time, LONGLONG duration) {
    const DWORD size = static_cast<DWORD>(kAudioSamplesPerFrame) * kAudioChannels * 2;
    ComPtr<IMFMediaBuffer> buffer;
    if (FAILED(MFCreateMemoryBuffer(size, &buffer))) return;
    BYTE* dst = nullptr;
    if (FAILED(buffer->Lock(&dst, nullptr, nullptr))) return;
    memcpy(dst, data, size);
    buffer->Unlock();
    buffer->SetCurrentLength(size);

    ComPtr<IMFSample> sample;
    if (FAILED(MFCreateSample(&sample))) return;
    sample->AddBuffer(buffer.Get());
    sample->SetSampleTime(time);
    sample->SetSampleDuration(duration);
    writer_->WriteSample(audio_stream_, sample.Get());
  }

  template <class T>
  class ComPtr {
   public:
    ComPtr() = default;
    ~ComPtr() { if (p_ != nullptr) p_->Release(); }
    T** operator&() { return &p_; }
    T* Get() const { return p_; }
    T* operator->() const { return p_; }
    explicit operator bool() const { return p_ != nullptr; }
    ComPtr(const ComPtr&) = delete;
    ComPtr& operator=(const ComPtr&) = delete;
   private:
    T* p_ = nullptr;
  };

  IMFSinkWriter* writer_ = nullptr;
  DWORD video_stream_ = 0;
  DWORD audio_stream_ = 0;
  int width_ = 0;
  int height_ = 0;
  std::wstring path_;
  std::wstring output_path_;
  WasapiReader loopback_;
  WasapiReader mic_;
  std::thread worker_;
  std::atomic<bool> running_{false};
  std::chrono::steady_clock::time_point start_time_;
};

std::wstring Utf8ToWide(const std::string& s) {
  if (s.empty()) return std::wstring();
  const int len = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, nullptr, 0);
  std::wstring out(static_cast<size_t>(len), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, &out[0], len);
  if (!out.empty() && out.back() == L'\0') out.pop_back();
  return out;
}

}  // namespace

bool SessionRecorderPipelineAvailable() { return true; }

void RegisterSessionRecorderChannel(flutter::FlutterEngine* engine, HWND hwnd) {
  if (engine == nullptr) return;
  static std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel;
  channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      engine->messenger(), "fahemt/session_recorder",
      &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() == "pipeline") {
          flutter::EncodableMap info;
          info[flutter::EncodableValue("available")] =
              flutter::EncodableValue(SessionRecorderPipelineAvailable());
          info[flutter::EncodableValue("capture")] = flutter::EncodableValue("gdi-screen");
          info[flutter::EncodableValue("audio")] = flutter::EncodableValue("wasapi-loopback+mic");
          result->Success(flutter::EncodableValue(info));
          return;
        }
        if (call.method_name() == "start") {
          std::string path;
          bool mic = true;
          const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
          if (args != nullptr) {
            auto it = args->find(flutter::EncodableValue("outputPath"));
            if (it != args->end()) {
              if (const auto* s = std::get_if<std::string>(&it->second)) path = *s;
            }
            auto mic_it = args->find(flutter::EncodableValue("withMicrophone"));
            if (mic_it != args->end()) {
              if (const auto* b = std::get_if<bool>(&mic_it->second)) mic = *b;
            }
          }
          if (path.empty()) {
            result->Success(flutter::EncodableValue(false));
            return;
          }
          const bool ok = SessionRecorder::Instance().Start(Utf8ToWide(path), mic);
          result->Success(flutter::EncodableValue(ok));
          return;
        }
        if (call.method_name() == "stop") {
          std::wstring path;
          int duration = 0;
          if (!SessionRecorder::Instance().Stop(&path, &duration)) {
            result->Success(flutter::EncodableValue());
            return;
          }
          std::string utf8;
          const int len = WideCharToMultiByte(CP_UTF8, 0, path.c_str(), -1, nullptr, 0, nullptr, nullptr);
          if (len > 1) {
            utf8.resize(static_cast<size_t>(len - 1));
            WideCharToMultiByte(CP_UTF8, 0, path.c_str(), -1, &utf8[0], len, nullptr, nullptr);
          }
          flutter::EncodableMap out;
          out[flutter::EncodableValue("path")] = flutter::EncodableValue(utf8);
          out[flutter::EncodableValue("durationMs")] = flutter::EncodableValue(duration);
          result->Success(flutter::EncodableValue(out));
          return;
        }
        result->NotImplemented();
      });
}
