#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
/// Same llama framework as LLM.swift; no second copy of model weights is kept.
@interface OmniLocalVisionBridge : NSObject
+ (BOOL)isAvailable NS_SWIFT_NAME(available());
+ (NSString *)runWithModel:(NSString *)model projector:(NSString *)projector image:(NSData *)image prompt:(NSString *)prompt update:(BOOL (^)(NSString *))update cancelled:(BOOL (^)(void))cancelled NS_SWIFT_NAME(run(model:projector:image:prompt:update:cancelled:));
@end
NS_ASSUME_NONNULL_END
