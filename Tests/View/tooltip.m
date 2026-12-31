/* tooltip= and bind-tooltip= (0.18, headless): the text, and one rect
   that covers the view whatever its size becomes; rows used again; the
   ones Trellis gives. Prints TOOLTIP OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRSlider.h"
#import "TRVirtualBox.h"
#ifdef GNUSTEP
#import <GNUstepGUI/GSTrackingRect.h>
#endif

@interface NSObject (TipOwner)
- (NSString *)view:(NSView *)view stringForToolTip:(NSToolTipTag)tag point:(NSPoint)p userData:(void *)data;
@end

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Row : NSObject
@property (nonatomic, copy) NSString *name, *why;
@end
@implementation Row
@end
@interface Model : NSObject
@property (nonatomic, copy) NSString *status;
@property (nonatomic, strong) NSNumber *count;
@property (nonatomic, copy) NSArray *rows;
@end
@implementation Model
@end

static TRBoxView *gRoot;
static NSView *V(NSString *i) { return [TRLoader viewWithIdentifier: i inView: gRoot]; }

#ifndef GNUSTEP
/* AppKit doesn't tell a view's rects: what's added and removed is noted. */
@interface Tip : NSObject
{ @public NSRect rect; __weak id owner; void *data; }
@end
@implementation Tip
@end
static NSMapTable *gRects;   /* view -> tag -> Tip */
static IMP gAdd, gRemove;
static NSToolTipTag AddRect(NSView *self, SEL _cmd, NSRect r, id owner, void *data)
{
  NSToolTipTag tag = ((NSToolTipTag (*)(id, SEL, NSRect, id, void *))gAdd)(self, _cmd, r, owner, data);
  NSMutableDictionary *d = [gRects objectForKey: self];
  if (d == nil) [gRects setObject: d = [NSMutableDictionary dictionary] forKey: self];
  Tip *t = [Tip new];
  t->rect = r; t->owner = owner; t->data = data;
  d[@(tag)] = t;
  return tag;
}
static void RemoveRect(NSView *self, SEL _cmd, NSToolTipTag tag)
{
  ((void (*)(id, SEL, NSToolTipTag))gRemove)(self, _cmd, tag);
  [(NSMutableDictionary *)[gRects objectForKey: self] removeObjectForKey: @(tag)];
}
static void NoteRects(void)
{
  gRects = [NSMapTable weakToStrongObjectsMapTable];
  gAdd = method_setImplementation(class_getInstanceMethod([NSView class], @selector(addToolTipRect:owner:userData:)), (IMP)AddRect);
  gRemove = method_setImplementation(class_getInstanceMethod([NSView class], @selector(removeToolTip:)), (IMP)RemoveRect);
}
#endif

/* How many tooltip rects the view has, and whether one covers it all. */
static int Rects(NSView *v, BOOL *covers)
{
  int n = 0;
  *covers = NO;
#ifdef GNUSTEP
  NSArray *all = object_getIvar(v, class_getInstanceVariable([NSView class], "_tracking_rects"));
  for (GSTrackingRect *r in all)
    if ([NSStringFromClass([(id)r->owner class]) isEqual: @"GSToolTips"])
      { n++; if (NSEqualRects(r->rectangle, [v bounds])) *covers = YES; }
#else
  for (Tip *t in [(NSDictionary *)[gRects objectForKey: v] allValues])
    { n++; if (NSEqualRects(t->rect, [v bounds])) *covers = YES; }
#endif
  return n;
}
static BOOL One(NSView *v)
{
  BOOL covers;
  int n = Rects(v, &covers);
  if (n != 1 || !covers) printf("     %d rects, covers %d, bounds %s\n", n, covers, [NSStringFromRect([v bounds]) UTF8String]);
  return n == 1 && covers;
}
static BOOL None(NSView *v) { BOOL c; return Rects(v, &c) == 0; }

/* What shows for the view's rect: the owner's answer. */
static NSString *Shown(NSView *v)
{
#ifdef GNUSTEP
  NSArray *all = object_getIvar(v, class_getInstanceVariable([NSView class], "_tracking_rects"));
  for (GSTrackingRect *r in all)
    if ([NSStringFromClass([(id)r->owner class]) isEqual: @"GSToolTips"])
      {
        id owner = [(__bridge id)r->user_data performSelector: @selector(object)];
        return [owner view: v stringForToolTip: r->tag point: NSZeroPoint userData: NULL];
      }
  return nil;
#else
  for (Tip *t in [(NSDictionary *)[gRects objectForKey: v] allValues])
    return [t->owner view: v stringForToolTip: 0 point: NSZeroPoint userData: t->data];
  return nil;
#endif
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
#ifndef GNUSTEP
      NoteRects();
#endif
      Model *model = [Model new];
      model.status = @"Waiting for a review";
      NSMutableArray *rows = [NSMutableArray array];
      for (int i = 0; i < 60; i++)
        {
          Row *r = [Row new];
          r.name = [NSString stringWithFormat: @"Row %d", i];
          r.why = i % 2 ? nil : [NSString stringWithFormat: @"Why %d", i];
          [rows addObject: r];
        }
      model.rows = rows;
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column id=\"root\" no-outlet=\"yes\" tooltip=\"The page\"><button id=\"b\" no-outlet=\"yes\" tooltip=\"Send it now\">Send</button>"
        @"<label id=\"l\" no-outlet=\"yes\" bind-tooltip=\"status\" style=\"flex: 1\">Status</label>"
        @"<row id=\"r\" no-outlet=\"yes\" bind-tooltip=\"count\" style=\"height: 20px\"/>"
        @"<card id=\"c\" no-outlet=\"yes\" tooltip=\"A card\"><label>x</label></card>"
        @"<slider id=\"s\" no-outlet=\"yes\" tooltip=\"Volume\" a11y-label=\"Volume\"/>"
        @"<virtual id=\"v\" no-outlet=\"yes\" items=\"rows\" estimated-size=\"20\" style=\"height: 100px\"><template id=\"t\">"
        @"<row bind-tooltip=\"why\" style=\"height: 20px\"><label bind=\"name\"/></row></template></virtual></column>"
        name: @"t.trellis" error: &err];
      TRLoadOptions *opts = [TRLoadOptions new];
      opts.dataContext = model;
      gRoot = d ? [TRLoader loadDocument: d owner: nil options: opts error: &err] : nil;
      if (gRoot == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 400) styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: gRoot];
      [gRoot setFrame: NSMakeRect(0, 0, 400, 400)];
      [gRoot layoutTrellis];
      [w orderFront: nil];
      NSView *b = V(@"b"), *l = V(@"l");

      Expect("tooltip= is there, over all of the view", [b.tr_toolTip isEqual: @"Send it now"] && One(b) && [Shown(b) isEqual: @"Send it now"]);
      Expect("on the root, and on a role", One(gRoot) && [Shown(V(@"c")) isEqual: @"A card"] && One(V(@"c")));
      Expect("bind-tooltip= has the model's", [Shown(l) isEqual: @"Waiting for a review"] && One(l));
      for (int i = 0; i < 10; i++)
        {
          [gRoot setFrame: NSMakeRect(0, 0, 400 + 10 * i, 400 + 5 * i)];
          [gRoot layoutTrellis];
        }
      Expect("ten sizes later: one rect, over all of it", NSWidth([l bounds]) > 400 && One(l) && One(b) && One(gRoot));
      model.status = @"Merged";
      Expect("a new value shows, in the same rect", [Shown(l) isEqual: @"Merged"] && One(l));
#ifndef GNUSTEP
      Expect("macOS: it's the accessibility help, and stays in step", [[l accessibilityHelp] isEqual: @"Merged"]
             && [[b accessibilityHelp] isEqual: @"Send it now"]);
      [b setAccessibilityHelp: @"The app's own"];
      b.tr_toolTip = @"Send it later";
      Expect("macOS: ...but not over the app's own", [[b accessibilityHelp] isEqual: @"The app's own"]);
#endif
      model.status = nil;
#ifndef GNUSTEP
      Expect("macOS: nil takes the help away", [[l accessibilityHelp] length] == 0);
#endif
      Expect("nil takes it away", l.tr_toolTip == nil && None(l));
      model.status = @"";
      Expect("\"\" too", l.tr_toolTip == nil && None(l));
      model.status = @"Back";
      Expect("and it comes back", [Shown(l) isEqual: @"Back"] && One(l));
      NSView *r = V(@"r");
      Expect("nothing yet: none", None(r));
      model.count = @3;
      Expect("a number is text", [Shown(r) isEqual: @"3"] && One(r));

      TRSlider *s = (TRSlider *)V(@"s");
      s.marks = @[ @{ @"value": @0.2, @"tip": @"A fifth" }, @{ @"value": @0.5, @"tip": @"Half" }, @{ @"value": @0.9, @"tip": @"Most" } ];
      BOOL covers;
      Expect("a slider keeps its own beside its marks'", Rects(s, &covers) == 4 && covers);
      s.marks = @[];
      Expect("...and when they go", One(s));

      TRVirtualBox *v = (TRVirtualBox *)V(@"v");
      [v updateVirtualContent];
      BOOL right = YES;
      for (NSInteger at = 0; at < 60; at += 7)
        {
          [v scrollToItemAtIndex: at position: TRVirtualScrollPositionTop];
          [v updateVirtualContent];
          for (NSView *iv in [v visibleItemViews])
            {
              NSString *why = ((Row *)rows[(NSUInteger)[v indexOfItemView: iv]]).why;
              if (!(why ? [Shown(iv) isEqual: why] && One(iv) : iv.tr_toolTip == nil && None(iv))) right = NO;
            }
        }
      Expect("a row used again has its own item's, or none", right && [[v visibleItemViews] count] > 3);

      d = [TRMarkupDocument documentWithString: @"<row><button bind-tooltip=\"!status\">x</button></row>" name: @"e" error: &err];
      Expect("bind-tooltip= takes a key path", [TRLoader loadDocument: d owner: nil options: opts error: &err] == nil
             && [[err localizedDescription] rangeOfString: @"use a key path"].location != NSNotFound);
#ifdef GNUSTEP
      /* gnustep-gui takes no rect while a tooltip is about to show. */
      GSTrackingRect *br = [(NSArray *)object_getIvar(b, class_getInstanceVariable([NSView class], "_tracking_rects")) lastObject];
      [(id)br->owner mouseEntered: [NSEvent enterExitEventWithType: NSMouseEntered location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                                      windowNumber: [w windowNumber] context: nil eventNumber: 0
                                                    trackingNumber: br->tag userData: br->user_data]];
      [gRoot setFrame: NSMakeRect(0, 0, 300, 300)];
      [gRoot layoutTrellis];
      Expect("resized as a tooltip is about to show: none for now", None(l));
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 2.5]];
      Expect("...and there again soon after", One(l) && One(b) && One(gRoot));
      /* Why it isn't -setToolTip:. Once this says yes, that would do. */
      NSView *plain = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
      [plain setToolTip: @"x"];
      [plain setFrameSize: NSMakeSize(200, 40)];
      Rects(plain, &covers);
      printf("     gnustep-gui's own tooltip covers a view that grew: %s\n", covers ? "yes" : "no");
#endif
      [w close];
      printf("TOOLTIP %s\n", gFail ? "FAIL" : "OK");
    }
  return gFail != 0;
}
