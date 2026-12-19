/* focus-within (a pack's focus kind on an entry-row) after every event,
   cheaply (mail-client's 4 h soak: walking thousands of registered rows on
   each NSWindowDidUpdate was 32% of Mail's stall time):
   - Tab from one row's field to the next row's field moves the ring,
     though the first responder (the field editor) is the same object;
   - an update with nothing changed walks no rows;
   - a row registered later, or a new focused view, gets a full pass;
   - a row taken out of the window loses its ring.
   Prints FOCUSWITHIN OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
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

/* Counts -window asked of a TRBoxView: the walk asks each root. */
static long gWindowAsks;
static IMP gWindowIMP;
static id CountingWindow(id self, SEL _cmd)
{
  gWindowAsks++;
  return ((id (*)(id, SEL))gWindowIMP)(self, _cmd);
}

static TRBoxView *Load(NSString *src)
{
  NSError *err = nil;
  TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"fw.trellis" error: &err]
                                     owner: nil error: &err];
  if (root == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
  return root;
}

static BOOL On(TRBoxView *row) { return [row.node hasTrellisState: @"focus-within"]; }

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      TRRolePack *fp = [TRRolePack packWithComponentsString:
        @"<components roles-version=\"1\">"
        @"<kind element=\"entry-row\" name=\"focus\">background-color: #ff0000</kind></components>"
                                                       name: @"focus pack" error: NULL];
      [TRRolePack registerPack: fp forTheme: [TRRolePack activeThemeName]];

      /* Rows a list keeps built but out of any window: they register too. */
      NSMutableArray *cached = [NSMutableArray array];
      TRBoxView *many = Load(@"<column><entry-row label=\"A\"><field/></entry-row></column>");
      for (int i = 0; i < 300; i++)
        [cached addObject: Load(@"<column><entry-row label=\"Cached\"><field/></entry-row></column>")];

      TRBoxView *root = Load(@"<column>"
                             @"<entry-row id=\"r1\" no-outlet=\"yes\" label=\"Name\"><field id=\"f1\" no-outlet=\"yes\"/></entry-row>"
                             @"<entry-row id=\"r2\" no-outlet=\"yes\" label=\"Mail\"><field id=\"f2\" no-outlet=\"yes\"/></entry-row>"
                             @"</column>");
      if (root == nil || many == nil) return 1;
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 200) styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [w orderFront: nil];
      TRBoxView *r1 = (TRBoxView *)[TRLoader viewWithIdentifier: @"r1" inView: root];
      TRBoxView *r2 = (TRBoxView *)[TRLoader viewWithIdentifier: @"r2" inView: root];
      NSView *f1 = [TRLoader viewWithIdentifier: @"f1" inView: root];
      NSView *f2 = [TRLoader viewWithIdentifier: @"f2" inView: root];

      [w makeFirstResponder: f1];
      TRUpdateFocusWithin(w);
      id editor1 = [w firstResponder];
      Expect("the first row's field focused: its row has focus-within", On(r1) && !On(r2));
      [w makeFirstResponder: f2];
      TRUpdateFocusWithin(w);
      Expect("Tab to the next row's field: the ring moves", !On(r1) && On(r2));
      if ([editor1 isKindOfClass: [NSTextView class]] && [(NSTextView *)editor1 isFieldEditor])
        printf("     (the same field editor both times: %s)\n", editor1 == [w firstResponder] ? "yes" : "no");

      Method m = class_getInstanceMethod([TRBoxView class], @selector(window));
      gWindowIMP = method_getImplementation(m);
      class_addMethod([TRBoxView class], @selector(window), (IMP)CountingWindow, method_getTypeEncoding(m))
        || (method_setImplementation(class_getInstanceMethod([TRBoxView class], @selector(window)), (IMP)CountingWindow), YES);
      gWindowAsks = 0;
      for (int i = 0; i < 100; i++) TRUpdateFocusWithin(w);
      long idle = gWindowAsks;
      Expect("100 updates with nothing changed walk no rows", idle == 0);
      if (idle) printf("     -window asked %ld times\n", idle);

      gWindowAsks = 0;
      [w makeFirstResponder: f1];
      TRUpdateFocusWithin(w);
      Expect("a new focused view gets a full pass", gWindowAsks >= 300 && On(r1) && !On(r2));

      gWindowAsks = 0;
      TRBoxView *late = Load(@"<column><entry-row label=\"Late\"><field/></entry-row></column>");
      TRUpdateFocusWithin(w);
      Expect("a row registered since gets a full pass", late != nil && gWindowAsks >= 300);

      [r1 removeFromSuperview];
      [w makeFirstResponder: f2];
      TRUpdateFocusWithin(w);
      Expect("a row taken out of the window loses its ring", !On(r1));

      printf(gFail ? "FOCUSWITHIN FAIL\n" : "FOCUSWITHIN OK\n");
    }
  return gFail ? 1 : 0;
}
