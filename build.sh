#!/bin/bash
# Build only Glovebox.exe from the repo, with relative paths and no game DLLs. GitHub Actions uses this (bash build.sh exe).
if [ "$1" = exe ]; then
  set -e; cd "$(dirname "$0")"; mkdir -p out
  x86_64-w64-mingw32-windres src/app.rc -O res -o out/app.res 2>/dev/null || x86_64-w64-mingw32-windres --preprocessor=cat src/app.rc -O res -o out/app.res
  R="-r:System.IO.Compression.dll -r:System.IO.Compression.FileSystem.dll -r:System.Core.dll -r:System.Web.Extensions.dll"
  RES=""; for f in LiberationSans-Bold.ttf app.ico; do RES="$RES -resource:assets/$f,$f"; done
  RES="$RES -resource:src/ru-app.txt,ru-app.txt -resource:workshop/core/glovebox/ru.txt,ru.txt"
  mcs -target:winexe -platform:anycpu -optimize+ -sdk:4.5 -out:out/Glovebox.exe -win32res:out/app.res $RES -resource:assets/NOTICES.txt,NOTICES.txt src/*.cs $R -r:System.Windows.Forms.dll -r:System.Drawing.dll
  V=$(grep -oE '"FileVersion", "[0-9.]+"' src/app.rc | grep -oE "[0-9]+(\.[0-9]+)+" | sed "s/\.0$//")
  printf "version=%s sha256=%s\n" "$V" "$(sha256sum out/Glovebox.exe | cut -d" " -f1)" > out/version.txt; cat out/version.txt; exit
fi
set -e; cd /home/claude/glovebox; M="/mnt/user-data/uploads/The Long Drive/TheLongDrive_Data/Managed"; B=/tmp/bep/x/BepInEx/core
mcs -target:library -out:plugin/Glovebox.Tuneup.dll -optimize+ plugin/Tuneup.cs -r:$B/BepInEx.dll -r:$B/0Harmony.dll "-r:$M/UnityEngine.CoreModule.dll" "-r:$M/UnityEngine.dll" -r:/usr/lib/mono/4.5/Facades/netstandard.dll
for d in "$M"/*.dll; do case "$d" in *mscorlib*|*/System.dll|*System.Core*|*netstandard*) ;; *) echo "-r:\"$d\"";; esac; done > out/refs.rsp; echo "-r:$B/BepInEx.dll -r:$B/0Harmony.dll -r:/usr/lib/mono/4.5/Facades/netstandard.dll" >> out/refs.rsp
MR=""; for f in BarlowMedium BarlowSemiBold; do MR="$MR -resource:assets/$f.ttf,$f.ttf"; done
mcs -target:library -optimize+ -out:menu/Glovebox.Menu.dll @out/refs.rsp menu/MenuCore.cs menu/MenuUnity.cs $MR
# The plugins for the old game go into download/old-game-loader-N.zip, not into the exe. A changed one needs a new N and its checksum in src/Core.cs.
R="-r:System.IO.Compression.dll -r:System.IO.Compression.FileSystem.dll -r:System.Core.dll -r:System.Web.Extensions.dll"
if [ "$1" = test ]; then mcs -debug -out:out/tests.exe src/Core.cs src/ModFile.cs src/Updater.cs src/Shop.cs src/Outside.cs src/Second.cs src/Suggest.cs src/Wheel.cs plugin/Tuneup.cs test/Tests.cs $R -r:$B/BepInEx.dll -r:$B/0Harmony.dll "-r:$M/UnityEngine.CoreModule.dll" "-r:$M/UnityEngine.dll" -r:/usr/lib/mono/4.5/Facades/netstandard.dll; exit; fi
x86_64-w64-mingw32-windres src/app.rc -O res -o out/app.res 2>/dev/null || x86_64-w64-mingw32-windres --preprocessor=cat src/app.rc -O res -o out/app.res
RES=""; for f in LiberationSans-Bold.ttf app.ico; do RES="$RES -resource:assets/$f,$f"; done
W=/home/claude/gbrepo/workshop/core/glovebox/ru.txt; RES="$RES -resource:src/ru-app.txt,ru-app.txt -resource:$W,ru.txt"   # the mods' words are the same file the game uses
mcs -target:winexe -platform:anycpu -optimize+ -sdk:4.5 -out:out/Glovebox.exe -win32res:out/app.res $RES -resource:assets/NOTICES.txt,NOTICES.txt src/*.cs $R -r:System.Windows.Forms.dll -r:System.Drawing.dll
V=$(grep -oE '"FileVersion", "[0-9.]+"' src/app.rc | grep -oE "[0-9]+(\.[0-9]+)+" | sed "s/\.0\$//"); printf "version=%s sha256=%s\n" "$V" "$(sha256sum out/Glovebox.exe | cut -d" " -f1)" > out/version.txt; cat out/version.txt; ls -la out/Glovebox.exe
