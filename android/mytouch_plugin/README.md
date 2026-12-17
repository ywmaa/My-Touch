# My Touch Android plugin

A Godot Android plugin (v2) for what Godot can't do on Android by itself:

- MP4 (H.264) encoding with MediaCodec and MediaMuxer (timelapse videos, `TimelapseExport`)
- saving videos to the gallery (Movies/My Touch, Android 10+)
- the system share sheet (through its own FileProvider)

In GDScript it's `Engine.get_singleton("MyTouchAndroid")`, wrapped by `MTShare`.

## Building

```sh
ANDROID_HOME=~/path/to/android-sdk ./gradlew assembleRelease
```

The AAR is copied to `addons/mytouch_android/bin/mytouch-android.aar` (committed, so exports and CI
don't need to build it). The addon (`addons/mytouch_android`, enabled in Project Settings > Plugins)
adds it to Android exports, which need **Use Gradle Build** in the Android export preset and the
Android build template (`android/build`, Project > Install Android Build Template; CI installs it
with `--install-android-build-template`).

Its Gradle and Android Gradle plugin versions follow Godot 4.8's build template
(`android/build/config.gradle`); it compiles against `org.godotengine:godot:4.8.0.stable`.
