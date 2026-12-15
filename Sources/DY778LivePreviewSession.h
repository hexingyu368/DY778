// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT BOOL DY778PreviewVerificationFailure(id value);

@protocol DY778PreviewHostNode <NSObject>
- (id<DY778PreviewHostNode>)dy778_previewParent;
- (id<DY778PreviewHostNode>)dy778_previewContent;
- (BOOL)dy778_previewIsCard;
- (BOOL)dy778_previewIsCell;
- (BOOL)dy778_previewIsScroll;
- (BOOL)dy778_previewIsVisible;
- (id)dy778_previewMount;
- (void)dy778_setPreviewMount:(id)mount;
@end
FOUNDATION_EXPORT id<DY778PreviewHostNode> DY778PreviewCanonicalHost(id<DY778PreviewHostNode> node);
FOUNDATION_EXPORT BOOL DY778PreviewNodeVisibleInHost(id<DY778PreviewHostNode> node, id<DY778PreviewHostNode> host);

@protocol DY778PreviewMount <NSObject>
- (id<DY778PreviewHostNode>)previewHost;
- (void)retirePreviewMount;
@end
@interface DY778PreviewMountRegistry : NSObject {
    NSHashTable *_mounts;
}
- (id<DY778PreviewMount>)mountForNode:(id<DY778PreviewHostNode>)node;
- (void)attachMount:(id<DY778PreviewMount>)mount;
- (BOOL)ownsMount:(id<DY778PreviewMount>)mount;
- (NSArray *)allMounts;
@end

@interface DY778PreviewRoomSession : NSObject {
    NSString *_roomID;
    NSNumber *_viewerCount, *_lastModelCount;
    double _roomStart, _nextRequestAt;
    NSUInteger _generation, _failures;
    BOOL _requestInFlight, _requestsSuspended;
}
@property(nonatomic, copy, readonly) NSString *roomID;
@property(nonatomic, strong, readonly) NSNumber *viewerCount;
@property(nonatomic, readonly) double roomStart;
@property(nonatomic, readonly) NSUInteger generation;
@property(nonatomic, readonly) BOOL requestInFlight;
@property(nonatomic, readonly) BOOL requestsSuspended;
- (void)suspendRequestsForVerificationAt:(double)now;
- (BOOL)bindRoomID:(NSString *)roomID;
- (void)invalidateRequest;
- (void)observeModelCount:(NSNumber *)count start:(double)start;
- (NSUInteger)beginRequestAt:(double)now interval:(double)interval;
- (BOOL)finishRequest:(NSUInteger)generation roomID:(NSString *)roomID
               count:(NSNumber *)count start:(double)start at:(double)now;
@end
