/* TRLoader.h - builds views from .trellis layout files.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRLOADER_H
#define TRELLIS_TRLOADER_H

#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRViewMeasure.h"
#import "TRMarkup.h"
#import "TRElementRegistry.h"
#import "TRInteraction.h"
#import "TRIcon.h"
#import "TRTextArea.h"
#import "TRPopover.h"
#import "TRTokenField.h"

TR_ASSUME_NONNULL_BEGIN

/* Options for loading a document (since 0.13). */
TR_MAIN_THREAD
@interface TRLoadOptions : NSObject
/* App-defined elements and their factories. */
@property (nonatomic, strong, nullable) TRElementRegistry *registry;
/* The only elements the document may use (built-in and registered
   names); any other is a load error (kind element). Nil: any element.
   Raises NSInvalidArgumentException if a name is neither built in nor in
   the registry (set the registry first): a typo here is a programming
   error, not a document error. Inline markup inside labels, <item> and
   <template> follow their parent element. */
@property (nonatomic, copy, nullable) NSSet<NSString *> *allowedElements;
/* The only action selectors the document may name ("openMessage:"),
   on controls and links, components' own markup included; any other is
   a load error (kind action). Nil: any action the owner implements. */
@property (nonatomic, copy, nullable) NSSet<NSString *> *allowedActions;
/* Error boundaries: a registered element or component that fails to
   build (bad props, a failing factory, a broken expansion) is replaced
   by its use site's <fallback> child, if it has one, or a one-line
   placeholder (class tr-error-boundary), and the rest of the document
   loads. Each such error is added to boundaryErrors. Off by default;
   the lint never uses it, so it still reports the failure. */
@property (nonatomic) BOOL isolatesElementErrors;
/* Bindings (since 0.13). bind="key.path" sets a label's or field's text,
   a check box's state, or a slider's or progress indicator's value from
   the data context, and keeps it current (KVO, main thread); format="name"
   passes the value through a formatter registered with the registry;
   bind-hidden="path" (or "!path") hides the element while the value is
   true (false): yes, a non-empty string or collection. A missing key or
   nil renders empty. <virtual items="path"> lists the array at path: each
   row's bindings read its item, or, with template= naming a registered
   component, each row is that component with props from the item. Inside
   a component, bindings read its props, then what the registry's context
   provider returned. One way, model to view.
   Since 0.15, on any element ("!path" negates, as in bind-hidden):
   bind-class="unread: thread.unread; busy: !idle" puts each class on
   while its value is true (not inside a <template> or a component, whose
   copies share their elements' classes: a load error);
   bind-state="selected: isSelected" sets a state that the stylesheet
   matches with :state(selected), rows included; bind-enabled="canSend"
   enables a control, or the controls inside a container, and on again
   leaves a control the markup or the app disabled as it was.
   bind-value="draft.subject" binds a control's value both ways: what the
   user types or picks is written to the data context (after its KVC
   validation), and its changes show in the control. A value it refuses
   isn't written: the control gets the state :state(invalid) matches, and
   an <entry-row> around it shows the error. docs/agents.md, section 5,
   lists what each control writes. The control's own action is sent after
   the write; code that sets its target or action after loading takes the
   writes' place, so name the action in the markup.
   bind-var="--fill: job.percent" sets custom properties, for var(--fill)
   in the element's styles and its content's; changes in one turn of the
   run loop restyle once, at its end. */
@property (nonatomic, strong, nullable) id dataContext;
/* Telemetry (since 0.13; TRInteraction.h): told about actions, focus,
   scrolling and visibility for the elements with an id. Held weakly.
   With an observer, a control's target and action are a relay that
   sends the action on unchanged, then reports it. */
@property (nonatomic, weak, nullable) id<TRInteractionObserver> interactionObserver;
/* NO (default YES; since 0.13): ids aren't outlets. Nothing is assigned
   to the owner or checked against it, and ids still name views for
   +viewWithIdentifier:inView:. For documents an app loads as data (an
   agent-written screen whose ids are slots) with itself as the target of
   actions. */
@property (nonatomic) BOOL bindsOutlets;
/* YES: an <image src=> or bind-src= with an https address is fetched
   (since 0.20). NO by default: then it has its placeholder and the state
   :state(failed). For a document you didn't write, remember that fetching
   tells a server that it's being looked at. Holds inside components, <each>
   and lists. */
@property (nonatomic) BOOL loadsRemoteImages;
/* The document id events carry (default: the document's name). */
@property (nonatomic, copy, nullable) NSString *documentIdentifier;
@property (nonatomic, readonly, copy) NSArray<NSError *> *boundaryErrors;
@end

/* arg="..." on a control (since 0.13): the value an action reads to know
   what it acts on (a message id). */
@interface NSView (TRActionArgument)
@property (nonatomic, readonly, copy, nullable) NSString *tr_actionArgument;
@end
/* The same on a menu item (since 0.13.4): an <item arg=> of a menu
   button, so one action serves a button and a menu item alike. */
@interface NSMenuItem (TRActionArgument)
@property (nonatomic, readonly, copy, nullable) NSString *tr_actionArgument;
@end

/* Elements and what they build:

     column, row, box     TRBoxView (column/row set flex-direction)
     scroll               NSScrollView whose document view is a column box
     virtual              TRVirtualBox: a scroller that builds views only for
                          the items on screen (layout="list|grid", template=,
                          estimated-size=, overscan=; <template id> children)
     label                non-editable NSTextField (text content = string;
                          with <b> <i> <code> <a> <br> inside, a TRRichLabel)
     text                 wrapping, non-editable NSTextField
     field                editable NSTextField (placeholder=, secure="yes")
     button               NSButton (title= or text content, action=, default="yes",
                          bordered="no" for a flat, title-only button)
     checkbox, radio      NSButton switch/radio (title=, state="on")
     popup                NSPopUpButton (<item>Title</item> children or items="A,B")
     image                NSImageView (src= file relative to the .trellis file, or name=)
     slider               NSSlider (min=, max=, value=)
     progress             NSProgressIndicator (value=, max=, indeterminate="yes";
                          spinner="yes": the spinning style, square, 32px by default)
     separator            a 1px NSBox line
     spacer               an empty view with flex: 1
     view type="Class"    an instance of a custom NSView subclass; if the
                          class is not linked in, a labelled placeholder

   Bindings, when an owner is given:
     id="name"            the view is set on the owner by KVC (outlet "name")
     action="doIt:"       target = owner, action = doIt:
   A missing outlet or action is a load error (trellis-lint checks the same
   at build time). */
TR_MAIN_THREAD
@interface TRLoader : NSObject

+ (nullable TRBoxView *)loadFile:(NSString *)path owner:(nullable id)owner error:(NSError **)error;
/* The same with options (since 0.15): a data context, a registry. Hot
   reload loads the changed file with the same options, so its bindings
   follow the same model. */
+ (nullable TRBoxView *)loadFile:(NSString *)path owner:(nullable id)owner
                         options:(nullable TRLoadOptions *)options error:(NSError **)error;
/* The same without blocking the main thread (since 0.12): reading and
   parsing the file and decoding its <image src=> files run on a
   background queue; then the views are built on the main thread, and the
   handler is called there with the box, or nil and the error. Call it on
   the main thread; the owner is held until the handler runs. */
+ (void)loadFile:(NSString *)path owner:(nullable id)owner
 completionHandler:(void (^)(TRBoxView * _Nullable box, NSError * _Nullable error))handler
    TR_SWIFT_NAME(load(file:owner:completionHandler:));
+ (nullable TRBoxView *)loadDocument:(TRMarkupDocument *)document owner:(nullable id)owner
                               error:(NSError **)error;
/* The same with app-defined elements and an allow-list (since 0.13).
   Each element is checked first: a registered element's props are
   checked and typed (errors: kind prop) and its factory builds the view;
   an element outside allowedElements, or unknown, is an error (kind
   element). Template copies made later (a <virtual>'s rows) use the
   options the document was last loaded with. */
+ (nullable TRBoxView *)loadDocument:(TRMarkupDocument *)document owner:(nullable id)owner
                             options:(nullable TRLoadOptions *)options error:(NSError **)error;

/* Swap in place (since 0.13): loads the document and puts its box where
   oldBox is (a window's content view, a plain superview, or another
   Trellis box at the same position), carrying over by id what the user
   had: the focused view (and a field's selection), editable fields'
   text, check boxes, radio buttons, pop-ups, segmented controls and
   sliders (unless bound, or the new markup states the value with
   checked=, state= or a segment's selected=: those follow the model),
   and scroll positions
   (scroll views and virtual lists). A <view type="X" id="i" keep="yes">
   (since 0.13.1) isn't rebuilt: the old tree's view with that id and
   exactly that class moves into the new tree, in the new version's place
   (style, hidden state, split pane), and keeps the keyboard if it had it,
   so a running terminal survives a redraw. Returns the new box; if the
   document doesn't load, returns nil with the error and leaves oldBox
   (and its kept views) in place. */
+ (nullable TRBoxView *)replaceBox:(TRBoxView *)oldBox withDocument:(TRMarkupDocument *)document
                             owner:(nullable id)owner options:(nullable TRLoadOptions *)options
                             error:(NSError **)error;
/* keep="yes" views a replaceBox: version left out (its screen had no slot
   for them) are parked, alive, until a later version has the element
   again (the same instance moves back in) or the app drops them (since
   0.13.4). */
/* The <state>s of a component's use (since 0.15), given the view it was
   built as: read and set them with KVC, follow them with KVO. A value is
   checked as bind-value= checks it, and one that isn't of the state's
   type raises (ask first with -validateValue:forKey:error:). nil for
   any other view, and for a component with no <state>. */
+ (nullable id)stateOfComponent:(NSView *)view;

/* Changes that bindings hold for the end of the turn of the run loop
   (bind-class=, bind-var=, <if> and <each>), now: for code that changes
   the model and needs the views or their layout right after. On the main
   thread. Since 0.15. */
+ (void)applyPendingBindings;

+ (void)dropKeptView:(NSString *)identifier;
+ (nullable NSView *)parkedKeptView:(NSString *)identifier;

/* Builds a fresh copy of a <template id="..."> element (for list rows).
   The owner is the target of the actions in it, as in a loaded document
   (since 0.14.6; before, it wasn't used). Its ids are never outlets. With
   no owner, or one that doesn't answer all of the template's actions
   (logged), they go up the responder chain. */
+ (nullable NSView *)instantiateTemplate:(NSString *)templateId
                              ofDocument:(TRMarkupDocument *)document
                                   owner:(nullable id)owner
                                   error:(NSError **)error;
/* The same for a <template> element (top-level or inside <virtual>),
   without an owner: its actions go up the responder chain, also when the
   document was loaded with an owner. A document can be loaded for several
   owners, so it has none of its own. */
+ (nullable NSView *)instantiateTemplateElement:(TRMarkupElement *)element
                                     ofDocument:(TRMarkupDocument *)document
                                          error:(NSError **)error;

/* Fills views from sample content: {"id": "text" | {"string"|"title"|
   "items"|"state"|"value"|"hidden": ...}}. Unknown ids are errors. */
+ (BOOL)applySample:(NSDictionary<NSString *, id> *)sample toView:(NSView *)root error:(NSError **)error;

/* Finds a view by its identifier in a tree. */
+ (nullable NSView *)viewWithIdentifier:(NSString *)identifier inView:(NSView *)root;

/* Dev hot-reload, off by default. While it's on, a box made by
   +loadFile:owner:error: is rebuilt whenever its file changes on disk:
   - the new tree takes the old one's place (window content view, or the
     same superview with the same frame and autoresizing mask);
   - outlets and actions are bound to the owner again, and the owner gets
     -trellisDidReload: if it implements it (refill content there);
   - TRLoaderDidReloadNotification is posted (object: the new box);
   - a file that no longer loads is reported on stderr and the old tree
     stays.
   Turn it on with TRELLIS_HOT_RELOAD=1 in the environment, the
   TRHotReload user default, or +setHotReloadEnabled:. Building libTrellis
   with hot_reload=no (make) or -DTR_NO_HOT_RELOAD compiles it out. */
@property (class, nonatomic) BOOL hotReloadEnabled;
/* Checks the watched files now; a timer does this every half second while
   hot reload is on. Returns the number of boxes rebuilt. */
+ (NSUInteger)reloadChangedFiles;

/* Where Trellis's own Copy commands put what they copy (a <code-block>'s
   Copy button). nil, the default, means [NSPasteboard generalPasteboard].
   An app embedding Trellis can send them to a board of its own, and a test
   to a pasteboardWithUniqueName, so the real Copy runs without touching
   the shared clipboard. Paste in a <textarea> still reads the general
   pasteboard. (0.23) */
@property (class, nonatomic, strong, nullable) NSPasteboard *copyPasteboard;

@end

/* The board Trellis's Copy commands write to: +copyPasteboard, else the
   general pasteboard. (0.23) */
NSPasteboard *TRCopyPasteboard(void);

/* An owner may adopt this (since 0.12): it is sent -trellisDidReload:
   after hot reload rebuilt its box. Any owner that implements the method
   gets it, adopting the protocol or not. */
@protocol TRLoaderOwner <NSObject>
@optional
- (void)trellisDidReload:(TRBoxView *)newRoot;
@end

/* The informal declaration before 0.12, kept so existing owners compile. */
@interface NSObject (TRHotReloadOwner)
- (void)trellisDidReload:(TRBoxView *)newRoot;
@end

TR_EXTERN NSNotificationName const TRLoaderDidReloadNotification;

/* On GNUstep, Trellis turns Ctrl+Left/Right (by word, Shift extending)
   and Ctrl+Home/End (to the ends) into commands for the text view that has
   the keyboard, before the window sees the key: it sends them with
   -doCommandBySelector: (moveWordForward:, moveToBeginningOfDocument: and
   so on), so its -keyDown: never sees them. A text view that handles one
   of these keys in its own -keyDown: implements this and returns YES for
   it (since 0.14.1). For a text field, the field editor asks the field
   (its delegate). Cocoa doesn't remap these keys. */
@interface NSObject (TRWordKeyOptIn)
- (BOOL)tr_wantsKeyDownFirst:(NSEvent *)event;
@end

/* Sets the built-in CSS tokens' metrics (--tr-font-size, --tr-control-
   height, --tr-scroller-width, ...) from the running theme. Loading a
   document does this; call it before resolving styles yourself. */
TR_EXTERN void TRUpdateThemeTokens(void);

/* The cell of <button bordered="no">: a title-only button that draws
   its (attributed) title itself, in the colour its style sets.
   A <button> whose style sets background(-color) or border-radius gets
   this cell too (since 0.12), as a browser draws such a button: its
   fill, with rounded corners, covers the whole button, and the button
   is its style's padding around one line of title (no inset of its
   own). Set from the style; nil and 0 for a plain flat button. */
@interface TRFlatButtonCell : NSButtonCell
@property (nonatomic, copy, nullable) NSColor *fillColor;
/* A 1px outline in this colour (CSS border-color with a visible
   border-style; since 0.13). */
@property (nonatomic, copy, nullable) NSColor *borderColor;
@property (nonatomic) CGFloat cornerRadius;
/* YES for a styled button: sized to its title alone, padding from CSS. */
@property (nonatomic) BOOL sizesToTitle;
/* The title colour from the style's `color`; -setTitle: keeps it (since
   0.12; before, a new title came back in the default colour).
   -setAttributedTitle: is left as given. */
@property (nonatomic, copy, nullable) NSColor *titleColor;
/* Focused from the keyboard, a flat or styled button draws a focus ring
   (since 0.14): on GNUstep libadwaita's, 2pt of the accent at half
   strength inside its edge, following its corners; on Cocoa AppKit's,
   from the button's shape (with Full Keyboard Access on). YES when the
   style says `outline: none` (or outline-style none). */
@property (nonatomic) BOOL hidesFocusRing;
@end

/* A <label> or <text> with inline markup: <b>/<strong>, <i>/<em>,
   <code>, <br>, and links, <a action="showTicket:" href="482">#482</a>.
   A link with action= sends it to the owner with the label as sender
   (read -clickedLink for its href); a link with only an http(s) or
   mailto href opens it. Links draw in LinkText, underlined. The runs
   follow the label's font, colour and alignment from its style. */
@interface TRRichLabel : NSTextField
@property (nonatomic, weak, nullable) id linkTarget;
@property (nonatomic, readonly, copy, nullable) NSString *clickedLink;
- (void)setTrellisRuns:(NSArray<NSDictionary<NSString *, id> *> *)runs;
- (NSArray<NSDictionary<NSString *, id> *> *)trellisRuns;
@property (nonatomic, readonly) NSString *plainText;
- (void)trellisRebuildRichText;
/* The character index of the link under a point (view coordinates), or
   NSNotFound; and following one (what a click does). */
- (NSUInteger)linkIndexAtPoint:(NSPoint)point;
- (BOOL)activateLinkAtCharacterIndex:(NSUInteger)index;
/* Where the run with this index draws (for tests and cursor rects). */
- (NSRect)rectForLinkAtRun:(NSUInteger)runIndex;
@end

/* <segmented>: an NSSegmentedControl whose segments share its width
   equally and that asks for room to fit its longest label in every
   segment, in the regular and the bold face (themes draw either).
   selectedTitles lists the selected segments' labels; setting it selects
   exactly those. */
@interface TRSegmentedControl : NSSegmentedControl <TRSizeForWidth>
@property (nonatomic, copy) NSArray<NSString *> *selectedTitles;
/* Since 0.14 the keyboard works it: Left and Right move a mark between
   enabled segments, Home and End to the ends, Space, Return and Enter
   press the marked one; other keys go on up the responder chain. The marked segment
   while it's focused, else -1 (a theme draws focus on it); the focus
   ring's rect (bounds coordinates) is that segment's. */
@property (nonatomic, readonly) NSInteger trellisFocusedSegment;
- (NSRect)trellisFocusRingRect;
@end

/* <action-bar> (since 0.14): a row of commands as one momentary
   segmented control. Each <button> child is a segment with its own
   action=, arg= (read back as the bar's tr_actionArgument during the
   send), icon= and enabled=; kind="primary" marks one. When the bar is
   narrower than its commands, the last ones go into a final "More"
   segment, a menu of them, and the primary stays: one row, never a wrap.
   A pack's action-bar kind "default" may hand the look to the theme
   (-tr-theme-style). Known gap: the control is one focus stop. */
@interface TRActionBar : TRSegmentedControl
/* The primary command's segment, or -1. */
@property (nonatomic, readonly) NSInteger trellisPrimarySegment;
/* The commands shown as segments (More not counted), and those in More. */
@property (nonatomic, readonly) NSArray<NSString *> *trellisVisibleTitles;
@property (nonatomic, readonly) NSArray<NSString *> *trellisOverflowTitles;
/* More's menu (nil when everything fits). */
@property (nonatomic, readonly, nullable) NSMenu *trellisOverflowMenu;
/* What a click on a segment does: send its command, or open More. */
- (void)trellisActivateSegment:(NSInteger)segment;
/* The commands as loaded and since changed, in order: title, action,
   arg, icon (its name), enabled and primary (for an app that mirrors
   them elsewhere, a toolbar). */
@property (nonatomic, readonly) NSArray<NSDictionary<NSString *, id> *> *trellisCommands;
/* Turn commands on or off after load (all of them when action is nil);
   returns how many matched. A disabled command's segment and menu item
   are disabled and send nothing. */
- (void)setTrellisCommandEnabled:(BOOL)enabled atIndex:(NSUInteger)index;
- (NSUInteger)setTrellisCommandsEnabled:(BOOL)enabled forAction:(nullable NSString *)action;
/* A new arg= for commands (all of them when action is nil): the message
   a reader's bar acts on changes with the selection. */
- (NSUInteger)setTrellisCommandArgument:(nullable NSString *)arg forAction:(nullable NSString *)action;
/* Where its focus ring goes (bounds coordinates): round the segments,
   not a frame stretched wider (flex: 1). */
- (NSRect)trellisFocusRingRect;
/* A segment's tone= (what its command does: neutral, info, accent,
   success, warning, error, draft or attention), for a theme that colours
   each command; More's is the bar's more-tone=. Nil when none is set.
   Trellis's own drawing ignores it. */
- (nullable NSString *)trellisToneForSegment:(NSInteger)segment;
/* More's menu while it's open from the keyboard (Space on More), else
   nil: Up and Down move, Return or Space choose, Escape closes, and the
   bar takes every key meanwhile. */
- (nullable NSMenu *)trellisOpenOverflowMenu;
@end
/* The tone= values an <action-bar> command takes. */
TR_EXTERN NSArray<NSString *> *TRActionBarTones(void);

/* An NSScrollView whose document view is a Trellis column.
   scrollsHorizontally (<scroll horizontal="auto">, since 0.13.1): the
   content box is as wide as its content's max-content width, or the
   viewport if that is wider; a horizontal scroller shows only when it is
   wider, and the scroll position is kept across layouts. Text in it
   doesn't wrap unless its box has a width. */
@interface TRScrollBox : NSScrollView
@property (nonatomic, readonly) TRBoxView *contentBox;
@property (nonatomic) BOOL scrollsHorizontally;
/* A chat's scrolling (<scroll follow="end">; unreleased): it opens at its
   end and, while it follows, is back at the end after every layout (new
   content, content swapped, something growing later, the scroll resized).
   Any scroll that isn't Trellis's own layout (the user's wheel, scroller
   or keys, or the app's -scrollPoint:) stops following when it leaves the
   end (more than about a line up) and starts it again when it reaches the
   end. Set from code at any time; turning it off leaves the position. */
@property (nonatomic) BOOL followsEnd;
/* While followsEnd: following. Otherwise: at the end now. */
@property (nonatomic, readonly) BOOL atEnd;
/* To the end now (no animation), following again when followsEnd. */
- (void)scrollToEnd;
@end
/* Posted by a TRScrollBox (the object) when atEnd changes while it
   follows. */
TR_EXTERN NSString *const TRScrollBoxFollowingDidChangeNotification;

/* A <code-block>'s Copy (since 0.14.1): its code on the general
   pasteboard. The receiver is the code-block. Its code is
   [block tr_roleValueForProp: @"text"]; set it with tr_setRoleValue:. */
@interface TRBoxView (TRCodeBlock)
- (void)tr_copyCodeBlock:(nullable id)sender;
@end

/* Classes from code (since 0.14). An element loaded from markup gains or
   loses a class, and the cascade runs again for it and everything inside
   it: rules that now match add their declarations, rules that no longer
   match take theirs away (the style is rebuilt, not merged), descendant
   and @container rules follow, style= still wins. Use it for states a
   theme's pack or your stylesheet should style (.unread, .danger) rather
   than setting colours from code. view is the receiver or any view
   inside it that was loaded from markup. Styles set from code on the
   restyled views (-setStyleDeclarations:) are dropped: set them again
   after. NO for a view not loaded from markup, a part inside a role (its
   pack styles it; the document's rules don't reach it), or a name that
   isn't a single class name (letters, digits, - and _). */
@interface TRBoxView (TRTrellisClasses)
- (BOOL)setTrellisClass:(NSString *)name enabled:(BOOL)enabled forSubview:(NSView *)view
    TR_SWIFT_NAME(setTrellisClass(_:enabled:forSubview:));
/* The view's classes now, or nil when it wasn't loaded from markup. */
- (nullable NSArray<NSString *> *)trellisClassesForSubview:(NSView *)view;
@end

TR_ASSUME_NONNULL_END

#endif
