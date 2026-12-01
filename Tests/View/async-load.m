/* +[TRLoader loadFile:owner:completionHandler:] (headless): the call
   returns at once; the file is parsed and its image decoded off the main
   thread; the handler runs on the main thread with a box laid out like
   one from the blocking +loadFile:owner:error:, with the image in place;
   a missing file gives nil and an error, also on the main thread.
   Prints ASYNCLOAD OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#include <unistd.h>

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* Where documents get parsed. */
static IMP gParseIMP;
static int gParsedOffMain = 0, gParsedOnMain = 0;
static id CountingParse(id self, SEL _cmd, NSString *path, NSError **err)
{
  if ([NSThread isMainThread]) gParsedOnMain++; else gParsedOffMain++;
  return ((id (*)(id, SEL, NSString *, NSError **))gParseIMP)(self, _cmd, path, err);
}

static NSString *Dump(TRBoxView *b)
{
  [b setFrame: NSMakeRect(0, 0, 320, 200)];
  [b layoutTrellis];
  return [[b.node frameDump] description];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      char tmpl[] = "/tmp/trellis-asyncload-XXXXXX";
      NSString *dir = [NSString stringWithUTF8String: mkdtemp(tmpl)];
      /* A 24x16 PNG next to the document. */
      NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 24 pixelsHigh: 16
          bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
          bytesPerRow: 24 * 4 bitsPerPixel: 32];
      memset([rep bitmapData], 0x80, 24 * 16 * 4);
      [[rep representationUsingType: NSPNGFileType properties: @{}] writeToFile:
        [dir stringByAppendingPathComponent: @"dot.png"] atomically: YES];
      NSString *path = [dir stringByAppendingPathComponent: @"Screen.trellis"];
      [@"<column class=\"c\"><label id=\"t\">Async</label><image id=\"img\" src=\"dot.png\"/>"
       @"<row><button id=\"b\" title=\"Go\"/></row></column>\n<style> .c { padding: 6px; gap: 4px; } </style>\n"
        writeToFile: path atomically: YES encoding: NSUTF8StringEncoding error: NULL];

      Method m = class_getClassMethod([TRMarkupDocument class], @selector(documentWithContentsOfFile:error:));
      gParseIMP = method_setImplementation(m, (IMP)CountingParse);

      __block TRBoxView *got = nil;
      __block NSError *gotErr = nil;
      __block BOOL called = NO, onMain = NO;
      [TRLoader loadFile: path owner: nil completionHandler: ^(TRBoxView *box, NSError *error) {
        called = YES; onMain = [NSThread isMainThread]; got = box; gotErr = error;
      }];
      Expect("the call returns before the handler runs", !called);
      NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 10];
      while (!called && [limit timeIntervalSinceNow] > 0)
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]];
      Expect("the handler runs, on the main thread, with a box", called && onMain && got != nil && gotErr == nil);
      Expect("the document was parsed off the main thread", gParsedOffMain == 1 && gParsedOnMain == 0);
      NSImageView *iv = (NSImageView *)[TRLoader viewWithIdentifier: @"img" inView: got];
      Expect("the image (decoded off the main thread) is in place, 24x16",
             [iv image] != nil && NSEqualSizes([[iv image] size], NSMakeSize(24, 16)));
      TRBoxView *sync = [TRLoader loadFile: path owner: nil error: NULL];
      Expect("the box is laid out like one from +loadFile:owner:error:", got && sync && [Dump(got) isEqualToString: Dump(sync)]);

      called = NO; got = nil; gotErr = nil;
      [TRLoader loadFile: [dir stringByAppendingPathComponent: @"Missing.trellis"] owner: nil
       completionHandler: ^(TRBoxView *box, NSError *error) {
        called = YES; onMain = [NSThread isMainThread]; got = box; gotErr = error;
      }];
      limit = [NSDate dateWithTimeIntervalSinceNow: 10];
      while (!called && [limit timeIntervalSinceNow] > 0)
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]];
      Expect("a missing file: nil and an error, on the main thread", called && onMain && got == nil && gotErr != nil);
      NSError *syncErr = nil;
      Expect("... and +loadFile:owner:error: reports a missing file too",
             [TRLoader loadFile: [dir stringByAppendingPathComponent: @"Missing.trellis"] owner: nil error: &syncErr] == nil
             && syncErr != nil);
      method_setImplementation(m, gParseIMP);
      [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
    }
  printf(gFail ? "ASYNCLOAD FAIL (%d)\n" : "ASYNCLOAD OK\n", gFail);
  return gFail ? 1 : 0;
}
