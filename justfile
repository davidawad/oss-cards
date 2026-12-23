# Run inside `nix develop`. Needs JDK 21 and the Android SDK for `apk`.
export JAVA_HOME := env_var_or_default("JAVA_HOME_21", "/opt/homebrew/opt/openjdk@21")
export ANDROID_HOME := env_var_or_default("ANDROID_HOME", "/opt/homebrew/share/android-commandlinetools")

default:
    @just --list

# Static checks and every test.
test:
    dart analyze packages apps
    for p in packages/*; do [ -d $p/test ] && ! grep -q flutter_test $p/pubspec.yaml || continue; (cd $p && FLUTTER_ROOT=$DART_FLUTTER_ROOT dart test) || exit 1; done
    for a in packages/table_kit apps/*; do [ -d $a/test ] || continue; (cd $a && flutter test) || exit 1; done

# Render every screen to PNGs in DIR.
shots DIR APP="poker":
    cd apps/{{APP}} && SHOTS={{DIR}} flutter test

apk APP="poker":
    cd apps/{{APP}} && flutter build apk --release --target-platform android-arm64

# Build and install on the attached phone.
phone APP="poker": (apk APP)
    adb install -r apps/{{APP}}/build/app/outputs/flutter-apk/app-release.apk

# Build and open on this Mac. Needs the full Xcode.
mac APP="poker":
    cd apps/{{APP}} && env -u SDKROOT DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer flutter build macos --release
    open apps/{{APP}}/build/macos/Build/Products/Release/*.app

# Test, version and tag one app: just release poker 0.2.0 "What changed"
release APP VERSION NOTES:
    tool/release.sh {{APP}} {{VERSION}} "{{NOTES}}"

# A table with no app, for agents. Example: just table --cpus 2 table.seats=4
table *ARGS:
    cd packages/poker_room && FLUTTER_ROOT=$DART_FLUTTER_ROOT dart run bin/cardroom.dart {{ARGS}}

# The same for Figgie. Example: just figgie --cpus 2 table.seconds=60
figgie *ARGS:
    cd packages/figgie_room && FLUTTER_ROOT=$DART_FLUTTER_ROOT dart run bin/figgie.dart {{ARGS}}

# Which Figgie trader earns most? ROUNDS at random tables.
figgie-arena ROUNDS="4000":
    cd packages/figgie_ai && FLUTTER_ROOT=$DART_FLUTTER_ROOT dart compile exe bin/arena.dart -o ../../.dart_tool/arena && ../../.dart_tool/arena {{ROUNDS}}

bench:
    cd packages/poker_ai && FLUTTER_ROOT=$DART_FLUTTER_ROOT dart compile exe bin/bench.dart -o ../../.nix/bench && ../../.nix/bench
