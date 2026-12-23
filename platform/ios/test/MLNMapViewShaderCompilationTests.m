#import <MapLibre.h>
#import <XCTest/XCTest.h>

@interface MLNMapViewShaderCompilationTests : XCTestCase <MLNMapViewDelegate>
@property (nonatomic) UIWindow *window;
@property (nonatomic) XCTestExpectation *fullyRendered;
@property (nonatomic) NSCountedSet<NSNumber *> *started;
@property (nonatomic) NSCountedSet<NSNumber *> *finished;
@property (nonatomic) BOOL calledOffMainThread;
@end

@implementation MLNMapViewShaderCompilationTests

- (void)mapView:(MLNMapView *)mapView
    shaderWillCompile:(NSInteger)id
              backend:(NSInteger)backend
              defines:(NSString *)defines {
  [self.started addObject:@(id)];
}

- (void)mapView:(MLNMapView *)mapView
    shaderDidCompile:(NSInteger)id
             backend:(NSInteger)backend
             defines:(NSString *)defines {
  self.calledOffMainThread |= !NSThread.isMainThread;
  [self.finished addObject:@(id)];
}

- (void)mapView:(MLNMapView *)mapView
    shaderDidFailCompile:(NSInteger)id
                 backend:(NSInteger)backend
                 defines:(NSString *)defines {
  XCTFail(@"Shader %ld did not compile", (long)id);
}

- (void)mapViewDidFinishRenderingMap:(MLNMapView *)mapView fullyRendered:(BOOL)fullyRendered {
  if (fullyRendered) [self.fullyRendered fulfill];
}

- (void)testAFullyRenderedMapHasEveryShaderItAskedFor {
  self.started = [NSCountedSet set];
  self.finished = [NSCountedSet set];
  self.fullyRendered = [self expectationWithDescription:@"fully rendered"];
  self.fullyRendered.assertForOverFulfill = NO;

  NSString *style =
      @"{\"version\":8,\"sources\":{\"p\":{\"type\":\"geojson\",\"data\":{\"type\":\"Point\","
      @"\"coordinates\":[0,0]}}},\"layers\":[{\"id\":\"b\",\"type\":\"background\"},"
      @"{\"id\":\"c\",\"type\":\"circle\",\"source\":\"p\"}]}";
  MLNMapView *mapView = [[MLNMapView alloc] initWithFrame:UIScreen.mainScreen.bounds];
  mapView.delegate = self;
  mapView.styleJSON = style;
  self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
  [self.window addSubview:mapView];
  [self.window makeKeyAndVisible];

  [self waitForExpectations:@[ self.fullyRendered ] timeout:30];

  XCTAssertGreaterThan(self.started.count, 0u);
  XCTAssertEqualObjects(self.finished, self.started);
  XCTAssertFalse(self.calledOffMainThread);
}

@end
