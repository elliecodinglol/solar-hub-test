-- Solar Hub, Adopt Me. Loads the shared UI, then builds the pet-care window.
-- Fisch will be a separate script. Settings live on getgenv().

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local Workspace = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")
local LocalPlayer = Players.LocalPlayer

local ClientData = require(ReplicatedStorage:WaitForChild("ClientModules"):WaitForChild("Core"):WaitForChild("ClientData"))
local API = ReplicatedStorage:WaitForChild("API")

local MysteryHelper = nil
pcall(function()
	local modules = ReplicatedStorage:WaitForChild("new", 10)
	if not modules then return end
	modules = modules:WaitForChild("modules", 10)
	if not modules then return end
	local ailments = modules:WaitForChild("Ailments", 10)
	if not ailments then return end
	local helpers = ailments:WaitForChild("Helpers", 10)
	if not helpers then return end
	local helper = helpers:WaitForChild("MysteryHelper", 10)
	if helper then
		MysteryHelper = require(helper)
	end
end)

local HOME = Vector3.new(0, 360, 0)
local HIGH_PLATFORM = Vector3.new(0, 350, 0)
local MYSTERY_SLOT_PRIORITY = {
	"pet_me", "dirty", "hungry", "thirsty", "bored", "sleepy",
	"toilet", "sick", "salon", "walk", "ride",
}

local function removeFirst(list, value)
	for index, item in ipairs(list) do
		if item == value then
			table.remove(list, index)
			return true
		end
	end
	return false
end

local function teleportTo(x, y, z)
	local character = LocalPlayer.Character
	if not character then return end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	hrp.CFrame = CFrame.new(x, y, z)
end

local function teleportHome()
	teleportTo(HOME.X, HOME.Y, HOME.Z)
end

local function pickMysterySlot(slots)
	if type(slots) ~= "table" then return nil, nil end
	for _, name in ipairs(MYSTERY_SLOT_PRIORITY) do
		for key, value in pairs(slots) do
			if value == name then
				return key, value
			end
		end
	end
	return next(slots)
end

local function findPetWrapper(petUnique)
	local wrappers = ClientData.get("pet_char_wrappers") or {}
	for _, wrapper in ipairs(wrappers) do
		if wrapper.pet_unique == petUnique then
			return wrapper
		end
	end
	return nil
end

local function waitForPetWrapper(timeout)
	local waited = 0
	while waited < timeout do
		local wrappers = ClientData.get("pet_char_wrappers")
		if wrappers and wrappers[1] and wrappers[1].char then
			return wrappers
		end
		task.wait(0.5)
		waited += 0.5
	end
	return nil
end

local function getEquippedPetCharacter()
	local ok, petChar = pcall(function()
		local wrappers = ClientData.get("pet_char_wrappers")
		if not wrappers or not wrappers[1] then
			return nil
		end
		return wrappers[1].char
	end)
	if ok then
		return petChar
	end
	return nil
end

local function randomMoveStep(humanoid, hrp, maxWait, keepGoing)
	local dir = Vector3.new(math.random(-1, 1), 0, math.random(-1, 1))
	if dir.Magnitude == 0 then
		dir = Vector3.new(1, 0, 0)
	end
	local target = hrp.Position + dir.Unit * 10
	local reached = false
	local conn = humanoid.MoveToFinished:Connect(function()
		reached = true
	end)
	humanoid:MoveTo(target)
	local waited = 0
	while not reached and waited < maxWait do
		if keepGoing and not keepGoing() then
			break
		end
		task.wait(0.1)
		waited += 0.1
	end
	conn:Disconnect()
end

local function findDefaultStrollerUnique()
	local inventory = ClientData.get("inventory")
	if inventory and inventory.strollers then
		for _, stroller in pairs(inventory.strollers) do
			if stroller.id == "stroller-default" then
				return stroller.unique
			end
		end
	end
	return nil
end

local function equipTool(unique)
	API:WaitForChild("ToolAPI/Equip"):InvokeServer(unique, {use_sound_delay = true, equip_as_last = false})
end

local function unequipTool(unique)
	API:WaitForChild("ToolAPI/Unequip"):InvokeServer(unique)
end

local function getServerEquippedPetId()
	return ClientData.get_server(LocalPlayer, "equip_manager").pets[1].unique
end

local function refreshAilments()
	local g = getgenv()
	g.PetAilmentsArray = {}
	local manager = ClientData.get_server(LocalPlayer, "ailments_manager") or {}
	local ailments = manager.ailments or {}
	local petUnique = nil
	pcall(function()
		petUnique = getServerEquippedPetId()
	end)
	if not petUnique then
		return
	end
	for _, record in pairs(ailments[petUnique] or {}) do
		if record and record.kind and (record.progress or 0) <= 0.99 then
			table.insert(g.PetAilmentsArray, record.kind)
		end
	end
end

local function isAilmentActive(ailment)
	local ok, active = pcall(function()
		local manager = ClientData.get_server(LocalPlayer, "ailments_manager") or {}
		local petUnique = nil
		pcall(function()
			petUnique = getServerEquippedPetId()
		end)
		if not petUnique then
			return false
		end
		local rows = (manager.ailments or {})[petUnique] or {}
		for _, record in pairs(rows) do
			if record.kind == ailment and (record.progress or 0) <= 0.99 then
				return true
			end
		end
		return false
	end)
	return ok and active or false
end

local function getAilmentProgress(ailment)
	local ok, progress = pcall(function()
		local manager = ClientData.get_server(LocalPlayer, "ailments_manager") or {}
		local petUnique = nil
		pcall(function()
			petUnique = getServerEquippedPetId()
		end)
		if not petUnique then
			return nil
		end
		local rows = (manager.ailments or {})[petUnique] or {}
		for _, record in pairs(rows) do
			if record.kind == ailment then
				return record.progress or 0
			end
		end
		return nil
	end)
	if ok and progress then
		return progress
	end
	return nil
end

local function waitUntilCleared(ailment, maxSeconds)
	local elapsed = 0
	while true do
		task.wait(1)
		elapsed += 1
		if not (isAilmentActive(ailment) and elapsed <= maxSeconds) then
			break
		end
	end
	return elapsed
end

local function equipPetById(unique)
	if not unique then
		return
	end
	local equip = API:FindFirstChild("ToolAPI/Equip")
	if not equip then
		return
	end
	equip:InvokeServer(unique, {use_sound_delay = true, equip_as_last = false})
end

local function currentEquippedPetId()
	local ok, id = pcall(getServerEquippedPetId)
	if ok then
		return id
	end
	return nil
end

local function rememberEquippedPet()
	local id = currentEquippedPetId()
	if id then
		getgenv().LastEquippedPetId = id
	end
	return id
end

local function caringForSelectedPet()
	local g = getgenv()
	return g.CareForSelectedPet == true and g.SelectedPetUniqueId ~= nil
end

local function equipSelectedPet()
	local g = getgenv()
	if caringForSelectedPet() then
		equipPetById(g.SelectedPetUniqueId)
		return
	end
	if currentEquippedPetId() then
		rememberEquippedPet()
		return
	end
	equipPetById(g.LastEquippedPetId)
end

local function tryEquipSelectedPet()
	pcall(equipSelectedPet)
end

local function getClientEquippedPetId()
	local data = ClientData.get_data()
	if not data then
		return nil
	end
	local me = data[LocalPlayer.Name]
	if not me then
		return LocalPlayer.Name
	end
	local manager = me.equip_manager
	if not manager or not manager.pets or not manager.pets[1] then
		return nil
	end
	return manager.pets[1].unique
end

local function getPetXp(unique)
	local data = ClientData.get_data()
	local me = data and data[LocalPlayer.Name]
	if not me or not me.inventory or not me.inventory.pets then
		return nil
	end
	local pet = me.inventory.pets[unique]
	if not pet then
		return nil
	end
	return (pet.properties and pet.properties.xp) or 0
end

local function holdAndEjectPet()
	local petChar = getEquippedPetCharacter()
	if not petChar then
		error("pet_char_wrappers[1].char is nil")
	end
	API:WaitForChild("AdoptAPI/HoldBaby"):FireServer(petChar)
	task.wait(1)
	API:WaitForChild("AdoptAPI/EjectBaby"):FireServer(petChar)
end

local function tryHoldAndEjectPet()
	for _ = 1, 5 do
		if pcall(holdAndEjectPet) then
			return true
		end
		task.wait(1)
	end
	return false
end

local function runLogged(fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		warn("[AutoPlatformBuy] Error: ", tostring(fn), "\n", err)
	end
	return ok, err
end

local function runHandler(fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		warn("[PetAilmentHandler] Error:", err)
	end
end

local function findFurnitureSlotInTree(node, className)
	for _, child in ipairs(node:GetChildren()) do
		if child.Name == className then
			local parts = string.split(child.Parent.Name, "/")
			return parts[#parts]
		end
		if child:IsA("Folder") or child:IsA("Model") then
			local found = findFurnitureSlotInTree(child, className)
			if found then
				return found
			end
		end
	end
	return nil
end

local function findInteriorFurnitureId(className)
	local houseInteriors = Workspace:FindFirstChild("HouseInteriors")
	local furniture = houseInteriors and houseInteriors:FindFirstChild("furniture")
	if not furniture then
		return nil
	end
	local ok, found = pcall(findFurnitureSlotInTree, furniture, className)
	if not ok then
		return nil
	end
	return found
end

local function findOwnedFurnitureKey(furnitureId)
	local data = ClientData.get_data()
	local me = data and data[LocalPlayer.Name]
	if not me or not me.house_interior or not me.house_interior.furniture then
		return nil
	end
	for key, item in pairs(me.house_interior.furniture) do
		if item.id == furnitureId then
			return key
		end
	end
	return nil
end

local function tryFindOwnedFurnitureKey(furnitureId)
	local ok, result = pcall(findOwnedFurnitureKey, furnitureId)
	if ok and result then
		return result
	end
	return nil
end

local function findFurnitureUniqueAttribute(className)
	local houseInteriors = Workspace:FindFirstChild("HouseInteriors")
	local furniture = houseInteriors and houseInteriors:FindFirstChild("furniture")
	if not furniture then
		return nil
	end
	for _, folder in pairs(furniture:GetChildren()) do
		if folder:IsA("Folder") then
			for _, model in pairs(folder:GetChildren()) do
				if model:IsA("Model") and model.Name == className then
					return model:GetAttribute("furniture_unique")
				end
			end
		end
	end
	return nil
end

local function findDivingBoardId()
	return findFurnitureUniqueAttribute("WeatherAilments2026DivingBoards")
end

local function refreshWeatherFurnitureIds()
	pcall(function()
		local g = getgenv()
		g.DivingBoardID = findDivingBoardId()
		g.RainPuddleID = tryFindOwnedFurnitureKey("weather_ailments_2026_rain_puddle")
		g.LeafPile1ID = tryFindOwnedFurnitureKey("weather_ailments_2026_leaf_pile_1")
		g.LeafPile2ID = tryFindOwnedFurnitureKey("weather_ailments_2026_leaf_pile_2")
		g.SnowmanID = tryFindOwnedFurnitureKey("weather_ailments_2026_snowman")
	end)
end

local function getMoney()
	local ok, money = pcall(function()
		return ClientData.get_data()[LocalPlayer.Name].money
	end)
	if ok and money then
		return money
	end
	return nil
end

local function buyFurniturePiece(remote, cframe, furnitureId, settingName, className)
	remote:InvokeServer({{properties = {cframe = cframe}, kind = furnitureId}})
	task.wait(2)
	local g = getgenv()
	g[settingName] = tryFindOwnedFurnitureKey(furnitureId) or findInteriorFurnitureId(className)
	print("[FurnitureID] After buy " .. furnitureId .. ": " .. tostring(g[settingName]))
end

local function ensureFurniture(settingName, furnitureId, className, price, cframe, remote, money)
	local g = getgenv()
	if g[settingName] then
		return
	end
	g[settingName] = tryFindOwnedFurnitureKey(furnitureId) or findInteriorFurnitureId(className)
	if g[settingName] then
		print("[FurnitureID] Found existing " .. furnitureId .. ": " .. tostring(g[settingName]))
		return
	end
	if remote and money >= price then
		runLogged(buyFurniturePiece, remote, cframe, furnitureId, settingName, className)
	end
end

local function buyCareFurniture()
	local buyFurnitures = API:FindFirstChild("HousingAPI/BuyFurnitures")
	local money = getMoney() or 0
	ensureFurniture("FoodID", "pet_food_bowl", "PetFoodBowl", 80,
		CFrame.new(30.5, 0, -20) * CFrame.Angles(0, -1.57, 0), buyFurnitures, money)
	ensureFurniture("WaterID", "pet_water_bowl", "PetWaterBowl", 80,
		CFrame.new(30.5, 0, -25) * CFrame.Angles(0, -1.57, 0), buyFurnitures, money)
	ensureFurniture("BedID", "basiccrib", "BasicCrib", 5,
		CFrame.new(33.5, 0, -30) * CFrame.Angles(0, -1.57, 0), buyFurnitures, money)
	ensureFurniture("ShowerID", "stylishshower", "StylishShower", 13,
		CFrame.new(34.5, 0, -8.5) * CFrame.Angles(0, 1.57, 0), buyFurnitures, money)
	ensureFurniture("ToiletID", "toilet", "Toilet", 9,
		CFrame.new(30.5, 0, -20) * CFrame.Angles(0, -1.57, 0), buyFurnitures, money)
	ensureFurniture("PianoID", "piano", "Piano", 100,
		CFrame.new(7.5, 7.5, -5.5) * CFrame.Angles(-1.57, 0, 0), buyFurnitures, money)
end

local function tryBuyCareFurniture()
	runLogged(buyCareFurniture)
end

local function feetDrop(character, hrp, humanoid)
	if humanoid and hrp then
		return humanoid.HipHeight + hrp.Size.Y * 0.5
	end
	return 3
end

local function floorTopY(hrp, humanoid)
	return hrp.Position.Y - feetDrop(hrp.Parent, hrp, humanoid) - 0.2
end

local function sinkPlatformBelowFeet(part, hrp, humanoid)
	if not part or not part:IsA("BasePart") or not hrp then
		return nil
	end
	local top = floorTopY(hrp, humanoid)
	local thickness = 1
	part.Size = Vector3.new(part.Size.X, thickness, part.Size.Z)
	part.CFrame = CFrame.new(part.Position.X, top - thickness / 2, part.Position.Z)
	part.CanCollide = true
	return top
end

local function lowerFloorsUnder(hrp, humanoid)
	local top = floorTopY(hrp, humanoid)
	for _, child in pairs(Workspace:GetChildren()) do
		if child:IsA("BasePart") and (child.Name == "CustomPlatform" or child.Name == "AutoFarmPlatform") then
			local halfX, halfZ = child.Size.X / 2, child.Size.Z / 2
			local overX = math.abs(child.Position.X - hrp.Position.X) <= halfX
			local overZ = math.abs(child.Position.Z - hrp.Position.Z) <= halfZ
			local surface = child.Position.Y + child.Size.Y / 2
			if overX and overZ and surface > top - 1 then
				sinkPlatformBelowFeet(child, hrp, humanoid)
			end
		end
	end
	return top
end

local function standYFor(hrp, humanoid, topY)
	return topY + feetDrop(hrp.Parent, hrp, humanoid) + 0.15
end

local function liftPartOntoFloor(part, standY)
	if not part then
		return
	end
	if part.Position.Y < standY - 0.05 then
		part.CFrame = CFrame.new(part.Position.X, standY, part.Position.Z)
		part.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
		part.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
	end
end

local function liftCharacterOntoFloor(hrp, humanoid, topY)
	liftPartOntoFloor(hrp, standYFor(hrp, humanoid, topY))
end

local function liftPetOntoFloor(topY)
	local petChar = getEquippedPetCharacter()
	if not petChar then
		return
	end
	local petHrp = petChar:FindFirstChild("HumanoidRootPart")
	liftPartOntoFloor(petHrp, topY + 2.5)
end

local function ensureGroundPlatform()
	local character = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
	local hrp = character:WaitForChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	lowerFloorsUnder(hrp, humanoid)
	local count = 0
	for _, child in pairs(Workspace:GetChildren()) do
		if child.Name == "CustomPlatform" then
			count += 1
		end
	end
	if count >= 5 then
		return
	end
	local thickness = 1
	local top = floorTopY(hrp, humanoid)
	local platform = Instance.new("Part")
	platform.Name = "CustomPlatform"
	platform.Size = Vector3.new(2000, thickness, 2000)
	platform.Anchored = true
	platform.CanCollide = true
	platform.CFrame = CFrame.new(hrp.Position.X, top - thickness / 2, hrp.Position.Z)
	platform.BrickColor = BrickColor.new("Bright yellow")
	platform.Parent = Workspace
	getgenv().AilmentPlatform = platform
end

local function clearGroundPlatforms()
	local g = getgenv()
	local held = g.AilmentPlatform
	for _, child in ipairs(Workspace:GetChildren()) do
		if child.Name == "CustomPlatform" then
			child:Destroy()
		end
	end
	if held and (not held.Parent or held.Name == "CustomPlatform") then
		g.AilmentPlatform = nil
	end
end

local function getOrCreateLocalPlatform()
	local g = getgenv()
	if g.AilmentPlatform and g.AilmentPlatform.Parent then
		return g.AilmentPlatform
	end
	local character = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
	local hrp = character:WaitForChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local thickness = 1
	local top = floorTopY(hrp, humanoid)
	local platform = Instance.new("Part")
	platform.Name = "AutoFarmPlatform"
	platform.Size = Vector3.new(2000, thickness, 2000)
	platform.Transparency = 1
	platform.CanCollide = true
	platform.Anchored = true
	platform.CFrame = CFrame.new(hrp.Position.X, top - thickness / 2, hrp.Position.Z)
	platform.Parent = Workspace
	g.AilmentPlatform = platform
	return platform
end

local function createHighPlatform()
	local platform = Instance.new("Part")
	platform.Name = "AutoFarmPlatform"
	platform.Size = Vector3.new(1000, 10, 1000)
	platform.Transparency = 1
	platform.Anchored = true
	platform.CanCollide = true
	platform.Position = HIGH_PLATFORM
	platform.Parent = Workspace
	getgenv().AilmentPlatform = platform
	return platform
end

local function getAilmentPlatform()
	local g = getgenv()
	if g.AilmentPlatform and g.AilmentPlatform.Parent then
		return g.AilmentPlatform
	end
	runLogged(createHighPlatform)
	return g.AilmentPlatform
end

local function standOnPlatform()
	local character = LocalPlayer.Character
	if not character then return end
	local platform = getgenv().AilmentPlatform
	if not platform then return end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	hrp.CFrame = platform.CFrame + Vector3.new(0, 3, 0)
end

local function tryStandOnPlatform()
	runLogged(standOnPlatform)
end

local function ensureCatchFloor()
	if Workspace:FindFirstChild("yo") then
		return
	end
	local floor = Instance.new("Part")
	floor.Name = "yo"
	floor.CFrame = CFrame.new(0, -30, 0)
	floor.Anchored = true
	floor.Transparency = 1
	floor.CanCollide = true
	floor.Size = Vector3.new(6942069420, 100, 6942069420)
	floor.Parent = Workspace
end

local function chooseParentsTeam()
	API:WaitForChild("TeamAPI/ChooseTeam"):InvokeServer("Parents", {
		dont_send_back_home = true,
		dont_respawn = true,
		source_for_logging = "AutoPlatformBuy",
	})
end

local function requestSpawn()
	API:WaitForChild("TeamAPI/Spawn"):InvokeServer()
end

local function respawnOnTeam()
	runLogged(chooseParentsTeam)
	task.wait(2)
	getgenv().IsRespawning = true
	runLogged(requestSpawn)
	task.wait(9)
	getgenv().IsRespawning = false
end

local function getCurrentMapType()
	local ok, mapType = pcall(function()
		local modules = ReplicatedStorage:WaitForChild("new"):WaitForChild("modules")
		local liveOps = modules:WaitForChild("InteriorHelpers"):WaitForChild("LiveOpsMapSwap")
		return require(liveOps:WaitForChild("SwappableInteriors")).get_current_map_type()
	end)
	if ok and mapType then
		return mapType
	end
	return nil
end

local function useFurnitureUntilClear(furnId, seat, ailment, timeout)
	local remote = API:FindFirstChild("HousingAPI/ActivateFurniture")
	local character = LocalPlayer.Character
	if not remote or not character or not furnId then
		warn("[Task: " .. tostring(ailment) .. "] ABORT — missing remote/character/furnID")
		return
	end

	local wrapper = nil
	for attempt = 1, 3 do
		wrapper = waitForPetWrapper(8)
		if wrapper then
			break
		end
		warn(string.format("[Task: %s] Pet wrapper not ready (attempt %d/3) — re-equipping", tostring(ailment), attempt))
		tryEquipSelectedPet()
		task.wait(3)
	end
	if not wrapper then
		warn("[Task: " .. tostring(ailment) .. "] FAILED — pet wrapper never became ready after 3 attempts")
		return
	end

	local hrp = character:FindFirstChild("HumanoidRootPart")
	local pos = (hrp and hrp.Position) or character.Head.Position
	local limit = timeout or 45

	print(string.format("[Task: %s] Starting — firing ActivateFurniture", tostring(ailment)))
	remote:InvokeServer(LocalPlayer, furnId, seat, {cframe = CFrame.new(pos)}, wrapper[1].char)

	local elapsed = 0
	local lastProgress = getAilmentProgress(ailment) or 0
	local stuck = 0
	while isAilmentActive(ailment) do
		if elapsed >= limit then
			break
		end
		task.wait(1)
		elapsed += 1
		local progress = getAilmentProgress(ailment) or 0
		print(string.format("[Task: %s] Progress: %.0f%% (%ds)", tostring(ailment), progress * 100, elapsed))
		if math.abs(progress - lastProgress) >= 0.01 then
			stuck = 0
			lastProgress = progress
		else
			stuck += 1
		end
		if stuck >= 8 then
			warn(string.format("[Task: %s] STUCK at %.0f%% — retrying ActivateFurniture", tostring(ailment), progress * 100))
			tryEquipSelectedPet()
			task.wait(1)
			local retryWrapper = waitForPetWrapper(5)
			if retryWrapper then
				pcall(function()
					local ch = LocalPlayer.Character
					local chHrp = ch and ch:FindFirstChild("HumanoidRootPart")
					local retryPos = (chHrp and chHrp.Position) or pos
					remote:InvokeServer(LocalPlayer, furnId, seat, {cframe = CFrame.new(retryPos)}, retryWrapper[1].char)
				end)
			end
			stuck = 0
		end
	end
	if isAilmentActive(ailment) then
		warn(string.format("[Task: %s] Timed out at %.0f%% after %ds", tostring(ailment), (getAilmentProgress(ailment) or 0) * 100, elapsed))
	else
		print(string.format("[Task: %s] Complete!", tostring(ailment)))
	end
end

local function finishTask(ailment, goHome)
	local g = getgenv()
	removeFirst(g.PetAilmentsArray, ailment)
	refreshAilments()
	g.taskName = "none"
	tryEquipSelectedPet()
	if goHome then
		teleportHome()
	end
	clearGroundPlatforms()
end

local function handleBored()
	local g = getgenv()
	g.taskName = "Bored"
	if not table.find(g.PetAilmentsArray, "bored") then
		return
	end
	if not g.PianoID then
		return
	end
	pcall(useFurnitureUntilClear, g.PianoID, "Seat1", "bored", 30)
	finishTask("bored", true)
end

local function useWeatherFurniture(ailment, furnId, uses, cooldown)
	local g = getgenv()
	g.taskName = ailment
	if not table.find(g.PetAilmentsArray, ailment) or not furnId then
		g.taskName = "none"
		return
	end
	print(string.format("[Weather: %s] Starting (%d uses, %ds cooldown)", ailment, uses, cooldown))
	local remote = API:FindFirstChild("HousingAPI/ActivateFurniture")
	if not remote then
		warn("[Weather: " .. ailment .. "] No ActivateFurniture remote")
		g.taskName = "none"
		return
	end
	local wrapper = waitForPetWrapper(8)
	if not wrapper then
		warn("[Weather: " .. ailment .. "] No pet wrapper")
		g.taskName = "none"
		return
	end

	local character = LocalPlayer.Character
	local hrp = character and character:FindFirstChild("HumanoidRootPart")
	local pos = (hrp and hrp.Position) or HOME

	for i = 1, uses do
		if not isAilmentActive(ailment) then
			break
		end
		pcall(function()
			remote:InvokeServer(LocalPlayer, furnId, "UseBlock", {cframe = CFrame.new(pos)}, wrapper[1].char)
		end)
		print(string.format("[Weather: %s] Use %d/%d fired", ailment, i, uses))
		if i < uses then
			task.wait(cooldown + 1)
		end
	end

	waitUntilCleared(ailment, 30)
	if isAilmentActive(ailment) then
		warn(string.format("[Weather: %s] Timed out", ailment))
	else
		print(string.format("[Weather: %s] Complete!", ailment))
	end
	finishTask(ailment, true)
end

local function handleLeafPile()
	local g = getgenv()
	useWeatherFurniture("leaf_pile", g.LeafPile1ID or g.LeafPile2ID, 2, 11)
end

local function handleSnowman()
	useWeatherFurniture("snowman", getgenv().SnowmanID, 8, 2)
end

local function playInRainPuddle(petChar)
	local mapType = getCurrentMapType()
	local setLocation = API:FindFirstChild("LocationAPI/SetLocation")
	if setLocation then
		setLocation:FireServer("MainMap", LocalPlayer, mapType)
	end
	task.wait(0.5)
	teleportTo(-334, 35, -1710)
	task.wait(0.2)
	ensureGroundPlatform()
	task.wait(2)
	pcall(function()
		local character = LocalPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local hrp = character and character:FindFirstChild("HumanoidRootPart")
		if not humanoid or not hrp then
			return
		end
		local target = Vector3.new(-335, hrp.Position.Y, -1700)
		local reached = false
		local conn = humanoid.MoveToFinished:Connect(function()
			reached = true
		end)
		humanoid:MoveTo(target)
		local waited = 0
		while not reached and waited < 5 do
			task.wait(0.1)
			waited += 0.1
		end
		conn:Disconnect()
	end)
	task.wait(0.5)
	pcall(function()
		API["PetAPI/ReplicateActiveReactions"]:FireServer(petChar, {RainPuddleAilmentReaction = true})
	end)
	waitUntilCleared("rain_puddle", 30)
	pcall(function()
		API["PetAPI/ReplicateActiveReactions"]:FireServer(petChar, {RainPuddleAilmentReaction = false})
	end)
	if isAilmentActive("rain_puddle") then
		warn("[RainPuddle] Timed out")
	else
		print("[RainPuddle] Complete!")
	end
	if setLocation then
		setLocation:FireServer("MainMap", LocalPlayer, mapType)
	end
end

local function handleRainPuddle()
	local g = getgenv()
	g.taskName = "rain_puddle"
	if not table.find(g.PetAilmentsArray, "rain_puddle") then
		g.taskName = "none"
		return
	end
	local petChar = getEquippedPetCharacter()
	if not petChar then
		warn("[RainPuddle] No pet equipped")
		g.taskName = "none"
		return
	end
	local ok, err = pcall(playInRainPuddle, petChar)
	if not ok then
		warn("[RainPuddle] Error:", err)
	end
	finishTask("rain_puddle", true)
end

local function petUntilProgress(ailment, taskLabel, progressRemote)
	local g = getgenv()
	g.taskName = taskLabel
	if not table.find(g.PetAilmentsArray, ailment) then
		g.taskName = "none"
		return
	end
	local petChar = getEquippedPetCharacter()
	if not petChar then
		g.taskName = "none"
		return
	end
	local petUnique = nil
	pcall(function()
		petUnique = ClientData.get("pet_char_wrappers")[1].pet_unique
	end)
	if not petUnique then
		g.taskName = "none"
		return
	end
	pcall(function()
		API["AdoptAPI/FocusPet"]:FireServer(petChar)
	end)
	task.wait(1)
	pcall(function()
		API["PetAPI/ReplicateActivePerformances"]:FireServer(petChar, {FocusPet = true, Petting = true})
	end)
	task.wait(1)
	pcall(function()
		API["PetAPI/PetPetted"]:FireServer(petUnique, LocalPlayer)
	end)
	task.wait(0.3)
	pcall(function()
		API:WaitForChild(progressRemote):FireServer(petUnique)
	end)
	task.wait(0.5)
	pcall(function()
		API["PetAPI/ReplicateActivePerformances"]:FireServer(petChar, {FocusPet = false, Petting = false})
	end)
	tryHoldAndEjectPet()
	finishTask(ailment, true)
end

local function handlePetMe()
	petUntilProgress("pet_me", "PetMe", "AilmentsAPI/ProgressPetMeAilment")
end

local function handleClean()
	petUntilProgress("dirty", "Dirty", "AilmentsAPI/ProgressDirtyAilment")
end

local function handleWalk()
	local g = getgenv()
	g.taskName = "Walk"
	local character = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
	local hrp = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local tries = 0
	while not (hrp and humanoid) and tries < 40 do
		character = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
		hrp = character:FindFirstChild("HumanoidRootPart")
		humanoid = character:FindFirstChildOfClass("Humanoid")
		tries += 1
		task.wait(0.15)
	end
	if not hrp or not humanoid then
		return
	end
	local floorTop = lowerFloorsUnder(hrp, humanoid)
	liftCharacterOntoFloor(hrp, humanoid, floorTop)
	liftPetOntoFloor(floorTop)
	local started = os.clock()
	while os.clock() - started < 60 and isAilmentActive("walk") do
		if not hrp.Parent or not humanoid.Parent then
			character = LocalPlayer.Character
			hrp = character and character:FindFirstChild("HumanoidRootPart")
			humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if not hrp or not humanoid then
				break
			end
		end
		liftCharacterOntoFloor(hrp, humanoid, floorTop)
		liftPetOntoFloor(floorTop)
		randomMoveStep(humanoid, hrp, 2)
		liftCharacterOntoFloor(hrp, humanoid, floorTop)
		liftPetOntoFloor(floorTop)
		task.wait(0.05)
	end
	humanoid:MoveTo(hrp.Position)
	removeFirst(g.PetAilmentsArray, "walk")
	g.taskName = "none"
	tryEquipSelectedPet()
	teleportHome()
end

local function findEquippedStroller(character)
	for _, child in pairs(character:GetChildren()) do
		if child:IsA("Tool") then
			local modelHandle = child:FindFirstChild("ModelHandle")
			if modelHandle and modelHandle:FindFirstChild("TouchToSits") then
				return child
			end
		end
	end
	return nil
end

local function seatPetInStroller(character)
	local tool = findEquippedStroller(character)
	if not tool then
		return false
	end
	local touchToSits = tool.ModelHandle:FindFirstChild("TouchToSits")
	if not touchToSits then
		return false
	end
	local petChar = getEquippedPetCharacter()
	if not petChar then
		return false
	end
	local useStroller = API:FindFirstChild("AdoptAPI/UseStroller")
	if not useStroller then
		return false
	end
	for _, child in pairs(touchToSits:GetChildren()) do
		local seat = child:FindFirstChild("SitPos") or child
		if not seat:FindFirstChild("SeatWeld") then
			pcall(function()
				useStroller:InvokeServer(LocalPlayer, petChar, child)
			end)
			return true
		end
	end
	return false
end

local function handleRide()
	local g = getgenv()
	g.taskName = "Ride"
	task.wait(1)
	local strollerUnique = findDefaultStrollerUnique()
	if not strollerUnique then
		warn("[Ride] No default stroller found in inventory")
		removeFirst(g.PetAilmentsArray, "ride")
		g.taskName = "none"
		return
	end

	equipTool(strollerUnique)
	task.wait(1.5)

	local character = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
	local hrp = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or not hrp then
		pcall(unequipTool, strollerUnique)
		removeFirst(g.PetAilmentsArray, "ride")
		g.taskName = "none"
		return
	end

	local seated = false
	for _ = 1, 6 do
		if seatPetInStroller(character) then
			seated = true
			break
		end
		task.wait(0.5)
	end
	if not seated then
		warn("[Ride] Could not seat pet in stroller after 6 attempts")
	end

	local started = os.clock()
	local lastSeatTry = started
	while os.clock() - started < 60 do
		if os.clock() - lastSeatTry >= 15 then
			seatPetInStroller(character)
			lastSeatTry = os.clock()
		end
		randomMoveStep(humanoid, hrp, 2)
		if not isAilmentActive("ride") then
			break
		end
		task.wait(0.05)
	end

	humanoid:MoveTo(hrp.Position)
	pcall(unequipTool, strollerUnique)
	humanoid.WalkSpeed = 16
	removeFirst(g.PetAilmentsArray, "ride")
	g.taskName = "none"
	tryEquipSelectedPet()
	teleportHome()
end

local function handleDivingBoard()
	local g = getgenv()
	g.taskName = "diving_board"
	if not table.find(g.PetAilmentsArray, "diving_board") then
		g.taskName = "none"
		return
	end
	local petChar = nil
	pcall(function()
		petChar = ClientData.get("pet_char_wrappers")[1].char
	end)
	if not petChar then
		warn("[DivingBoard] No pet equipped")
		g.taskName = "none"
		return
	end
	if not g.DivingBoardID then
		g.DivingBoardID = findDivingBoardId()
	end
	if not g.DivingBoardID then
		warn("[DivingBoard] Could not find diving board furniture_unique in workspace")
		g.taskName = "none"
		return
	end
	print("[DivingBoard] furnID:", g.DivingBoardID)

	teleportTo(-631, 70, -1294)
	task.wait(0.5)
	ensureGroundPlatform()
	task.wait(1)
	for i = 1, 2 do
		if not isAilmentActive("diving_board") then
			break
		end
		local character = LocalPlayer.Character
		pcall(function()
			API:WaitForChild("HousingAPI/ActivateInteriorFurniture"):InvokeServer(g.DivingBoardID, "UseBlock", nil, character)
		end)
		if i < 2 then
			task.wait(7)
		end
	end

	waitUntilCleared("diving_board", 30)
	if isAilmentActive("diving_board") then
		warn("[DivingBoard] Timed out")
	else
		print("[DivingBoard] Complete!")
	end
	finishTask("diving_board", true)
end

local function returnHome()
	local setLocation = API:FindFirstChild("LocationAPI/SetLocation")
	if setLocation then
		local mapType = getCurrentMapType()
		if mapType then
			setLocation:FireServer("MainMap", LocalPlayer, mapType)
		else
			setLocation:FireServer("MainMap")
		end
	end
	task.wait(0.3)
	teleportHome()
	task.wait(0.3)
	clearGroundPlatforms()
end

local function runLocationTask(taskName, location, pos, maxSeconds)
	local g = getgenv()
	g.taskName = taskName
	local setLocation = API:FindFirstChild("LocationAPI/SetLocation")
	if setLocation then
		setLocation:FireServer(location)
	end
	if pos then
		task.wait(0.3)
		teleportTo(pos.X, pos.Y, pos.Z)
		task.wait(0.3)
		getOrCreateLocalPlatform()
	end
	waitUntilCleared(taskName, maxSeconds)
	returnHome()
	finishTask(taskName, false)
end

local function handleSchool()
	runLocationTask("school", "School", nil, 60)
end

local function startConcurrentMove()
	local g = getgenv()
	local arr = g.PetAilmentsArray
	local walking = table.find(arr, "walk") ~= nil
	local riding = table.find(arr, "ride") ~= nil
	if not walking and not riding then
		return nil
	end
	local strollerUnique = nil
	if riding then
		strollerUnique = findDefaultStrollerUnique()
		if strollerUnique then
			pcall(equipTool, strollerUnique)
		end
	end

	local moving = true
	task.spawn(function()
		local character = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
		local hrp = character:FindFirstChild("HumanoidRootPart")
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		while moving do
			if not hrp or not humanoid then
				return
			end
			randomMoveStep(humanoid, hrp, 2, function()
				return moving
			end)
			task.wait(0.05)
		end
	end)

	print(string.format("[ConcurrentMove] Starting %s alongside main task", riding and "Ride" or "Walk"))

	return function()
		moving = false
		if riding and strollerUnique then
			pcall(unequipTool, strollerUnique)
			removeFirst(g.PetAilmentsArray, "ride")
		end
		if walking then
			removeFirst(g.PetAilmentsArray, "walk")
		end
	end
end

local function runMapOuting(position, ailment)
	local mapType = getCurrentMapType()
	local setLocation = API:FindFirstChild("LocationAPI/SetLocation")
	if setLocation then
		setLocation:FireServer("MainMap", LocalPlayer, mapType)
	end
	task.wait(0.5)
	teleportTo(position.X, position.Y, position.Z)
	task.wait(0.3)
	ensureGroundPlatform()
	tryHoldAndEjectPet()
	local cleanup = startConcurrentMove()
	waitUntilCleared(ailment, 90)
	if cleanup then
		cleanup()
	end
	if setLocation then
		setLocation:FireServer("MainMap", LocalPlayer, mapType)
	end
	task.wait(0.3)
	teleportHome()
	task.wait(0.3)
	clearGroundPlatforms()
end

local function handleCamping()
	local g = getgenv()
	g.taskName = "Camping"
	local ok, err = pcall(runMapOuting, Vector3.new(-20.9, 70, -1056.7), "camping")
	if not ok then
		warn("[Camping] Error:", err)
	end
	removeFirst(g.PetAilmentsArray, "camping")
	g.taskName = "none"
	tryEquipSelectedPet()
end

local function handleBeachParty()
	local g = getgenv()
	g.taskName = "BeachParty"
	local ok, err = pcall(runMapOuting, Vector3.new(-551, 70, -1485), "beach_party")
	if not ok then
		warn("[BeachParty] Error:", err)
	end
	removeFirst(g.PetAilmentsArray, "beach_party")
	g.taskName = "none"
	tryEquipSelectedPet()
end

local function handlePlay()
	local g = getgenv()
	g.taskName = "Play"
	local inventory = ClientData.get("inventory")
	local toyUnique = nil
	if inventory and inventory.toys then
		for _, toy in pairs(inventory.toys) do
			if toy.id == "squeaky_bone_default" then
				toyUnique = toy.unique
				break
			end
		end
	end
	if toyUnique then
		for _ = 1, 3 do
			if not isAilmentActive("play") then
				break
			end
			API:WaitForChild("PetObjectAPI/CreatePetObject"):InvokeServer("__Enum_PetObjectCreatorType_1", {
				reaction_name = "ThrowToyReaction",
				unique_id = toyUnique,
			})
			task.wait(4)
		end
	end
	waitUntilCleared("play", 10)

	if inventory and inventory.toys then
		for _, toy in pairs(inventory.toys) do
			local unequip = API:FindFirstChild("ToolAPI/Unequip")
			if unequip then
				unequip:InvokeServer(toy.unique)
			end
		end
	end
	task.wait(3)

	local strollerUnique = findDefaultStrollerUnique()
	if strollerUnique then
		local equip = API:FindFirstChild("ToolAPI/Equip")
		local unequip = API:FindFirstChild("ToolAPI/Unequip")
		if equip then
			equip:InvokeServer(strollerUnique, {use_sound_delay = true, equip_as_last = false})
		end
		task.wait(4)
		if unequip then
			unequip:InvokeServer(strollerUnique)
		end
	end

	local wrappers = ClientData.get("pet_char_wrappers")
	if wrappers and wrappers[1] and wrappers[1].pet_unique then
		API:WaitForChild("AdoptAPI/EjectBaby"):FireServer(wrappers[1].pet_unique)
	end

	removeFirst(g.PetAilmentsArray, "play")
	g.taskName = "none"
	tryEquipSelectedPet()
	teleportHome()
end

local function feedAndDrink(equipFirst)
	local g = getgenv()
	if equipFirst then
		tryEquipSelectedPet()
	end
	task.wait(1)
	g.fsys = ClientData

	if table.find(g.PetAilmentsArray, "hungry") then
		g.taskName = "Hungry"
		local remote = API:FindFirstChild("HousingAPI/ActivateFurniture")
		local character = LocalPlayer.Character
		if g.FoodID and remote and character then
			local wrappers = ClientData.get("pet_char_wrappers")
			if wrappers and wrappers[1] then
				remote:InvokeServer(LocalPlayer, g.FoodID, "UseBlock", {
					cframe = CFrame.new(character.Head.Position + Vector3.new(0, 0.5, 0)),
				}, wrappers[1].char)
				waitUntilCleared("hungry", 60)
				local eject = API:FindFirstChild("AdoptAPI/EjectBaby")
				if eject and wrappers[1].pet_unique then
					eject:FireServer(wrappers[1].pet_unique)
				end
			end
		end
		removeFirst(g.PetAilmentsArray, "hungry")
		refreshAilments()
		g.taskName = "none"
		tryEquipSelectedPet()
	end

	if not table.find(g.PetAilmentsArray, "thirsty") then
		return
	end
	g.taskName = "Thirsty"
	local remote = API:FindFirstChild("HousingAPI/ActivateFurniture")
	local character = LocalPlayer.Character
	if g.WaterID and remote and character then
		local wrappers = ClientData.get("pet_char_wrappers")
		if wrappers and wrappers[1] then
			remote:InvokeServer(LocalPlayer, g.WaterID, "UseBlock", {
				cframe = CFrame.new(character.Head.Position + Vector3.new(0, 0.5, 0)),
			}, wrappers[1].char)
			waitUntilCleared("thirsty", 60)
			local eject = API:FindFirstChild("AdoptAPI/EjectBaby")
			if eject and wrappers[1].pet_unique then
				eject:FireServer(wrappers[1].pet_unique)
			end
		end
	end
	removeFirst(g.PetAilmentsArray, "thirsty")
	refreshAilments()
	g.taskName = "none"
	tryEquipSelectedPet()
end

local function tryFeedAndDrink(equipFirst)
	for _ = 1, 3 do
		if pcall(feedAndDrink, equipFirst) then
			return
		end
		task.wait(1)
	end
end

local function useFurnitureAilment(ailment, idSetting, seat, label)
	local g = getgenv()
	g.taskName = label
	g.fsys = ClientData
	if not table.find(g.PetAilmentsArray, ailment) or not g[idSetting] then
		return
	end
	local remote = API:FindFirstChild("HousingAPI/ActivateFurniture")
	local character = LocalPlayer.Character
	if remote and character then
		local wrappers = ClientData.get("pet_char_wrappers")
		if wrappers and wrappers[1] and wrappers[1].char then
			remote:InvokeServer(LocalPlayer, g[idSetting], seat, {
				cframe = CFrame.new(character.Head.Position + Vector3.new(0, 0.5, 0)),
			}, wrappers[1].char)
			waitUntilCleared(ailment, 60)
			local eject = API:FindFirstChild("AdoptAPI/EjectBaby")
			if eject and wrappers[1].pet_unique then
				eject:FireServer(wrappers[1].pet_unique)
			end
		else
			print("ABORT: No valid pet character for " .. label .. ", aborting to avoid player sitting.")
			return
		end
	end
	finishTask(ailment, true)
end

local function handleSleep()
	useFurnitureAilment("sleepy", "BedID", "UseBlock", "Sleepy")
end

local function handleToilet()
	useFurnitureAilment("toilet", "ToiletID", "Seat1", "Toilet")
end

local function runLocationWithMove(location, ailment, taskName)
	local g = getgenv()
	g.taskName = taskName
	local setLocation = API:FindFirstChild("LocationAPI/SetLocation")
	if setLocation then
		setLocation:FireServer(location)
	end
	local cleanup = startConcurrentMove()
	waitUntilCleared(ailment, 60)
	if cleanup then
		pcall(cleanup)
	end
	returnHome()
	finishTask(ailment, false)
end

local function handlePizzaParty()
	runLocationWithMove("PizzaShop", "pizza_party", "pizza_party")
end

local function handleSalon()
	runLocationWithMove("Salon", "salon", "salon")
end

local function handleCatCafe()
	runLocationWithMove("CatCafe", "cat_cafe", "cat_cafe")
end

local function handleSick()
	local g = getgenv()
	g.taskName = "Sick"
	if not table.find(g.PetAilmentsArray, "sick") then
		g.taskName = "none"
		return
	end
	local petChar, petUnique = nil, nil
	pcall(function()
		local wrappers = ClientData.get("pet_char_wrappers")
		if wrappers and wrappers[1] then
			petChar = wrappers[1].char
			petUnique = wrappers[1].pet_unique
		end
	end)
	if not petChar or not petUnique then
		warn("[Sick] No pet equipped")
		g.taskName = "none"
		return
	end

	print("[Sick] Buying healing apple...")
	pcall(function()
		API:WaitForChild("ShopAPI/BuyItem"):InvokeServer("food", "healing_apple", {buy_count = 1})
	end)
	task.wait(1)

	local appleUnique = nil
	pcall(function()
		local data = ClientData.get_data()
		local me = data and data[LocalPlayer.Name]
		local food = me and me.inventory and me.inventory.food
		if food then
			for key, item in pairs(food) do
				if item.id == "healing_apple" then
					appleUnique = key
					break
				end
			end
		end
	end)
	if not appleUnique then
		warn("[Sick] healing_apple not found in inventory after buy")
		g.taskName = "none"
		return
	end

	print("[Sick] Apple unique:", appleUnique, "— feeding to pet...")
	pcall(function()
		API:WaitForChild("PetObjectAPI/CreatePetObject"):InvokeServer("__Enum_PetObjectCreatorType_2", {
			unique_id = appleUnique,
			pet_unique = petUnique,
			spawn_cframe = petChar.HumanoidRootPart.CFrame,
			additional_consume_uniques = {},
		})
	end)
	waitUntilCleared("sick", 30)
	if isAilmentActive("sick") then
		warn("[Sick] Timed out — ailment may not have cleared")
	else
		print("[Sick] Complete!")
	end
	finishTask("sick", true)
end

local function handleMystery()
	local g = getgenv()
	g.taskName = "Mystery"
	task.wait(2)
	local manager = ClientData.get_server(LocalPlayer, "ailments_manager")
	if not manager then
		g.taskName = "none"
		return
	end
	for petKey, petAilments in pairs(manager.ailments or {}) do
		for ailKey, ailment in pairs(petAilments) do
			if ailment.kind == "mystery" and (ailment.progress or 0) < 0.99 then
				if not (ailment.components and ailment.components.mystery) then
					warn("[Mystery] Missing components.mystery for", ailKey)
				else
					local wrapper = findPetWrapper(petKey)
					if not wrapper then
						warn("[Mystery] No char_wrapper for pet", petKey)
					else
						local okAction, action = false, nil
						if MysteryHelper then
							okAction, action = pcall(MysteryHelper.get_action, ailment)
						else
							action = "MysteryHelper not loaded"
						end
						if not okAction then
							warn("[Mystery] MysteryHelper.get_action failed:", action)
						else
							local okSlots, slots = pcall(function()
								return action:_get_ailment_slots(wrapper)
							end)
							if not okSlots then
								warn("[Mystery] _get_ailment_slots failed:", slots)
							else
								local slotKey, slotKind = pickMysterySlot(slots)
								if slotKey then
									print(string.format("[Mystery] Choosing slot %d (%s)", slotKey, slotKind))
									pcall(function()
										API["AilmentsAPI/ChooseMysteryAilment"]:FireServer(petKey, ailKey, slotKey, slotKind)
									end)
									task.wait(0.3)
								else
									warn("[Mystery] No valid slot found")
								end
							end
						end
					end
				end
			end
		end
	end
	removeFirst(g.PetAilmentsArray, "mystery")
	refreshAilments()
	g.taskName = "none"
	tryEquipSelectedPet()
end

local function runSetup()
	runLogged(respawnOnTeam)
	task.wait(6)
	runLogged(getAilmentPlatform)
	task.wait(0.5)
	tryStandOnPlatform()
	if caringForSelectedPet() then
		runLogged(tryEquipSelectedPet)
	end
	tryBuyCareFurniture()
	runLogged(refreshAilments)
	getgenv().SetupComplete = true
end

local currentRun = 0

local function watchStuckPet(runId)
	runSetup()
	local stuck = 0
	local lastXp = nil
	local firstUnique = getClientEquippedPetId()
	if firstUnique then
		lastXp = getPetXp(firstUnique)
	end
	local maxCount = 0
	local cleared = false

	while true do
		if runId ~= currentRun or not getgenv().PetAutomationMasterSwitch then
			return
		end
		task.wait(5)
		local unique = getClientEquippedPetId()
		if unique then
			local xp = getPetXp(unique)
			local arr = getgenv().PetAilmentsArray or {}
			local count = #arr
			if maxCount < count then
				maxCount = count
			end
			if count < maxCount then
				cleared = true
			end
			if xp ~= lastXp then
				stuck = 0
				lastXp = xp
				maxCount = count
				cleared = false
			else
				stuck += 5
			end
			if stuck >= 300 then
				if maxCount >= 3 and not cleared then
					runLogged(respawnOnTeam)
				end
				stuck = 0
				maxCount = count
				cleared = false
				local current = getClientEquippedPetId()
				lastXp = current and getPetXp(current) or nil
			end
		end
	end
end

local AILMENT_TASKS = {
	{ option = "Camping", ailment = "camping", run = handleCamping },
	{ option = "Beach Party", ailment = "beach_party", run = handleBeachParty },
	{ option = "Pizza Party", ailment = "pizza_party", run = handlePizzaParty },
	{ option = "Salon", ailment = "salon", run = handleSalon },
	{ option = "Cat Cafe", ailment = "cat_cafe", run = handleCatCafe },
	{ option = "School", ailment = "school", run = handleSchool },
	{ option = "Play", ailment = "play", run = handlePlay },
	{ option = "Ride", ailment = "ride", run = handleRide },
	{ option = "Feed", ailment = "hungry", run = function() tryFeedAndDrink(true) end },
	{ option = "Drink", ailment = "thirsty", run = function() tryFeedAndDrink(true) end },
	{ option = "Sleep", ailment = "sleepy", run = handleSleep },
	{ option = "Clean", ailment = "dirty", run = handleClean },
	{ option = "Toilet", ailment = "toilet", run = handleToilet },
	{ option = "Bored", ailment = "bored", run = handleBored },
	{ option = "Heal (Sick)", ailment = "sick", run = handleSick },
	{ option = "Mystery", ailment = "mystery", run = handleMystery },
	{ option = "Pet Me", ailment = "pet_me", run = handlePetMe },
	{ option = "Walk", ailment = "walk", run = handleWalk },
	{ option = "Diving Board", ailment = "diving_board", run = handleDivingBoard },
	{ option = "Leaf Pile", ailment = "leaf_pile", run = handleLeafPile },
	{ option = "Rain Puddle", ailment = "rain_puddle", run = handleRainPuddle },
	{ option = "Snowman", ailment = "snowman", run = handleSnowman },
}

local function dispatchAilments(runId)
	while true do
		local g = getgenv()
		if runId ~= currentRun or not g.PetAutomationMasterSwitch then
			break
		end
		if g.SetupComplete then
			break
		end
		task.wait(1)
	end

	local function enabled(option)
		local active = getgenv().activePetAutomations
		return active ~= nil and active[option] ~= nil and active[option] ~= false
	end
	local function has(ailment)
		local arr = getgenv().PetAilmentsArray
		return arr ~= nil and table.find(arr, ailment) ~= nil
	end

	while runId == currentRun and getgenv().PetAutomationMasterSwitch do
		rememberEquippedPet()
		refreshAilments()
		refreshWeatherFurnitureIds()
		for _, task in ipairs(AILMENT_TASKS) do
			if enabled(task.option) and has(task.ailment) then
				runHandler(task.run)
				clearGroundPlatforms()
			end
		end
		task.wait(5)
	end
end

local function keepFarmReady(runId)
	while true do
		if runId ~= currentRun or not getgenv().PetAutomationMasterSwitch then
			return
		end
		local platform = getgenv().AilmentPlatform
		if not (platform and platform.Parent) then
			runLogged(getAilmentPlatform)
		end
		rememberEquippedPet()
		local taskName = getgenv().taskName
		if caringForSelectedPet() and (taskName == nil or taskName == "none") then
			runLogged(tryEquipSelectedPet)
		end
		tryBuyCareFurniture()
		runLogged(refreshAilments)
		task.wait(8)
	end
end

local function runSupervised(label, fn, runId)
	task.spawn(function()
		while runId == currentRun and getgenv().PetAutomationMasterSwitch and LocalPlayer.Parent do
			local ok, err = pcall(fn)
			if not ok then
				warn("[PetCare] " .. label .. " crashed; restarting in 1s:", err)
			end
			if runId ~= currentRun or not getgenv().PetAutomationMasterSwitch or not LocalPlayer.Parent then
				break
			end
			task.wait(1)
		end
	end)
end

local function setAutoFarmEnabled(enabled)
	local g = getgenv()
	enabled = enabled and true or false
	if not enabled then
		clearGroundPlatforms()
		if not g.PetAutomationMasterSwitch then
			g.AutoPlatformBuyAndRefresh = false
			g.PetAilmentHandlerActive = false
			return
		end
		currentRun += 1
		g.PetAutomationMasterSwitch = false
		g.AutoPlatformBuyAndRefresh = false
		g.PetAilmentHandlerActive = false
		return
	end
	if g.PetAutomationMasterSwitch and currentRun > 0 then
		g.AutoPlatformBuyAndRefresh = true
		g.PetAilmentHandlerActive = true
		return
	end
	currentRun += 1
	local runId = currentRun
	g.PetAutomationMasterSwitch = true
	g.AutoPlatformBuyAndRefresh = true
	g.PetAilmentHandlerActive = true
	clearGroundPlatforms()
	ensureCatchFloor()
	g.SetupComplete = false
	runSupervised("setup/watchdog", function() watchStuckPet(runId) end, runId)
	runSupervised("keeper", function() keepFarmReady(runId) end, runId)
	runSupervised("ailment dispatcher", function() dispatchAilments(runId) end, runId)
end

local function watchCharacter(character)
	local hrp = character:WaitForChild("HumanoidRootPart", 10)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not hrp or not humanoid then
		return
	end

	humanoid.Died:Connect(function()
		local pos = (hrp and hrp.Position) or Vector3.new(0, 0, 0)
		local vel = (hrp and hrp.AssemblyLinearVelocity) or Vector3.new(0, 0, 0)
		local taskName = getgenv().taskName or "none"
		warn(string.format(
			"[DEATH LOG] Task='%s' | Pos=(%.1f, %.1f, %.1f) | Vel=(%.1f, %.1f, %.1f) | FallenPartsDestroyHeight=%.1f",
			taskName, pos.X, pos.Y, pos.Z, vel.X, vel.Y, vel.Z, Workspace.FallenPartsDestroyHeight
		))
	end)

	task.spawn(function()
		local excluded = {
			Camping = true,
			BeachParty = true,
			School = true,
			PizzaShop = true,
			Salon = true,
			cat_cafe = true,
			rain_puddle = true,
			diving_board = true,
			leaf_pile = true,
			snowman = true,
		}
		while character.Parent and hrp.Parent do
			task.wait(0.2)
			local taskName = getgenv().taskName or "none"
			if not excluded[taskName] and not getgenv().IsRespawning and hrp.Position.Y < 80 then
				local targetY = 356
				local platform = getgenv().AilmentPlatform
				if platform and platform.Parent then
					targetY = platform.Position.Y + 6
				end
				warn(string.format("[Y-GUARDIAN] Fall at Y=%.1f during task='%s' — snapping back to Y=%.1f", hrp.Position.Y, taskName, targetY))
				hrp.CFrame = CFrame.new(hrp.Position.X, targetY, hrp.Position.Z)
				hrp.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
			end
		end
	end)

	task.spawn(function()
		while character.Parent and humanoid.Parent and humanoid.Health > 0 do
			task.wait(0.5)
			if humanoid.Parent and humanoid.MaxHealth > 0 then
				humanoid.Health = humanoid.MaxHealth
			end
		end
	end)
end

local function onCharacterAdded(character)
	local g = getgenv()
	g.IsRespawning = true
	local hrp = character:WaitForChild("HumanoidRootPart", 10)
	if not hrp then
		g.IsRespawning = false
		return
	end
	task.wait(5)
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, true)
	end)
	g.IsRespawning = false

	ensureCatchFloor()

	if g.AutoPlatformBuyAndRefresh then
		if g.AilmentPlatform and not g.AilmentPlatform.Parent then
			g.AilmentPlatform = nil
		end
		if not g.AilmentPlatform then
			createHighPlatform()
		end
		task.wait(1)
		if hrp and hrp.Parent then
			hrp.CFrame = CFrame.new(0, 356, 0)
		end
	end

	task.wait(1)
	if caringForSelectedPet() then
		tryEquipSelectedPet()
	end
	watchCharacter(character)
end

local function initDefaults()
	local g = getgenv()
	if g.CareForSelectedPet == nil then
		g.CareForSelectedPet = false
	end
	if g.SelectedPetName == "Best" then
		g.SelectedPetName = nil
		g.SelectedPetUniqueId = nil
	end
	if g.PetAilmentsArray == nil then
		g.PetAilmentsArray = {}
	end
	if g.taskName == nil then
		g.taskName = "none"
	end
	if g.petAutomationOptions == nil then
		g.petAutomationOptions = {
			"Feed", "Drink", "Sleep", "Clean", "Toilet", "Bored", "Camping",
			"Beach Party", "School", "Pizza Party", "Salon", "Cat Cafe", "Heal (Sick)",
			"Mystery", "Pet Me", "Walk", "Play", "Ride", "Diving Board",
			"Leaf Pile", "Rain Puddle", "Snowman",
		}
	end
	if type(g.activePetAutomations) ~= "table" then
		g.activePetAutomations = {}
	end
	local hasCatCafe = false
	for _, option in ipairs(g.petAutomationOptions) do
		if option == "Cat Cafe" then
			hasCatCafe = true
			break
		end
	end
	if not hasCatCafe then
		table.insert(g.petAutomationOptions, "Cat Cafe")
	end
	for _, option in ipairs(g.petAutomationOptions) do
		if g.activePetAutomations[option] == nil then
			g.activePetAutomations[option] = true
		end
	end
	if g.DiscordWebhookURL == nil then
		g.DiscordWebhookURL = ""
	end
	if g.AgePotionWebhookEnabled == nil then
		g.AgePotionWebhookEnabled = true
	end
end

initDefaults()


local webhookToggle = nil
local webhookInput = nil
local webhookStatusText = nil
local lastWebhookStatus = nil

local function trimString(value)
	return (tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function isValidWebhookURL(url)
	if type(url) ~= "string" or #url > 512 then
		return false
	end
	local host, path = url:match("^https://([%w%-%.]+)/api/(.+)$")
	if not host then
		return false
	end
	if host ~= "discord.com" and host ~= "discordapp.com"
		and not host:match("^[%w%-]+%.discord%.com$")
		and not host:match("^[%w%-]+%.discordapp%.com$") then
		return false
	end
	if path:match("^webhooks/%d+/[%w_%-%.]+/?$") then
		return true
	end
	-- Versioned path, e.g. /api/v10/webhooks/<id>/<token>.
	return path:match("^v%d+/webhooks/%d+/[%w_%-%.]+/?$") ~= nil
end

-- The saved webhook URL, or nil when empty / not a valid Discord webhook URL.
local function getUsableWebhookURL()
	local g = getgenv()
	local url = trimString(g.DiscordWebhookURL)
	if url == "" or not isValidWebhookURL(url) then
		return nil
	end
	return url
end

local function getHttpRequestFunction()
	if syn and type(syn.request) == "function" then return syn.request end
	if http and type(http.request) == "function" then return http.request end
	if fluxus and type(fluxus.request) == "function" then return fluxus.request end
	if type(http_request) == "function" then return http_request end
	if type(request) == "function" then return request end
	return nil
end

-- POST a JSON payload to a Discord webhook. Returns ok, detail.
local function sendDiscordWebhook(url, payload)
	if not isValidWebhookURL(url) then
		return false, "invalid Discord webhook URL"
	end
	local requestFn = getHttpRequestFunction()
	if not requestFn then
		return false, "executor has no HTTP request function (syn.request/http.request/request/http_request)"
	end
	local okEncode, body = pcall(function()
		return HttpService:JSONEncode(payload)
	end)
	if not okEncode or type(body) ~= "string" then
		return false, "JSON encode failed: " .. tostring(body)
	end
	local okRequest, response = pcall(requestFn, {
		Url = url,
		Method = "POST",
		Headers = { ["Content-Type"] = "application/json" },
		Body = body,
	})
	if not okRequest then
		return false, tostring(response)
	end
	if type(response) == "table" then
		local status = tonumber(response.StatusCode or response.Status or response.status or response.statusCode)
		if status and (status < 200 or status >= 300) then
			local respBody = response.Body or response.body or ""
			if type(respBody) ~= "string" then
				respBody = tostring(respBody)
			end
			if #respBody > 200 then
				respBody = respBody:sub(1, 200) .. "..."
			end
			return false, "HTTP " .. tostring(status) .. (respBody ~= "" and (" " .. respBody) or "")
		end
		return true, status
	end
	return true
end

local function isoNow()
	return os.date("!%Y-%m-%dT%H:%M:%SZ")
end

local function buildPotionWebhookPayload(received, total)
	return {
		username = "Pet Care",
		embeds = {
			{
				title = "Pet Age Potion Received",
				description = string.format("You received **%d** pet age potion%s.", received, received == 1 and "" or "s"),
				color = 10181046, -- purple
				fields = {
					{ name = "Player", value = tostring(LocalPlayer.Name), inline = true },
					{ name = "Received", value = "+" .. tostring(received), inline = true },
					{ name = "Total potions", value = tostring(total), inline = true },
				},
				footer = { text = "Pet Care - Age Potion Watcher" },
				timestamp = isoNow(),
			},
		},
	}
end

local function buildWebhookTestPayload()
	return {
		username = "Pet Care",
		embeds = {
			{
				title = "Pet Care webhook test",
				description = "Webhook is connected. You will get a message here whenever you receive a pet age potion.",
				color = 10181046,
				fields = {
					{ name = "Player", value = tostring(LocalPlayer.Name), inline = true },
				},
				footer = { text = "Pet Care - Age Potion Watcher" },
				timestamp = isoNow(),
			},
		},
	}
end

local function buildWebhookStatusString()
	local g = getgenv()
	local enabled = g.AgePotionWebhookEnabled ~= false
	local url = getUsableWebhookURL()
	local urlState = "not set"
	if url then
		local id = url:match("/webhooks/(%d+)/")
		urlState = "configured (ID " .. tostring(id or "?") .. ")"
	end
	local last = lastWebhookStatus or "no alerts sent yet"
	return string.format("Alerts: %s  |  URL: %s  |  %s", enabled and "ON" or "OFF", urlState, last)
end

local function refreshWebhookStatus()
	if webhookStatusText then
		local status = buildWebhookStatusString()
		pcall(function()
			webhookStatusText:Set(status)
		end)
	end
end

local function setWebhookStatus(detail)
	lastWebhookStatus = detail
	refreshWebhookStatus()
end

local function scanAgePotions()
	local ok, data = pcall(ClientData.get_data)
	if not ok or type(data) ~= "table" then
		return nil
	end
	local me = data[LocalPlayer.Name]
	if type(me) ~= "table" or type(me.inventory) ~= "table" then
		return nil
	end
	local foods = me.inventory.food
	if type(foods) ~= "table" then
		return nil
	end
	local potions = {}
	for key, item in pairs(foods) do
		if type(item) == "table" and (item.id == "pet_age_potion" or item.kind == "pet_age_potion") then
			local amount = math.floor(tonumber(item.amount or item.count or item.quantity or item.stack) or 1)
			if amount < 1 then
				amount = 1
			end
			potions[tostring(key)] = amount
		end
	end
	return potions
end

local function agePotionWatcher()
	local known = {}
	local initialized = false
	local pendingCount = 0
	local retryAt = 0

	while LocalPlayer.Parent ~= nil do
		local potions = scanAgePotions()
		if potions then
			if not initialized then
				for key, amount in pairs(potions) do
					known[key] = amount
				end
				initialized = true
			else
				for key in pairs(known) do
					if potions[key] == nil then
						known[key] = nil
					end
				end

				local gained = 0
				for key, amount in pairs(potions) do
					local previous = known[key]
					if previous == nil then
						gained += amount
					elseif amount > previous then
						gained += amount - previous
					end
					known[key] = amount
				end

				local g = getgenv()
				if gained > 0 and g.AgePotionWebhookEnabled ~= false and getUsableWebhookURL() then
					pendingCount += gained
				end
			end

			if pendingCount > 0 then
				local g = getgenv()
				local enabled = g.AgePotionWebhookEnabled ~= false
				local url = enabled and getUsableWebhookURL() or nil
				if not url then
					pendingCount = 0
					retryAt = 0
				elseif os.clock() >= retryAt then
					local total = 0
					for _, amount in pairs(potions) do
						total += amount
					end
					local ok, err = sendDiscordWebhook(url, buildPotionWebhookPayload(pendingCount, total))
					if ok then
						setWebhookStatus(string.format("last alert sent %s (+%d, total %d)", tostring(os.date("%H:%M:%S")), pendingCount, total))
						pendingCount = 0
						retryAt = 0
					else
						retryAt = os.clock() + 10
						setWebhookStatus("last alert failed: " .. tostring(err))
						warn("[PetCare] Age potion webhook failed; retrying in 10s:", err)
					end
				end
			end
		end
		task.wait(2)
	end
end

local OPTION_GROUPS = {
	{ name = "Basic Care", options = { "Feed", "Drink", "Sleep", "Clean", "Toilet", "Bored" } },
	{ name = "Outings & Activities", options = { "Camping", "Beach Party", "School", "Pizza Party", "Salon", "Cat Cafe", "Pet Me", "Walk", "Play", "Ride" } },
	{ name = "Health & Mystery", options = { "Heal (Sick)", "Mystery" } },
	{ name = "Weather Events", options = { "Diving Board", "Leaf Pile", "Rain Puddle", "Snowman" } },
}
local OPTION_GROUP_ORDER = { "Basic Care", "Outings & Activities", "Health & Mystery", "Weather Events", "Other" }
local OPTION_GROUP_OF = {}
for _, group in ipairs(OPTION_GROUPS) do
	for _, option in ipairs(group.options) do
		OPTION_GROUP_OF[option] = group.name
	end
end

local OPTION_INFO = {
	["Feed"] = "Use the food bowl when the pet is hungry",
	["Drink"] = "Use the water bowl when the pet is thirsty",
	["Sleep"] = "Send the pet to bed when it is sleepy",
	["Clean"] = "Petting interaction when the pet is dirty",
	["Toilet"] = "Use the toilet when the pet needs it",
	["Bored"] = "Piano session when the pet is bored",
	["Camping"] = "Camping trip on the current map variant",
	["Beach Party"] = "Beach party on the current map variant",
	["School"] = "Go to School until the ailment clears",
	["Pizza Party"] = "Go to the Pizza Shop",
	["Salon"] = "Go to the Salon",
	["Cat Cafe"] = "Go to the Cat Cafe until the ailment clears",
	["Heal (Sick)"] = "Buy and feed a healing apple",
	["Mystery"] = "Resolve mystery ailments through MysteryHelper",
	["Pet Me"] = "Focus and pet the pet",
	["Walk"] = "Walk in random steps for up to 60 s",
	["Play"] = "Throw the squeaky bone toy",
	["Ride"] = "Stroller ride for up to 60 s",
	["Diving Board"] = "Use the pool diving board",
	["Leaf Pile"] = "Use the leaf pile in the house",
	["Rain Puddle"] = "Switch map and react in the rain puddle",
	["Snowman"] = "Use the snowman in the house",
}

local uiWindow = nil
local masterToggle = nil
local optionToggles = {}
local petDropdown = nil
local careForSelectedToggle = nil
local petStatusText = nil
local statusText = nil
local uiBuiltAt = 0

local NO_PET_LABEL = "No pets in inventory"
local AGE_LABELS = {
	[0] = "Newborn",
	[1] = "Junior",
	[2] = "Pre-Teen",
	[3] = "Teen",
	[4] = "Post-Teen",
	[5] = "Full Grown",
}
local petLabelToUnique = {}
local petUniqueToLabel = {}
local petRecords = {}
local petInventoryLoaded = false
local petDataError = nil
local pendingPetLabel = nil
local syncingPetDropdown = false
local lastPetRefreshError = nil
local lastPetRefreshWarned = false
local petWaitedSince = nil
local warnedMissingPets = false
local lastPetFingerprint = nil
local lastPetStatusString = nil

local function prettifyPetKind(rawKind)
	local text = tostring(rawKind or "")
	if text == "" then
		return "Pet"
	end
	local short = text:match(".*[_]%d+_[%a]+_(.+)")
	if not short then
		short = text:match(".*[_]%d+_(.+)")
	end
	if not short then
		short = text:match(".*[_]%a+_(.+)")
	end
	if not short then
		short = text
	end
	short = short:gsub("^PetKind_", ""):gsub("_", " ")
	short = trimString(short:gsub("%s+", " "))
	if short == "" then
		return "Pet"
	end
	short = short:gsub("(%a)([%w']*)", function(first, rest)
		return first:upper() .. rest:lower()
	end)
	return short
end

-- Age number -> readable label (0..5 match the game's growth stages).
local function petAgeLabel(age)
	local n = tonumber(age) or 0
	local whole = math.floor(n)
	if n == whole then
		return AGE_LABELS[whole] or tostring(whole)
	end
	return string.format("%.1f", n)
end

-- Short unique tag shown at the end of every pet label ("#a0001").
local function petIdSuffix(unique)
	local compact = tostring(unique or ""):gsub("[^%w]", "")
	if compact == "" then
		return "?"
	end
	if #compact <= 5 then
		return compact
	end
	return compact:sub(-5)
end

local function petFlagIsOn(value)
	if value == true then
		return true
	end
	if type(value) == "number" then
		return value > 0
	end
	if type(value) == "string" then
		local lowered = value:lower()
		return lowered ~= "" and lowered ~= "0" and lowered ~= "false"
	end
	return false
end

local function petUniqueFromEntry(key, pet)
	local keyText = tostring(key)
	if type(key) == "number" or keyText:match("^%d+$") then
		local candidate = pet.unique or pet.unique_id or pet.uniqueId or pet.uid or pet.id
		if type(candidate) == "string" and candidate ~= "" then
			return candidate
		end
		if type(candidate) == "number" then
			return tostring(candidate)
		end
	end
	return keyText
end

local function readInventoryPets()
	local ok, data = pcall(ClientData.get_data)
	if not ok then
		return nil, "ClientData.get_data failed: " .. tostring(data)
	end
	if type(data) ~= "table" then
		return nil, "player data is not ready"
	end
	local me = data[LocalPlayer.Name]
	if type(me) ~= "table" then
		me = data[tostring(LocalPlayer.UserId)]
	end
	if type(me) ~= "table" then
		local okPlayer, byPlayer = pcall(function()
			return data[LocalPlayer]
		end)
		if okPlayer and type(byPlayer) == "table" then
			me = byPlayer
		end
	end
	if type(me) ~= "table" then
		for _, record in pairs(data) do
			if type(record) == "table" and type(record.inventory) == "table" then
				me = record
				break
			end
		end
	end
	local inventory = type(me) == "table" and me.inventory or nil
	if type(inventory) ~= "table" then
		local okGet, byGet = pcall(function()
			return ClientData:get("inventory")
		end)
		if not okGet or type(byGet) ~= "table" then
			okGet, byGet = pcall(function()
				return ClientData.get("inventory")
			end)
		end
		if okGet and type(byGet) == "table" then
			inventory = byGet
		end
	end
	if type(inventory) ~= "table" then
		return nil, "inventory is not loaded yet"
	end
	local pets = inventory.pets
	if pets == nil then
		return nil, "inventory.pets is not loaded yet"
	end
	if type(pets) ~= "table" then
		return nil, "inventory.pets is a " .. type(pets)
	end
	return pets, nil
end

-- Turn the raw inventory.pets map into a sorted list of pet records.
local function collectPetRecords(pets)
	local records = {}
	if type(pets) ~= "table" then
		return records
	end
	for key, pet in pairs(pets) do
		if type(pet) == "table" then
			local props = type(pet.properties) == "table" and pet.properties or pet
			local rawKind = pet.kind or props.kind or pet.type or props.type
			local kindLabel = prettifyPetKind(rawKind)
			local age = tonumber(props.age or pet.age) or 0
			local ageLabel = petAgeLabel(age)
			local mega = petFlagIsOn(props.mega) or petFlagIsOn(pet.mega)
			local neon = petFlagIsOn(props.neon) or petFlagIsOn(pet.neon)
			local customName = nil
			local rawName = props.name or pet.name or pet.nickname or pet.custom_name
			if type(rawName) == "string" then
				local trimmedName = trimString(rawName)
				if trimmedName ~= "" and trimmedName:lower() ~= kindLabel:lower()
					and trimmedName:lower() ~= tostring(rawKind or ""):lower() then
					customName = trimmedName
				end
			end
			local base = kindLabel
			if customName then
				base = customName .. " the " .. kindLabel
			end
			local tag = ageLabel
			if mega then
				tag ..= ", Mega Neon"
			elseif neon then
				tag ..= ", Neon"
			end
			table.insert(records, {
				unique = petUniqueFromEntry(key, pet),
				kindLabel = kindLabel,
				age = age,
				tag = tag,
				customName = customName,
				base = base,
				mega = mega,
				neon = neon,
			})
		end
	end
	table.sort(records, function(a, b)
		if a.kindLabel ~= b.kindLabel then
			return a.kindLabel < b.kindLabel
		end
		if a.age ~= b.age then
			return a.age > b.age
		end
		if a.mega ~= b.mega then
			return a.mega
		end
		if a.neon ~= b.neon then
			return a.neon
		end
		local aName = a.customName or ""
		local bName = b.customName or ""
		if aName ~= bName then
			return aName < bName
		end
		return a.unique < b.unique
	end)
	return records
end

local function assignPetLabels(records)
	local labels = {}
	local map = {}
	local reverse = {}
	local fingerprintParts = {}
	for _, record in ipairs(records) do
		local baseLabel = record.base .. " (" .. record.tag .. ") #" .. petIdSuffix(record.unique)
		local label = baseLabel
		local counter = 2
		while map[label] ~= nil do
			label = baseLabel .. " ~" .. tostring(counter)
			counter += 1
		end
		record.label = label
		map[label] = record.unique
		reverse[record.unique] = label
		table.insert(labels, label)
		table.insert(fingerprintParts, label .. "=" .. record.unique)
	end
	if #labels == 0 then
		table.insert(labels, NO_PET_LABEL)
	end
	return labels, map, reverse, table.concat(fingerprintParts, "|")
end

local function collectPetOptions()
	local pets, err = readInventoryPets()
	local labels, map, reverse, fingerprint
	if pets == nil then
		petInventoryLoaded = false
		petDataError = err
		labels, map, reverse, fingerprint = assignPetLabels(petRecords)
	else
		petInventoryLoaded = true
		petDataError = nil
		petRecords = collectPetRecords(pets)
		labels, map, reverse, fingerprint = assignPetLabels(petRecords)
	end
	petLabelToUnique = map
	petUniqueToLabel = reverse

	if pendingPetLabel ~= nil and petInventoryLoaded then
		local unique = map[pendingPetLabel]
		if unique then
			local g = getgenv()
			g.SelectedPetName = pendingPetLabel
			g.SelectedPetUniqueId = unique
		end
		pendingPetLabel = nil
	end
	return labels, fingerprint
end

local function syncSelectedPetState()
	local g = getgenv()
	local uid = g.SelectedPetUniqueId
	if uid ~= nil and g.SelectedPetName ~= "Best" then
		local label = petUniqueToLabel[uid]
		if not label and type(uid) ~= "string" then
			label = petUniqueToLabel[tostring(uid)]
		end
		if label then
			g.SelectedPetName = label
			return label
		end
		if not petInventoryLoaded then
			if pendingPetLabel == nil then
				pendingPetLabel = g.SelectedPetName
			end
			return nil
		end
	end
	if not petInventoryLoaded and pendingPetLabel ~= nil then
		return nil
	end
	g.SelectedPetName = nil
	g.SelectedPetUniqueId = nil
	return nil
end

local function applyPetChoice(selected)
	local g = getgenv()
	if selected == nil or selected == "" or selected == NO_PET_LABEL or selected == "Best" or selected == "Best (auto-pick)" then
		g.SelectedPetName = nil
		g.SelectedPetUniqueId = nil
		pendingPetLabel = nil
		return true
	end
	if type(selected) ~= "string" then
		return false
	end
	local unique = petLabelToUnique[selected]
	if unique then
		g.SelectedPetName = selected
		g.SelectedPetUniqueId = unique
		pendingPetLabel = nil
		return true
	end
	if not petInventoryLoaded then
		pendingPetLabel = selected
		return false
	end
	pendingPetLabel = nil
	g.SelectedPetName = nil
	g.SelectedPetUniqueId = nil
	return false
end

local function selectedPetLabel()
	local g = getgenv()
	if g.SelectedPetUniqueId ~= nil and g.SelectedPetName ~= "Best" then
		local label = petUniqueToLabel[g.SelectedPetUniqueId]
		if label then
			return label
		end
		if type(g.SelectedPetName) == "string" and g.SelectedPetName ~= "" then
			return g.SelectedPetName
		end
	end
	if pendingPetLabel ~= nil and petLabelToUnique[pendingPetLabel] ~= nil then
		return pendingPetLabel
	end
	return "None"
end

-- One-line status shown on the Pet tab under the dropdown.
local function buildPetStatusString()
	if not petInventoryLoaded then
		local reason = petDataError and (" (" .. tostring(petDataError) .. ")") or ""
		if #petRecords > 0 then
			return string.format("Pet inventory reloading%s  |  Showing %d known pet(s)  |  Selected: %s",
				reason, #petRecords, selectedPetLabel())
		end
		if pendingPetLabel ~= nil then
			return string.format("Waiting for pet inventory to load%s  |  Will select: %s",
				reason, tostring(pendingPetLabel))
		end
		return "Waiting for pet inventory to load" .. reason .. "  |  Selected: " .. selectedPetLabel()
	end
	local mode = getgenv().CareForSelectedPet and "selected pet" or "equipped pet"
	local text = string.format("Pets found: %d  |  Caring for: %s  |  Selected: %s", #petRecords, mode, selectedPetLabel())
	if pendingPetLabel ~= nil then
		text ..= "  |  Waiting for: " .. tostring(pendingPetLabel)
	end
	if lastPetRefreshError ~= nil then
		text ..= "  |  Last refresh error: " .. tostring(lastPetRefreshError)
	end
	return text
end

local function refreshPetStatus()
	if not petStatusText then
		return
	end
	local text = buildPetStatusString()
	if text ~= lastPetStatusString then
		lastPetStatusString = text
		pcall(function()
			petStatusText:Set(text)
		end)
	end
end

local function refreshPetDropdown(force)
	local previousFingerprint = lastPetFingerprint
	local labels, fingerprint = collectPetOptions()
	local changed = fingerprint ~= previousFingerprint
	local wanted = syncSelectedPetState()

	if not petInventoryLoaded then
		if petWaitedSince == nil then
			petWaitedSince = os.clock()
		elseif not warnedMissingPets and (os.clock() - petWaitedSince) >= 20 then
			warnedMissingPets = true
			warn("[PetCare] Pet inventory has not loaded yet (" .. tostring(petDataError or "unknown reason")
				.. "). The pet dropdown will fill in automatically once it is available.")
		end
	else
		petWaitedSince = nil
		warnedMissingPets = false
	end

	local displayStale = false
	if petDropdown then
		local okValue, current = pcall(function()
			local value = petDropdown.value
			if type(value) == "table" then
				return value[1]
			end
			return value
		end)
		if not okValue or current ~= wanted then
			displayStale = true
		end
	end

	if changed or force or displayStale then
		if petDropdown then
			local ok, err = pcall(function()
				syncingPetDropdown = true
				if changed or force then
					petDropdown:Refresh(labels)
				end
				if wanted then
					petDropdown:Set(wanted, false)
				end
			end)
			syncingPetDropdown = false
			if ok then
				lastPetRefreshError = nil
				lastPetRefreshWarned = false
			else
				lastPetRefreshError = tostring(err)
				if not lastPetRefreshWarned then
					lastPetRefreshWarned = true
					warn("[PetCare] Pet dropdown refresh failed:", err)
				end
			end
		end
		lastPetFingerprint = fingerprint
	end

	refreshPetStatus()
	return changed or force, #petRecords
end

-- One-line status string shown on the Home tab.
local function buildStatusString()
	local g = getgenv()
	local running = g.PetAutomationMasterSwitch == true
	local loopState
	if not running then
		loopState = "Stopped"
	elseif g.SetupComplete then
		loopState = "Running"
	else
		loopState = "Starting (setup)..."
	end
	local parts = {}
	local arr = type(g.PetAilmentsArray) == "table" and g.PetAilmentsArray or {}
	for _, kind in ipairs(arr) do
		table.insert(parts, tostring(kind))
	end
	local ailments = #parts > 0 and table.concat(parts, ", ") or "none"
	local pet = "equipped"
	if g.CareForSelectedPet and g.SelectedPetUniqueId ~= nil then
		pet = petUniqueToLabel[g.SelectedPetUniqueId] or tostring(g.SelectedPetName or g.SelectedPetUniqueId)
	else
		local equippedId = currentEquippedPetId()
		if equippedId and petUniqueToLabel[equippedId] then
			pet = petUniqueToLabel[equippedId]
		end
	end
	return string.format("Loop: %s  |  Task: %s  |  Ailments: %s  |  Pet: %s",
		loopState, tostring(g.taskName or "none"), ailments, pet)
end

local UI_URL = "https://raw.githubusercontent.com/elliecodinglol/solar-ui/main/lib.lua"

local function loadSolarUI()
	local ok, result = pcall(function()
		return loadstring(game:HttpGet(UI_URL))()
	end)
	if ok and type(result) == "table" and type(result.CreateWindow) == "function" then
		return result
	end
	warn("[Solar Hub] Could not load the UI library:", result)
	return nil
end

local SolarUI = loadSolarUI()

local function buildUI()
	if not SolarUI then
		warn("[Solar Hub] UI library missing; running headless")
		return false
	end
	local uiLib = SolarUI
	local okUI, errUI = pcall(function()
		local windowOptions = {
			name = "Solar Hub",
			subtitle = "Adopt Me",
			background = "https://raw.githubusercontent.com/elliecodinglol/solar-ui/main/bg.png",
			tint = Color3.fromRGB(8, 12, 18),
			configuration = {
				autoSave = true,
				autoLoad = true,
				fileName = "SolarHubAdoptMe",
				customFolder = "SolarHub",
			},
		}
		uiWindow = uiLib:CreateWindow(windowOptions)

		-- Home -----------------------------------------------------------------
		local homeTab = uiWindow:CreateTab({ name = "Home" })
		homeTab:CreateSection({ name = "Master" })
		masterToggle = homeTab:CreateToggle({
			name = "Ultimate Pet Auto Farm",
			description = "Runs the pet care loop across respawns until turned off or you leave the server.",
			value = true,
			flag = "MasterSwitch",
			callback = function(value)
				setAutoFarmEnabled(value)
				if uiWindow then
					uiWindow:Notify({
						title = "Pet Care",
						content = value and "Auto farm started." or "Auto farm stopped.",
						duration = 3,
					})
				end
			end,
		})

		homeTab:CreateSection({ name = "Status" })
		statusText = homeTab:CreateText({
			name = "Live status",
			text = buildStatusString(),
		})
		homeTab:CreateSection({ name = "Quick actions" })
		homeTab:CreateButton({
			name = "Refresh now",
			description = "Re-reads ailments + furniture IDs and refreshes the pet list.",
			callback = function()
				pcall(refreshAilments)
				pcall(refreshWeatherFurnitureIds)
				pcall(refreshPetDropdown, true)
				if uiWindow then
					uiWindow:Notify({ title = "Pet Care", content = "Refreshed ailments and furniture IDs.", duration = 3 })
				end
			end,
		})
		homeTab:CreateButton({
			name = "Re-pick team & respawn",
			description = "Same respawn path the stuck watchdog uses. Only runs when idle.",
			callback = function()
				local taskName = getgenv().taskName
				if taskName ~= nil and taskName ~= "none" then
					if uiWindow then
						uiWindow:Notify({ title = "Pet Care", content = "Busy with task '" .. tostring(taskName) .. "' - try again when idle.", duration = 4 })
					end
					return
				end
				task.spawn(function()
					runLogged(respawnOnTeam)
				end)
				if uiWindow then
					uiWindow:Notify({ title = "Pet Care", content = "Re-picking team and respawning...", duration = 4 })
				end
			end,
		})

		-- Automations ----------------------------------------------------------
		local autoTab = uiWindow:CreateTab({ name = "Automations" })
		local grouped = {}
		for _, option in ipairs(getgenv().petAutomationOptions or {}) do
			local groupName = OPTION_GROUP_OF[option] or "Other"
			if not grouped[groupName] then
				grouped[groupName] = {}
			end
			table.insert(grouped[groupName], option)
		end
		for _, groupName in ipairs(OPTION_GROUP_ORDER) do
			local list = grouped[groupName]
			if list and #list > 0 then
				autoTab:CreateSection({ name = groupName })
				for _, option in ipairs(list) do
					local toggle = autoTab:CreateToggle({
						name = option,
						description = OPTION_INFO[option],
						value = getgenv().activePetAutomations[option] ~= false,
						flag = "Auto_" .. tostring(option):gsub("[^%w]", ""),
						callback = function(value)
							local active = getgenv().activePetAutomations
							if type(active) ~= "table" then
								active = {}
								getgenv().activePetAutomations = active
							end
							active[option] = value and true or false
						end,
					})
					optionToggles[option] = toggle
				end
			end
		end

		-- Pet ------------------------------------------------------------------
		local petTab = uiWindow:CreateTab({ name = "Pet" })
		petTab:CreateSection({ name = "Who to care for" })
		careForSelectedToggle = petTab:CreateToggle({
			name = "Care for selected pet",
			description = "Off cares for whatever pet you already have equipped. On equips the pet chosen below and keeps caring for that pet.",
			value = getgenv().CareForSelectedPet == true,
			flag = "CareForSelectedPet",
			callback = function(value)
				getgenv().CareForSelectedPet = value and true or false
				if value then
					tryEquipSelectedPet()
				end
				refreshPetStatus()
			end,
		})
		local initialLabels, initialFingerprint = collectPetOptions()
		local initialWanted = syncSelectedPetState()
		lastPetFingerprint = initialFingerprint
		petDropdown = petTab:CreateDropdown({
			name = "Inventory",
			description = "Every pet currently in your inventory. The list refreshes on its own. Pick one, then turn on Care for selected pet.",
			options = initialLabels,
			value = initialWanted,
			placeholder = "Pick a pet",
			flag = "SelectedPet",
			callback = function(selected)
				if syncingPetDropdown then
					return
				end
				if selected == nil or selected == "" then
					pcall(refreshPetDropdown, false)
					return
				end
				local g = getgenv()
				local beforeName = g.SelectedPetName
				local beforeUnique = g.SelectedPetUniqueId
				local loaded = petInventoryLoaded
				local applied = applyPetChoice(selected)
				if not applied then
					pcall(refreshPetDropdown, true)
					local quiet = uiBuiltAt > 0 and (os.clock() - uiBuiltAt) <= 2.5
					if not quiet and uiWindow then
						uiWindow:Notify({
							title = "Pet Care",
							content = loaded
								and "That pet is no longer in your inventory."
								or "Pet inventory is still loading - that pet will be selected once it appears.",
							duration = 4,
						})
					end
					refreshPetStatus()
					return
				end
				local changed = (beforeName ~= g.SelectedPetName) or (beforeUnique ~= g.SelectedPetUniqueId)
				if changed then
					local quiet = uiBuiltAt > 0 and (os.clock() - uiBuiltAt) <= 2.5
					if not quiet and uiWindow then
						uiWindow:Notify({
							title = "Pet Care",
							content = "Selected pet: " .. tostring(g.SelectedPetName or "None"),
							duration = 3,
						})
					end
					if g.CareForSelectedPet then
						tryEquipSelectedPet()
					end
				end
				refreshPetStatus()
			end,
		})
		petStatusText = petTab:CreateText({
			name = "Pet list status",
			text = buildPetStatusString(),
		})
		refreshPetStatus()
		petTab:CreateButton({
			name = "Refresh pet list",
			description = "Rebuilds the dropdown from your current inventory.",
			callback = function()
				local _, count = refreshPetDropdown(true)
				if uiWindow then
					local content
					if not petInventoryLoaded then
						content = "Pet inventory is still loading - try again in a moment."
					elseif count > 0 then
						content = string.format("Pet list refreshed: %d pet%s found.", count, count == 1 and "" or "s")
					else
						content = "Pet list refreshed, but no pets were found in your inventory."
					end
					uiWindow:Notify({ title = "Pet Care", content = content, duration = 3 })
				end
			end,
		})
		petTab:CreateButton({
			name = "Equip selected pet now",
			callback = function()
				local unique = getgenv().SelectedPetUniqueId
				if not unique then
					if uiWindow then
						uiWindow:Notify({ title = "Pet Care", content = "Pick a pet from the inventory list first.", duration = 3 })
					end
					return
				end
				pcall(equipPetById, unique)
				getgenv().LastEquippedPetId = unique
				if uiWindow then
					uiWindow:Notify({ title = "Pet Care", content = "Equip request sent.", duration = 3 })
				end
			end,
		})

		-- Webhook --------------------------------------------------------------
		local webhookTab = uiWindow:CreateTab({ name = "Webhook" })
		webhookTab:CreateSection({ name = "Discord age potion alerts" })
		webhookToggle = webhookTab:CreateToggle({
			name = "Age potion alerts",
			description = "Posts a Discord message whenever a new pet age potion shows up in your inventory. Runs even while auto farm is off.",
			value = getgenv().AgePotionWebhookEnabled ~= false,
			flag = "AgePotionWebhookEnabled",
			callback = function(value)
				getgenv().AgePotionWebhookEnabled = value and true or false
				refreshWebhookStatus()
			end,
		})
		webhookInput = webhookTab:CreateInput({
			name = "Webhook URL",
			description = "Discord channel webhook URL (Channel settings > Integrations > Webhooks). Saved between sessions.",
			placeholder = "https://discord.com/api/webhooks/...",
			value = tostring(getgenv().DiscordWebhookURL or ""),
			flag = "DiscordWebhookURL",
			validate = function(text)
				local trimmed = trimString(text)
				if trimmed == "" or isValidWebhookURL(trimmed) then
					return true
				end
				return false, "Enter a Discord webhook URL (https://discord.com/api/webhooks/...)"
			end,
			callback = function(text)
				local trimmed = trimString(text)
				getgenv().DiscordWebhookURL = isValidWebhookURL(trimmed) and trimmed or ""
				refreshWebhookStatus()
			end,
		})
		webhookTab:CreateSection({ name = "Status" })
		webhookStatusText = webhookTab:CreateText({
			name = "Webhook status",
			text = buildWebhookStatusString(),
		})
		webhookTab:CreateSection({ name = "Test" })
		webhookTab:CreateButton({
			name = "Send test message",
			description = "Posts a test embed to the URL above so you can confirm the webhook works.",
			callback = function()
				local url = getUsableWebhookURL()
				if not url then
					if trimString(getgenv().DiscordWebhookURL) == "" then
						setWebhookStatus("test not sent: webhook URL not set")
						if uiWindow then
							uiWindow:Notify({ title = "Pet Care", content = "Set a valid Discord webhook URL first.", duration = 4 })
						end
					else
						setWebhookStatus("test not sent: invalid webhook URL")
						if uiWindow then
							uiWindow:Notify({ title = "Pet Care", content = "That does not look like a Discord webhook URL.", duration = 4 })
						end
					end
					return
				end
				setWebhookStatus("sending test...")
				task.spawn(function()
					local ok, err = sendDiscordWebhook(url, buildWebhookTestPayload())
					if ok then
						setWebhookStatus("test sent " .. os.date("%H:%M:%S"))
						if uiWindow then
							uiWindow:Notify({ title = "Pet Care", content = "Test message sent to your webhook.", duration = 3 })
						end
					else
						setWebhookStatus("test failed: " .. tostring(err))
						if uiWindow then
							uiWindow:Notify({ title = "Pet Care", content = "Test failed: " .. tostring(err), duration = 5 })
						end
					end
				end)
			end,
		})
	end)
	if not okUI then
		warn("[Solar Hub] UI failed to build; running headless:", errUI)
		return false
	end
	uiBuiltAt = os.clock()
	return true
end

LocalPlayer.CharacterAdded:Connect(onCharacterAdded)

task.spawn(function()
	local character = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
	watchCharacter(character)
end)

local uiReady = buildUI()

if uiReady then
	for option, toggle in pairs(optionToggles) do
		getgenv().activePetAutomations[option] = toggle.value ~= false
	end
	if careForSelectedToggle then
		getgenv().CareForSelectedPet = careForSelectedToggle.value == true
	end
	if petDropdown then
		local currentValue = petDropdown.value
		if type(currentValue) == "table" then
			currentValue = currentValue[1]
		end
		applyPetChoice(currentValue)
		refreshPetDropdown(false)
	end
	if getgenv().CareForSelectedPet then
		tryEquipSelectedPet()
	end
	if webhookToggle then
		getgenv().AgePotionWebhookEnabled = webhookToggle.value ~= false
	end
	if webhookInput then
		local url = trimString(webhookInput.value)
		if url == "" or isValidWebhookURL(url) then
			getgenv().DiscordWebhookURL = url
		end
	end
	refreshWebhookStatus()

	task.spawn(function()
		local lastStatus = ""
		while LocalPlayer.Parent ~= nil do
			local status = buildStatusString()
			if status ~= lastStatus and statusText then
				lastStatus = status
				pcall(function()
					statusText:Set(status)
				end)
			end
			pcall(refreshPetDropdown, false)
			task.wait(1)
		end
	end)
end

task.spawn(agePotionWatcher)

local shouldStart = true
if uiReady and masterToggle then
	shouldStart = masterToggle.value ~= false
end
setAutoFarmEnabled(shouldStart)

while LocalPlayer.Parent ~= nil do
	task.wait(1)
end
