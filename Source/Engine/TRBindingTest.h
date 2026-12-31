/* TRBindingTest.h - internal: a condition in a yes/no binding (since
   0.22): <if test=>, bind-hidden=, bind-enabled=, bind-class= and
   bind-state=.

     test   = and { "or" and }
     and    = not { "and" not }
     not    = "not" not | "!" ( path | "(" test ")" ) | "(" test ")"
            | value [ op value ]
     op     = "=" "==" "!=" "<" "<=" ">" ">=" "lt" "le" "gt" "ge"
     value  = key path | number | 'text' | "text" | nil

   No arithmetic and no calls, on purpose: a value that takes working out
   is the model's to give.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRMarkup+Internal.h"

NS_ASSUME_NONNULL_BEGIN

@interface TRBindingTest : NSObject
/* nil if the text isn't a condition; *why then says what is wrong and at
   which column of the text (from 1). */
+ (nullable instancetype)testWithString:(NSString *)text why:(NSString * _Nullable * _Nullable)why;
/* The key paths it reads, each once. */
@property (nonatomic, readonly) NSArray<NSString *> *paths;
- (BOOL)isTrueWith:(id _Nullable (^)(NSString *path))valueOfPath;
@end

/* What a yes/no binding's text says: the text itself for a plain path or
   !path, which stay as they always were, or a TRBindingTest. nil, and
   why, if it is neither. */
TR_EXTERN id _Nullable TRParseTest(NSString *text, NSString * _Nullable * _Nullable why);

/* A value as yes or no: nil, 0, "" and an empty collection are no. */
TR_EXTERN BOOL TRBindingTruthy(id _Nullable value);

@interface TRMarkupElement (TRBindingTest)
/* An attribute's TRParseTest or TRParseBindingList, worked out once for
   the element, whose views (a list's rows) share it. */
- (nullable id)tr_testForAttribute:(NSString *)name why:(NSString * _Nullable * _Nullable)why;
- (nullable NSArray<NSArray *> *)tr_listForAttribute:(NSString *)name names:(TRBindingNames)names
                                                 why:(NSString * _Nullable * _Nullable)why;
@end

NS_ASSUME_NONNULL_END
