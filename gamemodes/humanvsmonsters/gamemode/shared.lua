-- HumanVsMonsters | Shared gamemode entry point

DeriveGamemode("sandbox")

HVM = HVM or {}
HVM.Name = "HumanVsMonsters"
HVM.Version = "0.1.0"

GM.Name = "Люди VS Монстры"
GM.Author = "HumanVsMonsters Team"
GM.TeamBased = false -- We will use our own team picker; never show Sandbox's picker.

function GM:GetGameDescription()
    return "Люди VS Монстры"
end

include("core/sh_init.lua")
