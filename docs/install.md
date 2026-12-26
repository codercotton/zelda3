# Install the game

Get the file for your device from the [Releases page](https://github.com/codercotton/zelda3/releases/latest). You also need **your own ROM** of The Legend of Zelda: A Link to the Past (USA), a file that ends in `.sfc` or `.smc`. The game checks it at the first start. Please do not ask where to get one.

| Your device | The file | Go to |
|---|---|---|
| Mac, macOS 15 or later | `zelda3-<version>-macos.zip` | [Mac](#mac) |
| PC with Windows 10 or 11 | `zelda3-<version>-windows-x64.zip` | [Windows](#windows) |
| PC with Linux, Intel or AMD | `zelda3-<version>-linux-x64.tar.gz` | [Linux](#linux) |
| Computer with Linux, ARM | `zelda3-<version>-linux-arm64.tar.gz` | [Linux](#linux) |
| Steam Deck | `zelda3-<version>-linux-x64.tar.gz` | [Steam Deck](steam-deck.md) |
| Android 10 or later, phone or tablet | `zelda3-<version>-android-universal.apk` | [Android](#android) |
| iPhone, iPad, Apple TV | No download: you build it with Xcode | [iPhone, iPad and Apple TV](#iphone-ipad-and-apple-tv) |

Take the files only from that page. `SHA256SUMS` there has the checksum of each one.

## Mac

1. Open the zip. You get a folder with `Zelda3 Launcher.app`. You do not need the file `recomplauncher.json` beside it.
2. Move `Zelda3 Launcher.app` to your **Applications** folder and open it. macOS asks if you want to open an app from the internet: click **Open**. Apple checked this app (it is notarized), so there is no other warning.
3. Choose your ROM, wait for the setup, and click **Play**.

**Update:** quit the launcher and put the new app in place of the old one. **Remove:** delete the app. Your ROM, settings and saves are in `~/Library/Application Support/Zelda3`, and they stay until you delete that folder.

## Windows

1. Right-click the zip, choose **Extract All**, and open the folder `Zelda3` in it. Do not start the game from inside the zip.
2. Move the folder `Zelda3` to a place of your own, for example Documents. Do not use `Program Files`: the game keeps your files in its own folder.
3. Double-click `Zelda3 Launcher.exe`. We do not sign our Windows programs, so Windows can say **Windows protected your PC**. If you trust this project, click **More info**, then **Run anyway**.
4. Drop your ROM on the window, or choose it. Then click **Play**.

If there is no **Run anyway**, delete the folder, right-click the zip, choose **Properties**, tick **Unblock**, click **OK**, and extract it again.

If Windows 11 says that **Smart App Control** blocked the program, you cannot allow one program alone. [Microsoft's page](https://support.microsoft.com/windows/smart-app-control-faq-285ea03d-fa88-4d56-882e-6698afdb7003) says what turning it off means. We do not ask you to turn it off.

**Update:** extract the new zip and copy its folder `Zelda3` over the old one. Your ROM, settings and saves are not in the zip, so they stay. **Remove:** delete the folder. Your saves are in its folder `saves`.

## Linux

1. Extract the file: in your file manager, or with `tar xzf zelda3-*-linux-x64.tar.gz`. You get the folder `Zelda3`. Put it where you want it: the game keeps your files in it.
2. Start `zelda3-launcher` in that folder. If a double-click does nothing, open a terminal in the folder and run `./zelda3-launcher`.
3. Drop your ROM on the window, or choose it. Then click **Play**.

The launcher needs GTK 4 and libadwaita, which GNOME desktops have. If it does not start:

```sh
sudo apt install libgtk-4-1 libadwaita-1-0   # Ubuntu, Debian, Mint
sudo dnf install gtk4 libadwaita             # Fedora
sudo pacman -S gtk4 libadwaita               # Arch
```

You can also start `zelda3` with no launcher. It has the setup and all the settings in it. The game needs a Linux from 2022 or later (glibc 2.35: Ubuntu 22.04, Debian 12).

**Update** and **Remove:** as on Windows.

## Android

The game is not in the Play Store. You install the file (an APK) yourself. Android calls this an app from an unknown source.

1. On the phone, download the `.apk` file with your browser.
2. Tap the finished download, or open it in the **Files** app, in Downloads.
3. The first time, Android says that this app may not install unknown apps. Tap **Settings**, turn on **Allow from this source**, and go back. If you see your files again, open the download once more.
4. Tap **Install**. Play Protect can offer to scan the app first. That is fine.
5. Open **Zelda3**, tap **Choose ROM…** and pick your ROM.
6. You can now turn **Allow from this source** off again: Settings, Apps, Special app access, Install unknown apps.

If it does not install:

- **A Samsung Galaxy phone says that it cannot install the app:** Auto Blocker stops every app from outside the stores. Turn it off in Settings, Security and privacy, **Auto Blocker**, install the game, and turn it on again. [Samsung's page](https://www.samsung.com/uk/support/mobile-devices/protect-your-galaxy-device-with-the-new-auto-blocker-feature/).
- **Android says that the developer is not verified:** Google starts to ask every developer for an ID, in more countries during 2027. We did not register. Android then has a one-time setting that allows such apps, and it makes you wait 24 hours. An install from a computer (below) does not need it. [Google's page](https://developer.android.com/developer-verification/guides/faq).
- **App not installed, or a conflict with a package:** an app with another signature is on the phone, for example one that you built yourself. Removing it deletes its saves. Copy them first with **Sync Folder…** in its settings.

From a computer, with [adb](https://developer.android.com/tools/adb) and USB debugging on:

```sh
adb install -r zelda3-*-android-universal.apk
```

**Update:** install the new file over the old app. Your ROM, settings and saves stay. **Remove:** as any app. Android then deletes your saves too. To keep a copy, choose a folder with **Sync Folder…** in the settings first.

## iPhone, iPad and Apple TV

There is no file to download. Apple installs an app on these devices only from its stores or from a developer account. So you build the app on a Mac with Xcode 27, and you need a paid Apple developer account of your own, because the app uses iCloud. The steps are in the [README](../README.md#the-iphone-ipad-and-apple-tv-app). A simulator on the Mac needs no account.

## With RecompLauncher

[RecompLauncher](https://recomplauncher.com) is another project's launcher. It can set up and start our downloads for Mac, Windows and Linux. See [recomplauncher.md](recomplauncher.md).
