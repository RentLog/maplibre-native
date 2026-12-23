#import <MapLibre.h>
#import <Metal/Metal.h>
#import <XCTest/XCTest.h>
#import <objc/runtime.h>

/// How long the test holds back each compile, as a cold shader cache does.
static const NSTimeInterval CompileDelay = 0.3;

static NSInteger compilesOnMainThread;
static NSInteger pendingCompiles;
static NSInteger delayedCompiles;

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

@interface MLNMapViewShaderCompilationTests : XCTestCase <MLNMapViewDelegate>
@property (nonatomic) UIWindow *window;
@property (nonatomic) XCTestExpectation *fullyRendered;
@property (nonatomic) NSInteger pendingWhenFullyRendered;
@property (nonatomic) NSCountedSet<NSNumber *> *started;
@property (nonatomic) NSCountedSet<NSNumber *> *finished;
@property (nonatomic) NSMutableArray<dispatch_block_t> *restore;
@end

@implementation MLNMapViewShaderCompilationTests

- (void)setUp {
  [super setUp];
  compilesOnMainThread = pendingCompiles = delayedCompiles = 0;
  self.started = [NSCountedSet set];
  self.finished = [NSCountedSet set];
  self.restore = [NSMutableArray array];

  SEL library = @selector(newLibraryWithSource:options:error:);
  [self.restore addObject:Replace(library, ^id(IMP original) {
                  return ^id(id device, NSString *source, id options, NSError **error) {
                    if (NSThread.isMainThread) compilesOnMainThread++;
                    return ((id (*)(id, SEL, id, id, NSError **))original)(device, library, source,
                                                                           options, error);
                  };
                })];
  SEL pipeline = @selector(newRenderPipelineStateWithDescriptor:error:);
  [self.restore
      addObject:Replace(pipeline, ^id(IMP original) {
        return ^id(id device, id descriptor, NSError **error) {
          if (NSThread.isMainThread) compilesOnMainThread++;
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
            ((void (*)(id, SEL, id, id, id))original)(device, asyncLibrary, source, options,
                                                      handler);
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

- (UIImage *)mapView:(MLNMapView *)mapView didFailToLoadImage:(NSString *)imageName {
  return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(16, 16)]
      imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.redColor setFill];
        [context fillRect:CGRectMake(0, 0, 16, 16)];
      }];
}

- (void)mapViewDidFinishRenderingMap:(MLNMapView *)mapView fullyRendered:(BOOL)fullyRendered {
  if (!fullyRendered) return;
  self.pendingWhenFullyRendered = pendingCompiles;
  [self.fullyRendered fulfill];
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
    [mapView removeFromSuperview];
  }

  XCTAssertEqual(compilesOnMainThread, 0);
  XCTAssertGreaterThanOrEqual(delayedCompiles, 3);
  XCTAssertEqual(self.pendingWhenFullyRendered, 0);
  XCTAssertEqualObjects(self.finished, self.started);
}

@end
