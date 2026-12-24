
@implementation PiCardDrag
// Deliberately omit other drag state. An unexpected access fails the test.
@dynamic draggingDestinationWindow, draggingSourceOperationMask, draggedImageLocation, draggedImage;
@dynamic draggingSource, draggingSequenceNumber, draggingFormation, animatesToDestination;
@dynamic numberOfValidItemsForDrop, springLoadingHighlight;
- (NSPoint)draggingLocation { return NSMakePoint(100, 160); }
- (NSPasteboard *)draggingPasteboard { return self.board; }
@end
