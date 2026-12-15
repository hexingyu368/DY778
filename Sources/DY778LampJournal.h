#import <Foundation/Foundation.h>

FOUNDATION_EXPORT void DY778LampReserve(NSString *account,NSString *anchor,NSString *day,NSInteger type,
                                        void (^reply)(NSInteger result, dispatch_block_t undoUnsent));
