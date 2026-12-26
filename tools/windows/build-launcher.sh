#!/bin/zsh
# Builds the launcher for Windows (pc/launcher/windows): the shared C code with mingw-w64 here, and
# the WinUI 3 app in a Windows machine of Parallels Desktop, because Microsoft's XAML compiler runs
# only there. It needs the .NET 11 SDK in %LOCALAPPDATA%\zelda3-tools\dotnet of that machine
# (docs/pc-build.md). Everything of the build stays in %LOCALAPPDATA%\zelda3-tools.
#
# Output: build/windows/launcher (the app) and "build/windows/Zelda3 Launcher.exe" (its starter)
set -euo pipefail
cd "${0:A:h:h:h}"
tools/windows/build-sdl2.sh
out=build/windows app=build/windows/launcher-work machine="${ZELDA3_VM:-Windows 11}"
cc=(x86_64-w64-mingw32-gcc -O2 -Wall -Werror -I .)
rm -rf $app
mkdir -p $app
cp pc/launcher/windows/*.(cs|xaml|csproj|manifest) pc/launcher/icon.svg src/platform/win32/triforce.ico $app/
$cc -shared -static-libgcc -Wl,--export-all-symbols -Wno-format-truncation -Wno-unused-variable -DSTB_IMAGE_IMPLEMENTATION $(build/sdl2-windows/bin/sdl2-config --cflags) \
  pc/launcher/windows/library.c pc/launcher/core.c pc/{pages,settings,files,setup,sync,music}.c src/extract*.c src/util.c \
  -s -o $app/zelda3-core.dll -Wl,-Bstatic $(build/sdl2-windows/bin/sdl2-config --static-libs) -lws2_32
x86_64-w64-mingw32-windres src/platform/win32/zelda3.rc -O coff -o $out/launcher.res
$cc -mwindows pc/launcher/windows/start.c $out/launcher.res -s -o "$out/Zelda3 Launcher.exe"

# Runs a line of cmd.exe there, with the file $input as its input. Its output comes to the file
# $answer. Now and then prlctl fails (255) and does not start the command: then once more. It
# refuses an output that is a file, so a pipe is always between.
input=/dev/null answer=$out/launcher.answer there='%LOCALAPPDATA%\zelda3-tools'
win() {
  local code
  for try in {1..9}; do
    cat $input | prlctl exec $machine --current-user cmd /c "$1" 2>&1 | cat > $answer && return || code=$pipestatus[2]
    [[ $code == 255 ]] || break
  done
  return $code
}
tar --no-mac-metadata --no-xattrs -czf $out/launcher.tgz -C $app .
input=$out/launcher.tgz win "(if not exist $there\\launcher mkdir $there\\launcher) && cd /d $there\\launcher && del /q *.cs *.xaml 2>nul & tar -xzf -"
win "set DOTNET_CLI_TELEMETRY_OPTOUT=1&& set DOTNET_NOLOGO=1&& set NUGET_PACKAGES=$there\\nuget&& set DOTNET_CLI_HOME=$there\\home&& cd /d $there\\launcher && (if exist out rmdir /s /q out) && $there\\dotnet\\dotnet.exe publish Launcher.csproj -c Release -o out && mkdir out\\licenses && copy /y ..\\dotnet\\LICENSE.txt out\\licenses\\dotnet.txt && copy /y ..\\dotnet\\ThirdPartyNotices.txt out\\licenses\\dotnet-notices.txt && copy /y ..\\nuget\\microsoft.windowsappsdk.winui\\2.7.2\\license.txt out\\licenses\\windows-app-sdk.txt && copy /y ..\\nuget\\microsoft.windowsappsdk.winui\\2.7.2\\NOTICE.txt out\\licenses\\windows-app-sdk-notices.txt && tar -czf out.tgz -C out ." || {
  tr -d '\r' < $answer | grep -E 'error|warning' | sort -u >&2 || tail -20 $answer >&2
  exit 1
}
win "type $there\\launcher\\out.tgz"
rm -rf $out/launcher
mkdir -p $out/launcher
tar xzf $answer -C $out/launcher
rm $answer $out/launcher.tgz
echo "Built $out/launcher ($(du -sh $out/launcher | cut -f1 | tr -d ' ')) and its starter"
