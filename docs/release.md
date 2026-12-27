# Release checklist

How to publish a version on GitHub. The commands here are for version 0.2. Run them by hand, one part at a time. Everything up to part 5 stays on your Mac, except the check by Apple in part 4.

Set these once in the terminal. `REPO` is the public repo, for example `yourname/zelda3`.

```sh
V=0.2
REPO=<owner>/<name>
```

## 1. Bring the branch up to date

`release-prep` has the public README, the cleaned documents and the tests. Work in its own folder, so the main checkout stays as it is.

```sh
git worktree add ../zelda3-release release-prep
cd ../zelda3-release
git merge definitive
```

New lines in `docs/` can bring private notes back. Search for your name, your devices, local folders and mail addresses:

```sh
git grep -n -i -E '/Users/|~/(artifacts|code|brain|\.pi)|@[a-z0-9-]+\.(com|net|org)\b' -- . ':!third_party'
git grep -n -i "$(id -un)"
```

- The first search finds only the `~/code/zelda3` fallback in `GameInstall.swift` and `docs/one-app-build.md`, and this file.
- The second search finds only the address of the public repo.

Then read `README.md` once more. New features and new test results belong in it.

## 2. Check the version

All must say the same. `versionCode` must be higher than in the last release.

```sh
grep -A1 CFBundleShortVersionString launcher/Resources/Info.plist
grep MARKETING_VERSION ios/Zelda3.xcodeproj/project.pbxproj
grep -E 'versionCode|versionName' android/app/build.gradle.kts
grep Version src/platform/win32/zelda3.rc
grep -n "$V" README.md
```

## 3. Run the checks

Put your ROM in this folder as `zelda3.sfc` first. Git ignores it. [`testing.md`](testing.md) says what each suite needs. Before a release run all of them:

```sh
tools/tests/run.sh
tools/tests/pc.sh
tools/settings/export.sh --check
tools/tests/apple.py
tools/tests/android_game.sh <serial>
tools/tests/android.py <serial> <folder>
```

For Windows and Linux: every part of `tools/tests/windows.sh` and `tools/tests/linux.sh`, on the downloads of part 4. End both with `clean`.

## 4. Build the downloads

| File | How |
| --- | --- |
| `zelda3-$V-windows-x64.zip` | `tools/windows/package.sh` |
| `zelda3-$V-linux-x64.tar.gz`, `zelda3-$V-linux-arm64.tar.gz` | `tools/tests/linux.sh package` |
| `zelda3-$V-android-universal.apk` | `tools/android/release.sh`. It needs the key of `tools/android/make-key.sh` |
| `zelda3-$V-macos.zip` | `launcher/build-app.sh --release`. It sends the app to Apple and needs a paid developer account |

A Steam Deck uses the Linux file for x64. RecompLauncher finds each file by the words in its name, so keep `windows`, `linux`, `macos` and `android` there.

Remove an old `build/sdl2` first: its SDL2 can still have the folder names of your Mac in it. Then put all in one folder:

```sh
mkdir -p build/release build/mac/zip
cp build/windows/zelda3-windows-x64.zip build/release/zelda3-$V-windows-x64.zip
cp build/linux/zelda3-$V-linux-*.tar.gz build/android/zelda3-$V-android-universal.apk build/release/
cp -R "launcher/build/Zelda3 Launcher.app" pc/recomplauncher.json build/mac/zip/
ditto -c -k --norsrc build/mac/zip build/release/zelda3-$V-macos.zip
(cd build/release && shasum -a 256 zelda3-* | tee SHA256SUMS)
```

Look inside before you give them to anyone:

- No file may be a ROM (`.sfc`, `.smc`), `zelda3_assets.dat`, a save, a music pack or a sprite.
- `grep -rla -E '/Users/|/private/tmp'` on the unpacked files prints nothing. Do not use `strings -a` for this: it leaves out the load commands and the symbol table.
- `spctl -a -vv` on the Mac app, unpacked from the zip, says `accepted` and `source=Notarized Developer ID`.
- `apksigner verify --print-certs` on the APK shows the same certificate as the last release.

Then test each as a new player does, with [`install.md`](install.md). For the Mac, give the app an empty data folder:

```sh
t=$(mktemp -d)
ditto -x -k build/release/zelda3-$V-macos.zip "$t"
"$t/Zelda3 Launcher.app/Contents/MacOS/Zelda3Launcher" --data-folder "$t/data"
```

### Which files can go on GitHub

| File | On GitHub? | Why |
| --- | --- | --- |
| The Mac app of `--release` (Developer ID, notarized) | Yes | It opens with one normal question. Your developer name is in its signature. |
| The Mac app of `--adhoc` | Only without a developer account | macOS blocks it at the first start, and it has no iCloud. |
| The Mac app that `build-app.sh` makes with no option on a developer's Mac | **No** | It runs only on the Macs in its profile, and the profile inside it can list your devices. |
| The Android app with the debug key | **No** | Nobody could update it later. |
| The iPhone, iPad, and Apple TV app | **No** | It runs only on devices in your Apple account, and its profile can list them. Other people build it themselves, or you use TestFlight. |
| `zelda3.sfc`, `zelda3_assets.dat`, music packs, `.zspr` sprites | **Never** | They are other people's work. |

## 5. Make the public commit

The public branch starts at upstream's last commit, so upstream's whole history and its authors stay visible. Our work goes on top as one commit. The private branch and its messages stay on your Mac.

```sh
git worktree add ../zelda3-public public      # the first time: -b public 45a149d
cd ../zelda3-public
export GIT_AUTHOR_NAME="<public name>" GIT_AUTHOR_EMAIL="<id>+<login>@users.noreply.github.com"
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME" GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
git read-tree -u --reset release-prep   # the files of release-prep, and nothing else
git commit -m "Definitive Version $V: <what is new>"
git diff --stat release-prep
git log -1 --format='%an <%ae>, %cn <%ce>%n%B'
```

- GitHub shows your noreply address under Settings, Emails. The four variables work only in this terminal window. Use the same window for the tag in part 6, because a tag also holds a name and an address.
- `git diff` prints nothing: the two branches hold the same files.
- For a later version, do the same on the branch `public`. A `git merge --squash` gives conflicts there, because the two branches share no commit of ours. First see that nobody changed `public` alone, for example a merged pull request: `git diff public <the last commit of release-prep that you published>` prints nothing.

## 6. Publish

**From here on, other people can see and copy it.** You can delete a repo later, but not the copies.

Choose one. A fork shows "forked from snesrev/zelda3" at the top of the page, and it belongs to upstream's network of forks. A new repo stands alone, and the credit is then in the README and in the history.

```sh
gh repo fork snesrev/zelda3 --clone=false --fork-name <name>        # a fork
gh repo create $REPO --public --description "..."                   # or a new repo
```

### The video in the README

GitHub plays a video in a README only when GitHub itself holds the file. A video file in the repo shows as a link. `gh` uploads it with an issue. The file can have 10 MB at most with a free GitHub account, and 100 MB with a paid one.

```sh
gh repo edit $REPO --enable-issues
printf '![](%s)\n' release-video.mp4 > video-issue.md      # the video lies beside this file
gh issue create --repo $REPO --title "Release video $V" --body-file video-issue.md --attach release-video.mp4
gh issue view <number> --repo $REPO --json body --jq .body
```

The last command prints the link (`https://github.com/user-attachments/assets/...`). Put it in place of the `VIDEO` mark near the top of `README.md`, alone on its line with an empty line above and below. Make the public commit again (`git commit --amend`), then close the issue. Do not delete it.

Then push and tag:

```sh
git remote add public https://github.com/$REPO.git
git push public public:master
git tag -a v$V -m "Version $V"
git push public v$V
```

Push only these two. Never use `git push --all` or `--mirror`: they send the private branches.

Make the release:

```sh
gh release create v$V --repo $REPO --title "Version $V" --notes-file notes.md \
  ../zelda3-release/build/release/*
```

One slow upload stops the whole command, and then there is no release (0.2, 2026-12-26). In that case make the release with `--draft` and no files, send each file with `gh release upload v$V <file> --repo $REPO --clobber`, compare the checksums, and publish it with `gh release edit v$V --repo $REPO --draft=false --latest`.

The notes need five things: what is new, "bring your own ROM", the link to `docs/install.md`, what is not tested, and the thanks to snesrev.

## 7. Look at it as a stranger

1. Open the page in a private window. Check the picture, the links and the credits.
2. Download the files, compare them with `SHA256SUMS` (`shasum -a 256 -c SHA256SUMS`), and open the app.
3. Look at the Actions tab. Upstream's workflow builds each push to `master` on Linux and on a Mac, with warnings as errors. Nobody built this fork on Linux before the first push, so a red mark there is possible. A fork runs no workflow until you turn Actions on in that tab.
4. Check that Issues are on. A fork starts with Issues off (Settings, General).
