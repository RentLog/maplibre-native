#import <MapLibre.h>
#import <Metal/Metal.h>
#import <XCTest/XCTest.h>
#import <objc/runtime.h>

/// How long the test holds back each compile, as a cold shader cache does.
static const NSTimeInterval CompileDelay = 0.3;

static NSInteger compilesOnMainThread;
static NSInteger pendingCompiles;
static NSInteger delayedCompiles;
static NSInteger delayedPipelines;
/// How many of the clipping mask's compiles, and of the next pipelines, fail as an interrupted one
/// does.
static NSInteger compilesToFail;
static NSInteger pipelinesToFail;
/// Set while the engine's own asynchronous call is passed on, in which a driver may use its
/// synchronous one.
static BOOL passingOn;

/// Replaces a method of the Metal device's class; the returned block puts the original back.
static dispatch_block_t Replace(SEL selector, id (^replacement)(IMP original)) {
  Class device = object_getClass(MTLCreateSystemDefaultDevice());
  Method method = class_getInstanceMethod(device, selector);
  IMP original = method_getImplementation(method);
  method_setImplementation(method, imp_implementationWithBlock(replacement(original)));
  return ^{
    method_setImplementation(method, original);
  };
}

static void Delay(NSTimeInterval seconds, dispatch_block_t completion) {
  delayedCompiles++;
  pendingCompiles++;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)),
                 dispatch_get_main_queue(), ^{
                   pendingCompiles--;
                   completion();
                 });
}

static NSError *Interrupted(void) {
  return [NSError errorWithDomain:MTLLibraryErrorDomain code:MTLLibraryErrorInternal userInfo:nil];
}

@interface MLNMapViewShaderCompilationTests : XCTestCase <MLNMapViewDelegate>
@property (nonatomic) UIWindow *window;
@property (nonatomic) XCTestExpectation *fullyRendered;
@property (nonatomic) NSInteger pendingWhenFullyRendered;
@property (nonatomic) XCTestExpectation *imageDrawn;
@property (nonatomic) NSInteger pipelinesBeforeImage;
@property (nonatomic) NSInteger pendingWhenImageDrawn;
@property (nonatomic) NSCountedSet<NSNumber *> *started;
@property (nonatomic) NSCountedSet<NSNumber *> *finished;
@property (nonatomic) NSMutableArray<dispatch_block_t> *restore;
@end

@implementation MLNMapViewShaderCompilationTests

- (void)setUp {
  [super setUp];
  compilesOnMainThread = pendingCompiles = delayedCompiles = delayedPipelines = 0;
  compilesToFail = pipelinesToFail = 0;
  passingOn = NO;
  self.started = [NSCountedSet set];
  self.finished = [NSCountedSet set];
  self.restore = [NSMutableArray array];

  SEL library = @selector(newLibraryWithSource:options:error:);
  [self.restore addObject:Replace(library, ^id(IMP original) {
                  return ^id(id device, NSString *source, id options, NSError **error) {
                    if (NSThread.isMainThread && !passingOn) compilesOnMainThread++;
                    return ((id (*)(id, SEL, id, id, NSError **))original)(device, library, source,
                                                                           options, error);
                  };
                })];
  SEL pipeline = @selector(newRenderPipelineStateWithDescriptor:error:);
  [self.restore
      addObject:Replace(pipeline, ^id(IMP original) {
        return ^id(id device, id descriptor, NSError **error) {
          if (NSThread.isMainThread && !passingOn) compilesOnMainThread++;
          return ((id (*)(id, SEL, id, NSError **))original)(device, pipeline, descriptor, error);
        };
      })];
  SEL asyncLibrary = @selector(newLibraryWithSource:options:completionHandler:);
  [self.restore
      addObject:Replace(asyncLibrary, ^id(IMP original) {
        return ^(id device, NSString *source, id options, MTLNewLibraryCompletionHandler handler) {
          // The clipping mask comes last, so that it alone holds the map back.
          BOOL isMask = [source containsString:@"ClipUBO"];
          Delay(isMask ? 3 * CompileDelay : CompileDelay, ^{
            if (isMask && compilesToFail > 0) {
              compilesToFail--;
              handler(nil, Interrupted());
              return;
            }
            passingOn = YES;
            ((void (*)(id, SEL, id, id, id))original)(device, asyncLibrary, source, options,
                                                      handler);
            passingOn = NO;
          });
        };
      })];
  SEL asyncPipeline = @selector(newRenderPipelineStateWithDescriptor:completionHandler:);
  [self.restore
      addObject:Replace(asyncPipeline, ^id(IMP original) {
        return ^(id device, id descriptor, MTLNewRenderPipelineStateCompletionHandler handler) {
          // The caller may reuse its descriptor once this returns.
          id held = [descriptor copy];
          delayedPipelines++;
          Delay(CompileDelay, ^{
            if (pipelinesToFail > 0) {
              pipelinesToFail--;
              handler(nil, Interrupted());
              return;
            }
            passingOn = YES;
            ((void (*)(id, SEL, id, id))original)(device, asyncPipeline, held, handler);
            passingOn = NO;
          });
        };
      })];
}

- (void)tearDown {
  for (dispatch_block_t restore in self.restore) restore();
  self.window = nil;
  [super tearDown];
}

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
  XCTAssertTrue(NSThread.isMainThread);
  [self.finished addObject:@(id)];
}

- (void)mapView:(MLNMapView *)mapView
    shaderDidFailCompile:(NSInteger)id
                 backend:(NSInteger)backend
                 defines:(NSString *)defines {
  XCTFail(@"Shader %ld did not compile", (long)id);
}

- (UIImage *)redSquare {
  return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(16, 16)]
      imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.redColor setFill];
        [context fillRect:CGRectMake(0, 0, 16, 16)];
      }];
}

- (UIImage *)mapView:(MLNMapView *)mapView didFailToLoadImage:(NSString *)imageName {
  return [self redSquare];
}

- (void)mapViewDidFinishRenderingMap:(MLNMapView *)mapView fullyRendered:(BOOL)fullyRendered {
  if (!fullyRendered) return;
  self.pendingWhenFullyRendered = pendingCompiles;
  [self.fullyRendered fulfill];
}

/// "Finished rendering" comes once a style, so a later layer is waited for here.
- (void)mapViewDidBecomeIdle:(MLNMapView *)mapView {
  if (!self.imageDrawn || delayedPipelines == self.pipelinesBeforeImage) return;
  self.pendingWhenImageDrawn = pendingCompiles;
  [self.imageDrawn fulfill];
  self.imageDrawn = nil;
}

- (void)testShadersCompileOffTheMainThreadBeforeTheMapIsFullyRendered {
  self.fullyRendered = [self expectationWithDescription:@"fully rendered"];
  self.fullyRendered.assertForOverFulfill = NO;

  // The fill needs the clipping mask, and the icon a texture.
  NSString *style =
      @"{\"version\":8,\"sources\":{\"s\":{\"type\":\"geojson\",\"data\":{\"type\":"
      @"\"GeometryCollection\",\"geometries\":[{\"type\":\"Point\",\"coordinates\":[0,0]},"
      @"{\"type\":\"Polygon\",\"coordinates\":[[[-20,-20],[20,-20],[20,20],[-20,-20]]]}]}}},"
      @"\"layers\":[{\"id\":\"f\",\"type\":\"fill\",\"source\":\"s\"},"
      @"{\"id\":\"i\",\"type\":\"symbol\",\"source\":\"s\",\"layout\":{\"icon-image\":\"icon\","
      @"\"icon-allow-overlap\":true}}]}";
  @autoreleasepool {
    MLNMapView *mapView = [[MLNMapView alloc] initWithFrame:UIScreen.mainScreen.bounds
                                                  styleJSON:style];
    mapView.delegate = self;
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    [self.window addSubview:mapView];
    [self.window makeKeyAndVisible];
    [self waitForExpectations:@[ self.fullyRendered ] timeout:60];
    XCTAssertEqual(self.pendingWhenFullyRendered, 0);

    // A layer first shown on a map that is already drawn, with a program and a pipeline of its own.
    self.pipelinesBeforeImage = delayedPipelines;
    XCTestExpectation *imageDrawn = [self expectationWithDescription:@"image drawn"];
    self.imageDrawn = imageDrawn;
    MLNCoordinateQuad quad = MLNCoordinateQuadMake(
        CLLocationCoordinate2DMake(20, -20), CLLocationCoordinate2DMake(-20, -20),
        CLLocationCoordinate2DMake(-20, 20), CLLocationCoordinate2DMake(20, 20));
    MLNImageSource *source = [[MLNImageSource alloc] initWithIdentifier:@"image"
                                                         coordinateQuad:quad
                                                                  image:[self redSquare]];
    [mapView.style addSource:source];
    [mapView.style addLayer:[[MLNRasterStyleLayer alloc] initWithIdentifier:@"r" source:source]];
    [self waitForExpectations:@[ imageDrawn ] timeout:60];
    XCTAssertEqual(self.pendingWhenImageDrawn, 0);
    [mapView removeFromSuperview];
  }

  XCTAssertEqual(compilesOnMainThread, 0);
  XCTAssertGreaterThanOrEqual(delayedCompiles, 3);
  XCTAssertEqualObjects(self.finished, self.started);
}

/// A shader the observer hears of as compiled was tried again, and none of them is told as failed.
- (void)testACompileOrAPipelineThatIsInterruptedIsTriedAgain {
  compilesToFail = pipelinesToFail = 2;
  self.fullyRendered = [self expectationWithDescription:@"fully rendered"];
  self.fullyRendered.assertForOverFulfill = NO;
  @autoreleasepool {
    MLNMapView *mapView = [[MLNMapView alloc]
        initWithFrame:UIScreen.mainScreen.bounds
            styleJSON:@"{\"version\":8,\"sources\":{\"s\":{\"type\":\"geojson\",\"data\":{\"type\":"
                      @"\"Polygon\",\"coordinates\":[[[-20,-20],[20,-20],[20,20],[-20,-20]]]}}},"
                      @"\"layers\":[{\"id\":\"f\",\"type\":\"fill\",\"source\":\"s\"}]}"];
    mapView.delegate = self;
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    [self.window addSubview:mapView];
    [self.window makeKeyAndVisible];
    [self waitForExpectations:@[ self.fullyRendered ] timeout:60];
    [mapView removeFromSuperview];
  }
  XCTAssertEqual(self.pendingWhenFullyRendered, 0);
  XCTAssertEqual(compilesToFail, 0);
  XCTAssertEqual(pipelinesToFail, 0);
  // The fill's, and the mask's two that failed before the one that did not.
  XCTAssertGreaterThanOrEqual(delayedCompiles, 4);
  XCTAssertGreaterThanOrEqual(delayedPipelines, 3);
  XCTAssertGreaterThan(self.finished.count, 0u);
  XCTAssertEqualObjects(self.finished, self.started);
}

@end
