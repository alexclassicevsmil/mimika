#!/bin/sh
# Автотест: голос из синтетического WAV + запуск GMod, кадры в data/mimika/test/, игра закрывается сама.
# Запуск: sh tools/selftest.sh   (GMod и mic.bat должны быть закрыты)
cd "$(dirname "$0")/.."
G=/e/Steam/steamapps/common/GarrysMod/garrysmod
T=$G/addons/iftest_tmp
W=tools/_vowels.wav
# 64-битная игра называется gmod_win64.exe, 32-битная gmod.exe
running() { tasklist | grep -q -i -E "gmod(_win64)?\.exe"; }
running && { echo "GMod уже запущен"; exit 1; }
PYTHONIOENCODING=utf-8 python tools/test_voice.py $W | tail -1
rm -rf $G/data/mimika/test
mkdir -p $T && cp -r tools/${1:-selftest}/lua $T/
L=$(wc -l < $G/console.log 2>/dev/null || echo 0)
python mic/mic.py --play $W --seconds 240 &
MIC=$!
/e/Steam/steam.exe -applaunch 4000 -condebug +gamemode sandbox +maxplayers 2 +sv_lan 1 +map gm_construct >/dev/null 2>&1 &
new() { tail -n +$((L+1)) $G/console.log; }
i=0; until new | grep -q "IFTEST\] done"; do i=$((i+1)); [ $i -gt 60 ] && { echo "ТАЙМАУТ: тест НЕ прошёл"; break; }; sleep 4; done
sleep 2
# закрытие окна GMod игнорирует; процесс точно наш: выше проверено, что до теста игра не была запущена
powershell -NoProfile -Command "Get-Process gmod,gmod_win64 -ErrorAction SilentlyContinue | Stop-Process -Force"
kill $MIC 2>/dev/null
sleep 6
running && echo "ВНИМАНИЕ: GMod не закрылся"
rm -rf "$T" $W
new | grep -E "IFTEST|mimika|iftest|ERROR\]|emotiguy.*:[0-9]+:" | grep -v "saved data" | head -60
