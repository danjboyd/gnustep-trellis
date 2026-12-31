/* TRListSelection.h - the selected <list-row>s of a list (since 0.23).
     <virtual id="mail" selection="multiple" selection-action="picked:">
       <template id="row"><list-row title="From" open-action="open:"/></template>
     </virtual>
     <row-list selection="single" selection-action="picked:">
       <list-row title="Work" arg="work"/>
       <list-row title="Home" arg="home"/>
     </row-list>
   The clicks and the keys are <table>'s (TRTableView.h): a click selects a
   row, Shift and the shortcut key add to it, the arrows move. A selected
   row has selected="yes", so it looks as the theme's pack draws one.
   A row is named by its list's key=; one written out in a <row-list> by
   its arg= or data-key=.
   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRLISTSELECTION_H
#define TRELLIS_TRLISTSELECTION_H

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface NSView (TRListSelection)
/* On the view of a <virtual> or a <row-list> with selection=, which is
   also the sender of selection-action=. Setting them sends nothing; a key
   that no row has is left out. Empty and nil on any other view.
   The selected rows' keys, in the order shown. */
@property (nonatomic, copy) NSArray *tr_selectedKeys;
/* One of them: the row's that has the keyboard, else the first. */
@property (nonatomic, strong, nullable) id tr_selectedKey;
@end

NS_ASSUME_NONNULL_END

#endif
