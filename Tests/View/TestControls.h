/* +[NSTextField labelWithString:] and +[NSButton buttonWithTitle:target:action:]
   for the view tests. gnustep-gui 0.32.0 (Debian 13's) doesn't declare
   them, so on GNUstep these build the same controls by hand; on Cocoa
   they are the real methods. */
#import <AppKit/AppKit.h>

static inline NSTextField *TestLabel(NSString *s)
{
#ifdef GNUSTEP
  NSTextField *t = [[NSTextField alloc] initWithFrame: NSZeroRect];
  [t setStringValue: s ? s : @""];
  [t setEditable: NO];
  [t setSelectable: NO];
  [t setBezeled: NO];
  [t setBordered: NO];
  [t setDrawsBackground: NO];
  [t sizeToFit];
  return t;
#else
  return [NSTextField labelWithString: s];
#endif
}

static inline NSButton *TestButton(NSString *title)
{
#ifdef GNUSTEP
  NSButton *b = [[NSButton alloc] initWithFrame: NSZeroRect];
  [b setTitle: title];
  [b setButtonType: NSMomentaryPushInButton];
  [b setBezelStyle: NSRoundedBezelStyle];
  [b sizeToFit];
  return b;
#else
  return [NSButton buttonWithTitle: title target: nil action: NULL];
#endif
}
