/* A pasted picture or files reach the app (headless; aimanager-next):
   a textarea's delegate implementing -textArea:pastePasteboard: is asked
   first when the pasteboard holds an image or files, and Paste is
   enabled for such a pasteboard; text still pastes as before, and a
   textarea whose owner doesn't take pictures behaves as it did. Uses
   private (uniquely named) pasteboards, never the general one. Prints
   TAPASTE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRTextArea.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface PasteOwner : NSObject <TRTextAreaPasteDelegate>
@property (nonatomic) BOOL takes;
@property (nonatomic) int calls;
@property (nonatomic, strong) NSPasteboard *last;
@end
@implementation PasteOwner
- (BOOL)textArea:(NSTextView *)textArea pastePasteboard:(NSPasteboard *)pasteboard
{
  self.calls++;
  self.last = pasteboard;
  return self.takes;
}
@end

@interface TextOnlyOwner : NSObject
@end
@implementation TextOnlyOwner
- (void)textDidChange:(NSNotification *)n { (void)n; }
@end

static NSPasteboard *Board(void) { return [NSPasteboard pasteboardWithUniqueName]; }

static NSTextView *Load(id owner)
{
  NSError *err = nil;
  TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: @"<column><textarea id=\"box\" no-outlet=\"yes\" rows=\"2\"/></column>"
                                                                            name: @"paste.trellis" error: NULL]
                                     owner: owner options: nil error: &err];
  if (root == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); exit(2); }
  [root setFrame: NSMakeRect(0, 0, 300, 120)];
  [root layoutTrellis];
  return (NSTextView *)[TRLoader viewWithIdentifier: @"box" inView: root];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSImage *img = [[NSImage alloc] initWithSize: NSMakeSize(8, 8)];
      [img lockFocus];
      [[NSColor redColor] set];
      NSRectFill(NSMakeRect(0, 0, 8, 8));
      [img unlockFocus];
      NSData *tiff = [img TIFFRepresentation];

      PasteOwner *owner = [PasteOwner new];
      owner.takes = YES;
      TRTextArea *ta = (TRTextArea *)Load(owner);
      Expect("the owner that takes pictures is the textarea's delegate", [ta delegate] == (id)owner);

      NSPasteboard *pic = Board();
      [pic declareTypes: @[ NSPasteboardTypeTIFF ] owner: nil];
      [pic setData: tiff forType: NSPasteboardTypeTIFF];
      Expect("Paste is enabled for a picture alone", [ta tr_canPasteFromPasteboard: pic]);
      Expect("a pasted picture goes to the delegate, which takes it", [ta tr_offerPasteboard: pic] && owner.calls == 1 && owner.last == pic);
      Expect("...and nothing is typed", [[ta string] length] == 0);

      NSPasteboard *files = Board();
#ifdef GNUSTEP
      [files declareTypes: @[ NSFilenamesPboardType ] owner: nil];
      [files setPropertyList: @[ @"/tmp/screenshot.png" ] forType: NSFilenamesPboardType];
#else
      [files clearContents];
      [files writeObjects: @[ [NSURL fileURLWithPath: @"/tmp/screenshot.png"] ]];
#endif
      Expect("copied files go to the delegate too", [ta tr_offerPasteboard: files] && owner.calls == 2);

      NSPasteboard *text = Board();
      [text declareTypes: @[ NSPasteboardTypeString ] owner: nil];
      [text setString: @"hello" forType: NSPasteboardTypeString];
      Expect("text alone isn't offered to the delegate", ![ta tr_offerPasteboard: text] && owner.calls == 2);
      Expect("...and Paste is enabled for it as before", [ta tr_canPasteFromPasteboard: text]);
      [ta readSelectionFromPasteboard: text];
      Expect("...and it pastes as text", [[ta string] isEqualToString: @"hello"]);

      owner.takes = NO;
      Expect("a delegate that declines leaves the paste to the textarea", ![ta tr_offerPasteboard: pic] && owner.calls == 3);

      [ta setEditable: NO];
      Expect("a read-only textarea offers nothing", ![ta tr_offerPasteboard: pic] && ![ta tr_canPasteFromPasteboard: pic] && owner.calls == 3);

      TextOnlyOwner *plain = [TextOnlyOwner new];
      TRTextArea *tb = (TRTextArea *)Load(plain);
      Expect("an owner without the method: a picture alone can't be pasted, as before",
             [tb delegate] == (id)plain && ![tb tr_canPasteFromPasteboard: pic] && ![tb tr_offerPasteboard: pic]);
    }
  printf(gFail ? "TAPASTE FAILED (%d)\n" : "TAPASTE OK\n", gFail);
  return gFail ? 1 : 0;
}
