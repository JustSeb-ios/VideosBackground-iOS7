#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>

@interface MPAVController : NSObject
- (BOOL)isPlaying;
- (void)play;
- (void)pause;
@end

static BOOL gKeepPlayingInBackground = NO;
static BOOL gWasPlaying = NO;
static UIBackgroundTaskIdentifier gBGTask = UIBackgroundTaskInvalid;

static void VBActivateAudioSession(void) {
    @try {
        AVAudioSession *session = [AVAudioSession sharedInstance];
        [session setCategory:AVAudioSessionCategoryPlayback error:nil];
        [session setActive:YES withOptions:0 error:nil];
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

static BOOL VBAppIsActive(void) {
    UIApplication *app = [UIApplication sharedApplication];
    return (app && app.applicationState == UIApplicationStateActive);
}

static void VBResumeIfNeeded(__unsafe_unretained MPAVController *controller) {
    if (!gKeepPlayingInBackground || !controller) return;
    if (VBAppIsActive()) return;
    @try {
        VBActivateAudioSession();
        if (![controller isPlaying]) {
            [controller play];
        }
    } @catch (__unused id e) {}
}

static void VBScheduleResume(__unsafe_unretained MPAVController *controller) {
    if (!controller) return;
    double delays[] = {0.1, 0.35, 0.8, 1.5, 3.0, 5.0};
    for (int i = 0; i < 6; i++) {
        double d = delays[i];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(d * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            VBResumeIfNeeded(controller);
        });
    }
}

/* Make sure Videos declares audio background mode at runtime. */
static id VBInjectAudioBackgroundMode(id value) {
    NSArray *modes = [value isKindOfClass:[NSArray class]] ? (NSArray *)value : @[];
    if ([modes containsObject:@"audio"]) return value ?: modes;
    NSMutableArray *newModes = [modes mutableCopy] ?: [NSMutableArray array];
    [newModes addObject:@"audio"];
    return newModes;
}

%hook NSBundle

- (id)objectForInfoDictionaryKey:(NSString *)key {
    if ([key isEqualToString:@"UIBackgroundModes"]) {
        return VBInjectAudioBackgroundMode(%orig);
    }
    return %orig;
}

- (NSDictionary *)infoDictionary {
    NSDictionary *dict = %orig;
    if (![dict isKindOfClass:[NSDictionary class]]) return dict;
    id modes = dict[@"UIBackgroundModes"];
    id newModes = VBInjectAudioBackgroundMode(modes);
    if (newModes == modes) return dict;
    NSMutableDictionary *newDict = [dict mutableCopy];
    newDict[@"UIBackgroundModes"] = newModes;
    return newDict;
}

%end

%hook MPAVController

/* Automatic pauses triggered by background / screen lock. */
- (void)_pausePlaybackIfNecessary {
    if (gKeepPlayingInBackground && !VBAppIsActive()) return;
    %orig;
}

- (void)_pausePlaybackIfNecessaryIgnoringVideoLayerAttachment:(BOOL)arg1 {
    if (gKeepPlayingInBackground && !VBAppIsActive()) return;
    %orig;
}

- (void)_applicationDidEnterBackgroundNotification:(id)notification {
    BOOL playing = NO;
    @try { playing = [self isPlaying]; } @catch (__unused id e) { playing = gWasPlaying; }

    if (playing || gWasPlaying) {
        gKeepPlayingInBackground = YES;
        VBActivateAudioSession();
        VBBeginBackgroundTask();
    }

    %orig;

    if (gKeepPlayingInBackground) {
        VBActivateAudioSession();
        VBBeginBackgroundTask();
        VBResumeIfNeeded(self);
        VBScheduleResume(self);
    }
}

- (void)_applicationWillResignActiveNotification:(id)notification {
    BOOL playing = NO;
    @try { playing = [self isPlaying]; } @catch (__unused id e) { playing = gWasPlaying; }
    if (playing || gWasPlaying) {
        gKeepPlayingInBackground = YES;
        VBActivateAudioSession();
        VBBeginBackgroundTask();
    }
    %orig;
}

- (void)play {
    %orig;
    @try {
        if ([self isPlaying]) {
            gWasPlaying = YES;
            VBActivateAudioSession();
            if (!VBAppIsActive()) {
                gKeepPlayingInBackground = YES;
                VBBeginBackgroundTask();
            }
        }
    } @catch (__unused id e) {}
}

/* If user pauses while app is active, respect it. */
- (void)pause {
    UIApplication *app = [UIApplication sharedApplication];
    BOOL active = (app && app.applicationState == UIApplicationStateActive);
    if (active) {
        gKeepPlayingInBackground = NO;
        gWasPlaying = NO;
        VBEndBackgroundTask();
        %orig;
        return;
    }

    /* In background/lock screen: block pause while we're trying to keep audio alive. */
    if (gKeepPlayingInBackground) {
        VBResumeIfNeeded(self);
        VBScheduleResume(self);
        return;
    }

    %orig;
}

- (void)_itemPlaybackDidEndNotification:(id)notification {
    gKeepPlayingInBackground = NO;
    gWasPlaying = NO;
    VBEndBackgroundTask();
    %orig;
}

- (void)_itemFailedToPlayToEndNotification:(id)notification {
    gKeepPlayingInBackground = NO;
    gWasPlaying = NO;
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
            gWasPlaying = NO;
            VBEndBackgroundTask();
        }];
    }
}
