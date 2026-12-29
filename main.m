#import <Cocoa/Cocoa.h>
#import <ImageIO/ImageIO.h>
#import "quirc.h"
#import "control.h"

enum { Copy = 1, Save, Scan, Pin, Hide, Quit };

@interface Commands : NSObject
@property NSInteger action;
@end
@implementation Commands
- (void)choose:(NSMenuItem *)item { self.action = item.tag; }
@end

static NSInteger menu(BOOL manual) {
    Commands *commands = [Commands new];
    NSMenu *menu = [NSMenu new];
    NSArray *titles = @[@"截图并复制", @"截图保存到桌面", @"识别二维码并复制"];
    NSArray *keys = @[@"c", @"s", @"q"];
    for (int i = 0; i < 3; i++) {
        NSMenuItem *item = [menu addItemWithTitle:titles[i] action:@selector(choose:) keyEquivalent:keys[i]];
        item.keyEquivalentModifierMask = 0;
        item.target = commands;
        item.tag = i+1;
    }
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *cancel = [menu addItemWithTitle:@"取消" action:@selector(choose:) keyEquivalent:@"\033"];
    cancel.target = commands;
    if (manual) {
        NSMenuItem *hide = [menu addItemWithTitle:@"隐藏图标，切换到低内存模式" action:@selector(choose:) keyEquivalent:@""];
        hide.tag = Hide;
        hide.target = commands;
        NSMenuItem *quit = [menu addItemWithTitle:@"退出 AltSnapQR" action:@selector(choose:) keyEquivalent:@"q"];
        quit.tag = Quit;
        quit.target = commands;
    }
    [menu popUpMenuPositioningItem:nil atLocation:NSEvent.mouseLocation inView:nil];
    return commands.action;
}

static void message(NSString *title, NSString *body) {
    NSAlert *alert = [NSAlert new];
    alert.messageText = title;
    alert.informativeText = body;
    [alert runModal];
}

static NSString *decode(NSURL *file) {
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)file, NULL);
    if (!source) return nil;
    NSDictionary *opts = @{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
                           (id)kCGImageSourceThumbnailMaxPixelSize:@960};
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)opts);
    CFRelease(source);
    if (!image) return nil;
    int w = (int)CGImageGetWidth(image), h = (int)CGImageGetHeight(image);
    struct quirc *qr = quirc_new();
    NSString *text = nil;
    if (qr && !quirc_resize(qr, w, h)) {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceGray();
        CGContextRef ctx = CGBitmapContextCreate(quirc_begin(qr, NULL, NULL), w, h, 8, w, space, (CGBitmapInfo)kCGImageAlphaNone);
        CGColorSpaceRelease(space);
        if (ctx) {
            CGContextDrawImage(ctx, CGRectMake(0,0,w,h), image);
            CGContextRelease(ctx);
            quirc_end(qr);
            for (int i=0; i<quirc_count(qr) && !text.length; i++) {
                struct quirc_code code;
                struct quirc_data data;
                quirc_extract(qr,i,&code);
                if (quirc_decode(&code,&data)) {
                    quirc_flip(&code);
                    if (quirc_decode(&code,&data)) continue;
                }
                NSData *bytes = [NSData dataWithBytes:data.payload length:data.payload_len];
                text = [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding]
                    ?: [[NSString alloc] initWithData:bytes encoding:CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000)];
            }
        }
    }
    if (qr) quirc_destroy(qr);
    CGImageRelease(image);
    return text;
}

@interface SelectionWindow : NSWindow
@property NSPoint start;
@property NSRect selection;
@property(strong) NSBox *box;
@end
@implementation SelectionWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (void)sendEvent:(NSEvent *)event {
    switch (event.type) {
    case NSEventTypeLeftMouseDown:
        self.start = event.locationInWindow;
        break;
    case NSEventTypeLeftMouseDragged:
    case NSEventTypeLeftMouseUp: {
        NSPoint end = event.locationInWindow, start = self.start;
        NSRect rect = NSIntegralRect(NSMakeRect(MIN(start.x,end.x), MIN(start.y,end.y),
            fabs(end.x-start.x), fabs(end.y-start.y)));
        self.box.frame = rect;
        if (event.type == NSEventTypeLeftMouseUp) {
            self.selection = [self convertRectToScreen:rect];
            [NSApp stopModal];
        }
        break;
    }
    case NSEventTypeRightMouseDown:
        [NSApp stopModal];
        break;
    case NSEventTypeKeyDown:
        if (event.keyCode == kVK_Escape) [NSApp stopModal];
        break;
    default:
        [super sendEvent:event];
    }
}
@end

static NSRect selectRegion(void) {
    NSRect desktop = NSScreen.screens.firstObject.frame;
    for (NSScreen *screen in NSScreen.screens) desktop = NSUnionRect(desktop, screen.frame);
    SelectionWindow *overlay = [[SelectionWindow alloc] initWithContentRect:desktop
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    overlay.level = NSScreenSaverWindowLevel;
    overlay.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
    overlay.opaque = NO;
    overlay.backgroundColor = [NSColor colorWithWhite:0 alpha:0.12];
    overlay.animationBehavior = NSWindowAnimationBehaviorNone;
    NSBox *box = [NSBox new];
    box.boxType = NSBoxCustom;
    box.borderColor = NSColor.systemTealColor;
    box.borderWidth = 2;
    box.fillColor = [NSColor colorWithWhite:1 alpha:0.12];
    overlay.box = box;
    [overlay.contentView addSubview:box];
    [NSApp activateIgnoringOtherApps:YES];
    [NSCursor.crosshairCursor push];
    [NSApp runModalForWindow:overlay];
    [NSCursor pop];
    [overlay orderOut:nil];
    return overlay.selection;
}

static void copyPNG(NSData *png) {
    NSPasteboard *board = NSPasteboard.generalPasteboard;
    if (png) [board clearContents];
    if (!png || ![board setData:png forType:NSPasteboardTypePNG])
        message(@"复制失败", @"仍可查看贴图。");
}

@interface PinView : NSView
@property(strong) NSImage *image;
@property(strong) NSMutableArray<NSValue *> *marks;
@property NSPoint anchor;
@property NSRect preview;
@property BOOL drawing;
@end

@implementation PinView
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }

- (void)drawRect:(NSRect)dirty {
    [self.image drawInRect:self.bounds];
    [[NSColor colorWithSRGBRed:1 green:0.16 blue:0.16 alpha:1] setStroke];
    NSBezierPath *path = [NSBezierPath bezierPath];
    path.lineWidth = 3;
    for (NSValue *value in self.marks)
        [path appendBezierPathWithRect:NSInsetRect(value.rectValue, 1.5, 1.5)];
    if (!NSIsEmptyRect(self.preview))
        [path appendBezierPathWithRect:NSInsetRect(self.preview, 1.5, 1.5)];
    [path stroke];
}

// 以截图原始像素导出，避免 Retina 贴图在普通屏上丢失分辨率。
- (NSData *)markedPNG {
    NSImageRep *source = self.image.representations.firstObject;
    NSBitmapImageRep *out = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:source.pixelsWide pixelsHigh:source.pixelsHigh bitsPerSample:8 samplesPerPixel:4
        hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    if (!out) return nil;
    out.size = self.bounds.size;
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:out];
    [self drawRect:self.bounds];
    [NSGraphicsContext restoreGraphicsState];
    return [out representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}

- (void)mouseDown:(NSEvent *)event {
    if (!(event.modifierFlags & NSEventModifierFlagShift)) {
        [self.window performWindowDragWithEvent:event];
        return;
    }
    self.drawing = YES;
    self.anchor = [self convertPoint:event.locationInWindow fromView:nil];
}

- (void)mouseDragged:(NSEvent *)event {
    if (!self.drawing) return;
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil], a = self.anchor;
    NSRect r = NSIntersectionRect(self.bounds, NSIntegralRect(NSMakeRect(
        MIN(a.x,p.x), MIN(a.y,p.y), fabs(a.x-p.x), fabs(a.y-p.y))));
    self.preview = r.size.width >= 5 && r.size.height >= 5 ? r : NSZeroRect;
    self.needsDisplay = YES;
}

- (void)mouseUp:(NSEvent *)event {
    if (!self.drawing) return;
    [self mouseDragged:event];
    self.drawing = NO;
    if (NSIsEmptyRect(self.preview)) return;
    [self.marks addObject:[NSValue valueWithRect:self.preview]];
    self.preview = NSZeroRect;
    copyPNG([self markedPNG]);
}

- (void)rightMouseDown:(NSEvent *)event {
    if (!self.marks.count || self.drawing) return;
    [self.marks removeLastObject];
    self.needsDisplay = YES;
    copyPNG([self markedPNG]);
}
@end

static NSPanel *pinImage(NSImage *image, NSRect rect) {
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:rect
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    panel.releasedWhenClosed = NO;
    panel.level = NSFloatingWindowLevel;
    panel.hidesOnDeactivate = NO;
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
    panel.animationBehavior = NSWindowAnimationBehaviorNone;
    PinView *view = [[PinView alloc] initWithFrame:NSMakeRect(0,0,rect.size.width,rect.size.height)];
    view.image = image;
    view.marks = [NSMutableArray array];
    view.toolTip = @"Shift + 拖动标红框 · 右键撤销 · 拖动移动 · Esc 关闭";
    panel.contentView = view;
    [panel orderFrontRegardless];
    return panel;
}

static NSImage *capture(NSInteger action, NSRect rect) {
    NSFileManager *fs = NSFileManager.defaultManager;
    NSURL *file = nil;
    if (action == Save) {
        NSURL *desktop = [fs URLsForDirectory:NSDesktopDirectory inDomains:NSUserDomainMask].firstObject;
        NSDateFormatter *fmt = [NSDateFormatter new];
        fmt.dateFormat = @"yyyyMMdd_HHmmss_SSS";
        NSString *name = [NSString stringWithFormat:@"截图_%@.png", [fmt stringFromDate:NSDate.date]];
        file = [desktop URLByAppendingPathComponent:name];
    } else if (action == Scan || action == Pin) {
        file = [fs.temporaryDirectory URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingString:@".png"]];
    }
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/sbin/screencapture"];
    task.arguments = file ? @[@"-isxd", file.path] : @[@"-isxcd"];
    if (action == Pin) {
        // AppKit 以主屏左下角为原点，screencapture 以左上角为原点。
        NSString *region = [NSString stringWithFormat:@"-R%.0f,%.0f,%.0f,%.0f",
            NSMinX(rect), NSMaxY(NSScreen.screens.firstObject.frame)-NSMaxY(rect),
            NSWidth(rect), NSHeight(rect)];
        task.arguments = @[@"-xd", region, file.path];
    }
    NSError *error = nil;
    if (![task launchAndReturnError:&error]) {
        message(@"无法启动截图", error.localizedDescription);
        return nil;
    }
    [task waitUntilExit];
    if (!file || action == Save) return nil;
    if (action == Pin) {
        NSData *png = [NSData dataWithContentsOfURL:file];
        [fs removeItemAtURL:file error:nil];
        NSImage *image = [[NSImage alloc] initWithData:png];
        if (!image) {
            message(@"截图失败", @"请在系统设置的隐私与安全性中允许 AltSnapQR 录制屏幕。");
            return nil;
        }
        copyPNG(png);
        return image;
    }
    if (![fs fileExistsAtPath:file.path]) return nil;
    NSString *text = decode(file);
    [fs removeItemAtURL:file error:nil];
    if (!text.length) {
        message(@"未识别到二维码", @"请框住完整的二维码，并留少量白边。");
        return nil;
    }
    NSPasteboard *board = NSPasteboard.generalPasteboard;
    [board clearContents];
    BOOL copied = [board setString:text forType:NSPasteboardTypeString];
    message(copied ? @"二维码已复制 · ⌘V 粘贴" : @"复制失败", text);
    return nil;
}

static NSString *lockPath(void) {
    return [NSTemporaryDirectory() stringByAppendingPathComponent:@"io.github.fenyh.AltSnapQR.lock"];
}

@interface MenuBar : NSObject <NSApplicationDelegate> {
    EventHotKeyRef _pinKey, _escapeKey;
}
@property(nonatomic, strong) NSPanel *panel;
@property(nonatomic) BOOL temporary;
- (void)pin;
- (void)dismissPin;
@property(nonatomic, strong) NSStatusItem *item;
@property(nonatomic) BOOL busy;
@end

static OSStatus hotKey(EventHandlerCallRef next, EventRef event, void *context) {
    EventHotKeyID key;
    OSStatus status = GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID,
                                       NULL, sizeof key, NULL, &key);
    if (status || key.signature != 'ASQR') return eventNotHandledErr;
    MenuBar *bar = (__bridge MenuBar *)context;
    if (!bar.busy) [bar performSelector:key.id == 1 ? @selector(pin) : @selector(dismissPin)
                             withObject:nil afterDelay:0];
    return noErr;
}

@implementation MenuBar
- (void)dismissPin {
    [self releaseEscape];
    [self.panel close];
    self.panel = nil;
    if (self.temporary) [NSApp terminate:nil];
}

- (void)releaseEscape {
    if (_escapeKey) UnregisterEventHotKey(_escapeKey);
    _escapeKey = NULL;
}

- (void)restoreEscape {
    if (self.panel && RegisterEventHotKey(kVK_Escape, 0, (EventHotKeyID){'ASQR',2},
            GetApplicationEventTarget(), 0, &_escapeKey) != noErr) {
        message(@"无法注册 Esc", @"请检查其他应用的快捷键占用。");
        [self dismissPin];
    }
}

- (void)pin {
    if (self.busy) return;
    self.busy = YES;
    [self releaseEscape];
    [self.panel orderOut:nil];
    NSRect rect = selectRegion();
    if (!NSIsEmptyRect(rect)) {
        NSImage *image = capture(Pin, rect);
        if (image) {
            [self.panel close];
            self.panel = pinImage(image, rect);
        }
    }
    [self.panel orderFrontRegardless];
    [NSApp deactivate];
    [self restoreEscape];
    self.busy = NO;
    if (!self.panel && self.temporary) [NSApp terminate:nil];
}
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    EventTypeSpec hot = {kEventClassKeyboard, kEventHotKeyPressed};
    InstallApplicationEventHandler(hotKey, 1, &hot, (__bridge void *)self, NULL);
    if (registerPin(&_pinKey) != noErr) message(@"无法注册 ⌥A", @"请检查其他应用的快捷键占用。");
    [NSTimer scheduledTimerWithTimeInterval:0.025 target:self selector:@selector(checkKeys:) userInfo:nil repeats:YES];
    if (self.temporary) {
        [self performSelector:@selector(pin) withObject:nil afterDelay:0];
        return;
    }
    unlink(lockPath().fileSystemRepresentation);
    self.item = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    NSStatusBarButton *button = self.item.button;
    button.image = [NSImage imageWithSystemSymbolName:@"qrcode.viewfinder" accessibilityDescription:@"AltSnapQR"];
    button.toolTip = @"AltSnapQR · ⌥A 截图贴图 · 双击 Ctrl 打开菜单，右键管理";
    button.target = self;
    button.action = @selector(clicked:);
    [button sendActionOn:NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp];
}

- (void)showMenu:(BOOL)manage {
    if (self.busy) return;
    self.busy = YES;
    [self releaseEscape];
    [NSApp activateIgnoringOtherApps:YES];
    NSInteger action = menu(manage);
    if (action == Quit) {
        [NSApp terminate:nil];
    } else if (action == Hide) {
        if (_pinKey) UnregisterEventHotKey(_pinKey);
        NSBundle *app = NSBundle.mainBundle;
        NSTask *watch = [NSTask new];
        watch.executableURL = [app URLForAuxiliaryExecutable:@"AltSnapQR-watch"];
        watch.arguments = @[lockPath(), app.executablePath];
        NSError *error = nil;
        if ([watch launchAndReturnError:&error]) [NSApp terminate:nil];
        else { registerPin(&_pinKey); message(@"无法启动快捷键", error.localizedDescription); }
    } else if (action) {
        capture(action, NSZeroRect);
    }
    [NSApp deactivate];
    [self restoreEscape];
    self.busy = NO;
}

- (void)clicked:(id)sender {
    [self showMenu:NSApp.currentEvent.type == NSEventTypeRightMouseUp];
}

- (void)checkKeys:(NSTimer *)timer {
    if (!self.busy && controlPressedTwice()) [self showMenu:NO];
}
@end

int main(int argc, const char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        if (argc > 1 && !strcmp(argv[1], "--menu")) {
            [NSApp finishLaunching];
            [NSApp activateIgnoringOtherApps:YES];
            NSInteger action = menu(NO);
            if (action) capture(action, NSZeroRect);
            return 0;
        }
        __attribute__((objc_precise_lifetime)) MenuBar *bar = [MenuBar new];
        bar.temporary = argc > 1 && !strcmp(argv[1], "--pin");
        NSApp.delegate = bar;
        [NSApp run];
        NSApp.delegate = nil;
    }
    return 0;
}
