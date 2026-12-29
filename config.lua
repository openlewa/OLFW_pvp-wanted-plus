Config = {}

Config.MaxCustomLevel = 10
Config.MaxNativeStars = 5

Config.PointsPerBonusLevel = 120
Config.MaxThreatPoints = 1200
Config.PointGainPerSecondPerStar = 5
Config.PointGainWhileShooting = 12
Config.PointGainCopKill = 80
Config.PointGainPlayerKill = 45

-- Base decay when native wanted is already 0 and no bonus levels remain.
Config.PointDecayPerSecond = 3
-- Much slower decay while a +Fahndungslevel (6–10) is active, so it lasts longer.
Config.BonusLevelDecayPerSecond = 0.75
-- Hold bonus levels for a while after native stars drop before cleanup.
Config.CleanupDelayWhenWantedZero = 90
Config.BonusHoldNativeStars = true

Config.SpawnDistanceMin = 70.0
Config.SpawnDistanceMax = 130.0
Config.DespawnDistance = 420.0

Config.NotifyLevelChanges = true
Config.ShowCustomStarHud = true

Config.TierCooldownSeconds = {
    [6] = 90,
    [7] = 120,
    [8] = 140,
    [9] = 180,
    [10] = 210
}

-- User requested models (with engine model fallbacks in client when unavailable)
Config.MercModels = {
    'mp_m_exarmy_01',
    'csb_ramp_marine',
    'csb_mweather',
    'ig_bountytarget_04',
    'g_m_m_cartelgoons_01'
}

-- Known problematic models (e.g. broken orientation/anim) are skipped runtime.
Config.DisabledMercModels = {
    ['ig_subcrewhead'] = true
}

Config.BlackopsModels = {
    's_m_y_blackops_01',
    's_m_y_blackops_02',
    's_m_y_blackops_03'
}

Config.JuggernautModels = {
    'u_m_m_juggernaut_03',
    'u_m_y_juggernaut_01',
    'u_m_y_juggernaut_02'
}

Config.MercVehicleModel = 'policet3'
Config.HeavySupportVehicleModel = 'barrage'

-- Level 6 additional pursuit unit (Coquette D10 / coquette4).
Config.EnableCoquettePursuit = true
Config.CoquettePursuitAdditional = true
Config.CoquettePursuitTier = 6
Config.CoquettePursuitVehicleModel = 'coquette4'
Config.CoquettePursuitPedModel = 's_m_y_cop_01'
Config.CoquettePursuitPassengerWeapon = 'WEAPON_EMPLAUNCHER'
Config.CoquettePursuitPassengerAmmo = 6
Config.MaxActiveCoquettePursuits = 1
Config.CoquettePursuitCooldownSeconds = 90

-- Level 10 additional air support (NOOSE Valkyrie MOD.0 / valkyrie2).
Config.EnableNooseValkyrie = true
Config.NooseValkyrieAdditional = true
Config.NooseValkyrieTier = 10
Config.NooseValkyrieVehicleModel = 'valkyrie2'
Config.NooseValkyriePedModel = 's_m_y_swat_01'
Config.NooseValkyrieCrewSeats = { -1, 0, 1 }
Config.NooseValkyrieGunnerFallbackWeapons = {
    'WEAPON_CARBINERIFLE'
}
Config.MaxActiveNooseValkyries = 1
Config.NooseValkyrieRetreatWhenNoGunners = true
Config.NooseValkyrieRetreatDespawnSeconds = 12
Config.NooseValkyrieRespawnWhenNoGunners = true
Config.NooseValkyrieRespawnIgnoresCooldown = false

-- Player can enter/drive helper-unit vehicles after clearing the crew.
Config.LockHelperVehicles = false

Config.Loadout = {
    merc = {
        'WEAPON_MILITARYRIFLE',
        'WEAPON_KNIFE'
    },
    blackopsExtra = {
        'WEAPON_GRENADE',
        'WEAPON_RPG'
    },
    juggernaut = {
        'WEAPON_MINIGUN',
        'WEAPON_KNIFE'
    },
    zombieMeleeOnly = {
        'WEAPON_BATTLEAXE'
    }
}

Config.BarrageColor = { primary = 0, secondary = 0 } -- classic black

-- Law-enforcement relationship groups treated as companions of helper units.
Config.AlliedRelationshipGroups = {
    'COP',
    'ARMY',
    'SECURITY_GUARD',
    'PRIVATE_SECURITY',
    'FIREMAN',
    'MEDIC'
}
