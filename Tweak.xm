#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>

@interface MPAVController : NSObject
- (BOOL)isPlaying;
- (void)play;
- (void)pause;
@end

static BOOL gKeepAlive = NO;
static UIBackgroundTaskIdentifier gBGTask = UIBackgroundTaskInvalid;

static void VBActivate(void) {
    @try {
        AVAudioSession *s = [AVAudioSession sharedInstance];
        [s setCategory:AVAudioSessionCategoryPlayback error:nil];
        [s setActive:YES withOptions:0 error:nil];
        [s setActive:YES error:nil];
    } @catch (__unused id e) {}
}

static void VBStartBG(void) {
    @try {
        if (gBGTask != UIBackgroundTaskInvalid) return;
        UIApplication *app = [UIApplication sharedApplication];
        if (!app) return;
        gBGTask = [app beginBackgroundTaskWithExpirationHandler:^{
            gBGTask = UIBackgroundTaskInvalid;
        }];
    } @catch (__unused id e) { gBGTask = UIBackgroundTaskInvalid; }
}

static void VBEndBG(void) {
    @try {
        if (gBGTask == UIBackgroundTaskInvalid) return;
        UIApplication *app = [UIApplication sharedApplication];
        if (app) [app endBackgroundTask:gBGTask];
    } @catch (__unused id e) {}
    gBGTask = UIBackgroundTaskInvalid;
}

static BOOL VBActive(void) {
    UIApplication *app = [UIApplication sharedApplication];
    return (app && app.applicationState == UIApplicationStateActive);
}

static void VBTryPlay(MPAVController *c) {
    if (!c) return;
    @try {
        VBActivate();
        [c play];
    } @catch (__unused id e) {}
}

static void VBLoopPlay(MPAVController *c) {
    if (!gKeepAlive || !c || VBActive()) return;
    VBActivate();
    VBTryPlay(c);
    for (int i = 1; i <= 12; i++) {
        double d = (double)i * 1.5;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(d * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!gKeepAlive || VBActive()) return;
            VBActivate();
            VBTryPlay(c);
        });
    }
}

%hook NSBundle
- (id)objectForInfoDictionaryKey:(NSString *)key {
    if ([key isEqualToString:@"UIBackgroundModes"]) {
        NSArray *m = [%orig isKindOfClass:[NSArray class]] ? %orig : @[];
        if ([m containsObject:@"audio"]) return m;
        NSMutableArray *mm = [m mutableCopy] ?: [NSMutableArray array];
        [mm addObject:@"audio"];
        return mm;
    }
    return %orig;
}
%end

%hook MPAVController

- (void)play {
    %orig;
    if (!VBActive()) {
        gKeepAlive = YES;
        VBActivate();
        VBStartBG();
    }
}

- (void)pause {
    if (!VBActive() && gKeepAlive) {
        /* user didn't pause in foreground, system did -> try to resume */
        VBStartBG();
        VBTryPlay(self);
        VBLoopPlay(self);
        return; /* swallow pause */
    }
    if (VBActive()) {
        gKeepAlive = NO;
        VBEndBG();
    }
    %orig;
}

- (void)_pausePlaybackIfNecessary {
    if (gKeepAlive && !VBActive()) {
        VBStartBG();
        VBTryPlay(self);
        VBLoopPlay(self);
        return;
    }
    %orig;
}

- (void)_pausePlaybackIfNecessaryIgnoringVideoLayerAttachment:(BOOL)arg1 {
    if (gKeepAlive && !VBActive()) {
        VBStartBG();
        VBTryPlay(self);
        VBLoopPlay(self);
        return;
    }
    %orig;
}

- (void)_applicationWillResignActiveNotification:(id)note {
    @try {
        if ([self isPlaying]) {
            gKeepAlive = YES;
            VBActivate();
            VBStartBG();
        }
    } @catch (__unused id e) {}
    %orig;
    if (gKeepAlive) VBLoopPlay(self);
}

- (void)_applicationDidEnterBackgroundNotification:(id)note {
    @try {
        if ([self isPlaying]) {
            gKeepAlive = YES;
            VBActivate();
            VBStartBG();
        }
    } @catch (__unused id e) {}
    %orig;
    if (gKeepAlive) VBLoopPlay(self);
}

- (void)_itemPlaybackDidEndNotification:(id)note {
    gKeepAlive = NO;
    VBEndBG();
    %orig;
}

%end

%ctor {
    @autoreleasepool {
        VBActivate();
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
            object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *n) {
            gKeepAlive = NO;
            VBEndBG();
        }];
    }
}
