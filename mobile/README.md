# Note pad — Native Mobile Build Guide (Flutter + GitHub + Codemagic)

This `mobile/` folder contains the full native phone app written in **Flutter (Dart)**. The root `codemagic.yaml` configures **Codemagic** to generate the native Android/iOS runner files, apply biometric & photo permissions, and build your installable app automatically.

## How to build on Codemagic

1. Push this repository to **GitHub** (use the GitHub button in AI Studio).
2. Log in to **Codemagic** and connect the GitHub repository.
3. Choose the workflow **`Note pad Native Android (APK)`** (uses `codemagic.yaml` at the root of the repo).
4. Start the build. When it finishes, download the `.apk` artifact from Codemagic and install it on your Android phone.
5. For **iPhone (iOS)**, select **`Note pad Native iOS`**. To install directly onto a physical iPhone, connect your Apple Developer signing certificates inside Codemagic and remove `--no-codesign` from `flutter build ios`.

## How the app behaves on your phone

1. **First install**: Create a 6-digit (stronger) or 4-digit (faster) PIN, confirm it, optionally enable Fingerprint / Face ID second lock, acknowledge no recovery, and press **Save & Add Pictures / Videos**.
2. **Immediately after setup**: Opens straight to the **Pictures & Videos** vault (no file-size limit — files are encrypted directly on your phone's local storage).
3. **Close**: Pressing **Close** (or switching away from the app) wipes decryption keys and temporary preview files from memory/cache and returns to the normal **Note pad** app.
4. **Every future launch**: Opens straight to the normal **Note pad** app.
5. **Reopening the vault**: Tap **Add Note**, type your exact PIN as the **Title**, leave the body **empty**, and tap **Save**. The note vanishes without saving and opens the vault. Any wrong PIN or note with text inside saves silently as a normal note.
