#pragma once
#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#include <IOKit/hidsystem/IOLLEvent.h>

static inline uint32_t Array30CurrentShiftSides()
{
    // The key-state bitmap can report either physical Shift as key 56 and
    // leave key 60 false. Read the side-specific modifier bits instead.
    // Only Shift bits are used; no event tap, monitoring or key injection.
    const CGEventFlags flags = CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState);
    if (!(flags & kCGEventFlagMaskShift)) return 0;
    return ((flags & NX_DEVICELSHIFTKEYMASK) ? 1u : 0u) |
        ((flags & NX_DEVICERSHIFTKEYMASK) ? 2u : 0u);
}

class Array30ShiftState {
public:
    using Query = uint32_t (*)();
    explicit Array30ShiftState(Query query = Array30CurrentShiftSides) : query_(query) {}

    void reset()
    {
        sides_ = 0;
        lastChangeTime_ = -1;
    }

    uint32_t update(NSEvent *event)
    {
        const NSUInteger flags = event.modifierFlags;
        if (!(flags & NSEventModifierFlagShift)) {
            reset();
            return 0;
        }
        const uint32_t deviceSides = ((flags & NX_DEVICELSHIFTKEYMASK) ? 1u : 0u) |
            ((flags & NX_DEVICERSHIFTKEYMASK) ? 2u : 0u);
        if (deviceSides) {
            sides_ = deviceSides;
        } else if (event.type == NSEventTypeFlagsChanged &&
                   (event.keyCode == kVK_Shift || event.keyCode == kVK_RightShift)) {
            // IMK clients can omit device-dependent bits on letter events.
            // Keep the event-time state from the physical Shift key codes.
            if (event.timestamp == lastChangeTime_ && event.keyCode == lastChangeKey_ &&
                flags == lastChangeFlags_) return sides_;
            const uint32_t changed = event.keyCode == kVK_RightShift ? 2u : 1u;
            if (!sides_) {
                // Do not poll here: a fast second Shift press may already be
                // visible globally before its queued flagsChanged is handled.
                sides_ = changed;
            } else if (sides_ != changed) {
                // Both held -> release this side; other held -> press this side.
                sides_ ^= changed;
            }
            // If this is the only known side and Shift remains set, it is down.
        } else if (event.type == NSEventTypeKeyDown || !sides_) {
            // A second Shift can leave the aggregate modifier unchanged, so
            // some IMK clients omit that transition. Refresh on every letter
            // event, including when the first Shift is already known.
            // A zero snapshot may be ahead of this queued event (fast release);
            // retain its event history until an event actually clears Shift.
            const uint32_t current = query_() & 3u;
            if (current) sides_ = current;
        }
        if (event.type == NSEventTypeFlagsChanged) {
            lastChangeTime_ = event.timestamp;
            lastChangeKey_ = event.keyCode;
            lastChangeFlags_ = flags;
        }
        return sides_;
    }

private:
    Query query_;
    uint32_t sides_ = 0;
    NSTimeInterval lastChangeTime_ = -1;
    unsigned short lastChangeKey_ = 0;
    NSUInteger lastChangeFlags_ = 0;
};
