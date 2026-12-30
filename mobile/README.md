# Run the Vela UI mobile previews

Start one session per device from the workspace root. Keep the process running. The URL printed by the launcher includes a temporary session path. Use that complete URL in place of LOCAL_URL. The UI model runs on the development machine.

```sh
packages/vela-ui/ui web packages/vela-ui/desktop/admin.vel --port 5080
```

## iOS Simulator

With Xcode installed and an iPhone simulator booted, run the launcher from the workspace root. If multiple devices are running, substitute the desired UDID for `booted`.

```sh
packages/vela-ui/mobile/ios/run.sh booted LOCAL_URL
```

For integration in a UIKit app, add [VelaSurface.swift](VelaSurface.swift) and [VelaViewController.swift](VelaViewController.swift). Initialize the controller with the loopback session URL and set its failure callback. The preview targets iOS 16 or newer.

## Android

Open [android](android) in Android Studio with SDK 35 and JDK 17. Gradle 8.9 can build the debug preview. Use an emulator or a connected test device. Forward the same local port that you chose for the Vela session.

```sh
cd packages/vela-ui/mobile/android
gradle installDebug
adb reverse tcp:5080 tcp:5080
adb shell am start -n ui.vela.preview/ui.vela.VelaActivity --es session LOCAL_URL
```

The [activity](VelaActivity.java) sends events serially. [VelaSurface](VelaSurface.java) renders replies on the UI thread. The example permits cleartext only to loopback. A production embedding can supply its own transport to the surface. Both previews currently require a separate host.
