// Sistem genelinde çalan medyayı (YouTube, tarayıcılar, QuickTime, podcast…) okuyan köprü.
//
// macOS 15.4'ten beri MediaRemote, Apple'ın imzalamadığı uygulamalara bilgi vermiyor. Apple'ın
// imzaladığı /usr/bin/perl bu kitaplığı yükleyince izin verilir. DynamicNotchly bu kitaplığı perl ile
// ayrı bir süreç olarak çalıştırır: değişiklikler stdout'a JSON satırı olarak yazılır, komutlar
// (toggle, next, prev, seek <sn>) stdin'den okunur. stdin kapanınca (uygulama kapandı) süreç biter.
#import <Foundation/Foundation.h>
#include <dlfcn.h>

typedef void (*MRGetInfo)(dispatch_queue_t, void (^)(NSDictionary *));
typedef void (*MRGetPID)(dispatch_queue_t, void (^)(int));
typedef void (*MRGetIsPlaying)(dispatch_queue_t, void (^)(Boolean));
typedef void (*MRRegister)(dispatch_queue_t);
typedef Boolean (*MRSend)(int, NSDictionary *);
typedef void (*MRSetElapsed)(double);
typedef void (*MRGetClient)(dispatch_queue_t, void (^)(id));
typedef NSString *(*MRClientString)(id);

static MRGetInfo getInfo;
static MRGetPID getPID;
static MRGetIsPlaying getIsPlaying;
static MRSend sendCommand;
static MRSetElapsed setElapsed;
static MRGetClient getClient;
static MRClientString clientBundle, clientParentBundle;
static NSString *lastArtwork;
static BOOL pending;

static void write_line(NSDictionary *object) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
    if (!data) return;
    fwrite(data.bytes, 1, data.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

static void copy_value(NSMutableDictionary *out, NSDictionary *info, NSString *key, NSString *name) {
    id value = info[key];
    if ([value isKindOfClass:[NSString class]] || [value isKindOfClass:[NSNumber class]]) out[name] = value;
}

static void emit(void) {
    getInfo(dispatch_get_main_queue(), ^(NSDictionary *info) {
        getPID(dispatch_get_main_queue(), ^(int pid) {
            getIsPlaying(dispatch_get_main_queue(), ^(Boolean playing) {
              getClient(dispatch_get_main_queue(), ^(id client) {
                NSMutableDictionary *out = [NSMutableDictionary dictionary];
                // Web sayfaları WebKit/Chrome yardımcı süreçlerinden çalar; asıl uygulama "parent"tır.
                NSString *bundle = client && clientParentBundle ? clientParentBundle(client) : nil;
                if (bundle.length == 0 && client && clientBundle) bundle = clientBundle(client);
                if (bundle.length) out[@"bundle"] = bundle;
                out[@"active"] = @(info.count > 0);
                out[@"pid"] = @(pid);
                out[@"playing"] = @(playing);
                copy_value(out, info, @"kMRMediaRemoteNowPlayingInfoTitle", @"title");
                copy_value(out, info, @"kMRMediaRemoteNowPlayingInfoArtist", @"artist");
                copy_value(out, info, @"kMRMediaRemoteNowPlayingInfoAlbum", @"album");
                copy_value(out, info, @"kMRMediaRemoteNowPlayingInfoDuration", @"duration");
                copy_value(out, info, @"kMRMediaRemoteNowPlayingInfoElapsedTime", @"elapsed");
                copy_value(out, info, @"kMRMediaRemoteNowPlayingInfoPlaybackRate", @"rate");
                copy_value(out, info, @"kMRMediaRemoteNowPlayingInfoContentItemIdentifier", @"id");
                NSDate *timestamp = info[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
                if ([timestamp isKindOfClass:[NSDate class]]) out[@"timestamp"] = @(timestamp.timeIntervalSince1970);
                // Kapak yalnızca değişince gönderilir; boş metin "kapak yok" demektir.
                NSData *art = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
                NSString *key = [art isKindOfClass:[NSData class]] && art.length > 0
                    ? [NSString stringWithFormat:@"%lu-%lu", (unsigned long)art.length, (unsigned long)art.hash] : nil;
                if (!(key == lastArtwork || [key isEqualToString:lastArtwork])) {
                    out[@"artwork"] = key ? [art base64EncodedStringWithOptions:0] : @"";
                    lastArtwork = key;
                }
                write_line(out);
              });
            });
        });
    });
}

/// Bir anda gelen bildirimler tek satırda birleşir.
static void schedule_emit(void) {
    if (pending) return;
    pending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 80 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        pending = NO;
        emit();
    });
}

static void handle_command(NSString *line) {
    NSArray<NSString *> *parts = [line componentsSeparatedByString:@" "];
    NSString *command = parts.firstObject;
    if ([command isEqualToString:@"toggle"]) sendCommand(2, nil);
    else if ([command isEqualToString:@"play"]) sendCommand(0, nil);
    else if ([command isEqualToString:@"pause"]) sendCommand(1, nil);
    else if ([command isEqualToString:@"next"]) sendCommand(4, nil);
    else if ([command isEqualToString:@"prev"]) sendCommand(5, nil);
    else if ([command isEqualToString:@"seek"] && parts.count > 1) setElapsed(parts[1].doubleValue);
    else if ([command isEqualToString:@"refresh"]) emit();
    schedule_emit();
}

/// Perl'ün `dl_install_xsub` ile çağırdığı giriş noktası; geri dönmez.
void ni_stream(void *perl, void *cv) {
    void *mr = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    if (!mr) { fprintf(stderr, "MediaRemote yok\n"); exit(2); }
    getInfo = (MRGetInfo)dlsym(mr, "MRMediaRemoteGetNowPlayingInfo");
    getPID = (MRGetPID)dlsym(mr, "MRMediaRemoteGetNowPlayingApplicationPID");
    getIsPlaying = (MRGetIsPlaying)dlsym(mr, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    sendCommand = (MRSend)dlsym(mr, "MRMediaRemoteSendCommand");
    setElapsed = (MRSetElapsed)dlsym(mr, "MRMediaRemoteSetElapsedTime");
    getClient = (MRGetClient)dlsym(mr, "MRMediaRemoteGetNowPlayingClient");
    clientBundle = (MRClientString)dlsym(mr, "MRNowPlayingClientGetBundleIdentifier");
    clientParentBundle = (MRClientString)dlsym(mr, "MRNowPlayingClientGetParentAppBundleIdentifier");
    MRRegister registerNotifications = (MRRegister)dlsym(mr, "MRMediaRemoteRegisterForNowPlayingNotifications");
    if (!getInfo || !getPID || !getIsPlaying || !getClient || !sendCommand || !setElapsed || !registerNotifications) {
        fprintf(stderr, "MediaRemote işlevleri bulunamadı\n");
        exit(3);
    }
    registerNotifications(dispatch_get_main_queue());
    for (NSString *name in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification"]) {
        [[NSNotificationCenter defaultCenter] addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{ schedule_emit(); });
        }];
    }
    [NSThread detachNewThreadWithBlock:^{
        char buffer[512];
        while (fgets(buffer, sizeof buffer, stdin)) {
            NSString *line = [[NSString stringWithUTF8String:buffer]
                              stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            dispatch_async(dispatch_get_main_queue(), ^{ handle_command(line); });
        }
        exit(0);
    }];
    emit();
    // Tarayıcılar konumu her zaman bildirmez; ara sıra tazelemek ilerleme çubuğunu doğru tutar.
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), 5 * NSEC_PER_SEC, NSEC_PER_SEC);
    dispatch_source_set_event_handler(timer, ^{ emit(); });
    dispatch_resume(timer);
    CFRunLoopRun();
}
