#!/usr/bin/env bash
# Real Android IPC/storage tests WITHOUT LSPosed; never claim hook integration from these.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p test-results
(cd companion && ./gradlew --no-daemon :app:assembleDebug :app:assembleDebugAndroidTest :fixture:assembleDebug :fixture:assembleSelectedDebugAndroidTest :fixture:assembleControlDebugAndroidTest)
adb install -r companion/app/build/outputs/apk/debug/app-debug.apk
adb install -r companion/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk
for flavor in selected control;do
 adb install -r "companion/fixture/build/outputs/apk/$flavor/debug/fixture-$flavor-debug.apk"
 adb install -r "companion/fixture/build/outputs/apk/androidTest/$flavor/debug/fixture-$flavor-debug-androidTest.apk"
done
run() {
 local opts=(); if [ -n "${3:-}" ];then opts=(-e class "$3");fi
 adb shell am instrument -w "${opts[@]}" "$1/androidx.test.runner.AndroidJUnitRunner" | tee "test-results/android-$2.log"
 grep -q 'OK (' "test-results/android-$2.log"
 ! grep -Eq 'FAILURES|INSTRUMENTATION_FAILED|Process crashed' "test-results/android-$2.log"
}
run io.github.lyrnoxfan.folderhide.test store io.github.lyrnoxfan.folderhide.StoreIntegrationTest
run io.github.lyrnoxfan.folderhide.test seed io.github.lyrnoxfan.folderhide.ProviderFixtureSetupTest#testSeedSelected
run io.github.lyrnoxfan.fhfixture.test provider-selected
run io.github.lyrnoxfan.fhfixture.control.test provider-control
run io.github.lyrnoxfan.folderhide.test clear io.github.lyrnoxfan.folderhide.ProviderFixtureSetupTest#testClear
printf 'Android provider/storage tests passed; no framework installed or hook-effect claim.\n'
