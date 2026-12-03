/* TRTokenField.h - the view <tokens> creates (since 0.13).

   <tokens id="to" placeholder="To" action="recipientsChanged:" bind="draft.to"
           token-style="background-color: var(--tr-highlight); border-radius: 999px"/>

   A wrapping row of chips followed by an inline editor. Each token is a
   string kept exactly as given ("Kim Example <kim@example.invalid>",
   quoting and all); its chip shows the name (or the address when there's
   no name) after a circle with its initials. Typed text becomes a token on
   a comma (outside quotes and <>), Return, Tab, or when the field loses
   focus; Backspace in an empty editor removes the last token. The owner
   gets -controlTextDidChange: (the typed text is typedText) and, first,
   -control:textView:doCommandBySelector: from the inline editor, so it can
   forward commands to a <popover> anchored on the field; -addToken: puts a
   picked suggestion in. action= is sent when the tokens change.

   Chips: token-style= (default: rounded, the theme's highlight colours),
   avatar-style= for the initials circle. Both may use var().

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import "TRBoxView.h"

NS_ASSUME_NONNULL_BEGIN

@class TRTokenField;

@protocol TRTokenFieldDelegate <NSObject>
@optional
/* Return the string to add (normalised), or nil to refuse it (the text
   stays in the editor). */
- (nullable NSString *)tokenField:(TRTokenField *)field shouldAddToken:(NSString *)token;
/* Declarations for one token's initials circle, on top of avatar-style=
   (since 0.13): a colour per person, say, hashed from the address as
   GNOME's AdwAvatar does. Literal colours or system colour names (no
   var(): the field's own styles are resolved at load). nil: the field's. */
- (nullable NSString *)tokenField:(TRTokenField *)field avatarStyleForToken:(NSString *)token;
@end

@interface TRTokenField : TRBoxView
@property (nonatomic, copy) NSArray<NSString *> *tokens;
@property (nonatomic, copy) NSString *typedText;
@property (nonatomic, readonly) NSTextField *editor;
@property (nonatomic, copy, nullable) NSString *placeholderString;
@property (nonatomic, copy, nullable) NSString *tokenStyle;
@property (nonatomic, copy, nullable) NSString *avatarStyle;
@property (nonatomic, weak, nullable) id owner;   /* gets the editor's delegate messages first */
@property (nonatomic, weak, nullable) id target;
@property (nonatomic, nullable) SEL action;

/* Adds a token (through the delegate's shouldAddToken:, if any) and clears
   the typed text. NO if refused. */
- (BOOL)addToken:(NSString *)token;
- (void)removeTokenAtIndex:(NSUInteger)index;
/* Turns the typed text into tokens (as a comma or Return would). */
- (void)commitTypedText;

/* What a chip shows for a token, and its initials. */
+ (NSString *)displayNameForToken:(NSString *)token;
+ (NSString *)initialsForToken:(NSString *)token;
/* Splits "a, b" at commas outside quotes and <>, trimming each. */
+ (NSArray<NSString *> *)tokensFromString:(NSString *)string;
@end

NS_ASSUME_NONNULL_END
