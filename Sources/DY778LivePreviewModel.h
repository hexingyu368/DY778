// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT id DY778PreviewValueForKey(id object, NSString *key);
FOUNDATION_EXPORT NSNumber *DY778PreviewOnlineCount(id value);
FOUNDATION_EXPORT NSString *DY778PreviewRoomID(id room);
FOUNDATION_EXPORT NSArray *DY778PreviewPreviewRooms(id owner, id statusLabel, NSString *__autoreleasing *currentRoomID);
FOUNDATION_EXPORT NSNumber *DY778PreviewViewerCount(NSArray *rooms);
FOUNDATION_EXPORT NSNumber *DY778PreviewNetworkViewerCount(id object, NSString *roomID);
FOUNDATION_EXPORT double DY778PreviewNetworkRoomStart(id object, NSString *roomID, double now);
FOUNDATION_EXPORT NSArray *DY778PreviewRoomsForSources(NSArray *owners, id statusLabel, NSString *__autoreleasing *currentRoomID);
