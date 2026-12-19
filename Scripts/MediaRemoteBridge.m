#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <dlfcn.h>
#import <stdio.h>
#import <stdlib.h>

typedef void (*MRGetNowPlayingInfoFn)(dispatch_queue_t, void (^)(CFDictionaryRef));
typedef void (*MRGetIsPlayingFn)(dispatch_queue_t, void (^)(Boolean));
typedef void (*MRGetClientFn)(dispatch_queue_t, void (^)(id));
typedef void (*MRRegisterNotifFn)(dispatch_queue_t);
typedef Boolean (*MRSendCommandFn)(uint32_t, CFDictionaryRef);
typedef void (*MRSetElapsedFn)(double);
typedef CFStringRef (*MRClientGetBundleIDFn)(id);
typedef int32_t (*MRClientGetPIDFn)(id);

static void *gMRHandle = NULL;
static MRGetNowPlayingInfoFn gGetInfo = NULL;
static MRGetIsPlayingFn gGetIsPlaying = NULL;
static MRGetClientFn gGetClient = NULL;
static MRRegisterNotifFn gRegisterNotif = NULL;
static MRSendCommandFn gSendCommand = NULL;
static MRSetElapsedFn gSetElapsed = NULL;
static MRClientGetBundleIDFn gClientBundleID = NULL;
static MRClientGetPIDFn gClientPID = NULL;

static BOOL load_mediaremote(void) {
    if (gMRHandle) return YES;
    gMRHandle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    if (!gMRHandle) return NO;
    gGetInfo = (MRGetNowPlayingInfoFn)dlsym(gMRHandle, "MRMediaRemoteGetNowPlayingInfo");
    gGetIsPlaying = (MRGetIsPlayingFn)dlsym(gMRHandle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    gGetClient = (MRGetClientFn)dlsym(gMRHandle, "MRMediaRemoteGetNowPlayingClient");
    gRegisterNotif = (MRRegisterNotifFn)dlsym(gMRHandle, "MRMediaRemoteRegisterForNowPlayingNotifications");
    gSendCommand = (MRSendCommandFn)dlsym(gMRHandle, "MRMediaRemoteSendCommand");
    gSetElapsed = (MRSetElapsedFn)dlsym(gMRHandle, "MRMediaRemoteSetElapsedTime");
    gClientBundleID = (MRClientGetBundleIDFn)dlsym(gMRHandle, "MRNowPlayingClientGetBundleIdentifier");
    gClientPID = (MRClientGetPIDFn)dlsym(gMRHandle, "MRNowPlayingClientGetProcessIdentifier");
    return (gGetInfo != NULL);
}

static NSDictionary *build_payload(NSDictionary *info, BOOL isPlaying, NSString *bundleID, int32_t pid) {
    if (!info || info.count == 0) return nil;
    NSString *title = info[@"kMRMediaRemoteNowPlayingInfoTitle"];
    if (![title isKindOfClass:[NSString class]] || title.length == 0) return nil;

    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    out[@"title"] = title;

    NSString *artist = info[@"kMRMediaRemoteNowPlayingInfoArtist"];
    if ([artist isKindOfClass:[NSString class]]) out[@"artist"] = artist;

    NSString *album = info[@"kMRMediaRemoteNowPlayingInfoAlbum"];
    if ([album isKindOfClass:[NSString class]]) out[@"album"] = album;

    if (bundleID.length > 0) out[@"bundleIdentifier"] = bundleID;
    if (pid > 0) out[@"processIdentifier"] = @(pid);

    NSNumber *rate = info[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"];
    double rateVal = [rate isKindOfClass:[NSNumber class]] ? [rate doubleValue] : (isPlaying ? 1.0 : 0.0);
    BOOL effectivePlaying = isPlaying || (rateVal > 0.01);
    out[@"playing"] = @(effectivePlaying);
    out[@"playbackRate"] = @(rateVal);

    NSNumber *dur = info[@"kMRMediaRemoteNowPlayingInfoDuration"];
    if ([dur isKindOfClass:[NSNumber class]]) out[@"duration"] = dur;

    NSNumber *elapsed = info[@"kMRMediaRemoteNowPlayingInfoElapsedTime"];
    NSDate *ts = info[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
    if ([elapsed isKindOfClass:[NSNumber class]]) {
        double eVal = [elapsed doubleValue];
        out[@"elapsedTime"] = @(eVal);
        if (effectivePlaying && [ts isKindOfClass:[NSDate class]]) {
            double dt = [[NSDate date] timeIntervalSinceDate:ts];
            if (dt > 0 && dt < 3600) {
                eVal += dt * (rateVal > 0 ? rateVal : 1.0);
            }
        }
        out[@"elapsedTimeNow"] = @(eVal);
    }

    if ([ts isKindOfClass:[NSDate class]]) {
        NSISO8601DateFormatter *fmt = [[NSISO8601DateFormatter alloc] init];
        fmt.formatOptions = NSISO8601DateFormatWithInternetDateTime | NSISO8601DateFormatWithFractionalSeconds;
        out[@"timestamp"] = [fmt stringFromDate:ts];
    }

    NSData *art = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
    if ([art isKindOfClass:[NSData class]] && art.length > 0 && art.length < 4 * 1024 * 1024) {
        out[@"artworkData"] = [art base64EncodedStringWithOptions:0];
    }

    return out;
}

static void emit_snapshot(BOOL wrapStream, dispatch_block_t doneBlock) {
    dispatch_queue_t q = dispatch_get_global_queue(QOS_CLASS_UTILITY, 0);
    dispatch_group_t grp = dispatch_group_create();

    __block NSDictionary *capturedInfo = nil;
    __block BOOL capturedPlaying = NO;
    __block NSString *capturedBundle = nil;
    __block int32_t capturedPID = 0;

    if (gGetInfo) {
        dispatch_group_enter(grp);
        gGetInfo(q, ^(CFDictionaryRef info) {
            if (info) capturedInfo = [(__bridge NSDictionary *)info copy];
            dispatch_group_leave(grp);
        });
    }

    if (gGetIsPlaying) {
        dispatch_group_enter(grp);
        gGetIsPlaying(q, ^(Boolean playing) {
            capturedPlaying = playing ? YES : NO;
            dispatch_group_leave(grp);
        });
    }

    if (gGetClient) {
        dispatch_group_enter(grp);
        gGetClient(q, ^(id client) {
            if (client) {
                if (gClientBundleID) {
                    CFStringRef b = gClientBundleID(client);
                    if (b) capturedBundle = [(__bridge NSString *)b copy];
                }
                if (gClientPID) {
                    capturedPID = gClientPID(client);
                }
            }
            dispatch_group_leave(grp);
        });
    }

    dispatch_group_notify(grp, dispatch_get_main_queue(), ^{
        @autoreleasepool {
            NSDictionary *payload = build_payload(capturedInfo, capturedPlaying, capturedBundle, capturedPID);
            if (payload) {
                id obj = wrapStream ? @{@"type": @"data", @"payload": payload} : payload;
                NSData *json = [NSJSONSerialization dataWithJSONObject:obj options:0 error:nil];
                if (json) {
                    fwrite(json.bytes, 1, json.length, stdout);
                    fputc('\n', stdout);
                    fflush(stdout);
                }
            }
            if (doneBlock) doneBlock();
        }
    });
}

__attribute__((visibility("default")))
void hydra_mr_entry(void *my_perl, void *cv) {
    (void)my_perl;
    (void)cv;
    @autoreleasepool {
        if (!load_mediaremote()) {
            return;
        }
        const char *actionC = getenv("HYDRA_MR_ACTION");
        NSString *action = actionC ? [NSString stringWithUTF8String:actionC] : @"get";

        if ([action isEqualToString:@"get"]) {
            emit_snapshot(NO, ^{
                CFRunLoopStop(CFRunLoopGetMain());
            });
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1.5, false);
            return;
        }

        if ([action isEqualToString:@"toggle"] && gSendCommand) {
            gSendCommand(2, NULL);
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.12, false);
            return;
        }

        if ([action isEqualToString:@"next"] && gSendCommand) {
            gSendCommand(4, NULL);
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.12, false);
            return;
        }

        if ([action isEqualToString:@"previous"] && gSendCommand) {
            gSendCommand(5, NULL);
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.12, false);
            return;
        }

        if ([action isEqualToString:@"seek"] && gSetElapsed) {
            const char *argC = getenv("HYDRA_MR_ARG");
            if (argC) {
                double sec = strtod(argC, NULL);
                gSetElapsed(sec);
                CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.12, false);
            }
            return;
        }

        if ([action isEqualToString:@"stream"]) {
            if (gRegisterNotif) {
                gRegisterNotif(dispatch_get_main_queue());
            }
            __block BOOL pendingEmit = NO;
            void (^scheduleEmit)(void) = ^{
                if (pendingEmit) return;
                pendingEmit = YES;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(80 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                    pendingEmit = NO;
                    emit_snapshot(YES, nil);
                });
            };

            NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
            NSArray<NSString *> *names = @[
                @"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification"
            ];
            for (NSString *n in names) {
                [nc addObserverForName:n object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
                    (void)note;
                    scheduleEmit();
                }];
            }

            emit_snapshot(YES, nil);
            CFRunLoopRun();
        }
    }
}
