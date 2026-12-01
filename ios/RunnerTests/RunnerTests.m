// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The XCTest host for the Dart integration suites, so a physical iPhone can
// run them through `xcodebuild test` — no Xcode.app, no AppleScript, no
// Automation permission prompt. scripts/run-ios-device-tests.sh uses this
// lane by default; `flutter test -d <udid>` (its --launcher flutter lane)
// needs Xcode.app to attach a debugger on iOS 17+ and hangs forever in a
// shell that has not been granted control of Xcode.
//
// The macro asks the Dart side (IntegrationTestWidgetsFlutterBinding) for
// its results once the suite finishes and mints one XCTest method per Dart
// test, so `Test Case '-[RunnerTests testXxx]' passed` lines and the
// .xcresult bundle name each Dart test individually. Which Dart file runs is
// FLUTTER_TARGET in ios/Flutter/Generated.xcconfig, written by
// `flutter build ios --config-only -t integration_test/<suite>.dart`.
@import XCTest;
@import UIKit;
@import integration_test;

// Keep the phone awake for the whole run: a passcode phone that auto-locks
// mid-suite suspends the app and the remaining Dart tests time out. The
// bundle is loaded into the app under test, so this is the app's own timer.
@interface RunnerTestsKeepAwake : NSObject
@end
@implementation RunnerTestsKeepAwake
+ (void)load {
  dispatch_async(dispatch_get_main_queue(), ^{
    [UIApplication sharedApplication].idleTimerDisabled = YES;
  });
}
@end

INTEGRATION_TEST_IOS_RUNNER(RunnerTests)
