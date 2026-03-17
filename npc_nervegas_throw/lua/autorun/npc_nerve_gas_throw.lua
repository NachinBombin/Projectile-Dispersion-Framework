-- ============================================================
--  NPC Nerve Gas Throw  |  npc_nerve_gas_throw.lua
--  Shared (SERVER logic + CLIENT tracer effect).
--
--  Enemy NPCs periodically lob a nerve gas vial (prop_physics)
--  toward the player they are targeting.  On impact the server
--  fires the M9K gas effect and runs its own damage loop that
--  correctly hurts BOTH players and NPCs regardless of who the
--  owner is (m9k_released_poison skips players when owner=NPC).
--
--  CLIENT tracer uses a net message to register vials the
--  instant they are launched — no NWBool polling lag.
--
--  Requires: M9K Specialties (m9k_released_nerve_gas effect)
--
--  [NARCAN PATCH]
--  Exposes NPCNerveGas_NarcanClear(ply) so the Narcan syringe
--  (arctic_med_shots/narcan.lua) can clear this effect on demand.
--  The function lives inside the SERVER block and has closure
--  access to the local playerHighEnd table.
-- ============================================================

-- ============================================================
--  Shared network string declaration (must run on both realms)
-- ============================================================
util.AddNetworkString("NPCNerveGas_ApplyHigh")

-- ============================================================
--  SERVER
-- ============================================================
if SERVER then

AddCSLuaFile()

-- ============================================================
--  ConVars
-- ============================================================
local SHARED_FLAGS = bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY)

local cv_enabled    = CreateConVar("npc_nerve_gas_throw_enabled",    "1",    SHARED_FLAGS, "Enable/disable NPC nerve gas throws.")
local cv_chance     = CreateConVar("npc_nerve_gas_throw_chance",     "0.20", SHARED_FLAGS, "Probability (0–1) that an eligible NPC throws a nerve gas vial each check.")
local cv_interval   = CreateConVar("npc_nerve_gas_throw_interval",   "8",    SHARED_FLAGS, "Seconds between throw-eligibility checks per NPC.")
local cv_cooldown   = CreateConVar("npc_nerve_gas_throw_cooldown",   "18",   SHARED_FLAGS, "Minimum seconds between throws for the same NPC.")
local cv_speed      = CreateConVar("npc_nerve_gas_throw_speed",      "700",  SHARED_FLAGS, "Launch speed of the nerve gas vial (units/s).")
local cv_arc        = CreateConVar("npc_nerve_gas_throw_arc",        "0.25", SHARED_FLAGS, "Upward arc factor (0 = flat, higher = more lob).")
local cv_spawn_dist = CreateConVar("npc_nerve_gas_throw_spawn_dist", "52",   SHARED_FLAGS, "Forward distance from NPC eye to spawn the vial (avoids self-collision).")
local cv_max_dist   = CreateConVar("npc_nerve_gas_throw_max_dist",   "2200", SHARED_FLAGS, "Max distance to player for a throw to be attempted.")
local cv_min_dist   = CreateConVar("npc_nerve_gas_throw_min_dist",   "120",  SHARED_FLAGS, "Min distance to player (no throw if closer than this).")
local cv_spin       = CreateConVar("npc_nerve_gas_throw_spin",       "1",    SHARED_FLAGS, "Apply a random spin impulse to the vial (1 = enabled).")
local cv_announce   = CreateConVar("npc_nerve_gas_throw_announce",   "0",    SHARED_FLAGS, "Print a debug message to console each time an NPC throws.")
local cv_cloud_min  = CreateConVar("npc_nerve_gas_throw_cloud_min",  "150",  SHARED_FLAGS, "Minimum gas cloud radius in units (randomized per detonation).")
local cv_cloud_max  = CreateConVar("npc_nerve_gas_throw_cloud_max",  "300",  SHARED_FLAGS, "Maximum gas cloud radius in units (randomized per detonation).")

-- ============================================================
--  Constants
-- ============================================================

local VIAL_MODEL    = "models/healthvial.mdl"
local VIAL_MATERIAL = "models/weapons/gv/nerve_vial.vmt"

local IMPACT_SPEED  = 80    -- units/s  – detonate when vial slows below this
local MIN_FLIGHT    = 0.25  -- seconds  – ignore speed check before this age
local MAX_VIAL_LIFE = 8     -- seconds  – hard lifetime cap

local vialCounter = 0

-- ============================================================
--  Helpers
-- ============================================================

local NERVE_GAS_THROWERS = {
    ["npc_combine_s"]     = true,
    ["npc_metropolice"]   = true,
    ["npc_combine_elite"] = true,
}

local function IsEligibleThrower(npc)
    if not IsValid(npc) or not npc:IsNPC() then return false end
    return NERVE_GAS_THROWERS[npc:GetClass()] == true
end

local function CalcLaunchVelocity(from, to, speed, arcFactor)
    local dir        = (to - from)
    local horizontal = Vector(dir.x, dir.y, 0)
    local dist       = horizontal:Length()
    if dist < 1 then dist = 1 end
    horizontal:Normalize()
    local velH = horizontal * speed
    local velZ = dist * arcFactor + (to.z - from.z) * 0.3
    velZ = math.Clamp(velZ, -speed * 0.5, speed * 0.8)
    return Vector(velH.x, velH.y, velZ)
end

-- ============================================================
--  Nerve Gas "High" state
-- ============================================================

local GAS_TRANSITION_TIME = 6

-- Per-player table: tracks when their high expires.
-- [NARCAN PATCH] NPCNerveGas_NarcanClear has closure access here
-- because it is defined inside this same SERVER block.
local playerHighEnd = {}

local function ApplyNerveGasHigh(pl)
    if not IsValid(pl) or not pl:IsPlayer() then return end
    if not pl:Alive() then return end

    local now = CurTime()
    local uid = pl:UserID()

    local highDuration = math.Rand(30, 75)

    if (playerHighEnd[uid] or 0) > now then
        playerHighEnd[uid] = math.max(playerHighEnd[uid], now + highDuration)
        pl:SetNWFloat("npc_nervegas_high_end", playerHighEnd[uid])
        return
    end

    playerHighEnd[uid] = now + highDuration

    net.Start("NPCNerveGas_ApplyHigh")
        net.WriteFloat(now)
        net.WriteFloat(playerHighEnd[uid])
    net.Send(pl)

    pl:SetNWFloat("npc_nervegas_high_start", now)
    pl:SetNWFloat("npc_nervegas_high_end",   playerHighEnd[uid])

    local commands = { "left", "right", "moveleft", "moveright", "duck", "attack" }
    local numHits  = math.random(1, 3)

    for i = 1, numHits do
        timer.Simple(math.Rand(2, 8), function()
            if not IsValid(pl) then return end
            if not pl:Alive() then return end
            if (playerHighEnd[uid] or 0) < CurTime() then return end

            local cmd = commands[math.random(1, #commands)]
            pl:ConCommand("+" .. cmd)
            timer.Simple(math.Rand(0.3, 0.9), function()
                if not IsValid(pl) then return end
                pl:ConCommand("-" .. cmd)
            end)
        end)
    end

    timer.Simple(highDuration * 0.45, function()
        if not IsValid(pl) then return end
        if not pl:Alive() then return end
        if (playerHighEnd[uid] or 0) < CurTime() then return end

        local cmd = commands[math.random(1, #commands)]
        pl:ConCommand("+" .. cmd)
        timer.Simple(math.Rand(0.4, 1.0), function()
            if not IsValid(pl) then return end
            pl:ConCommand("-" .. cmd)
        end)
    end)

    timer.Simple(highDuration * 0.75, function()
        if not IsValid(pl) then return end
        if not pl:Alive() then return end
        if (playerHighEnd[uid] or 0) < CurTime() then return end

        local numLate = math.random(1, 2)
        for i = 1, numLate do
            local cmd = commands[math.random(1, #commands)]
            pl:ConCommand("+" .. cmd)
            timer.Simple(math.Rand(0.5, 1.2), function()
                if not IsValid(pl) then return end
                pl:ConCommand("-" .. cmd)
            end)
        end
    end)
end

-- ============================================================
--  Detonation
-- ============================================================

local function DetonateGas(pos, owner, uid)

    local gas = EffectData()
    gas:SetOrigin(pos)
    gas:SetEntity(IsValid(owner) and owner or game.GetWorld())
    gas:SetScale(1)
    util.Effect("m9k_released_nerve_gas", gas)

    local GAS_RADIUS        = math.Rand(cv_cloud_min:GetFloat(), cv_cloud_max:GetFloat())
    local GAS_DURATION_FLEE = 18

    local function EmitDangerHint()
        local hint = ents.Create("ai_sound")
        if not IsValid(hint) then return end
        hint:SetPos(pos)
        hint:SetKeyValue("soundtype", "8")
        hint:SetKeyValue("exetime",   "3")
        hint:SetKeyValue("radius",    tostring(math.floor(GAS_RADIUS)))
        hint:Spawn()
        hint:Activate()
        hint:Fire("EmitAISound", "", 0)
        timer.Simple(3.1, function()
            if IsValid(hint) then hint:Remove() end
        end)
    end

    local fleeTimer = "NerveGasFlee_" .. uid
    local fleeTicks = math.floor(GAS_DURATION_FLEE / 3)
    EmitDangerHint()
    timer.Create(fleeTimer, 3, fleeTicks, function()
        EmitDangerHint()
    end)

    local GAS_DAMAGE   = 70
    local GAS_DURATION = 18
    local GAS_TICK     = 0.1

    local ticks     = math.floor(GAS_DURATION / GAS_TICK)
    local timerName = "NerveGasDmg_" .. uid
    local attacker  = IsValid(owner) and owner or game.GetWorld()
    local inflictor = game.GetWorld()

    timer.Create(timerName, GAS_TICK, ticks, function()
        local atk = IsValid(attacker) and attacker or game.GetWorld()

        for _, ent in ipairs(ents.FindInSphere(pos, GAS_RADIUS)) do
            if not IsValid(ent) then continue end
            if not ent:IsPlayer() and not ent:IsNPC() then continue end

            local dist    = ent:GetPos():Distance(pos)
            local falloff = 1 - math.Clamp(dist / GAS_RADIUS, 0, 1)
            local dmgAmt  = math.max(1, GAS_DAMAGE * falloff)

            local dmginfo = DamageInfo()
            dmginfo:SetDamage(dmgAmt)
            dmginfo:SetBaseDamage(dmgAmt)
            dmginfo:SetDamageType(DMG_BLAST)
            dmginfo:SetAttacker(atk)
            dmginfo:SetInflictor(game.GetWorld())
            dmginfo:SetDamagePosition(pos)
            dmginfo:SetDamageForce((ent:GetPos() - pos):GetNormalized() * dmgAmt * 8)
            ent:TakeDamageInfo(dmginfo)

            -- Gas mask wearers still take full cell-destroying damage
            -- but are completely immune to all dizziness/visual effects.
            if ent:IsPlayer() and not ent.GASMASK_Equiped then
                ApplyNerveGasHigh(ent)
            end
        end
    end)
end

-- ============================================================
--  Throw logic
-- ============================================================

local function ThrowNerveGas(npc, target)

    do
        local gestureAct  = ACT_GESTURE_RANGE_ATTACK_THROW
        local fallbackAct = ACT_RANGE_ATTACK_THROW
        local seq = npc:SelectWeightedSequence(gestureAct)
        if seq <= 0 then
            seq = npc:SelectWeightedSequence(fallbackAct)
            if seq > 0 then gestureAct = fallbackAct end
        end
        if seq > 0 then npc:AddGesture(gestureAct) end
    end

    npc.__nerve_gas_lastThrow = CurTime()
    local distAtTrigger = npc:GetPos():Distance(target:GetPos())

    timer.Simple(1, function()

        if not IsValid(npc) or not IsValid(target) then return end

        local targetPos = target:GetPos() + Vector(0, 0, 36)
        local npcEyePos = npc:EyePos()
        local toTarget  = (targetPos - npcEyePos):GetNormalized()
        local spawnDist = cv_spawn_dist:GetFloat()
        local spawnPos  = npcEyePos + toTarget * spawnDist

        local tr = util.TraceLine({
            start  = npcEyePos,
            endpos = spawnPos,
            filter = { npc },
            mask   = MASK_SOLID_BRUSHONLY,
        })
        if tr.Hit then
            spawnPos = npcEyePos + toTarget * (tr.Fraction * spawnDist * 0.85)
        end

        local vial = ents.Create("prop_physics")
        if not IsValid(vial) then return end

        local eyeAng = toTarget:Angle()
        vial:SetModel(VIAL_MODEL)
        vial:SetMaterial(VIAL_MATERIAL)
        vial:SetPos(spawnPos + eyeAng:Right() * 6 + eyeAng:Up() * -2)
        vial:SetAngles(npc:GetAngles() + Angle(-90, 0, 0))
        vial:SetCollisionGroup(COLLISION_GROUP_PROJECTILE)
        vial:Spawn()
        vial:Activate()

        vial.NerveGasOwner = npc

        local phys = vial:GetPhysicsObject()
        if IsValid(phys) then
            local speed = cv_speed:GetFloat()
            local vel   = CalcLaunchVelocity(spawnPos, targetPos, speed, cv_arc:GetFloat())
            phys:SetVelocity(vel)

            if cv_spin:GetBool() then
                local spin   = vel:GetNormalized() * math.random(5, 10)
                local offset = vial:LocalToWorld(vial:OBBCenter())
                             + Vector(0, 0, math.random(10, 15))
                phys:ApplyForceOffset(spin, offset)
            end

            phys:Wake()
        end

        if cv_announce:GetBool() then
            print(string.format(
                "[NPC Nerve Gas Throw] %s threw at %s (dist: %.0f)",
                npc:GetClass(), target:Nick(), distAtTrigger
            ))
        end

        vialCounter = vialCounter + 1
        local uid       = vialCounter
        local spawnTime = CurTime()
        local timerName = "NerveGasVial_" .. uid

        timer.Create(timerName, 0.05, 0, function()

            if not IsValid(vial) then
                timer.Remove(timerName)
                DetonateGas(spawnPos, npc, uid)
                return
            end

            local age   = CurTime() - spawnTime
            local phys2 = vial:GetPhysicsObject()
            local spd2  = IsValid(phys2) and phys2:GetVelocity():Length() or 0

            local impacted = (age > MIN_FLIGHT) and (spd2 < IMPACT_SPEED)
            local expired  = (age > MAX_VIAL_LIFE)

            if impacted or expired then
                local gasPos = vial:GetPos()
                local owner  = vial.NerveGasOwner
                vial:Remove()
                timer.Remove(timerName)
                DetonateGas(gasPos, owner, uid)
            end
        end)

    end)  -- end timer.Simple

    return true
end

-- ============================================================
--  Per-NPC state initialisation (lazy)
-- ============================================================

local function InitNPCState(npc)
    if not IsValid(npc) then return end
    if npc.__nerve_gas_hooked then return end
    npc.__nerve_gas_hooked    = true
    npc.__nerve_gas_nextCheck = CurTime() + math.Rand(1, cv_interval:GetFloat())
    npc.__nerve_gas_lastThrow = 0
end

-- ============================================================
--  Main Think loop
-- ============================================================

timer.Create("NPCNerveGasThrow_Think", 0.5, 0, function()
    if not cv_enabled:GetBool() then return end

    local now      = CurTime()
    local interval = cv_interval:GetFloat()
    local cooldown = cv_cooldown:GetFloat()
    local chance   = cv_chance:GetFloat()
    local maxDist  = cv_max_dist:GetFloat()
    local minDist  = cv_min_dist:GetFloat()

    for _, npc in ipairs(ents.GetAll()) do
        if not IsValid(npc) or not npc:IsNPC() then continue end
        if not IsEligibleThrower(npc) then continue end

        InitNPCState(npc)

        if now < (npc.__nerve_gas_nextCheck or 0) then continue end
        npc.__nerve_gas_nextCheck = now + interval + math.Rand(-1, 1)

        if now - (npc.__nerve_gas_lastThrow or 0) < cooldown then continue end

        if npc:Health() <= 0 then continue end
        local enemy = npc:GetEnemy()
        if not IsValid(enemy) or not enemy:IsPlayer() then continue end
        if not enemy:Alive() then continue end

        local dist = npc:GetPos():Distance(enemy:GetPos())
        if dist > maxDist or dist < minDist then continue end

        local losTr = util.TraceLine({
            start  = npc:EyePos(),
            endpos = enemy:EyePos(),
            filter = { npc },
            mask   = MASK_SOLID,
        })
        if losTr.Entity ~= enemy and losTr.Fraction < 0.85 then continue end

        if math.random() > chance then continue end

        ThrowNerveGas(npc, enemy)
    end
end)

-- ============================================================
--  Startup message
-- ============================================================

hook.Add("InitPostEntity", "NPCNerveGasThrow_Init", function()
    print("[NPC Nerve Gas Throw] Addon loaded.")
    print("[NPC Nerve Gas Throw] Use 'npc_nerve_gas_throw_*' convars to configure.")
    print("[NPC Nerve Gas Throw] Requires M9K Specialties (m9k_released_nerve_gas effect).")
    print("[NPC Nerve Gas Throw] Narcan support: active.")
    print("[NPC Nerve Gas Throw] Gas mask support: active (effects blocked, damage unaffected).")
end)

-- Clear the high immediately when a player dies.
hook.Add("PlayerDeath", "NPCNerveGasThrow_ClearOnDeath", function(pl)
    if not IsValid(pl) then return end
    local uid = pl:UserID()
    playerHighEnd[uid] = nil
    pl:SetNWFloat("npc_nervegas_high_start", 0)
    pl:SetNWFloat("npc_nervegas_high_end",   0)
    net.Start("NPCNerveGas_ApplyHigh")
        net.WriteFloat(0)
        net.WriteFloat(0)
    net.Send(pl)
end)

-- ============================================================
--  [NARCAN PATCH] Global clear function
--  Called by arctic_med_shots/narcan.lua via:
--      if NPCNerveGas_NarcanClear then
--          NPCNerveGas_NarcanClear(ply)
--      end
--  Defined inside the SERVER block so it has closure access
--  to the local playerHighEnd table above.
--  Reuses the existing NPCNerveGas_ApplyHigh net message with
--  (0, 0) -- identical to what PlayerDeath already does --
--  so no new network strings are needed.
-- ============================================================

--- Clears the nerve gas disorientation high for a player immediately.
function NPCNerveGas_NarcanClear(ply)
    if not IsValid(ply) then return end

    local uid = ply:UserID()

    -- Zero the server-side expiry so all pending high timer callbacks
    -- find (playerHighEnd[uid] or 0) < CurTime() and self-abort.
    playerHighEnd[uid] = nil

    -- Zero the NWFloat fallback values used by late-joiners.
    ply:SetNWFloat("npc_nervegas_high_start", 0)
    ply:SetNWFloat("npc_nervegas_high_end",   0)

    -- Send ApplyHigh(0, 0) to the client. The client receiver sets
    -- cl_highStart = 0 and cl_highEnd = 0, which immediately stops
    -- the motion blur, green tint, and CalcView sway on the next frame.
    net.Start("NPCNerveGas_ApplyHigh")
        net.WriteFloat(0)
        net.WriteFloat(0)
    net.Send(ply)
end

end  -- SERVER

-- ============================================================
--  CLIENT
-- ============================================================
if CLIENT then

local GAS_HIGH_TRANSITION = 6
local GAS_HIGH_INTENSITY  = 1

local cl_highStart = 0
local cl_highEnd   = 0

-- Receives both the normal ApplyHigh trigger AND the Narcan
-- clear (which sends 0, 0 for both values).
net.Receive("NPCNerveGas_ApplyHigh", function()
    cl_highStart = net.ReadFloat()
    cl_highEnd   = net.ReadFloat()
end)

local function DoNerveGasHigh()
    local pl = LocalPlayer()
    if not IsValid(pl) then return end

    local now = CurTime()

    local highStart = cl_highStart
    local highEnd   = cl_highEnd

    if highStart == 0 then
        highStart = pl:GetNWFloat("npc_nervegas_high_start", 0)
        highEnd   = pl:GetNWFloat("npc_nervegas_high_end",   0)
    end

    if highStart == 0 or highEnd <= now then return end

    local blurFactor = 0

    if highStart + GAS_HIGH_TRANSITION > now then
        local s = highStart
        local e = s + GAS_HIGH_TRANSITION
        blurFactor = ((now - s) / (e - s)) * GAS_HIGH_INTENSITY

    elseif highEnd - GAS_HIGH_TRANSITION < now then
        local e = highEnd
        local s = e - GAS_HIGH_TRANSITION
        blurFactor = (1 - (now - s) / (e - s)) * GAS_HIGH_INTENSITY

    else
        blurFactor = GAS_HIGH_INTENSITY
    end

    blurFactor = math.Clamp(blurFactor, 0, 1)

    DrawMotionBlur(0.03, blurFactor, 0)

    if blurFactor > 0 then
        render.SetColorModulation(
            0.6 + (1 - blurFactor) * 0.4,
            1,
            0.6 + (1 - blurFactor) * 0.4
        )
    end
end

hook.Add("RenderScreenspaceEffects", "NPCNerveGasThrow_High", DoNerveGasHigh)

hook.Add("PostRender", "NPCNerveGasThrow_HighReset", function()
    if cl_highEnd > 0 and cl_highEnd <= CurTime() then
        render.SetColorModulation(1, 1, 1)
        cl_highStart = 0
        cl_highEnd   = 0
    end
end)

end  -- CLIENT
