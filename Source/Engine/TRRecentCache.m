/* TRRecentCache.m - see TRRecentCache+Internal.h.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRRecentCache+Internal.h"

/* Two halves: what's used goes to the newer; when that's full it becomes
   the older, and what was there goes. */
@implementation TRRecentCache
{
  NSUInteger _half;
  NSMutableDictionary *_newer, *_older;
}

- (instancetype)initWithLimit:(NSUInteger)limit
{
  if ((self = [super init]) != nil)
    {
      _half = MAX(1, limit / 2);
      _newer = [NSMutableDictionary dictionary];
    }
  return self;
}

- (id)objectForKey:(id)key
{
  id gone = nil, found;   /* gone: let go outside the lock */
  @synchronized (self)
    {
      found = _newer[key];
      if (found == nil && (found = _older[key]) != nil)
        {
          [_older removeObjectForKey: key];
          gone = [self _put: found for: key];
        }
    }
  (void)gone;
  return found;
}

- (void)setObject:(id)object forKey:(id<NSCopying>)key
{
  id gone;
  @synchronized (self)
    {
      [_older removeObjectForKey: key];
      gone = [self _put: object for: key];
    }
  (void)gone;
}

- (id)_put:(id)object for:(id<NSCopying>)key
{
  id gone = nil;
  if ([_newer count] >= _half && _newer[key] == nil)
    {
      gone = _older;
      _older = _newer;
      _newer = [NSMutableDictionary dictionary];
    }
  _newer[key] = object;
  return gone;
}

- (NSUInteger)count
{
  @synchronized (self) { return [_newer count] + [_older count]; }
}
@end
