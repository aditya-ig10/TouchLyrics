#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN
/// Presents `bar` as a system-modal Touch Bar (stays up even when other apps are frontmost).
/// `placement`: 1 = full Touch Bar (covers Control Strip), 0 = app region alongside Control Strip.
void TLPresent(NSTouchBar *bar, NSInteger placement, NSString * _Nullable trayID);
void TLDismiss(NSTouchBar *bar);

/// Registers / removes a Control Strip tray button so users can toggle TouchLyrics from the Touch Bar.
void TLRegisterTrayItem(NSTouchBarItem *item, NSString *trayID);
void TLUnregisterTrayItem(NSTouchBarItem *item, NSString *trayID);

/// Returns the Touch Bar screen size reported by DFRFoundation (fallback 1085x30).
CGSize TLTouchBarScreenSize(void);

/// Checks or requests Automation permission for a target bundle ID (`noErr` = 0, `-1743` = denied, `-1744` = prompt needed, `-600` = not running).
OSStatus TLCheckAutomationPermission(NSString *bundleID, BOOL askUser);
NS_ASSUME_NONNULL_END
