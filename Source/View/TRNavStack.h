/* TRNavStack.h - <nav-stack> (since 0.19): pages that open over one
   another, with a way back.

     <nav-stack bind-path="path" page="kind">
       <nav-page name="home" title="Projects">...</nav-page>
       <nav-page name="project" bind-title="name">...</nav-page>
     </nav-stack>

   The first page is the root. The path is the model's array of what's
   open over it: each object is the data context of its page, and page= is
   the object's property that names that page (a string is a page's name).
   A page is built when it's first shown. Those under it keep their views,
   so their scrolling, typed text and keyboard place are there on the way
   back; one that's left for good is freed.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"

NS_ASSUME_NONNULL_BEGIN

@interface TRNavStack : TRBoxView
/* What's open over the root, the one showing last. Changes in one turn of
   the run loop make one slide. Setting it doesn't write bind-path='s
   model; the methods below do. */
@property (nonatomic, copy) NSArray *path;
- (void)pushItem:(id)item;
/* NO at the root, or if the model's setter kept the page. */
- (BOOL)pop;
- (BOOL)popToRoot;
/* The page showing: its name=, its title and its view. */
@property (nonatomic, readonly, nullable) NSString *pageName;
@property (nonatomic, readonly) NSString *pageTitle;
@property (nonatomic, readonly, nullable) NSView *pageView;
/* Hidden at the root. nil with bar="no". */
@property (nonatomic, readonly, nullable) NSButton *backButton;
@end

NS_ASSUME_NONNULL_END
