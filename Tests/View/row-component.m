/* A component used in a <virtual>'s row (0.14.2, headless): the bindings
   in its body read its props and its provided object, also when the row
   is used again for another item; those in its slots, and on the use
   itself, read the row's item.
   Prints ROWCOMPONENT OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRElementRegistry.h"
#import "TRVirtualBox.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Item : NSObject
@property (nonatomic, copy) NSString *title, *sub, *extra;
@property (nonatomic) BOOL off;
@property (nonatomic, copy) NSArray *items;
@end
@implementation Item
@end

static NSView *V(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }
static NSString *T(NSView *r, NSString *i) { return [(NSTextField *)V(r, i) stringValue]; }

int main(void)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    NSError *err = nil;
    TRElementRegistry *r = [TRElementRegistry new];
    [r registerComponentsFromString: @"<components><component name=\"x-c\"><prop name=\"title\" type=\"string\"/>"
      @"<column><label id=\"t\" bind=\"title\"/><label id=\"s\" bind=\"sub\"/><label id=\"h\" bind-hidden=\"off\">shown</label><slot/></column></component></components>"
                               name: @"lib" error: &err];
    [r setContextProvider: ^id(TRElementContext *c) { (void)c; Item *p = [Item new]; p.sub = @"provided"; return p; } forComponent: @"x-c"];
    Item *m = [Item new];
    NSMutableArray *items = [NSMutableArray array];
    for (int i = 0; i < 60; i++)
      {
        Item *it = [Item new];
        it.title = it.sub = @"the item's";
        it.extra = [NSString stringWithFormat: @"%d", i];
        it.off = YES;
        [items addObject: it];
      }
    m.items = items;
    TRLoadOptions *o = [TRLoadOptions new];
    o.registry = r;
    o.dataContext = m;
    TRMarkupDocument *d = [TRMarkupDocument documentWithString:
      @"<column style=\"align-items: stretch\"><virtual id=\"v\" items=\"items\" template=\"r\" style=\"height: 200px\"><template id=\"r\">"
      @"<row style=\"height: 80px\"><x-c id=\"c\" title=\"the prop\"><label id=\"in\" bind=\"extra\"/></x-c><x-c id=\"c2\" title=\"x\" bind-hidden=\"off\"/></row>"
      @"</template></virtual></column>" name: @"s" error: &err];
    TRBoxView *b = [TRLoader loadDocument: d owner: nil options: o error: &err];
    if (b == nil) { printf("FAIL %s\nROWCOMPONENT FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
    [b setFrame: NSMakeRect(0, 0, 300, 300)];
    [b layoutTrellis];
    TRVirtualBox *vb = (TRVirtualBox *)V(b, @"v");
    BOOL prop = YES, provided = YES, hidden = YES, slot = YES, use = YES;
    int again = 0;
    NSMutableArray *rows = [NSMutableArray array];
    for (int y = 0; y < 4000; y += 240)
      {
        [[vb contentView] scrollToPoint: NSMakePoint(0, y)];
        [vb reflectScrolledClipView: [vb contentView]];
        [vb updateVirtualContent];
        for (NSView *row in [vb visibleItemViews])
          {
            NSView *c = V(row, @"c"), *h = V(c, @"h"), *c2 = V(row, @"c2");
            if ([rows indexOfObjectIdenticalTo: row] != NSNotFound && ![T(c, @"in") isEqual: [row identifier]]) again++;
            [rows addObject: row];
            [row setIdentifier: T(c, @"in")];   /* the item it was for */
            if (![T(c, @"t") isEqual: @"the prop"]) prop = NO;
            if (![T(c, @"s") isEqual: @"provided"]) provided = NO;
            if ([(TRBoxView *)[h superview] isSubviewHidden: h]) hidden = NO;
            if (![T(c, @"in") isEqual: [items[[vb indexOfItemView: row]] extra]]) slot = NO;
            if (![(TRBoxView *)[c2 superview] isSubviewHidden: c2]) use = NO;
          }
      }
    Expect("rows were used again for other items", again > 0);
    Expect("bind= in the body: the prop", prop);
    Expect("...and the provided object", provided);
    Expect("bind-hidden= in the body too", hidden);
    Expect("in a slot: the item", slot);
    Expect("on the use: the item", use);

    /* bind-hidden= on a body's root and on the use too: both are followed. */
    static Item *given;
    given = [Item new];
    err = nil;
    if (![r registerComponentsFromString: @"<components><component name=\"x-off\"><column bind-hidden=\"off\"><label>a</label></column></component></components>"
                                    name: @"lib2" error: &err]) printf("     %s\n", [[err localizedDescription] UTF8String]);
    [r setContextProvider: ^id(TRElementContext *c) { (void)c; return given; } forComponent: @"x-off"];
    Item *outer = [Item new];
    o.dataContext = outer;
    d = [TRMarkupDocument documentWithString: @"<column><x-off id=\"l\" bind-hidden=\"off\"/></column>" name: @"s2" error: &err];
    b = [TRLoader loadDocument: d owner: nil options: o error: &err];
    if (b == nil) { printf("FAIL %s\nROWCOMPONENT FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
    NSView *l = V(b, @"l");
    BOOL first = ![b isSubviewHidden: l];
    given.off = YES;
    BOOL body = [b isSubviewHidden: l];
    given.off = NO;
    outer.off = YES;
    Expect("bind-hidden= on a body's root and on its use: both followed", first && body && [b isSubviewHidden: l]);
  }
  printf("%s\n", gFail ? "ROWCOMPONENT FAIL" : "ROWCOMPONENT OK");
  return gFail != 0;
}
