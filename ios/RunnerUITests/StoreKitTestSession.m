// Device test runs (Patrol): purchases go to a local StoreKit test session (RunnerUITests/Configuration.storekit)
// instead of the App Store sandbox, so the demo video needs no Face ID / side-button confirmation and shows no
// sandbox account e-mail. Only linked into the RunnerUITests bundle; the App Store build never contains it.
@import XCTest;
@import StoreKitTest;

@interface VoxlaceStoreKitObserver : NSObject <XCTestObservation>
@end

static SKTestSession *gSession;

@implementation VoxlaceStoreKitObserver
- (void)testBundleWillStart:(NSBundle *)testBundle {
  NSError *error = nil;
  gSession = [[SKTestSession alloc] initWithConfigurationFileNamed:@"Configuration" error:&error];
  if (gSession == nil) {
    NSLog(@"[voxlace] SKTestSession failed: %@", error);
    return;
  }
  gSession.disableDialogs = YES;
  gSession.askToBuyEnabled = NO;
  [gSession clearTransactions];
  NSLog(@"[voxlace] StoreKit test session ready");
}
@end

__attribute__((constructor)) static void VoxlaceRegisterStoreKitObserver(void) {
  static VoxlaceStoreKitObserver *observer;
  observer = [VoxlaceStoreKitObserver new];
  [[XCTestObservationCenter sharedTestObservationCenter] addTestObserver:observer];
}
