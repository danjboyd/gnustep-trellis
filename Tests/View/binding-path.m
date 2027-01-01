/* A binding's path, followed one key at a time (headless): an object in it
   replaced by one without the next key, with it again, by nil and back; a
   key that was never there; three keys; an object that comes twice, and is replaced; @count;
   a key that comes later; the keys of plain values; a replacement on
   another thread. No setter may throw, and after each a change on another
   thread has to come back: with gnustep-base's old KVO it never did.
   Prints BINDINGPATH OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Person : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, retain) id user, when;
@property (nonatomic, copy) NSArray *rows;
@end
@implementation Person
@end

/* Has none of those keys; `name` may come later. */
@interface Other : NSObject
{
@public
  NSString *later;
}
@end
@implementation Other
- (id)valueForUndefinedKey:(NSString *)k { return later ?: [super valueForUndefinedKey: k]; }
@end

@interface Model : NSObject
@property (nonatomic, retain) id user;
@property (nonatomic) BOOL picked;
@end
@implementation Model
@end

/* Runs a change on a thread of its own and waits for it (no libdispatch:
   the tests link only the libraries gnustep-config names). */
@interface Background : NSObject
{
@public
  void (^work)(void);
  NSCondition *lock;
  BOOL done;
}
@end
@implementation Background
- (void)run
{
  @autoreleasepool { work(); }
  [lock lock];
  done = YES;
  [lock signal];
  [lock unlock];
}
@end

static BOOL InBackground(void (^work)(void))
{
  Background *b = [Background new];
  b->work = [work copy];
  b->lock = [NSCondition new];
  [b performSelectorInBackground: @selector(run) withObject: nil];
  [b->lock lock];
  NSDate *late = [NSDate dateWithTimeIntervalSinceNow: 5];
  while (!b->done && [b->lock waitUntilDate: late]) ;
  BOOL done = b->done;
  [b->lock unlock];
  return done;
}

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static Model *gModel;
static TRBoxView *gBox;

/* A label bound to a path, and something else to change. */
static BOOL Show(NSString *path, id user)
{
  printf("     %s\n", [path UTF8String]);
  gModel = [Model new];
  gModel.user = user;
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = gModel;
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: [NSString stringWithFormat:
    @"<column><label id=\"l\" bind=\"%@\"/><row id=\"c\" bind-state=\"picked: picked\"/></column>", path] name: @"p.trellis" error: &err];
  gBox = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
  if (gBox == nil) Expect([err localizedDescription], NO);
  return gBox != nil;
}

static NSString *Says(void) { return [(NSTextField *)[TRLoader viewWithIdentifier: @"l" inView: gBox] stringValue]; }

static void Is(NSString *what, NSString *want, void (^set)(void))
{
  NSString *threw = nil;
  @try { set(); } @catch (NSException *x) { threw = [x reason]; }
  Turn();
  BOOL ok = threw == nil && [Says() isEqualToString: want];
  Expect(what, ok);
  if (!ok) printf("     %s\n", threw ? [threw UTF8String] : [[NSString stringWithFormat: @"\"%@\", not \"%@\"", Says(), want] UTF8String]);
}

/* Is KVO still of use to another thread? If not, nothing after this is. */
static BOOL Free(void)
{
  Model *m = gModel;
  BOOL came = InBackground(^{ m.picked = !m.picked; });
  Expect(@"a change on another thread comes back", came);
  Turn();
  return came;
}

static Person *Named(NSString *n) { Person *p = [Person new]; p.name = n; return p; }

static BOOL Paths(void)
{
  Person *ann = Named(@"Ann"), *bo = Named(@"Bo");
  if (!Show(@"user.name", ann)) return NO;
  Is(@"the last key changes", @"Anna", ^{ ann.name = @"Anna"; });
  Is(@"an object without the key", @"", ^{ gModel.user = [Other new]; });
  Is(@"one with it again", @"Bo", ^{ gModel.user = bo; });
  Is(@"...which is followed", @"Bob", ^{ bo.name = @"Bob"; });
  Is(@"...and the old one isn't", @"Bob", ^{ ann.name = @"Anne"; });
  Is(@"nil", @"", ^{ gModel.user = nil; });
  Is(@"back from nil", @"Anne", ^{ gModel.user = ann; });
  Is(@"...followed", @"An", ^{ ann.name = @"An"; });
  if (!Free()) return NO;

  for (NSString *path in @[ @"user.nothingHere", @"nokey", @"nokey.x", @"user.nokey.x" ])
    {
      if (!Show(path, ann)) return NO;
      Is(@"a key that was never there, its object replaced", @"", ^{ gModel.user = bo; });
      if (!Free()) return NO;
    }

  Person *top = [Person new];
  top.user = ann;
  if (!Show(@"user.user.name", top)) return NO;
  Is(@"the last of three keys", @"Ann", ^{ ann.name = @"Ann"; });
  Is(@"the middle one, without the key", @"", ^{ top.user = [Other new]; });
  Is(@"...with it", @"Bob", ^{ top.user = bo; });
  Is(@"the first", @"", ^{ gModel.user = ann; });
  Is(@"the middle one of the new one", @"Bob", ^{ ann.user = bo; });
  if (!Free()) return NO;
  ann.user = nil;

  Person *self1 = Named(@"Me");
  self1.user = self1;
  if (!Show(@"user.user.user.name", self1)) return NO;
  Is(@"an object that's there three times", @"I", ^{ self1.name = @"I"; });
  Is(@"...then once", @"", ^{ self1.user = ann; });
  Is(@"...and the next", @"Bob", ^{ ann.user = bo; });
  Is(@"...no more", @"Ann", ^{ bo.user = nil; Person *p = Named(@"x"); p.user = Named(@"y"); [p.user setUser: ann]; gModel.user = p; });
  if (!Free()) return NO;
  ann.user = nil;
  self1.user = nil;

  ann.rows = @[ @1 ];
  if (!Show(@"user.rows.@count", ann)) return NO;
  Is(@"@count: another array", @"3", ^{ ann.rows = @[ @1, @2, @3 ]; });
  Is(@"...another owner", @"0", ^{ bo.rows = @[]; gModel.user = bo; });
  Is(@"...whose array is followed", @"2", ^{ bo.rows = @[ @1, @2 ]; });
  Is(@"...one without an array", @"", ^{ gModel.user = [Other new]; });
  if (!Free()) return NO;

  Other *o = [Other new];
  if (!Show(@"user.name", o)) return NO;
  Is(@"a key that comes later", @"Here", ^{ [o willChangeValueForKey: @"name"]; o->later = @"Here"; [o didChangeValueForKey: @"name"]; });
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  Is(@"a dictionary without it", @"", ^{ gModel.user = d; });
  Is(@"...gets it", @"Di", ^{ [d setValue: @"Di" forKey: @"name"]; });
  if (!Free()) return NO;

  ann.name = @"Ann";   /* short enough for its pointer on GNUstep, as @"Bob" is */
  if (!Show(@"user.name.length", ann)) return NO;
  Is(@"a key of a short string", @"4", ^{ ann.name = [NSMutableString stringWithString: @"Anne"]; });
  Is(@"...of another owner's", @"3", ^{ gModel.user = bo; });
  if (!Free()) return NO;
  ann.when = [NSDate dateWithTimeIntervalSinceReferenceDate: 60];
  if (!Show(@"user.when.timeIntervalSinceReferenceDate", ann)) return NO;
  Is(@"a key of a date", @"120", ^{ ann.when = [NSDate dateWithTimeIntervalSinceReferenceDate: 120]; });
  Is(@"...of a class instead", @"", ^{ ann.when = [Person class]; });
  Is(@"...of a number", @"", ^{ ann.when = @5; });
  return Free();
}

/* One object, twice or more in the path under the same key, as its own
   user. One change of that key is for all of its links, and the first one
   told drops the others, which KVO may be about to tell. Under
   NSZombieEnabled, as every test here: a dropped link that's told is a
   message to a freed object. */
static Person *Loop(NSString *n) { Person *p = Named(n); p.user = p; return p; }

static BOOL Twice(void)
{
  for (NSString *path in @[ @"user.name", @"user.user.name", @"user.user.user.name" ])
    {
      Person *me = Loop(@"Me"), *bo = Named(@"Bo"), *ann = Loop(@"Ann");
      if (!Show(path, me)) return NO;
      BOOL once = [path isEqualToString: @"user.name"], twice = [path isEqualToString: @"user.user.name"];
      Is(@"its own user: shown", @"Me", ^{ });
      Is(@"...its name followed", @"I", ^{ me.name = @"I"; });
      Is(@"its user is nil: one change drops the rest", once ? @"I" : @"", ^{ me.user = nil; });
      Is(@"itself again", @"I", ^{ me.user = me; });
      Is(@"...another", once ? @"I" : twice ? @"Bo" : @"", ^{ me.user = bo; });
      Is(@"...itself, then another loop, in one turn", once ? @"I" : @"Ann", ^{ me.user = me; me.user = ann; });
      Is(@"...that's followed", once ? @"I" : @"Anna", ^{ ann.name = @"Anna"; });
      Is(@"a loop broken by an object without the key", once ? @"I" : @"", ^{ me.user = me; me.user = [Other new]; });
      Is(@"200 times over", @"I", ^{
        for (int i = 0; i < 200; i++) @autoreleasepool { me.user = i % 3 == 0 ? nil : i % 3 == 1 ? (id)bo : ann; me.user = me; }
      });
      if (!Free()) return NO;
      InBackground(^{ for (int i = 0; i < 200; i++) @autoreleasepool { me.user = i % 2 ? nil : bo; me.user = me; } });
      Is(@"...on another thread", @"I", ^{ });
      Is(@"...and followed after that", @"Me", ^{ me.name = @"Me"; });
      if (!Free()) return NO;
      gBox = nil;
      me.user = ann.user = nil;
    }
  return YES;
}

static BOOL Threads(void)
{
  Person *ann = Named(@"Ann"), *bo = Named(@"Bo");
  if (!Show(@"user.name", ann)) return NO;
  Model *m = gModel;
  BOOL came = InBackground(^{ m.user = bo; });
  Expect(@"replaced on another thread: it comes back", came);
  if (!came) return NO;
  Is(@"...and the new one is shown", @"Bo", ^{ });
  Is(@"...and followed", @"Bob", ^{ bo.name = @"Bob"; });
  InBackground(^{ m.user = [Other new]; m.user = ann; bo.name = @"no"; ann.name = @"Anna"; });
  Is(@"several at once: the last counts", @"Anna", ^{ });
  InBackground(^{ m.user = bo; });
  gBox = nil;
  Turn();
  Expect(@"the view goes before the main thread turns", YES);   /* under NSZombieEnabled */
  return Free();
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      if (!Paths() || !Twice() || !Threads()) Expect(@"the rest needs KVO, which is locked", NO);
      printf("BINDINGPATH %s\n", gFail ? "FAIL" : "OK");
      fflush(stdout);
      _exit(gFail != 0);   /* a thread may be stuck */
    }
}
