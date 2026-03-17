-- ============================================================
--  NPC Adamsite Gas Throw  |  npc_adamsite_gas_throw_menu.lua
--  Client-side Options menu panel.
--
--  Registers under the shared "Bombin Addons" category inside
--  the Options tab of the spawnmenu.
-- ============================================================

if SERVER then return end

local ADDON_CATEGORY = "Bombin Addons"

hook.Add("AddToolMenuCategories", "NPCAdamsiteGasThrow_AddCategory", function()
    spawnmenu.AddToolMenuCategory(ADDON_CATEGORY)
end)

hook.Add("PopulateToolMenu", "NPCAdamsiteGasThrow_PopulateMenu", function()
    spawnmenu.AddToolMenuOption(
        "Options",
        ADDON_CATEGORY,
        "npc_adamsite_gas_throw_settings",
        "NPC Adamsite Gas Throw",
        "",
        "",
        function(panel)

            panel:ClearControls()

            -- ------------------------------------------------
            --  Header
            -- ------------------------------------------------
            panel:AddControl("Header", {
                Description = "NPC Adamsite (DM) Gas Throw Settings",
                Height      = "40",
            })

            panel:CheckBox("Enable NPC Adamsite Gas Throws", "npc_adamsite_gas_throw_enabled")
            panel:ControlHelp("  Master on/off switch for the entire addon.")

            panel:CheckBox("Debug Announce in Console", "npc_adamsite_gas_throw_announce")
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
                "npc_adamsite_gas_throw_chance", 0, 1, 2)
            panel:ControlHelp("  Probability (0.00 - 1.00) that an eligible NPC throws\n  a gas canister each time it is checked.  Default: 0.20")

            panel:NumSlider("Check Interval (seconds)",
                "npc_adamsite_gas_throw_interval", 1, 30, 0)
            panel:ControlHelp("  How many seconds between throw-eligibility checks\n  for each individual NPC.  Default: 8")

            panel:NumSlider("Throw Cooldown (seconds)",
                "npc_adamsite_gas_throw_cooldown", 1, 60, 0)
            panel:ControlHelp("  Minimum seconds that must pass between throws\n  for the same NPC.  Default: 20")

            panel:AddControl("Label", { Text = "" })

            -- ------------------------------------------------
            --  Projectile behaviour
            -- ------------------------------------------------
            panel:AddControl("Header", {
                Description = "Projectile Behaviour",
                Height      = "30",
            })

            panel:NumSlider("Launch Speed (units/s)",
                "npc_adamsite_gas_throw_speed", 100, 1500, 0)
            panel:ControlHelp("  How fast the gas canister is thrown.  Default: 700")

            panel:NumSlider("Arc Factor",
                "npc_adamsite_gas_throw_arc", 0, 1, 2)
            panel:ControlHelp("  Upward lob strength.\n  0.00 = nearly flat,  1.00 = very high arc.  Default: 0.25")

            panel:NumSlider("Spawn Offset (units)",
                "npc_adamsite_gas_throw_spawn_dist", 20, 150, 0)
            panel:ControlHelp("  Forward distance from the NPC's eye to where the\n  canister spawns.  Increase if you see self-collision.  Default: 52")

            panel:CheckBox("Apply Random Spin to Canister", "npc_adamsite_gas_throw_spin")
            panel:ControlHelp("  Adds a random angular impulse to the canister in flight.")

            panel:AddControl("Label", { Text = "" })

            -- ------------------------------------------------
            --  Engagement range
            -- ------------------------------------------------
            panel:AddControl("Header", {
                Description = "Engagement Range",
                Height      = "30",
            })

            panel:NumSlider("Max Distance",
                "npc_adamsite_gas_throw_max_dist", 200, 6000, 0)
            panel:ControlHelp("  NPCs will not throw if the player is farther than\n  this many units away.  Default: 2200")

            panel:NumSlider("Min Distance",
                "npc_adamsite_gas_throw_min_dist", 0, 500, 0)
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
                "npc_adamsite_gas_throw_cloud_min", 50, 600, 0)
            panel:ControlHelp("  Minimum radius of the gas cloud.  Default: 150")

            panel:NumSlider("Cloud Radius Max (units)",
                "npc_adamsite_gas_throw_cloud_max", 50, 600, 0)
            panel:ControlHelp("  Maximum radius of the gas cloud.  Default: 300")

            panel:AddControl("Label", { Text = "" })

            -- ------------------------------------------------
            --  Effect Duration
            -- ------------------------------------------------
            panel:AddControl("Header", {
                Description = "Effect Duration",
                Height      = "30",
            })

            panel:NumSlider("Min Duration (seconds)",
                "npc_adamsite_gas_throw_high_min", 10, 180, 0)
            panel:ControlHelp("  Minimum duration of Adamsite syndrome.\n  Adamsite is historically persistent (real: 1-2 hrs).\n  Default: 60")

            panel:NumSlider("Max Duration (seconds)",
                "npc_adamsite_gas_throw_high_max", 10, 180, 0)
            panel:ControlHelp("  Maximum duration of Adamsite syndrome.\n  Set equal to Min for a fixed duration.\n  Default: 120")

            panel:AddControl("Label", { Text = "" })

            -- ------------------------------------------------
            --  Info footer
            -- ------------------------------------------------
            panel:ControlHelp(
                "  Adamsite (DM) — Organoarsenic vomiting agent.\n" ..
                "\n" ..
                "  EFFECTS (player only, NPCs unaffected):\n" ..
                "  - Violent vomiting projectiles (very frequent)\n" ..
                "  - Involuntary sneeze clusters (2-4 per burst)\n" ..
                "    Sneezes are NPC-audible — breaks stealth\n" ..
                "  - Blepharospasm (rapid involuntary blink cuts)\n" ..
                "    Requires cl_realistic_blinking.lua (modified)\n" ..
                "  - Malaise: sluggish movement input response\n" ..
                "  - Mucous secretion screen-edge obscuration\n" ..
                "  - Micro-tremor camera shiver (chills)\n" ..
                "  - Oppressive ambient audio drone\n" ..
                "\n" ..
                "  ANTIDOTE: BAL syringe (NPCAdamsite_AntidoteClear)\n" ..
                "  Chelation onset: ~20s. Staged relief.\n" ..
                "  Gas mask wearers (g4p_gasmask) are fully immune."
            )

        end
    )
end)
