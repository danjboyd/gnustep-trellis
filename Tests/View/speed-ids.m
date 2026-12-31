/* Finding views by id and setting role props, at Mail's sizes
   (mail-client, measured at 44ab34e4: 300 list-rows, 3,600 views).
   1. +viewWithIdentifier:inView: answers exactly as the old walk does
      (the first view in walk order: role parts repeat their ids), before
      and after the tree changes (a view added, removed, moved, an id set
      from code, a pane hidden, header items), misses included; and
      repeated lookups in an unchanged tree are much faster than walking.
   2. -tr_setRoleValues: sets several props and rebuilds the role once;
      the result is the same as one prop at a time; NSNull removes one; an
      unknown prop changes nothing.
   3. A resize step of a chat of 300 entries (aimanager-chat) in a
      <scroll scrollbar="auto"> costs about what it does with "always".
   Prints SPEEDIDS OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static double Now(void) { return [NSDate timeIntervalSinceReferenceDate] * 1000; }

/* Each time is the median of this many rounds. */
#define ROUNDS 15
static int Less(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return (x > y) - (x < y); }
static double Median(double *v) { qsort(v, ROUNDS, sizeof *v, Less); return v[ROUNDS / 2]; }

/* Declared here so the test builds before the setter exists. */
@interface NSView (SpeedIdsBatch)
- (BOOL)tr_setRoleValues:(NSDictionary *)values;
@end

@protocol Aux
- (NSArray *)trellisAuxiliaryViews;
@end

/* The walk as 44ab34e4 did it: the reference answer. */
static NSView *Walk(NSString *ident, NSView *root)
{
  if ([[root identifier] isEqualToString: ident]) return root;
  NSArray *subs;
  if ([root isKindOfClass: NSClassFromString(@"TRVirtualBox")]) subs = @[];
  else if ([root isKindOfClass: [NSScrollView class]])
    {
      NSView *doc = [(NSScrollView *)root documentView];
      subs = doc ? @[doc] : @[];
    }
  else
    {
      subs = [root subviews];
      if ([root respondsToSelector: @selector(trellisAuxiliaryViews)])
        subs = [subs arrayByAddingObjectsFromArray: [(id<Aux>)root trellisAuxiliaryViews]];
    }
  for (NSView *s in subs) { NSView *f = Walk(ident, s); if (f) return f; }
  return nil;
}

static NSArray *gIds;
static BOOL AllMatch(NSView *root, NSString *when)
{
  int bad = 0;
  for (NSString *i in gIds)
    if ([TRLoader viewWithIdentifier: i inView: root] != Walk(i, root))
      {
        if (bad++ < 3) printf("     %s: '%s' differs\n", [when UTF8String], [i UTF8String]);
      }
  return bad == 0;
}

static int gLoads;
static IMP gOrigLoad;
static id CountingLoad(id self, SEL _cmd, id doc, id owner, id options, NSError **err)
{
  gLoads++;
  return ((id (*)(id, SEL, id, id, id, NSError **))gOrigLoad)(self, _cmd, doc, owner, options, err);
}

static NSTextField *Text(NSView *v, NSString *t)
{
  if ([v isKindOfClass: [NSTextField class]] && [[(NSTextField *)v stringValue] isEqualToString: t]) return (NSTextField *)v;
  for (NSView *s in [v subviews]) { NSTextField *f = Text(s, t); if (f) return f; }
  return nil;
}

/* 3. A chat's list in a <scroll>, and one 20 pt resize step of it. */
static TRBoxView *Chat(NSString *bar, NSWindow **win)
{
  NSMutableString *src = [NSMutableString stringWithFormat:
    @"<column class=\"chat\"><scroll id=\"log\" no-outlet=\"yes\" class=\"log\" scrollbar=\"%@\"><column class=\"entries\">", bar];
  for (int i = 0; i < 300; i++)
    [src appendFormat: @"<column class=\"msg\"><row class=\"who\"><label>P</label><label>Pax</label><label>10:00 AM</label></row>"
      @"<column class=\"body\"><text><b>Report %d</b></text><text>The <b>run</b> finished; see the page and <code>file_%d.m</code>.</text>"
      @"<text>A paragraph with enough words in it to wrap over two lines in the window, as most of the paragraphs in a chat do.</text>"
      @"<column class=\"code\"><label>sh</label><label>make -s check</label></column></column></column>", i, i];
  [src appendString: @"</column></scroll></column><style>.chat, .log { flex-grow: 1; min-height: 0; } .entries { padding: 16px; gap: 2px; }"
    @" .who { gap: 8px; } .body { padding-left: 32px; gap: 8px; } .code { padding: 8px; }</style>"];
  NSError *err = nil;
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"chat.trellis" error: &err];
  TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
  if (root == nil) { printf("     chat: %s\n", [[err localizedDescription] UTF8String]); return nil; }
  *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 700, 700) styleMask: NSWindowStyleMaskTitled
                                       backing: NSBackingStoreBuffered defer: YES];
  [*win setReleasedWhenClosed: NO];
  [*win setContentView: root];
  [root setFrame: NSMakeRect(0, 0, 700, 700)];
  [root layoutTrellis];
  return root;
}

static double ResizeStep(TRBoxView *root, int n)
{
  @autoreleasepool
    {
      double t = Now();
      [root setFrame: NSMakeRect(0, 0, n % 2 ? 700 : 680, 700)];
      [root layoutTrellis];
      return Now() - t;
    }
}

#define STEPS 15
static int LessMs(const void *a, const void *b)
{
  double x = *(const double *)a, y = *(const double *)b;
  return x < y ? -1 : x > y;
}

static void ScrollbarAutoResize(void)
{
  NSWindow *wa = nil, *wb = nil;
  TRBoxView *autoRoot = Chat(@"auto", &wa), *always = Chat(@"always", &wb);
  Expect("the chats load", autoRoot != nil && always != nil);
  if (autoRoot == nil || always == nil) return;
  /* Turn about, so that load on the machine falls on both. */
  double a[STEPS], b[STEPS];
  for (int n = 0; n < STEPS; n++)
    {
      a[n] = ResizeStep(autoRoot, n);
      b[n] = ResizeStep(always, n);
    }
  qsort(a, STEPS, sizeof *a, LessMs);
  qsort(b, STEPS, sizeof *b, LessMs);
  double ma = a[STEPS / 2], mb = b[STEPS / 2];
  printf("     a resize step of 300 chat entries: scrollbar=auto %.1f ms, always %.1f ms (%.2fx)\n", ma, mb, ma / mb);
  Expect("a hiding scroll bar adds under a quarter to a resize step", ma < mb * 1.25);
  [wa close];
  [wb close];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSMutableString *src = [NSMutableString stringWithString:
        @"<column id=\"top\"><window-header id=\"hdr\" no-outlet=\"yes\" title=\"Mail\"><button id=\"hbtn\" no-outlet=\"yes\" title=\"Get\"/></window-header>"
        @"<split id=\"split\" no-outlet=\"yes\" kind=\"sidebar\"><column id=\"side\" no-outlet=\"yes\"><label id=\"sidelabel\" no-outlet=\"yes\">Side</label></column>"
        @"<column id=\"list\" no-outlet=\"yes\">"];
      for (int i = 0; i < 300; i++)
        [src appendFormat: @"<list-row id=\"r%d\" no-outlet=\"yes\" title=\"Sender\" subtitle=\"A subject line\" meta=\"9:41\" icon=\"attach\"/>", i];
      [src appendString: @"</column></split><label id=\"after\" no-outlet=\"yes\">After the list</label></column>"];
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"speed.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (root == nil) { printf("FAIL load: %s\nSPEEDIDS FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 700, 900) styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root layoutTrellis];

      NSMutableArray *ids = [NSMutableArray arrayWithObjects: @"top", @"hbtn", @"split", @"side", @"sidelabel", @"list", @"after",
                             @"tr-list-row-title", @"no-such-id", @"r", @"", nil];
      for (int i = 0; i < 300; i += 7) [ids addObject: [NSString stringWithFormat: @"r%d", i]];
      [ids addObject: @"r299"];
      gIds = ids;

      /* 1. The same answers as the walk. */
      Expect("lookups match the walk (first in walk order, misses nil)", AllMatch(root, @"loaded"));
      Expect("...a header item is found (auxiliary views)", [TRLoader viewWithIdentifier: @"hbtn" inView: root] != nil);
      Expect("...twice in a row too (an index, if any, answers the same)", AllMatch(root, @"again"));

      TRBoxView *list = (TRBoxView *)[TRLoader viewWithIdentifier: @"list" inView: root];
      NSTextField *late = TestLabel(@"late");
      [late setIdentifier: @"late"];
      [list addSubview: late style: nil];
      gIds = [ids arrayByAddingObjectsFromArray: @[ @"late", @"renamed", @"moved" ]];
      Expect("a view added after the first lookups is found", [TRLoader viewWithIdentifier: @"late" inView: root] == late && AllMatch(root, @"added"));

      NSView *r5 = [TRLoader viewWithIdentifier: @"r5" inView: root];
      [r5 setIdentifier: @"renamed"];
      Expect("an id set from code: the new id finds it, the old doesn't",
             [TRLoader viewWithIdentifier: @"renamed" inView: root] == r5 && [TRLoader viewWithIdentifier: @"r5" inView: root] == nil
             && AllMatch(root, @"renamed"));

      NSView *r7 = [TRLoader viewWithIdentifier: @"r7" inView: root];
      [r7 removeFromSuperview];
      Expect("a removed view isn't found", [TRLoader viewWithIdentifier: @"r7" inView: root] == nil && AllMatch(root, @"removed"));
      [r7 setIdentifier: @"moved"];
      [(TRBoxView *)[TRLoader viewWithIdentifier: @"side" inView: root] addSubview: r7 style: nil];
      Expect("...and found where it's put back, by its new id", [TRLoader viewWithIdentifier: @"moved" inView: root] == r7 && AllMatch(root, @"moved"));

      NSTextField *dup = TestLabel(@"dup");
      [dup setIdentifier: @"tr-list-row-title"];
      [(TRBoxView *)[TRLoader viewWithIdentifier: @"side" inView: root] addSubview: dup style: nil];
      Expect("a repeated id added earlier in walk order wins, as in the walk",
             [TRLoader viewWithIdentifier: @"tr-list-row-title" inView: root] == Walk(@"tr-list-row-title", root));

      /* Speed: 300 distinct lookups in an unchanged tree. */
      NSMutableArray *rowIds = [NSMutableArray array];
      for (int i = 10; i < 300; i++) [rowIds addObject: [NSString stringWithFormat: @"r%d", i]];
      double walks[ROUNDS], founds[ROUNDS], missWalks[ROUNDS], misses[ROUNDS], extras[ROUNDS];
      for (int k = 0; k < 2; k++) [TRLoader viewWithIdentifier: @"r10" inView: root];   /* the second builds the index */
      for (int n = 0; n < ROUNDS; n++)
        {
          /* Side by side, so other work on the machine slows them alike. */
          walks[n] = founds[n] = missWalks[n] = misses[n] = 0;
          for (NSUInteger i = n; i < [rowIds count]; i += ROUNDS)
            {
              double t = Now();
              Walk(rowIds[i], root);
              walks[n] += Now() - t;
              t = Now();
              for (int k = 0; k < 10; k++) [TRLoader viewWithIdentifier: rowIds[i] inView: root];
              founds[n] += (Now() - t) / 10;
              t = Now();
              Walk(@"no-such-id", root);     /* a miss sees every view: so must what it's compared with */
              missWalks[n] += Now() - t;
              t = Now();
              [TRLoader viewWithIdentifier: @"no-such-id" inView: root];
              misses[n] += Now() - t;
            }
        }
      double per = (double)[rowIds count] / ROUNDS;
      double walk = Median(walks) / per, found = Median(founds) / per, missWalk = Median(missWalks) / per, miss = Median(misses) / per;
      printf("     a lookup: walk %.3f ms, viewWithIdentifier %.3f ms; a miss: walk %.3f ms, viewWithIdentifier %.3f ms\n", walk, found, missWalk, miss);
      Expect("repeated lookups are at least 5x faster than walking", found * 5 < walk);
      /* About 0.75 here; building the index again on each miss gives 1.6. */
      Expect("...and a miss costs no more than a walk (misses still walk: no stale nil)", miss < missWalk * 1.25);

      /* A scratch document built between lookups (a role rebuilt for a
         new prop does that) doesn't make them walk again. */
      for (int n = 0; n < ROUNDS; n++)
        {
          extras[n] = 0;
          for (int k = 0; k < 10; k++)
            {
              [TRLoader loadDocument: [TRMarkupDocument documentWithString: @"<row><label id=\"x\">x</label></row>" name: @"s" error: NULL]
                               owner: nil error: NULL];
              double t = Now();
              [TRLoader viewWithIdentifier: rowIds[90 + (n * 10 + k) % 100] inView: root];
              extras[n] += (Now() - t) / 10;
            }
        }
      double after = Median(extras);
      printf("     a lookup after a scratch load %.3f ms\n", after);
      Expect("...lookups stay fast with scratch documents built in between", after < walk / 5);

      /* A root not in a window keeps its answers right too. */
      TRBoxView *loose = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
                            @"<column><label id=\"a\" no-outlet=\"yes\">a</label></column>" name: @"loose" error: NULL] owner: nil error: NULL];
      [TRLoader viewWithIdentifier: @"a" inView: loose];
      [TRLoader viewWithIdentifier: @"b" inView: loose];
      NSTextField *b = TestLabel(@"b");
      [b setIdentifier: @"b"];
      [loose addSubview: b style: nil];
      Expect("a root outside a window finds a view added after its lookups", [TRLoader viewWithIdentifier: @"b" inView: loose] == b);
      NSTextField *c = TestLabel(@"c");
      [loose addSubview: c style: nil];
      [TRLoader viewWithIdentifier: @"c" inView: loose];
      [c setIdentifier: @"c"];
      Expect("...and an id given to a view already in it", [TRLoader viewWithIdentifier: @"c" inView: loose] == c);

      /* 2. Several role props, one rebuild. */
      NSView *row = [TRLoader viewWithIdentifier: @"r20" inView: root];
      NSView *ref = [TRLoader viewWithIdentifier: @"r21" inView: root];
      BOOL has = [row respondsToSelector: @selector(tr_setRoleValues:)];
      Expect("NSView has -tr_setRoleValues:", has);
      if (has)
        {
          Method m = class_getClassMethod([TRLoader class], @selector(loadDocument:owner:options:error:));
          gOrigLoad = method_setImplementation(m, (IMP)CountingLoad);
          gLoads = 0;
          BOOL ok = [row tr_setRoleValues: @{ @"title": @"Ada", @"subtitle": @"Lunch?", @"meta": @"10:02" }];
          int batchLoads = gLoads;
          gLoads = 0;
          [ref tr_setRoleValue: @"Ada" forProp: @"title"];
          [ref tr_setRoleValue: @"Lunch?" forProp: @"subtitle"];
          [ref tr_setRoleValue: @"10:02" forProp: @"meta"];
          int singleLoads = gLoads;
          method_setImplementation(m, gOrigLoad);
          printf("     loads: %d for three props at once, %d one at a time\n", batchLoads, singleLoads);
          Expect("three props at once: YES, and a third of the rebuilds (one, not three)", ok && batchLoads > 0 && batchLoads * 3 == singleLoads);
          Expect("...the same props as one at a time",
                 [[row tr_roleValueForProp: @"title"] isEqualToString: @"Ada"] && [[row tr_roleValueForProp: @"meta"] isEqualToString: @"10:02"]
                 && [[row tr_roleValueForProp: @"subtitle"] isEqualToString: [ref tr_roleValueForProp: @"subtitle"]]);
          Expect("...and the row shows them", Text(row, @"Ada") != nil && Text(row, @"Lunch?") != nil && Text(row, @"10:02") != nil);
          Expect("NSNull removes a prop", [row tr_setRoleValues: @{ @"meta": [NSNull null] }] && [row tr_roleValueForProp: @"meta"] == nil);
          Expect("an unknown prop: NO, and nothing changes",
                 ![row tr_setRoleValues: @{ @"title": @"Bob", @"no-such-prop": @"x" }] && [[row tr_roleValueForProp: @"title"] isEqualToString: @"Ada"]);
          Expect("the same values again: YES, no rebuild",
                 ({ gLoads = 0; gOrigLoad = method_setImplementation(m, (IMP)CountingLoad);
                    BOOL same = [row tr_setRoleValues: @{ @"title": @"Ada" }]; method_setImplementation(m, gOrigLoad); same && gLoads == 0; }));
        }

      ScrollbarAutoResize();

      /* Close it: a window with a <window-header>'s toolbar released
         without -close crashes gnustep-gui 0.32.0 now and then at the
         pool's drain (its validation center keeps the freed window;
         docs/known-issues.md). */
      [w close];
      printf(gFail ? "SPEEDIDS FAIL\n" : "SPEEDIDS OK\n");
    }
  return gFail ? 1 : 0;
}
