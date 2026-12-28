// Verify the system Save as PDF destination with synthetic Chromium pages.
// A print operation may run only after both AppKit and PrintCore confirm that
// the sole destination is the exact file in the disposable test directory.
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <PDFKit/PDFKit.h>
#import <sys/stat.h>

static void check(BOOL condition, NSString *message) {
    if (!condition) {
        fprintf(stderr, "FAIL %s\n", message.UTF8String);
        exit(1);
    }
}

static void verifySave(NSPrintInfo *info, NSURL *target) {
    check([info.jobDisposition isEqual:NSPrintSaveJob], @"AppKit did not select Save");
    NSURL *url = info.dictionary[NSPrintJobSavingURL];
    check(url.isFileURL && [url.URLByStandardizingPath isEqual:target.URLByStandardizingPath],
          @"Unexpected AppKit destination");
    PMPrintSession session = info.PMPrintSession;
    PMPrintSettings settings = info.PMPrintSettings;
    PMDestinationType type = kPMDestinationInvalid;
    CFURLRef location = NULL;
    CFStringRef format = NULL;
    check(PMSessionGetDestinationType(session, settings, &type) == noErr && type == kPMDestinationFile,
          @"PrintCore is not in file-only mode");
    check(PMSessionCopyDestinationLocation(session, settings, &location) == noErr && location
          && [((__bridge NSURL *)location).URLByStandardizingPath isEqual:target.URLByStandardizingPath],
          @"PrintCore file URL mismatch");
    check(PMSessionCopyDestinationFormat(session, settings, &format) == noErr && format
          && CFEqual(format, kPMDocumentFormatPDF), @"PrintCore output is not PDF");
    CFRelease(location);
    CFRelease(format);
}

static NSPrintOperation *prepare(PDFDocument *doc, NSURL *target) {
    NSPDFInfo *pdf = [[NSPDFInfo alloc] init];
    pdf.URL = target;
    pdf.paperSize = NSMakeSize(420, 595);
    pdf.orientation = NSPaperOrientationPortrait;
    NSPrintInfo *info = [[NSPrintInfo alloc] init];
    [info takeSettingsFromPDFInfo:pdf];
    info.leftMargin = info.rightMargin = info.topMargin = info.bottomMargin = 0;
    NSPrintOperation *operation = [doc printOperationForPrintInfo:info scalingMode:kPDFPrintPageScaleNone autoRotate:NO];
    check(operation != nil, @"Could not construct document operation");
    operation.showsPrintPanel = NO;
    operation.showsProgressPanel = NO;
    operation.canSpawnSeparateThread = NO;
    return operation;
}

static void verifyPages(PDFDocument *document, NSUInteger pane) {
    check(document && !document.isEncrypted && document.pageCount == pane + 2, @"Unexpected PDF or page count");
    for (NSUInteger page = 0; page < document.pageCount; page++) {
        PDFPage *saved = [document pageAtIndex:page];
        NSRect bounds = [saved boundsForBox:kPDFDisplayBoxMediaBox];
        NSString *label = [NSString stringWithFormat:@"%@ sheet %ld", pane ? @"Right" : @"Left", (long)page + 1];
        NSPredicate *containsSheet = [NSPredicate predicateWithFormat:@"SELF CONTAINS 'sheet'"];
        NSArray *lines = [saved.string componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
        check(fabs(bounds.size.width - 420) < 3 && fabs(bounds.size.height - 595) < 3, @"Paper size changed");
        check([[lines filteredArrayUsingPredicate:containsSheet] isEqual:@[label]], @"Wrong or repeated page label");
    }
}

static NSArray<PDFDocument *> *documents(NSString *log) {
    NSString *text = [NSString stringWithContentsOfFile:log encoding:NSUTF8StringEncoding error:NULL];
    NSMutableArray<PDFDocument *> *docs = [NSMutableArray array];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSRange range = [line rangeOfString:@"Cra cdp Page.printToPDF → "];
        if (range.location == NSNotFound) continue;
        NSData *json = [[line substringFromIndex:NSMaxRange(range)] dataUsingEncoding:NSUTF8StringEncoding];
        NSDictionary *result = [NSJSONSerialization JSONObjectWithData:json options:0 error:NULL];
        NSData *data = [[NSData alloc] initWithBase64EncodedString:result[@"data"] options:0];
        PDFDocument *doc = [[PDFDocument alloc] initWithData:data];
        verifyPages(doc, docs.count);
        [docs addObject:doc];
    }
    check(docs.count == 2, @"Expected exactly two original browser PDFs");
    return docs;
}

static void verifyStable(NSURL *url, NSData *bytes) {
    struct stat before, after;
    check(lstat(url.fileSystemRepresentation, &before) == 0 && S_ISREG(before.st_mode), @"Missing output");
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.6]];
    check(lstat(url.fileSystemRepresentation, &after) == 0 && before.st_ino == after.st_ino
          && before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec
          && before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec
          && [bytes isEqual:[NSData dataWithContentsOfURL:url]], @"Output changed after completion");
    NSArray *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:url.URLByDeletingLastPathComponent.path error:NULL];
    check(names.count == 1 && [names.firstObject isEqual:url.lastPathComponent], @"Multiple or incorrect destinations");
}

int main(int argc, char **argv) {
    @autoreleasepool {
        check(argc == 2, @"Expected synthetic Chromium output log");
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        NSString *base = NSProcessInfo.processInfo.environment[@"PI_PRINT_FIXTURE"];
        check(base && [base.lastPathComponent hasPrefix:@"pi-file-only-"]
              && [base.stringByResolvingSymlinksInPath isEqual:NSHomeDirectory().stringByResolvingSymlinksInPath],
              @"Refusing a non-fixture destination");
        NSArray<PDFDocument *> *docs = documents(@(argv[1]));
        NSURL *folder = [NSURL fileURLWithPath:[base stringByAppendingPathComponent:@"output"] isDirectory:YES];
        NSFileManager *fm = NSFileManager.defaultManager;
        check(![fm fileExistsAtPath:folder.path] &&
              [fm createDirectoryAtURL:folder withIntermediateDirectories:NO attributes:nil error:NULL],
              @"Refusing an existing output directory");
        NSURL *url = [folder URLByAppendingPathComponent:@"Pi fixture.pdf"];
        for (NSUInteger pane = 0; pane < 2; ++pane) {
            NSPrintOperation *operation = prepare(docs[pane], url);
            verifySave(operation.printInfo, url);
            check([operation runOperation], @"Native file-only operation failed");
            check(NSApp.modalWindow == nil, @"Unexpected panel");
            NSData *out = [NSData dataWithContentsOfURL:url];
            verifyPages([[PDFDocument alloc] initWithData:out], pane);
            verifyStable(url, out);
            printf("PASS %s saved %ld ordered A5 pages, %lu bytes, stable single PDF destination\n",
                   pane ? "Right" : "Left", (long)pane + 2, (unsigned long)out.length);
        }
        puts("PASS native AppKit and PrintCore file-only destinations matched. Explicit replacement left one file.");
    }
}
