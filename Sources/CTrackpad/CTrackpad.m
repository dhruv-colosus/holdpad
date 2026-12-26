#import "CTrackpad.h"
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <objc/message.h>
#import <os/lock.h>

_Static_assert(sizeof(HPRawTouch) == 96, "must match the system's record");

typedef CFTypeRef MTDeviceRef;
typedef int (*MTFrameCallback)(MTDeviceRef, const HPRawTouch *, int, double, int);

static void *Framework(const char *name) {
    char path[256];
    snprintf(path, sizeof path, "/System/Library/PrivateFrameworks/%s.framework/%s", name, name);
    return dlopen(path, RTLD_NOW);
}

static void *MT(const char *symbol) {
    static void *handle; static dispatch_once_t once;
    dispatch_once(&once, ^{ handle = Framework("MultitouchSupport"); });
    return handle ? dlsym(handle, symbol) : NULL;
}

// Devices are kept alive for the life of the process: the system can still deliver
// a last frame on its own thread after a stop.
static NSMutableArray *gEverSeen;
static NSArray *gRunning;
static HPTouchCallback gCallback;
static NSMutableDictionary<NSNumber *, id> *gActuators;
static os_unfair_lock gHapticLock = OS_UNFAIR_LOCK_INIT;

static uint64_t DeviceID(MTDeviceRef device) {
    int (*get)(MTDeviceRef, uint64_t *) = MT("MTDeviceGetDeviceID");
    uint64_t value = 0;
    if (get) get(device, &value);
    return value;
}

static int OnFrame(MTDeviceRef device, const HPRawTouch *touches, int count, double time, int frame) {
    HPTouchCallback callback = gCallback;
    if (callback) callback((uint64_t)(uintptr_t)device, touches, count);
    return 0;
}

static bool IsTrackpad(MTDeviceRef device) {
    int (*family)(MTDeviceRef, int *) = MT("MTDeviceGetFamilyID");
    int (*size)(MTDeviceRef, int *, int *) = MT("MTDeviceGetSensorSurfaceDimensions");
    int f = 0, w = 0, h = 0;
    if (family) family(device, &f);
    if (f == 112 || f == 113) return false;              // Magic Mouse
    if (size) { size(device, &w, &h); if (h > 0 && w / h >= 4) return false; }  // Touch Bar
    return true;
}

void HPStopTouches(void) {
    void (*unregister)(MTDeviceRef, MTFrameCallback) = MT("MTUnregisterContactFrameCallback");
    int (*stop)(MTDeviceRef) = MT("MTDeviceStop");
    for (id device in gRunning) {
        if (unregister) unregister((__bridge MTDeviceRef)device, OnFrame);
        if (stop) stop((__bridge MTDeviceRef)device);
    }
    gRunning = nil;
}

int HPStartTouches(HPTouchCallback callback) {
    HPStopTouches();
    gCallback = callback;
    CFArrayRef (*list)(void) = MT("MTDeviceCreateList");
    void (*registerCallback)(MTDeviceRef, MTFrameCallback) = MT("MTRegisterContactFrameCallback");
    int (*start)(MTDeviceRef, int) = MT("MTDeviceStart");
    if (!list || !registerCallback || !start) return 0;

    NSArray *devices = CFBridgingRelease(list());
    NSMutableArray *running = [NSMutableArray array];
    if (!gEverSeen) gEverSeen = [NSMutableArray array];
    for (id device in devices) {
        if (!IsTrackpad((__bridge MTDeviceRef)device)) continue;
        [gEverSeen addObject:device];
        [running addObject:device];
        registerCallback((__bridge MTDeviceRef)device, OnFrame);
        start((__bridge MTDeviceRef)device, 0);
    }
    gRunning = running;
    return (int)running.count;
}

bool HPHapticTick(uint64_t device) {
    CFTypeRef (*create)(uint64_t) = MT("MTActuatorCreateFromDeviceID");
    int (*open)(CFTypeRef) = MT("MTActuatorOpen");
    int (*actuate)(CFTypeRef, int, int, float, float) = MT("MTActuatorActuate");
    if (!create || !open || !actuate || !device) return false;

    os_unfair_lock_lock(&gHapticLock);
    if (!gActuators) gActuators = [NSMutableDictionary dictionary];
    id actuator = gActuators[@(device)];
    if (!actuator) {
        CFTypeRef made = create(DeviceID((MTDeviceRef)(uintptr_t)device));
        actuator = (made && open(made) == 0) ? CFBridgingRelease(made) : [NSNull null];
        gActuators[@(device)] = actuator;
    }
    bool ok = actuator != [NSNull null] && actuate((__bridge CFTypeRef)actuator, 3, 0, 0, 0) == 0;
    os_unfair_lock_unlock(&gHapticLock);
    return ok;
}

static void *DS(const char *symbol) {
    static void *handle; static dispatch_once_t once;
    dispatch_once(&once, ^{ handle = Framework("DisplayServices"); });
    return handle ? dlsym(handle, symbol) : NULL;
}

bool HPGetDisplayBrightness(CGDirectDisplayID display, float *value) {
    int (*get)(CGDirectDisplayID, float *) = DS("DisplayServicesGetBrightness");
    return get && get(display, value) == 0;
}

bool HPSetDisplayBrightness(CGDirectDisplayID display, float value) {
    int (*set)(CGDirectDisplayID, float) = DS("DisplayServicesSetBrightness");
    return set && set(display, value) == 0;
}

@interface NSObject (HPKeyboardBrightness)
- (NSArray<NSNumber *> *)copyKeyboardBacklightIDs;
- (float)brightnessForKeyboard:(unsigned long long)keyboard;
- (BOOL)setBrightness:(float)value forKeyboard:(unsigned long long)keyboard;
@end

static id KeyboardClient(unsigned long long *keyboard) {
    static id client; static unsigned long long first; static dispatch_once_t once;
    dispatch_once(&once, ^{
        Framework("CoreBrightness");
        id made = [NSClassFromString(@"KeyboardBrightnessClient") new];
        if (![made respondsToSelector:@selector(copyKeyboardBacklightIDs)] ||
            ![made respondsToSelector:@selector(brightnessForKeyboard:)] ||
            ![made respondsToSelector:@selector(setBrightness:forKeyboard:)]) return;
        NSNumber *found = [made copyKeyboardBacklightIDs].firstObject;
        if (found) { first = found.unsignedLongLongValue; client = made; }
    });
    *keyboard = first;
    return client;
}

bool HPGetKeyboardBrightness(float *value) {
    unsigned long long keyboard;
    id client = KeyboardClient(&keyboard);
    if (!client) return false;
    *value = [client brightnessForKeyboard:keyboard];
    return true;
}

bool HPSetKeyboardBrightness(float value) {
    unsigned long long keyboard;
    id client = KeyboardClient(&keyboard);
    return client && [client setBrightness:value forKeyboard:keyboard];
}

bool HPDockNotify(CFStringRef name) {
    void (*send)(CFStringRef, int) = dlsym(RTLD_DEFAULT, "CoreDockSendNotification");
    if (!send) return false;
    send(name, 0);
    return true;
}
