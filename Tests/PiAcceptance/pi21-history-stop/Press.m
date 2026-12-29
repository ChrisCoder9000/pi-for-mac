// Press only the native buttons of our own Pi child on the test display.
// No global event taps, pointer motion, screen recording or permission prompts.
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <libproc.h>
#import <unistd.h>

static id attr(AXUIElementRef element, CFStringRef key) {
    CFTypeRef value = NULL;
    if (AXUIElementCopyAttributeValue(element, key, &value) != kAXErrorSuccess) return nil;
    return CFBridgingRelease(value);
}

static CGRect frame(AXUIElementRef element) {
    CGPoint origin;
    CGSize size;
    id point = attr(element, kAXPositionAttribute);
    id dimensions = attr(element, kAXSizeAttribute);
    if (!point || !dimensions ||
        !AXValueGetValue((__bridge AXValueRef)point, kAXValueCGPointType, &origin) ||
        !AXValueGetValue((__bridge AXValueRef)dimensions, kAXValueCGSizeType, &size)) return CGRectNull;
    return (CGRect){origin, size};
}

static CGRect testDisplay(void) {
    CGRect result = CGRectNull;
    for (NSScreen *screen in NSScreen.screens) {
        if (![screen.localizedName isEqualToString:@"Cra Test Display"]) continue;
        CGDirectDisplayID display = [screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
        if (!CGRectIsNull(result) || display == CGMainDisplayID() || CGDisplayIsInMirrorSet(display)) return CGRectNull;
        result = CGDisplayBounds(display);
    }
    if (CGRectIntersectsRect(result, CGDisplayBounds(CGMainDisplayID()))) return CGRectNull;
    return result;
}

static void collect(AXUIElementRef element, NSMutableArray *elements, int depth) {
    if (depth > 24 || elements.count > 500 || [elements containsObject:(__bridge id)element]) return;
    [elements addObject:(__bridge id)element];
    for (id child in attr(element, kAXChildrenAttribute)) collect((__bridge AXUIElementRef)child, elements, depth + 1);
    if (depth == 0) {
        for (id sheet in attr(element, CFSTR("AXSheets"))) collect((__bridge AXUIElementRef)sheet, elements, depth + 1);
    }
}

// Return 1 while the target UI is not ready and 2 for an unsafe environment.
static int perform(pid_t pid, NSString *mode, NSString *executable) {
    CGRect screen = testDisplay();
    if (CGRectIsNull(screen) || !AXIsProcessTrusted()) return 2;
    if ([mode isEqualToString:@"preflight"]) return 0;
    struct proc_bsdinfo info = {};
    if (proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, sizeof(info)) != sizeof(info)
        || info.pbi_ppid != getppid()) return 2;
    NSRunningApplication *app = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
    if (![app.executableURL.path isEqualToString:executable] || ![app.bundleIdentifier isEqualToString:@"local.pi.desktop"]) return 2;
    AXUIElementRef owner = AXUIElementCreateApplication(pid);
    AXUIElementSetMessagingTimeout(owner, 1.0);
    NSArray *windows = attr(owner, kAXWindowsAttribute);
    CFRelease(owner);
    BOOL opening = [mode isEqualToString:@"open"], waiting = [mode isEqualToString:@"pending"];
    BOOL dismissed = [mode isEqualToString:@"dismissed"];
    NSString *button = (opening || waiting || dismissed) ? @"Stop…" : ([mode isEqualToString:@"cancel"] ? @"Cancel" : @"Stop Import");
    NSMutableArray *elements = [NSMutableArray array];
    BOOL onImport = NO, foundPanel = NO;
    NSMutableArray<NSString *> *sizes = [NSMutableArray array];
    for (id object in windows) {
        AXUIElementRef window = (__bridge AXUIElementRef)object;
        CGRect rect = frame(window);
        BOOL panelSize = fabs(rect.size.width - 928) <= 2 && fabs(rect.size.height - 544) <= 2;
        if (panelSize) foundPanel = YES;
        if (!CGRectContainsRect(screen, rect)) continue;
        [sizes addObject:[NSString stringWithFormat:@"%.1fx%.1f", rect.size.width, rect.size.height]];
        if (panelSize) {
            onImport = YES;
            collect(window, elements, 0);
        } else if (!opening && !waiting && rect.size.width <= 650 && rect.size.height <= 500) {
            collect(window, elements, 0);
        }
    }
    if (!onImport) {
        fprintf(stderr, "Import panel %s. Test app windows on the isolated display: %lu of %lu (%s).\n",
                foundPanel ? "outside the test display" : "not exposed at 928 x 544",
                (unsigned long)sizes.count, (unsigned long)windows.count,
                [sizes componentsJoinedByString:@", "].UTF8String);
        return 1;
    }
    BOOL row = NO, question = NO, explanation = NO;
    AXUIElementRef match = NULL;
    for (id object in elements) {
        AXUIElementRef element = (__bridge AXUIElementRef)object;
        NSString *role = attr(element, kAXRoleAttribute);
        for (id label in @[attr(element, kAXTitleAttribute) ?: @"", attr(element, kAXDescriptionAttribute) ?: @"",
                           attr(element, kAXValueAttribute) ?: @""]) {
            if (![label isKindOfClass:NSString.class]) continue;
            if ([label containsString:(waiting ? @"Default · Queued history" : @"Default · Waiting for Chromium")]) row = YES;
            if ([label containsString:@"Stop this history import?"]) question = YES;
            if ([label containsString:@"remaining pages for Default"] && [label containsString:@"Chromium may finish"]) explanation = YES;
            if (![role isEqualToString:@"AXButton"] || ![label isEqualToString:button]) continue;
            if (match && !CFEqual(match, element)) return 1;
            match = element;
        }
    }
    BOOL ready = dismissed ? (!question && !explanation) : ((opening || waiting) ? row : (question && explanation));
    if (!ready || !match || ![attr(match, kAXEnabledAttribute) boolValue]) {
        fprintf(stderr, "waiting for %s: nodes=%lu row=%d question=%d detail=%d button=%d\n",
                mode.UTF8String, (unsigned long)elements.count, row, question, explanation, match != NULL);
        return 1;
    }
    pid_t target = 0;
    if (AXUIElementGetPid(match, &target) != kAXErrorSuccess || target != pid ||
        !CGRectEqualToRect(screen, testDisplay())) return 2;
    // During sheet presentation AX can publish a button before its frame.
    // Wait for that frame to be fully inside the isolated display.
    CGRect bounds = frame(match);
    if (CGRectIsEmpty(bounds) || !CGRectContainsRect(screen, bounds)) {
        fprintf(stderr, "waiting for %s button inside test screen, bounds %s\n",
                mode.UTF8String, NSStringFromRect(bounds).UTF8String);
        return 1;
    }
    if (dismissed) return 0;
    CFArrayRef names = NULL;
    AXError result = AXUIElementCopyActionNames(match, &names);
    NSArray *actions = CFBridgingRelease(names);
    if (result != kAXErrorSuccess || ![actions containsObject:(__bridge NSString *)kAXPressAction]) {
        fprintf(stderr, "waiting for AXPress in %s, actions %s\n", mode.UTF8String, actions.description.UTF8String);
        return 1;
    }
    AXError error = AXUIElementPerformAction(match, kAXPressAction);
    // AppKit can invalidate a native alert's AX attributes during synchronous
    // dismissal. Only the caller's independent check of the effect can pass it.
    if (!opening && !waiting && error == kAXErrorAttributeUnsupported) {
        fprintf(stderr, "AX returned %d for %s. Verify sheet dismissal and queue state.\n", error, mode.UTF8String);
        return 3;
    }
    if (error != kAXErrorSuccess) {
        fprintf(stderr, "AX press failed with code %d\n", error);
        return 2;
    }
    return 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 4 || ![NSProcessInfo.processInfo.environment[@"CRA_TEST_SCREEN"] isEqualToString:@"Cra Test Display"]) return 2;
        return perform(atoi(argv[1]), @(argv[2]), @(argv[3]));
    }
}
