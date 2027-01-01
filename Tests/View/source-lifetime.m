/* What a loaded view remembers of its markup (headless): its element, for
   a class set later and the like, and the document whose rules styled it.
   They live in the view's node while it has one (a box's own, or the one
   its box has for it), and must last exactly as long as when they were
   the view's associated objects: with the view, in a box or not, and no
   longer. Views taken out, held, put in another box; rows a <virtual>
   recycles; a new document on the same window, with a view kept; a load
   that fails; a window closed; and a node an app still holds. A kept view
   goes over to the new document (0.22). Every other line passes on the
   code before the move too, but for the last on GNUstep: a loaded view has
   no associations. Prints SOURCELIFE OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRNode.h"
#import "TRVirtualBox.h"

TRMarkupElement *TRSourceElement(NSView *v);   /* TRLoader.m */

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* The condition in a pool of its own: what it reads is let go of. */
#define EXPECT(what, cond) do { BOOL ok_; @autoreleasepool { ok_ = (cond); } Expect(what, ok_); } while (0)

static TRMarkupDocument *Doc(NSString *s)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: s name: @"life.trellis" error: &err];
  if (d == nil) printf("     %s\n", [[err localizedDescription] UTF8String]);
  return d;
}
static NSView *V(NSString *i, NSView *in) { return [TRLoader viewWithIdentifier: i inView: in]; }
static NSString *const kPage = @"<column id=\"root\"><style>.on { color: #ff0000 }</style>"
  @"<row id=\"r\"><label no-outlet=\"yes\" id=\"a\">One</label><button no-outlet=\"yes\" id=\"b\">Two</button></row></column>";
static BOOL IsRed(NSView *v)
{
  NSColor *c = [[(NSTextField *)v textColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  return [c redComponent] > 0.9 && [c greenComponent] < 0.1;
}

@interface Rows : NSObject <TRVirtualDataSource>
@end
@implementation Rows
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)b { (void)b; return 200; }
- (NSString *)virtualBox:(TRVirtualBox *)b templateForItemAtIndex:(NSInteger)i { (void)b; (void)i; return @"t"; }
- (void)virtualBox:(TRVirtualBox *)b configureView:(NSView *)v atIndex:(NSInteger)i
{
  (void)b;
  [(NSTextField *)V(@"t", v) setStringValue: [NSString stringWithFormat: @"Row %ld", (long)i]];
}
@end

@interface KeptView : NSView
@end
@implementation KeptView
@end

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];

      /* Taken out and held. */
      __weak TRMarkupDocument *doc = nil;
      __weak TRBoxView *box = nil;
      __weak TRMarkupElement *element = nil;
      NSView *held = nil, *heldRow = nil;
      @autoreleasepool
        {
          TRMarkupDocument *d = Doc(kPage);
          TRBoxView *root = [TRLoader loadDocument: d owner: nil error: NULL];
          doc = d;
          box = root;
          held = V(@"a", root);
          heldRow = V(@"r", root);
          element = TRSourceElement(held);
          EXPECT("a label knows its element", [element.name isEqualToString: @"label"] && [element.attributes[@"id"] isEqualToString: @"a"]);
          [held removeFromSuperview];
          EXPECT("...and taken out, still the same one", element != nil && TRSourceElement(held) == element);
          [heldRow removeFromSuperview];
          EXPECT("so does a box", [TRSourceElement(heldRow).name isEqualToString: @"row"]);
        }
      EXPECT("the page is gone, its document kept by the views held", box == nil && doc != nil && TRSourceElement(held) == element && element != nil);
      @autoreleasepool { heldRow = nil; }
      EXPECT("...by the label alone too", doc != nil);

      /* Into another box, where its class still works. */
      @autoreleasepool
        {
          TRBoxView *other = [[TRBoxView alloc] initWithFrame: NSMakeRect(0, 0, 200, 60)];
          [other addSubview: held];
          EXPECT("in another box: the same element", element != nil && TRSourceElement(held) == element);
          [other setTrellisClass: @"on" enabled: YES forSubview: held];
          EXPECT("...and a class of its own document styles it there", IsRed(held));
          NSTextField *plain = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 50, 20)];
          [other addSubview: plain];
          EXPECT("a view the app adds has none", TRSourceElement(plain) == nil);
        }
      EXPECT("out of that box as it goes: still the same", element != nil && TRSourceElement(held) == element && doc != nil);
      @autoreleasepool { held = nil; }
      EXPECT("released: the element and the document are gone", element == nil && doc == nil);

      /* A box's node held longer than its view. */
      TRNode *node = nil;
      @autoreleasepool
        {
          TRMarkupDocument *d = Doc(kPage);
          TRBoxView *root = [TRLoader loadDocument: d owner: nil error: NULL];
          doc = d;
          node = [root node];
        }
      EXPECT("a node an app holds keeps no document", node != nil && doc == nil);
      node = nil;

      /* A load that fails after some views were made. */
      NSError *err = nil;
      @autoreleasepool
        {
          TRMarkupDocument *d = Doc(@"<column><label id=\"a\" no-outlet=\"yes\">One</label><label hidden=\"maybe\">Two</label></column>");
          doc = d;
          TRBoxView *root = [TRLoader loadDocument: d owner: nil error: &err];
          EXPECT("a load that fails", d != nil && root == nil && err != nil);
          err = nil;
        }
      EXPECT("...keeps nothing", doc == nil);

      /* Rows, recycled. */
      Rows *rows = [Rows new];
      __weak NSView *cell = nil;
      @autoreleasepool
        {
          TRMarkupDocument *d = Doc(@"<column style=\"height: 100px\"><style>.on { color: #ff0000 }</style>"
                                    @"<virtual id=\"v\" no-outlet=\"yes\" template=\"t\" style=\"flex: 1 1 0\">"
                                    @"<template id=\"t\"><row style=\"height: 20px\"><label id=\"t\">x</label></row></template></virtual></column>");
          doc = d;
          TRBoxView *root = [TRLoader loadDocument: d owner: nil error: &err];
          if (root == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); EXPECT("the list loads", NO); return 1; }
          NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100) styleMask: NSTitledWindowMask
                                                      backing: NSBackingStoreBuffered defer: NO];
          [w setReleasedWhenClosed: NO];
          [w setContentView: root];
          TRVirtualBox *v = (TRVirtualBox *)V(@"v", root);
          v.dataSource = rows;
          [v reloadData];
          [root layoutTrellis];
          NSMutableSet *views = [NSMutableSet set];
          NSUInteger seen = 0, right = 0;
          BOOL styled = YES;
          for (int k = 0; k < 10; k++)
            {
              [v scrollToItemAtIndex: k * 20 position: TRVirtualScrollTop];
              [root layoutTrellis];
              NSMutableArray *all = [NSMutableArray arrayWithObject: [v documentView]];
              while ([all count])
                {
                  NSView *at = [all lastObject];
                  [all removeLastObject];
                  [all addObjectsFromArray: [at subviews]];
                  if (![[at identifier] isEqualToString: @"t"] || ![at isKindOfClass: [NSTextField class]]) continue;
                  seen++;
                  [views addObject: [NSValue valueWithNonretainedObject: at]];
                  if ([TRSourceElement(at).name isEqualToString: @"label"]) right++;
                  cell = at;
                  [(TRBoxView *)[at superview] setTrellisClass: @"on" enabled: YES forSubview: at];
                  if (!IsRed(at)) styled = NO;
                }
            }
          printf("     %lu rows seen in %lu views\n", (unsigned long)seen, (unsigned long)[views count]);
          EXPECT("a list's rows, recycled, keep their element, and take a class", seen > [views count] && right == seen && styled);
          [w close];
        }
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
      EXPECT("the window closed: the rows and the document are gone", cell == nil && doc == nil);

      /* A new document in place of the old, one view kept. */
      __weak TRMarkupDocument *next = nil;
      @autoreleasepool
        {
          NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100) styleMask: NSTitledWindowMask
                                                      backing: NSBackingStoreBuffered defer: NO];
          [w setReleasedWhenClosed: NO];
          @autoreleasepool
            {
              TRMarkupDocument *d1 = Doc(@"<column><label id=\"a\" no-outlet=\"yes\">One</label><view type=\"KeptView\" id=\"k\" no-outlet=\"yes\" keep=\"yes\"/></column>");
              TRMarkupDocument *d2 = Doc(@"<column><view type=\"KeptView\" id=\"k\" no-outlet=\"yes\" keep=\"yes\" class=\"x\"/><label id=\"b\" no-outlet=\"yes\">Two</label></column>");
              doc = d1;
              next = d2;
              TRBoxView *root = [TRLoader loadDocument: d1 owner: nil error: NULL];
              [w setContentView: root];
              [root layoutTrellis];
              NSView *kept = V(@"k", root);
              cell = V(@"a", root);
              TRBoxView *now = [TRLoader replaceBox: root withDocument: d2 owner: nil options: nil error: &err];
              if (now == nil) printf("     %s\n", [[err localizedDescription] UTF8String]);
              err = nil;
              EXPECT("replaced, with a view kept", now != nil && V(@"k", now) == kept);
              EXPECT("...which has the new document's element", [TRSourceElement(kept).attributes[@"class"] isEqual: @"x"]);
            }
          [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
          EXPECT("the old label is gone, and the old document with it", cell == nil && doc == nil && next != nil);
          [w close];
        }
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
      EXPECT("the window closed: both documents are gone", next == nil && doc == nil);

#ifdef GNUSTEP
      /* libobjc2 gives an object with an association a class of its own. */
      @autoreleasepool
        {
          TRBoxView *root = [TRLoader loadDocument: Doc(kPage) owner: nil error: NULL];
          BOOL none = YES;
          for (NSString *i in @[ @"root", @"r", @"a", @"b" ])
            {
              NSView *v = [i isEqualToString: @"root"] ? root : V(i, root);
              if (*(Class *)(__bridge void *)v != [v class]) { printf("     %s has associations\n", [i UTF8String]); none = NO; }
            }
          EXPECT("a loaded box, label and button have no associations", none);
        }
#endif
      printf("%s\n", gFail ? "SOURCELIFE FAIL" : "SOURCELIFE OK");
    }
  return gFail ? 1 : 0;
}
