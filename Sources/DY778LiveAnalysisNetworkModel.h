// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

NSError *DY778LAResponseError(id response);

NSDictionary *DY778LANormalizeResponse(id response, NSString *route, NSString *expectedRoom, BOOL authenticated);
BOOL DY778LAWebSocketHost(NSString *host);
NSURL *DY778LAWebSocketEndpoint(NSString *server);

NSDictionary *DY778LADecodeIMResponse(NSData *input, BOOL webSocket);
