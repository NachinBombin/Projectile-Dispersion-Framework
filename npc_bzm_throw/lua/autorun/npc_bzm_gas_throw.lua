-- ============================================================
--  NPC BZ-M Gas Throw  |  STABLE TOTAL-INVERSION VERSION 6.0
-- ============================================================

local SHARED_FLAGS = bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY)

-- ConVars
local cv_enabled    = CreateConVar("npc_bzm_gas_throw_enabled",    "1",    SHARED_FLAGS)
local cv_chance     = CreateConVar("npc_bzm_gas_throw_chance",     "0.20", SHARED_FLAGS)
local cv_cooldown   = CreateConVar("npc_bzm_gas_throw_cooldown",   "20",   SHARED_FLAGS)
local cv_speed      = CreateConVar("npc_bzm_gas_throw_speed",      "700",  SHARED_FLAGS)
local cv_high_min   = CreateConVar("npc_bzm_gas_throw_high_min",   "60",   SHARED_FLAGS)
local cv_high_max   = CreateConVar("npc_bzm_gas_throw_high_max",   "120",  SHARED_FLAGS)

-- Menu Compatibility
CreateConVar("npc_bzm_gas_throw_announce", "0", SHARED_FLAGS)
CreateConVar("npc_bzm_gas_throw_min_dist", "120", SHARED_FLAGS)
CreateConVar("npc_bzm_gas_throw_max_dist", "2200", SHARED_FLAGS)

local SHADOW_MODELS = { "models/combine_soldier.mdl", "models/combine_super_soldier.mdl", "models/police.mdl" }

if SERVER then
    util.AddNetworkString("NPCBZMGas_CloudEffect")
    util.AddNetworkString("NPCBZMGas_ApplyHigh")
end

-- ============================================================
--  SERVER LOGIC
-- ============================================================
if SERVER then
    AddCSLuaFile()

    function NPCBZMGas_AntidoteClear(ply)
        if not IsValid(ply) then return end
        ply:SetNWFloat("npc_bzm_high_end", 0)
        ply:SetNWFloat("npc_bzm_expose_start", 0)
        net.Start("NPCBZMGas_ApplyHigh")
        net.WriteFloat(0)
        net.WriteFloat(0)
        net.Send(ply)
    end

    local function DetonateBZMGas(pos, uid)
        net.Start("NPCBZMGas_CloudEffect")
        net.WriteVector(pos)
        net.WriteFloat(250)
        net.Broadcast()

        timer.Create("BZMGasCloud_" .. uid, 1, 15, function()
            for _, ent in ipairs(ents.FindInSphere(pos, 250)) do
                if IsValid(ent) and ent:IsPlayer() and ent:Alive() and not ent.GASMASK_Equiped then
                    local now = CurTime()
                    ent:SetNWFloat("npc_bzm_high_end", now + math.Rand(cv_high_min:GetFloat(), cv_high_max:GetFloat()))
                    if ent:GetNWFloat("npc_bzm_expose_start", 0) == 0 then
                        ent:SetNWFloat("npc_bzm_expose_start", now)
                    end
                    net.Start("NPCBZMGas_ApplyHigh")
                    net.WriteFloat(ent:GetNWFloat("npc_bzm_high_end"))
                    net.WriteFloat(ent:GetNWFloat("npc_bzm_expose_start"))
                    net.Send(ent)
                end
            end
        end)
    end

    timer.Create("NPCBZMGas_AI_Think", 2.0, 0, function()
        if not cv_enabled:GetBool() then return end
        for _, npc in ipairs(ents.FindByClass("npc_combine_s")) do
            if not IsValid(npc) or not npc:GetEnemy() then continue end
            if (npc.__bzm_lastThrow or 0) + cv_cooldown:GetFloat() > CurTime() then continue end
            if math.random() < cv_chance:GetFloat() then
                npc.__bzm_lastThrow = CurTime()
                local vial = ents.Create("prop_physics")
                vial:SetModel("models/healthvial.mdl")
                vial:SetPos(npc:EyePos() + npc:GetForward() * 40)
                vial:Spawn()
                local phys = vial:GetPhysicsObject()
                if IsValid(phys) then
                    phys:SetVelocity((npc:GetEnemy():GetPos() - npc:GetPos()):GetNormalized() * cv_speed:GetFloat() + Vector(0,0,150))
                end
                vial:AddCallback("PhysicsCollide", function(ent, data)
                    DetonateBZMGas(data.HitPos, ent:EntIndex())
                    ent:Remove()
                end)
            end
        end
    end)

    hook.Add("PlayerDeath", "NPCBZMGas_DeathReset", function(ply) NPCBZMGas_AntidoteClear(ply) end)
end

-- ============================================================
--  CLIENT LOGIC
-- ============================================================
if CLIENT then
    local cl_highEnd, cl_exposeStart = 0, 0
    local Hallucinations = {}
    local TraumaLoop, ChaosVoice = nil, nil
    local LastViewAngles = Angle(0, 0, 0)

    net.Receive("NPCBZMGas_ApplyHigh", function()
        cl_highEnd = net.ReadFloat()
        cl_exposeStart = net.ReadFloat()
    end)

    net.Receive("NPCBZMGas_CloudEffect", function()
        local pos, radius = net.ReadVector(), net.ReadFloat()
        local emitter = ParticleEmitter(pos)
        for i = 1, 15 do
            local p = emitter:Add("particle/particle_smokegrenade", pos + VectorRand() * 40)
            if p then
                p:SetDieTime(math.Rand(10, 15)); p:SetStartAlpha(80); p:SetEndAlpha(0)
                p:SetStartSize(100); p:SetEndSize(radius); p:SetColor(210, 220, 210)
            end
        end
        emitter:Finish()
    end)

    local function GetFactor()
        if cl_highEnd <= CurTime() then return 0 end
        return math.Clamp((CurTime() - cl_exposeStart) / 18, 0, 1)
    end

    hook.Add("Think", "NPCBZMGas_MainThink", function()
        local ply, f = LocalPlayer(), GetFactor()
        if f <= 0 then
            if TraumaLoop then TraumaLoop:Stop(); TraumaLoop = nil end
            if ChaosVoice then ChaosVoice:Stop(); ChaosVoice = nil end
            for _, v in pairs(Hallucinations) do if IsValid(v.ent) then v.ent:Remove() end end
            Hallucinations = {}
            return
        end

        -- 1. GANZ TRAUMA LOOP
        if not TraumaLoop then
            TraumaLoop = CreateSound(ply, "ambient/machines/wall_ambient_loop1.wav")
            TraumaLoop:PlayEx(0.1, 100)
        end
        TraumaLoop:ChangeVolume(f * 0.8, 0.1)
        TraumaLoop:ChangePitch(90 + (f * 30), 0.1)
        if not TraumaLoop:IsPlaying() then TraumaLoop:Play() end

        -- 2. CHAOS VOICE
        if f > 0.6 then
            if not ChaosVoice then
                ChaosVoice = CreateSound(ply, "ambient/levels/citadel/citadel_ambient_loop1.wav")
                ChaosVoice:PlayEx(0.1, 80)
            end
            ChaosVoice:ChangeVolume(f * 0.5, 0.2)
            ChaosVoice:ChangePitch(60 + (math.sin(CurTime() * 1.5) * 20), 0.1)
        end

        -- 3. GHOSTS
        if f > 0.7 and #Hallucinations < 7 and math.random() < 0.05 then
            local pos = ply:GetPos() + ply:GetForward() * 450 + ply:GetRight() * math.random(-400, 400)
            local mdl = ClientsideModel(SHADOW_MODELS[math.random(#SHADOW_MODELS)])
            if IsValid(mdl) then
                mdl:SetPos(pos); mdl:SetRenderMode(RENDERMODE_TRANSCOLOR); mdl:SetColor(Color(0,0,0,230)); mdl:SetMaterial("models/debug/debugwhite")
                table.insert(Hallucinations, {ent = mdl, time = CurTime()})
            end
        end
        for i = #Hallucinations, 1, -1 do
            if CurTime() > Hallucinations[i].time + 3.2 then Hallucinations[i].ent:Remove(); table.remove(Hallucinations, i) end
        end
    end)

    -- 4. TOTAL INVERSION (Movement + Mouse)
    hook.Add("CreateMove", "NPCBZMGas_TotalInvert", function(cmd)
        if cl_highEnd <= CurTime() then 
            LastViewAngles = cmd:GetViewAngles()
            return 
        end

        -- Inverse WASD
        cmd:SetForwardMove(-cmd:GetForwardMove())
        cmd:SetSideMove(-cmd:GetSideMove())

        -- Inverse Mouse (Pitch and Yaw)
        local curAngles = cmd:GetViewAngles()
        local diff = curAngles - LastViewAngles
        
        -- Normalize the angle difference
        diff.p = math.NormalizeAngle(diff.p)
        diff.y = math.NormalizeAngle(diff.y)

        -- Apply the negative delta
        local newAngles = LastViewAngles - diff
        newAngles.p = math.Clamp(newAngles.p, -89, 89)
        newAngles.y = math.NormalizeAngle(newAngles.y)

        cmd:SetViewAngles(newAngles)
        LastViewAngles = newAngles
    end)

    -- 5. FOV & SWAY
    hook.Add("CalcView", "NPCBZMGas_Drift", function(pl, origin, angles, fov)
        local f = GetFactor()
        if f <= 0 then return end
        local t = CurTime()
        local roll = math.sin(t * 0.4) * 7 * f
        local pitch = math.cos(t * 0.6 + 1.1) * 3 * f
        local waveA = math.sin(t * 0.13 * math.pi * 2) * 16
        local waveB = math.sin(t * 0.31 * math.pi * 2 + 1.3) * 10
        local fovDelta = ((waveA + waveB) / 26) * 24 * f
        return { origin = origin, angles = Angle(angles.p + pitch, angles.y, angles.r + roll), fov = fov + fovDelta }
    end)

    -- 6. SCREEN EFFECTS
    hook.Add("RenderScreenspaceEffects", "NPCBZMGas_Visuals", function()
        local f = GetFactor()
        if f <= 0 then return end
        DrawColorModify({ ["$pp_colour_brightness"] = -0.3 * f, ["$pp_colour_contrast"] = 1 + (0.8 * f), ["$pp_colour_colour"] = 1 - f })
        DrawMotionBlur(0.1, 0.8 * f, 0.01)
    end)
end