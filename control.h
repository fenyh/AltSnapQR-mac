#include <Carbon/Carbon.h>
#include <CoreGraphics/CoreGraphics.h>
#include <time.h>

static bool doubleControl(CGEventFlags flags, uint32_t keys, double now) {
    static double first, down;
    static uint32_t startKeys;
    static bool held, solo;
    bool control = (flags & kCGEventFlagMaskControl) != 0;
    if (control && !held) {
        down = now;
        solo = true;
        if (keys != startKeys) first = 0;
        startKeys = keys;
    }
    if (keys != startKeys || (flags & (kCGEventFlagMaskAlternate | kCGEventFlagMaskShift |
                                      kCGEventFlagMaskCommand | kCGEventFlagMaskSecondaryFn))) {
        solo = false;
        first = 0;
    }
    bool tap = held && !control && solo && now - down <= 0.5;
    held = control;
    if (!tap) return false;
    if (first && now - first <= 0.5) {
        first = 0;
        return true;
    }
    first = now;
    return false;
}

static bool controlPressedTwice(void) {
    const CGEventSourceStateID state = kCGEventSourceStateCombinedSessionState;
    return doubleControl(CGEventSourceFlagsState(state),
                         CGEventSourceCounterForEventType(state, kCGEventKeyDown),
                         clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e9);
}

static OSStatus registerPin(EventHotKeyRef *ref) {
    return RegisterEventHotKey(kVK_ANSI_A, optionKey, (EventHotKeyID){'ASQR',1},
                               GetApplicationEventTarget(), 0, ref);
}
