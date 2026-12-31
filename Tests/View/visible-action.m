/* visible-action= and bind-scroll= (0.22, headless).
   visible-action= is sent once when its element comes into sight in the
   scroller around it, and again only after it left: in a <scroll>, in the
   rows of a <virtual> by their keys, whatever a reload does to the views;
   visible-margin= counts it sooner; the sender's tr_actionArgument is the
   row's key. bind-scroll= writes the place to the model and goes to the
   model's, waiting for content that comes later, by row in a keyed list.
   Prints VISIBLE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRScrolling.h"
#import "TRVirtualBox.h"
#import "TRElementRegistry.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Item : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic) CGFloat tall;
@property (nonatomic) BOOL last;
@end
@implementation Item
@end

@interface Model : NSObject
@property (nonatomic, copy) NSArray *items;
@property (nonatomic) BOOL more;
@property (nonatomic, strong) id place;
@end
@implementation Model
@end

@interface Owner : NSObject <NSWindowDelegate>
{
@public
  NSMutableArray *seen;
}
@end
@implementation Owner
- (void)cameIntoSight:(id)sender { [seen addObject: [sender tr_actionArgument] ?: @"-"]; }
- (void)other:(id)sender { (void)sender; [seen addObject: @"other"]; }
@end

static NSWindow *gWindow;

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.06];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]];
}

static NSArray *Items(int from, int n)
{
  NSMutableArray *a = [NSMutableArray array];
  for (int i = from; i < from + n; i++)
    {
      Item *it = [Item new];
      it.name = [NSString stringWithFormat: @"i%d", i];
      it.last = i == from + n - 1;
      [a addObject: it];
    }
  return a;
}

static TRBoxView *Load(NSString *xml, id model, id owner, NSError **err)
{
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: xml name: @"t.trellis" error: err];
  if (doc == nil) return nil;
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = model;
  TRBoxView *root = [TRLoader loadDocument: doc owner: owner options: o error: err];
  if (root == nil) return nil;
  /* As an app does: laid out, then in a window. */
  [root setFrame: NSMakeRect(0, 0, 200, 100)];
  [root layoutTrellis];
  if (gWindow == nil)
    {
      gWindow = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 240, 140) styleMask: NSWindowStyleMaskTitled
                                              backing: NSBackingStoreBuffered defer: NO];
      [gWindow setReleasedWhenClosed: NO];
    }
  for (NSView *was in [[[gWindow contentView] subviews] copy]) [was removeFromSuperview];
  [[gWindow contentView] addSubview: root];
  [gWindow setDelegate: owner];   /* a list's rows send up the responder chain */
  return root;
}

/* Lays out and lets the turn end; what was sent since the last time. */
static NSString *Sent(TRBoxView *root, Owner *o)
{
  [root layoutTrellis];
  Turn();
  NSString *s = [o->seen componentsJoinedByString: @" "];
  [o->seen removeAllObjects];
  return s;
}
static void Said(NSString *what, NSString *got, NSString *want)
{
  Expect([got isEqualToString: want] ? what : [NSString stringWithFormat: @"%@: \"%@\", not \"%@\"", what, got, want], [got isEqualToString: want]);
}
static void To(NSScrollView *v, CGFloat y) { [v setTrellisScrollOffset: NSMakePoint(0, y)]; }

static void Refused(NSString *what, NSString *xml, NSString *about)
{
  NSError *err = nil;
  Owner *o = [Owner new];
  TRBoxView *v = Load(xml, [Model new], o, &err);
  NSString *said = [err localizedDescription];
  printf("     %s\n", [said UTF8String]);
  Expect(what, v == nil && [said rangeOfString: about].location != NSNotFound);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      Owner *o = [Owner new];
      o->seen = [NSMutableArray array];

      /* ---- A <scroll> ---- */
      Model *m = [Model new];
      m.more = YES;
      TRBoxView *root = Load(@"<column><scroll id=\"s\" no-outlet=\"yes\" height=\"100\" style=\"height: 100px; flex: none\"><column>"
        @"<box style=\"height: 50px\" visible-action=\"cameIntoSight:\" arg=\"top\"/>"
        @"<box style=\"height: 250px\"/>"
        @"<box style=\"height: 50px\" visible-action=\"cameIntoSight:\" arg=\"near\" visible-margin=\"100px\"/>"
        @"<box style=\"height: 50px\" visible-action=\"cameIntoSight:\" data-key=\"k7\"/>"
        @"<if test=\"more\"><box style=\"height: 0\" visible-action=\"cameIntoSight:\" arg=\"end\"/></if>"
        @"</column></scroll></column>", m, o, &err);
      if (root == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSScrollView *s = (NSScrollView *)[TRLoader viewWithIdentifier: @"s" inView: root];
      Said(@"a <scroll>: what shows at first, once", Sent(root, o), @"top");
      To(s, 20); Said(@"still in sight: nothing", Sent(root, o), @"");
      To(s, 60); Said(@"left: nothing said", Sent(root, o), @"");
      To(s, 140); Said(@"100px before it shows, with visible-margin=", Sent(root, o), @"near");
      To(s, 0); Said(@"back: the first one again", Sent(root, o), @"top");
      To(s, 400); Said(@"the end, from the top down, one without a height too", Sent(root, o), @"near k7 end");
      m.more = NO; Said(@"an <if> takes the last away", Sent(root, o), @"");
      m.more = YES; Said(@"...and brings it back: a new one", Sent(root, o), @"end");
      [root setFrame: NSMakeRect(0, 0, 220, 100)]; Said(@"another width: nothing", Sent(root, o), @"");
      To(s, 0); To(s, 400); Said(@"away and back in one turn: nothing", Sent(root, o), @"");
      [s setHidden: YES]; Turn(); [s setHidden: NO]; Said(@"hidden and shown: nothing", Sent(root, o), @"");

      /* ---- A <virtual> with keys ---- */
      m = [Model new];
      m.items = Items(0, 20);
      NSString *list = @"<column><virtual id=\"v\" no-outlet=\"yes\" style=\"height: 100px; flex: none\" items=\"items\" key=\"name\" template=\"r\">"
        @"<template id=\"r\"><row style=\"height: 40px\"><label bind=\"name\"/><if test=\"last\"><box style=\"width: 5px; height: 5px\" visible-action=\"cameIntoSight:\"/></if></row></template>"
        @"</virtual></column>";
      root = Load(list, m, o, &err);
      if (root == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      TRVirtualBox *v = (TRVirtualBox *)[TRLoader viewWithIdentifier: @"v" inView: root];
      Said(@"a <virtual>: the last row isn't in sight", Sent(root, o), @"");
      To(v, 9999); Said(@"scrolled to the end: the last row's, with its key", Sent(root, o), @"i19");
      [v reloadData]; Said(@"a reload with it in sight: nothing", Sent(root, o), @"");
      m.items = [m.items copy]; Said(@"the same items again: nothing", Sent(root, o), @"");
      m.items = Items(0, 20); Said(@"new objects with the same keys: nothing", Sent(root, o), @"");
      m.items = @[]; m.items = Items(0, 20); To(v, 9999); Said(@"emptied and filled in one turn: nothing", Sent(root, o), @"");
      To(v, 0); Said(@"away", Sent(root, o), @"");
      To(v, 9999); Said(@"...and back: again", Sent(root, o), @"i19");
      m.items = Items(0, 30); Said(@"more rows: the old last one isn't last now", Sent(root, o), @"");
      To(v, 9999); Said(@"the new end", Sent(root, o), @"i29");

      /* Every row its own. */
      m = [Model new];
      m.items = Items(0, 20);
      root = Load(@"<column><virtual id=\"v\" no-outlet=\"yes\" style=\"height: 100px; flex: none\" estimated-size=\"40\" items=\"items\" key=\"name\" template=\"r\">"
                  @"<template id=\"r\"><row style=\"height: 40px\" visible-action=\"cameIntoSight:\"><label bind=\"name\"/></row></template></virtual></column>", m, o, &err);
      v = (TRVirtualBox *)[TRLoader viewWithIdentifier: @"v" inView: root];
      Said(@"on a template's root: each row in sight, not those built beyond", Sent(root, o), @"i0 i1 i2");
      To(v, 40); Said(@"one row on: the one that came", Sent(root, o), @"i3");
      To(v, 400); Said(@"a jump, in views used before", Sent(root, o), @"i10 i11 i12");
      m.items = [Items(100, 1) arrayByAddingObjectsFromArray: m.items]; Said(@"a row inserted above: nothing", Sent(root, o), @"");

      /* ---- bind-scroll= ---- */
      m = [Model new];
      m.place = @150;
      NSString *scroll = @"<column><scroll id=\"s\" no-outlet=\"yes\" style=\"height: 100px; flex: none\" bind-scroll=\"place\"><column><box style=\"height: 400px\"/></column></scroll></column>";
      root = Load(scroll, m, nil, &err);
      if (root == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      Turn();
      s = (NSScrollView *)[TRLoader viewWithIdentifier: @"s" inView: root];
      Expect(@"bind-scroll=: starts at the model's place", fabs([s trellisScrollOffset].y - 150) < 1 && [m.place isEqual: @150]);
      To(s, 80); Turn();
      Expect(@"scrolled: the model has it", fabs([m.place doubleValue] - 80) < 1);
      m.place = @200; Turn();
      Expect(@"the model changes: it scrolls there", fabs([s trellisScrollOffset].y - 200) < 1);
      m.place = nil; Turn();
      Expect(@"nil: it stays", fabs([s trellisScrollOffset].y - 200) < 1);

      m = [Model new];
      m.items = Items(0, 2);
      m.place = @150;
      root = Load(@"<column><scroll id=\"s\" no-outlet=\"yes\" style=\"height: 100px; flex: none\" bind-scroll=\"place\"><column><each items=\"items\" key=\"name\"><box style=\"height: 40px\"/></each></column></scroll></column>", m, nil, &err);
      s = (NSScrollView *)[TRLoader viewWithIdentifier: @"s" inView: root];
      Turn();
      Expect(@"content still to come: the model keeps its place", [m.place isEqual: @150]);
      m.items = Items(0, 20); Turn(); [root layoutTrellis]; Turn();
      Expect(@"...and it goes there once it can", fabs([s trellisScrollOffset].y - 150) < 1 && [m.place isEqual: @150]);

      /* A keyed list: a row and how far into it. */
      m = [Model new];
      m.items = Items(0, 60);
      NSString *keyed = @"<column><virtual id=\"v\" no-outlet=\"yes\" style=\"height: 100px; flex: none\" estimated-size=\"15\" items=\"items\" key=\"name\" template=\"r\" bind-scroll=\"place\">"
        @"<template id=\"r\"><row style=\"height: 40px\"><label bind=\"name\"/></row></template></virtual></column>";
      root = Load(keyed, m, nil, &err);
      if (root == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      v = (TRVirtualBox *)[TRLoader viewWithIdentifier: @"v" inView: root];
      Turn();
      [v scrollToItemAtIndex: 30 position: TRVirtualScrollPositionTop];
      To(v, [v trellisScrollOffset].y + 12); Turn();
      printf("     %s\n", [[[m.place description] stringByReplacingOccurrencesOfString: @"\n" withString: @" "] UTF8String]);
      Expect(@"a keyed list's place is a row and how far into it", [m.place[@"key"] isEqual: @"i30"] && fabs([m.place[@"offset"] doubleValue] - 12) < 1);
      Model *again = [Model new];
      again.place = m.place;
      root = Load(keyed, again, nil, &err);
      v = (TRVirtualBox *)[TRLoader viewWithIdentifier: @"v" inView: root];
      Turn();
      again.items = [Items(200, 5) arrayByAddingObjectsFromArray: m.items]; Turn(); [root layoutTrellis]; Turn();
      NSInteger first = (NSInteger)[v visibleRange].location;
      NSView *rowView = [v viewForItemAtIndex: 35];
      CGFloat into = rowView ? [v trellisScrollOffset].y - NSMinY([rowView convertRect: [rowView bounds] toView: [v documentView]]) : -1;
      printf("     first %d, %g into it\n", (int)first, into);
      Expect(@"another view, rows that come later, five more above: the same row, as far into it", first == 35 && fabs(into - 12) < 1.5);
      Expect(@"...and the model's is the same", [again.place isEqual: m.place]);

      /* Another window is key: nobody clicked in this one. */
      m = [Model new];
      m.items = Items(0, 2);
      Owner *stranger = [Owner new];
      stranger->seen = [NSMutableArray array];
      NSWindow *key = [[NSWindow alloc] initWithContentRect: NSMakeRect(400, 100, 100, 100) styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: NO];
      [key setReleasedWhenClosed: NO];
      [key setDelegate: stranger];
      [key makeKeyAndOrderFront: nil];
      root = Load(@"<column><virtual style=\"height: 100px; flex: none\" items=\"items\" key=\"name\" template=\"r\"><template id=\"r\"><row style=\"height: 40px\" visible-action=\"cameIntoSight:\"/></template></virtual></column>", m, o, &err);
      Said(@"a list in a window that isn't key: its own window's owner", Sent(root, o), @"i0 i1");
      Expect(@"...and not the key one's", [stranger->seen count] == 0);
      [key setDelegate: nil];
      [key close];

      __weak TRBoxView *gone = nil;
      @autoreleasepool { TRBoxView *r = Load(keyed, m, o, &err); gone = r; Turn(); [r removeFromSuperview]; }
      Turn();
      Expect(@"the page is let go", gone == nil);

      Refused(@"visible-margin= alone", @"<column><label visible-margin=\"3px\">x</label></column>", @"there is none here");
      Refused(@"a margin that isn't a length", @"<column><label visible-action=\"cameIntoSight:\" visible-margin=\"3em\">x</label></column>", @"use a length");
      Refused(@"an action the owner hasn't got", @"<column><label visible-action=\"nope:\">x</label></column>", @"does not implement");
      Refused(@"bind-scroll= on a column", @"<column bind-scroll=\"place\"/>", @"put it on a <scroll>");
      Refused(@"bind-scroll= with a condition", @"<column><scroll bind-scroll=\"!place\"><column/></scroll></column>", @"use a key path");
      printf("VISIBLE %s\n", gFail ? "FAIL" : "OK");
    }
  return gFail != 0;
}
