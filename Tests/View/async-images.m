/* <image src="https://..."> and bind-src= (0.20, headless), against a
   server on this machine (image-server.py): off by default, placeholder
   and states, one request for several views, what's dropped, what's
   refused, a cache of bounded bytes, lists and components, and the main
   thread free meanwhile. Prints ASYNCIMAGES OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRElementRegistry.h"
#import "../../Source/View/TRAsyncImage.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Model : NSObject
@property (nonatomic, strong) id photo;
@property (nonatomic, copy) NSArray *people;
@end
@implementation Model
@end

static int gPort;
static NSString *At(NSString *path) { return [NSString stringWithFormat: @"http://127.0.0.1:%d/%@", gPort, path]; }
static NSString *gDir;
static NSWindow *gWin;
static TRBoxView *gRoot;
static Model *gModel;
static TRElementRegistry *gRegistry;
static NSError *gError;

/* The last document gone first: its images follow the model too. */
static BOOL Build(NSString *src, BOOL remote);
static BOOL Load(NSString *src, BOOL remote)
{
  @autoreleasepool
    {
      gRoot = nil;
      [gWin setContentView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 1, 1)]];
    }
  return Build(src, remote);
}
static BOOL Build(NSString *src, BOOL remote)
{
  @autoreleasepool
    {
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: [gDir stringByAppendingPathComponent: @"d.trellis"] error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = gModel;
  o.registry = gRegistry;
  o.loadsRemoteImages = remote;
  gRoot = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
  gError = err;
  if (gRoot == nil) return NO;
  [gWin setContentView: gRoot];
  [gRoot setFrame: NSMakeRect(0, 0, 400, 300)];
  [gRoot layoutTrellis];
  return YES;
    }
}
static BOOL Until(double seconds, BOOL (^done)(void))
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
#if defined(GNUSTEP) && GNUSTEP_BASE_MAJOR_VERSION == 1 && GNUSTEP_BASE_MINOR_VERSION < 32
  /* gnustep-base before 1.32 now and then never starts a request made as
     another is cancelled: ask for the picture again. */
  NSDate *late = [NSDate dateWithTimeIntervalSinceNow: 2.5];
#endif
  while (!done() && [end timeIntervalSinceNow] > 0)
    @autoreleasepool
      {
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
#if defined(GNUSTEP) && GNUSTEP_BASE_MAJOR_VERSION == 1 && GNUSTEP_BASE_MINOR_VERSION < 32
        if (gModel.photo != nil && [late timeIntervalSinceNow] < 0 && TRImageFetchesRunning() > 0)
          {
            printf("     (a request gnustep-base didn't start: asked again)\n");
            late = [NSDate dateWithTimeIntervalSinceNow: 2.5];
            id same = gModel.photo;
            gModel.photo = nil;
            [TRLoader applyPendingBindings];
            gModel.photo = same;
            [TRLoader applyPendingBindings];
          }
#endif
      }
  return done();
}
static NSImageView *Pic(NSString *i) { return (NSImageView *)[TRLoader viewWithIdentifier: i inView: gRoot]; }
static BOOL Is(NSView *v, NSString *state) { return [[(TRBoxView *)[v superview] nodeForSubview: v] hasTrellisState: state]; }
static CGFloat Wide(NSImageView *v) { return [[v image] size].width; }
static BOOL Settled(void) { return TRImageFetchesRunning() == 0; }
static void All(NSView *v, NSMutableArray *out)
{
  if ([v isKindOfClass: [TRAsyncImageView class]]) [out addObject: v];
  for (NSView *s in [v subviews]) All(s, out);
}
/* How often the server was asked for it. */
static int Asked(NSString *path)
{
  NSString *log = [NSString stringWithContentsOfFile: [gDir stringByAppendingPathComponent: @"asked"] encoding: NSUTF8StringEncoding error: NULL];
  int n = 0;
  for (NSString *l in [log componentsSeparatedByString: @"\n"]) if ([l isEqualToString: path]) n++;
  return n;
}
static BOOL Refused(NSString *path)
{
  gModel.photo = At(path);
  [TRLoader applyPendingBindings];
  BOOL ok = Until(20, ^{ return Settled(); }) && Is(Pic(@"p"), @"failed") && !Is(Pic(@"p"), @"loading") && Wide(Pic(@"p")) == 10;
  gModel.photo = nil;
  [TRLoader applyPendingBindings];
  return ok;
}

static void WritePNG(NSString *name, int w, int h)
{
  NSBitmapImageRep *r = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: w pixelsHigh: h bitsPerSample: 8 samplesPerPixel: 3
                                                                  hasAlpha: NO isPlanar: NO colorSpaceName: NSCalibratedRGBColorSpace bytesPerRow: 0 bitsPerPixel: 0];
  memset([r bitmapData], 0x80, (size_t)([r bytesPerRow] * h));
#ifdef GNUSTEP
  NSData *d = [r representationUsingType: NSPNGFileType properties: @{}];
#else
  NSData *d = [r representationUsingType: NSBitmapImageFileTypePNG properties: @{}];
#endif
  [d writeToFile: [gDir stringByAppendingPathComponent: name] atomically: YES];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gDir = [NSTemporaryDirectory() stringByAppendingPathComponent: [[NSProcessInfo processInfo] globallyUniqueString]];
      [[NSFileManager defaultManager] createDirectoryAtPath: gDir withIntermediateDirectories: YES attributes: nil error: NULL];
      NSTask *server = [NSTask new];
      NSPipe *said = [NSPipe pipe], *hold = [NSPipe pipe];
      [server setLaunchPath: @"/usr/bin/env"];
      [server setArguments: @[ @"python3", @"Tests/View/image-server.py", [gDir stringByAppendingPathComponent: @"asked"] ]];
      [server setStandardOutput: said];
      [server setStandardInput: hold];
      [server launch];
      NSData *line = [[said fileHandleForReading] availableData];
      gPort = [[[NSString alloc] initWithData: line encoding: NSUTF8StringEncoding] intValue];
      if (gPort == 0) { printf("FAIL no server\n"); return 1; }
      WritePNG(@"none.png", 10, 10);
      WritePNG(@"file.png", 30, 30);
      gModel = [Model new];
      gRegistry = [TRElementRegistry new];
      [gRegistry registerComponentsFromString: @"<components><component name=\"face\"><prop name=\"photo\" type=\"string\"/>"
        @"<row><image bind-src=\"photo\" style=\"width: 20px; height: 20px\"/></row></component></components>" name: @"lib" error: NULL];
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      NSString *one = @"<column style=\"align-items: flex-start\"><image id=\"p\" no-outlet=\"yes\" bind-src=\"photo\" placeholder=\"none.png\"/></column>";

      Expect("http isn't fetched", Load(one, YES) && Refused(@"red") && TRImageFetches() == 0);
      gTRImagesAllowLoopback = YES;
      Expect("off by default: the placeholder, failed, nothing asked for", Load(one, NO) && Refused(@"red") && TRImageFetches() == 0 && Asked(@"/red") == 0);

      if (!TRImageLoadsAddresses())
        {
          /* A gnustep-base without NSURLSession (the Debian packages of
             1.31.1): what the rest needs isn't there. */
          printf("     no NSURLSession here: an address fails, a file loads\n");
          Expect("an address: the placeholder, failed, nothing asked for", Load(one, YES) && Refused(@"red") && Refused(@"blue") && Asked(@"/red") == 0);
          gModel.photo = @"file.png";
          [TRLoader applyPendingBindings];
          Expect("a file beside the document loads", Until(5, ^{ return (BOOL)(Wide(Pic(@"p")) == 30); }));
          [gWin close];
          [[hold fileHandleForWriting] closeFile];
          [server waitUntilExit];
          [[NSFileManager defaultManager] removeItemAtPath: gDir error: NULL];
          printf("%s\n", gFail ? "ASYNCIMAGES FAIL" : "ASYNCIMAGES OK");
          return gFail ? 1 : 0;
        }

      Expect("no value: the placeholder, no state", Load(one, YES) && Wide(Pic(@"p")) == 10 && !Is(Pic(@"p"), @"loading") && !Is(Pic(@"p"), @"failed"));
      gModel.photo = At(@"slow");
      NSDate *t = [NSDate date];
      [TRLoader applyPendingBindings];
      Expect("a slow one: back at once, loading, the placeholder meanwhile",
             -[t timeIntervalSinceNow] < 0.2 && Is(Pic(@"p"), @"loading") && Wide(Pic(@"p")) == 10);
      __block int turns = 0;
      BOOL came = Until(5, ^{ turns++; return (BOOL)(Wide(Pic(@"p")) == 40); });
      Expect("...then the picture, the main thread's loop running all along", came && turns > 10 && !Is(Pic(@"p"), @"loading") && !Is(Pic(@"p"), @"failed"));
      [gRoot layoutTrellis];
      Expect("...at its size", NSWidth([Pic(@"p") frame]) == 40 && NSHeight([Pic(@"p") frame]) == 20);
      gModel.photo = [NSURL URLWithString: At(@"slow")];
      [TRLoader applyPendingBindings];
      gModel.photo = nil;
      [TRLoader applyPendingBindings];
      gModel.photo = At(@"slow");
      [TRLoader applyPendingBindings];
      Expect("asked for again: there at once, from the cache", Wide(Pic(@"p")) == 40 && Asked(@"/slow") == 1);

      Expect("a 404 with a picture in it: failed", Refused(@"missing"));
      Expect("not a picture", Refused(@"text"));
      Expect("a kind whose size isn't known first", Refused(@"tiff"));
      Expect("one of 51 million pixels", Refused(@"bomb"));
      Expect("more than 20 MB, no length said", Refused(@"huge"));
      int red = Asked(@"/red");
      Expect("sent on to an address that isn't allowed", Refused(@"away") && Asked(@"/red") == red);
      gModel.photo = At(@"moved");
      [TRLoader applyPendingBindings];
      Expect("sent on to one that is", Until(5, ^{ return (BOOL)(Wide(Pic(@"p")) == 40); }));
      gModel.photo = At(@"missing");
      [TRLoader applyPendingBindings];
      Until(5, ^{ return Settled(); });
      gModel.photo = [NSURL URLWithString: At(@"missing")];
      int before = Asked(@"/missing");
      [TRLoader applyPendingBindings];
      Until(5, ^{ return Settled(); });
      int after = Asked(@"/missing");
      Expect("a failure isn't kept: asked again, it's tried again", after == before + 1);
      if (after != before + 1) printf("     asked %d times, then %d; %s, %s\n", before, after, Settled() ? "over" : "running", Is(Pic(@"p"), @"failed") ? "failed" : "not failed");

      /* The last one asked for is the one shown. */
      gModel.photo = At(@"slow?2");
      [TRLoader applyPendingBindings];
      gModel.photo = At(@"blue");
      [TRLoader applyPendingBindings];
      Expect("another before it came: the first is dropped", TRImageFetchesRunning() == 1);
      Until(5, ^{ return Settled(); });
      Until(0.8, ^{ return NO; });
      NSBitmapImageRep *r = (NSBitmapImageRep *)[[[Pic(@"p") image] representations] firstObject];
      NSUInteger px[5] = { 0 };
      [r getPixel: px atX: 5 y: 5];
      Expect("...and never shows late", px[2] == 255 && px[0] == 0);

      /* Several views, one request; gone, none. */
      gModel.photo = nil;
      NSString *src = At(@"slow?3");
      Load([NSString stringWithFormat: @"<column><image id=\"a\" no-outlet=\"yes\" src=\"file:///nowhere.png\"/><image id=\"f\" no-outlet=\"yes\" bind-src=\"photo\"/></column>"], YES);
      Expect("a file that isn't there: failed", Until(5, ^{ return Is(Pic(@"a"), @"failed"); }));
      gModel.photo = @"file.png";
      [TRLoader applyPendingBindings];
      Expect("a file beside the document, off the main thread too", Is(Pic(@"f"), @"loading") && Until(5, ^{ return (BOOL)(Wide(Pic(@"f")) == 30); }));
      WritePNG(@"file.png", 31, 30);
      gModel.photo = nil; [TRLoader applyPendingBindings];
      gModel.photo = @"file.png"; [TRLoader applyPendingBindings];
      Expect("...changed on disk: read again", Until(5, ^{ return (BOOL)(Wide(Pic(@"f")) == 31); }));

      gModel.photo = src;
      gModel.people = @[ @{ @"photo": src }, @{ @"photo": src }, @{ @"photo": src } ];
      Load(@"<column><image id=\"a\" no-outlet=\"yes\" bind-src=\"photo\"/><face photo=\"{x}\"/><each items=\"people\"><row><image bind-src=\"photo\"/></row></each>"
           @"<virtual items=\"people\" template=\"face\" style=\"height: 100px\"/></column>", YES);
      if (gRoot == nil) printf("     %s\n", [[gError localizedDescription] UTF8String]);
      Until(5, ^{ return Settled(); });
      NSMutableArray *views = [NSMutableArray array];
      All(gRoot, views);
      int shown = 0;
      for (NSImageView *v in views) if (Wide(v) == 40) shown++;
      Expect("in an <each>, and in a list's components", shown == 7);
      Expect("seven views, one request", Asked(@"/slow?3") == 1);

      gModel.photo = nil;
      gModel.people = @[];
      @autoreleasepool { Load([NSString stringWithFormat: @"<column><image src=\"%@\"/></column>", @"https://127.0.0.1:1/x.png"], YES); }
      Expect("an https address in src=, by itself: on its way", TRImageFetchesRunning() == 1);
      @autoreleasepool { [gWin setContentView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 1, 1)]]; gRoot = nil; [views removeAllObjects]; }
      Expect("its view gone: dropped at once", Settled());

      /* The cache: bytes of pixels, 1500 x 1500 x 3 or more each. */
      gModel.photo = nil;
      Load(one, YES);
      TRImageCacheEmpty();
      BOOL within = YES;
      NSUInteger each = 0;
      for (int i = 0; i < 9; i++)
        {
          gModel.photo = At([NSString stringWithFormat: @"wide?%d", i]);
          [TRLoader applyPendingBindings];
          Until(10, ^{ return Settled(); });
          if (i == 0) each = TRImageCacheBytes();
          if (TRImageCacheBytes() > TR_IMAGE_CACHE_BYTES) within = NO;
        }
      Expect("decoded bytes are counted, not the file's few", each >= 1500 * 1500 * 3);
      Expect("never more than the limit, and full to within one", within && TRImageCacheBytes() + each > TR_IMAGE_CACHE_BYTES);
      gModel.photo = At(@"wide?8");
      [TRLoader applyPendingBindings];
      gModel.photo = At(@"wide?0");
      [TRLoader applyPendingBindings];
      Until(10, ^{ return Settled(); });
      Expect("the ones used last are kept", Asked(@"/wide?8") == 1 && Asked(@"/wide?0") == 2);

      /* What a header says. */
      const unsigned char jpeg[] = { 0xff, 0xd8, 0xff, 0xe0, 0, 4, 1, 2, 0xff, 0xc0, 0, 17, 8, 0x01, 0x02, 0x03, 0x04, 3, 0, 0, 0 };
      NSUInteger w = 0, h = 0;
      Expect("a JPEG's size, past its other segments", TRImagePixels([NSData dataWithBytes: jpeg length: sizeof jpeg], &w, &h) && w == 0x304 && h == 0x102);
      BOOL safe = YES;
      for (NSUInteger n = 0; n < sizeof jpeg; n++) if (TRImagePixels([NSData dataWithBytes: jpeg length: n], &w, &h) && n < 17) safe = NO;
      Expect("...cut short, none", safe);

      struct { NSString *src, *says; } bad[] = {
        { @"<column><image src=\"http://pictures.example/a.png\"/></column>", @"an https address" },
        { @"<column><image src=\"a.png\" bind-src=\"photo\"/></column>", @"use one" },
        { @"<column><image src=\"a.png\" placeholder=\"b.png\"/></column>", @"there at once" },
        { @"<column><image bind-src=\"!photo\"/></column>", @"use a key path" },
      };
      for (int i = 0; i < 4; i++)
        Expect([[@"an error: " stringByAppendingString: bad[i].says] UTF8String],
               !Load(bad[i].src, YES) && [[gError localizedDescription] rangeOfString: bad[i].says].length > 0);
      [gWin close];
      [[hold fileHandleForWriting] closeFile];
      [server waitUntilExit];
      [[NSFileManager defaultManager] removeItemAtPath: gDir error: NULL];
    }
  printf("%s\n", gFail ? "ASYNCIMAGES FAIL" : "ASYNCIMAGES OK");
  return gFail ? 1 : 0;
}
