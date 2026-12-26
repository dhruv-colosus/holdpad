#ifndef CTRACKPAD_H
#define CTRACKPAD_H
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdbool.h>
#include <stdint.h>

typedef struct { float x, y; } HPPoint;
typedef struct { HPPoint position, velocity; } HPVector;

/// Mirrors MultitouchSupport's per-finger record (96 bytes).
typedef struct {
    int32_t frame;
    double timestamp;
    int32_t identifier;
    int32_t state;          // 3 = making contact, 4 = touching
    int32_t fingerID;
    int32_t handID;
    HPVector normalized;    // 0...1, origin at the bottom left
    float size;
    int32_t reserved1;
    float angle, majorAxis, minorAxis;
    HPVector absolute;
    int32_t reserved2[2];
    float density;
} HPRawTouch;

/// Called on a private system thread for every frame of every trackpad.
typedef void (*HPTouchCallback)(uint64_t device, const HPRawTouch *touches, int32_t count);

/// Starts (or restarts, after a device change) listening. Returns the number of trackpads found.
int HPStartTouches(HPTouchCallback callback);
void HPStopTouches(void);
/// Light tick in the given trackpad. Returns false if it has no haptic engine.
bool HPHapticTick(uint64_t device);

bool HPGetDisplayBrightness(CGDirectDisplayID display, float *value);
bool HPSetDisplayBrightness(CGDirectDisplayID display, float value);
bool HPGetKeyboardBrightness(float *value);
bool HPSetKeyboardBrightness(float value);
/// Mission Control and friends, by Dock notification name.
bool HPDockNotify(CFStringRef name);
#endif
