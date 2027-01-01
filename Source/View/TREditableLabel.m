/* TREditableLabel.m - a label that edits in place. */

#import "TRBinding.h"
#import "TREditableLabel+Internal.h"
#import <objc/runtime.h>

@protocol TREditableLabelTarget
- (BOOL)editableLabel:(TREditableLabel *)l shouldSaveText:(NSString *)t;
- (void)editableLabelDidReachMaxLength:(TREditableLabel *)l;
- (void)editableLabelDidBeginEditing:(TREditableLabel *)l;
- (void)editableLabelDidEndEditing:(TREditableLabel *)l;
@end

BOOL TREditableLabelTakesKey(NSEvent *e)
{
  if ([e type] != NSEventTypeKeyDown) return NO;
  NSString *c = [e charactersIgnoringModifiers];
  if (![c isEqualToString: @"\e"] && ![c isEqualToString: @"\r"] && ![c isEqualToString: @"\x03"]) return NO;
  NSWindow *w = [NSApp windowWithWindowNumber: [e windowNumber]] ?: [NSApp keyWindow];
  id fr = [w firstResponder];
  if (![fr isKindOfClass: [NSText class]] || ![(NSText *)fr isFieldEditor]) return NO;
  id d = [(NSText *)fr delegate];
  if (![d isKindOfClass: [TREditableLabel class]] || ![(TREditableLabel *)d isEditingInPlace]) return NO;
  [w sendEvent: e];   /* to the field editor: keyDown, then our command handling */
  return YES;
}

BOOL TRDropEditIn(NSView *row)
{
  NSText *editor = (NSText *)[[row window] firstResponder];
  if (![editor isKindOfClass: [NSText class]] || ![editor isFieldEditor]) return NO;
  id field = [editor delegate];
  if (![field isKindOfClass: [NSView class]] || ![(NSView *)field isDescendantOf: row]) return NO;
  if ([field isKindOfClass: [TREditableLabel class]]) [(TREditableLabel *)field endEditingInPlaceSaving: NO];
  else if ([field isKindOfClass: [NSControl class]])
    {
      [(NSControl *)field abortEditing];
      TRTypingForget(field);
    }
  return YES;
}

@implementation TREditableLabel
{
  NSString *_before;
  __weak NSView *_list;
  NSString *_newer;   /* what its bind= became while it was edited */
  BOOL _editing, _cancelled;
  NSColor *_labelColor;
  NSString *_lastFitting;   /* the text before a change that broke max-lines */
#ifndef GNUSTEP
  id _keyMonitor;
#endif
}

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) != nil)
    {
      [self setEditable: NO];
      [self setSelectable: NO];
      [self setBezeled: NO];
      [self setBordered: NO];
      [self setDrawsBackground: NO];
    }
  return self;
}

- (BOOL)isEditingInPlace { return _editing; }
- (NSView *)list { return _list; }
- (void)setList:(NSView *)list { _list = list; }

/* A Tab stop, so the keyboard can reach it (Return or Space edits). */
- (BOOL)acceptsFirstResponder { return _list == nil || _editing; }
- (BOOL)canBecomeKeyView { return _list == nil && ![self isHiddenOrHasHiddenAncestor] && [self window] != nil; }

- (void)beginEditingInPlace
{
  [self beginEditingInPlaceWithText: [self stringValue] original: [self stringValue]];
}

- (void)beginEditingInPlaceWithText:(NSString *)text original:(NSString *)original
{
  if (_editing || [self window] == nil) return;
  _editing = YES;
  _cancelled = NO;
  _before = [original copy] ?: @"";
  _newer = nil;
  [self setStringValue: text ?: @""];
  /* The theme's text on its text background (a white heading on a blue
     box was edited white on white: cardtable). */
  _labelColor = [self textColor];
  [self setTextColor: [NSColor textColor]];
  [self setEditable: YES];
  [self setSelectable: YES];
  [self setDrawsBackground: YES];
  [self setBackgroundColor: [NSColor textBackgroundColor]];
#ifndef GNUSTEP
  /* Escape and Return reach the editor before any key equivalent (GNUstep:
     Trellis's sendEvent: wrapper calls TREditableLabelTakesKey). */
  if (_keyMonitor == nil)
    _keyMonitor = [NSEvent addLocalMonitorForEventsMatchingMask: NSEventMaskKeyDown handler: ^NSEvent *(NSEvent *ev) {
      return TREditableLabelTakesKey(ev) ? nil : ev;
    }];
#endif
  [[self window] makeFirstResponder: self];
  /* Already the first responder (reached by Tab): no field editor yet. */
  if ([self currentEditor] == nil) [self selectText: self];
  NSText *ed = [self currentEditor];
  [ed selectAll: nil];
  _lastFitting = [[ed string] copy];
  id t = [self target];
  if ([t respondsToSelector: @selector(editableLabelDidBeginEditing:)]) [t editableLabelDidBeginEditing: self];
}

- (BOOL)tr_keepsTypingOver:(NSString *)text
{
  if (!_editing) return NO;
  _newer = [text copy] ?: @"";
  return YES;
}

/* What it shows when the edit changes nothing. */
- (NSString *)tr_shownAfter
{
  NSString *s = _newer ?: _before ?: @"";
  _newer = nil;
  return s;
}

- (void)endEditingInPlaceSaving:(BOOL)save { [self tr_finishSaving: save]; }

- (void)tr_leaveEditing
{
#ifndef GNUSTEP
  if (_keyMonitor) { [NSEvent removeMonitor: _keyMonitor]; _keyMonitor = nil; }
#endif
  [self setTextColor: _labelColor ?: [NSColor controlTextColor]];
  _labelColor = nil;
  [self setEditable: NO];
  [self setSelectable: NO];
  [self setDrawsBackground: NO];
  id t = [self target];
  if ([t respondsToSelector: @selector(editableLabelDidEndEditing:)]) [t editableLabelDidEndEditing: self];
}

- (void)mouseDown:(NSEvent *)e
{
  if (!_editing && _list != nil) { [[self nextResponder] mouseDown: e]; return; }
  if (!_editing) { [self beginEditingInPlace]; return; }
  [super mouseDown: e];
}

- (void)keyDown:(NSEvent *)e
{
  NSString *c = [e charactersIgnoringModifiers];
  if (!_editing && ([c isEqualToString: @"\r"] || [c isEqualToString: @" "] || [c isEqualToString: @"\n"]))
    {
      [self beginEditingInPlace];
      return;
    }
  [super keyDown: e];
}

- (void)textDidChange:(NSNotification *)n
{
  [super textDidChange: n];
  NSText *ed = [self currentEditor];
  if (_maxLength > 0 && [[ed string] length] > _maxLength)
    {
      NSRange sel = [ed selectedRange];
      [ed setString: [[ed string] substringToIndex: _maxLength]];
      [ed setSelectedRange: NSMakeRange(MIN(sel.location, _maxLength), 0)];
      id t = [self target];
      if ([t respondsToSelector: @selector(editableLabelDidReachMaxLength:)]) [t editableLabelDidReachMaxLength: self];
    }
  /* max-lines: typed lines (line breaks + 1), whatever the width; a
     change past it is taken back. */
  if (_maxLines > 0)
    {
      NSUInteger lines = [[[ed string] componentsSeparatedByCharactersInSet: [NSCharacterSet newlineCharacterSet]] count];
      if (lines > _maxLines && _lastFitting != nil)
        {
          [ed setString: _lastFitting];
          [ed setSelectedRange: NSMakeRange([_lastFitting length], 0)];
          id t = [self target];
          if ([t respondsToSelector: @selector(editableLabelDidReachMaxLength:)]) [t editableLabelDidReachMaxLength: self];
        }
      else
        _lastFitting = [[ed string] copy];
    }
}

/* Saves (or with cancel, restores) and ends the edit here: the kit's own
   end of editing after Return re-selects the field (GNUstep) and sends the
   action itself, and ending it from inside a command didn't take. The
   keyboard stays on the label. */
- (void)tr_finishSaving:(BOOL)save
{
  if (!_editing) return;
  NSString *now = [[[self currentEditor] string] copy] ?: [self stringValue];
  NSString *before = _before ?: @"";
  /* The owner may refuse (an empty title): the editor stays open. */
  id t = [self target];
  if (save && ![now isEqualToString: before] && [t respondsToSelector: @selector(editableLabel:shouldSaveText:)]
      && ![t editableLabel: self shouldSaveText: now])
    return;
  BOOL changed = save && ![now isEqualToString: before];
  _editing = NO;
  [self abortEditing];
  NSString *after = [self tr_shownAfter];
  _before = nil;
  [self setStringValue: changed ? now : after];
  [self tr_leaveEditing];
  [[self window] makeFirstResponder: _list ?: self];
  if (changed && [self action]) [self sendAction: [self action] to: [self target]];
}

- (void)cancelOperation:(id)sender
{
  if (_editing) [self tr_finishSaving: NO];
  else [super cancelOperation: sender];
}

/* Escape restores; Return saves (a <text>: Ctrl/Option+Return is a new
   line). */
- (BOOL)textView:(NSTextView *)tv doCommandBySelector:(SEL)sel
{
  /* sel_isEqual: the GNUstep runtime's selectors carry types, so == can
     miss. */
  /* Escape: cancelOperation: on Cocoa; GNUstep's key bindings send
     complete: ("Escape" = "complete:"), which a label has no use for. */
  if (sel_isEqual(sel, @selector(cancelOperation:)) || sel_isEqual(sel, @selector(complete:)))
    {
      [self tr_finishSaving: NO];
      return YES;
    }
  if (sel_isEqual(sel, @selector(insertNewline:))) { [self tr_finishSaving: YES]; return YES; }
  /* Tab, in a table's cell: saved, and the table has the keyboard. */
  if (_list != nil && (sel_isEqual(sel, @selector(insertTab:)) || sel_isEqual(sel, @selector(insertBacktab:)))) { [self tr_finishSaving: YES]; return YES; }
  if (_multiLine && (sel_isEqual(sel, @selector(insertNewlineIgnoringFieldEditor:)) || sel_isEqual(sel, @selector(insertLineBreak:))))
    {
      [tv insertText: @"\n"];
      return YES;
    }
  return NO;   /* the text view does it */
}

- (void)textDidEndEditing:(NSNotification *)n
{
  SEL act = [self action];
  [self setAction: NULL];   /* sent below, once, only if the text changed */
  [super textDidEndEditing: n];
  [self setAction: act];
  if (!_editing) return;
  /* Leaving it (a click elsewhere, Tab): a save the owner refuses puts
     the old text back (the editor can't stay open once focus left). */
  BOOL refused = NO;
  id t = [self target];
  if (!_cancelled && ![[self stringValue] isEqualToString: _before ?: @""]
      && [t respondsToSelector: @selector(editableLabel:shouldSaveText:)])
    refused = ![t editableLabel: self shouldSaveText: [self stringValue]];
  _editing = NO;
  BOOL changed = !_cancelled && !refused && ![[self stringValue] isEqualToString: _before ?: @""];
  NSString *after = [self tr_shownAfter];
  if (!changed) [self setStringValue: after];
  [self tr_leaveEditing];
  _before = nil;
  if (changed && act) [self sendAction: act to: [self target]];
}

@end
