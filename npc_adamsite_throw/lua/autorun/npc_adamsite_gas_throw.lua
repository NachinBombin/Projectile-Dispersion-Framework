-- ============================================================
--  NPC Adamsite Gas Throw  |  npc_adamsite_gas_throw.lua
-- ============================================================

if SERVER then
    util.AddNetworkString("NPCAdamsite_VialSpawned")
    util.AddNetworkString("NPCAdamsite_CloudEffect")
    util.AddNetworkString("NPCAdamsite_ApplyHigh")
    util.AddNetworkString("NPCAdamsite_Vomit")
    util.AddNetworkString("NPCAdamsite_Sneeze")
    util.AddNetworkString("NPCAdamsite_VomitSplat")
end

-- ============================================================
--  ConVars
-- ============================================================
local SHARED_FLAGS = bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY)

local cv_enabled    = CreateConVar("npc_adamsite_gas_throw_enabled",    "1",    SHARED_FLAGS)
local cv_chance     = CreateConVar("npc_adamsite_gas_throw_chance",     "0.20", SHARED_FLAGS)
local cv_interval   = CreateConVar("npc_adamsite_gas_throw_interval",   "8",    SHARED_FLAGS)
local cv_cooldown   = CreateConVar("npc_adamsite_gas_throw_cooldown",   "20",   SHARED_FLAGS)
local cv_speed      = CreateConVar("npc_adamsite_gas_throw_speed",      "700",  SHARED_FLAGS)
local cv_arc        = CreateConVar("npc_adamsite_gas_throw_arc",        "0.25", SHARED_FLAGS)
local cv_spawn_dist = CreateConVar("npc_adamsite_gas_throw_spawn_dist", "52",   SHARED_FLAGS)
local cv_max_dist   = CreateConVar("npc_adamsite_gas_throw_max_dist",   "2200", SHARED_FLAGS)
local cv_min_dist   = CreateConVar("npc_adamsite_gas_throw_min_dist",   "120",  SHARED_FLAGS)
local cv_cloud_min  = CreateConVar("npc_adamsite_gas_throw_cloud_min",  "150",  SHARED_FLAGS)
local cv_cloud_max  = CreateConVar("npc_adamsite_gas_throw_cloud_max",  "300",  SHARED_FLAGS)
local cv_high_min   = CreateConVar("npc_adamsite_gas_throw_high_min",   "60",   SHARED_FLAGS)
local cv_high_max   = CreateConVar("npc_adamsite_gas_throw_high_max",   "120",  SHARED_FLAGS)

-- ============================================================
--  SERVER
-- ============================================================
if SERVER then

AddCSLuaFile()

local VIAL_MODEL    = "models/healthvial.mdl"
local VIAL_MATERIAL = "models/weapons/gv/nerve_vial.vmt"
local vialCounter   = 0

util.PrecacheSound("vomit/vomiting.wav")
util.PrecacheSound("vomit1.wav")
util.PrecacheSound("vomit2.wav")
util.PrecacheSound("vomit3.wav")

local SNEEZE_SOUNDS = {
    "sneeze1.wav", "sneeze2.wav", "sneeze3.wav",
    "sneeze4.wav", "sneeze5.wav", "sneeze6.wav",
}
for _, snd in ipairs(SNEEZE_SOUNDS) do util.PrecacheSound(snd) end

local playerHighEnd   = {}
local playerNextEvent = {}  -- Unified timer to prevent overlaps

-- ------------------------------------------------
--  State Management & Antidote
-- ------------------------------------------------
local function ClearAdamsiteState(pl)
    if not IsValid(pl) then return end
    local uid = pl:UserID()
    
    playerHighEnd[uid] = nil
    playerNextEvent[uid] = nil
    
    pl:SetNWFloat("npc_adamsite_high_start", 0)
    pl:SetNWFloat("npc_adamsite_high_end", 0)

    net.Start("NPCAdamsite_ApplyHigh")
        net.WriteFloat(0)
        net.WriteFloat(0)
    net.Send(pl)
end

-- Global Clear Function for the ArcticMedShot to call
function NPCAdamsite_AntidoteClear(ply)
    ClearAdamsiteState(ply)
end

hook.Add("PlayerDeath", "AdamsiteDeathClear", function(pl) 
    ClearAdamsiteState(pl) 
end)

-- ------------------------------------------------
--  Vomit / Splat Logic
-- ------------------------------------------------
local function SpawnVomitSplatFX(pos, normal)
    local decals = {"glassbreak", "antlion.splat", "birdpoop", "splash.large"}
    util.Decal(decals[math.random(#decals)], pos + normal, pos - normal)
    
    net.Start("NPCAdamsite_VomitSplat")
        net.WriteVector(pos)
        net.WriteVector(normal)
    net.Broadcast()
end

local function EnsureFloorSplat(pl)
    -- Traces strictly from feet downward. Eliminates distant splats completely.
    local pos = pl:GetPos()
    local tr = util.TraceLine({
        start = pos + Vector(0, 0, 10),
        endpos = pos - Vector(0, 0, 50),
        filter = pl,
        mask = MASK_SOLID_BRUSHONLY
    })
    if tr.Hit then SpawnVomitSplatFX(tr.HitPos, tr.HitNormal) end
end

local function TriggerAdamsiteVomit(pl)
    if not IsValid(pl) or not pl:Alive() then return end
    local aim = pl:GetAimVector()
    local pos = pl:GetShootPos()

    local ent = ents.Create("ent_adamsite_vomit")
    if IsValid(ent) then
        ent:SetPos(pos + aim * 10)
        ent:SetOwner(pl)
        ent:Spawn()
        local phys = ent:GetPhysicsObject()
        if IsValid(phys) then phys:SetVelocity(aim * 400 + VectorRand() * 50) end
    end

    EnsureFloorSplat(pl)

    pl:EmitSound("vomit/vomiting.wav", 70, math.random(95, 105))
    net.Start("NPCAdamsite_Vomit")
    net.Send(pl)
end

local function TriggerAcidVomit(pl)
    if not IsValid(pl) or not pl:Alive() then return end
    local fwd = pl:GetForward()
    local pos = pl:GetShootPos()

    local spit = ents.Create("grenade_spit")
    if IsValid(spit) then
        spit:SetPos(pos + fwd * 15)
        spit:SetOwner(pl)
        spit:Spawn()
        local phys = spit:GetPhysicsObject()
        if IsValid(phys) then phys:SetVelocity(pl:GetAimVector() * 300) end
    end

    EnsureFloorSplat(pl)
    
    pl:TakeDamage(5, pl, pl)
    net.Start("NPCAdamsite_Vomit")
    net.Send(pl)
end

local function TriggerAdamsiteSneeze(pl)
    if not IsValid(pl) or not pl:Alive() then return end
    local clusterSize = math.random(2, 4)
    
    for i = 1, clusterSize do
        local delay = (i - 1) * math.Rand(0.30, 0.65)
        timer.Simple(delay, function()
            if not IsValid(pl) or not pl:Alive() then return end
            pl:EmitSound(SNEEZE_SOUNDS[math.random(#SNEEZE_SOUNDS)], 90, math.random(85, 115))
            util.ScreenShake(pl:GetPos(), 3, 8, 0.4, 0)
        end)
    end

    net.Start("NPCAdamsite_Sneeze")
        net.WriteInt(clusterSize, 4)
    net.Send(pl)
end

-- ------------------------------------------------
--  Core Gas Logic
-- ------------------------------------------------
local function ApplyAdamsiteHigh(pl)
    local uid = pl:UserID()
    if not IsValid(pl) or pl.GASMASK_Equiped then return end
    
    local now = CurTime()
    local duration = math.Rand(cv_high_min:GetFloat(), cv_high_max:GetFloat())
    
    playerHighEnd[uid] = math.max(playerHighEnd[uid] or 0, now + duration)
    
    -- Schedule first event immediately if not already rolling
    if not playerNextEvent[uid] or playerNextEvent[uid] < now then
        playerNextEvent[uid] = now + math.Rand(1, 3)
    end

    pl:SetNWFloat("npc_adamsite_high_start", now)
    pl:SetNWFloat("npc_adamsite_high_end", playerHighEnd[uid])

    net.Start("NPCAdamsite_ApplyHigh")
        net.WriteFloat(now)
        net.WriteFloat(playerHighEnd[uid])
    net.Send(pl)
end

-- ------------------------------------------------
--  Think Loops (The Event Queue)
-- ------------------------------------------------
timer.Create("AdamsiteTick", 0.5, 0, function()
    local now = CurTime()
    for _, pl in ipairs(player.GetAll()) do
        local uid = pl:UserID()
        
        if not pl:Alive() or (playerHighEnd[uid] or 0) < now then continue end

        -- Centralized Event Queue: Events strictly take turns
        if now >= (playerNextEvent[uid] or 0) then
            local roll = math.random(1, 100)
            
            if roll <= 45 then
                TriggerAdamsiteVomit(pl)
                playerNextEvent[uid] = now + math.Rand(4, 7)
            elseif roll <= 75 then
                TriggerAdamsiteSneeze(pl)
                -- Delay longer because sneeze clusters take a few seconds to finish
                playerNextEvent[uid] = now + math.Rand(4, 6) 
            else
                TriggerAcidVomit(pl)
                playerNextEvent[uid] = now + math.Rand(5, 8)
            end
        end
    end
end)

timer.Create("NPCAdamsiteGasThrow_Think", 1.5, 0, function()
    if not cv_enabled:GetBool() then return end
    for _, npc in ipairs(ents.GetAll()) do
        if not IsValid(npc) or not npc:IsNPC() then continue end
        local enemy = npc:GetEnemy()
        if IsValid(enemy) and enemy:IsPlayer() and (npc.__nextGas or 0) < CurTime() then
            npc.__nextGas = CurTime() + cv_cooldown:GetFloat()
            
            local vial = ents.Create("prop_physics")
            vial:SetModel(VIAL_MODEL)
            vial:SetMaterial(VIAL_MATERIAL)
            vial:SetPos(npc:EyePos() + npc:GetForward() * 20)
            vial:Spawn()
            local phys = vial:GetPhysicsObject()
            
            if IsValid(phys) then 
                phys:SetVelocity((enemy:GetPos() - npc:GetPos()):GetNormalized() * cv_speed:GetFloat() + Vector(0,0,200)) 
            end

            vialCounter = vialCounter + 1
            local vid = vialCounter
            
            timer.Create("GasExplode_" .. vid, 0.1, 50, function()
                if not IsValid(vial) then return end
                if phys:GetVelocity():Length() < 30 then
                    local p = vial:GetPos()
                    vial:Remove()
                    
                    net.Start("NPCAdamsite_CloudEffect")
                        net.WriteVector(p)
                        net.WriteFloat(250)
                    net.Broadcast()

                    timer.Create("CloudThink_" .. vid, 0.5, 20, function()
                        for _, ent in ipairs(ents.FindInSphere(p, 250)) do
                            if IsValid(ent) and ent:IsPlayer() then ApplyAdamsiteHigh(ent) end
                        end
                    end)
                end
            end)
        end
    end
end)

end -- SERVER

-- ============================================================
--  CLIENT
-- ============================================================
if CLIENT then

local cl_highStart, cl_highEnd = 0, 0

net.Receive("NPCAdamsite_ApplyHigh", function()
    cl_highStart = net.ReadFloat()
    cl_highEnd   = net.ReadFloat()
end)

net.Receive("NPCAdamsite_CloudEffect", function()
    local pos, rad = net.ReadVector(), net.ReadFloat()
    local emitter = ParticleEmitter(pos)
    for i = 1, 30 do
        local p = emitter:Add("particle/smokesprites_000" .. math.random(1, 9), pos + VectorRand() * 50)
        if p then
            p:SetDieTime(math.Rand(8, 12))
            p:SetStartAlpha(40)
            p:SetEndAlpha(0)
            p:SetStartSize(40)
            p:SetEndSize(150)
            p:SetColor(180, 175, 100)
            p:SetAirResistance(50)
            p:SetVelocity(VectorRand() * 20)
        end
    end
    emitter:Finish()
end)

local function GetFactor()
    local now = CurTime()
    if cl_highEnd <= now then return 0 end
    local factor = 1
    if cl_highStart > 0 and cl_highStart + 3 > now then 
        factor = (now - cl_highStart) / 3
    elseif cl_highEnd - 5 < now then 
        factor = (cl_highEnd - now) / 5 
    end
    return math.Clamp(factor, 0, 1)
end

local mat_color = { ["$pp_colour_addr"] = 0, ["$pp_colour_addg"] = 0, ["$pp_colour_addb"] = 0, ["$pp_colour_brightness"] = 0, ["$pp_colour_contrast"] = 1, ["$pp_colour_colour"] = 1 }

hook.Add("RenderScreenspaceEffects", "AdamsiteVisuals", function()
    local f = GetFactor()
    if f <= 0 then return end
    mat_color["$pp_colour_addr"] = 0.04 * f
    mat_color["$pp_colour_addg"] = 0.03 * f
    mat_color["$pp_colour_addb"] = -0.02 * f
    mat_color["$pp_colour_brightness"] = -0.03 * f
    mat_color["$pp_colour_colour"] = 1 - (0.2 * f)
    DrawColorModify(mat_color)
end)

local grad = Material("vgui/gradient-u")
hook.Add("HUDPaint", "AdamsiteVignette", function()
    local f = GetFactor()
    if f <= 0 then return end
    local alpha = math.floor(f * (40 + math.sin(CurTime() * 1.8) * 35))
    surface.SetDrawColor(160, 155, 40, alpha)
    surface.SetMaterial(grad)
    surface.DrawTexturedRect(0, 0, ScrW(), ScrH())
end)

net.Receive("NPCAdamsite_Vomit", function()
    LocalPlayer():ViewPunch(Angle(10, math.random(-5, 5), 0))
    ParticleEffect("slime_splash_01_droplets", LocalPlayer():GetShootPos(), Angle(0, 0, 0))
end)

net.Receive("NPCAdamsite_VomitSplat", function()
    ParticleEffect("slime_splash_01_droplets", net.ReadVector(), Angle(0,0,0))
end)

net.Receive("NPCAdamsite_Sneeze", function()
    local clusterSize = net.ReadInt(4)
    local ply = LocalPlayer()
    for i = 1, clusterSize do
        timer.Simple((i - 1) * math.Rand(0.22, 0.80), function()
            if not IsValid(ply) then return end
            ply:ViewPunch(Angle(-math.Rand(12, 32), math.Rand(-18, 18), math.Rand(-12, 12)))
            local edata = EffectData()
            edata:SetOrigin(ply:GetShootPos())
            edata:SetNormal(ply:GetAimVector())
            edata:SetScale(0.25)
            util.Effect("StriderBlood", edata)
        end)
    end
end)

end -- CLIENT