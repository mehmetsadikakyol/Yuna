#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

void YunaUnityReady(void) {
    // Unity sahne hazır → iOS tarafına haber ver
    [[NSNotificationCenter defaultCenter] postNotificationName:@"YunaUnityReady" object:nil];
}

#ifdef __cplusplus
}
#endif