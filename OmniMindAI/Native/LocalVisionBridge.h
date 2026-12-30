#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
/// Same llama framework as LLM.swift; no second copy of model weights is kept.
@interface OmniLocalVisionBridge : NSObject
+ (uint64_t)memoryFootprint NS_SWIFT_NAME(footprint());
+ (uint64_t)memoryResident NS_SWIFT_NAME(resident());
+ (uint64_t)memoryAvailable NS_SWIFT_NAME(availableBytes());
+ (BOOL)isAvailable NS_SWIFT_NAME(available());
+ (NSString *)runWithModel:(NSString *)model projector:(NSString *)projector image:(NSData *)image prompt:(NSString *)prompt economy:(BOOL)economy metrics:(void (^)(double, double, int32_t, double))metrics update:(BOOL (^)(NSString *))update cancelled:(BOOL (^)(void))cancelled NS_SWIFT_NAME(run(model:projector:image:prompt:economy:metrics:update:cancelled:));
@end
NS_ASSUME_NONNULL_END
