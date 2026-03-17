-- ============================================================
--  arc_medshot_bzm_antidote  |  entities/arc_medshot_bzm_antidote.lua
--
--  Spawnable world pickup entity for the BZM Antidote injector.
--  Inherits all pickup, touch, and draw logic from arc_medshot_base.
--  On touch, adds 1x "bzm_antidote" to the player's
--  ArcticMedShots inventory.
-- ============================================================

AddCSLuaFile()

ENT.PrintName = "BZM-Rx Antidote"
ENT.Spawnable = true
ENT.Category  = "Arctic's Combat Stims"
ENT.Type      = "anim"
ENT.Base      = "arc_medshot_base"

ENT.Shots = {
    ["bzm_antidote"] = 1,
}

-- Skin 2 = second alternate syringe colour (blue tint, distinct
-- from Narcan skin 0 and ChlorPhos-Rx skin 1).
-- Update to match the Skin value set in arctic_med_shots/bzm_antidote.lua.
ENT.Skin = 5

-- Optional: uncomment and set a material path to override the syringe texture.
-- ENT.ShotMaterial = "models/weapons/v_models/arc_vm_healthshot/shot_bzm_antidote"
