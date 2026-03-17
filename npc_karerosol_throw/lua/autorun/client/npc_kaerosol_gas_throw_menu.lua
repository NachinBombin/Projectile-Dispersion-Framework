-- ============================================================
--  NPC K-Aerosol Gas Throw  |  npc_kaerosol_gas_throw_menu.lua
--  Client-side Options menu panel.
--
--  Registers under the shared "Bombin Addons" category inside
--  the Options tab of the spawnmenu.
-- ============================================================

if SERVER then return end

local ADDON_CATEGORY = "Bombin Addons"

hook.Add("AddToolMenuCategories", "NPCKAerosolGasThrow_AddCategory", function()
    spawnmenu.AddToolMenuCategory(ADDON_CATEGORY)
end)

hook.Add("PopulateToolMenu", "NPCKAerosolGasThrow_PopulateMenu", function()
    spawnmenu.AddToolMenuOption(
        "Options",
        ADDON_CATEGORY,
        "npc_kaerosol_gas_throw_settings",
        "NPC K-Aerosol Gas Throw",
        "",
        "",
        function(panel)

            panel:ClearControls()

            -- ------------------------------------------------
            --  Header
            -- ------------------------------------------------
            panel:AddControl("Header", {
                Description = "NPC K-Aerosol Gas Throw Settings",
                Height      = "40",
            })

            panel:CheckBox("Enable NPC K-Aerosol Gas Throws", "npc_kaerosol_gas_throw_enabled")
            panel:ControlHelp("  Master on/off switch for the entire addon.")

            panel:CheckBox("Debug Announce in Console", "npc_kaerosol_gas_throw_announce")
            panel:ControlHelp("  Print a console message every time an NPC throws.")

            panel:AddControl("Label", { Text = "" })

            -- ------------------------------------------------
            --  Probability & timing
            -- ------------------------------------------------
            panel:AddControl("Header", {
                Description = "Probability & Timing",
                Height      = "30",
            })

            panel:NumSlider("Throw Chance",
                "npc_kaerosol_gas_throw_chance", 0, 1, 2)
            panel:ControlHelp("  Probability (0.00 - 1.00) that an eligible NPC throws\n  a canister each time it is checked.  Default: 0.20")

            panel:NumSlider("Check Interval (seconds)",
                "npc_kaerosol_gas_throw_interval", 1, 30, 0)
            panel:ControlHelp("  How many seconds between throw-eligibility checks\n  for each individual NPC.  Default: 8")

            panel:NumSlider("Throw Cooldown (seconds)",
                "npc_kaerosol_gas_throw_cooldown", 1, 60, 0)
            panel:ControlHelp("  Minimum seconds that must pass between throws\n  for the same NPC.  Default: 18")

            panel:AddControl("Label", { Text = "" })

            -- ------------------------------------------------
            --  Projectile behaviour
            -- ------------------------------------------------
            panel:AddControl("Header", {
                Description = "Projectile Behaviour",
                Height      = "30",
            })

            panel:NumSlider("Launch Speed (units/s)",
                "npc_kaerosol_gas_throw_speed", 100, 1500, 0)
            panel:ControlHelp("  How fast the aerosol canister is thrown.  Default: 700")

            panel:NumSlider("Arc Factor",
                "npc_kaerosol_gas_throw_arc", 0, 1, 2)
            panel:ControlHelp("  Upward lob strength.\n  0.00 = nearly flat,  1.00 = very high arc.  Default: 0.25")

            panel:NumSlider("Spawn Offset (units)",
                "npc_kaerosol_gas_throw_spawn_dist", 20, 150, 0)
            panel:ControlHelp("  Forward distance from the NPC's eye to where the\n  canister spawns.  Increase if you see self-collision.  Default: 52")

            panel:CheckBox("Apply Random Spin to Canister", "npc_kaerosol_gas_throw_spin")
            panel:ControlHelp("  Adds a random angular impulse to the canister in flight,\n  making it tumble naturally before impact.")

            panel:AddControl("Label", { Text = "" })

            -- ------------------------------------------------
            --  Engagement range
            -- ------------------------------------------------
            panel:AddControl("Header", {
                Description = "Engagement Range",
                Height      = "30",
            })

            panel:NumSlider("Max Distance",
                "npc_kaerosol_gas_throw_max_dist", 200, 6000, 0)
            panel:ControlHelp("  NPCs will not throw if the player is farther than\n  this many units away.  Default: 2200")

            panel:NumSlider("Min Distance",
                "npc_kaerosol_gas_throw_min_dist", 0, 500, 0)
            panel:ControlHelp("  NPCs will not throw if the player is closer than\n  this many units (too close to lob).  Default: 120")

            panel:AddControl("Label", { Text = "" })

            -- ------------------------------------------------
            --  Gas Cloud Size
            -- ------------------------------------------------
            panel:AddControl("Header", {
                Description = "Gas Cloud Size",
                Height      = "30",
            })

            panel:NumSlider("Cloud Radius Min (units)",
                "npc_kaerosol_gas_throw_cloud_min", 50, 600, 0)
            panel:ControlHelp("  Minimum radius of the aerosol cloud.\n  Each detonation picks a random size between min and max.  Default: 150")

            panel:NumSlider("Cloud Radius Max (units)",
                "npc_kaerosol_gas_throw_cloud_max", 50, 600, 0)
            panel:ControlHelp("  Maximum radius of the aerosol cloud.\n  Set equal to Min to disable randomization.  Default: 300")

            panel:AddControl("Label", { Text = "" })

            -- ------------------------------------------------
            --  Effect Duration
            -- ------------------------------------------------
            panel:AddControl("Header", {
                Description = "Effect Duration",
                Height      = "30",
            })

            panel:NumSlider("Min Duration (seconds)",
                "npc_kaerosol_gas_throw_high_min", 5, 120, 0)
            panel:ControlHelp("  Minimum total duration of the paralytic effect.\n  Movement impairment begins immediately on exposure.\n  Blackout begins after ~8 s of elapsed exposure.  Default: 25")

            panel:NumSlider("Max Duration (seconds)",
                "npc_kaerosol_gas_throw_high_max", 5, 120, 0)
            panel:ControlHelp("  Maximum total duration of the paralytic effect.\n  Set equal to Min for a fixed duration.  Default: 60")

            panel:AddControl("Label", { Text = "" })

            -- ------------------------------------------------
            --  Info footer
            -- ------------------------------------------------
            panel:ControlHelp(
                "  Effect phases (based on elapsed exposure time):\n" ..
                "    0-5 s   : Movement slows to ~40% of normal\n" ..
                "    5-15 s  : Worsens rapidly; friction raised to 80\n" ..
                "    15 s+   : Near-immobile; screen fades to black\n\n" ..
                "  Changes take effect immediately.\n" ..
                "  NPCs are not affected by the gas (players only).\n" ..
                "  Gas mask wearers (g4p_gasmask) are fully immune.\n" ..
                "  Antidote: Narcan syringe (NPCKAerosol_NarcanClear)"
            )

        end
    )
end)
