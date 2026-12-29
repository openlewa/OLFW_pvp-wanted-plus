local threatPoints = 0
local customLevel = 0
local wantedZeroAt = 0
local lastSpawnAt = {}
local activeGroups = {}
local helperPedSet = {}
local forcedWantedHold = false
local valkyrieRetreatBlocked = false

local relationshipGroupHash = nil
local starDictLoaded = false

local function now()
    return GetGameTimer()
end

local function clamp(value, minValue, maxValue)
    if value < minValue then return minValue end
    if value > maxValue then return maxValue end
    return value
end

local function toWeaponHash(name)
    if type(name) == 'number' then return name end
    return joaat(name)
end

local function applyHelperRelationships(relGroup)
    SetRelationshipBetweenGroups(5, relGroup, `PLAYER`)
    SetRelationshipBetweenGroups(5, `PLAYER`, relGroup)
    SetRelationshipBetweenGroups(0, relGroup, relGroup)

    for i = 1, #(Config.AlliedRelationshipGroups or {}) do
        local ally = joaat(Config.AlliedRelationshipGroups[i])
        SetRelationshipBetweenGroups(0, relGroup, ally)
        SetRelationshipBetweenGroups(0, ally, relGroup)
    end

    SetRelationshipBetweenGroups(1, relGroup, `AMBIENT_GANG_LOST`)
    SetRelationshipBetweenGroups(1, `AMBIENT_GANG_LOST`, relGroup)
end

local function ensureRelationshipGroup()
    if relationshipGroupHash then
        applyHelperRelationships(relationshipGroupHash)
        return relationshipGroupHash
    end

    local rel = AddRelationshipGroup('PVP_WANTED_HELPERS')
    if type(rel) == 'number' then
        relationshipGroupHash = rel
    else
        relationshipGroupHash = joaat('PVP_WANTED_HELPERS')
    end

    applyHelperRelationships(relationshipGroupHash)
    return relationshipGroupHash
end

local function sanitizePedForCombat(ped)
    if not DoesEntityExist(ped) then return end
    ClearPedTasksImmediately(ped)
    SetEntityDynamic(ped, true)
    SetEntityCollision(ped, true, true)
    SetPedCanRagdoll(ped, true)
    SetPedCanPlayAmbientAnims(ped, false)
    SetPedCanPlayAmbientBaseAnims(ped, false)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedCanEvasiveDive(ped, true)
end

local function notify(msg, ntype)
    exports['nd-pvp-bridge']:Notify(msg, ntype or 'inform')
end

local function requestModel(inputModel)
    local candidates = {}
    if type(inputModel) == 'number' then
        candidates[1] = inputModel
    else
        local raw = tostring(inputModel)
        candidates[1] = joaat(raw)
        candidates[2] = joaat(string.lower(raw))
    end

    for i = 1, #candidates do
        local model = candidates[i]
        if IsModelInCdimage(model) then
            RequestModel(model)
            local timeout = now() + 7000
            while not HasModelLoaded(model) do
                if now() > timeout then
                    break
                end
                Wait(0)
            end

            if HasModelLoaded(model) then
                return model
            end
        end
    end

    return nil
end

local fallbackModels = {
    'mp_m_exarmy_01',
    'csb_mweather',
    's_m_y_blackops_01',
    's_m_y_blackops_02',
    's_m_y_blackops_03'
}

local ignoreMercModels = {}
for name, disabled in pairs(Config.DisabledMercModels or {}) do
    if disabled then
        ignoreMercModels[string.lower(name)] = true
    end
end

local function resolveMercModel(seed)
    if #Config.MercModels > 0 then
        local startIdx = (seed % #Config.MercModels) + 1
        for pass = 0, (#Config.MercModels - 1) do
            local idx = ((startIdx + pass - 1) % #Config.MercModels) + 1
            local requestedName = Config.MercModels[idx]
            local lowerName = string.lower(requestedName)
            if not ignoreMercModels[lowerName] then
                local requested = requestModel(requestedName)
                if requested then
                    return requested, lowerName
                end
            end
        end
    end

    for i = 1, #fallbackModels do
        local model = requestModel(fallbackModels[i])
        if model then
            return model, string.lower(fallbackModels[i])
        end
    end

    return nil, nil
end

local function resolveFromList(list, seed)
    if not list or #list == 0 then return nil end
    local idx = (seed % #list) + 1
    return requestModel(list[idx]), string.lower(list[idx])
end

local function spawnCoordsAroundPlayer(minDist, maxDist)
    local ped = cache.ped
    local base = GetEntityCoords(ped)
    local angle = math.rad(math.random(0, 359))
    local dist = math.random(math.floor(minDist), math.floor(maxDist))
    local x = base.x + math.cos(angle) * dist
    local y = base.y + math.sin(angle) * dist
    local z = base.z + 40.0

    local found, groundZ = GetGroundZFor_3dCoord(x, y, z, false)
    if found then
        z = groundZ + 1.0
    else
        z = base.z + 1.0
    end

    local heading = GetHeadingFromVector_2d(base.x - x, base.y - y)
    return vec3(x, y, z), heading
end

local function configureHelperVehicle(vehicle)
    SetEntityAsMissionEntity(vehicle, true, true)
    SetVehicleEngineOn(vehicle, true, true, false)
    SetVehicleHasBeenOwnedByPlayer(vehicle, false)
    SetVehicleDirtLevel(vehicle, 0.0)

    if Config.LockHelperVehicles then
        SetVehicleDoorsLocked(vehicle, 2)
    else
        -- Players can enter / drive helper-unit vehicles.
        SetVehicleDoorsLocked(vehicle, 1)
        SetVehicleDoorsLockedForAllPlayers(vehicle, false)
        SetVehicleNeedsToBeHotwired(vehicle, false)
        SetVehicleUndriveable(vehicle, false)
    end
end

local function configureCombatPed(ped, accuracyBoost)
    local relGroup = ensureRelationshipGroup()

    sanitizePedForCombat(ped)
    SetEntityAsMissionEntity(ped, true, true)
    SetPedRelationshipGroupHash(ped, relGroup)
    -- Do NOT SetPedAsEnemy: that marks them hostile to everyone and causes
    -- helper units (mercs/blackops/juggernaut) to fight police.
    SetPedAsCop(ped, true)
    SetCanAttackFriendly(ped, false, false)
    SetEntityOnlyDamagedByPlayer(ped, true)
    SetPedConfigFlag(ped, 208, true) -- disable injured movement weirdness
    SetPedConfigFlag(ped, 281, true)
    SetPedArmour(ped, 100)
    SetPedMaxHealth(ped, 250)
    SetEntityHealth(ped, 250)
    SetPedAlertness(ped, 3)
    SetPedCombatAbility(ped, 2)
    SetPedCombatRange(ped, 2)
    SetPedCombatMovement(ped, 2)
    SetPedAccuracy(ped, clamp((accuracyBoost or 40), 25, 90))
    SetPedFleeAttributes(ped, 0, false)
    SetPedCanRagdoll(ped, true)
    SetPedCombatAttributes(ped, 1, true)
    SetPedCombatAttributes(ped, 2, true)
    SetPedCombatAttributes(ped, 3, true)
    SetPedCombatAttributes(ped, 5, true)
    SetPedCombatAttributes(ped, 20, true)
    SetPedCombatAttributes(ped, 46, true)
    SetPedCombatAttributes(ped, 13, false)
    SetPedCombatAttributes(ped, 14, false)
    SetPedCombatAttributes(ped, 15, true)
    SetPedCombatAttributes(ped, 21, true)
    SetPedCombatAttributes(ped, 27, true)
    SetPedCombatAttributes(ped, 42, false) -- BF_CanInvestigate (avoid random fights)
    SetPedCanSwitchWeapon(ped, true)
    SetPedDropsWeaponsWhenDead(ped, false)
    SetPedKeepTask(ped, true)

    helperPedSet[ped] = true
end

local function equipWeapons(ped, weapons)
    RemoveAllPedWeapons(ped, true)
    for i = 1, #weapons do
        local weaponHash = toWeaponHash(weapons[i])
        GiveWeaponToPed(ped, weaponHash, 400, false, i == 1)
    end
end

local function equipMercLoadout(ped, modelName, includeBlackopsExplosives)
    local lower = modelName and string.lower(modelName) or ''
    local isZombie = lower:find('zombie02gmm', 1, true) ~= nil

    if isZombie then
        equipWeapons(ped, Config.Loadout.zombieMeleeOnly)
        return
    end

    local list = {}
    for i = 1, #Config.Loadout.merc do
        list[#list + 1] = Config.Loadout.merc[i]
    end

    if includeBlackopsExplosives then
        for i = 1, #Config.Loadout.blackopsExtra do
            list[#list + 1] = Config.Loadout.blackopsExtra[i]
        end
    end

    equipWeapons(ped, list)
end

local function addGroup(group)
    activeGroups[#activeGroups + 1] = group
end

local function countActiveGroupsByKind(kind)
    local count = 0
    for i = 1, #activeGroups do
        if activeGroups[i].kind == kind then
            count = count + 1
        end
    end
    return count
end

local function isPedUsable(ped)
    return ped and ped ~= 0 and DoesEntityExist(ped) and not IsEntityDead(ped)
end

local function getVehicleSeatPed(vehicle, seat)
    if not vehicle or vehicle == 0 or not DoesEntityExist(vehicle) then return 0 end
    return GetPedInVehicleSeat(vehicle, seat)
end

local function taskPedAttackPlayer(ped)
    if not DoesEntityExist(ped) or IsEntityDead(ped) then return end
    TaskCombatPed(ped, cache.ped, 0, 16)
end

local function taskHeliEngagePlayer(pilot, heli)
    if not isPedUsable(pilot) or not heli or heli == 0 or not DoesEntityExist(heli) then return end
    SetHeliBladesFullSpeed(heli)
    TaskVehicleChase(pilot, cache.ped)
    SetDriverAbility(pilot, 1.0)
    SetDriverAggressiveness(pilot, 1.0)
end

local function stopFriendlyFire(ped)
    if not DoesEntityExist(ped) or IsEntityDead(ped) then return end

    SetPedRelationshipGroupHash(ped, ensureRelationshipGroup())
    SetCanAttackFriendly(ped, false, false)
    SetEntityOnlyDamagedByPlayer(ped, true)
    SetPedAsCop(ped, true)

    -- Break off accidental fights with police / other helpers, then retarget player.
    if IsPedInMeleeCombat(ped) then
        ClearPedTasks(ped)
    end

    taskPedAttackPlayer(ped)
end

local function spawnMercConvoy(includeBlackopsExplosives)
    local vehicleModel = requestModel(Config.MercVehicleModel)
    if not vehicleModel then return end

    local coords, heading = spawnCoordsAroundPlayer(Config.SpawnDistanceMin, Config.SpawnDistanceMax)
    local vehicle = CreateVehicle(vehicleModel, coords.x, coords.y, coords.z, heading, true, false)
    if vehicle == 0 then return end

    configureHelperVehicle(vehicle)
    SetVehicleSiren(vehicle, true)
    if Config.BarrageColor then
        SetVehicleCustomPrimaryColour(vehicle, Config.BarrageColor.primary, Config.BarrageColor.primary, Config.BarrageColor.primary)
        SetVehicleCustomSecondaryColour(vehicle, Config.BarrageColor.secondary, Config.BarrageColor.secondary, Config.BarrageColor.secondary)
    end

    local peds = {}
    local seats = { -1, 0, 1, 2 }
    for i = 1, #seats do
        local model, modelName
        if includeBlackopsExplosives then
            model, modelName = resolveFromList(Config.BlackopsModels, i + now())
        else
            model, modelName = resolveMercModel(i + now())
        end
        if model then
            local ped = CreatePedInsideVehicle(vehicle, 4, model, seats[i], true, false)
            if ped and ped ~= 0 then
                SetPedCanRagdollFromPlayerImpact(ped, false)
                SetPedCanRagdoll(ped, false)
                configureCombatPed(ped, includeBlackopsExplosives and 62 or 52)
                equipMercLoadout(ped, modelName, includeBlackopsExplosives)
                SetPedIntoVehicle(ped, vehicle, seats[i])
                SetPedCanRagdoll(ped, true)
                SetPedCanRagdollFromPlayerImpact(ped, true)
                peds[#peds + 1] = ped
            end
        end
    end

    local driver = GetPedInVehicleSeat(vehicle, -1)
    if driver and driver ~= 0 then
        TaskVehicleChase(driver, cache.ped)
        SetDriveTaskDrivingStyle(driver, 786603)
        SetDriverAbility(driver, 1.0)
        SetDriverAggressiveness(driver, 1.0)
    end

    for i = 1, #peds do
        if peds[i] ~= driver then
            taskPedAttackPlayer(peds[i])
        end
    end

    SetModelAsNoLongerNeeded(vehicleModel)
    addGroup({
        tier = includeBlackopsExplosives and 8 or 6,
        vehicles = { vehicle },
        peds = peds,
        createdAt = now()
    })
end

local function ensurePursuitDriver(group)
    if not group or group.kind ~= 'coquette_pursuit' then return end
    local vehicle = group.vehicles and group.vehicles[1]
    if not vehicle or vehicle == 0 or not DoesEntityExist(vehicle) then return end

    local driver = getVehicleSeatPed(vehicle, -1)
    if isPedUsable(driver) then
        TaskVehicleChase(driver, cache.ped)
        SetDriveTaskDrivingStyle(driver, 786603)
        SetDriverAbility(driver, 1.0)
        SetDriverAggressiveness(driver, 1.0)
        return
    end

    local replacement = nil
    for i = 1, #(group.peds or {}) do
        local ped = group.peds[i]
        if isPedUsable(ped) then
            replacement = ped
            break
        end
    end

    if not replacement then return end

    ClearPedTasks(replacement)
    SetPedIntoVehicle(replacement, vehicle, -1)
    TaskVehicleChase(replacement, cache.ped)
    SetDriveTaskDrivingStyle(replacement, 786603)
    SetDriverAbility(replacement, 1.0)
    SetDriverAggressiveness(replacement, 1.0)
end

local function spawnPursuitCoquette()
    if not Config.EnableCoquettePursuit then return end

    local maxActive = Config.MaxActiveCoquettePursuits or 1
    if countActiveGroupsByKind('coquette_pursuit') >= maxActive then return end

    local timestamp = math.floor(now() / 1000)
    local cd = Config.CoquettePursuitCooldownSeconds or 90
    local last = lastSpawnAt['coquette_pursuit'] or 0
    if (timestamp - last) < cd then return end

    local vehicleModel = requestModel(Config.CoquettePursuitVehicleModel)
    if not vehicleModel then return end

    local pedModel = requestModel(Config.CoquettePursuitPedModel)
    if not pedModel then
        SetModelAsNoLongerNeeded(vehicleModel)
        return
    end

    local coords, heading = spawnCoordsAroundPlayer(Config.SpawnDistanceMin, Config.SpawnDistanceMax)
    local vehicle = CreateVehicle(vehicleModel, coords.x, coords.y, coords.z, heading, true, false)
    if vehicle == 0 then
        SetModelAsNoLongerNeeded(vehicleModel)
        SetModelAsNoLongerNeeded(pedModel)
        return
    end

    configureHelperVehicle(vehicle)
    SetVehicleSiren(vehicle, true)

    local peds = {}
    local seats = { -1, 0 }
    for i = 1, #seats do
        local ped = CreatePedInsideVehicle(vehicle, 4, pedModel, seats[i], true, false)
        if ped and ped ~= 0 then
            SetPedCanRagdollFromPlayerImpact(ped, false)
            SetPedCanRagdoll(ped, false)
            configureCombatPed(ped, 58)
            SetPedIntoVehicle(ped, vehicle, seats[i])
            SetPedCanRagdoll(ped, true)
            SetPedCanRagdollFromPlayerImpact(ped, true)
            peds[#peds + 1] = ped
        end
    end

    local driver = getVehicleSeatPed(vehicle, -1)
    local passenger = getVehicleSeatPed(vehicle, 0)

    if isPedUsable(driver) then
        TaskVehicleChase(driver, cache.ped)
        SetDriveTaskDrivingStyle(driver, 786603)
        SetDriverAbility(driver, 1.0)
        SetDriverAggressiveness(driver, 1.0)
    end

    if isPedUsable(passenger) then
        local weaponHash = toWeaponHash(Config.CoquettePursuitPassengerWeapon)
        local ammo = Config.CoquettePursuitPassengerAmmo or 6
        RemoveAllPedWeapons(passenger, true)
        GiveWeaponToPed(passenger, weaponHash, ammo, false, true)
        SetPedAmmo(passenger, weaponHash, ammo)
        taskPedAttackPlayer(passenger)
    end

    SetModelAsNoLongerNeeded(vehicleModel)
    SetModelAsNoLongerNeeded(pedModel)
    lastSpawnAt['coquette_pursuit'] = timestamp

    addGroup({
        kind = 'coquette_pursuit',
        tier = Config.CoquettePursuitTier or 6,
        vehicles = { vehicle },
        peds = peds,
        createdAt = now()
    })
end

local function spawnJuggernaut()
    local model = select(1, resolveFromList(Config.JuggernautModels, now()))
    if not model then
        model = requestModel('s_m_y_blackops_01')
        if not model then return end
    end

    local coords, heading = spawnCoordsAroundPlayer(40.0, 80.0)
    local ped = CreatePed(4, model, coords.x, coords.y, coords.z, heading, true, false)
    if ped == 0 then return end

    configureCombatPed(ped, 70)
    SetPedArmour(ped, 250)
    SetPedMaxHealth(ped, 450)
    SetEntityHealth(ped, 450)
    equipWeapons(ped, Config.Loadout.juggernaut)
    taskPedAttackPlayer(ped)

    addGroup({
        tier = 7,
        vehicles = {},
        peds = { ped },
        createdAt = now()
    })
end

local function spawnHeavySupport()
    local vehicleModel = requestModel(Config.HeavySupportVehicleModel)
    if not vehicleModel then return end

    local coords, heading = spawnCoordsAroundPlayer(Config.SpawnDistanceMin + 20.0, Config.SpawnDistanceMax + 30.0)
    local vehicle = CreateVehicle(vehicleModel, coords.x, coords.y, coords.z, heading, true, false)
    if vehicle == 0 then return end

    configureHelperVehicle(vehicle)
    if Config.BarrageColor then
        SetVehicleCustomPrimaryColour(vehicle, Config.BarrageColor.primary, Config.BarrageColor.primary, Config.BarrageColor.primary)
        SetVehicleCustomSecondaryColour(vehicle, Config.BarrageColor.secondary, Config.BarrageColor.secondary, Config.BarrageColor.secondary)
    end

    local crewHash = requestModel('s_m_y_blackops_01')
    if not crewHash then
        crewHash = select(1, resolveMercModel(now()))
    end
    local peds = {}

    if crewHash then
        local driver = CreatePedInsideVehicle(vehicle, 4, crewHash, -1, true, false)
        if driver and driver ~= 0 then
            SetPedCanRagdollFromPlayerImpact(driver, false)
            SetPedCanRagdoll(driver, false)
            configureCombatPed(driver, 68)
            equipMercLoadout(driver, 'blackops', true)
            TaskVehicleChase(driver, cache.ped)
            SetDriveTaskDrivingStyle(driver, 786603)
            SetPedCanRagdoll(driver, true)
            SetPedCanRagdollFromPlayerImpact(driver, true)
            peds[#peds + 1] = driver
        end
    end

    SetModelAsNoLongerNeeded(vehicleModel)
    addGroup({
        tier = 9,
        vehicles = { vehicle },
        peds = peds,
        createdAt = now()
    })
end

local function countUsableValkyrieGunners(group)
    local count = 0
    local vehicle = group.vehicles and group.vehicles[1]
    local pilot = getVehicleSeatPed(vehicle, -1)

    for i = 1, #(group.peds or {}) do
        local ped = group.peds[i]
        if isPedUsable(ped) and ped ~= pilot then
            count = count + 1
        end
    end

    return count
end

local function ensureValkyriePilot(group)
    if not group or group.kind ~= 'noose_valkyrie' or group.retreating then return end
    local heli = group.vehicles and group.vehicles[1]
    if not heli or heli == 0 or not DoesEntityExist(heli) then return end

    local pilot = getVehicleSeatPed(heli, -1)
    if isPedUsable(pilot) then
        taskHeliEngagePlayer(pilot, heli)
        return
    end

    local replacement = nil
    for i = 1, #(group.peds or {}) do
        local ped = group.peds[i]
        if isPedUsable(ped) then
            replacement = ped
            break
        end
    end

    if not replacement then return end

    ClearPedTasks(replacement)
    SetPedIntoVehicle(replacement, heli, -1)
    taskHeliEngagePlayer(replacement, heli)
end

local function shouldRetreatValkyrie(group)
    if not Config.NooseValkyrieRetreatWhenNoGunners then return false end
    if not group or group.kind ~= 'noose_valkyrie' or group.retreating then return false end
    return countUsableValkyrieGunners(group) <= 0
end

local function startValkyrieRetreat(group)
    if not group or group.retreating then return end
    group.retreating = true
    group.retreatStartedAt = now()

    if not Config.NooseValkyrieRespawnWhenNoGunners then
        valkyrieRetreatBlocked = true
    end

    local heli = group.vehicles and group.vehicles[1]
    for i = 1, #(group.peds or {}) do
        local ped = group.peds[i]
        if isPedUsable(ped) then
            ClearPedTasks(ped)
        end
    end

    if not heli or heli == 0 or not DoesEntityExist(heli) then return end

    local pilot = getVehicleSeatPed(heli, -1)
    if not isPedUsable(pilot) then
        for i = 1, #(group.peds or {}) do
            local ped = group.peds[i]
            if isPedUsable(ped) then
                ClearPedTasks(ped)
                SetPedIntoVehicle(ped, heli, -1)
                pilot = ped
                break
            end
        end
    end

    if not isPedUsable(pilot) then return end

    local playerCoords = GetEntityCoords(cache.ped)
    local heliCoords = GetEntityCoords(heli)
    local dx = heliCoords.x - playerCoords.x
    local dy = heliCoords.y - playerCoords.y
    local dist = math.sqrt((dx * dx) + (dy * dy))
    if dist < 1.0 then dist = 1.0 end

    local awayX = heliCoords.x + (dx / dist) * 420.0
    local awayY = heliCoords.y + (dy / dist) * 420.0
    local awayZ = heliCoords.z + 90.0

    SetHeliBladesFullSpeed(heli)
    TaskHeliMission(pilot, heli, 0, 0, awayX, awayY, awayZ, 4, 45.0, -1.0, -1.0, 55, 40, -1.0, 0)
end

local function maintainValkyrieGroup(group)
    if not group or group.kind ~= 'noose_valkyrie' then return false end

    if group.retreating then
        local started = group.retreatStartedAt or now()
        local elapsed = (now() - started) / 1000
        if elapsed >= (Config.NooseValkyrieRetreatDespawnSeconds or 12) then
            return true -- force cleanup
        end
        return false
    end

    ensureValkyriePilot(group)
    if shouldRetreatValkyrie(group) then
        startValkyrieRetreat(group)
    end

    return false
end

local function spawnNooseValkyrie()
    if not Config.EnableNooseValkyrie then return end
    if valkyrieRetreatBlocked then return end

    local maxActive = Config.MaxActiveNooseValkyries or 1
    if countActiveGroupsByKind('noose_valkyrie') >= maxActive then return end

    -- Respawn after retreat uses the normal Level-10 wave cooldown
    -- (Config.NooseValkyrieRespawnIgnoresCooldown = false → no bypass here).

    local vehicleModel = requestModel(Config.NooseValkyrieVehicleModel)
    if not vehicleModel then return end

    local pedModel = requestModel(Config.NooseValkyriePedModel)
    if not pedModel then
        SetModelAsNoLongerNeeded(vehicleModel)
        return
    end

    local coords, heading = spawnCoordsAroundPlayer(Config.SpawnDistanceMin + 40.0, Config.SpawnDistanceMax + 80.0)
    coords = vec3(coords.x, coords.y, coords.z + 45.0)

    local heli = CreateVehicle(vehicleModel, coords.x, coords.y, coords.z, heading, true, false)
    if heli == 0 then
        SetModelAsNoLongerNeeded(vehicleModel)
        SetModelAsNoLongerNeeded(pedModel)
        return
    end

    configureHelperVehicle(heli)
    SetHeliBladesFullSpeed(heli)
    SetVehicleEngineOn(heli, true, true, false)

    local seats = Config.NooseValkyrieCrewSeats or { -1, 0, 1 }
    local peds = {}
    local gunnerWeapons = Config.NooseValkyrieGunnerFallbackWeapons or { 'WEAPON_CARBINERIFLE' }

    for i = 1, #seats do
        local seat = seats[i]
        local ped = CreatePedInsideVehicle(heli, 4, pedModel, seat, true, false)
        if ped and ped ~= 0 then
            SetPedCanRagdollFromPlayerImpact(ped, false)
            SetPedCanRagdoll(ped, false)
            configureCombatPed(ped, 70)
            SetPedIntoVehicle(ped, heli, seat)
            SetPedCanRagdoll(ped, true)
            SetPedCanRagdollFromPlayerImpact(ped, true)

            if seat ~= -1 then
                equipWeapons(ped, gunnerWeapons)
                taskPedAttackPlayer(ped)
            end

            peds[#peds + 1] = ped
        end
    end

    local pilot = getVehicleSeatPed(heli, -1)
    if isPedUsable(pilot) then
        taskHeliEngagePlayer(pilot, heli)
    end

    SetModelAsNoLongerNeeded(vehicleModel)
    SetModelAsNoLongerNeeded(pedModel)
    lastSpawnAt['noose_valkyrie'] = math.floor(now() / 1000)

    addGroup({
        kind = 'noose_valkyrie',
        tier = Config.NooseValkyrieTier or 10,
        vehicles = { heli },
        peds = peds,
        createdAt = now(),
        retreating = false
    })
end

local function cleanupEntity(handle)
    if not handle or handle == 0 then return end
    helperPedSet[handle] = nil
    if DoesEntityExist(handle) then
        SetEntityAsMissionEntity(handle, true, true)
        DeleteEntity(handle)
    end
end

local function cleanupGroups(forceAll)
    local playerCoords = GetEntityCoords(cache.ped)
    ensureRelationshipGroup()

    if forceAll then
        valkyrieRetreatBlocked = false
    end

    for i = #activeGroups, 1, -1 do
        local group = activeGroups[i]
        local anyAlive = false
        local forceGroup = forceAll

        if group.kind == 'coquette_pursuit' and not forceGroup then
            ensurePursuitDriver(group)
        elseif group.kind == 'noose_valkyrie' and not forceGroup then
            if maintainValkyrieGroup(group) then
                forceGroup = true
            end
        end

        for v = #group.vehicles, 1, -1 do
            local veh = group.vehicles[v]
            if not DoesEntityExist(veh) then
                table.remove(group.vehicles, v)
            else
                if not Config.LockHelperVehicles then
                    SetVehicleDoorsLocked(veh, 1)
                    SetVehicleDoorsLockedForAllPlayers(veh, false)
                end

                local dist = #(playerCoords - GetEntityCoords(veh))
                if forceGroup or dist > Config.DespawnDistance then
                    cleanupEntity(veh)
                    table.remove(group.vehicles, v)
                else
                    anyAlive = true
                end
            end
        end

        for p = #group.peds, 1, -1 do
            local ped = group.peds[p]
            if not DoesEntityExist(ped) or IsEntityDead(ped) then
                cleanupEntity(ped)
                table.remove(group.peds, p)
            else
                local dist = #(playerCoords - GetEntityCoords(ped))
                if forceGroup or dist > Config.DespawnDistance then
                    cleanupEntity(ped)
                    table.remove(group.peds, p)
                else
                    anyAlive = true
                    if not group.retreating then
                        stopFriendlyFire(ped)
                    end
                end
            end
        end

        if forceGroup or (not anyAlive and #group.peds == 0 and #group.vehicles == 0) then
            table.remove(activeGroups, i)
        end
    end
end

local function maybeSpawnByTier(level)
    local timestamp = math.floor(now() / 1000)

    local function ready(tier)
        local cd = Config.TierCooldownSeconds[tier] or 120
        local last = lastSpawnAt[tier] or 0
        return (timestamp - last) >= cd
    end

    if level >= 10 and ready(10) then
        lastSpawnAt[10] = timestamp
        spawnHeavySupport()
        spawnMercConvoy(true)
        spawnJuggernaut()
        if Config.EnableNooseValkyrie and Config.NooseValkyrieAdditional then
            spawnNooseValkyrie()
        end
        return
    end

    if level >= 9 and ready(9) then
        lastSpawnAt[9] = timestamp
        spawnHeavySupport()
        return
    end

    if level >= 8 and ready(8) then
        lastSpawnAt[8] = timestamp
        spawnMercConvoy(true)
        return
    end

    if level >= 7 and ready(7) then
        lastSpawnAt[7] = timestamp
        spawnJuggernaut()
        return
    end

    if level >= 6 and ready(6) then
        lastSpawnAt[6] = timestamp
        spawnMercConvoy(false)
        if Config.EnableCoquettePursuit and Config.CoquettePursuitAdditional then
            spawnPursuitCoquette()
        end
    end
end

local function applyNativeWantedStars(stars)
    local pid = cache.playerId
    local current = GetPlayerWantedLevel(pid)
    if current ~= stars then
        SetPlayerWantedLevel(pid, stars, false)
        SetPlayerWantedLevelNow(pid, false)
    end
end

local function setCustomLevel(nextLevel)
    nextLevel = clamp(nextLevel, 0, Config.MaxCustomLevel)
    if nextLevel == customLevel then return end
    customLevel = nextLevel
    LocalPlayer.state:set('pvpWantedLevel', customLevel, true)
    if Config.NotifyLevelChanges then
        if customLevel <= 0 then
            notify('Fahndung beendet (0/10).', 'success')
        else
            notify(('Fahndungsstufe %d/10'):format(customLevel), customLevel >= 6 and 'error' or 'inform')
        end
    end
end

local function updateCustomWantedLevel()
    if LocalPlayer.state.pvpWantedSearchEscaped then
        threatPoints = 0
        wantedZeroAt = now()
        forcedWantedHold = false
        setCustomLevel(0)
        return
    end

    local stars = GetPlayerWantedLevel(cache.playerId)
    local shooting = IsPedShooting(cache.ped)
    -- Stars we forced for +Fahndung hold do not count as fresh engagement.
    local engaging = shooting or (stars > 0 and not forcedWantedHold)

    if engaging then
        wantedZeroAt = 0
        forcedWantedHold = false
        local gain = Config.PointGainPerSecondPerStar * math.max(stars, 1)
        if shooting then
            gain += Config.PointGainWhileShooting
        end
        threatPoints = clamp(threatPoints + gain, 0, Config.MaxThreatPoints)
    else
        if wantedZeroAt == 0 then
            wantedZeroAt = now()
        end

        local decay = (customLevel >= 6) and Config.BonusLevelDecayPerSecond or Config.PointDecayPerSecond
        threatPoints = math.max(0, threatPoints - decay)
    end

    local bonus = math.floor(threatPoints / Config.PointsPerBonusLevel)
    local nextLevel

    if engaging and stars > 0 then
        nextLevel = clamp(stars + bonus, 0, Config.MaxCustomLevel)
    elseif bonus > 0 then
        nextLevel = clamp(Config.MaxNativeStars + bonus, 0, Config.MaxCustomLevel)
    else
        nextLevel = 0
    end

    setCustomLevel(nextLevel)

    if LocalPlayer.state.pvpStoreRobberyHold then
        forcedWantedHold = false
    elseif Config.BonusHoldNativeStars and nextLevel >= 6 then
        applyNativeWantedStars(Config.MaxNativeStars)
        forcedWantedHold = true
    else
        forcedWantedHold = false
        if nextLevel > 0 and stars < math.min(Config.MaxNativeStars, nextLevel) then
            applyNativeWantedStars(math.min(Config.MaxNativeStars, nextLevel))
        end
    end

    if nextLevel >= 6 then
        maybeSpawnByTier(nextLevel)
    end
end

local function ensureStarDict()
    if starDictLoaded then return true end
    RequestStreamedTextureDict('mpleaderboard', false)
    if HasStreamedTextureDictLoaded('mpleaderboard') then
        starDictLoaded = true
        return true
    end
    return false
end

-- Extra star row for levels 6–10 (native HUD only shows 1–5).
CreateThread(function()
    while true do
        if Config.ShowCustomStarHud and customLevel >= 6 and ensureStarDict() then
            -- Hide native wanted so we draw a consistent 10-star display.
            HideHudComponentThisFrame(1)

            local total = customLevel
            local startX = 0.84
            local y1 = 0.055
            local y2 = 0.078
            local spacing = 0.018
            local size = 0.018

            for i = 1, 5 do
                local lit = i <= math.min(total, 5)
                local r, g, b = lit and 255 or 60, lit and 200 or 60, lit and 40 or 60
                DrawSprite('mpleaderboard', 'leaderboard_star_icon', startX + (i - 1) * spacing, y1, size, size * 1.6, 0.0, r, g, b, 220)
            end

            for i = 1, 5 do
                local levelIndex = 5 + i
                local lit = total >= levelIndex
                -- +Fahndung stars in brighter gold/red.
                local r, g, b = lit and 255 or 50, lit and 80 or 50, lit and 80 or 50
                DrawSprite('mpleaderboard', 'leaderboard_star_icon', startX + (i - 1) * spacing, y2, size, size * 1.6, 0.0, r, g, b, 230)
            end

            Wait(0)
        else
            Wait(200)
        end
    end
end)

AddEventHandler('gameEventTriggered', function(eventName, data)
    if eventName ~= 'CEventNetworkEntityDamage' then return end

    local victim = data[1]
    local attacker = data[2]
    local victimDied = data[4] == 1
    if not victimDied then return end
    if attacker ~= cache.ped then return end
    if not IsEntityAPed(victim) then return end

    if IsPedAPlayer(victim) then
        threatPoints = clamp(threatPoints + Config.PointGainPlayerKill, 0, Config.MaxThreatPoints)
    elseif IsPedCop(victim) or helperPedSet[victim] then
        threatPoints = clamp(threatPoints + Config.PointGainCopKill, 0, Config.MaxThreatPoints)
    end
end)

CreateThread(function()
    ensureRelationshipGroup()

    while true do
        updateCustomWantedLevel()

        if wantedZeroAt > 0 and customLevel <= 0 then
            valkyrieRetreatBlocked = false
            local elapsed = (now() - wantedZeroAt) / 1000
            if elapsed >= Config.CleanupDelayWhenWantedZero then
                cleanupGroups(true)
            else
                cleanupGroups(false)
            end
        else
            cleanupGroups(false)
        end

        Wait(1000)
    end
end)

RegisterCommand('wantedplus', function()
    notify(('Fahndung %d/10 | ThreatPoints: %d'):format(customLevel, math.floor(threatPoints)), 'inform')
end, false)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= cache.resource then return end
    cleanupGroups(true)
end)
