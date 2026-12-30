# Gratux Android IDE

Android development for [Gratux](https://gratux.studic.in): the Android extension and its build script. MIT licensed. Gratux itself is a separate, proprietary app and is not part of this repository.

Status: experimental, tested on one arm64 phone.

## What is here

| Path | What it does |
|---|---|
| `gratux.json` | Extension manifest |
| `src/extension.ts` | Extension panel and commands (uses `@gratux/sdk`, provided by Gratux) |
| `assets/adev.sh` | Installs tools, creates projects and builds APKs |

## The script

Run inside Gratux:

```sh
bash assets/adev.sh list
bash assets/adev.sh install-core
bash assets/adev.sh new ~/MyApp views com.yourname.myapp
bash assets/adev.sh build ~/MyApp
bash assets/adev.sh install platform:35              # any SDK platform or build-tools:<version>
bash assets/adev.sh deps ~/MyApp list                # also: outdated, search <word>
bash assets/adev.sh deps ~/MyApp add com.google.code.gson:gson
bash assets/adev.sh deps ~/MyApp remove com.google.code.gson:gson
```

Project types: `compose`, `views`, `java`, `capacitor`, `react-native`, `flutter` (needs a machine with the Flutter SDK). The package name is optional.

Android SDK downloads are covered by the Android SDK licence. Other downloaded tools keep their own licences.

Not affiliated with or endorsed by Google. Android is a trademark of Google LLC.
