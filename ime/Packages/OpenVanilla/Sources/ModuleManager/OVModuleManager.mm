//
// OVModuleManager.mm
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

#import "OVModuleManager.h"
#import <set>
#import "OVLoaderServiceImpl.h"
#import "OVPlistBackedKeyValueMapImpl.h"

@import OpenVanillaImpl;
@import TooltipUI;
@import OVAFAssociatedPhrases;
@import OVIMArray;

extern NSString *const OVModuleManagerDidReloadNotification = @"OVModuleManagerDidReloadNotification";
extern NSString *const OVModuleManagerDidUpdateActiveInputMethodNotification = @"OVModuleManagerDidUpdateActiveInputMethodNotification";

using namespace OpenVanilla;

static string InputMethodConfigIdentifier(const string &identifier) {
    if (identifier.find(".") != string::npos) {
        return identifier;
    }

    return string("local.array30.RustTrial.module.") + identifier;
}

@interface OVModuleManager ()
{
    NSMutableArray <NSString *> *_inputMethodIdentifiers;
}


- (BOOL)canSelectInputMethod:(NSString *)identifier;

- (void)handleLocaleChangeNotification:(NSNotification *)aNotification;

@property (assign) OVInputMethodMap *inputMethodMap;
@end

@implementation OVModuleManager
@dynamic activeInputMethodIdentifier;
@dynamic sharedAlphanumericKeyboardLayoutIdentifier;

- (NSArray *)inputMethodIdentifiers
{
    return _inputMethodIdentifiers;
}

+ (OVModuleManager *)defaultManager
{
    static OVModuleManager *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[OVModuleManager alloc] init];
    });

    return instance;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _loaderService = new OVLoaderServiceImpl;
        _candidateService = new OVCandidateServiceImpl(_loaderService);
        _toolTipWindowController = [[OVToolTipWindowController alloc] init];
        _inputMethodMap = new OVInputMethodMap;
        _inputMethodIdentifiers = [[NSMutableArray alloc] init];
        _currentLocale = @"en";

        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(handleLocaleChangeNotification:) name:NSCurrentLocaleDidChangeNotification object:nil];
        _loaderService->setCurrentLocale(_currentLocale.UTF8String);

        // populate default settings; input method identifier and font name can take care of themselves

        NSUserDefaults *userDefaults = [NSUserDefaults standardUserDefaults];
        if (![userDefaults objectForKey:OVCandidateListStyleNameKey]) {
            [userDefaults setObject:OVDefaultCandidateListStyleName forKey:OVCandidateListStyleNameKey];
        }

        if (![userDefaults objectForKey:OVCandidateListTextSizeKey]) {
            [userDefaults setInteger:OVDefaultCandidateListTextSize forKey:OVCandidateListTextSizeKey];
        }

        if (![userDefaults objectForKey:OVMakeSoundFeedbackOnInputErrorKey]) {
            [userDefaults setBool:YES forKey:OVMakeSoundFeedbackOnInputErrorKey];
        }

    }
    return self;
}

- (void)dealloc
{
    delete _loaderService;
    delete _candidateService;


    for (OVInputMethodMap::iterator i = _inputMethodMap->begin(), e = _inputMethodMap->end(); i != e; ++i) {
        delete (*i).second;
    }
    delete _inputMethodMap;
    delete _associatedPhrasesModule;

}

- (void)selectInputMethod:(NSString *)identifier
{
    OVInputMethod *chosenInputMethod = 0;
    if (identifier.length) {
        OVInputMethodMap::const_iterator f = _inputMethodMap->find(identifier.UTF8String);
        if (f != _inputMethodMap->end()) {
            chosenInputMethod = (*f).second;
        }
    }

    [[NSUserDefaults standardUserDefaults] synchronize];
    if (!chosenInputMethod) {
        _activeInputMethod = 0;
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:OVActiveInputMethodIdentifierKey];
        [[NSNotificationCenter defaultCenter] postNotificationName:OVModuleManagerDidUpdateActiveInputMethodNotification object:self];
    }
    else {
        OVPlistBackedKeyValueMapImpl kvmi((__bridge CFStringRef)identifier);
        OVKeyValueMap kvm(&kvmi);
        chosenInputMethod->loadConfig(&kvm, _loaderService);
        chosenInputMethod->saveConfig(&kvm, _loaderService);
        if (chosenInputMethod != _activeInputMethod) {
            _activeInputMethod = chosenInputMethod;
            [[NSUserDefaults standardUserDefaults] setObject:identifier forKey:OVActiveInputMethodIdentifierKey];
            [[NSNotificationCenter defaultCenter] postNotificationName:OVModuleManagerDidUpdateActiveInputMethodNotification object:self];
        }
    }
}

- (NSString *)localizedInputMethodName:(NSString *)identifier
{
    OVInputMethodMap::const_iterator f = _inputMethodMap->find(identifier.UTF8String);
    if (f != _inputMethodMap->end()) {
        OVInputMethod *inputMethod = (*f).second;
        string locale = self.currentLocale.UTF8String;
        string localizedName = inputMethod->localizedName(locale);
        NSString *result = @(localizedName.c_str());
        return result;
    }
    else {
        return nil;
    }
}

- (void)reload
{
    [_inputMethodIdentifiers removeAllObjects];

    for (OVInputMethodMap::iterator i = _inputMethodMap->begin(), e = _inputMethodMap->end(); i != e; ++i) {
        delete (*i).second;
    }

    _activeInputMethod = 0;
    _inputMethodMap->clear();

    NSString *arrayTableRoot = [[NSBundle mainBundle].resourcePath stringByAppendingPathComponent:@"DataTables"];
    OVInputMethod *inputMethod = new OpenVanilla::OVIMArray(arrayTableRoot.UTF8String);
    OVPathInfo arrayInfo;
    if (inputMethod->initialize(&arrayInfo, self.loaderService)) {
        NSString *identifier = @(inputMethod->identifier().c_str());
        _inputMethodMap->operator[](inputMethod->identifier()) = inputMethod;
        [_inputMethodIdentifiers addObject:identifier];
    } else {
        delete inputMethod;
    }
    // reload can be requested again when the preferences window becomes active.
    delete _associatedPhrasesModule;
    _associatedPhrasesModule = nullptr;

    OVPathInfo info;
    NSString *associatedPhraseTable = [[NSBundle mainBundle].resourcePath stringByAppendingPathComponent:@"DataTables/AssociatedPhrases/associated-phrases.cin"];
    _associatedPhrasesModule = new OVAFAssociatedPhrases(associatedPhraseTable.UTF8String);
    bool result = _associatedPhrasesModule->initialize(&info, self.loaderService);
    if (!result) {
        delete _associatedPhrasesModule;
        _associatedPhrasesModule = 0;
    }

    [self handleLocaleChangeNotification:nil];
    [self synchronizeActiveInputMethodSettings];

    [[NSNotificationCenter defaultCenter] postNotificationName:OVModuleManagerDidReloadNotification object:self];
}

- (void)synchronizeAroundFilterSettings
{
    if (!_associatedPhrasesModule) {
        return;
    }

    NSString *identifier = @(_associatedPhrasesModule->identifier().c_str());
    OVPlistBackedKeyValueMapImpl kvmi((__bridge CFStringRef)identifier);
    OVKeyValueMap kvm(&kvmi);
    _associatedPhrasesModule->loadConfig(&kvm, _loaderService);
    _associatedPhrasesModule->saveConfig(&kvm, _loaderService);
}

- (void)synchronizeActiveInputMethodSettings
{
    [[NSUserDefaults standardUserDefaults] synchronize];
    NSString *activeInputMethodIdentifier = [[NSUserDefaults standardUserDefaults] stringForKey:OVActiveInputMethodIdentifierKey];

    if ([self canSelectInputMethod:activeInputMethodIdentifier]) {
        [self selectInputMethod:activeInputMethodIdentifier];
    }
    else {
        // default input method
        if ([self canSelectInputMethod:OVDefaultInputMethodIdentifier]) {
            [self selectInputMethod:OVDefaultInputMethodIdentifier];
        }
        else {
            [[NSUserDefaults standardUserDefaults] removeObjectForKey:OVActiveInputMethodIdentifierKey];
        }
    }

    [self synchronizeAroundFilterSettings];

    NSString *candidateFontName = [[NSUserDefaults standardUserDefaults] stringForKey:OVCandidateTextFontNameKey];
    NSInteger candidateFontSize = [[NSUserDefaults standardUserDefaults] integerForKey:OVCandidateListTextSizeKey];

    if (candidateFontSize < OVMinCandidateListTextSize) {
        candidateFontSize = OVMinCandidateListTextSize;
    }
    else if (candidateFontSize > OVMaxCandidateListTextSize) {
        candidateFontSize = OVMaxCandidateListTextSize;
    }

    _candidateService->applyFontSettings(candidateFontName, candidateFontSize);

    NSString *candidateStyle = [[NSUserDefaults standardUserDefaults] stringForKey:OVCandidateListStyleNameKey];
    if (![candidateStyle isEqual:OVHorizontalCandidateListStyleName]) {
        _candidateService->useVerticalCandidatePanel();
    }
    else {
        _candidateService->useHorizontalCandidatePanel();
    }
}

- (void)writeOutActiveInputMethodSettings
{
    if (_activeInputMethod) {
        OVPlistBackedKeyValueMapImpl kvmi((__bridge CFStringRef)self.activeInputMethodIdentifier);
        OVKeyValueMap kvm(&kvmi);
        _activeInputMethod->saveConfig(&kvm, _loaderService);
    }
}

- (NSString *)alphanumericKeyboardLayoutForInputMethod:(NSString *)identifier
{
    if (!identifier) {
        return self.sharedAlphanumericKeyboardLayoutIdentifier;
    }

    OVInputMethodMap::const_iterator f = _inputMethodMap->find(identifier.UTF8String);
    if (f == _inputMethodMap->end()) {
        return self.sharedAlphanumericKeyboardLayoutIdentifier;
    }

    NSString *layout = nil;
    id obj = (__bridge id)CFPreferencesCopyAppValue((CFStringRef)OVAlphanumericKeyboardLayoutKey, (CFStringRef)identifier);

    if (obj) {
        layout = obj;
        if (![layout isKindOfClass:[NSString class]]) {
            layout = nil;
        }
    }

    return layout ? layout : self.sharedAlphanumericKeyboardLayoutIdentifier;
}

- (NSString *)filteredStringWithString:(NSString *)input
{
    if (!input.length) {
        return input;
    }

    NSString *converted = input;

    if (self.traditionalToSimplifiedChineseFilterEnabled) {
        NSString *result = [converted stringByApplyingTransform:@"Hant-Hans" reverse:NO];
        if (result) {
            converted = result;
        }
    }
    else if (self.simplifiedToTraditionalChineseFilterEnabled) {
        NSString *result = [converted stringByApplyingTransform:@"Hans-Hant" reverse:NO];
        if (result) {
            converted = result;
        }
    }

    if (self.fullWidthToHalfWidthFilterEnabled) {
        NSString *result = [converted stringByApplyingTransform:NSStringTransformFullwidthToHalfwidth reverse:NO];
        if (result) {
            converted = result;
        }
    }
    else if (self.halfWidthToFullWidthFilterEnabled) {
        NSString *result = [converted stringByApplyingTransform:NSStringTransformFullwidthToHalfwidth reverse:YES];
        if (result) {
            converted = result;
        }
    }

    return converted;
}

#pragma mark - Properties

- (NSString *)activeInputMethodIdentifier
{
    if (!_activeInputMethod) {
        return nil;
    }

    string identifier = InputMethodConfigIdentifier(_activeInputMethod->identifier());
    return @(identifier.c_str());
}

- (NSString *)sharedAlphanumericKeyboardLayoutIdentifier
{

    NSString *layout = [[NSUserDefaults standardUserDefaults] stringForKey:OVAlphanumericKeyboardLayoutKey];
    return layout ? layout : OVDefaultAlphanumericKeyboardLayoutIdentifier;
}

- (void)setSharedAlphanumericKeyboardLayoutIdentifier:(NSString *)sharedAlphanumericKeyboardLayoutIdentifier
{
    [[NSUserDefaults standardUserDefaults] setObject:sharedAlphanumericKeyboardLayoutIdentifier forKey:OVAlphanumericKeyboardLayoutKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (BOOL)fallbackToSharedAlphanumericKeyboardLayoutWhenShiftPressed
{
    BOOL flag = [[NSUserDefaults standardUserDefaults] boolForKey:OVFallbackToAlphanumericKeyboardLayoutOnShiftKey];
    return flag;
}

- (void)setFallbackToSharedAlphanumericKeyboardLayoutWhenShiftPressed:(BOOL)flag
{
    [[NSUserDefaults standardUserDefaults] setBool:flag forKey:OVFallbackToAlphanumericKeyboardLayoutOnShiftKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (BOOL)traditionalToSimplifiedChineseFilterEnabled
{
    return [[NSUserDefaults standardUserDefaults] boolForKey:OVTraditionalToSimplifiedChineseFilterEnabledKey];
}

- (void)setTraditionalToSimplifiedChineseFilterEnabled:(BOOL)traditionalToSimplifiedChineseFilterEnabled
{
    [[NSUserDefaults standardUserDefaults] setBool:traditionalToSimplifiedChineseFilterEnabled forKey:OVTraditionalToSimplifiedChineseFilterEnabledKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (BOOL)simplifiedToTraditionalChineseFilterEnabled
{
    return [[NSUserDefaults standardUserDefaults] boolForKey:OVSimplifiedToTraditionalChineseFilterEnabledKey];
}

- (void)setSimplifiedToTraditionalChineseFilterEnabled:(BOOL)simplifiedToTraditionalChineseFilterEnabled
{
    [[NSUserDefaults standardUserDefaults] setBool:simplifiedToTraditionalChineseFilterEnabled forKey:OVSimplifiedToTraditionalChineseFilterEnabledKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (BOOL)fullWidthToHalfWidthFilterEnabled
{
    return [[NSUserDefaults standardUserDefaults] boolForKey:OVFullWidthToHalfWidthFilterEnabledKey];
}

- (void)setFullWidthToHalfWidthFilterEnabled:(BOOL)fullWidthToHalfWidthFilterEnabled
{
    [[NSUserDefaults standardUserDefaults] setBool:fullWidthToHalfWidthFilterEnabled forKey:OVFullWidthToHalfWidthFilterEnabledKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (BOOL)halfWidthToFullWidthFilterEnabled
{
    return [[NSUserDefaults standardUserDefaults] boolForKey:OVHalfWidthToFullWidthFilterEnabledKey];
}

- (void)setHalfWidthToFullWidthFilterEnabled:(BOOL)halfWidthToFullWidthFilterEnabled
{
    [[NSUserDefaults standardUserDefaults] setBool:halfWidthToFullWidthFilterEnabled forKey:OVHalfWidthToFullWidthFilterEnabledKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (BOOL)associatedPhrasesAroundFilterEnabled
{
    return [[NSUserDefaults standardUserDefaults] boolForKey:OVAssociatedPhrasesAroundFilterEnabledKey];
}

- (void)setAssociatedPhrasesAroundFilterEnabled:(BOOL)associatedPhrasesAroundFilterEnabled
{
    [[NSUserDefaults standardUserDefaults] setBool:associatedPhrasesAroundFilterEnabled forKey:OVAssociatedPhrasesAroundFilterEnabledKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (NSArray *)excludedIdentifiers
{
    NSArray *array = [[NSUserDefaults standardUserDefaults] objectForKey:OVExcludedInputMethodIdentifiersKey];
    if (![array isKindOfClass:[NSArray class]]) {
        array = [NSArray array];
    }
    return array;
}

- (void)setExcludedIdentifiers:(NSArray *)array
{
    [[NSUserDefaults standardUserDefaults] setObject:array forKey:OVExcludedInputMethodIdentifiersKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

#pragma mark - Private Methods

- (BOOL)canSelectInputMethod:(NSString *)identifier
{
    if (identifier.length) {
        OVInputMethodMap::const_iterator f = _inputMethodMap->find(identifier.UTF8String);
        if (f != _inputMethodMap->end()) {
            return YES;
        }
    }

    return NO;
}

- (void)handleLocaleChangeNotification:(NSNotification *)aNotification
{
    NSArray *tags = [NSLocale preferredLanguages];

    if (tags.count) {
        self.currentLocale = tags[0];
        _loaderService->setCurrentLocale(self.currentLocale.UTF8String);
    }
}
@end
