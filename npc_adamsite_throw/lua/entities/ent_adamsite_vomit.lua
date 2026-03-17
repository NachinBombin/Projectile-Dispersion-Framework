-- ============================================================
--  ent_adamsite_vomit  |  lua/entities/ent_adamsite_vomit.lua
--
--  Physics setup mirrors ent_vomit (Diablos) verbatim:
--    PhysicsInitSphere(10)  — sphere collider, clean arc
--    COLLISION_GROUP_DEBRIS — does not collide with the shooter
--    ParticleEffect("slime_splash_01_droplets") on impact — same as original
--
--  Visual: SpriteTrail in weapon_vomit brown (Color(156,81,5)) is
--  added on top.  The trail IS the visible vomit stream.
--  Per-spawn hue shift keeps each heave slightly different.
-- ============================================================

AddCSLuaFile()

ENT.Type      = "anim"
ENT.Base      = "base_anim"
ENT.PrintName = "Adamsite Vomit"
ENT.Spawnable = false

if CLIENT then
    function ENT:Draw() self:DrawModel() end
    function ENT:IsTranslucent() return true end
end

function ENT:Initialize()
    self:SetModel("models/alyx_emptool_prop.mdl")
    self:SetMaterial("models/effects/vol_light001")

    -- Sphere collider — matches ent_vomit exactly.
    -- Sphere radius 10 gives a clean arc without mesh-edge snagging.
    self:PhysicsInitSphere(10)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:DrawShadow(false)

    -- DEBRIS so the projectile never collides with its own shooter.
    self:SetCollisionGroup(COLLISION_GROUP_DEBRIS)

    -- SpriteTrail is CLIENT-only and may be nil in some GMod builds/contexts.
    -- Double-guard: realm check + explicit nil check to satisfy the Lua Patcher.
    if CLIENT and util.SpriteTrail then
        local colortrail = Color(
            math.Clamp(156 + math.random(-20, 20), 80, 210),
            math.Clamp(81  + math.random(-15, 15), 40, 120),
            5
        )
        util.SpriteTrail(self, 0, colortrail, false, 10, 60, 1, .0072, "trails/plasma.vmt")
    end

    local phys = self:GetPhysicsObject()
    if IsValid(phys) then
        phys:EnableGravity(true)
        phys:Wake()
    end

    if SERVER then
        -- Auto-remove if it never hits anything (rolls off into void etc.)
        timer.Simple(4, function()
            if IsValid(self) then self:Remove() end
        end)
    end
end

if SERVER then
    function ENT:PhysicsCollide(data, phys)
        if data.Speed < 40 then return end

        -- Slime splash particle — verbatim from ent_vomit (Diablos).
        ParticleEffect("slime_splash_01_droplets", data.HitPos, data.HitNormal:Angle())

        -- Ground decals + client particle emitters at impact point.
        -- SpawnVomitSplatFX defined in npc_adamsite_gas_throw.lua.
        -- Guard: function may not be present on maps without the gas addon.
        if SpawnVomitSplatFX then
            SpawnVomitSplatFX(data.HitPos, data.HitNormal)
        end

        timer.Simple(0, function()
            if IsValid(self) then self:Remove() end
        end)
    end
end
