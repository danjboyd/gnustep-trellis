/* A tree laid out inside a measure block, in the middle of another tree's
   layout, leaves the outer layout's stamp as it was. The view layer skips
   a box whose subtree hasn't changed since the frames it last applied; with
   the inner layout's stamp on the outer tree, a box laid out anew before
   the measured view looked unchanged, and its views stayed at the old
   width (aimanager-next: a bar's buttons past its edge after a resize).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/
#import <Foundation/Foundation.h>
#import "TRNode+Internal.h"

static int failures = 0;
static void check(BOOL ok, const char *what)
{
  if (!ok) failures++;
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
}

static TRNode *Box(NSString *decl) { return [TRNode nodeWithStyle: decl children: nil]; }

/* A column: a row with a spacer and a button, then a leaf, and one more
   row after it. nested: the leaf's measure lays out a tree of its own. */
static void Case(BOOL nested)
{
  TRNode *root = Box(@"flex-direction: column; width: 100%; height: 100%");
  TRNode *before = Box(@"flex-direction: row; height: 30px"), *after = Box(@"flex-direction: row; height: 30px");
  TRNode *still = Box(@"flex-direction: row; width: 100px; height: 30px");
  for (TRNode *row in @[before, after]) { [row addChild: Box(@"flex-grow: 1")]; [row addChild: Box(@"width: 50px")]; }
  [still addChild: Box(@"width: 50px")];
  TRNode *inner = Box(@"width: 40px; height: 12px"), *leaf = Box(@"max-width: 100%; align-self: center");
  __block int inside = 0;
  leaf.measureBlock = ^TRSize(TRSize available, TRMeasureMode wm, TRMeasureMode hm) {
    (void)available; (void)wm; (void)hm;
    if (nested) { inside++; [inner layoutWithAvailableSize: TRSizeMake(40, 12)]; }
    return TRSizeMake(40, 12);
  };
  /* Two rows deep: measured again for the new width when its row is placed, after the boxes above it. */
  TRNode *middle = Box(@"flex-direction: row; height: 30px"), *fills = Box(@"flex-direction: row; flex-grow: 1");
  [middle addChild: fills]; [fills addChild: leaf];
  for (TRNode *n in @[still, before, middle, after]) [root addChild: n];

  [root layoutWithAvailableSize: TRSizeMake(885, 200)];
  NSUInteger applied = TRNodeTreeStamp(root);
  int first = inside;
  [root layoutWithAvailableSize: TRSizeMake(631, 200)];
  if (nested) check(first > 0 && inside > first, "the leaf laid out a tree of its own in both layouts");
  TRNode *button = before.children[1];
  check(button.layoutFrame.x == 581, "the button moved with the new width");
  check(!TRNodeSubtreeUnchangedSinceStamp(before, applied), nested ? "nested: the row before the leaf has changed" : "plain: the row before the leaf has changed");
  check(!TRNodeSubtreeUnchangedSinceStamp(after, applied), nested ? "nested: the row after it too" : "plain: the row after it too");
  applied = TRNodeTreeStamp(root);
  [leaf markDirty];
  [root layoutWithAvailableSize: TRSizeMake(631, 200)];
  check(TRNodeSubtreeUnchangedSinceStamp(before, applied) && TRNodeSubtreeUnchangedSinceStamp(still, applied),
        nested ? "nested: at the same width, the rows are unchanged" : "plain: at the same width, the rows are unchanged");
}

int main(void)
{
  @autoreleasepool { Case(NO); Case(YES); }
  printf(failures ? "NESTEDSTAMP FAIL (%d)\n" : "NESTEDSTAMP OK\n", failures);
  return failures ? 1 : 0;
}
