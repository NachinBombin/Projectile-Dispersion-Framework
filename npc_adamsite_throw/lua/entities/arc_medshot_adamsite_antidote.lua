-- ============================================================
--  arc_medshot_adamsite_antidote  |  entities/arc_medshot_adamsite_antidote.lua
-- ============================================================

AddCSLuaFile()

ENT.PrintName = "BAL Antidote (Adamsite)"
ENT.Spawnable = true
ENT.Category  = "Arctic's Combat Stims"
ENT.Type      = "anim"
ENT.Base      = "arc_medshot_base"

ENT.Shots = {
    ["adamsite_antidote"] = 1,
}

-- Skin 2 to visually differentiate it from the ChlorPhos syringe
ENT.Skin = 2