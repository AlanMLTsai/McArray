//
// OVInputMethodController.m
//
// Copyright (c) 2004-2012 Lukhnos Liu (lukhnos at openvanilla dot org)
//
// Permission is hereby granted, free of charge, to any person
// obtaining a copy of this software and associated documentation
// files (the "Software"), to deal in the Software without
// restriction, including without limitation the rights to use,
// copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the
// Software is furnished to do so, subject to the following
// conditions:
//
// The above copyright notice and this permission notice shall be
// included in all copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
// OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
// NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
// HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
// WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
// FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
// OTHER DEALINGS IN THE SOFTWARE.
//

#import "OVInputMethodController.h"
#import "Array30KeyPolicy.h"
#import "OpenVanilla-Swift.h"

@import OpenVanilla;
@import OVIMArray;
#include "Array30ShiftState.h"
@import OpenVanillaImpl;
@import LoaderService;
@import ModuleManager;
@import TooltipUI;

using namespace OpenVanilla;

@interface OVInputMethodController ()
{
@protected
    OVTextBufferImpl *_composingText;
    OVTextBufferImpl *_readingText;
    OVEventHandlingContext *_inputMethodContext;
    OVEventHandlingContext *_associatedPhrasesContext;
    BOOL _associatedPhrasesContextInUse;
    id _currentClient;
    A30DateTimeMenu *_arrayDateTimeMenu;
    A30SymbolPanel *_arraySymbolPanel;
    Array30ShiftState _arrayShiftState;
    id _arraySymbolClient;
}

- (BOOL)handleOVKey:(OVKey &)key client:(id)client;
- (void)cancelArrayDateTime;
- (void)cancelArraySymbolPanel;
- (NSInteger)handleArraySymbolEvent:(NSEvent *)event client:(id)client;
- (NSInteger)handleArrayDateTimeEvent:(NSEvent *)event client:(id)client;
- (void)handleInputMethodChange:(NSNotification *)notification;
- (void)handleCandidateSelected:(NSNotification *)notification;
- (void)updateClientComposingBuffer:(id)sender;
- (void)changeInputMethodAction:(id)sender;
- (void)toggleTraditionalToSimplifiedChineseFilterAction:(id)sender;
- (void)toggleSimplifiedToTraditionalChineseFilterAction:(id)sender;
- (void)toggleFullWidthToHalfWidthFilterAction:(id)sender;
- (void)toggleHalfWidthToFullWidthFilterAction:(id)sender;
- (void)openUserGuideAction:(id)sender;
- (void)showAboutAction:(id)sender;
@end

@implementation OVInputMethodController
- (void)dealloc
{
    [self cancelArraySymbolPanel];
    [self cancelArrayDateTime];
    [[NSNotificationCenter defaultCenter] removeObserver:self];

    delete _composingText;
    delete _readingText;
    delete _inputMethodContext;
    delete _associatedPhrasesContext;
}

+ (void)load
{
}

- (instancetype)initWithServer:(IMKServer *)server delegate:(id)aDelegate client:(id)client
{
    self = [super initWithServer:server delegate:aDelegate client:client];
    if (self) {
        _composingText = new OVTextBufferImpl;
        _readingText = new OVTextBufferImpl;
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(handleInputMethodChange:) name:OVModuleManagerDidUpdateActiveInputMethodNotification object:[OVModuleManager defaultManager]];
    }

    return self;
}

- (NSMenu *)menu
{
    NSMenu *menu = [[NSMenu alloc] init];

    // Array is the sole input method. Keep only width controls and preferences.
    NSMenuItem *filterItem;
    filterItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Convert Full-Width Punctuation to Half-Width", @"") action:@selector(toggleFullWidthToHalfWidthFilterAction:) keyEquivalent:@""];
    filterItem.state = [OVModuleManager defaultManager].fullWidthToHalfWidthFilterEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    [menu addItem:filterItem];

    filterItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Convert Half-Width Punctuation to Full-Width", @"") action:@selector(toggleHalfWidthToFullWidthFilterAction:) keyEquivalent:@""];
    filterItem.state = [OVModuleManager defaultManager].halfWidthToFullWidthFilterEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    [menu addItem:filterItem];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *preferenceMenuItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"OpenVanilla Preferences…", @"") action:@selector(showPreferences:) keyEquivalent:@""];
    [menu addItem:preferenceMenuItem];

    NSMenuItem *lookup = [[NSMenuItem alloc] initWithTitle:@"行列查碼…" action:@selector(showArrayLookup:) keyEquivalent:@"/"];
    lookup.keyEquivalentModifierMask = NSEventModifierFlagOption;
    [menu addItem:lookup];
    NSMenuItem *hints = [[NSMenuItem alloc] initWithTitle:@"顯示候選字行列碼" action:@selector(toggleArrayCodeHints:) keyEquivalent:@""];
    hints.state = [ArrayCodeHints enabled] ? NSControlStateValueOn : NSControlStateValueOff;
    [menu addItem:hints];
    [menu addItem:[[NSMenuItem alloc] initWithTitle:@"個人詞庫…" action:@selector(showPersonalPhrases:) keyEquivalent:@""]];
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItem:[[NSMenuItem alloc] initWithTitle:@"關於麥香行列" action:@selector(showAboutAction:) keyEquivalent:@""]];
    return menu;
}

#pragma mark IMKStateSetting protocol methods

- (void)activateServer:(id)client
{
    _arrayShiftState.reset();
    if (client != _arraySymbolClient) {
        [self cancelArraySymbolPanel];
        [self cancelArrayDateTime];
    }
    [ArrayCodeHints install];
    [ArrayPersonalPhrases activate];
    [OVModuleManager defaultManager].candidateService->resetAll();

    NSString *activeInputMethodIdentifier = [OVModuleManager defaultManager].activeInputMethodIdentifier;
    NSArray *identifiers = [OVModuleManager defaultManager].inputMethodIdentifiers;
    NSArray *excludedIdentifiers = [OVModuleManager defaultManager].excludedIdentifiers;
    NSMutableArray *availableInputMethods = [[NSMutableArray alloc] init];
    for (NSString *identifier in identifiers) {
        if ([excludedIdentifiers containsObject:identifier]) {
            continue;;
        }
        [availableInputMethods addObject:identifier];
    }
    if (!availableInputMethods.count) {
        NSString *first = identifiers[0];
        NSMutableArray *excludedIdentifiersCopy = [NSMutableArray arrayWithArray:excludedIdentifiers];
        [excludedIdentifiersCopy removeObject:first];
        [OVModuleManager defaultManager].excludedIdentifiers = excludedIdentifiersCopy;
        [[OVModuleManager defaultManager] selectInputMethod:first];
    } else if (![availableInputMethods containsObject:activeInputMethodIdentifier]) {
        NSString *first = identifiers[0];
        [[OVModuleManager defaultManager] selectInputMethod:first];
    }

    NSString *keyboardLayout = [[OVModuleManager defaultManager] alphanumericKeyboardLayoutForInputMethod:[OVModuleManager defaultManager].activeInputMethodIdentifier];

    if ([client respondsToSelector:@selector(overrideKeyboardWithKeyboardNamed:)]) {
        [client overrideKeyboardWithKeyboardNamed:keyboardLayout];
    }

    [[OVModuleManager defaultManager] synchronizeActiveInputMethodSettings];

    if (!_inputMethodContext && [OVModuleManager defaultManager].activeInputMethod) {
        _inputMethodContext = [OVModuleManager defaultManager].activeInputMethod->createContext();
    }

    if (_inputMethodContext) {
        _inputMethodContext->startSession([OVModuleManager defaultManager].loaderService);
    }

    [self startOrStopAssociatedPhrasesContext];

    _currentClient = client;

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(handleCandidateSelected:) name:OVOneDimensionalCandidatePanelImplDidSelectCandidateNotification object:nil];

}

- (void)deactivateServer:(id)client
{
    _arrayShiftState.reset();
    if (!_arraySymbolPanel.ownsKeyboardFocus) [self cancelArraySymbolPanel];
    [self cancelArrayDateTime];
    if (_inputMethodContext) {
        _inputMethodContext->stopSession([OVModuleManager defaultManager].loaderService);
        delete _inputMethodContext;
        _inputMethodContext = 0;
    }

    [self stopAssociatedPhrasesContext];

    // clean up reading buffer residue if not empty
    if (!_readingText->isEmpty()) {
        NSAttributedString *emptyReading = [[NSAttributedString alloc] initWithString:@""];
        [client setMarkedText:emptyReading selectionRange:NSMakeRange(0, 0) replacementRange:NSMakeRange(NSNotFound, NSNotFound)];
    }

    _composingText->commit();
    [self commitComposition:client];
    _composingText->finishCommit();

    _composingText->clear();
    _readingText->clear();
    [OVModuleManager defaultManager].candidateService->resetAll();
    [[OVModuleManager defaultManager].toolTipWindowController.window orderOut:self];
    [[OVModuleManager defaultManager] writeOutActiveInputMethodSettings];

    _currentClient = nil;

    [[NSNotificationCenter defaultCenter] removeObserver:self name:OVOneDimensionalCandidatePanelImplDidSelectCandidateNotification object:nil];
}

- (BOOL)arrayLookupReady
{
    if (!_readingText->composedText().empty() || !_composingText->composedText().empty()) {
        _composingText->showToolTip("請先完成輸入，或按 Esc 取消，再開啟行列查碼。");
        [self updateClientComposingBuffer:_currentClient];
        return NO;
    }
    return YES;
}

- (void)showArrayLookup:(id)sender
{
    if ([self arrayLookupReady]) [(AppDelegate *)NSApp.delegate showArrayLookup];
}

- (void)toggleArrayCodeHints:(id)sender
{
    [ArrayCodeHints toggle];
    [OVModuleManager defaultManager].candidateService->currentCandidatePanel()->updateDisplay();
}

- (void)showPersonalPhrases:(id)sender
{
    if (!_readingText->composedText().empty() || !_composingText->composedText().empty()) {
        _composingText->showToolTip("請先完成輸入，或按 Esc 取消，再開啟個人詞庫。");
        [self updateClientComposingBuffer:_currentClient];
        return;
    }
    [(AppDelegate *)NSApp.delegate showPersonalPhrases];
}

- (void)cancelArrayDateTime
{
    [_arrayDateTimeMenu cancel];
    _arrayDateTimeMenu = nil;
}

- (NSDate *)arrayDateTimeNow { return [NSDate date]; }
- (NSTimeZone *)arrayDateTimeZone { return [NSTimeZone localTimeZone]; }

- (NSInteger)handleArrayDateTimeEvent:(NSEvent *)event client:(id)client
{
    if (_arrayDateTimeMenu.isOpen && client != _currentClient) [self cancelArrayDateTime];
    NSEventModifierFlags flags = event.modifierFlags &
        (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption |
         NSEventModifierFlagShift | NSEventModifierFlagCapsLock | NSEventModifierFlagFunction);
    if (event.type == NSEventTypeFlagsChanged) {
        if (flags & NSEventModifierFlagCapsLock) [self cancelArrayDateTime];
        return -1;
    }
    if (event.type != NSEventTypeKeyDown) return -1;
    // D is a command only inside the core's backtick symbol menu, never a
    // global shortcut, ordinary Array root, or W/HG symbol-code candidate list.
    if (!_arrayDateTimeMenu.isOpen && flags == 0 && client == _currentClient &&
        Array30RustIsSymbolMenu(_inputMethodContext) && [event.characters isEqualToString:@"d"]) {
        if (event.isARepeat) return YES;
        _readingText->clearToolTip();
        _composingText->clearToolTip();
        OVKey cancel = [OVModuleManager defaultManager].loaderService->makeOVKey(OVKeyCode::Esc);
        [self handleOVKey:cancel client:client];
        [[OVModuleManager defaultManager].toolTipWindowController.window orderOut:nil];
        NSRect anchor = NSMakeRect(0, 0, 16, 16);
        @try {
            // IMK's index is relative to marked text; with no composition, 0
            // asks for the current selection. A document offset is incorrect.
            [client attributesForCharacterIndex:0 lineHeightRectangle:&anchor];
        } @catch (NSException *exception) { }
        _arrayDateTimeMenu = [[A30DateTimeMenu alloc] init];
        [_arrayDateTimeMenu openAt:[self arrayDateTimeNow] timeZone:[self arrayDateTimeZone] anchor:anchor];
        return YES;
    }
    if (!_arrayDateTimeMenu.isOpen) return -1;
    if (flags & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption |
                 NSEventModifierFlagCapsLock | NSEventModifierFlagFunction)) {
        [self cancelArrayDateTime];
        return -1;
    }
    if (event.keyCode == 53 || [event.characters isEqualToString:@"\033"]) {
        [self cancelArrayDateTime];
        return YES;
    }
    NSString *chars = event.characters;
    if (!(flags & NSEventModifierFlagShift) && !event.isARepeat && chars.length == 1) {
        unichar digit = [chars characterAtIndex:0];
        if (digit >= '1' && digit <= '8') {
            NSString *value = [_arrayDateTimeMenu takeSelection:digit - '1'];
            [self cancelArrayDateTime];
            if (value && client == _currentClient)
                [client insertText:value replacementRange:NSMakeRange(NSNotFound, NSNotFound)];
        }
    }
    return YES;
}

- (void)cancelArraySymbolPanel
{
    [_arraySymbolPanel cancel];
    _arraySymbolPanel = nil;
    _arraySymbolClient = nil;
}

- (NSInteger)handleArraySymbolEvent:(NSEvent *)event client:(id)client
{
    if (_arraySymbolPanel.isOpen && client != _arraySymbolClient) [self cancelArraySymbolPanel];
    NSEventModifierFlags flags = event.modifierFlags &
        (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption |
         NSEventModifierFlagShift | NSEventModifierFlagCapsLock);
    if (event.type == NSEventTypeFlagsChanged) {
        if (flags & NSEventModifierFlagCapsLock) [self cancelArraySymbolPanel];
        return -1;
    }
    if (event.type != NSEventTypeKeyDown || _arrayDateTimeMenu.isOpen) return -1;
    if (_arraySymbolPanel.isOpen) {
        BOOL resize = flags == NSEventModifierFlagControl &&
            [@[@"=", @"+", @"-"] containsObject:event.charactersIgnoringModifiers];
        if ((flags & (NSEventModifierFlagCommand | NSEventModifierFlagOption | NSEventModifierFlagCapsLock)) ||
            ((flags & NSEventModifierFlagControl) && !resize)) {
            [self cancelArraySymbolPanel];
            return -1;
        }
        return [_arraySymbolPanel handleKeyEvent:event];
    }
    if (flags || ![event.characters isEqualToString:@"`"] || client != _currentClient) return -1;
    if (event.isARepeat) return YES;
    // Let the core guard pending roots and dismiss committed-word suggestions.
    OVKey open = [OVModuleManager defaultManager].loaderService->makeOVKey('`');
    BOOL handled = [self handleOVKey:open client:client];
    if (!Array30RustIsSymbolMenu(_inputMethodContext)) return handled;
    OVKey cancel = [OVModuleManager defaultManager].loaderService->makeOVKey(OVKeyCode::Esc);
    [self handleOVKey:cancel client:client];
    _readingText->clearToolTip(); _composingText->clearToolTip();
    [[OVModuleManager defaultManager].toolTipWindowController.window orderOut:nil];
    NSRect anchor = NSMakeRect(0, 0, 16, 16);
    @try { [client attributesForCharacterIndex:0 lineHeightRectangle:&anchor]; }
    @catch (NSException *exception) { }
    [self cancelArraySymbolPanel];
    _arraySymbolClient = client;
    _arraySymbolPanel = [[A30SymbolPanel alloc] init];
    __weak OVInputMethodController *weakSelf = self;
    [_arraySymbolPanel openAt:anchor selected:^(NSString *value) {
        OVInputMethodController *owner = weakSelf;
        if (owner && owner->_arraySymbolClient == client && value.length)
            [client insertText:value replacementRange:NSMakeRange(NSNotFound, NSNotFound)];
    } date:^{
        OVInputMethodController *owner = weakSelf;
        if (!owner || owner->_arraySymbolClient != client) return;
        [owner cancelArrayDateTime];
        owner->_arrayDateTimeMenu = [[A30DateTimeMenu alloc] init];
        [owner->_arrayDateTimeMenu openAt:[owner arrayDateTimeNow] timeZone:[owner arrayDateTimeZone] anchor:anchor];
    }];
    return YES;
}

- (void)showPreferences:(id)sender
{
    // InputMethodKit's default implementation loads preferences.nib into the
    // input server. Use the same temporary-process presenter as the App menu.
    [(AppDelegate *)NSApp.delegate showPreferences];
}

- (void)commitComposition:(id)sender
{
    if (_composingText->isCommitted()) {
        NSString *combinedText = @(_composingText->composedCommittedText().c_str());
        NSString *filteredText = [[OVModuleManager defaultManager] filteredStringWithString:combinedText];
        if (filteredText.length)
            [sender insertText:filteredText replacementRange:NSMakeRange(NSNotFound, NSNotFound)];
    }
}

- (NSUInteger)recognizedEvents:(id)sender
{
    return NSEventMaskKeyDown | NSEventMaskFlagsChanged;
}

- (BOOL)handleEvent:(NSEvent *)event client:(id)client
{
    if (client != _currentClient) _arrayShiftState.reset();
    uint32_t shiftSide = _arrayShiftState.update(event);
    NSInteger symbolsHandled = [self handleArraySymbolEvent:event client:client];
    if (symbolsHandled >= 0) return symbolsHandled;
    NSInteger dateTimeHandled = [self handleArrayDateTimeEvent:event client:client];
    if (dateTimeHandled >= 0) return dateTimeHandled;
    if (event.type == NSEventTypeFlagsChanged) {
        NSString *sharedKeyboardLayout = [[OVModuleManager defaultManager] sharedAlphanumericKeyboardLayoutIdentifier];
        NSString *inputMethodKeyboardLayout = [[OVModuleManager defaultManager] alphanumericKeyboardLayoutForInputMethod:[OVModuleManager defaultManager].activeInputMethodIdentifier];
        if ((event.modifierFlags & NSEventModifierFlagShift) &&
            [OVModuleManager defaultManager].fallbackToSharedAlphanumericKeyboardLayoutWhenShiftPressed
            ) {
            [client overrideKeyboardWithKeyboardNamed:sharedKeyboardLayout];
            return NO;
        }
        [client overrideKeyboardWithKeyboardNamed:inputMethodKeyboardLayout];
        return NO;
    }

    if (event.type != NSEventTypeKeyDown) {
        return NO;
    }

    NSEventModifierFlags lookupFlags = event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagShift);
    if (event.keyCode == 44 && lookupFlags == NSEventModifierFlagOption) {
        if (!event.isARepeat) [self showArrayLookup:self];
        return YES;
    }
    if (Array30IsWidthShortcut(event)) {
        if (!event.isARepeat) {
            [self toggleHalfWidthToFullWidthFilterAction:self];
        }
        return YES;
    }

    if (_readingText->toolTipText().length() || _composingText->toolTipText().length()) {
        NSLog(@"clear tooltip");
        _readingText->clearToolTip();
        _composingText->clearToolTip();
        [[OVModuleManager defaultManager].toolTipWindowController.window orderOut:self];
    }

    NSString *chars = event.characters;
    NSUInteger cocoaModifiers = event.modifierFlags;
    unsigned short virtualKeyCode = event.keyCode;

    bool capsLock = !!(cocoaModifiers & NSEventModifierFlagCapsLock);
    bool shift = !!(cocoaModifiers & NSEventModifierFlagShift);
    bool ctrl = !!(cocoaModifiers & NSEventModifierFlagControl);
    bool opt = !!(cocoaModifiers & NSEventModifierFlagOption);
    bool cmd = !!(cocoaModifiers & NSEventModifierFlagCommand);
    bool numLock = false;

    static UInt32 numKeys[16] = {
            // 0,1,2,3,4,5, 6,7,8,9,.,+,-,*,/,=
            0x52, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5b, 0x5c, 0x41, 0x45, 0x4e, 0x43, 0x4b, 0x51
    };

    for (size_t i = 0; i < 16; i++) {
        if (virtualKeyCode == numKeys[i]) {
            numLock = true;
            break;
        }
    }

    OVKey key;
    UniChar unicharCode = 0;
    if (chars.length > 0) {
        unicharCode = [chars characterAtIndex:0];

        // map Ctrl-[A-Z] to a char code
        if (cocoaModifiers & NSEventModifierFlagControl) {
            if (unicharCode < 27) {
                unicharCode += ('a' - 1);
            }
            else {
                switch (unicharCode) {
                    case 27:
                        unicharCode = (cocoaModifiers & NSEventModifierFlagShift) ? '{' : '[';
                        break;
                    case 28:
                        unicharCode = (cocoaModifiers & NSEventModifierFlagShift) ? '|' : '\\';
                        break;
                    case 29:
                        unicharCode = (cocoaModifiers & NSEventModifierFlagShift) ? '}' : ']';
                        break;
                    case 31:
                        unicharCode = (cocoaModifiers & NSEventModifierFlagShift) ? '_' : '-';
                        break;
                }
            }
        }

        UniChar remappedKeyCode = unicharCode;

        // remap function key codes
        switch (unicharCode) {
            case NSUpArrowFunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::Up;
                break;
            case NSDownArrowFunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::Down;
                break;
            case NSLeftArrowFunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::Left;
                break;
            case NSRightArrowFunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::Right;
                break;
            case NSDeleteFunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::Delete;
                break;
            case NSHomeFunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::Home;
                break;
            case NSEndFunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::End;
                break;
            case NSPageUpFunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::PageUp;
                break;
            case NSPageDownFunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::PageDown;
                break;
            case NSF1FunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::F1;
                break;
            case NSF2FunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::F2;
                break;
            case NSF3FunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::F3;
                break;
            case NSF4FunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::F4;
                break;
            case NSF5FunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::F5;
                break;
            case NSF6FunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::F6;
                break;
            case NSF7FunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::F7;
                break;
            case NSF8FunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::F8;
                break;
            case NSF9FunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::F9;
                break;
            case NSF10FunctionKey:
                remappedKeyCode = (UniChar)OVKeyCode::F10;
                break;
        }

        unicharCode = remappedKeyCode;
    }

    if (unicharCode < 128) {
        key = [OVModuleManager defaultManager].loaderService->makeOVKey(unicharCode, opt, opt, ctrl, shift, cmd, capsLock, numLock);
    }
    else {
        key = [OVModuleManager defaultManager].loaderService->makeOVKey(string(chars.UTF8String), opt, opt, ctrl, shift, cmd, capsLock, numLock);
    }

    Array30RustSetShiftSide(_inputMethodContext, shiftSide, A30ShiftPreferences.enabled);
    return [self handleOVKey:key client:client];
}


#pragma mark - Private methods

- (BOOL)handleOVKey:(OVKey &)key client:(id)client
{
    if (!_inputMethodContext) {
        return NO;
    }

    bool handled = false;
    bool candidatePanelFallThrough = false;

    OVOneDimensionalCandidatePanelImpl *panel = dynamic_cast<OVOneDimensionalCandidatePanelImpl *>([OVModuleManager defaultManager].candidateService->currentCandidatePanel());

    // Here we assume the associated phrase context never yields control to the panel.
    if (panel && panel->isInControl()) {
        OVOneDimensionalCandidatePanelImpl::KeyHandlerResult result = panel->handleKey(&key);
        switch (result) {
            case OVOneDimensionalCandidatePanelImpl::Handled: {
                return YES;
            }

            case OVOneDimensionalCandidatePanelImpl::CandidateSelected: {
                size_t index = panel->currentHighlightIndexInCandidateList();
                string candidate = panel->candidateList()->candidateAtIndex(index);
                handled = _inputMethodContext->candidateSelected([OVModuleManager defaultManager].candidateService, candidate, index, _readingText, _composingText, [OVModuleManager defaultManager].loaderService);
                candidatePanelFallThrough = true;
                break;
            }

            case OVOneDimensionalCandidatePanelImpl::Canceled: {
                _inputMethodContext->candidateCanceled([OVModuleManager defaultManager].candidateService, _readingText, _composingText, [OVModuleManager defaultManager].loaderService);
                handled = true;
                candidatePanelFallThrough = true;
                break;
            }

            case OVOneDimensionalCandidatePanelImpl::NonCandidatePanelKeyReceived: {
                handled = _inputMethodContext->candidateNonPanelKeyReceived([OVModuleManager defaultManager].candidateService, &key, _readingText, _composingText, [OVModuleManager defaultManager].loaderService);
                candidatePanelFallThrough = true;
                break;
            }

            case OVOneDimensionalCandidatePanelImpl::Invalid: {
                [OVModuleManager defaultManager].loaderService->beep();
                return YES;
            }

        }
    }

    if (!candidatePanelFallThrough) {
        if (_associatedPhrasesContextInUse) {
            handled = _associatedPhrasesContext->handleKey(&key, _readingText, _composingText, [OVModuleManager defaultManager].candidateService, [OVModuleManager defaultManager].loaderService);
        }

        if (handled) {
            _associatedPhrasesContextInUse = YES;
        }
        else {
            _associatedPhrasesContextInUse = NO;
            handled = _inputMethodContext->handleKey(&key, _readingText, _composingText, [OVModuleManager defaultManager].candidateService, [OVModuleManager defaultManager].loaderService);
        }
    }

    if (_composingText->isCommitted()) {
        string commitText = _composingText->composedCommittedText();

        // Toggling menu item does not deactive the current session, so the context may still exist after it's disabled, and hence the extra check with the preferences.
        if (_associatedPhrasesContext && [OVModuleManager defaultManager].associatedPhrasesAroundFilterEnabled) {
            OVTextBufferImpl tempReading;
            OVTextBufferImpl tempComposing;
            _associatedPhrasesContextInUse = _associatedPhrasesContext->handleDirectText(commitText, &tempReading, &tempComposing, [OVModuleManager defaultManager].candidateService, [OVModuleManager defaultManager].loaderService);

            if (tempComposing.isCommitted()) {
                _composingText->finishCommit();
                _composingText->setText(tempComposing.composedCommittedText());
                _composingText->commit();
            }
        }

        [self commitComposition:client];
        _composingText->finishCommit();
    }

    [self updateClientComposingBuffer:client];
    return handled;
}

- (void)handleInputMethodChange:(NSNotification *)notification
{
    _arrayShiftState.reset();
    [self cancelArraySymbolPanel];
    [self cancelArrayDateTime];
    _composingText->clear();
    _readingText->clear();

    if (_inputMethodContext) {
        _inputMethodContext->stopSession([OVModuleManager defaultManager].loaderService);
        delete _inputMethodContext;
        _inputMethodContext = 0;
    }

    NSAttributedString *emptyReading = [[NSAttributedString alloc] initWithString:@""];
    [_currentClient setMarkedText:emptyReading selectionRange:NSMakeRange(0, 0) replacementRange:NSMakeRange(NSNotFound, NSNotFound)];
    _composingText->commit();

    [self commitComposition:_currentClient];

    _composingText->clear();
    _readingText->clear();
    [OVModuleManager defaultManager].candidateService->resetAll();
    [[OVModuleManager defaultManager].toolTipWindowController.window orderOut:self];

    if (!_inputMethodContext && [OVModuleManager defaultManager].activeInputMethod) {
        _inputMethodContext = [OVModuleManager defaultManager].activeInputMethod->createContext();
    }

    if (_inputMethodContext) {
        _inputMethodContext->startSession([OVModuleManager defaultManager].loaderService);

        // update keyboard layout
        NSString *keyboardLayout = [[OVModuleManager defaultManager] alphanumericKeyboardLayoutForInputMethod:[OVModuleManager defaultManager].activeInputMethodIdentifier];
        [_currentClient overrideKeyboardWithKeyboardNamed:keyboardLayout];
    }
}

- (void)handleCandidateSelected:(NSNotification *)notification
{
    if (!_inputMethodContext) {
        return;
    }

    NSDictionary *dict = notification.userInfo;
    NSString *candidate = dict[OVOneDimensionalCandidatePanelImplSelectedCandidateStringKey];
    NSUInteger index = [dict[OVOneDimensionalCandidatePanelImplSelectedCandidateIndexKey] unsignedIntegerValue];

    OVModuleManager *manager = [OVModuleManager defaultManager];
    OVOneDimensionalCandidatePanel *panel = manager.candidateService->currentCandidatePanel();

    bool handled;
    if (_associatedPhrasesContextInUse) {
        handled = _associatedPhrasesContext->candidateSelected(manager.candidateService, string(candidate.UTF8String), (size_t)index, _readingText, _composingText, manager.loaderService);
        _associatedPhrasesContextInUse = NO;
    }
    else {
        handled = _inputMethodContext->candidateSelected(manager.candidateService, string(candidate.UTF8String), (size_t)index, _readingText, _composingText, manager.loaderService);
    }

    if (handled) {
        panel->hide();
        panel->cancelEventHandler();
    }
    else {
        manager.loaderService->beep();
        return;
    }

    if (_composingText->isCommitted()) {
        [self commitComposition:_currentClient];
        _composingText->finishCommit();
    }

    [self updateClientComposingBuffer:_currentClient];
}

- (void)updateClientComposingBuffer:(id)sender
{
    if (Array30RustIsSymbolMenu(_inputMethodContext) && _readingText->toolTipText().empty() && _composingText->toolTipText().empty())
        _readingText->showToolTip("D 日期／時間");
    OVTextBufferCombinator combinedText(_composingText, _readingText);
    NSAttributedString *attrString = combinedText.combinedAttributedString();
    NSRange selectionRange = combinedText.selectionRange();

    if (_composingText->shouldUpdate() || _readingText->shouldUpdate()) {

        [sender setMarkedText:attrString selectionRange:selectionRange replacementRange:NSMakeRange(NSNotFound, NSNotFound)];

        _composingText->finishUpdate();
        _readingText->finishUpdate();
    }

    NSUInteger cursorIndex = selectionRange.location;
    if (cursorIndex == attrString.length && cursorIndex) {
        cursorIndex--;
    }

    NSRect lineHeightRect = NSMakeRect(0.0, 0.0, 16.0, 16.0);
    @try {
        NSDictionary *attr = [sender attributesForCharacterIndex:cursorIndex lineHeightRectangle:&lineHeightRect];

        // fall back to index 0 if no attributes are reported at cursorIndex
        if (!attr.count) {
            [sender attributesForCharacterIndex:0 lineHeightRectangle:&lineHeightRect];
        }
    }
    @catch (NSException *exception) {
    }

    OVOneDimensionalCandidatePanelImpl *currentCandidatePanel = [OVModuleManager defaultManager].candidateService->currentCandidatePanel();

    currentCandidatePanel->setPanelOrigin(lineHeightRect.origin, lineHeightRect.size.height + 4.0);
    currentCandidatePanel->updateVisibility();

    string toolTipText = _readingText->toolTipText();
    if (!toolTipText.length()) {
        toolTipText = _composingText->toolTipText();
    }

    if (toolTipText.length()) {
        NSPoint toolTipOrigin = lineHeightRect.origin;
        BOOL fromTopLeft = YES;
        if (currentCandidatePanel->isVisible()) {
            toolTipOrigin.y += lineHeightRect.size.height + 4.0f;
            fromTopLeft = NO;
        }

        [[OVModuleManager defaultManager].toolTipWindowController showTooltip:@(toolTipText.c_str()) atPoint:toolTipOrigin];
        [[OVModuleManager defaultManager].toolTipWindowController.window orderFront:self];
    }
}

- (void)changeInputMethodAction:(id)sender
{
    NSMenuItem *item = sender[kIMKCommandMenuItemName];
    if (item) {
        NSString *identifier = item.representedObject;
        [[OVModuleManager defaultManager] selectInputMethod:identifier];
    }
}

- (void)toggleTraditionalToSimplifiedChineseFilterAction:(id)sender
{
    OVModuleManager *manager = [OVModuleManager defaultManager];
    manager.traditionalToSimplifiedChineseFilterEnabled = !manager.traditionalToSimplifiedChineseFilterEnabled;
    manager.simplifiedToTraditionalChineseFilterEnabled = NO;
}

- (void)toggleSimplifiedToTraditionalChineseFilterAction:(id)sender
{
    OVModuleManager *manager = [OVModuleManager defaultManager];
    manager.simplifiedToTraditionalChineseFilterEnabled = !manager.simplifiedToTraditionalChineseFilterEnabled;
    manager.traditionalToSimplifiedChineseFilterEnabled = NO;
}

- (void)toggleFullWidthToHalfWidthFilterAction:(id)sender
{
    OVModuleManager *manager = [OVModuleManager defaultManager];
    manager.fullWidthToHalfWidthFilterEnabled = !manager.fullWidthToHalfWidthFilterEnabled;
    manager.halfWidthToFullWidthFilterEnabled = NO;
}

- (void)toggleHalfWidthToFullWidthFilterAction:(id)sender
{
    OVModuleManager *manager = [OVModuleManager defaultManager];
    manager.halfWidthToFullWidthFilterEnabled = !manager.halfWidthToFullWidthFilterEnabled;
    manager.fullWidthToHalfWidthFilterEnabled = NO;
}

- (void)toggleAssociatedPhrasesAroundFilterEnabledAction:(id)sender
{
    OVModuleManager *manager = [OVModuleManager defaultManager];
    manager.associatedPhrasesAroundFilterEnabled = !manager.associatedPhrasesAroundFilterEnabled;
    [self startOrStopAssociatedPhrasesContext];
}

- (void)openUserGuideAction:(id)sender
{
    NSURL *url = [[NSBundle mainBundle] URLForResource:@"Usage" withExtension:@"html"];
    if (url) [[NSWorkspace sharedWorkspace] openURL:url];
}

- (void)showAboutAction:(id)sender
{
    [(AppDelegate *)NSApp.delegate showArrayAbout];
    [[NSApplication sharedApplication] activateIgnoringOtherApps:YES];
}

- (void)startOrStopAssociatedPhrasesContext
{
    if (!_associatedPhrasesContext && [OVModuleManager defaultManager].associatedPhrasesModule && [OVModuleManager defaultManager].associatedPhrasesAroundFilterEnabled) {
        _associatedPhrasesContext = [OVModuleManager defaultManager].associatedPhrasesModule->createContext();
        _associatedPhrasesContext->startSession([OVModuleManager defaultManager].loaderService);
    }
    else if (_associatedPhrasesContext && ![OVModuleManager defaultManager].associatedPhrasesAroundFilterEnabled) {
        [self stopAssociatedPhrasesContext];
    }
    _associatedPhrasesContextInUse = NO;
}

- (void)stopAssociatedPhrasesContext
{
    if (!_associatedPhrasesContext) {
        return;
    }

    _associatedPhrasesContext->stopSession([OVModuleManager defaultManager].loaderService);
    delete _associatedPhrasesContext;
    _associatedPhrasesContext = 0;
    _associatedPhrasesContextInUse = NO;
}

@end
