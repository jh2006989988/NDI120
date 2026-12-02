#import "NDIBridge.h"
#import <TargetConditionals.h>
#import <AudioToolbox/AudioToolbox.h>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

#if !TARGET_OS_SIMULATOR && __has_include(<Processing.NDI.Lib.h>)
#include <Processing.NDI.Lib.h>
#define HAS_NDI 1
#else
#define HAS_NDI 0
#endif

@implementation NDIBridge {
#if HAS_NDI
    NDIlib_send_instance_t _sender;
    std::vector<float> _planarAudio;
    int64_t _sequence;
#endif
}

+ (BOOL)sdkAvailable { return HAS_NDI; }

- (nullable NSString *)startWithName:(NSString *)name {
#if HAS_NDI
    [self stop];
    static std::once_flag initialization;
    static bool ready = false;
    std::call_once(initialization, [] { ready = NDIlib_initialize(); });
    if (!ready) return @"NDI SDK 初始化失败。请检查 iOS SDK 与设备架构。";
    NDIlib_send_create_t settings = {};
    settings.p_ndi_name = name.UTF8String;
    // Capture timestamps pace the input; the SDK must not block to invent a clock.
    settings.clock_video = false;
    settings.clock_audio = false;
    _sender = NDIlib_send_create(&settings);
    _sequence = 0;
    if (!_sender) return @"NDI 发送器创建失败。请检查 SDK 和局域网权限。";
    return nil;
#else
    return @"此构建没有可用的 iOS NDI SDK。模拟器仅用于界面预览；设备版本请先导入官方 iOS 静态库。";
#endif
}

- (BOOL)sendPixelBuffer:(CVPixelBufferRef)buffer
     presentationTime:(CMTime)pts framesPerSecond:(int32_t)fps {
#if HAS_NDI
    if (!_sender || CVPixelBufferGetPixelFormatType(buffer) != kCVPixelFormatType_32BGRA) return NO;
    const auto status = CVPixelBufferLockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly);
    if (status != kCVReturnSuccess) return NO;
    const int width = (int)CVPixelBufferGetWidth(buffer);
    const int height = (int)CVPixelBufferGetHeight(buffer);
    const double seconds = CMTimeGetSeconds(pts);
    if (!std::isfinite(seconds) || width % 2 || fps <= 0) {
        CVPixelBufferUnlockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly);
        return NO;
    }
    NDIlib_video_frame_v2_t frame = {};
    frame.xres = width;
    frame.yres = height;
    // Screen output is opaque SDR. BGRX avoids unnecessary alpha compression.
    frame.FourCC = NDIlib_FourCC_type_BGRX;
    frame.frame_rate_N = fps;
    frame.frame_rate_D = 1;
    frame.picture_aspect_ratio = (float)width / (float)height;
    frame.frame_format_type = NDIlib_frame_format_type_progressive;
    frame.timecode = CMTimeConvertScale(pts, 10000000, kCMTimeRoundingMethod_Default).value;
    frame.p_data = (uint8_t *)CVPixelBufferGetBaseAddress(buffer);
    frame.line_stride_in_bytes = (int)CVPixelBufferGetBytesPerRow(buffer);
    const std::string metadata = "<ndi120 sequence=\"" + std::to_string(++_sequence)
        + "\" pts100ns=\"" + std::to_string(frame.timecode) + "\"/>";
    frame.p_metadata = metadata.c_str();
    // Synchronous API: buffer and metadata are valid until this call returns.
    NDIlib_send_send_video_v2(_sender, &frame);
    CVPixelBufferUnlockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly);
    return YES;
#else
    return NO;
#endif
}

- (BOOL)sendAudioSampleBuffer:(CMSampleBufferRef)sample {
#if HAS_NDI
    if (!_sender) return NO;
    const auto description = CMSampleBufferGetFormatDescription(sample);
    if (!description) return NO;
    const auto asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description);
    if (!asbd || asbd->mFormatID != kAudioFormatLinearPCM
        || asbd->mChannelsPerFrame < 1 || asbd->mChannelsPerFrame > 8
        || asbd->mSampleRate < 8000 || asbd->mSampleRate > 192000
        || (asbd->mFormatFlags & kAudioFormatFlagIsBigEndian)) return NO;
    const int channels = (int)asbd->mChannelsPerFrame;
    const int samples = (int)CMSampleBufferGetNumSamples(sample);
    if (samples < 1 || samples > 32768) return NO;
    const bool isFloat = asbd->mFormatFlags & kAudioFormatFlagIsFloat;
    const bool isSigned = asbd->mFormatFlags & kAudioFormatFlagIsSignedInteger;
    if (!((isFloat && asbd->mBitsPerChannel == 32)
          || (isSigned && (asbd->mBitsPerChannel == 16 || asbd->mBitsPerChannel == 32)))) return NO;
    size_t required = 0;
    OSStatus status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
        sample, &required, nullptr, 0, nullptr, nullptr, 0, nullptr);
    if (required < sizeof(AudioBufferList)) return NO;
    std::vector<uint8_t> storage(required);
    auto list = reinterpret_cast<AudioBufferList *>(storage.data());
    CMBlockBufferRef retained = nullptr;
    status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
        sample, nullptr, list, required, kCFAllocatorDefault, kCFAllocatorDefault,
        kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment, &retained);
    if (status != noErr) { if (retained) CFRelease(retained); return NO; }
    const bool planar = asbd->mFormatFlags & kAudioFormatFlagIsNonInterleaved;
    const int bytes = (int)asbd->mBitsPerChannel / 8;
    const int expectedBuffers = planar ? channels : 1;
    if (list->mNumberBuffers != expectedBuffers) { if (retained) CFRelease(retained); return NO; }
    _planarAudio.resize((size_t)channels * samples);
    for (int c = 0; c < channels; ++c) {
        const AudioBuffer &b = list->mBuffers[planar ? c : 0];
        const size_t needed = (size_t)samples * bytes * (planar ? 1 : channels);
        if (!b.mData || b.mDataByteSize < needed) { if (retained) CFRelease(retained); return NO; }
        for (int s = 0; s < samples; ++s) {
            const size_t offset = ((size_t)s * (planar ? 1 : channels) + (planar ? 0 : c)) * bytes;
            const uint8_t *p = (const uint8_t *)b.mData + offset;
            float value = 0;
            if (isFloat) std::memcpy(&value, p, 4);
            else if (bytes == 2) { int16_t v; std::memcpy(&v, p, 2); value = v / 32768.0f; }
            else { int32_t v; std::memcpy(&v, p, 4); value = (float)(v / 2147483648.0); }
            _planarAudio[(size_t)c * samples + s] = value;
        }
    }
    if (retained) CFRelease(retained);
    NDIlib_audio_frame_v3_t frame = {};
    frame.sample_rate = (int)asbd->mSampleRate;
    frame.no_channels = channels;
    frame.no_samples = samples;
    frame.FourCC = NDIlib_FourCC_audio_type_FLTP;
    frame.p_data = reinterpret_cast<uint8_t *>(_planarAudio.data());
    frame.channel_stride_in_bytes = samples * sizeof(float);
    frame.timecode = CMTimeConvertScale(CMSampleBufferGetPresentationTimeStamp(sample),
        10000000, kCMTimeRoundingMethod_Default).value;
    NDIlib_send_send_audio_v3(_sender, &frame);
    return YES;
#else
    return NO;
#endif
}

- (int32_t)connectionCount {
#if HAS_NDI
    return _sender ? NDIlib_send_get_no_connections(_sender, 0) : 0;
#else
    return 0;
#endif
}

- (void)stop {
#if HAS_NDI
    if (_sender) { NDIlib_send_destroy(_sender); _sender = nullptr; }
    _planarAudio.clear();
#endif
}

- (void)dealloc { [self stop]; }
@end
