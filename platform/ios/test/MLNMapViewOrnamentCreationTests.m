#import <MapLibre.h>
#import <XCTest/XCTest.h>

#import "MLNScaleBar.h"

@interface MLNMapViewOrnamentCreationTests : XCTestCase
@property (nonatomic) MLNMapView *mapView;
@end

@implementation MLNMapViewOrnamentCreationTests

- (void)setUp {
  [super setUp];
  NSURL *styleURL = [[NSBundle bundleForClass:[self class]] URLForResource:@"one-liner"
                                                             withExtension:@"json"];
  self.mapView = [[MLNMapView alloc] initWithFrame:UIScreen.mainScreen.bounds styleURL:styleURL];
}

- (void)tearDown {
  self.mapView = nil;
  [super tearDown];
}

- (NSUInteger)countOf:(Class)ornament {
  return [self.mapView.subviews
             filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(UIView *view, id _) {
               return [view isMemberOfClass:ornament];
             }]]
      .count;
}

- (NSUInteger)ornamentCount {
  return [self countOf:UIImageView.class] + [self countOf:UIButton.class] +
         [self countOf:MLNCompassButton.class] + [self countOf:MLNScaleBar.class];
}

- (void)testHiddenOrnamentsAreNeverCreated {
  self.mapView.showsLogoView = NO;
  self.mapView.showsAttributionButton = NO;
  self.mapView.showsCompassView = NO;
  self.mapView.logoViewMargins = CGPointMake(20, 20);
  [self.mapView setNeedsLayout];
  [self.mapView layoutIfNeeded];
  [self.mapView setDirection:45 animated:NO];

  XCTAssertEqual([self ornamentCount], 0u);
}

- (void)testShownOrnamentsAreCreatedOnTheFirstLayout {
  XCTAssertEqual([self ornamentCount], 0u);

  [self.mapView setNeedsLayout];
  [self.mapView layoutIfNeeded];

  XCTAssertEqual([self countOf:UIImageView.class], 1u);
  XCTAssertEqual([self countOf:UIButton.class], 1u);
  XCTAssertEqual([self countOf:MLNCompassButton.class], 1u);
  XCTAssertEqual([self countOf:MLNScaleBar.class], 0u, @"The scale bar is hidden by default.");
}

- (void)testAnOrnamentShownLaterIsCreatedAndPlaced {
  self.mapView.showsLogoView = NO;
  self.mapView.logoViewMargins = CGPointMake(20, 20);
  [self.mapView layoutIfNeeded];
  XCTAssertEqual([self countOf:UIImageView.class], 0u);

  self.mapView.showsLogoView = YES;
  self.mapView.showsScale = YES;
  [self.mapView setNeedsLayout];
  [self.mapView layoutIfNeeded];

  XCTAssertFalse(self.mapView.logoView.hidden);
  XCTAssertEqualWithAccuracy(CGRectGetMinX(self.mapView.logoView.frame), 20, 0.01);
  XCTAssertFalse(self.mapView.scaleBar.hidden);
}

- (void)testOrnamentsStayUnderAViewTheAppAddedBeforeTheFirstLayout {
  UIView *own = [[UIView alloc] init];
  [self.mapView addSubview:own];
  [self.mapView setNeedsLayout];
  [self.mapView layoutIfNeeded];
  self.mapView.showsScale = YES;

  XCTAssertEqual([self ornamentCount], 4u);
  XCTAssertEqual(self.mapView.subviews.lastObject, own);
}

- (void)testACompassCreatedOnATurnedMapShowsItsDirection {
  self.mapView.showsCompassView = NO;
  self.mapView.zoomLevel = 15;
  [self.mapView setDirection:45 animated:NO];
  [self.mapView layoutIfNeeded];
  XCTAssertEqual([self countOf:MLNCompassButton.class], 0u);

  self.mapView.showsCompassView = YES;

  XCTAssertFalse(self.mapView.compassView.hidden);
  XCTAssertFalse(CGAffineTransformIsIdentity(self.mapView.compassView.transform));
  XCTAssertGreaterThan(CGRectGetWidth(self.mapView.compassView.bounds), 0);
}

- (void)testAHiddenOrnamentReadByTheAppStaysHidden {
  self.mapView.showsCompassView = NO;

  XCTAssertNotNil(self.mapView.compassView);
  XCTAssertTrue(self.mapView.compassView.hidden);
}

@end
