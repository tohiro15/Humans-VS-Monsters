@echo off
setlocal
rem This file lives in garrysmod; srcds.exe lives one directory above it.
pushd "%~dp0.."
if not exist srcds.exe (
    echo ERROR: Install this repository in the server's garrysmod directory.
    popd
    exit /b 1
)
start "SRCDS" /B srcds.exe -game garrysmod -conlog -port 27015 -console -conclearlog -condebug -tvdisable -maxplayers 32 +gamemode humanvsmonsters +r_hunkalloclightmaps 0 +map gm_mallparking_plus -tickrate 33 +fps_max 33 +host_workshop_collection "3858145701" +sv_lan 0
popd
endlocal
