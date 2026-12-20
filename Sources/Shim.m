#import "Shim.h"
#import <ApplicationServices/ApplicationServices.h>
#import <dlfcn.h>

// Private AppKit & DFRFoundation APIs (same ones MTMR / Pock use). Resolved at runtime,
// so macOS changes never break compilation or crash at launch.
@interface NSTouchBar (TLPrivate)
+ (void)presentSystemModalTouchBar:(NSTouchBar *)touchBar placement:(long long)placement systemTrayItemIdentifier:(nullable NSTouchBarItemIdentifier)identifier;
+ (void)presentSystemModalFunctionBar:(NSTouchBar *)touchBar placement:(long long)placement systemTrayItemIdentifier:(nullable NSTouchBarItemIdentifier)identifier;
+ (void)dismissSystemModalTouchBar:(NSTouchBar *)touchBar;
+ (void)dismissSystemModalFunctionBar:(NSTouchBar *)touchBar;
@end

@interface NSTouchBarItem (TLPrivate)
+ (void)addSystemTrayItem:(NSTouchBarItem *)item;
+ (void)removeSystemTrayItem:(NSTouchBarItem *)item;
@end

static void *TLDFRHandle(void) {
    static void *h = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        h = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_LAZY);
    });
    return h;
}

void TLPresent(NSTouchBar *bar, NSInteger placement, NSString * _Nullable trayID) {
    void *h = TLDFRHandle();
    if (h) {
        void (*closeBox)(BOOL) = (void (*)(BOOL))dlsym(h, "DFRSystemModeShowsCloseBoxWhenFrontMost");
        if (closeBox) closeBox(NO);
    }
    SEL a = @selector(presentSystemModalTouchBar:placement:systemTrayItemIdentifier:);
    SEL b = @selector(presentSystemModalFunctionBar:placement:systemTrayItemIdentifier:);
    if ([NSTouchBar respondsToSelector:a]) {
        [NSTouchBar presentSystemModalTouchBar:bar placement:(long long)placement systemTrayItemIdentifier:trayID];
    } else if ([NSTouchBar respondsToSelector:b]) {
        [NSTouchBar presentSystemModalFunctionBar:bar placement:(long long)placement systemTrayItemIdentifier:trayID];
    } else {
        NSLog(@"TouchLyrics: no system-modal Touch Bar API found on this macOS version");
    }
}

void TLDismiss(NSTouchBar *bar) {
    SEL a = @selector(dismissSystemModalTouchBar:);
    SEL b = @selector(dismissSystemModalFunctionBar:);
    if ([NSTouchBar respondsToSelector:a]) [NSTouchBar dismissSystemModalTouchBar:bar];
    else if ([NSTouchBar respondsToSelector:b]) [NSTouchBar dismissSystemModalFunctionBar:bar];
}

void TLRegisterTrayItem(NSTouchBarItem *item, NSString *trayID) {
    SEL addSel = @selector(addSystemTrayItem:);
    if ([NSTouchBarItem respondsToSelector:addSel]) {
        [NSTouchBarItem addSystemTrayItem:item];
    }
    void *h = TLDFRHandle();
    if (h) {
        void (*setPresence)(CFStringRef, BOOL) = (void (*)(CFStringRef, BOOL))dlsym(h, "DFRElementSetControlStripPresenceForIdentifier");
        if (setPresence) setPresence((__bridge CFStringRef)trayID, YES);
    }
}

void TLUnregisterTrayItem(NSTouchBarItem *item, NSString *trayID) {
    void *h = TLDFRHandle();
    if (h) {
        void (*setPresence)(CFStringRef, BOOL) = (void (*)(CFStringRef, BOOL))dlsym(h, "DFRElementSetControlStripPresenceForIdentifier");
        if (setPresence) setPresence((__bridge CFStringRef)trayID, NO);
    }
    SEL remSel = @selector(removeSystemTrayItem:);
    if ([NSTouchBarItem respondsToSelector:remSel]) {
        [NSTouchBarItem removeSystemTrayItem:item];
    }
}

CGSize TLTouchBarScreenSize(void) {
    void *h = TLDFRHandle();
    if (h) {
        CGSize (*getSize)(void) = (CGSize (*)(void))dlsym(h, "DFRGetScreenSize");
        if (getSize) {
            CGSize s = getSize();
            if (s.width > 100 && s.height >= 20) return s;
        }
    }
    return CGSizeMake(1085, 30);
}

OSStatus TLCheckAutomationPermission(NSString *bundleID, BOOL askUser) {
    const char *bid = [bundleID UTF8String];
    if (!bid) return -1;
    AEAddressDesc desc;
    OSStatus createErr = AECreateDesc(typeApplicationBundleID, bid, strlen(bid), &desc);
    if (createErr != noErr) return createErr;
    OSStatus status = AEDeterminePermissionToAutomateTarget(&desc, typeWildCard, typeWildCard, askUser);
    AEDisposeDesc(&desc);
    return status;
}
