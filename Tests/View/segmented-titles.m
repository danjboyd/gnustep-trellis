/* setSelectedTitles: on <segmented> (mail-client, 2026-12-28): on a
   pick-one control the named segment becomes the selected segment
   (selectedSegment, which themes such as Cromatica draw from), whichever
   place it has; a title no segment has leaves none picked; on a
   pick-any control every named segment is picked and the rest are not.
   setSelectedSegment: is the control. Prints SEGTITLES OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSString *Picked(TRSegmentedControl *s)
{
  NSMutableString *m = [NSMutableString string];
  for (NSInteger i = 0; i < [s segmentCount]; i++) [m appendString: [s isSelectedForSegment: i] ? @"1" : @"0"];
  return [NSString stringWithFormat: @"%@ selectedSegment %ld", m, (long)[s selectedSegment]];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString:
        @"<row><segmented id=\"how\" no-outlet=\"yes\" items=\"Teams, In person, Phone\" selected=\"Teams\"/>"
        @"<segmented id=\"filter\" no-outlet=\"yes\" tracking=\"any\" items=\"Working, Waiting, Idle\"/></row>"
                                                              name: @"seg.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (root == nil) { printf("FAIL load: %s\nSEGTITLES FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      TRSegmentedControl *how = (TRSegmentedControl *)[TRLoader viewWithIdentifier: @"how" inView: root];
      TRSegmentedControl *filter = (TRSegmentedControl *)[TRLoader viewWithIdentifier: @"filter" inView: root];

      [how setSelectedSegment: 1];
      printf("     setSelectedSegment: 1 -> %s\n", [Picked(how) UTF8String]);
      Expect("control: setSelectedSegment: picks the middle one", [how selectedSegment] == 1);

      for (NSInteger want = 0; want < 3; want++)
        {
          [how setSelectedSegment: (want + 1) % 3];
          NSString *t = [how labelForSegment: want];
          [how setSelectedTitles: @[ t ]];
          printf("     setSelectedTitles: %s -> %s\n", [t UTF8String], [Picked(how) UTF8String]);
          Expect([[NSString stringWithFormat: @"pick-one: \"%@\" becomes the selected segment", t] UTF8String],
                 [how selectedSegment] == want && [how isSelectedForSegment: want]
                 && [[how selectedTitles] isEqualToArray: @[ t ]]);
        }
      [how setSelectedTitles: @[ @"Fax" ]];
      printf("     setSelectedTitles: Fax -> %s\n", [Picked(how) UTF8String]);
      Expect("pick-one: a title no segment has leaves none picked", [[how selectedTitles] count] == 0);

      [filter setSelectedTitles: @[ @"Working", @"Idle" ]];
      printf("     any: Working, Idle -> %s\n", [Picked(filter) UTF8String]);
      Expect("pick-any: every named segment, and only those",
             [filter isSelectedForSegment: 0] && ![filter isSelectedForSegment: 1] && [filter isSelectedForSegment: 2]);
      [filter setSelectedTitles: @[ @"Waiting" ]];
      Expect("pick-any: a new list replaces the old one", [[filter selectedTitles] isEqualToArray: @[ @"Waiting" ]]);

      printf("%s\n", gFail ? "SEGTITLES FAIL" : "SEGTITLES OK");
      return gFail ? 1 : 0;
    }
}
