/* TRMarkup+Internal.h - documents copied per use, for libTrellis only
   (not installed).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRMarkup.h"

TR_ASSUME_NONNULL_BEGIN

@interface TRMarkupDocument (TRInternalCopies)
/* A copy of the document for one use: every element copied, with fn
   applied to each attribute value and each run of text, and the parsed
   rules shared (parsing is over: nothing adds rules after). A component
   parses its body once and copies it per use with the props put in, as
   if each use had been parsed. validate: check the
   copy's styles as parsing does, for when a value put in can change how
   they resolve (class, id, style, ...); a failure returns nil and the
   error parsing would have given. */
- (nullable TRMarkupDocument *)tr_copySubstituting:(NSString *(^)(NSString *text))fn
                                          validate:(BOOL)validate
                                             error:(NSError **)error;
@end

TR_ASSUME_NONNULL_END
