/* Every control in the pack gallery works from the keyboard, as
   password-manager checked by hand: each document in Tests/Packs/gallery
   is loaded in a window and swept.
   - reachable: every enabled, visible control that takes focus (buttons,
     switches, checkboxes, segmented controls, sliders, popups, text
     fields) is in the Tab loop, which goes round to where it started;
   - the ring: on GNUstep, Trellis's focus ring is on the focused control
     after each Tab, unless it shows its own focus (a flat button's ring,
     a split view's divider, a text view's caret), and not clipped by
     the box around the control;
   - operable: Space presses a focused button (its action runs or its
     state changes); Right (Left right to left) moves a segmented control's selection or
     keyboard mark and Space then picks it; Right changes a slider.
   On macOS, controls other than text fields are expected only with Full
   Keyboard Access on, as AppKit makes them Tab stops only then.
   Popups are reached but not opened (a menu would hold the run loop).
   KS_VERBOSE=1 lists every stop. Prints KEYBOARDSWEEP OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

#ifdef GNUSTEP
NSView *TRFocusRingTarget(NSWindow *w);
#endif

@interface Owner : NSObject { @public int actions; }
@property (nonatomic, strong) id confirmDelete, saved;   /* form-dialog's outlets */
@end
@implementation Owner
- (void)noop:(id)sender { (void)sender; actions++; }
@end

/* The actions the gallery's documents name (action="x:"), each counted. */
static void AddActions(NSString *dir, NSArray *files)
{
  NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern: @"action=\"([A-Za-z0-9_]+:)\"" options: 0 error: NULL];
  for (NSString *f in files)
    {
      NSString *src = [NSString stringWithContentsOfFile: [dir stringByAppendingPathComponent: f] encoding: NSUTF8StringEncoding error: NULL];
      if (src == nil) continue;
      for (NSTextCheckingResult *m in [re matchesInString: src options: 0 range: NSMakeRange(0, [src length])])
        {
          SEL sel = NSSelectorFromString([src substringWithRange: [m rangeAtIndex: 1]]);
          if (![Owner instancesRespondToSelector: sel])
            class_addMethod([Owner class], sel, imp_implementationWithBlock(^(id o, id sender) { (void)sender; ((Owner *)o)->actions++; }), "v@:@");
        }
    }
}

static void Turn(void)
{
  for (int i = 0; i < 2; i++)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]];
}

static NSString *Name(NSView *v)
{
  NSString *ident = [v respondsToSelector: @selector(identifier)] ? (NSString *)[v performSelector: @selector(identifier)] : nil;
  NSString *title = [v respondsToSelector: @selector(title)] ? [(id)v title] : nil;
  if (![title isKindOfClass: [NSString class]]) title = nil;
  if ([v isKindOfClass: [NSTextField class]] && [title length] == 0) title = [(NSTextField *)v placeholderString];
  return [NSString stringWithFormat: @"%@%@%@", NSStringFromClass([v class]),
          [ident length] ? [NSString stringWithFormat: @" #%@", ident] : @"",
          [title length] ? [NSString stringWithFormat: @" \"%@\"", title] : @""];
}

/* Controls a keyboard user must reach. */
static BOOL Interactive(NSView *v)
{
  if ([v isHiddenOrHasHiddenAncestor] || NSIsEmptyRect([v visibleRect])) return NO;
  if (![v isKindOfClass: [NSControl class]] || ![(NSControl *)v isEnabled]) return NO;
  if ([v isKindOfClass: [NSTextField class]])
    return [(NSTextField *)v isEditable];
#ifndef GNUSTEP
  /* macOS: buttons and other controls are Tab stops only with Full
     Keyboard Access on (System Settings, Keyboard navigation). */
  if (![NSApp isFullKeyboardAccessEnabled]) return NO;
#endif
  if ([v isKindOfClass: [NSButton class]] || [v isKindOfClass: [NSSegmentedControl class]]
      || [v isKindOfClass: [NSSlider class]] || [v isKindOfClass: [NSStepper class]])
    return YES;
  return NO;
}
static void Collect(NSView *v, NSMutableArray *out)
{
  if ([v isHidden]) return;
  if (Interactive(v)) { [out addObject: v]; return; }
  for (NSView *s in [v subviews]) Collect(s, out);
}

/* The control behind the first responder (a field editor's text field). */
static NSView *Focused(NSWindow *w)
{
  id fr = [w firstResponder];
  if ([fr isKindOfClass: [NSTextView class]] && [(NSTextView *)fr isFieldEditor])
    {
      id d = [(NSTextView *)fr delegate];
      if ([d isKindOfClass: [NSView class]]) return d;
    }
  return [fr isKindOfClass: [NSView class]] ? fr : nil;
}

#ifdef GNUSTEP
/* Controls that show their own focus: a flat button's cell draws its
   ring, a split view its focused divider, a text view its caret. */
static BOOL DrawsOwnFocus(NSView *v)
{
  if ([v isKindOfClass: [NSTextView class]] || [v isKindOfClass: [NSTextField class]]) return YES;
  if ([v isKindOfClass: NSClassFromString(@"TRSplitView")]) return YES;
  if ([v isKindOfClass: [NSButton class]] && [[(NSButton *)v cell] isKindOfClass: NSClassFromString(@"TRFlatButtonCell")]) return YES;
  return NO;
}
#endif

#ifdef GNUSTEP
/* Trellis's ring view, if shown, and whether its superview clips it. */
static NSView *FindRing(NSView *v)
{
  if ([NSStringFromClass([v class]) isEqualToString: @"TRFocusRingView"]) return v;
  for (NSView *s in [v subviews]) { NSView *r = FindRing(s); if (r) return r; }
  return nil;
}
#endif

static NSEvent *Key(NSWindow *w, NSString *chars, unsigned short code, NSEventType type)
{
  return [NSEvent keyEventWithType: type location: NSZeroPoint modifierFlags: 0 timestamp: 0
                      windowNumber: [w windowNumber] context: nil characters: chars
       charactersIgnoringModifiers: chars isARepeat: NO keyCode: code];
}
static void Press(NSWindow *w, NSString *chars, unsigned short code)
{
  /* GNUstep's button tracks a Space press until its key-up: queue it. */
  [NSApp postEvent: Key(w, chars, code, NSKeyUp) atStart: NO];
  [w sendEvent: Key(w, chars, code, NSKeyDown)];
  NSEvent *e;
  while ((e = [NSApp nextEventMatchingMask: NSKeyUpMask untilDate: [NSDate distantPast]
                                    inMode: NSDefaultRunLoopMode dequeue: YES]) != nil)
    [w sendEvent: e];
}
static NSString *Space(void) { return @" "; }
static NSString *Left(void) { unichar c = NSLeftArrowFunctionKey; return [NSString stringWithCharacters: &c length: 1]; }
static NSString *Right(void) { unichar c = NSRightArrowFunctionKey; return [NSString stringWithCharacters: &c length: 1]; }

static void Sweep(NSString *path)
{
  NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];
  Owner *o = [Owner new];
  NSError *err = nil;
  TRMarkupDocument *doc = [TRMarkupDocument documentWithContentsOfFile: path error: &err];
  TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: o options: nil error: &err] : nil;
  if (root == nil) { printf("FAIL %s: load: %s\n", [name UTF8String], [[err localizedDescription] UTF8String]); gFail++; return; }
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1100, 820)
                                            styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: root];
  [root layoutTrellis];
  [w makeKeyAndOrderFront: nil];
  [w display];
  Turn();

  NSMutableArray *want = [NSMutableArray array];
  Collect(root, want);

  /* The Tab loop, from no focus. */
  [w makeFirstResponder: nil];
  NSMutableArray *stops = [NSMutableArray array];
  NSMutableArray *ringMissing = [NSMutableArray array];
  BOOL closed = NO;
  for (int i = 0; i < 400; i++)
    {
      /* The Tab key, as a user presses it (from a text field, its field
         editor ends editing and moves on). */
      if ([w firstResponder] == w || [w firstResponder] == nil) [w selectNextKeyView: nil];
      else Press(w, @"\t", 23);
      Turn();
      NSView *f = Focused(w);
      if (f == nil) break;
      if ([stops count] && f == stops[0]) { closed = YES; break; }
      if ([stops containsObject: f]) break;
      [stops addObject: f];
#ifdef GNUSTEP
      if (!DrawsOwnFocus(f) && ![[w firstResponder] isKindOfClass: [NSTextView class]])
        {
          NSView *t = TRFocusRingTarget(w);
          NSView *ringView = FindRing([w contentView]);
          if (!(t == f || [f isDescendantOf: t] || [t isDescendantOf: f])) [ringMissing addObject: Name(f)];
          else if (ringView && !NSContainsRect([[ringView superview] bounds], [ringView frame]))
            [ringMissing addObject: [Name(f) stringByAppendingString: @" (clipped by its box)"]];
        }
#endif
      if (getenv("KS_VERBOSE")) printf("     %s stop %d: %s\n", [name UTF8String], i, [Name(f) UTF8String]);
    }

  NSMutableArray *missing = [NSMutableArray array];
  for (NSView *v in want)
    {
      BOOL in = NO;
      for (NSView *s in stops) if (s == v || [s isDescendantOf: v]) { in = YES; break; }
      if (!in) [missing addObject: Name(v)];
    }
  char what[600];
  snprintf(what, sizeof what, "%s: all %lu controls are in the Tab loop%s%s", [name UTF8String], (unsigned long)[want count],
           [missing count] ? "; missing: " : "", [[missing componentsJoinedByString: @", "] UTF8String]);
  Expect(what, [missing count] == 0);
  snprintf(what, sizeof what, "%s: the Tab loop goes round (%lu stops)", [name UTF8String], (unsigned long)[stops count]);
  Expect(what, closed || [stops count] == 0);
#ifdef GNUSTEP
  snprintf(what, sizeof what, "%s: the ring is on each focused control%s%s", [name UTF8String],
           [ringMissing count] ? "; not on: " : "", [[ringMissing componentsJoinedByString: @", "] UTF8String]);
  Expect(what, [ringMissing count] == 0);
#endif

  /* Operable. */
  NSMutableArray *dead = [NSMutableArray array];
  for (NSView *v in stops)
    {
      if ([v isHiddenOrHasHiddenAncestor] || ![v window]) continue;
      if ([v isKindOfClass: [NSPopUpButton class]] || [v isKindOfClass: [NSTextField class]]) continue;
      [w makeFirstResponder: v];
      Turn();
      if (Focused(w) != v) { [dead addObject: [Name(v) stringByAppendingString: @" (won't take focus)"]]; continue; }
      int before = o->actions;
      if ([v isKindOfClass: [NSSegmentedControl class]])
        {
          NSSegmentedControl *sc = (NSSegmentedControl *)v;
          NSInteger sel = [sc selectedSegment];
          /* Forward: Right, or Left right to left (Right moves to the
             start there, and the first item is often the selected one). */
          Press(w, [sc tr_isRightToLeft] ? Left() : Right(), [sc tr_isRightToLeft] ? 113 : 114);
          Press(w, Space(), 65);
          Turn();
          if ([sc selectedSegment] == sel && o->actions == before && [sc segmentCount] > 1)
            [dead addObject: [Name(v) stringByAppendingString: @" (Right, Space)"]];
        }
      else if ([v isKindOfClass: [NSSlider class]])
        {
          double val = [(NSSlider *)v doubleValue];
          Press(w, Right(), 114);
          Turn();
          if ([(NSSlider *)v doubleValue] == val && [(NSSlider *)v doubleValue] < [(NSSlider *)v maxValue])
            [dead addObject: [Name(v) stringByAppendingString: @" (Right)"]];
        }
      else if ([v isKindOfClass: [NSButton class]])
        {
          NSInteger st = [[(NSButton *)v cell] integerValue];
          Press(w, Space(), 65);
          Turn();
          if ([[(NSButton *)v cell] integerValue] == st && o->actions == before)
            [dead addObject: [Name(v) stringByAppendingString: @" (Space)"]];
          /* A press can show a dialog or swap content: put the window back. */
          if ([v window] != w) break;
        }
    }
  snprintf(what, sizeof what, "%s: each focused control works from the keyboard%s%s", [name UTF8String],
           [dead count] ? "; not: " : "", [[dead componentsJoinedByString: @", "] UTF8String]);
  Expect(what, [dead count] == 0);
  /* Close, not just order out: gnustep-gui before 0.33.0 drops a toolbar
     window's validation entry only when the window closes, and a window
     with a header toolbar released without closing left a dangling entry
     that the next toolbar window's teardown retained (a crash at exit). */
  [w close];
}

int main(int argc, const char **argv)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSString *dir = @"Tests/Packs/gallery";
      NSArray *files = [[[NSFileManager defaultManager] contentsOfDirectoryAtPath: dir error: NULL]
                         sortedArrayUsingSelector: @selector(compare:)];
      AddActions(dir, files);
      int n = 0;
      for (NSString *f in files)
        {
          if (![[f pathExtension] isEqualToString: @"trellis"]) continue;
          if (argc > 1 && ![[f stringByDeletingPathExtension] isEqualToString: @(argv[1])]) continue;
          Sweep([dir stringByAppendingPathComponent: f]);
          n++;
        }
      Expect("the gallery has documents to sweep", n > 0);
      printf(gFail ? "KEYBOARDSWEEP FAIL\n" : "KEYBOARDSWEEP OK\n");
    }
  return gFail ? 1 : 0;
}
