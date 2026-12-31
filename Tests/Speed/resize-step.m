/* The time of one 20 pt resize step with 300 chat-like entries laid out in
   a <scroll> (after aimanager-chat's reproducer; made-up text), without
   drawing. scripts/speed-against-release.sh runs it with two builds of
   Trellis: it uses only what older releases have.
   resize-step auto|always [entries=300] [steps=20]: prints the CPU ms. */
#import <AppKit/AppKit.h>
#import "TRLoader.h"
#import "TRBoxView.h"
#include <time.h>

static NSString *const kMarkup =
  @"<column class=\"chat\"><scroll id=\"log\" class=\"log\" scrollbar=\"BAR\"><column id=\"entries\" class=\"entries\"/></scroll></column>\n"
  @"<template id=\"msg\"><column class=\"msg\">\n"
  @"  <row class=\"who\"><label class=\"mark\">P</label><label>Pax</label><label class=\"time\">10:00 AM</label></row>\n"
  @"  <column class=\"body\">\n"
  @"    <text><b>Report</b></text>\n"
  @"    <text>The <b>run</b> finished; see the page and <code>file_7.m</code>.</text>\n"
  @"    <text>First point with some words in it</text>\n"
  @"    <text>Second point, a little longer than the first one was</text>\n"
  @"    <text>Third</text>\n"
  @"    <column class=\"code\"><row class=\"codehead\"><label class=\"lang\">sh</label><button kind=\"flat\">Copy</button></row>\n"
  @"      <text class=\"codetext\">make -s -C app and run 7</text></column>\n"
  @"    <text>Then a closing paragraph with enough words to wrap over two lines in the window, as most do.</text>\n"
  @"  </column></column></template>\n"
  @"<style>\n"
  @"  .chat, .log { flex-grow: 1; min-height: 0; }\n"
  @"  .entries { padding: 16px; gap: 2px; } .msg { gap: 2px; } .who { gap: 8px; align-items: center; }\n"
  @"  .mark { width: 24px; height: 24px; } .time { color: GrayText; } .body { padding-left: 32px; gap: 8px; }\n"
  @"  .code { padding: 0 8px 8px; } .codehead { align-items: center; } .lang { flex-grow: 1; color: GrayText; }\n"
  @"  .codetext { font-family: monospace; }\n"
  @"</style>\n";

static double CPUms(void)
{
  struct timespec t;
  clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &t);
  return t.tv_sec * 1e3 + t.tv_nsec / 1e6;
}

int main(int argc, char **argv)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSString *bar = argc > 1 ? @(argv[1]) : @"auto";
      int count = argc > 2 ? atoi(argv[2]) : 300, steps = argc > 3 ? atoi(argv[3]) : 20;
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: [kMarkup stringByReplacingOccurrencesOfString: @"BAR" withString: bar]
                                                              name: @"resize-step" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (root == nil) { fprintf(stderr, "load: %s\n", [[err description] UTF8String]); return 2; }
      NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 700, 700) styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: YES];
      [win setReleasedWhenClosed: NO];
      [win setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 700, 700)];
      TRBoxView *entries = (TRBoxView *)[TRLoader viewWithIdentifier: @"entries" inView: root];
      for (int i = 0; i < count; i++)
        @autoreleasepool
          {
            NSView *m = [TRLoader instantiateTemplate: @"msg" ofDocument: doc owner: nil error: &err];
            if (m == nil) { fprintf(stderr, "template: %s\n", [[err description] UTF8String]); return 2; }
            [entries addSubview: m style: nil];
          }
      [root layoutTrellis];
      double t = CPUms();
      for (int s = 0; s < steps; s++)
        @autoreleasepool { [root setFrame: NSMakeRect(0, 0, s % 2 ? 700 : 680, 700)]; [root layoutTrellis]; }
      printf("%.2f\n", (CPUms() - t) / steps);
      [win close];
    }
  return 0;
}
