/* TRSecret.h - <field secure="yes" reveal="yes"> (since 0.22): a password
   field with a button that shows what's typed.

   What's shown is hidden again when the field, or what it's in, is hidden
   or leaves its window (a new document, another page), when the window
   closes or is put away, when code gives it another value, and by
   +[TRLoader hideRevealedFields]. It never comes up shown.

   Not installed: the attribute is the API.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRBoxView.h"

@interface TRSecretField : NSSecureTextField <TRKeyViewProvider>
/* NO in a new one. While it's being edited, the text, the selection and
   the keyboard stay as they are. */
@property (nonatomic, getter=isRevealed) BOOL revealed;
@property (nonatomic, readonly) NSButton *revealButton;
@end

/* All of them, in every window. */
void TRHideSecrets(void);
