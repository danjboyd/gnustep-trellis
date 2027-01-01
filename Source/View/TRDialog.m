/* TRDialog.m - <dialog> and confirm= (since 0.13).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRDialog.h"
#import "TRBoxView+Internal.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"
#import "TRNode.h"
#import <objc/runtime.h>

@interface TRDialogPanel : NSPanel <TRContentSizedWindow>
{
@public
  BOOL fitting;
  NSSize fitTarget;      /* the size last asked for */
  NSUInteger fitTries;   /* asks for it so far: capped, so a window
                            manager that keeps another size can't start
                            a resize loop */
}
@end
static NSSize TRDialogNaturalSize(TRBoxView *content);
/* A borderless panel's frame for content of a size in points. On GNUstep
   at a scale factor window frames are device pixels (a 380pt dialog is
   760 wide at -GSScaleFactor 2): sized in points, a dialog came up at
   half its size. */
static NSSize TRPanelFrameSize(NSWindow *w, NSSize points)
{
#ifdef GNUSTEP
  CGFloat k = [w userSpaceScaleFactor];
  if (k > 0 && k != 1) return NSMakeSize(points.width * k, points.height * k);
#endif
  (void)w;
  return points;
}

/* A window's content on screen, in its frame's units (GNUstep's
   -contentRectForFrameRect: gives a size in points at a scale factor). */
static NSRect TRContentOnScreen(NSWindow *w)
{
  NSView *cv = [w contentView];
  if (cv == nil) return [w frame];
  return [w convertRectToScreen: [cv convertRect: [cv bounds] toView: nil]];
}
/* The shown, enabled button whose key equivalent is Return. */
static NSButton *TRDefaultButtonIn(NSView *v)
{
  if ([v isKindOfClass: [NSButton class]] && [[(NSButton *)v keyEquivalent] isEqualToString: @"\r"]
      && [(NSButton *)v isEnabled] && ![v isHiddenOrHasHiddenAncestor])
    return (NSButton *)v;
  for (NSView *s in [v subviews])
    {
      NSButton *b = TRDefaultButtonIn(s);
      if (b) return b;
    }
  return nil;
}

@implementation TRDialogPanel
- (BOOL)canBecomeKeyWindow { return YES; }

/* Content that grew or shrank while shown (a list that loads after the
   dialog opens, a replaceBox:) resizes the panel about its centre, kept
   on the parent window's screen. */
- (void)trellisFitContentBox:(TRBoxView *)box
{
  if (fitting || ![self isVisible]) return;
  NSSize size = TRDialogNaturalSize(box);
  NSRect f = [self frame];
  NSSize fs = TRPanelFrameSize(self, size);
  if (size.width < 1 || size.height < 1 || NSEqualSizes(fs, f.size)) return;
  if (!NSEqualSizes(size, fitTarget))
    {
      fitTarget = size;
      fitTries = 0;
    }
  if (++fitTries > 2) return;
  NSRect r = NSMakeRect(round(NSMidX(f) - fs.width / 2), round(NSMidY(f) - fs.height / 2),
                        fs.width, fs.height);
  NSRect vis = [[[self parentWindow] screen] ?: [self screen] visibleFrame];
  if (!NSIsEmptyRect(vis))
    {
      if (NSMaxY(r) > NSMaxY(vis)) r.origin.y = NSMaxY(vis) - NSHeight(r);
      if (NSMinY(r) < NSMinY(vis)) r.origin.y = MIN(NSMinY(vis), NSMaxY(vis) - NSHeight(r));
    }
  fitting = YES;
  [self setFrame: r display: YES];
#ifdef GNUSTEP
  /* libs-back remembers the size it last asked the X server for; a late
     ConfigureNotify from before (the window manager placing the panel
     as it was shown) can leave the window at an older size, and asking
     for the remembered one again is then dropped. Asking for another
     size first gets through. */
  if (!NSEqualSizes([self frame].size, r.size))
    {
      [self setFrame: NSMakeRect(r.origin.x, r.origin.y, r.size.width, r.size.height + 1) display: NO];
      [self setFrame: r display: YES];
    }
#endif
  [box setFrame: NSMakeRect(0, 0, size.width, size.height)];
  fitting = NO;
}
- (BOOL)canBecomeMainWindow { return NO; }

/* Return in a multi-line text view (a dialog's <textarea>) types a line
   break, not the primary's key equivalent; Ctrl or Command with Return
   presses the primary there (cardtable). So does Return in a field with
   its own action= (an "Add person" box: the field's action is sent;
   aimanager-next). A field without an action leaves Return to the
   primary, as a one-field question wants. */
- (BOOL)performKeyEquivalent:(NSEvent *)event
{
  NSResponder *fr = [self firstResponder];
  BOOL multiLine = [fr isKindOfClass: [NSTextView class]] && ![(NSTextView *)fr isFieldEditor] && [(NSTextView *)fr isEditable];
  if (!multiLine && [fr isKindOfClass: [NSTextView class]] && [(NSTextView *)fr isFieldEditor])
    {
      id owner = [(NSTextView *)fr delegate];
      multiLine = [owner isKindOfClass: [NSTextField class]] && [(NSTextField *)owner action] != NULL
                  && [(NSTextField *)owner isEditable];
    }
  NSString *chars = [event charactersIgnoringModifiers];
  BOOL isReturn = [chars isEqualToString: @"\r"] || [chars isEqualToString: @"\n"] || [chars isEqualToString: @"\x03"];
  if (multiLine && isReturn && [event type] == NSEventTypeKeyDown)
    {
      NSEventModifierFlags m = [event modifierFlags] & (NSEventModifierFlagControl | NSEventModifierFlagCommand);
      if (m == 0) return NO;   /* the text view gets the key: a line break */
      NSButton *b = TRDefaultButtonIn([self contentView]);
      if (b == nil) return NO;
      [b performClick: nil];
      return YES;
    }
  return [super performKeyEquivalent: event];
}
@end

@interface TRDialogRelay : NSObject
{
@public
  __weak id target;
  SEL action;
  __weak NSButton *button;
}
@end
@implementation TRDialogRelay
@end

/* The shown dialogs, each with its window, both held weakly: a list, not
   a weak-to-weak NSMapTable, whose enumeration is wrong on libs-base
   1.31.1 (the key enumerator returns a weak key's runtime record) and can
   return removed keys on later libs-base. */
@interface TRShownDialog : NSObject
{
@public
  __weak NSWindow *window;
  __weak TRDialog *dialog;
}
@end
@implementation TRShownDialog
@end
static NSMutableArray *gTRShownDialogs;   /* TRShownDialog */

static TRShownDialog *TRShownDialogFor(NSWindow *window)
{
  TRShownDialog *found = nil;
  for (TRShownDialog *s in [gTRShownDialogs copy])
    {
      NSWindow *w = s->window;
      if (w == nil || s->dialog == nil) [gTRShownDialogs removeObjectIdenticalTo: s];
      else if (w == window) found = s;
    }
  return found;
}

/* Over the window's content while its dialog shows: the window's clicks
   stop here (GTK's modal dialogs) and bring the dialog to the front. The
   title bar, drawn by the window manager, still moves and closes the
   window. */
@interface TRDialogBlocker : NSView
{
@public
  __weak NSWindow *panel;
}
@end
@implementation TRDialogBlocker
- (BOOL)acceptsFirstMouse:(NSEvent *)e { (void)e; return YES; }
- (BOOL)isOpaque { return NO; }
- (void)tr_raise { NSWindow *p = panel; if ([p isVisible]) [p makeKeyAndOrderFront: nil]; }
- (void)mouseDown:(NSEvent *)e { (void)e; [self tr_raise]; }
- (void)rightMouseDown:(NSEvent *)e { (void)e; [self tr_raise]; }
- (void)otherMouseDown:(NSEvent *)e { (void)e; [self tr_raise]; }
- (void)mouseUp:(NSEvent *)e { (void)e; }
- (void)mouseDragged:(NSEvent *)e { (void)e; }
- (void)scrollWheel:(NSEvent *)e { (void)e; }
- (NSMenu *)menuForEvent:(NSEvent *)e { (void)e; return nil; }
@end

NSString *const TRDialogWillShowNotification = @"TRDialogWillShowNotification";
NSString *const TRDialogDidEndNotification = @"TRDialogDidEndNotification";
NSString *const TRDialogPanelKey = @"TRDialogPanel";

@implementation TRDialog
{
  TRBoxView *_content;
  NSArray<NSButton *> *_buttons;
  NSArray<NSString *> *_kinds;
  NSMutableArray<TRDialogRelay *> *_relays;
  TRDialogPanel *_panel;
  __weak NSWindow *_parent;
  TRDialogCompletion _completion;
  BOOL _keepOpen;
  TRDialogBlocker *_blocker;
#ifdef GNUSTEP
  /* Following the window (tr_follow*): the panel's top-left less the
     window's, the window's top-left when last followed. */
  NSPoint _offset, _lastParentTL;
  BOOL _following, _correcting, _followQueued;
  __weak NSButton *_openedOn;   /* the button -tr_focusFirst chose */
#endif
}

- (instancetype)initWithContent:(TRBoxView *)content buttons:(NSArray *)buttons kinds:(NSArray *)kinds
{
  if ((self = [super initWithFrame: NSZeroRect]) != nil)
    {
      _content = content;
      _buttons = [buttons copy];
      _kinds = [kinds copy];
      _relays = [NSMutableArray array];
      [self tr_syncTextLine];
      /* Return presses the primary button, Escape the cancel. */
      BOOL cancelSet = NO;
      for (NSUInteger i = 0; i < [_buttons count]; i++)
        {
          NSButton *b = _buttons[i];
          if ([_kinds[i] isEqualToString: @"primary"] && [[b keyEquivalent] length] == 0) [b setKeyEquivalent: @"\r"];
          else if (!cancelSet && ([_kinds[i] isEqualToString: @"secondary"] || [_kinds[i] isEqualToString: @"close"])
                   && [[b keyEquivalent] length] == 0)
            {
              [b setKeyEquivalent: @"\e"];
              cancelSet = YES;
            }
          TRDialogRelay *r = [TRDialogRelay new];
          r->target = [b target];
          r->action = [b action];
          r->button = b;
          [_relays addObject: r];
          [b setTarget: self];
          [b setAction: @selector(tr_buttonPressed:)];
        }
    }
  return self;
}

- (void)dealloc
{
  [self tr_stopFollowing];
  [self tr_unblockParent];
  if (_panel != nil) [_panel orderOut: nil];
}

/* Modal to its window: the blocker takes the content's clicks, and the
   window made key (a click on it, the window manager) gives it back. */
- (void)tr_blockParent:(NSWindow *)window
{
  [self tr_unblockParent];
  NSView *cv = [window contentView];
  if (cv == nil) return;
#ifdef GNUSTEP
  /* Over the content view, in the window's frame view: the content view
     is often a box whose subviews come from its markup. */
  NSView *host = [cv superview] ?: cv;
#else
  NSView *host = cv;
#endif
  _blocker = [[TRDialogBlocker alloc] initWithFrame: host == cv ? [cv bounds] : [cv frame]];
  _blocker->panel = _panel;
  [_blocker setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  [host addSubview: _blocker positioned: NSWindowAbove relativeTo: host == cv ? nil : cv];
  [[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(tr_parentBecameKey:)
                                               name: NSWindowDidBecomeKeyNotification object: window];
}

- (void)tr_unblockParent
{
  [[NSNotificationCenter defaultCenter] removeObserver: self name: NSWindowDidBecomeKeyNotification object: nil];
  [_blocker removeFromSuperview];
  _blocker = nil;
}

- (void)tr_parentBecameKey:(NSNotification *)n
{
  (void)n;
  if ([self isShown]) [_panel makeKeyAndOrderFront: nil];
}

/* The panel stays where it is on its window when the window moves.
   On macOS AppKit moves child windows with their parent. On GNUstep
   libs-gui 0.32.0 never does; later libs-gui moves them only when the
   backend reports a move (a window manager's move), not on every move
   made in code (a window's first -setFrameOrigin: reaches it as a
   resize). So the panel keeps its own offset from the window's top-left
   and puts itself back after the window's frame changes, once per turn,
   only if it's off: where libs-gui already moved it, nothing happens.
   The user moving the dialog (or it resizing about its centre) moves the
   offset with it; the window moving doesn't. Kept on screen; the offset
   isn't clamped, so a dialog pushed in at a screen edge goes back once
   the window moves away from it. Not polled: it follows the window's
   notices (a move in code always posts WillMove; a move by the window
   manager DidMove), so a frame change with neither isn't seen. */
- (void)tr_startFollowing
{
#ifdef GNUSTEP
  [self tr_stopFollowing];
  NSWindow *parent = _parent;
  if (parent == nil || _panel == nil) return;
  NSRect pf = [parent frame], df = [_panel frame];
  _lastParentTL = NSMakePoint(NSMinX(pf), NSMaxY(pf));
  _offset = NSMakePoint(NSMinX(df) - _lastParentTL.x, NSMaxY(df) - _lastParentTL.y);
  NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
  for (NSString *name in @[ NSWindowWillMoveNotification, NSWindowDidMoveNotification, NSWindowDidResizeNotification,
                            NSWindowDidChangeScreenNotification ])
    [nc addObserver: self selector: @selector(tr_parentFrameChanged:) name: name object: parent];
  [nc addObserver: self selector: @selector(tr_followedWindowWillClose:) name: NSWindowWillCloseNotification object: parent];
  [nc addObserver: self selector: @selector(tr_panelFrameChanged:) name: NSWindowDidMoveNotification object: _panel];
  [nc addObserver: self selector: @selector(tr_panelFrameChanged:) name: NSWindowDidResizeNotification object: _panel];
  [nc addObserver: self selector: @selector(tr_followedWindowWillClose:) name: NSWindowWillCloseNotification object: _panel];
  _following = YES;
#endif
}

- (void)tr_stopFollowing
{
#ifdef GNUSTEP
  if (!_following && !_followQueued) return;
  NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
  for (NSString *name in @[ NSWindowWillMoveNotification, NSWindowDidMoveNotification, NSWindowDidResizeNotification,
                            NSWindowDidChangeScreenNotification, NSWindowWillCloseNotification ])
    [nc removeObserver: self name: name object: nil];
  [NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(tr_follow) object: nil];
  _following = _followQueued = _correcting = NO;
#endif
}

#ifdef GNUSTEP
- (void)tr_parentFrameChanged:(NSNotification *)n
{
  (void)n;
  /* WillMove comes before the frame changes: look once it has, after
     this turn, and only once however many notices come. */
  if (!_following || _followQueued) return;
  _followQueued = YES;
  [self performSelector: @selector(tr_follow) withObject: nil afterDelay: 0
                inModes: @[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode, NSModalPanelRunLoopMode ]];
}

- (void)tr_panelFrameChanged:(NSNotification *)n
{
  (void)n;
  if (!_following || _correcting) return;
  NSWindow *parent = _parent;
  if (parent == nil) return;
  NSRect pf = [parent frame], df = [_panel frame];
  NSPoint tl = NSMakePoint(NSMinX(pf), NSMaxY(pf));
  /* The window moved since it was last followed: libs-gui moving its
     child, not the user moving the dialog. Leave the offset; check. */
  if (fabs(tl.x - _lastParentTL.x) > 0.5 || fabs(tl.y - _lastParentTL.y) > 0.5)
    {
      [self tr_parentFrameChanged: nil];
      return;
    }
  _offset = NSMakePoint(NSMinX(df) - tl.x, NSMaxY(df) - tl.y);
}

- (void)tr_followedWindowWillClose:(NSNotification *)n
{
  (void)n;
  [self tr_stopFollowing];
}

- (void)tr_follow
{
  _followQueued = NO;
  NSWindow *parent = _parent;
  if (!_following || parent == nil || ![self isShown]) return;
  NSRect pf = [parent frame], df = [_panel frame];
  NSPoint tl = NSMakePoint(NSMinX(pf), NSMaxY(pf));
  _lastParentTL = tl;
  NSRect want = NSMakeRect(tl.x + _offset.x, tl.y + _offset.y - NSHeight(df), NSWidth(df), NSHeight(df));
  NSRect vis = [[parent screen] ?: [_panel screen] visibleFrame];
  if (!NSIsEmptyRect(vis))
    {
      if (NSMaxX(want) > NSMaxX(vis)) want.origin.x = NSMaxX(vis) - NSWidth(want);
      if (NSMinX(want) < NSMinX(vis)) want.origin.x = NSMinX(vis);
      if (NSMaxY(want) > NSMaxY(vis)) want.origin.y = NSMaxY(vis) - NSHeight(want);
      if (NSMinY(want) < NSMinY(vis)) want.origin.y = NSMinY(vis);
    }
  want.origin.x = round(want.origin.x);
  want.origin.y = round(want.origin.y);
  if (fabs(NSMinX(want) - NSMinX(df)) <= 0.5 && fabs(NSMinY(want) - NSMinY(df)) <= 0.5) return;
  _correcting = YES;
  [_panel setFrameOrigin: want.origin];
  _correcting = NO;
}
#endif

- (TRBoxView *)contentBox { return _content; }

- (NSString *)tr_labelText:(NSString *)ident
{
  NSView *l = [TRLoader viewWithIdentifier: ident inView: _content];
  return [l isKindOfClass: [NSTextField class]] ? [(NSTextField *)l stringValue] : nil;
}
- (void)tr_setLabel:(NSString *)ident text:(NSString *)text
{
  NSView *l = [TRLoader viewWithIdentifier: ident inView: _content];
  if ([l isKindOfClass: [NSTextField class]]) [(NSTextField *)l setStringValue: text ?: @""];
}
- (NSString *)title { return [self tr_labelText: @"tr-dialog-title"]; }
- (void)setTitle:(NSString *)t { [self tr_setLabel: @"tr-dialog-title" text: t]; }
- (NSString *)text { return [self tr_labelText: @"tr-dialog-text"]; }
- (void)setText:(NSString *)t
{
  [self tr_setLabel: @"tr-dialog-text" text: t];
  [self tr_syncTextLine];
}
/* No text= takes no line: the pack's text label is out of layout while
   it's empty, and back when text is set (cardtable). */
- (void)tr_syncTextLine
{
  NSView *l = [TRLoader viewWithIdentifier: @"tr-dialog-text" inView: _content];
  if (![l isKindOfClass: [NSTextField class]]) return;
  BOOL empty = [[(NSTextField *)l stringValue] length] == 0;
  NSView *p = [l superview];
  if ([p isKindOfClass: [TRBoxView class]]) [(TRBoxView *)p setHidden: empty forSubview: l];
  else [l setHidden: empty];
}

/* The size the dialog's content asks for, unconstrained. */
static NSSize TRDialogNaturalSize(TRBoxView *content)
{
  [content tr_layoutInSize: TRSizeMake(NAN, NAN)];
  TRRect f = content.node.layoutFrame;
  return NSMakeSize(ceil(f.width), ceil(f.height));
}

/* Everything is measured afresh before showing: text set while the
   content wasn't in a window isn't noticed otherwise. */
static void TRInvalidateTree(NSView *v)
{
  for (NSView *s in [v subviews])
    {
      if ([v isKindOfClass: [TRBoxView class]]) [(TRBoxView *)v invalidateSubview: s];
      TRInvalidateTree(s);
    }
}
- (NSArray *)buttons { return _buttons; }
- (BOOL)isShown { return _panel != nil && [_panel isVisible]; }
- (NSRect)screenFrame { return [self isShown] ? [_panel frame] : NSZeroRect; }
- (NSArray *)trellisAuxiliaryViews { return @[ _content ]; }

+ (TRDialog *)shownDialogForWindow:(NSWindow *)window
{
  TRShownDialog *sd = window ? TRShownDialogFor(window) : nil;
  return sd ? sd->dialog : nil;
}

static NSString *TRXMLEscape(NSString *s)
{
  NSMutableString *m = [s mutableCopy];
  [m replaceOccurrencesOfString: @"&" withString: @"&amp;" options: 0 range: NSMakeRange(0, [m length])];
  [m replaceOccurrencesOfString: @"<" withString: @"&lt;" options: 0 range: NSMakeRange(0, [m length])];
  [m replaceOccurrencesOfString: @"\"" withString: @"&quot;" options: 0 range: NSMakeRange(0, [m length])];
  return m;
}

+ (TRDialog *)confirmationWithText:(NSString *)text actionTitle:(NSString *)actionTitle destructive:(BOOL)destructive
{
  NSString *src = [NSString stringWithFormat:
    @"<column><dialog id=\"tr-confirm\" title=\"%@\">"
    @"<button kind=\"secondary\">Cancel</button><button kind=\"%@\">%@</button></dialog></column>",
    TRXMLEscape(text), destructive ? @"destructive" : @"primary", TRXMLEscape(actionTitle)];
  NSError *err = nil;
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"confirmation" error: &err];
  TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil options: nil error: &err] : nil;
  if (root == nil)
    {
      NSLog(@"Trellis: the confirmation dialog doesn't build: %@", [err localizedDescription]);
      return nil;
    }
  TRDialog *d = (TRDialog *)[TRLoader viewWithIdentifier: @"tr-confirm" inView: root];
  return [d isKindOfClass: [TRDialog class]] ? d : nil;
}

/* Where the keyboard is when the dialog opens. A text field comes first
   (the managed key-view loop sees to that). Without one GNUstep's panel had
   the keyboard nowhere, so Space did nothing and no ring showed: the default
   button takes it, or the first button in key-view order (beside a
   destructive button, which has no key, that's usually Cancel). What the app
   focused itself, in the panel or as its initial first responder, stays.
   Shown again, the dialog starts there again, not on the button pressed.
   Cocoa's alerts leave this to Full Keyboard Access, so not there. */
- (void)tr_focusFirst
{
#ifdef GNUSTEP
  NSView *first = [_content firstKeyView], *init = [_panel initialFirstResponder];
  if (_openedOn != nil && init == _openedOn)
    {
      if ([[_panel firstResponder] isKindOfClass: [NSButton class]]) [_panel makeFirstResponder: nil];
      init = nil;
    }
  _openedOn = nil;
  NSResponder *now = [_panel firstResponder];
  if (first == nil || (now != nil && now != _panel)) return;
  if (init != nil && [init acceptsFirstResponder]) return;
  NSButton *want = TRDefaultButtonIn(_content);
  NSUInteger n = 0;
  for (NSView *v = first; want == nil && v != nil && n < 1000; v = [v nextKeyView], n++)
    if ([v isKindOfClass: [NSButton class]] && ![v isKindOfClass: [NSPopUpButton class]]
        && [(NSButton *)v isEnabled] && [v canBecomeKeyView]) want = (NSButton *)v;
    else if (n > 0 && v == first) break;
  if (want == nil || ![want canBecomeKeyView]) return;
  _openedOn = want;
  [_panel setInitialFirstResponder: want];
  [_panel makeFirstResponder: want];   /* a panel that is key already doesn't ask */
#endif
}

- (void)beginForWindow:(NSWindow *)window completion:(TRDialogCompletion)completion
{
  if (window == nil || [self isShown]) return;
  _completion = [completion copy];
  _parent = window;
  [self tr_syncTextLine];
  TRInvalidateTree(_content);
  NSSize size = TRDialogNaturalSize(_content);
  if (_panel == nil)
    {
      _panel = [[TRDialogPanel alloc] initWithContentRect: NSMakeRect(0, 0, size.width, size.height)
                                                styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [_panel setReleasedWhenClosed: NO];
      [_panel setHasShadow: YES];
      /* It belongs to its window, as a sheet does: it doesn't vanish
         when the app goes inactive (NSPanel's default). */
      [_panel setHidesOnDeactivate: NO];
      [_panel setContentView: _content];
    }
  /* Centred across the window, a third of the way down. */
  NSRect pr = TRContentOnScreen(window);
  NSSize fs = TRPanelFrameSize(_panel, size);
  CGFloat x = NSMidX(pr) - fs.width / 2;
  CGFloat y = NSMaxY(pr) - (NSHeight(pr) - fs.height) / 3 - fs.height;
  _panel->fitTarget = size;
  _panel->fitTries = 0;
  [_panel setFrame: NSMakeRect(round(x), round(y), fs.width, fs.height) display: NO];
  [_content setFrame: NSMakeRect(0, 0, size.width, size.height)];
  [_content layoutTrellis];
  [[NSNotificationCenter defaultCenter] postNotificationName: TRDialogWillShowNotification
                                                      object: window
                                                    userInfo: @{TRDialogPanelKey: _panel}];
  if (![_panel parentWindow]) [window addChildWindow: _panel ordered: NSWindowAbove];
  [self tr_focusFirst];
  [_panel makeKeyAndOrderFront: nil];
  [self tr_blockParent: window];
  [self tr_startFollowing];
  if (gTRShownDialogs == nil) gTRShownDialogs = [NSMutableArray array];
  TRShownDialog *sd = TRShownDialogFor(window);
  if (sd == nil)
    {
      sd = [TRShownDialog new];
      sd->window = window;
      [gTRShownDialogs addObject: sd];
    }
  sd->dialog = self;
}

- (void)sizeToContent
{
  if (![self isShown]) return;
  TRInvalidateTree(_content);
  [_content layoutTrellis];
}

- (void)tr_endWith:(NSButton *)pressed
{
  if (_panel == nil || ![_panel isVisible]) return;
  NSWindow *parent = _parent;
  [self tr_stopFollowing];
  [self tr_unblockParent];
  if (parent) [parent removeChildWindow: _panel];
  [_panel orderOut: nil];
  if (parent)
    [[NSNotificationCenter defaultCenter] postNotificationName: TRDialogDidEndNotification
                                                        object: parent
                                                      userInfo: @{TRDialogPanelKey: _panel}];
  if (parent)
    {
      TRShownDialog *sd = TRShownDialogFor(parent);
      if (sd != nil && sd->dialog == self) [gTRShownDialogs removeObjectIdenticalTo: sd];
      [parent makeKeyWindow];
    }
  TRDialogCompletion c = _completion;
  _completion = nil;
  if (c) c(pressed);
}

- (void)end { [self tr_endWith: nil]; }
- (void)keepOpen { _keepOpen = YES; }
+ (TRDialog *)dialogForButton:(NSButton *)button
{
  if (button == nil || gTRShownDialogs == nil) return nil;
  for (TRShownDialog *s in [gTRShownDialogs copy])
    {
      TRDialog *d = s->dialog;
      if (d != nil && [d->_buttons containsObject: button]) return d;
    }
  return nil;
}

- (void)tr_buttonPressed:(id)sender
{
  for (TRDialogRelay *r in _relays)
    if (r->button == sender)
      {
        if (r->action) [NSApp sendAction: r->action to: r->target from: sender];
        /* The action's target may keep the dialog up (a form that isn't
           valid yet shows its problem and stays). */
        id t = r->target ?: (r->action ? [NSApp targetForAction: r->action] : nil);
        if (_keepOpen
            || ([t respondsToSelector: @selector(trellisDialog:shouldEndWithButton:)]
                && ![t trellisDialog: self shouldEndWithButton: sender]))
          {
            _keepOpen = NO;
            return;
          }
        break;
      }
  [self tr_endWith: sender];
}

- (void)viewWillMoveToWindow:(NSWindow *)w
{
  if (w != [self window] && [self isShown]) [self end];
  [super viewWillMoveToWindow: w];
}

@end

/* confirm=: the button asks first. */
@interface TRConfirmRelay : NSObject
{
@public
  __weak id target;
  SEL action;
  NSString *text;
  BOOL destructive;
  TRDialog *shown;
}
@end

@implementation TRConfirmRelay
- (void)confirm:(NSButton *)sender
{
  NSWindow *w = [sender window];
  if (w == nil) return;
  TRDialog *d = [TRDialog confirmationWithText: text actionTitle: [sender title] destructive: destructive];
  if (d == nil) return;
  NSButton *yes = [[d buttons] lastObject];
  for (NSButton *b in [d buttons])
    if ([[b title] isEqualToString: [sender title]]) yes = b;
  shown = d;
  __weak TRConfirmRelay *weakSelf = self;
  __weak NSButton *weakSender = sender;
  [d beginForWindow: w completion: ^(NSButton *pressed) {
    TRConfirmRelay *me = weakSelf;
    if (me == nil) return;
    if (pressed == yes && me->action) [NSApp sendAction: me->action to: me->target from: weakSender];
    me->shown = nil;
  }];
}
@end

static char kTRConfirmRelayKey;

void TRAttachConfirmation(NSButton *button, NSString *text, BOOL destructive)
{
  TRConfirmRelay *r = [TRConfirmRelay new];
  r->target = [button target];
  r->action = [button action];
  r->text = [text copy];
  r->destructive = destructive;
  objc_setAssociatedObject(button, &kTRConfirmRelayKey, r, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  [button setTarget: r];
  [button setAction: @selector(confirm:)];
}
