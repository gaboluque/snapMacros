# Snap Macros 📸🥗

**Snap a meal, tweak the numbers, done.** Calories and macros from a photo, a note or your voice, straight into Health Connect.

![Flutter](https://img.shields.io/badge/Flutter-02569B?logo=flutter&logoColor=white)
![Android](https://img.shields.io/badge/Android-minSdk%2026-3DDC84?logo=android&logoColor=white)
![Claude](https://img.shields.io/badge/estimates-Claude-D97757)

Snap Macros turns a photo, a typed note or a spoken description of a meal into a calorie and macro estimate using Claude. You review and edit the estimate, then save it to Health Connect, which Samsung Health can read.

## Snap, check, done

```mermaid
flowchart LR
  A["📷 Photo / ⌨️ Text / 🎤 Voice"] --> B["🤖 Claude estimate"]
  B --> C["✏️ Review and tweak"]
  C --> D["❤️ Health Connect"]
  D --> E["Samsung Health"]
```

Try a note like: `200 g chicken, 1 tbsp oil`

<!-- TODO screenshots -->

## Features

- 📅 **Today summary** with your logged meals and an optional daily calorie goal.
- ✍️ **Composer**: a text note, voice dictation (on-device speech-to-text) and a photo from camera or gallery. Analyze is enabled once there is text or a photo.
- 🎚️ **Editable results**: review each item, adjust portions or grams, change the meal type, then Save. Nothing is written until you save. Saved meals can be edited or deleted (deleting also removes the Health Connect record).
- 🍚 **My foods**: foods Claude returns are remembered locally. Add foods manually or scan a nutrition label with the camera. Edited foods are treated as user-verified.
- 🧠 **Consistent repeats**: your verified per-portion values are sent with each estimate request, so repeated meals stay consistent.
- ⚙️ **Settings**: Anthropic API key, model choice, daily calorie goal and Health Connect status.

## How it works

1. You describe a meal with a note, voice and/or a photo (photos are resized and compressed first).
2. The app calls the Anthropic Messages API with a forced `log_meal` tool, plus your remembered foods.
3. Claude returns items with portions, grams and macros.
4. You confirm or edit, and the meal is stored on the device.
5. The meal is written to Health Connect as a nutrition record; Samsung Health shows it once it reads from Health Connect.

## Get started in 5 steps

Requirements: Flutter with Dart SDK `^3.14.0` (see `pubspec.yaml`), Android only (`minSdk` 26, `compileSdk` 37), the Android SDK with `ANDROID_HOME` set (for example `~/Library/Android/sdk`), and an Anthropic API key.

1. Install the requirements above and connect a device or start an emulator.
2. Fetch dependencies:
   ```sh
   flutter pub get
   ```
3. Run the app:
   ```sh
   flutter run
   ```
4. Open **Settings** and enter your Anthropic API key. It is stored in the Android keystore through secure storage, not in the code or in plain preferences.
5. Tap **Log a meal** and snap, type or speak.

Tip: set a monthly spend limit for the key in the Anthropic Console.

Models (choose in Settings): `claude-sonnet-5-5` (default) and `claude-haiku-5-5`.

## Commands

```sh
flutter run            # run on a connected device or emulator
flutter test           # unit and widget tests
flutter analyze        # static analysis
flutter build apk      # build an APK (build/app/outputs/flutter-apk/)
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

For a debug build use `flutter build apk --debug` and install `app-debug.apk`.

Release builds are minified. They are signed with `android/key.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`; gitignored) when it exists; without it the release APK is signed with the debug key, which is fine for sideloading on your own phone but not for sharing. Never pass your API key with `--dart-define` to a build you share: release builds ignore it anyway.

## Health Connect and Samsung Health sync

1. Make sure Health Connect is installed (built in on Android 14+; a Play Store app on older versions). Settings shows its status.
2. On first save, grant the app permission to read and write Nutrition.
3. In Samsung Health, open Settings -> Health Connect (path may vary by version) and allow Samsung Health to read Nutrition data from Snap Macros.

## Privacy

- Photos and notes you analyze are sent to the Anthropic API, along with your remembered foods. Voice is converted to text by the device's speech recognizer.
- Meals, foods and settings are stored on the device. The API key is kept in secure storage.
- Nutrition records are written to Health Connect, under your control there.

## Project structure

| Path | Contents |
| --- | --- |
| `lib/main.dart`, `lib/providers.dart` | App entry and Riverpod providers |
| `lib/screens/` | Home (Today, My foods), composer, analyze, confirm/edit, settings |
| `lib/services/` | Claude estimator, meal repository, food store, Health Connect writer, secure store, speech, photo and image prep, app config |
| `lib/models/` | Meal model shared by estimator, storage and Health Connect |
| `lib/widgets/`, `lib/theme.dart`, `lib/format.dart` | Shared UI, theme and formatting |
| `test/` | Unit and widget tests, with fakes in `test/support/` |
| `android/` | Android project and manifest (Health Connect, camera, microphone permissions) |

## Limitations

- Android only; no iOS support.
- Currently run as a debug build / sideloaded APK; not published to a store.
- Estimates are approximate and depend on the photo and description.
- Not medical or dietary advice.
