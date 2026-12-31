/* TRRecentCache+Internal.h - a cache of the last things asked for
   (Trellis-internal, not installed).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRRECENTCACHE_INTERNAL_H
#define TRELLIS_TRRECENTCACHE_INTERNAL_H

#import <Foundation/Foundation.h>

/* Never more than `limit` objects, and always the limit / 2 last put in or
   asked for. For any thread. Not an NSCache: its countLimit is a hint,
   and what's in these grows for as long as the app runs without a limit
   that holds. libs-base says so of its own: "advisory; caches may choose to
   disregard it temporarily or permanently" (NSCache.h), and its
   Tests/base/NSCache/cache.m has the count and cost evictions as
   testHopeful, since only NSDiscardableContent is evicted. */
@interface TRRecentCache : NSObject
- (instancetype)initWithLimit:(NSUInteger)limit;
- (id)objectForKey:(id)key;
- (void)setObject:(id)object forKey:(id<NSCopying>)key;
- (NSUInteger)count;
@end

#endif
