/* TRTokenField.m - chips plus an inline editor, laid out by Trellis.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRTokenField.h"
#import <objc/runtime.h>   /* sel_isEqual: AppKit.h does not bring it in on macOS */

@interface TRTokenField () <NSTextFieldDelegate>
@end

void TRMakeFieldEditorFollowBackground(NSTextField *f);   /* TRBoxView.m */

@implementation TRTokenField
{
  NSMutableArray<NSString *> *_tokens;
  NSMutableArray<NSView *> *_chips;
  NSTextField *_editor;
  BOOL _committing;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) != nil)
    {
      [self setStyleDeclarations: @"flex-direction: row; flex-wrap: wrap; align-items: center; gap: 4px"];
      _tokens = [NSMutableArray array];
      _chips = [NSMutableArray array];
      _editor = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 80, 22)];
      [_editor setBezeled: NO];
      [_editor setBordered: NO];
      [_editor setDrawsBackground: NO];
      [_editor setEditable: YES];
      [[_editor cell] setScrollable: YES];
      [[_editor cell] setWraps: NO];
      [_editor setDelegate: self];
      TRMakeFieldEditorFollowBackground(_editor);
      [self addSubview: _editor style: @"flex-grow: 1; min-width: 80px"];
    }
  return self;
}

- (NSTextField *)editor { return _editor; }
- (NSArray *)tokens { return [_tokens copy]; }
- (NSString *)typedText { return [_editor stringValue] ?: @""; }
- (void)setTypedText:(NSString *)t { [_editor setStringValue: t ?: @""]; }

- (void)setPlaceholderString:(NSString *)p
{
  _placeholderString = [p copy];
  [self tr_updatePlaceholder];
}

- (void)tr_updatePlaceholder
{
  [[_editor cell] setPlaceholderString: [_tokens count] ? @"" : (_placeholderString ?: @"")];
}

/* ---- Parsing ---- */

+ (NSArray *)tokensFromString:(NSString *)s
{
  NSMutableArray *out = [NSMutableArray array];
  NSMutableString *cur = [NSMutableString string];
  BOOL quote = NO;
  int angle = 0;
  for (NSUInteger i = 0; i < [s length]; i++)
    {
      unichar c = [s characterAtIndex: i];
      if (c == '"') quote = !quote;
      else if (c == '<' && !quote) angle++;
      else if (c == '>' && !quote && angle > 0) angle--;
      if (c == ',' && !quote && angle == 0)
        {
          NSString *t = [cur stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
          if ([t length]) [out addObject: t];
          [cur setString: @""];
          continue;
        }
      [cur appendFormat: @"%C", c];
    }
  NSString *t = [cur stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([t length]) [out addObject: t];
  return out;
}

static BOOL TRHasTopLevelComma(NSString *s)
{
  BOOL quote = NO;
  int angle = 0;
  for (NSUInteger i = 0; i < [s length]; i++)
    {
      unichar c = [s characterAtIndex: i];
      if (c == '"') quote = !quote;
      else if (c == '<' && !quote) angle++;
      else if (c == '>' && !quote && angle > 0) angle--;
      else if (c == ',' && !quote && angle == 0) return YES;
    }
  return NO;
}

+ (NSString *)displayNameForToken:(NSString *)token
{
  NSString *t = [token stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
  NSRange lt = [t rangeOfString: @"<" options: NSBackwardsSearch];
  if (lt.location != NSNotFound && lt.location > 0)
    {
      NSString *name = [[t substringToIndex: lt.location] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
      if ([name hasPrefix: @"\""] && [name hasSuffix: @"\""] && [name length] >= 2)
        name = [name substringWithRange: NSMakeRange(1, [name length] - 2)];
      if ([name length]) return name;
    }
  if (lt.location != NSNotFound)
    {
      NSRange gt = [t rangeOfString: @">" options: NSBackwardsSearch];
      if (gt.location != NSNotFound && gt.location > lt.location)
        return [t substringWithRange: NSMakeRange(NSMaxRange(lt), gt.location - NSMaxRange(lt))];
    }
  return t;
}

+ (NSString *)initialsForToken:(NSString *)token
{
  NSString *name = [self displayNameForToken: token];
  NSRange at = [name rangeOfString: @"@"];
  if (at.location != NSNotFound) name = [name substringToIndex: at.location];
  NSMutableString *ini = [NSMutableString string];
  NSCharacterSet *sep = [NSCharacterSet characterSetWithCharactersInString: @" ._-,"];
  NSCharacterSet *alnum = [NSCharacterSet alphanumericCharacterSet];
  NSArray *words = [name componentsSeparatedByCharactersInSet: sep];
  /* Each word's first letter or digit: "Atlas (PM)" is AP, "R&D bot" RB
     (aimanager-next), not "A(". A word with none adds nothing. */
  for (NSString *w in words)
    {
      NSUInteger i = 0, n = [w length];
      while (i < n && ![alnum characterIsMember: [w characterAtIndex: i]])
        i = NSMaxRange([w rangeOfComposedCharacterSequenceAtIndex: i]);
      if (i >= n) continue;
      NSRange r = [w rangeOfComposedCharacterSequenceAtIndex: i];
      [ini appendString: [[w substringWithRange: r] uppercaseString]];
      if ([ini length] >= 2) break;
    }
  /* No letters or digits at all (an emoji name): its first character. */
  if ([ini length] == 0)
    for (NSString *w in words)
      if ([w length])
        {
          [ini appendString: [w substringWithRange: [w rangeOfComposedCharacterSequenceAtIndex: 0]]];
          break;
        }
  return [ini length] ? ini : @"?";
}

/* ---- Chips ---- */

static NSString *TRStylePart(NSString *style, NSString *name)
{
  for (NSString *d in [style componentsSeparatedByString: @";"])
    {
      NSRange c = [d rangeOfString: @":"];
      if (c.location == NSNotFound) continue;
      NSString *k = [[d substringToIndex: c.location] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
      if ([k isEqualToString: name])
        return [[d substringFromIndex: NSMaxRange(c)] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
    }
  return nil;
}

/* +[NSTextField labelWithString:] is missing from some libs-gui 0.32 builds. */
static NSTextField *TRChipLabel(NSString *text)
{
  NSTextField *t = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
  [t setStringValue: text ?: @""];
  [t setEditable: NO];
  [t setSelectable: NO];
  [t setBezeled: NO];
  [t setBordered: NO];
  [t setDrawsBackground: NO];
  return t;
}

- (NSView *)tr_chipForToken:(NSString *)token
{
  NSString *chipStyle = _tokenStyle ?: @"background-color: #e6effb; border-radius: 999px";
  TRBoxView *chip = [TRBoxView boxWithStyle: @"flex-direction: row; align-items: center; gap: 6px; padding: 2px 10px 2px 2px"];
  NSString *avStyle = _avatarStyle ?: @"background-color: #6b6b72; color: #ffffff";
  if ([_owner respondsToSelector: @selector(tokenField:avatarStyleForToken:)])
    {
      NSString *per = [(id<TRTokenFieldDelegate>)_owner tokenField: self avatarStyleForToken: token];
      if ([per length]) avStyle = [NSString stringWithFormat: @"%@; %@", avStyle, per];
    }
  TRBoxView *av = [TRBoxView boxWithStyle: @"width: 20px; height: 20px; border-radius: 10px; align-items: center; justify-content: center"];
  NSTextField *ini = TRChipLabel([TRTokenField initialsForToken: token]);
  [ini setFont: [NSFont boldSystemFontOfSize: 9]];
  NSString *avText = TRStylePart(avStyle, @"color");
  if (avText && TRColorFromCSS(avText)) [ini setTextColor: TRColorFromCSS(avText)];
  [av addSubview: ini style: @""];
  NSTextField *name = TRChipLabel([TRTokenField displayNameForToken: token]);
  NSString *chipText = TRStylePart(chipStyle, @"color");
  if (chipText && TRColorFromCSS(chipText)) [name setTextColor: TRColorFromCSS(chipText)];
  [chip addSubview: av style: avStyle];
  [chip addSubview: name style: @""];
  [chip setToolTip: token];
  [self addSubview: chip style: chipStyle];
  return chip;
}

- (void)tr_rebuildChips
{
  /* Removing the editor drops its focus: note it, and give it back. */
  NSWindow *win = [self window];
  id fr = [win firstResponder];
  BOOL hadFocus = fr == _editor || ([fr isKindOfClass: [NSText class]] && [(NSText *)fr delegate] == (id)_editor);
  for (NSView *c in _chips) [c removeFromSuperview];
  [_chips removeAllObjects];
  /* Chips go before the editor: remove it and add it back last. */
  [_editor removeFromSuperview];
  for (NSString *t in _tokens) [_chips addObject: [self tr_chipForToken: t]];
  [self addSubview: _editor style: @"flex-grow: 1; min-width: 80px"];
  [self tr_updatePlaceholder];
  [self invalidateSubview: _editor];
  if (hadFocus && [_editor window] == win && [win makeFirstResponder: _editor])
    {
      NSText *ed = [_editor currentEditor];
      [ed setSelectedRange: NSMakeRange([[ed string] length], 0)];
    }
}

- (void)setTokenStyle:(NSString *)s { _tokenStyle = [s copy]; [self tr_rebuildChips]; }
- (void)setAvatarStyle:(NSString *)s { _avatarStyle = [s copy]; [self tr_rebuildChips]; }

- (void)setTokens:(NSArray *)tokens
{
  [_tokens setArray: tokens ?: @[]];
  [self tr_rebuildChips];
}

- (void)tr_changed
{
  if (_action) [NSApp sendAction: _action to: _target from: self];
}

- (BOOL)tr_addTokenQuietly:(NSString *)token
{
  NSString *t = [token stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([t length] == 0) return NO;
  if ([_owner respondsToSelector: @selector(tokenField:shouldAddToken:)])
    {
      t = [(id<TRTokenFieldDelegate>)_owner tokenField: self shouldAddToken: t];
      if (t == nil) return NO;
    }
  [_tokens addObject: t];
  return YES;
}

- (BOOL)addToken:(NSString *)token
{
  BOOL ok = [self tr_addTokenQuietly: token];
  if (!ok) return NO;
  [_editor setStringValue: @""];
  [self tr_rebuildChips];
  [self tr_changed];
  return YES;
}

- (void)removeTokenAtIndex:(NSUInteger)i
{
  if (i >= [_tokens count]) return;
  [_tokens removeObjectAtIndex: i];
  [self tr_rebuildChips];
  [self tr_changed];
}

- (void)commitTypedText
{
  if (_committing) return;
  _committing = YES;
  NSString *typed = [_editor stringValue] ?: @"";
  NSMutableArray *left = [NSMutableArray array];
  BOOL any = NO;
  for (NSString *t in [TRTokenField tokensFromString: typed])
    {
      if ([self tr_addTokenQuietly: t]) any = YES;
      else [left addObject: t];
    }
  [_editor setStringValue: [left componentsJoinedByString: @", "]];
  if (any)
    {
      [self tr_rebuildChips];
      [self tr_changed];
    }
  _committing = NO;
}

/* ---- The inline editor's delegate ---- */

- (void)controlTextDidChange:(NSNotification *)n
{
  if (TRHasTopLevelComma([_editor stringValue])) [self commitTypedText];
  if ([_owner respondsToSelector: @selector(controlTextDidChange:)])
    [_owner controlTextDidChange: [NSNotification notificationWithName: [n name] object: self userInfo: [n userInfo]]];
}

- (void)controlTextDidEndEditing:(NSNotification *)n
{
  [self commitTypedText];
  [[NSNotificationCenter defaultCenter] postNotificationName: NSControlTextDidEndEditingNotification
                                                      object: self userInfo: [n userInfo]];
  if ([_owner respondsToSelector: @selector(controlTextDidEndEditing:)])
    [_owner controlTextDidEndEditing: [NSNotification notificationWithName: [n name] object: self userInfo: [n userInfo]]];
}

- (BOOL)control:(NSControl *)c textView:(NSTextView *)tv doCommandBySelector:(SEL)cmd
{
  if ([_owner respondsToSelector: @selector(control:textView:doCommandBySelector:)]
      && [_owner control: c textView: tv doCommandBySelector: cmd])
    return YES;
  if (sel_isEqual(cmd, @selector(insertNewline:)) || sel_isEqual(cmd, @selector(insertTab:)))
    {
      if ([[_editor stringValue] length] == 0) return NO;   /* Tab moves on */
      [self commitTypedText];
      return YES;
    }
  if (sel_isEqual(cmd, @selector(deleteBackward:)) && [[_editor stringValue] length] == 0 && [_tokens count])
    {
      [self removeTokenAtIndex: [_tokens count] - 1];
      return YES;
    }
  return NO;
}

- (void)mouseDown:(NSEvent *)event
{
  (void)event;
  [[self window] makeFirstResponder: _editor];
}

- (BOOL)acceptsFirstResponder { return NO; }
@end
