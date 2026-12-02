#import <Foundation/Foundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>

NS_ASSUME_NONNULL_BEGIN
@interface NDIBridge : NSObject
@property (class, nonatomic, readonly) BOOL sdkAvailable;
- (nullable NSString *)startWithName:(NSString *)name NS_SWIFT_NAME(start(name:));
- (BOOL)sendPixelBuffer:(CVPixelBufferRef)pixelBuffer
     presentationTime:(CMTime)presentationTime
      framesPerSecond:(int32_t)framesPerSecond
    NS_SWIFT_NAME(send(pixelBuffer:presentationTime:framesPerSecond:));
- (BOOL)sendAudioSampleBuffer:(CMSampleBufferRef)sampleBuffer NS_SWIFT_NAME(sendAudio(_:));
- (int32_t)connectionCount;
- (void)stop;
@end
NS_ASSUME_NONNULL_END
