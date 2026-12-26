// Minimal macOS AppKit + CAMetalLayer + Carafe FrameBuffers HUD Overlay Host (`host/orrery_macos.m`).
// Zero game logic, zero UI layout logic:
//   - Hands a real `CAMetalLayer` to `three.host_metal` (4x MSAA Apple Metal rendering).
//   - Renders pure-Sidra `carafe.paint.FrameBuffers` (`OP_QUAD`, `OP_TEXT`, `OP_LINE`) transparently
//     on top via CoreGraphics/CoreText (live `CALayer` + `--shot` Retina offscreen PNG composite).
//   - Forwards real-time keyDown/keyUp and mouse events to pure-Sidra `orrery.view.input`.
//
// Compile with: -target arm64-apple-macosx14.0 -fobjc-arc -O2 -mmacosx-version-min=14.0

#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreText/CoreText.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <math.h>

// Sidra exported runtime callbacks (from `examples/roguelike/src/native_main.sdr`, trailing `void *fv` env)
extern void orrery_native_init(void *metalLayer, double cssW, double cssH, double scale, void *fv);
extern void orrery_native_resize(double cssW, double cssH, double scale, void *fv);
extern void orrery_native_step(double dtSec, void *fv);
extern void orrery_native_key_down(const char *key, void *fv);
extern void orrery_native_key_up(const char *key, void *fv);
extern void orrery_native_pointer_move(double x, double y, void *fv);
extern void orrery_native_pointer_down(double x, double y, int32_t btn, void *fv);
extern void orrery_native_pointer_up(double x, double y, int32_t btn, void *fv);

// Retained copy of the latest Carafe `FrameBuffers` display list
static int32_t  *g_ops = NULL;
static int32_t   g_op_count = 0;
static float    *g_f32s = NULL;
static int32_t   g_f32_count = 0;
static int32_t  *g_i32s = NULL;
static int32_t   g_i32_count = 0;
static char    **g_strs = NULL;
static int32_t   g_str_count = 0;
static BOOL      g_hud_dirty = NO;

static void free_hud_buffers(void) {
    free(g_ops); g_ops = NULL; g_op_count = 0;
    free(g_f32s); g_f32s = NULL; g_f32_count = 0;
    free(g_i32s); g_i32s = NULL; g_i32_count = 0;
    if (g_strs) {
        for (int32_t i = 0; i < g_str_count; i++) free(g_strs[i]);
        free(g_strs);
        g_strs = NULL;
    }
    g_str_count = 0;
}

static CTFontRef make_ct_font(int32_t familyId, float sizePx, int32_t weight) {
    CGFloat sz = (sizePx > 4.0f) ? (CGFloat)sizePx : 12.0;
    CGFloat w = (weight >= 700) ? NSFontWeightBold : (weight >= 600) ? NSFontWeightSemibold : NSFontWeightRegular;
    NSFont *nsFont = nil;
    if (familyId == 1) {
        nsFont = [NSFont monospacedSystemFontOfSize:sz weight:w];
    } else {
        nsFont = [NSFont systemFontOfSize:sz weight:w];
    }
    return (__bridge_retained CTFontRef)nsFont;
}

float orrery_hud_measure_text(const char *text, int32_t familyId, float sizePx, int32_t weight) {
    if (!text || text[0] == '\0') return 0.0f;
    @autoreleasepool {
        NSString *s = [NSString stringWithUTF8String:text];
        if (!s) return (float)strlen(text) * sizePx * 0.56f;
        CTFontRef font = make_ct_font(familyId, sizePx, weight);
        NSDictionary *attrs = @{ (__bridge NSString *)kCTFontAttributeName: (__bridge id)font };
        NSAttributedString *as = [[NSAttributedString alloc] initWithString:s attributes:attrs];
        CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)as);
        double adv = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
        CFRelease(line);
        CFRelease(font);
        return (float)adv;
    }
}

void orrery_hud_present(
    const void *ops_arr, int32_t opCount,
    const void *f32s_arr, int32_t f32Count,
    const void *i32s_arr, int32_t i32Count,
    const void *strs_arr, int32_t strCount
) {
    free_hud_buffers();
    const int32_t *ops = ops_arr ? (const int32_t *)((const char *)ops_arr + 8) : NULL;
    const float *f32s = f32s_arr ? (const float *)((const char *)f32s_arr + 8) : NULL;
    const int32_t *i32s = i32s_arr ? (const int32_t *)((const char *)i32s_arr + 8) : NULL;
    const void * const *strs = strs_arr ? (const void * const *)((const char *)strs_arr + 8) : NULL;

    if (opCount > 0 && ops) {
        g_ops = (int32_t *)malloc((size_t)opCount * sizeof(int32_t));
        memcpy(g_ops, ops, (size_t)opCount * sizeof(int32_t));
        g_op_count = opCount;
    }
    if (f32Count > 0 && f32s) {
        g_f32s = (float *)malloc((size_t)f32Count * sizeof(float));
        memcpy(g_f32s, f32s, (size_t)f32Count * sizeof(float));
        g_f32_count = f32Count;
    }
    if (i32Count > 0 && i32s) {
        g_i32s = (int32_t *)malloc((size_t)i32Count * sizeof(int32_t));
        memcpy(g_i32s, i32s, (size_t)i32Count * sizeof(int32_t));
        g_i32_count = i32Count;
    }
    if (strCount > 0 && strs) {
        g_strs = (char **)calloc((size_t)strCount, sizeof(char *));
        for (int32_t i = 0; i < strCount; i++) {
            const void *sp = strs[i];
            if (sp) {
                int64_t slen = 0;
                memcpy(&slen, sp, 8);
                if (slen > 0 && slen < 1048576) {
                    char *buf = (char *)malloc((size_t)slen + 1);
                    memcpy(buf, (const char *)sp + 8, (size_t)slen);
                    buf[slen] = '\0';
                    g_strs[i] = buf;
                } else {
                    g_strs[i] = strdup("");
                }
            } else {
                g_strs[i] = strdup("");
            }
        }
        g_str_count = strCount;
    }
    g_hud_dirty = YES;
}

static void add_rounded_rect_path(CGContextRef ctx, CGRect r, CGFloat rad) {
    CGFloat maxR = fmin(r.size.width, r.size.height) * 0.5;
    CGFloat cr = fmin(fmax(0.0, rad), maxR);
    if (cr <= 0.25) {
        CGContextAddRect(ctx, r);
    } else {
        CGPathRef path = CGPathCreateWithRoundedRect(r, cr, cr, NULL);
        CGContextAddPath(ctx, path);
        CGPathRelease(path);
    }
}

/// Paint Carafe `FrameBuffers` onto a top-left-origin logical-point CoreGraphics context.
static void paint_carafe_hud_in_ctx(CGContextRef ctx, CGFloat viewW, CGFloat viewH) {
    if (g_op_count <= 0 || !g_ops) return;
    int32_t fi = 0;
    int32_t ii = 0;
    for (int32_t oi = 0; oi < g_op_count; oi++) {
        int32_t op = g_ops[oi];
        if (op == 1) {
            // OP_QUAD: 22 f32s
            if (fi + 22 > g_f32_count) break;
            float x = g_f32s[fi + 0], y = g_f32s[fi + 1], w = g_f32s[fi + 2], h = g_f32s[fi + 3];
            float r = g_f32s[fi + 4], g = g_f32s[fi + 5], b = g_f32s[fi + 6], a = g_f32s[fi + 7];
            float br = g_f32s[fi + 8], bg = g_f32s[fi + 9], bb = g_f32s[fi + 10], ba = g_f32s[fi + 11];
            float bTop = g_f32s[fi + 12], bRight = g_f32s[fi + 13], bBot = g_f32s[fi + 14], bLeft = g_f32s[fi + 15];
            float rad = g_f32s[fi + 16];
            float flags = g_f32s[fi + 17];
            float cx = g_f32s[fi + 18], cy = g_f32s[fi + 19], cw = g_f32s[fi + 20], ch = g_f32s[fi + 21];
            fi += 22;
            if (flags < -2.5f || w <= 0.0f || h <= 0.0f) continue;

            CGContextSaveGState(ctx);
            if (cw > 0.0f && ch > 0.0f) {
                CGContextClipToRect(ctx, CGRectMake(cx, cy, cw, ch));
            }
            CGRect rect = CGRectMake(x, y, w, h);
            if (a > 0.002f) {
                CGContextSetRGBFillColor(ctx, r, g, b, a);
                add_rounded_rect_path(ctx, rect, rad);
                CGContextFillPath(ctx);
            }
            float bw = fmaxf(fmaxf(bTop, bRight), fmaxf(bBot, bLeft));
            if (bw > 0.05f && ba > 0.002f) {
                CGContextSetRGBStrokeColor(ctx, br, bg, bb, ba);
                CGContextSetLineWidth(ctx, bw);
                CGRect inset = CGRectInset(rect, bw * 0.5, bw * 0.5);
                add_rounded_rect_path(ctx, inset, fmaxf(0.0f, rad - bw * 0.5f));
                CGContextStrokePath(ctx);
            }
            CGContextRestoreGState(ctx);
        } else if (op == 2) {
            // OP_TEXT: 12 f32s, 3 i32s
            if (fi + 12 > g_f32_count || ii + 3 > g_i32_count) break;
            float x = g_f32s[fi + 0], y = g_f32s[fi + 1], scale = g_f32s[fi + 2], sz = g_f32s[fi + 3];
            float r = g_f32s[fi + 4], g = g_f32s[fi + 5], b = g_f32s[fi + 6], a = g_f32s[fi + 7];
            float cx = g_f32s[fi + 8], cy = g_f32s[fi + 9], cw = g_f32s[fi + 10], ch = g_f32s[fi + 11];
            int32_t sIdx = g_i32s[ii + 0], fam = g_i32s[ii + 1], wt = g_i32s[ii + 2];
            fi += 12; ii += 3;
            if (sIdx < 0 || sIdx >= g_str_count || a <= 0.002f) continue;
            const char *txt = g_strs[sIdx];
            if (!txt || txt[0] == '\0') continue;

            @autoreleasepool {
                NSString *ns = [NSString stringWithUTF8String:txt];
                if (!ns) continue;
                CGContextSaveGState(ctx);
                if (cw > 0.0f && ch > 0.0f) {
                    CGContextClipToRect(ctx, CGRectMake(cx, cy, cw, ch));
                }
                float effSz = sz * (scale > 0.05f ? scale : 1.0f);
                CTFontRef font = make_ct_font(fam, effSz, wt);
                CGFloat asc = CTFontGetAscent(font);
                CGColorRef col = CGColorCreateSRGB(r, g, b, a);
                NSDictionary *attrs = @{
                    (__bridge NSString *)kCTFontAttributeName: (__bridge id)font,
                    (__bridge NSString *)kCTForegroundColorAttributeName: (__bridge id)col,
                };
                NSAttributedString *as = [[NSAttributedString alloc] initWithString:ns attributes:attrs];
                CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)as);
                // Flip text matrix back to upright since ctx is top-left-origin flipped
                CGContextSetTextMatrix(ctx, CGAffineTransformMakeScale(1.0, -1.0));
                CGContextSetTextPosition(ctx, x, y + asc + 1.0);
                CTLineDraw(line, ctx);
                CFRelease(line);
                CGColorRelease(col);
                CFRelease(font);
                CGContextRestoreGState(ctx);
            }
        } else if (op == 3) {
            // OP_LINE: 13 f32s
            if (fi + 13 > g_f32_count) break;
            float x1 = g_f32s[fi + 0], y1 = g_f32s[fi + 1], x2 = g_f32s[fi + 2], y2 = g_f32s[fi + 3];
            float thick = g_f32s[fi + 4];
            float r = g_f32s[fi + 5], g = g_f32s[fi + 6], b = g_f32s[fi + 7], a = g_f32s[fi + 8];
            fi += 13;
            CGContextSaveGState(ctx);
            CGContextSetRGBStrokeColor(ctx, r, g, b, a);
            CGContextSetLineWidth(ctx, fmaxf(0.5f, thick));
            CGContextMoveToPoint(ctx, x1, y1);
            CGContextAddLineToPoint(ctx, x2, y2);
            CGContextStrokePath(ctx);
            CGContextRestoreGState(ctx);
        } else if (op == 4) {
            fi += 14; ii += 1;
        } else if (op == 5) {
            ii += 4;
        } else if (op == 6) {
            fi += 20; ii += 6;
        } else if (op == 7) {
            fi += 13; ii += 2;
        }
    }
    (void)viewW; (void)viewH;
}

/// Composite a 4x MSAA Apple Metal P6 PPM image with the current Carafe `FrameBuffers` HUD into a PNG.
int32_t orrery_macos_composite_ppm_to_png(
    const char *ppmPath,
    double logicalW,
    double logicalH,
    const char *outPngPath
) {
    FILE *fp = fopen(ppmPath, "rb");
    if (!fp) return 0;
    char magic[8] = {0};
    int w = 0, h = 0, maxv = 0;
    if (fscanf(fp, "%7s %d %d %d", magic, &w, &h, &maxv) != 4 || strcmp(magic, "P6") != 0 || w <= 0 || h <= 0) {
        fclose(fp);
        return 0;
    }
    fgetc(fp); // single whitespace after header
    size_t rgbBytes = (size_t)w * (size_t)h * 3;
    uint8_t *rgb = (uint8_t *)malloc(rgbBytes);
    if (!rgb || fread(rgb, 1, rgbBytes, fp) != rgbBytes) {
        free(rgb);
        fclose(fp);
        return 0;
    }
    fclose(fp);

    uint8_t *rgba = (uint8_t *)malloc((size_t)w * (size_t)h * 4);
    for (size_t i = 0; i < (size_t)w * (size_t)h; i++) {
        rgba[i * 4 + 0] = rgb[i * 3 + 0];
        rgba[i * 4 + 1] = rgb[i * 3 + 1];
        rgba[i * 4 + 2] = rgb[i * 3 + 2];
        rgba[i * 4 + 3] = 255;
    }
    free(rgb);

    @autoreleasepool {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(
            rgba, (size_t)w, (size_t)h, 8, (size_t)w * 4, cs,
            kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big
        );
        if (!ctx) {
            CGColorSpaceRelease(cs);
            free(rgba);
            return 0;
        }
        // Flip to top-left origin scaled to logical HUD coordinates
        CGFloat sx = (logicalW > 1.0) ? ((CGFloat)w / (CGFloat)logicalW) : 1.0;
        CGFloat sy = (logicalH > 1.0) ? ((CGFloat)h / (CGFloat)logicalH) : 1.0;
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx, 0.0, (CGFloat)h);
        CGContextScaleCTM(ctx, sx, -sy);
        CGContextSetAllowsAntialiasing(ctx, true);
        CGContextSetShouldAntialias(ctx, true);
        CGContextSetShouldSmoothFonts(ctx, true);
        paint_carafe_hud_in_ctx(ctx, logicalW, logicalH);
        CGContextRestoreGState(ctx);

        CGImageRef img = CGBitmapContextCreateImage(ctx);
        NSURL *url = [NSURL fileURLWithPath:[NSString stringWithUTF8String:outPngPath]];
        CGImageDestinationRef dest = CGImageDestinationCreateWithURL(
            (__bridge CFURLRef)url, (__bridge CFStringRef)UTTypePNG.identifier, 1, NULL
        );
        int32_t ok = 0;
        if (dest && img) {
            CGImageDestinationAddImage(dest, img, NULL);
            ok = CGImageDestinationFinalize(dest) ? 1 : 0;
        }
        if (dest) CFRelease(dest);
        if (img) CGImageRelease(img);
        CGContextRelease(ctx);
        CGColorSpaceRelease(cs);
        free(rgba);
        return ok;
    }
}

// ============================================================================
// Interactive 60 FPS AppKit Window (CAMetalLayer + Transparent Carafe HUD Layer)
// ============================================================================

@interface OrreryHudOverlayView : NSView
@end

@implementation OrreryHudOverlayView
- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return NO; }
- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
    if (!ctx) return;
    CGContextClearRect(ctx, self.bounds);
    paint_carafe_hud_in_ctx(ctx, self.bounds.size.width, self.bounds.size.height);
}
@end

static const char *map_ns_key(NSEvent *ev) {
    unsigned short kc = ev.keyCode;
    if (kc == 49) return " ";
    if (kc == 36 || kc == 76) return "Enter";
    if (kc == 53) return "Escape";
    if (kc == 48) return "Tab";
    if (kc == 99) return "F3";
    if (kc == 123) return "ArrowLeft";
    if (kc == 124) return "ArrowRight";
    if (kc == 126) return "ArrowUp";
    if (kc == 125) return "ArrowDown";
    if (ev.charactersIgnoringModifiers.length > 0) {
        return ev.charactersIgnoringModifiers.UTF8String;
    }
    return "";
}

@interface OrreryHostView : NSView <NSWindowDelegate> {
    CAMetalLayer *_metalLayer;
    OrreryHudOverlayView *_hudView;
    NSTimer *_timer;
    CFTimeInterval _lastTs;
    CGFloat _lastW, _lastH, _lastScale;
}
- (instancetype)initWithFrame:(NSRect)frame scale:(CGFloat)scale;
- (CAMetalLayer *)metalLayer;
- (void)startLoop;
@end

@implementation OrreryHostView
- (instancetype)initWithFrame:(NSRect)frame scale:(CGFloat)scale {
    self = [super initWithFrame:frame];
    if (self) {
        _metalLayer = [CAMetalLayer layer];
        _metalLayer.contentsScale = scale;
        _metalLayer.drawableSize = CGSizeMake(frame.size.width * scale, frame.size.height * scale);
        self.wantsLayer = YES;
        self.layer = _metalLayer;

        _hudView = [[OrreryHudOverlayView alloc] initWithFrame:self.bounds];
        _hudView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [self addSubview:_hudView];

        _lastW = frame.size.width;
        _lastH = frame.size.height;
        _lastScale = scale;
        _lastTs = CACurrentMediaTime();
    }
    return self;
}
- (CAMetalLayer *)metalLayer { return _metalLayer; }
- (BOOL)acceptsFirstResponder { return YES; }
- (void)startLoop {
    _lastTs = CACurrentMediaTime();
    _timer = [NSTimer scheduledTimerWithTimeInterval:(1.0 / 60.0)
                                              target:self
                                            selector:@selector(onTick:)
                                            userInfo:nil
                                             repeats:YES];
}
- (void)onTick:(NSTimer *)t {
    (void)t;
    CFTimeInterval now = CACurrentMediaTime();
    double dt = now - _lastTs;
    _lastTs = now;
    if (dt <= 0.0 || dt > 0.1) dt = 1.0 / 60.0;

    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    CGFloat sc = self.window.backingScaleFactor > 0.5 ? self.window.backingScaleFactor : 1.0;
    if (w > 10.0 && h > 10.0 && (w != _lastW || h != _lastH || sc != _lastScale)) {
        _lastW = w; _lastH = h; _lastScale = sc;
        _metalLayer.contentsScale = sc;
        _metalLayer.drawableSize = CGSizeMake(w * sc, h * sc);
        orrery_native_resize((double)w, (double)h, (double)sc, NULL);
    }

    orrery_native_step(dt, NULL);
    if (g_hud_dirty) {
        g_hud_dirty = NO;
        [_hudView setNeedsDisplay:YES];
    }
}
- (void)windowWillClose:(NSNotification *)note {
    (void)note;
    [_timer invalidate];
    _timer = nil;
    [NSApp terminate:nil];
}
- (void)keyDown:(NSEvent *)ev {
    const char *k = map_ns_key(ev);
    if (k && k[0] != '\0') orrery_native_key_down(k, NULL);
}
- (void)keyUp:(NSEvent *)ev {
    const char *k = map_ns_key(ev);
    if (k && k[0] != '\0') orrery_native_key_up(k, NULL);
}
- (void)mouseMoved:(NSEvent *)ev {
    NSPoint p = [self convertPoint:ev.locationInWindow fromView:nil];
    orrery_native_pointer_move((double)p.x, (double)(self.bounds.size.height - p.y), NULL);
}
- (void)mouseDragged:(NSEvent *)ev { [self mouseMoved:ev]; }
- (void)mouseDown:(NSEvent *)ev {
    NSPoint p = [self convertPoint:ev.locationInWindow fromView:nil];
    orrery_native_pointer_down((double)p.x, (double)(self.bounds.size.height - p.y), 0, NULL);
}
- (void)mouseUp:(NSEvent *)ev {
    NSPoint p = [self convertPoint:ev.locationInWindow fromView:nil];
    orrery_native_pointer_up((double)p.x, (double)(self.bounds.size.height - p.y), 0, NULL);
}
- (void)rightMouseDown:(NSEvent *)ev {
    NSPoint p = [self convertPoint:ev.locationInWindow fromView:nil];
    orrery_native_pointer_down((double)p.x, (double)(self.bounds.size.height - p.y), 2, NULL);
}
- (void)rightMouseUp:(NSEvent *)ev {
    NSPoint p = [self convertPoint:ev.locationInWindow fromView:nil];
    orrery_native_pointer_up((double)p.x, (double)(self.bounds.size.height - p.y), 2, NULL);
}
@end

int32_t orrery_macos_run_window(const char *title, int32_t width, int32_t height) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        NSRect rect = NSMakeRect(120, 120, (CGFloat)width, (CGFloat)height);
        NSWindow *win = [[NSWindow alloc]
            initWithContentRect:rect
                      styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                 NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable)
                        backing:NSBackingStoreBuffered
                          defer:NO];
        [win setTitle:[NSString stringWithUTF8String:(title ? title : "Orrery")]];
        [win setAcceptsMouseMovedEvents:YES];

        CGFloat scale = win.backingScaleFactor > 0.5 ? win.backingScaleFactor : 1.0;
        OrreryHostView *view = [[OrreryHostView alloc] initWithFrame:NSMakeRect(0, 0, width, height) scale:scale];
        [win setDelegate:view];
        [win setContentView:view];
        [win makeFirstResponder:view];

        orrery_native_init((__bridge void *)[view metalLayer], (double)width, (double)height, (double)scale, NULL);

        [win makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];
        [view startLoop];
        [NSApp run];
    }
    return 1;
}
