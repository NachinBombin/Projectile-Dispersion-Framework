-- ============================================================
--  NPC K-Aerosol Gas Throw  |  npc_kaerosol_gas_throw.lua
--  Shared (SERVER logic + CLIENT trail + screen effects).
--
--  Enemy NPCs periodically lob a pressurised K-Aerosol canister
--  toward the player they are targeting.  On impact a white-grey
--  aerosol cloud disperses.  The cloud deals NO damage but applies
--  a multi-stage paralytic effect to any player caught inside.
--
--  Effect phases (driven by elapsed exposure time):
--
--    Phase 1  (0-5 s):
--      Movement slows sharply (~60% speed cut, friction rising).
--      No visual changes yet.
--
--    Phase 2  (5-15 s):
--      Near-immobility (friction 80, ~8 u/s walk speed).
--      DrawColorModify: contrast spikes then collapses, saturation
--      bleeds to greyscale, brightness crashes toward -0.92.
--      HUDPaint black rect pulses at 2.5 Hz, climbing to ~245 alpha.
--
--    Phase 3a (15-20 s) — UNCONSCIOUSNESS:
--      Flat, unwavering 255 black (no pulse — consciousness is gone).
--      CreateMove zeroes all inputs each frame.
--      DSP 31 (heavy muffle) applied server-side.
--      DrawColorModify held at peak collapse (contrast 0.35, bri -0.92).
--      Player is completely defenseless for ~5 seconds.
--
--    Phase 3b (20 s) — WAKEUP ANIMATION:
--      Server spawns xen_teleport_intro (AnimType "fall").
--      Lima XTE randomly picks one of its 3 fall animations:
--        uc_wakeup    — slow ground recovery
--        rp_wakeup    — rapid push-up recovery
--        blackout_exit1 — sluggish Black Shift wake
--      Each plays SCREENFADE.IN from black, fading into the
--      first-person wakeup sequence.  Our hooks suppress as soon
--      as the Lima entity is valid so there is no double effect.
--      After animation, player remains impaired until duration ends.
--
--  [DEPENDENCY]
--  Requires "Black Mesa FP Animations" (Lima XTE) for Phase 3b.
--  If xen_teleport_intro is not installed the addon degrades
--  gracefully: Phase 3a still runs fully (black, DSP, lock).
--  When the server timer fires and Lima is absent, the screen
--  stays black for the remainder of the effect duration, then
--  clears when the K-Aerosol effect expires naturally.
--
--  [ANTIDOTE COMPATIBILITY]
--  Exposes NPCKAerosol_NarcanClear(ply) globally.
--  Add the following guard in arctic_med_shots/narcan.lua:
--      if NPCKAerosol_NarcanClear then
--          NPCKAerosol_NarcanClear(ply)
--      end
--
--  NPCs are NOT affected (cloud applies to players only).
--  Gas mask (g4p_gasmask) wearers are fully immune.
-- ============================================================

util.AddNetworkString("NPCKAerosol_VialSpawned")
util.AddNetworkString("NPCKAerosol_CloudEffect")
util.AddNetworkString("NPCKAerosol_ApplyEffect")
util.AddNetworkString("NPCKAerosol_WakeupDone")   -- client → server: Lima anim just finished

-- ============================================================
--  SERVER
-- ============================================================
if SERVER then

AddCSLuaFile()

local SHARED_FLAGS = bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY)

local cv_enabled    = CreateConVar("npc_kaerosol_gas_throw_enabled",    "1",    SHARED_FLAGS, "Enable/disable NPC K-Aerosol gas throws.")
local cv_chance     = CreateConVar("npc_kaerosol_gas_throw_chance",     "0.20", SHARED_FLAGS, "Probability (0-1) that an eligible NPC throws each check.")
local cv_interval   = CreateConVar("npc_kaerosol_gas_throw_interval",   "8",    SHARED_FLAGS, "Seconds between throw-eligibility checks per NPC.")
local cv_cooldown   = CreateConVar("npc_kaerosol_gas_throw_cooldown",   "18",   SHARED_FLAGS, "Minimum seconds between throws for the same NPC.")
local cv_speed      = CreateConVar("npc_kaerosol_gas_throw_speed",      "700",  SHARED_FLAGS, "Launch speed of the canister (units/s).")
local cv_arc        = CreateConVar("npc_kaerosol_gas_throw_arc",        "0.25", SHARED_FLAGS, "Upward arc factor (0 = flat, higher = more lob).")
local cv_spawn_dist = CreateConVar("npc_kaerosol_gas_throw_spawn_dist", "52",   SHARED_FLAGS, "Forward distance from NPC eye to spawn the canister.")
local cv_max_dist   = CreateConVar("npc_kaerosol_gas_throw_max_dist",   "2200", SHARED_FLAGS, "Max distance to player for a throw to be attempted.")
local cv_min_dist   = CreateConVar("npc_kaerosol_gas_throw_min_dist",   "120",  SHARED_FLAGS, "Min distance to player (no throw if closer than this).")
local cv_spin       = CreateConVar("npc_kaerosol_gas_throw_spin",       "1",    SHARED_FLAGS, "Apply a random spin impulse to the canister (1 = enabled).")
local cv_announce   = CreateConVar("npc_kaerosol_gas_throw_announce",   "0",    SHARED_FLAGS, "Print a debug message to console on each throw.")
local cv_cloud_min  = CreateConVar("npc_kaerosol_gas_throw_cloud_min",  "150",  SHARED_FLAGS, "Minimum gas cloud radius in units.")
local cv_cloud_max  = CreateConVar("npc_kaerosol_gas_throw_cloud_max",  "300",  SHARED_FLAGS, "Maximum gas cloud radius in units.")
local cv_high_min   = CreateConVar("npc_kaerosol_gas_throw_high_min",   "25",   SHARED_FLAGS, "Minimum effect duration in seconds.")
local cv_high_max   = CreateConVar("npc_kaerosol_gas_throw_high_max",   "60",   SHARED_FLAGS, "Maximum effect duration in seconds.")

-- ============================================================
--  Constants
-- ============================================================

local VIAL_MODEL   = "models/healthvial.mdl"

local IMPACT_SPEED  = 80
local MIN_FLIGHT    = 0.25
local MAX_VIAL_LIFE = 8

-- Elapsed time at which Phase 3a begins (input lock + DSP + flat black).
-- Mirrored in CLIENT block — both must be identical.
local PARALYSIS_ELAPSED   = 15

-- Seconds of flat unconsciousness before the wakeup animation fires.
local UNCONSCIOUS_DURATION = 5

local vialCounter = 0

-- ============================================================
--  Eligible NPC throwers
-- ============================================================

local KAEROSOL_THROWERS = {
    ["npc_combine_s"]     = true,
    ["npc_metropolice"]   = true,
    ["npc_combine_elite"] = true,
}

local function IsEligibleThrower(npc)
    if not IsValid(npc) or not npc:IsNPC() then return false end
    return KAEROSOL_THROWERS[npc:GetClass()] == true
end

-- ============================================================
--  Launch helper
-- ============================================================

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
--  State tables  (all keyed by UserID)
-- ============================================================

local playerKAerosolEnd       = {}
local playerKAerosolStart     = {}
local playerOrigWalk          = {}
local playerOrigRun           = {}
local playerOrigFric          = {}  -- original friction before first modification
-- Set to true once the 5-second unconscious timer has been started.
-- Prevents re-entry on each tick.
local playerUnconsciousArmed  = {}
local playerWakeupTime        = {}  -- CurTime() when Lima wakeup anim finished (from client signal)
local FRICTION_RECOVERY_TIME  = 1.5  -- seconds to ramp friction 80 → origFric after waking up

-- ============================================================
--  Movement impairment factor
--    0-5 s  : 0.0 → 0.6
--    5-15 s : 0.6 → 1.0
--    15 s+  : 1.0
-- ============================================================

local function GetKAerosolMoveFactor(elapsed)
    if elapsed <= 0  then return 0   end
    if elapsed <  5  then return math.Remap(elapsed,  0,  5, 0.0, 0.6) end
    if elapsed < 15  then return math.Remap(elapsed,  5, 15, 0.6, 1.0) end
    return 1.0
end

local function ApplyKAerosolMovement(pl, factor)
    if not IsValid(pl) then return end
    local uid      = pl:UserID()
    local origWalk = playerOrigWalk[uid] or 150
    local origRun  = playerOrigRun[uid]  or 200
    local origFric = playerOrigFric[uid] or 1

    pl:SetWalkSpeed(math.max(math.floor(origWalk * (1 - factor * 0.947)), 8))
    pl:SetRunSpeed( math.max(math.floor(origRun  * (1 - factor * 0.950)), 10))
    pl:SetFriction(math.Remap(factor, 0, 1, origFric, 80))
end

local function RestoreKAerosolMovement(pl)
    if not IsValid(pl) then return end
    local uid = pl:UserID()

    pl:SetWalkSpeed(playerOrigWalk[uid] or 150)
    pl:SetRunSpeed(playerOrigRun[uid]  or 200)
    pl:SetFriction(playerOrigFric[uid] or 1)

    if playerDSPActive[uid] then
        pl:SetDSP(0, false)
        playerDSPActive[uid] = nil
    end

    local limeAnim = pl:GetNW2Entity("xen_teleport_effect")
    if IsValid(limeAnim) then
        limeAnim:Remove()
    end

    playerUnconsciousArmed[uid] = nil
    playerWakeupTime[uid]       = nil
    playerOrigWalk[uid]         = nil
    playerOrigRun[uid]          = nil
    playerOrigFric[uid]         = nil
end

-- ============================================================
--  Spawn Lima XTE fall animation (Phase 3b).
--
--  AnimType "fall" contains the 3 low-velocity fall animations.
--  Lima's StartIntro calls table.Random internally so a different
--  one plays every time:
--    uc_wakeup       — slow ground recovery    (SCREENFADE.IN 2 s)
--    rp_wakeup       — rapid push-up recovery  (SCREENFADE.IN 2 s)
--    blackout_exit1  — sluggish BS wake         (SCREENFADE.IN 1.4 s)
--  Each func calls ply:ScreenFade(SCREENFADE.IN,...) — it fades from
--  the black we are already holding into the wakeup animation.
--
--  If Lima is not installed ents.Create returns an invalid entity;
--  the guard aborts cleanly.  Phase 3a already ran fully so the
--  player just stays impaired (speed/DSP) until the effect expires.
-- ============================================================

local function TriggerKAerosolWakeupAnim(pl)
    if not IsValid(pl) then return end

    -- Don't interrupt an animation Lima is already playing.
    if IsValid(pl:GetNW2Entity("xen_teleport_effect")) then return end

    local tele = ents.Create("xen_teleport_intro")
    if not IsValid(tele) then return end   -- Lima XTE not installed; degrade.

    tele:SetPos(pl:GetPos())
    tele:SetOwner(pl)
    tele:Spawn()
    tele:Activate()
    tele.AnimType = "fall"   -- randomly selects one of the 3 wake animations
    tele:StartIntro(pl)
end

-- ============================================================
--  Server-side movement + DSP tick  (0.25 s interval)
--
--  On every tick:
--    1. Applies progressive movement impairment.
--    2. At PARALYSIS_ELAPSED: engages DSP 31 (heavy muffle) and
--       arms a one-shot UNCONSCIOUS_DURATION timer that fires
--       the Lima wakeup animation when unconsciousness ends.
--    3. Handles natural expiry: restores everything, notifies client.
-- ============================================================

timer.Create("KAerosolMovementTick", 0.25, 0, function()
    local now = CurTime()

    for uid, expiry in pairs(playerKAerosolEnd) do

        local pl = nil
        for _, p in ipairs(player.GetAll()) do
            if p:UserID() == uid then pl = p; break end
        end

        -- Player disconnected.
        if not IsValid(pl) then
            playerKAerosolEnd[uid]      = nil
            playerKAerosolStart[uid]    = nil
            playerOrigWalk[uid]         = nil
            playerOrigRun[uid]          = nil
            playerOrigFric[uid]         = nil
            playerDSPActive[uid]        = nil
            playerUnconsciousArmed[uid] = nil
            playerWakeupTime[uid]       = nil
            continue
        end

        -- Effect expired naturally.
        if expiry <= now then
            RestoreKAerosolMovement(pl)
            playerKAerosolEnd[uid]   = nil
            playerKAerosolStart[uid] = nil
            pl:SetNWFloat("npc_kaerosol_start", 0)
            pl:SetNWFloat("npc_kaerosol_end",   0)
            net.Start("NPCKAerosol_ApplyEffect")
                net.WriteFloat(0)
                net.WriteFloat(0)
            net.Send(pl)
            continue
        end

        if not pl:Alive() then continue end

        local elapsed    = now - (playerKAerosolStart[uid] or now)
        local moveFactor = GetKAerosolMoveFactor(elapsed)

        -- ---- Recovery after wakeup animation ----
        -- Once the client signals Lima's animation has finished
        -- (playerWakeupTime set), ramp friction AND speed back to
        -- their original values over FRICTION_RECOVERY_TIME seconds.
        if playerWakeupTime[uid] then
            local wakeElapsed = now - playerWakeupTime[uid]
            local origFric    = playerOrigFric[uid] or 1
            local origWalk    = playerOrigWalk[uid]  or 150
            local origRun     = playerOrigRun[uid]   or 200

            if wakeElapsed >= FRICTION_RECOVERY_TIME then
                -- Fully recovered.
                pl:SetFriction(origFric)
                pl:SetWalkSpeed(origWalk)
                pl:SetRunSpeed(origRun)
            else
                local t = wakeElapsed / FRICTION_RECOVERY_TIME
                -- Friction: 80 → origFric
                pl:SetFriction(math.Remap(t, 0, 1, 80, origFric))
                -- Speed: still impaired (moveFactor ~1.0 just post-wakeup)
                -- but ramps toward origWalk/Run so the player feels
                -- control returning even before the effect fully expires.
                local impWalk = math.max(math.floor(origWalk * (1 - moveFactor * 0.947)), 8)
                local impRun  = math.max(math.floor(origRun  * (1 - moveFactor * 0.950)), 10)
                pl:SetWalkSpeed(math.floor(math.Remap(t, 0, 1, impWalk, origWalk)))
                pl:SetRunSpeed( math.floor(math.Remap(t, 0, 1, impRun,  origRun)))
            end
        else
            -- Normal pre-wakeup impairment.
            ApplyKAerosolMovement(pl, moveFactor)
        end

        -- ---- Phase 3 engagement ----
        if elapsed >= PARALYSIS_ELAPSED then

            if not playerDSPActive[uid] then
                pl:SetDSP(31, false)
                playerDSPActive[uid] = true
            end

            if not playerUnconsciousArmed[uid] then
                playerUnconsciousArmed[uid] = true

                local plyRef = pl
                timer.Simple(UNCONSCIOUS_DURATION, function()
                    if not IsValid(plyRef) then return end
                    if not playerKAerosolEnd[plyRef:UserID()] then return end
                    TriggerKAerosolWakeupAnim(plyRef)
                end)
            end

        end
    end
end)

-- ============================================================
--  Apply high  (called each cloud tick per player in radius)
-- ============================================================

local function ApplyKAerosolHigh(pl)
    if not IsValid(pl) or not pl:IsPlayer() then return end
    if not pl:Alive() then return end
    if pl.GASMASK_Equiped then return end

    local now      = CurTime()
    local uid      = pl:UserID()
    local duration = math.Rand(cv_high_min:GetFloat(), cv_high_max:GetFloat())

    if (playerKAerosolEnd[uid] or 0) > now then
        playerKAerosolEnd[uid] = math.max(playerKAerosolEnd[uid], now + duration)
        pl:SetNWFloat("npc_kaerosol_end", playerKAerosolEnd[uid])
        return
    end

    playerKAerosolEnd[uid] = now + duration

    if not playerKAerosolStart[uid] then
        playerKAerosolStart[uid] = now
    end

    if not playerOrigWalk[uid] then
        playerOrigWalk[uid] = pl:GetWalkSpeed()
        playerOrigRun[uid]  = pl:GetRunSpeed()
        playerOrigFric[uid] = pl:GetFriction()
    end

    net.Start("NPCKAerosol_ApplyEffect")
        net.WriteFloat(playerKAerosolStart[uid])
        net.WriteFloat(playerKAerosolEnd[uid])
    net.Send(pl)

    pl:SetNWFloat("npc_kaerosol_start", playerKAerosolStart[uid])
    pl:SetNWFloat("npc_kaerosol_end",   playerKAerosolEnd[uid])
end

-- ============================================================
--  Detonation
-- ============================================================

local function DetonateKAerosolGas(pos, owner, uid)

    local cloudRadius = math.Rand(cv_cloud_min:GetFloat(), cv_cloud_max:GetFloat())

    net.Start("NPCKAerosol_CloudEffect")
        net.WriteVector(pos)
        net.WriteFloat(cloudRadius)
    net.Broadcast()

    local GAS_DURATION = 18
    local GAS_TICK     = 0.5
    local timerName    = "KAerosolGasDmg_" .. uid

    timer.Create(timerName, GAS_TICK, math.floor(GAS_DURATION / GAS_TICK), function()
        for _, ent in ipairs(ents.FindInSphere(pos, cloudRadius)) do
            if not IsValid(ent) then continue end
            if not ent:IsPlayer() then continue end
            ApplyKAerosolHigh(ent)
        end
    end)
end

-- ============================================================
--  Throw logic
-- ============================================================

local function ThrowKAerosol(npc, target)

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

    npc.__kaerosol_lastThrow = CurTime()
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
        vial:SetPos(spawnPos + eyeAng:Right() * 6 + eyeAng:Up() * -2)
        vial:SetAngles(npc:GetAngles() + Angle(-90, 0, 0))
        vial:SetCollisionGroup(COLLISION_GROUP_PROJECTILE)
        vial:Spawn()
        vial:Activate()
        vial.KAerosolOwner = npc

        local phys = vial:GetPhysicsObject()
        if IsValid(phys) then
            local vel = CalcLaunchVelocity(spawnPos, targetPos, cv_speed:GetFloat(), cv_arc:GetFloat())
            phys:SetVelocity(vel)

            if cv_spin:GetBool() then
                local spin   = vel:GetNormalized() * math.random(5, 10)
                local offset = vial:LocalToWorld(vial:OBBCenter()) + Vector(0, 0, math.random(10, 15))
                phys:ApplyForceOffset(spin, offset)
            end

            phys:Wake()
        end

        net.Start("NPCKAerosol_VialSpawned")
            net.WriteEntity(vial)
        net.Broadcast()

        if cv_announce:GetBool() then
            print(string.format("[NPC K-Aerosol Gas Throw] %s threw at %s (dist: %.0f)",
                npc:GetClass(), target:Nick(), distAtTrigger))
        end

        vialCounter = vialCounter + 1
        local uid       = vialCounter
        local spawnTime = CurTime()
        local timerName = "KAerosolVial_" .. uid

        timer.Create(timerName, 0.05, 0, function()

            if not IsValid(vial) then
                timer.Remove(timerName)
                DetonateKAerosolGas(spawnPos, npc, uid)
                return
            end

            local age   = CurTime() - spawnTime
            local phys2 = vial:GetPhysicsObject()
            local spd2  = IsValid(phys2) and phys2:GetVelocity():Length() or 0

            if (age > MIN_FLIGHT and spd2 < IMPACT_SPEED) or (age > MAX_VIAL_LIFE) then
                local gasPos      = vial:GetPos()
                local vialOwner   = vial.KAerosolOwner  -- capture BEFORE Remove()
                vial:Remove()
                timer.Remove(timerName)
                DetonateKAerosolGas(gasPos, vialOwner, uid)
            end
        end)

    end)

    return true
end

-- ============================================================
--  Per-NPC lazy state initialisation
-- ============================================================

local function InitNPCState(npc)
    if not IsValid(npc) then return end
    if npc.__kaerosol_hooked then return end
    npc.__kaerosol_hooked    = true
    npc.__kaerosol_nextCheck = CurTime() + math.Rand(1, cv_interval:GetFloat())
    npc.__kaerosol_lastThrow = 0
end

-- ============================================================
--  Main Think loop
-- ============================================================

timer.Create("NPCKAerosolGasThrow_Think", 0.5, 0, function()
    if not cv_enabled:GetBool() then return end

    local now      = CurTime()
    local interval = cv_interval:GetFloat()
    local cooldown = cv_cooldown:GetFloat()
    local chance   = cv_chance:GetFloat()
    local maxDist  = cv_max_dist:GetFloat()
    local minDist  = cv_min_dist:GetFloat()

    -- Iterate only the specific NPC classes that can throw.
    -- ents.GetAll() on a large map walks every entity and can stall
    -- the server thread; FindByClass is O(class bucket) not O(all ents).
    for class in pairs(KAEROSOL_THROWERS) do
        for _, npc in ipairs(ents.FindByClass(class)) do
            if not IsValid(npc) then continue end

            InitNPCState(npc)

            if now < (npc.__kaerosol_nextCheck or 0) then continue end
            npc.__kaerosol_nextCheck = now + interval + math.Rand(-1, 1)

            if now - (npc.__kaerosol_lastThrow or 0) < cooldown then continue end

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

            ThrowKAerosol(npc, enemy)
        end
    end
end)

-- ============================================================
--  Clear on death
-- ============================================================

-- ============================================================
--  WakeupDone signal — received from client when Lima's fall
--  animation entity disappears (falling edge of xen_teleport_effect).
--  Records the timestamp used to drive the friction recovery ramp.
-- ============================================================

net.Receive("NPCKAerosol_WakeupDone", function(len, pl)
    if not IsValid(pl) then return end
    local uid = pl:UserID()
    -- Only record if the effect is still active.
    if not playerKAerosolEnd[uid] then return end
    playerWakeupTime[uid] = CurTime()
    -- Lift DSP muffling now that the player is waking up.
    if playerDSPActive[uid] then
        pl:SetDSP(0, false)
        playerDSPActive[uid] = nil
    end
end)

hook.Add("PlayerDeath", "NPCKAerosolGasThrow_ClearOnDeath", function(pl)
    if not IsValid(pl) then return end
    local uid = pl:UserID()

    RestoreKAerosolMovement(pl)
    playerKAerosolEnd[uid]   = nil
    playerKAerosolStart[uid] = nil

    pl:SetNWFloat("npc_kaerosol_start", 0)
    pl:SetNWFloat("npc_kaerosol_end",   0)
    net.Start("NPCKAerosol_ApplyEffect")
        net.WriteFloat(0)
        net.WriteFloat(0)
    net.Send(pl)
end)

-- ============================================================
--  [ANTIDOTE COMPATIBILITY]  NPCKAerosol_NarcanClear(ply)
--
--  RestoreKAerosolMovement removes the Lima entity (if active),
--  restores speed/friction, and lifts DSP all in one call.
--  The `playerUnconsciousArmed` clear inside it means the
--  timer callback's guard (`playerKAerosolEnd[uid] == nil`)
--  aborts the wakeup anim if it fires after Narcan.
-- ============================================================

function NPCKAerosol_NarcanClear(ply)
    if not IsValid(ply) then return end
    local uid = ply:UserID()

    RestoreKAerosolMovement(ply)
    playerKAerosolEnd[uid]   = nil
    playerKAerosolStart[uid] = nil

    ply:SetNWFloat("npc_kaerosol_start", 0)
    ply:SetNWFloat("npc_kaerosol_end",   0)
    net.Start("NPCKAerosol_ApplyEffect")
        net.WriteFloat(0)
        net.WriteFloat(0)
    net.Send(ply)
end

hook.Add("InitPostEntity", "NPCKAerosolGasThrow_Init", function()
    print("[NPC K-Aerosol Gas Throw] Addon loaded.")
    print("[NPC K-Aerosol Gas Throw] Use 'npc_kaerosol_gas_throw_*' convars to configure.")
    print("[NPC K-Aerosol Gas Throw] Antidote support: active (NPCKAerosol_NarcanClear).")
    print("[NPC K-Aerosol Gas Throw] Gas mask support: active (GASMASK_Equiped guard).")
    print("[NPC K-Aerosol Gas Throw] Lima XTE integration: active (AnimType fall, random pick).")
end)

end  -- SERVER

-- ============================================================
--  CLIENT
-- ============================================================
if CLIENT then

local activeVials       = {}
local SMOKE_SPRITE_BASE = "particle/smokesprites_000"

-- ============================================================
--  White-grey canister tracer
-- ============================================================

net.Receive("NPCKAerosol_VialSpawned", function()
    local vial = net.ReadEntity()
    if IsValid(vial) then activeVials[vial:EntIndex()] = vial end
end)

hook.Add("Think", "NPCKAerosolGasThrow_VialTracer", function()
    if not next(activeVials) then return end

    for idx, vial in pairs(activeVials) do
        if not IsValid(vial) then activeVials[idx] = nil; continue end

        local pos     = vial:GetPos()
        local emitter = ParticleEmitter(pos, false)
        if not emitter then continue end

        for i = 1, 2 do
            local p = emitter:Add(SMOKE_SPRITE_BASE .. math.random(1, 9), pos)
            if not p then continue end
            p:SetVelocity(Vector(math.Rand(-7, 7), math.Rand(-7, 7), math.Rand(5, 16)))
            p:SetDieTime(math.Rand(0.25, 0.55))
            p:SetColor(235, 238, 242)
            p:SetStartAlpha(math.Rand(200, 240))
            p:SetEndAlpha(0)
            p:SetStartSize(math.Rand(2, 5))
            p:SetEndSize(math.Rand(12, 22))
            p:SetRoll(math.Rand(0, 360))
            p:SetRollDelta(math.Rand(-0.4, 0.4))
            p:SetAirResistance(65)
            p:SetGravity(Vector(0, 0, -5))
        end

        if math.random() > 0.60 then
            local p = emitter:Add(SMOKE_SPRITE_BASE .. math.random(1, 9), pos)
            if p then
                p:SetVelocity(Vector(math.Rand(-12, 12), math.Rand(-12, 12), math.Rand(10, 22)))
                p:SetDieTime(math.Rand(0.6, 1.1))
                p:SetColor(220, 224, 230)
                p:SetStartAlpha(math.Rand(90, 130))
                p:SetEndAlpha(0)
                p:SetStartSize(math.Rand(5, 10))
                p:SetEndSize(math.Rand(26, 44))
                p:SetRoll(math.Rand(0, 360))
                p:SetRollDelta(math.Rand(-0.3, 0.3))
                p:SetAirResistance(45)
                p:SetGravity(Vector(0, 0, -4))
            end
        end

        emitter:Finish()
    end
end)

-- ============================================================
--  White-grey cloud burst at detonation point
-- ============================================================

net.Receive("NPCKAerosol_CloudEffect", function()
    local pos         = net.ReadVector()
    local cloudRadius = net.ReadFloat()

    local emitter = ParticleEmitter(pos, false)
    if not emitter then return end

    local count = math.floor(math.Clamp(cloudRadius / 4, 35, 130))

    for i = 1, count do
        local p = emitter:Add(SMOKE_SPRITE_BASE .. math.random(1, 9), pos)
        if not p then continue end

        p:SetVelocity(VectorRand():GetNormalized() * math.Rand(cloudRadius * 0.3, cloudRadius * 1.0))
        p:SetDieTime(i <= math.floor(count * 0.1) and 16 or math.Rand(7, 16))

        local shade = math.random(210, 245)
        p:SetColor(shade, shade, shade + math.random(0, 8))
        p:SetStartAlpha(math.Rand(50, 70))
        p:SetEndAlpha(0)
        p:SetStartSize(math.Rand(35, 55))
        p:SetEndSize(math.Rand(170, 250))
        p:SetRoll(math.Rand(0, 360))
        p:SetRollDelta(math.Rand(-0.8, 0.8))
        p:SetAirResistance(90)
        p:SetCollide(true)
        p:SetBounce(1)
    end

    emitter:Finish()
end)

-- ============================================================
--  Effect timestamps
-- ============================================================

local cl_effectStart = 0
local cl_effectEnd   = 0

-- Latched to true the frame Lima's xen_teleport_effect entity disappears
-- after having been active.  Once set, all our visual hooks stand down for
-- the remainder of the effect duration so Lima's SCREENFADE.IN can restore
-- vision naturally without us immediately plunging it back to black.
-- Reset to false whenever a fresh ApplyEffect(0,0) arrives (Narcan / death /
-- natural expiry) so a subsequent exposure works correctly.
local cl_wakeupDone   = false
local cl_limaWasActive = false  -- edge-tracking: was Lima active last frame?

net.Receive("NPCKAerosol_ApplyEffect", function()
    cl_effectStart    = net.ReadFloat()
    cl_effectEnd      = net.ReadFloat()
    -- A zero-zero message means the effect is fully cleared; reset latch.
    if cl_effectStart == 0 then
        cl_wakeupDone    = false
        cl_limaWasActive = false
        render.SetColorModulation(1, 1, 1)
    end
end)

-- ============================================================
--  Shared helpers
-- ============================================================

local function GetKAerosolElapsed()
    local now      = CurTime()
    local effStart = cl_effectStart
    local effEnd   = cl_effectEnd

    if effStart == 0 then
        local lp = LocalPlayer()
        if not IsValid(lp) then return -1 end
        effStart = lp:GetNWFloat("npc_kaerosol_start", 0)
        effEnd   = lp:GetNWFloat("npc_kaerosol_end",   0)
    end

    if effStart == 0 or effEnd <= now then return -1 end
    return now - effStart
end

local function GetKAerosolRemaining()
    local effEnd = cl_effectEnd
    if effEnd == 0 then
        local lp = LocalPlayer()
        if not IsValid(lp) then return 0 end
        effEnd = lp:GetNWFloat("npc_kaerosol_end", 0)
    end
    return math.max(effEnd - CurTime(), 0)
end

-- Must match PARALYSIS_ELAPSED on server.
local KAEROSOL_PARALYSIS_ELAPSED = 15

local function IsFullyParalyzed(elapsed)
    return elapsed >= KAEROSOL_PARALYSIS_ELAPSED
end

-- Returns true while Lima's xen_teleport_effect entity is alive for the
-- local player.  Also performs edge-detection: the frame the entity goes
-- from valid → invalid, cl_wakeupDone is latched to true so that our
-- hooks never resume after the animation finishes.
local function LimaAnimIsActive()
    local lp = LocalPlayer()
    if not IsValid(lp) then return false end

    local active = IsValid(lp:GetNW2Entity("xen_teleport_effect"))

    -- Rising edge: Lima just became active.
    if active and not cl_limaWasActive then
        cl_limaWasActive = true
    end

    -- Falling edge: Lima just finished.  Latch the wakeup-done flag so
    -- our RenderScreenspaceEffects and HUDPaint hooks stand down permanently
    -- for this effect session, letting Lima's SCREENFADE.IN restore vision.
    if not active and cl_limaWasActive then
        cl_wakeupDone    = true
        cl_limaWasActive = false
        -- Reset colour modulation immediately so no tint lingers.
        render.SetColorModulation(1, 1, 1)
        -- Signal the server so it can start the friction recovery ramp.
        net.Start("NPCKAerosol_WakeupDone")
        net.SendToServer()
    end

    return active
end

-- ============================================================
--  Phase 2 visual factor helpers
-- ============================================================

-- Collapse factor (0-1): drives contrast, brightness, saturation.
--   0-5 s  : 0          (Phase 1 — no visual)
--   5-14 s : 0.0 → 1.0  (9-second fast ramp to peak)
--   14 s+  : 1.0
local function GetCollapseFactor(elapsed)
    if elapsed < 5  then return 0 end
    if elapsed < 14 then return math.Remap(elapsed, 5, 14, 0.0, 1.0) end
    return 1.0
end

-- Blackout pulse factor (0-1): drives the dark rect in Phase 2.
--   0-5 s  : 0
--   5-13 s : 0.0 → 1.0  (slightly ahead of collapse)
--   13 s+  : 1.0
-- 4-second ramp-out on natural expiry, Phase 2 only.
local BLACKOUT_RAMPOUT = 4

local function GetBlackoutPulseFactor(elapsed, remaining)
    if elapsed < 5 then return 0 end

    local inFactor = elapsed < 13 and math.Remap(elapsed, 5, 13, 0.0, 1.0) or 1.0

    local outFactor = 1.0
    if remaining < BLACKOUT_RAMPOUT then
        outFactor = remaining / BLACKOUT_RAMPOUT
    end

    return math.Clamp(inFactor * outFactor, 0, 1)
end

-- ============================================================
--  1.  RenderScreenspaceEffects — contrast, brightness, saturation
--
--  Active during Phase 2 and Phase 3a.
--  Suppressed once Lima animation is active (Phase 3b).
--
--  Onset   (cf 0.0 → 0.5, elapsed ~5-9 s):
--    Contrast:   1.0 → 2.2  (scene looks harsh, wrong)
--    Brightness: 0.0 → -0.15
--    Saturation: 1.0 → 0.3
--
--  Collapse (cf 0.5 → 1.0, elapsed ~9-14 s) and held in Phase 3a:
--    Contrast:   2.2 → 0.35  (flat grey haze; NEVER 0 — shader bug)
--    Brightness: -0.15 → -0.92
--    Saturation: 0.3 → 0.0
--
--  GOTCHAS:
--    $pp_colour_contrast must NEVER be 0 (shader destruction).
--    $pp_colour_mulr/g/b must be OMITTED entirely.
-- ============================================================

hook.Add("RenderScreenspaceEffects", "NPCKAerosolGasThrow_PostProcess", function()
    local pl = LocalPlayer()
    if not IsValid(pl) then return end

    -- Phase 3b: Lima's animation is running — don't interfere with its bloom.
    -- Phase 3b done: wakeup animation has finished; Lima's SCREENFADE.IN has
    -- restored vision.  Stand down permanently for this effect session.
    if LimaAnimIsActive() or cl_wakeupDone then return end

    local elapsed = GetKAerosolElapsed()
    if elapsed < 0 then return end

    local cf = GetCollapseFactor(elapsed)
    if cf <= 0 then return end

    local contrast   = cf <= 0.5
        and math.Remap(cf, 0,   0.5, 1.0,  2.2)
        or  math.Remap(cf, 0.5, 1.0, 2.2,  0.35)

    local brightness = cf <= 0.5
        and math.Remap(cf, 0,   0.5,  0.0, -0.15)
        or  math.Remap(cf, 0.5, 1.0, -0.15, -0.92)

    local saturation = math.Remap(cf, 0, 1, 1.0, 0.0)

    DrawColorModify({
        ["$pp_colour_addr"]       = 0,
        ["$pp_colour_addg"]       = 0,
        ["$pp_colour_addb"]       = 0,
        ["$pp_colour_brightness"] = brightness,
        ["$pp_colour_contrast"]   = contrast,
        ["$pp_colour_colour"]     = saturation,
    })
end)

-- ============================================================
--  2.  HUDPaint — black overlay
--
--  PHASE 2  (elapsed 5-15 s, Lima not active):
--    Fast 2.5 Hz pulse.  Alpha climbs from 0 to ~245 over 8 s.
--    Swing component adds visible stutter on top of the rising base.
--    Simulates vision cutting in and out as the gas takes hold.
--
--  PHASE 3a (elapsed 15 s+, Lima not yet active):
--    Flat, unwavering 255 alpha.  No pulse, no sway.
--    Consciousness is gone — a breathing darkness would be wrong.
--
--  PHASE 3b (Lima active):
--    This hook returns immediately.  Lima's SCREENFADE.IN handles
--    the transition from black back into the wakeup animation.
--
--  surface.DrawRect MUST live in a 2D hook (not RenderScreenspaceEffects).
-- ============================================================

hook.Add("HUDPaint", "NPCKAerosolGasThrow_Blackout", function()
    local pl = LocalPlayer()
    if not IsValid(pl) then return end

    -- Phase 3b active: Lima has the screen.
    -- Phase 3b done: vision restored by Lima's SCREENFADE.IN — stand down.
    if LimaAnimIsActive() or cl_wakeupDone then return end

    local elapsed = GetKAerosolElapsed()
    if elapsed < 0 then return end

    local sw, sh = ScrW(), ScrH()

    if IsFullyParalyzed(elapsed) then
        -- Phase 3a: absolute black.  Flat 255, no movement.
        surface.SetDrawColor(0, 0, 0, 255)
        surface.DrawRect(0, 0, sw, sh)
        return
    end

    -- Phase 2: fast anxious pulse climbing toward near-black.
    local remaining = GetKAerosolRemaining()
    local bfactor   = GetBlackoutPulseFactor(elapsed, remaining)
    if bfactor <= 0 then return end

    local t     = CurTime()
    local pulse = math.sin(t * 2.5 * math.pi) * 0.5 + 0.5   -- 0→1 at 2.5 Hz
    local base  = math.floor(bfactor * 175)
    local swing = math.floor(bfactor * pulse * 70)

    surface.SetDrawColor(0, 0, 0, math.Clamp(base + swing, 0, 245))
    surface.DrawRect(0, 0, sw, sh)
end)

-- ============================================================
--  3.  CreateMove — input suppression during Phase 3a
--
--  Locks all movement and buttons while the player is in the
--  flat-black unconscious window (elapsed >= PARALYSIS_ELAPSED
--  AND Lima animation not yet active).
--
--  Once Lima fires (MOVETYPE_NONE + Freeze server-side) this
--  hook becomes redundant but remains harmless.
-- ============================================================

hook.Add("CreateMove", "NPCKAerosolGasThrow_Paralysis", function(cmd)
    -- Only lock during our own Phase 3a.
    -- Phase 3b active: Lima's MOVETYPE_NONE handles it server-side.
    -- Phase 3b done: player is awake and in control again.
    if LimaAnimIsActive() or cl_wakeupDone then return end

    local elapsed = GetKAerosolElapsed()
    if elapsed < 0 then return end
    if not IsFullyParalyzed(elapsed) then return end

    cmd:ClearButtons()
    cmd:SetForwardSpeed(0)
    cmd:SetSideSpeed(0)
    cmd:SetUpSpeed(0)
end)

-- ============================================================
--  4.  PostRender — reset colour modulation on natural expiry.
-- ============================================================

hook.Add("PostRender", "NPCKAerosolGasThrow_Reset", function()
    if cl_effectEnd > 0 and cl_effectEnd <= CurTime() then
        render.SetColorModulation(1, 1, 1)
        cl_effectStart = 0
        cl_effectEnd   = 0
    end
end)

end  -- CLIENT
