#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>

@interface MPAVController : NSObject
- (BOOL)isPlaying;
- (void)play;
@end

static BOOL gKeepPlayingInBackground = NO;
static UIBackgroundTaskIdentifier gBGTask = UIBackgroundTaskInvalid;

static void VBActivateAudioSession(void) {
    @try {
        AVAudioSession *session = [AVAudioSession sharedInstance];
        [session setCategory:AVAudioSessionCategoryPlayback error:nil];
        [session setActive:YES error:nil];
    } @catch (__unused id e) {}
}

static void VBBeginBackgroundTask(void) {
    @try {
        if (gBGTask != UIBackgroundTaskInvalid) return;
        UIApplication *app = [UIApplication sharedApplication];
        if (!app) return;
        gBGTask = [app beginBackgroundTaskWithExpirationHandler:^{
            gBGTask = UIBackgroundTaskInvalid;
        }];
    } @catch (__unused id e) {
        gBGTask = UIBackgroundTaskInvalid;
    }
}

static void VBEndBackgroundTask(void) {
    @try {
        if (gBGTask == UIBackgroundTaskInvalid) return;
        UIApplication *app = [UIApplication sharedApplication];
        if (app) [app endBackgroundTask:gBGTask];
    } @catch (__unused id e) {}
    gBGTask = UIBackgroundTaskInvalid;
}

static void VBResumeIfNeeded(MPAVController *controller) {
    if (!gKeepPlayingInBackground || !controller) return;
    @try {
        if (![controller isPlaying]) {
            [controller play];
        }
    } @catch (__unused id e) {}
}

/* Make sure Videos declares audio background mode at runtime. */
%hook NSBundle

- (id)objectForInfoDictionaryKey:(NSString *)key {
    if ([key isEqualToString:@"UIBackgroundModes"]) {
        id value = %orig;
        NSArray *modes = [value isKindOfClass:[NSArray class]] ? (NSArray *)value : @[];
        if (![modes containsObject:@"audio"]) {
            NSMutableArray *newModes = [modes mutableCopy] ?: [NSMutableArray array];
            [newModes addObject:@"audio"];
            return newModes;
        }
        return value;
    }
    return %orig;
}

%end

%hook MPAVController

/* These are the automatic pauses iOS triggers on background / screen lock. */
- (void)_pausePlaybackIfNecessary {
    if (gKeepPlayingInBackground) return;
    %orig;
}

- (void)_pausePlaybackIfNecessaryIgnoringVideoLayerAttachment:(BOOL)arg1 {
    if (gKeepPlayingInBackground) return;
    %orig;
}

- (void)_applicationDidEnterBackgroundNotification:(id)notification {
    BOOL playing = NO;
    @try { playing = [self isPlaying]; } @catch (__unused id e) { playing = NO; }

    if (playing) {
        gKeepPlayingInBackground = YES;
        VBActivateAudioSession();
        VBBeginBackgroundTask();
    }

    %orig;

    if (gKeepPlayingInBackground) {
        VBActivateAudioSession();
        /* Screen lock can pause a moment later; retry a few times. */
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            VBResumeIfNeeded(self);
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            VBResumeIfNeeded(self);
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            VBResumeIfNeeded(self);
        });
    }
}

- (void)play {
    %orig;
    @try {
        if ([self isPlaying]) {
            VBActivateAudioSession();
        }
    } @catch (__unused id e) {}
}

/* Real pause/end: stop keeping alive so we don't fight the user. */
- (void)pause {
    UIApplication *app = [UIApplication sharedApplication];
    BOOL active = (app && app.applicationState == UIApplicationStateActive);
    if (gKeepPlayingInBackground && !active) {
        /* System/background pause while keeping audio alive: ignore and resume. */
        VBResumeIfNeeded(self);
        return;
    }
    if (active) {
        gKeepPlayingInBackground = NO;
        VBEndBackgroundTask();
    }
    %orig;
}

- (void)_itemPlaybackDidEndNotification:(id)notification {
    gKeepPlayingInBackground = NO;
    VBEndBackgroundTask();
    %orig;
}

%end

%ctor {
    @autoreleasepool {
        VBActivateAudioSession();

        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(__unused NSNotification *note) {
            gKeepPlayingInBackground = NO;
            VBEndBackgroundTask();
        }];
    }
}
