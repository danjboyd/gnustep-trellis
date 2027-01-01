/* TRRowSelection+Internal.h - which rows are selected, and what a click
   or a key does about it (since 0.23): one model for <table>, <outline>,
   <virtual selection=> and <row-list selection=>.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import <AppKit/AppKit.h>

/* What has the rows. A row is a place in the order shown. */
@protocol TRRowSelectionHost <NSObject>
- (NSInteger)tr_rowCount;
- (id)tr_keyAtRow:(NSInteger)row;             /* nil: past the ends, or it has none */
- (NSInteger)tr_rowOfKey:(id)key;             /* or NSNotFound */
- (BOOL)tr_canSelectRow:(NSInteger)row;       /* NO: a heading, a hidden row */
/* How far an arrow key goes: 1 down a list, 0 where it isn't for the rows. */
- (NSInteger)tr_stepForKey:(unichar)c;
- (NSInteger)tr_rowsPerPage;
- (void)tr_selectionWillChange;
- (void)tr_selectionDidChange;
- (void)tr_selectionChangedByUser;
- (void)tr_restyleVisibleRows;
- (void)tr_goToRow:(NSInteger)row;            /* a click or a key went there: show it */
- (BOOL)tr_openRow:(NSInteger)row;            /* Return; NO: nothing here opens */
@end

@interface TRRowSelection : NSObject
{
@public
  __weak id<TRRowSelectionHost> host;
  BOOL allows, multiple;
  /* The row the keyboard is on, and where a Shift range starts. */
  id focusKey, anchorKey;
}
- (NSUInteger)count;
- (BOOL)contains:(id)key;                     /* nil: NO */
/* The selected keys in the order shown; one of them: the focus row's if
   it's selected, else the first; and its row, or NSNotFound. */
- (NSArray *)keys;
- (id)key;
- (NSInteger)row;
/* From code: keys that no row has are left out, and nothing is sent. */
- (void)setKeys:(NSArray *)keys;
- (void)setMultiple:(BOOL)yn;
/* The rows changed: what's gone is no longer selected. */
- (void)prune;
- (void)select:(NSInteger)row notify:(BOOL)notify;   /* just this one; none for -1 */
- (void)focus:(NSInteger)row;
/* The row n places from f, or the nearest that can be selected. */
- (NSInteger)rowFrom:(NSInteger)f by:(NSInteger)n;
- (void)selectAll;
/* YES: a Shift- or shortcut-click, which only changed the selection. */
- (BOOL)click:(NSInteger)row count:(NSInteger)clickCount modifiers:(NSEventModifierFlags)m;
/* NO: not a key for the rows. */
- (BOOL)takesKey:(NSEvent *)event;
@end
