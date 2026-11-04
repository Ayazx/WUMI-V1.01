package com.wumihealth.app;

import androidx.test.platform.app.InstrumentationRegistry;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.junit.runners.Parameterized;
import org.junit.runners.Parameterized.Parameters;
import pl.leancode.patrol.PatrolJUnitRunner;

/**
 * Patrol's native Android instrumentation runner class (DF-40 / Plan 02-08).
 *
 * This class does not run any test logic itself — it delegates entirely to
 * {@link PatrolJUnitRunner}, which discovers and runs every `patrolTest(...)`
 * declared in `integration_test/*.dart` as a parameterized JUnit test case.
 *
 * `MainActivity.class` (not the bare `io.flutter.embedding.android.FlutterActivity`)
 * is correct here because `AndroidManifest.xml` declares `android:name=".MainActivity"`
 * (see `android/app/src/main/kotlin/com/wumihealth/app/MainActivity.kt`, which
 * extends `FlutterFragmentActivity` for the AUTH-11 biometric-prompt host).
 */
@RunWith(Parameterized.class)
public class MainActivityTest {
    @Parameters(name = "{0}")
    public static Object[] testCases() {
        PatrolJUnitRunner instrumentation =
                (PatrolJUnitRunner) InstrumentationRegistry.getInstrumentation();
        instrumentation.setUp(MainActivity.class);
        instrumentation.waitForPatrolAppService();
        return instrumentation.listDartTests();
    }

    public MainActivityTest(String dartTestName) {
        this.dartTestName = dartTestName;
    }

    private final String dartTestName;

    @Test
    public void runDartTest() {
        PatrolJUnitRunner instrumentation =
                (PatrolJUnitRunner) InstrumentationRegistry.getInstrumentation();
        instrumentation.runDartTest(dartTestName);
    }
}
