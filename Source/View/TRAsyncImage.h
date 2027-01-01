/* TRAsyncImage.h - an <image> whose picture is fetched and decoded off the
   main thread: src="https://...", or bind-src= (since 0.20; not installed).

   While it waits it shows placeholder= and has the state "loading"; when
   nothing came, "failed", and the placeholder stays.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import "TRPress.h"

@interface TRAsyncImageView : TRActionImage
/* Before the first -tr_setSource:. */
@property (nonatomic, copy) NSString *directory;      /* a relative path's: the document's */
@property (nonatomic) BOOL allowsRemote;              /* TRLoadOptions.loadsRemoteImages */
@property (nonatomic) BOOL loads;                     /* NO while a document is only looked at */
@property (nonatomic, strong) NSImage *placeholder;
/* src=: loaded once the view is in its box, unless a binding came first. */
@property (nonatomic, copy) NSString *firstSource;
/* A string (an address or a path), an NSURL, or nil for none. What was on
   its way for the last one is dropped. */
- (void)tr_setSource:(id)source;
- (void)tr_start;
@end

/* Whether a src= is an address (has a scheme) and not a path. */
BOOL TRImageSourceIsAddress(NSString *src);

/* Decoded pictures kept: at most this many bytes of pixels, the ones used
   last. Bigger than half of it, and a picture isn't kept. */
#define TR_IMAGE_CACHE_BYTES (32 * 1024 * 1024)
/* A download longer than this is given up, and one with more pixels. */
#define TR_IMAGE_DOWNLOAD_BYTES (20 * 1024 * 1024)
#define TR_IMAGE_PIXELS (50 * 1000 * 1000)

/* For tests. */
extern BOOL gTRImagesAllowLoopback;          /* http://127.0.0.1 too */
NSUInteger TRImageCacheBytes(void);          /* now */
void TRImageCacheEmpty(void);
NSUInteger TRImageFetches(void);             /* started so far */
BOOL TRImageLoadsAddresses(void);            /* gnustep-base has NSURLSession */
NSUInteger TRImageFetchesRunning(void);
/* The width and height a PNG, JPEG or GIF says it has; NO for another
   kind or one cut short. */
BOOL TRImagePixels(NSData *data, NSUInteger *wide, NSUInteger *high);
