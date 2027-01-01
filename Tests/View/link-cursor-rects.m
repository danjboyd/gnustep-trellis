/* A rich label's link cursor rects (headless): -resetCursorRects gives each link the pointing hand over the same
   rectangle -rectForLinkAtRun: gives it, from one layout of the label, not one a link: 100 labels with three links
   each make 100 layouts. The times are printed, for information only. Prints LINKCURSORS OK. */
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

/* Every cursor rect a view adds, while recording. */
static NSMapTable<NSView *, NSMutableArray *> *gAdded;
static IMP gAdd;
static void RecordAdd(NSView *self, SEL _cmd, NSRect r, NSCursor *cursor)
{
  if (gAdded)
    {
      NSMutableArray *a = [gAdded objectForKey: self];
      if (!a) { a = [NSMutableArray array]; [gAdded setObject: a forKey: self]; }
      [a addObject: [NSValue valueWithRect: r]];
    }
  ((void (*)(id, SEL, NSRect, NSCursor *))gAdd)(self, _cmd, r, cursor);
}

/* Each layout of a label's text (-trellisLayoutWithContainer:origin:storage:, behind -rectForLinkAtRun:). */
static NSUInteger gLayouts;
static IMP gLayout;
static id CountLayout(id self, SEL _cmd, NSTextContainer **tc, NSPoint *origin, NSTextStorage * __strong *storage)
{
  gLayouts++;
  return ((id (*)(id, SEL, NSTextContainer **, NSPoint *, NSTextStorage * __strong *))gLayout)(self, _cmd, tc, origin, storage);
}

static void Labels(NSView *v, NSMutableArray *out)
{
  if ([v isKindOfClass: [TRRichLabel class]]) [out addObject: v];
  for (NSView *s in [v subviews]) Labels(s, out);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSMutableString *spec = [NSMutableString stringWithString: @"<column>\n"];
      for (int i = 0; i < 100; i++)
        [spec appendFormat: @"  <text>Row %d: see <a href=\"https://example.com/%d/a\">the first page</a> and "
                            @"<a href=\"https://example.com/%d/b\">the second one</a>, or <b>else</b> "
                            @"<a href=\"https://example.com/%d/c\">a third link that is long enough to wrap onto the next line "
                            @"of a narrow row</a>.</text>\n", i, i, i, i];
      [spec appendString: @"</column>\n"];
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: spec name: @"link-cursor-rects" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      Expect("the 100 rows load", root != nil);
      if (!root) { printf("%s\n", [[err description] UTF8String]); return 1; }
      NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 320, 4000) styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: NO];
      [root setFrame: NSMakeRect(0, 0, 320, 4000)];
      [win setContentView: root];
      [root layoutTrellis];
      NSMutableArray *labels = [NSMutableArray array];
      Labels(root, labels);
      Expect("100 rich labels", [labels count] == 100);

      gAdd = method_setImplementation(class_getInstanceMethod([NSView class], @selector(addCursorRect:cursor:)), (IMP)RecordAdd);
      Method lay = class_getInstanceMethod([TRRichLabel class], @selector(trellisLayoutWithContainer:origin:storage:));
      Expect("the label's layout can be counted", lay != NULL);
      if (lay) gLayout = method_setImplementation(lay, (IMP)CountLayout);
      gAdded = [NSMapTable strongToStrongObjectsMapTable];
      gLayouts = 0;
      NSDate *t0 = [NSDate date];
      for (TRRichLabel *l in labels) { [l discardCursorRects]; [l resetCursorRects]; }
      double ms = -[t0 timeIntervalSinceNow] * 1000;
      NSUInteger layouts = gLayouts;
      if (lay) method_setImplementation(lay, gLayout);
      NSMapTable *added = gAdded;
      gAdded = nil;
      method_setImplementation(class_getInstanceMethod([NSView class], @selector(addCursorRect:cursor:)), gAdd);

      /* The same rectangles, link by link, as -rectForLinkAtRun: (a layout for each). */
      NSUInteger same = 0, links = 0;
      NSDate *t1 = [NSDate date];
      for (TRRichLabel *l in labels)
        {
          NSMutableArray *want = [NSMutableArray array];
          NSArray *runs = [l trellisRuns];
          for (NSUInteger i = 0; i < [runs count]; i++)
            if (runs[i][@"link"])
              {
                NSRect r = [l rectForLinkAtRun: i];
                if (!NSIsEmptyRect(r)) [want addObject: [NSValue valueWithRect: r]];
              }
          links += [want count];
          NSArray *got = [added objectForKey: l] ?: @[];
          BOOL equal = [got count] == [want count];
          for (NSValue *v in want) if (![got containsObject: v]) equal = NO;
          if (equal) same++;
        }
      double oneEach = -[t1 timeIntervalSinceNow] * 1000;
      char what[200];
      snprintf(what, sizeof what, "each label's cursor rects are its links' rectangles (%lu of 100 labels, %lu links)",
               (unsigned long)same, (unsigned long)links);
      Expect(what, same == 100 && links == 300);
      snprintf(what, sizeof what, "100 labels with 3 links reset their cursor rects from one layout each (%lu layouts)",
               (unsigned long)layouts);
      Expect(what, layouts == 100);
      printf("info: the reset took %.1f ms; a layout a link, as -rectForLinkAtRun: makes, %.1f ms\n", ms, oneEach);

      if (gFail) { printf("LINKCURSORS FAIL (%d)\n", gFail); return 1; }
      printf("LINKCURSORS OK\n");
      return 0;
    }
}
