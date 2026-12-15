/* TREditableLabel.m - a label that edits in place. */

#import "TREditableLabel.h"
#import <objc/runtime.h>

@implementation TREditableLabel
{
  NSString *_before;
  BOOL _editing, _cancelled;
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

/* A Tab stop, so the keyboard can reach it (Return or Space edits). */
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)canBecomeKeyView { return ![self isHiddenOrHasHiddenAncestor] && [self window] != nil; }

- (void)beginEditingInPlace
{
  if (_editing || [self window] == nil) return;
  _editing = YES;
  _cancelled = NO;
  _before = [[self stringValue] copy];
  [self setEditable: YES];
  [self setSelectable: YES];
  [self setDrawsBackground: YES];
  [self setBackgroundColor: [NSColor textBackgroundColor]];
  [[self window] makeFirstResponder: self];
  /* Already the first responder (reached by Tab): no field editor yet. */
  if ([self currentEditor] == nil) [self selectText: self];
  NSText *ed = [self currentEditor];
  [ed selectAll: nil];
}

- (void)mouseDown:(NSEvent *)e
{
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
  _editing = NO;
  _before = nil;
  [self abortEditing];
  [self setStringValue: save ? now : before];
  [self setEditable: NO];
  [self setSelectable: NO];
  [self setDrawsBackground: NO];
  [[self window] makeFirstResponder: self];
  if (save && ![now isEqualToString: before] && [self action]) [self sendAction: [self action] to: [self target]];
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
  if (sel_isEqual(sel, @selector(cancelOperation:))) { [self tr_finishSaving: NO]; return YES; }
  if (sel_isEqual(sel, @selector(insertNewline:))) { [self tr_finishSaving: YES]; return YES; }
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
  _editing = NO;
  if (_cancelled) [self setStringValue: _before ?: @""];
  [self setEditable: NO];
  [self setSelectable: NO];
  [self setDrawsBackground: NO];
  BOOL changed = !_cancelled && ![[self stringValue] isEqualToString: _before ?: @""];
  _before = nil;
  if (changed && act) [self sendAction: act to: [self target]];
}

@end
