-- ============================================================
--  Adamsite Antidote  |  arctic_med_shots/adamsite_antidote.lua
-- ============================================================

ArcticMedShots["adamsite_antidote"] = {

    QuickName  = "BAL-Rx",
    PrintName  = "BAL (Dimercaprol) Antidote Auto-Injector",

    Description = {
        "Chelation therapy for heavy metal/arsenic poisoning.",
        "Instantly clears Adamsite (DM) gas effects.",
        "  Dimercaprol         - binds to organoarsenicals",
        "  Rapid flush         - halts mucous/vomiting reflex",
    },
    DescriptionColors = {
        Color(255, 200, 100),
        Color(255, 200, 100),
        Color(80,  230,  80),
        Color(80,  230,  80),
    },

    OnInject = function(ply, infl)
        if SERVER then
            -- Calls the global instant-clear function in npc_adamsite_gas_throw.lua
            if NPCAdamsite_AntidoteClear then
                NPCAdamsite_AntidoteClear(ply)
            end
        end
    end,

    Skin = 2,
}