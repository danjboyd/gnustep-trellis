/* TROutlineView.h - <outline> (since 0.19): a tree with rows that open and
   close, on a <virtual>: views only for the rows on screen.

     <outline items="folders" children="children" key="path"
              bind-expanded="open" action="show:">
       <template id="row"><row><label bind="name"/></row></template>
     </outline>

   It's a <table> with one column and no header: selection, the keyboard,
   action= and the rest are TRTableView's. Right opens a row, or goes to
   its first child; Left closes it, or goes to its parent (the other way
   round in right-to-left).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import <AppKit/AppKit.h>
#import "TRTableView.h"

NS_ASSUME_NONNULL_BEGIN

@interface TROutlineView : TRTableView
/* A row's view is a copy of the template's one child. */
+ (instancetype)outlineWithTemplate:(TRMarkupElement *)element ofDocument:(TRMarkupDocument *)document;

/* children=: an item's property with its children, an NSArray. An open
   item's is observed. A closed item's is read only while its row is on
   screen, to see whether there are any; with expandable= not even then. */
@property (nonatomic, copy) NSString *childrenKeyPath;
/* expandable=: an item's property that says whether it can open. */
@property (nonatomic, copy, nullable) NSString *expandableKeyPath;

/* The open items' keys; a key no item has is kept. Setting it doesn't
   write bind-expanded='s model. */
@property (nonatomic, copy) NSSet *expandedKeys;
- (BOOL)isKeyExpanded:(id)key;
/* As a click on the row's disclosure. */
- (void)setKey:(id)key expanded:(BOOL)expanded;
/* 0 for a top-level item; NSNotFound if its row isn't there. */
- (NSInteger)levelOfKey:(id)key;
@end

NS_ASSUME_NONNULL_END
