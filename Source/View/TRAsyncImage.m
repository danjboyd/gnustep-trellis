/* TRAsyncImage.m - see TRAsyncImage.h.

   Everything here is the main thread's but the session's delegate and the
   work queue, which has one operation at a time: one picture is decoded at
   once, however many are asked for.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRAsyncImage.h"
#import "TRBoxView.h"
#include <dispatch/dispatch.h>

void TRSetBoundState(NSView *v, NSString *name, BOOL on);   /* TRBinding.m */

BOOL gTRImagesAllowLoopback = NO;
static NSUInteger gFetches;

/* ---- What a file says of its size ---- */

BOOL TRImagePixels(NSData *data, NSUInteger *wide, NSUInteger *high)
{
  const unsigned char *b = [data bytes];
  NSUInteger n = [data length];
  *wide = *high = 0;
  if (n >= 24 && memcmp(b, "\x89PNG\r\n\x1a\n", 8) == 0)
    {
      *wide = ((NSUInteger)b[16] << 24) | (b[17] << 16) | (b[18] << 8) | b[19];
      *high = ((NSUInteger)b[20] << 24) | (b[21] << 16) | (b[22] << 8) | b[23];
    }
  else if (n >= 10 && (memcmp(b, "GIF87a", 6) == 0 || memcmp(b, "GIF89a", 6) == 0))
    {
      *wide = b[6] | (b[7] << 8);
      *high = b[8] | (b[9] << 8);
    }
  else if (n >= 4 && b[0] == 0xff && b[1] == 0xd8)
    {
      /* Segments, up to the frame's header. */
      for (NSUInteger i = 2; i + 9 < n && b[i] == 0xff; )
        {
          unsigned char m = b[i + 1];
          if (m == 0xff) { i++; continue; }
          if (m >= 0xc0 && m <= 0xcf && m != 0xc4 && m != 0xc8 && m != 0xcc)
            {
              *high = (b[i + 5] << 8) | b[i + 6];
              *wide = (b[i + 7] << 8) | b[i + 8];
              break;
            }
          NSUInteger length = (b[i + 2] << 8) | b[i + 3];
          if (length < 2 || m == 0xda) break;
          i += 2 + length;
        }
    }
  return *wide > 0 && *high > 0;
}

/* ---- Kept pictures ---- */

@interface TRKeptImage : NSObject
{
@public
  NSArray *reps;
  NSUInteger bytes;
}
@end
@implementation TRKeptImage
@end

/* Not an NSCache, whose limit is advice (TRRecentCache+Internal.h). */
static NSMutableDictionary<NSString *, TRKeptImage *> *gKept;
static NSMutableArray<NSString *> *gOrder;   /* the one used last is last */
static NSUInteger gKeptBytes;

static NSArray *TRKeptReps(NSString *key)
{
  TRKeptImage *k = gKept[key];
  if (k == nil) return nil;
  [gOrder removeObject: key];
  [gOrder addObject: key];
  return k->reps;
}

static void TRDropKept(NSString *key)
{
  TRKeptImage *k = gKept[key];
  if (k == nil) return;
  gKeptBytes -= k->bytes;
  [gKept removeObjectForKey: key];
  [gOrder removeObject: key];
}

static void TRKeep(NSString *key, NSArray *reps)
{
  TRKeptImage *k = [TRKeptImage new];
  k->reps = reps;
  for (NSImageRep *r in reps)
    k->bytes += [r isKindOfClass: [NSBitmapImageRep class]]
      ? (NSUInteger)([(NSBitmapImageRep *)r bytesPerRow] * [r pixelsHigh] * ([(NSBitmapImageRep *)r isPlanar] ? [(NSBitmapImageRep *)r samplesPerPixel] : 1))
      : (NSUInteger)([r pixelsWide] * [r pixelsHigh] * 4);
  if (gKept == nil) { gKept = [NSMutableDictionary new]; gOrder = [NSMutableArray new]; }
  TRDropKept(key);
  if (k->bytes > TR_IMAGE_CACHE_BYTES / 2) return;
  while (gKeptBytes + k->bytes > TR_IMAGE_CACHE_BYTES && [gOrder count]) TRDropKept(gOrder[0]);
  gKept[key] = k;
  [gOrder addObject: key];
  gKeptBytes += k->bytes;
}

NSUInteger TRImageCacheBytes(void) { return gKeptBytes; }
void TRImageCacheEmpty(void) { [gKept removeAllObjects]; [gOrder removeAllObjects]; gKeptBytes = 0; }
NSUInteger TRImageFetches(void) { return gFetches; }

/* ---- One fetch, for everyone who wants that picture ---- */

/* A gnustep-base built without libcurl has no NSURLSession: files load
   there, and an address fails. */
#if defined(GNUSTEP) && !GS_HAVE_NSURLSESSION
#define TR_NO_SESSION 1
#endif

/* The header can say it's there when the library doesn't have it (the
   Debian packages of gnustep-base 1.31.1), and naming the class then stops
   every program from linking. So on GNUstep it's looked up by name. */
#ifndef TR_NO_SESSION
#ifdef GNUSTEP
#define TR_SESSION NSClassFromString(@"NSURLSession")
#define TR_SESSION_CONFIGURATION NSClassFromString(@"NSURLSessionConfiguration")
#else
#define TR_SESSION [NSURLSession class]
#define TR_SESSION_CONFIGURATION [NSURLSessionConfiguration class]
#endif
#endif

BOOL TRImageLoadsAddresses(void)
{
#ifdef TR_NO_SESSION
  return NO;
#else
  return TR_SESSION != Nil && TR_SESSION_CONFIGURATION != Nil;
#endif
}

@class TRAsyncImageView;

/* A view that waits. Not a weak-key NSMapTable: gnustep-base's crashes
   when it's gone through after a view has died. */
@interface TRImageWaiter : NSObject
{
@public
  __weak TRAsyncImageView *view;
  const void *who;     /* to find it by, from its -dealloc too */
}
@end
@implementation TRImageWaiter
@end

@interface TRImageFetch : NSObject
{
@public
  NSString *key;
  NSMutableArray<TRImageWaiter *> *waiters;
#ifndef TR_NO_SESSION
  NSURLSessionDataTask *task;
#endif
  NSMutableData *data;          /* the work queue's */
  BOOL dropped;                 /* the main thread's word, read on the work queue: worst case it's decoded for nothing */
}
- (void)leave:(TRAsyncImageView *)view;
@end

static NSMutableDictionary<NSString *, TRImageFetch *> *gRunning;

static NSOperationQueue *TRWork(void)
{
  static NSOperationQueue *q;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    q = [NSOperationQueue new];
    [q setMaxConcurrentOperationCount: 1];
    [q setName: @"Trellis images"];
  });
  return q;
}

NSUInteger TRImageFetchesRunning(void) { return [gRunning count]; }

static BOOL TRMayFetch(NSURL *u)
{
  NSString *scheme = [[u scheme] lowercaseString];
  if ([[u host] length] == 0) return NO;
  return [scheme isEqualToString: @"https"]
    || (gTRImagesAllowLoopback && [scheme isEqualToString: @"http"] && [[u host] isEqualToString: @"127.0.0.1"]);
}

@interface TRAsyncImageView ()
/* The one it waits for: it leaves any other at once. */
- (void)tr_fetched:(NSArray *)reps;
@end

@implementation TRImageFetch
- (void)leave:(TRAsyncImageView *)view
{
  for (NSUInteger i = [waiters count]; i-- > 0; ) if (waiters[i]->who == (__bridge const void *)view) [waiters removeObjectAtIndex: i];
  [self dropIfUnwanted];
}

- (NSArray *)views
{
  NSMutableArray *out = [NSMutableArray array];
  for (TRImageWaiter *w in waiters)
    {
      TRAsyncImageView *v = w->view;
      if (v) [out addObject: v];
    }
  return out;
}

- (void)dropIfUnwanted
{
  if (gRunning[key] != self || [waiters count]) return;
  dropped = YES;
  [gRunning removeObjectForKey: key];
#ifndef TR_NO_SESSION
  [task cancel];
#endif
}

/* On the main thread. */
- (void)done:(NSArray *)reps
{
  if (gRunning[key] != self) return;
  [gRunning removeObjectForKey: key];
  if (reps) TRKeep(key, reps);
  for (TRAsyncImageView *v in [self views]) [v tr_fetched: reps];
}

/* On the work queue. */
- (void)decode:(NSData *)bytes remote:(BOOL)remote
{
  NSArray *reps = nil;
  @autoreleasepool
    {
      NSUInteger w, h;
      BOOL known = TRImagePixels(bytes, &w, &h);
      /* From elsewhere, only a kind whose size is known before it's decoded:
         a small file can unpack to gigabytes. */
      if (!dropped && [bytes length] && (known ? w <= TR_IMAGE_PIXELS / h : !remote))
        {
          @try { reps = [NSBitmapImageRep imageRepsWithData: bytes]; }
          @catch (NSException *x) { reps = nil; }
        }
      if ([reps count] == 0 || [reps[0] pixelsWide] <= 0 || [reps[0] pixelsHigh] <= 0) reps = nil;
    }
  dispatch_async(dispatch_get_main_queue(), ^{ [self done: reps]; });
}
@end

#ifndef TR_NO_SESSION
/* The session's delegate; its calls come on the work queue. */
@interface TRImageLoader : NSObject <NSURLSessionDataDelegate>
{
  NSURLSession *_session;
  NSMutableDictionary<NSNumber *, TRImageFetch *> *_byTask;   /* locked */
}
@end

@implementation TRImageLoader
- (instancetype)init
{
  if ((self = [super init]) != nil)
    {
      /* Nothing kept on disk, no cookies, no passwords. */
      NSURLSessionConfiguration *c = [TR_SESSION_CONFIGURATION ephemeralSessionConfiguration];
      [c setHTTPShouldSetCookies: NO];
      NSHTTPCookieStorage *noCookies = nil;
      NSURLCredentialStorage *noPasswords = nil;
      NSURLCache *noCache = nil;
      [c setHTTPCookieStorage: noCookies];
      [c setURLCredentialStorage: noPasswords];
      [c setURLCache: noCache];
      [c setTimeoutIntervalForRequest: 30];
      [c setTimeoutIntervalForResource: 120];
      _session = [TR_SESSION sessionWithConfiguration: c delegate: self delegateQueue: TRWork()];
      _byTask = [NSMutableDictionary new];
    }
  return self;
}

- (void)start:(TRImageFetch *)f url:(NSURL *)url
{
  f->data = [NSMutableData data];
  NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL: url];
  [r setValue: @"image/png, image/jpeg, image/gif" forHTTPHeaderField: @"Accept"];
  f->task = [_session dataTaskWithRequest: r];
  @synchronized (_byTask) { _byTask[@([f->task taskIdentifier])] = f; }
  [f->task resume];
}

- (TRImageFetch *)fetchOf:(NSURLSessionTask *)t
{
  @synchronized (_byTask) { return _byTask[@([t taskIdentifier])]; }
}

- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t willPerformHTTPRedirection:(NSHTTPURLResponse *)r
        newRequest:(NSURLRequest *)q completionHandler:(void (^)(NSURLRequest *))go
{
  (void)s; (void)t; (void)r;
  go(TRMayFetch([q URL]) ? q : nil);
}

- (void)URLSession:(NSURLSession *)s dataTask:(NSURLSessionDataTask *)t didReceiveResponse:(NSURLResponse *)r
 completionHandler:(void (^)(NSURLSessionResponseDisposition))go
{
  (void)s; (void)t;
  NSInteger code = [r isKindOfClass: [NSHTTPURLResponse class]] ? [(NSHTTPURLResponse *)r statusCode] : 0;
  go(code >= 200 && code < 300 && [r expectedContentLength] <= TR_IMAGE_DOWNLOAD_BYTES
     ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);
}

- (void)URLSession:(NSURLSession *)s dataTask:(NSURLSessionDataTask *)t didReceiveData:(NSData *)d
{
  (void)s;
  TRImageFetch *f = [self fetchOf: t];
  if (f->data == nil) return;
  if ([f->data length] + [d length] > TR_IMAGE_DOWNLOAD_BYTES)
    {
      f->data = nil;
      [t cancel];
    }
  else [f->data appendData: d];
}

- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t didCompleteWithError:(NSError *)e
{
  (void)s;
  TRImageFetch *f = [self fetchOf: t];
  @synchronized (_byTask) { [_byTask removeObjectForKey: @([t taskIdentifier])]; }
  if (f == nil) return;
  NSHTTPURLResponse *r = (NSHTTPURLResponse *)[t response];
  BOOL ok = e == nil && [r isKindOfClass: [NSHTTPURLResponse class]] && [r statusCode] >= 200 && [r statusCode] < 300;
  NSData *d = ok ? f->data : nil;
  f->data = nil;
  [f decode: d remote: YES];
}
@end
#endif

static TRImageFetch *TRFetch(NSString *key, NSString *path, NSURL *url, TRAsyncImageView *view)
{
  TRImageFetch *f = gRunning[key];
  if (f == nil)
    {
      f = [TRImageFetch new];
      f->key = [key copy];
      f->waiters = [NSMutableArray new];
      if (gRunning == nil) gRunning = [NSMutableDictionary new];
      gRunning[key] = f;
      gFetches++;
      if (url)
        {
          if (!TRImageLoadsAddresses())
            {
              static BOOL told;
              if (!told) NSLog(@"Trellis: this gnustep-base has no NSURLSession: an <image> with an address can't be loaded");
              told = YES;
              [TRWork() addOperationWithBlock: ^{ [f decode: nil remote: YES]; }];
            }
#ifndef TR_NO_SESSION
          else
            {
              static TRImageLoader *loader;
              if (loader == nil) loader = [TRImageLoader new];
              [loader start: f url: url];
            }
#endif
        }
      else
        [TRWork() addOperationWithBlock: ^{ [f decode: f->dropped ? nil : [NSData dataWithContentsOfFile: path] remote: NO]; }];
    }
  TRImageWaiter *w = [TRImageWaiter new];
  w->view = view;
  w->who = (__bridge const void *)view;
  [f->waiters addObject: w];
  return f;
}

/* ---- The view ---- */

BOOL TRImageSourceIsAddress(NSString *src)
{
  NSRange c = [src rangeOfString: @":"];
  if (c.location == NSNotFound || c.location < 2) return NO;
  NSCharacterSet *not = [[NSCharacterSet characterSetWithCharactersInString:
    @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789+-."] invertedSet];
  return [[src substringToIndex: c.location] rangeOfCharacterFromSet: not].location == NSNotFound;
}

@implementation TRAsyncImageView
{
  TRImageFetch *_fetch;
  NSString *_showing;      /* the source asked for last */
  BOOL _started;
}
@synthesize directory = _directory, allowsRemote = _allowsRemote, loads = _loads, placeholder = _placeholder, firstSource = _firstSource;

- (void)dealloc
{
  if ([NSThread isMainThread]) [_fetch leave: self];
}

- (void)tr_put:(NSImage *)img
{
  if (img == [self image]) return;
  NSSize was = [self image] ? [[self image] size] : NSZeroSize, now = img ? [img size] : NSZeroSize;
  [self setImage: img];
  if (!NSEqualSizes(was, now) && [[self superview] isKindOfClass: [TRBoxView class]]) [(TRBoxView *)[self superview] invalidateSubview: self];
}

- (void)tr_show:(NSArray *)reps loading:(BOOL)loading failed:(BOOL)failed
{
  NSImage *img = nil;
  if (reps)
    {
      img = [[NSImage alloc] initWithSize: [(NSImageRep *)reps[0] size]];
      [img addRepresentations: reps];
    }
  [self tr_put: img ?: _placeholder];
  TRSetBoundState(self, @"loading", loading);
  TRSetBoundState(self, @"failed", failed);
}

- (void)tr_setSource:(id)source
{
  _started = YES;
  NSString *src = [source isKindOfClass: [NSURL class]] ? [source absoluteString] : [source isKindOfClass: [NSString class]] ? source : nil;
  if ([src length] == 0) src = nil;
  if (src != nil && [src isEqualToString: _showing]) return;
  _showing = [src copy];
  TRImageFetch *old = _fetch;
  _fetch = nil;
  if (src != nil && _loads)
    {
      NSURL *url = TRImageSourceIsAddress(src) ? [NSURL URLWithString: src] : nil;
      NSString *path = [url isFileURL] ? [url path] : url || TRImageSourceIsAddress(src) ? nil
                     : [src isAbsolutePath] ? src : [_directory ?: @"" stringByAppendingPathComponent: src];
      NSString *key = nil;
      if (path)
        {
          /* A file changed since is another picture. */
          NSDictionary *at = [[NSFileManager defaultManager] attributesOfItemAtPath: path error: NULL];
          if (at) key = [NSString stringWithFormat: @"%@ %f %llu", path, [[at fileModificationDate] timeIntervalSinceReferenceDate], [at fileSize]];
        }
      else if (url && TRMayFetch(url))
        {
          if (_allowsRemote) key = [url absoluteString];
          else
            {
              static BOOL told;
              if (!told) NSLog(@"Trellis: <image> with an https address: set TRLoadOptions.loadsRemoteImages to load it");
              told = YES;
            }
        }
      NSArray *kept = key ? TRKeptReps(key) : nil;
      if (kept) [self tr_show: kept loading: NO failed: NO];
      else
        {
          if (key) _fetch = TRFetch(key, path, path ? nil : url, self);
          [self tr_show: nil loading: _fetch != nil failed: _fetch == nil];
        }
    }
  else [self tr_show: nil loading: NO failed: NO];
  [old leave: self];   /* after: the same picture asked for again is still on its way */
}

- (void)tr_fetched:(NSArray *)reps
{
  _fetch = nil;
  if (reps == nil) _showing = nil;   /* asked for again, it's tried again */
  [self tr_show: reps loading: NO failed: reps == nil];
}

- (void)tr_start
{
  if (!_started && _firstSource) [self tr_setSource: _firstSource];
}

- (void)viewDidMoveToSuperview
{
  [super viewDidMoveToSuperview];
  if (_started || _firstSource == nil || [self superview] == nil) return;
  __weak TRAsyncImageView *weak = self;
  dispatch_async(dispatch_get_main_queue(), ^{ [weak tr_start]; });
}
@end
