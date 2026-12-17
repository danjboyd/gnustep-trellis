/* TRTextArea.h - the view <textarea> creates (since 0.13).

   Multi-line plain text that grows: its height is its text's height at
   the width layout gives it (at least rows= lines, 3 by default), so put
   it in a <scroll> for a scrolling editor. Undo is on. font-size,
   font-weight, font-style, color, line-height, background-color and
   padding come from CSS; placeholder= shows while it's empty. kind=
   "document" (a flat editor filling its place, a composer's body) and
   "quote" (muted quoted text) are drawn by the theme's role pack. The owner becomes its
   delegate when it implements -textDidChange: (NSTextDelegate). bind=
   sets its text from the data context.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import "TRViewMeasure.h"
#import "TrellisEngine.h"

NS_ASSUME_NONNULL_BEGIN

/* An NSTextView with no look of its own that is freed whole (since
   0.13), for an app's own text views to inherit from. On GNUstep, an
   NSTextView that made its own text network (-initWithFrame:) changes
   its class in -dealloc and finishes later, so a subclass's ivars and
   associated objects, and the network itself, were never released
   (cardtable: 19 KB per conversation view). TRTextView takes its own
   network apart first, so it is deallocated once, as any object is. On
   macOS it is plain NSTextView. Trellis's own text views already do this
   (<textarea>, <view type="NSTextView">). */
@interface TRTextView : NSTextView
@end

@interface TRTextArea : TRTextView <TRSizeForWidth>
@property (nonatomic, copy, nullable) NSString *placeholderString;
@property (nonatomic) NSUInteger minimumLines;   /* rows=; default 3 */
/* Tab and Shift-Tab move focus, as a form field's do (AdwEntryRow, a
   WinUI TextBox); accepts-tab="yes" (YES here) types a tab instead, for
   a code-style area (since 0.13). */
@property (nonatomic) BOOL acceptsTab;
/* Drawn as the theme draws a text field (its bezel and fill), with the
   text inset to match: set for a textarea in an <entry-row>, so it looks
   like the row's other fields. A CSS background-color turns it off. */
@property (nonatomic) BOOL drawsFieldBezel;
/* Its text starts where a bare (unbezeled) text field's does: set with
   an entry-field kind's -tr-bordered: no. */
@property (nonatomic) BOOL bareFieldInset;
/* Applies CSS declarations (Trellis calls this when styles change). */
- (void)trellisApplyDeclarations:(NSDictionary<NSString *, NSString *> *)declarations;
/* CSS padding (since 0.13): the text is inset by it inside the view's
   frame. Trellis calls this when it lays the textarea out. */
- (void)tr_setTextPadding:(NSSize)padding;

/* Marks (since 0.13): a range of the text drawn on the pack's
   --tr-mark colour, as HTML's <mark> is (an agent's edit, a search
   hit). Marks move with the text as it's edited and survive restyling. */
- (void)tr_markRange:(NSRange)range TR_SWIFT_NAME(trellisMark(_:));
- (void)tr_clearMarks TR_SWIFT_NAME(trellisClearMarks());
@property (nonatomic, readonly) NSArray<NSValue *> *tr_markedRanges;

/* Rich composing (since 0.13.1): rich="yes". Bold, italic, underline,
   links, bulleted and numbered lists and quotes, drawn in the textarea's
   own font and colours (the pack's --tr-link and --tr-muted), so a
   message looks like the app around it. Pasting takes the plain text.
   Ctrl/Cmd-B, -I and -U toggle the styles. The toggles act on the
   selection, or on what's typed next when nothing is selected; lists and
   quotes act on whole paragraphs, and Return on an empty list item ends
   the list. A toolbar's buttons can send the tr_toggle…: actions to the
   textarea directly or through the first responder. */
@property (nonatomic, getter=isRich) BOOL rich;
- (IBAction)tr_toggleBold:(nullable id)sender;
- (IBAction)tr_toggleItalic:(nullable id)sender;
- (IBAction)tr_toggleUnderline:(nullable id)sender;
- (IBAction)tr_toggleBulletList:(nullable id)sender;
- (IBAction)tr_toggleNumberedList:(nullable id)sender;
- (IBAction)tr_toggleQuote:(nullable id)sender;
/* "bullet", "numbered", or nil for none, on the selected paragraphs. */
- (void)tr_setList:(nullable NSString *)kind;
/* Links the selection to url (nil removes the link there, or the whole
   link the insertion point is in). With nothing selected, inserts url
   as its own text. */
- (void)tr_setLink:(nullable NSString *)url;
/* The format at the selection, for a toolbar's toggled states: "bold",
   "italic", "underline", "quote" (NSNumber BOOLs), "list" ("bullet" or
   "numbered", absent for none) and "link" (the URL, absent for none).
   Posted with TRTextAreaFormatDidChangeNotification (object: the
   textarea) when the selection or the format changes. */
@property (nonatomic, readonly) NSDictionary<NSString *, id> *tr_formatState;
/* The text as HTML: p, br, b, i, u, a href, ul/ol/li and blockquote,
   nothing else (no styles, classes or fonts): the part of an email's
   text/html Trellis writes. -tr_setHTMLString: reads that subset (strong
   and em too; div and h1-h6 as paragraphs; other tags' text kept,
   script and style dropped) and replaces the text. */
- (NSString *)tr_HTMLString;
- (void)tr_setHTMLString:(NSString *)html;

/* Pasting a picture or files (since 0.13): see TRTextAreaPasteDelegate.
   -paste: calls this with the general pasteboard; YES when the delegate
   took it. */
- (BOOL)tr_offerPasteboard:(NSPasteboard *)pasteboard;
/* Whether -paste: has something to do with this pasteboard: text the
   textarea reads, or a picture or files its delegate is offered. */
- (BOOL)tr_canPasteFromPasteboard:(NSPasteboard *)pasteboard;
@end

/* A textarea's delegate (the owner, when it implements one of these or
   -textDidChange:) can take a pasted picture or files (since 0.13): a
   screenshot, an image copied from a browser, files copied in a file
   manager. When the pasteboard holds an image (anything NSImage reads)
   or files, Paste (Ctrl/Cmd-V, the Edit menu, the context menu) asks
   the delegate first, before the textarea pastes text; return YES when
   you took it, and the textarea pastes nothing, or NO to have it paste
   the pasteboard's text as usual. Paste is enabled for a pasteboard
   holding only a picture or files when the delegate implements this.
   Without it, a picture or files with no text are ignored, as before. */
@protocol TRTextAreaPasteDelegate <NSObject>
@optional
- (BOOL)textArea:(NSTextView *)textArea pastePasteboard:(NSPasteboard *)pasteboard;
@end

/* <rich-text> (since 0.13): an attributed string shown as text, not
   edited: selectable and copyable (Ctrl/Cmd-C, the context menu), its
   height its text's at the width layout gives it, as a label's is. The
   app makes the string (ObjcMarkdown, say) and sets attributedString, or
   binds it with bind=; Trellis adds no markup of its own. Runs with no
   font or colour take the element's CSS font-size, font-weight,
   font-style and color (the system font and the control text colour by
   default); runs that have them keep them. A click on a link
   (NSLinkAttributeName) sends action= to the owner, with clickedLink
   set; without action= the text view's delegate or the system opens it.
   It isn't a Tab stop: a click selects in it, as in a chat transcript. */
@interface TRRichText : TRTextView <TRSizeForWidth>
@property (nonatomic, copy, null_resettable) NSAttributedString *attributedString;
@property (nonatomic, weak, nullable) id target;
@property (nonatomic, nullable) SEL action;
@property (nonatomic, readonly, nullable) id clickedLink;   /* during the action */
- (void)trellisApplyDeclarations:(NSDictionary<NSString *, NSString *> *)declarations;
@end

TR_EXTERN NSString *const TRTextAreaFormatDidChangeNotification;

NS_ASSUME_NONNULL_END
