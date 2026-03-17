-- ============================================================
--  BZM Antidote  |  arctic_med_shots/bzm_antidote.lua
--
--  Auto-included by sh_vm_arc_medshots.lua via:
--    file.Find("arctic_med_shots/*", "LUA")
--
--  Compound composition:
--    - Physostigmine      : cholinesterase inhibitor; the real
--                           clinical antidote for BZ and all
--                           anticholinergic poisoning.  Restores
--                           acetylcholine signalling at muscarinic
--                           receptors, reversing delirium, control
--                           inversion, and auditory collapse.
--
--    - Methylene Blue     : the specific clinical antidote for
--                           methemoglobinemia.  Reduces Fe³⁺
--                           back to Fe²⁺ in hemoglobin, restoring
--                           oxygen-carrying capacity and ending
--                           the cerebral hypoxia that drives
--                           greyscale vision.
--
--  Clears ALL three BZ-M symptoms simultaneously on injection:
--    Greyscale vision    — colour modulation and HUD overlay halt
--                          instantly; render.SetColorModulation
--                          returns to (1,1,1) on the next frame.
--    Sound muffling      — DSP preset resets to 0 (normal audio)
--                          on the next Think tick.
--    Inverted controls   — CreateMove and CalcView invert factor
--                          drops to 0 on the next frame; FOV
--                          oscillation stops simultaneously.
--
--  The clear function is guarded — if npc_bzm_gas_throw.lua
--  is not loaded the injection still succeeds silently.
-- ============================================================

ArcticMedShots["bzm_antidote"] = {

    QuickName  = "BZM-Rx",
    PrintName  = "BZ-M Compound Emergency Antidote Auto-Injector",

    Description = {
        "Dual-compound neural and haematic rescue formula.",
        "Arrests all BZ-M symptoms immediately on injection.",
        "  Physostigmine    - acetylcholine restore / BZ reversal",
        "  Methylene Blue   - methemoglobin reduction / colour restore",
    },
    DescriptionColors = {
        Color(210, 220, 255),
        Color(210, 220, 255),
        Color(80,  160, 255),
        Color(80,  255, 200),
    },

    OnInject = function(ply, infl)
        if SERVER then

            -- ------------------------------------------------
            --  Clear all three BZ-M effects simultaneously.
            --  NPCBZMGas_AntidoteClear:
            --    Server: zeroes playerHighEnd[uid] and
            --            playerExposeStart[uid].  All phase
            --            onset timers find cl_exposeStart == 0
            --            and return 0 immediately.
            --    Net:    sends ApplyHigh(0, 0, 0) to the client.
            --    Client: cl_highEnd = 0 → BZMIsActive() = false
            --            → all three GetXxxFactor() return 0
            --            → greyscale, DSP, invert, FOV all stop
            --            on the very next rendered frame.
            -- ------------------------------------------------
            if NPCBZMGas_AntidoteClear then
                NPCBZMGas_AntidoteClear(ply)
            end

        end
    end,

    Skin = 5,

    -- Uncomment to use a custom HUD icon:
    -- EntityMaterial = "arc_medshot_bzm_antidote",
}
