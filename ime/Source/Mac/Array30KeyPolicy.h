// Array30 Standalone keyboard policy. Other shortcuts remain with their owner.
#import <AppKit/AppKit.h>

static inline BOOL Array30IsWidthShortcut(NSEvent *event) {
    NSEventModifierFlags modifiers = event.modifierFlags &
        (NSEventModifierFlagShift | NSEventModifierFlagControl |
         NSEventModifierFlagOption | NSEventModifierFlagCommand |
         NSEventModifierFlagFunction);
    return event.type == NSEventTypeKeyDown && event.keyCode == 49 &&
        modifiers == NSEventModifierFlagShift;
}
