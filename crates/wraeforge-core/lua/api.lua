-- Wraeforge API layer: the only functions the Rust core calls.
-- All knowledge of Path of Building internals lives here, so when upstream
-- refactors something, this is the one file to fix.

local function stripColors(s)
	return (tostring(s):gsub("%^x%x%x%x%x%x%x", ""):gsub("%^%d", ""))
end

local function isFinite(v)
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function requireCalculated()
	if not (build and build.calcsTab and build.calcsTab.mainOutput) then
		error("no calculated build is loaded")
	end
end

-- SkillsTab:ReconcileSocketGroupWeaponSets, which PoB runs whenever its Skills tab is drawn:
-- groups are switched off in weapon sets whose weapons can't use them, and on in every set when
-- they reserve Spirit in all of them. PoB's version adds its own undo step, which would split one
-- change into two here, so this repeats its loop and leaves undo to the caller.
local function settleSkills()
	local skillsTab = build.skillsTab
	local env = build.calcsTab.mainEnv
	skillsTab:CacheSocketGroupWeaponSetValidity(env)
	local count = build.itemsTab:GetWeaponSetCount()
	-- The first calculation resolves granted skills after PoB has counted the saved groups.
	skillsTab:UpdateGlobalGemCountAssignments()
	local warning = env.itemWarnings.gemGroupCountWarning
	local assigned = GlobalGemAssignments.GemGroupCount
	local changed = (warning and warning[1][2] ~= assigned)
		or (not warning and assigned > env.modDB:Sum("BASE", nil, "SkillSlots"))
	for _, group in ipairs(skillsTab.socketGroupList) do
		if group.enabled and not skillsTab:IsSocketGroupWeaponSetLocked(group) then
			for set = 1, count do
				skillsTab:IsSocketGroupWeaponSetValid(group, set)
			end
			if group.forcedBoth then
				for set = 1, count do
					changed = changed or not group["set" .. set]
					group["set" .. set] = true
				end
			else
				local validity = skillsTab.weaponSetValidityCache[group]
				if skillsTab:HasWeaponSetValidity(validity) then
					changed = skillsTab:ApplySocketGroupWeaponSetValidity(group, validity) or changed
				end
			end
		end
	end
	if changed then
		build.buildFlag = true
		runCallback("OnFrame")
	end
end

local function recalculateSettled()
	build.skillsTab:UpdateGlobalGemCountAssignments()
	build.buildFlag = true
	-- PoB sets the auto level from the points spent only after calculating, and doesn't
	-- calculate again, so its stats stay one change behind until the next edit.
	for _ = 1, 3 do
		local level = build.characterLevel
		runCallback("OnFrame")
		if build.characterLevel == level then
			break
		end
		build.buildFlag = true
	end
	settleSkills()
end

local function ascendancyId(class, name)
	if not name then return 0 end
	for id, choice in ipairs(class.classes) do
		if choice.id == name then return id end
	end
	return nil, name .. " is not available to the " .. class.name .. "."
end

local function selectClass(spec, classId, ascendId)
	if spec.curClassId ~= classId then spec:SelectClass(classId) end
	if spec.curAscendClassId ~= ascendId then spec:SelectAscendClass(ascendId) end
end

local campaignLevels = { 15, 31, 45, 53, 60, 64, 65 }

-- PoB 0.26 saved these keys and literal option strings in each ConfigSet.
-- Keep those stable for old trees, campaign presets and the legacy Seven Pillars choice.
local pointStat = "+2 Weapon Set Passive Skill Points"
local campaign, rewardById = {
	{ id = "questAct 1ClearfellBeira", act = 1, level = 2, area = "Clearfell", info = "Beira",
		node = 34570, stat = "+10% to Cold Resistance" },
	{ id = "questAct 1Hunting GroundsCrowbell", act = 1, level = 10, area = "Hunting Grounds", info = "Crowbell",
		points = 2, stat = pointStat },
	{ id = "questAct 1FreythornKing In The Mists", act = 1, level = 11, area = "Freythorn", info = "King In The Mists",
		node = 46213, stat = "+30 to Spirit" },
	{ id = "questAct 1Ogham FarmlandsUna's Lute", act = 1, level = 12, area = "Ogham Farmlands", info = "Una's Lute",
		points = 2, stat = pointStat },
	{ id = "questAct 1Ogham ManorCandlemass", act = 1, level = 15, area = "Ogham Manor", info = "Candlemass",
		node = 17386, stat = "+20 to maximum Life" },
	{ id = "questAct 2KethKabala", act = 2, level = 25, area = "Keth", info = "Kabala",
		points = 2, stat = pointStat },
	{ id = "questAct 2Valley of the TitansMedallion", act = 2, level = 26, area = "Valley of the Titans", info = "Medallion",
		node = 22820, choice = {
			"30% increased Charm Charges Gained\n\t+1 Charm Slot",
			"30% increased Charm Effect Duration\n\t+1 Charm Slot",
		} },
	{ id = "questAct 2DesharThe Final Letter", act = 2, level = 28, area = "Deshar", info = "The Final Letter",
		points = 2, stat = pointStat },
	{ id = "questAct 2Spires of DesharSisters of Garukhan Shrine", act = 2, level = 30, area = "Spires of Deshar", info = "Sisters of Garukhan Shrine",
		node = 49308, stat = "+10% to Lightning Resistance" },
	{ id = "questAct 3Jungle RuinsMighty Silverfist", act = 3, level = 34, area = "Jungle Ruins", info = "Mighty Silverfist",
		points = 2, stat = pointStat },
	{ id = "questAct 3Azak BogIgnagduk", act = 3, level = 36, area = "Azak Bog", info = "Ignagduk",
		node = 14354, stat = "+30 to Spirit" },
	{ id = "questAct 3Venom CryptsVenom Draught", act = 3, level = 35, area = "Venom Crypts", info = "Venom Draught",
		node = 52660, choice = {
			"25% increased Stun Threshold",
			"30% increased Elemental Ailment Threshold",
			"25% increased Mana Regeneration Rate",
		} },
	{ id = "questAct 3Jiquani's MachinariumBlackjaw", act = 3, level = 37, area = "Jiquani's Machinarium", info = "Blackjaw",
		node = 49123, stat = "+10% to Fire Resistance" },
	{ id = "questAct 3AggoratBlood Sacrifice", act = 3, level = 44, area = "Aggorat", info = "Blood Sacrifice",
		points = 2, stat = pointStat },
	{ id = "questAct 4Isle Of KinBlind Beast", act = 4, level = 51, area = "Journey's End", info = "Omniphobia",
		points = 2, stat = pointStat },
	{ id = "questAct 4Eye of HinekoraSilent Hall", act = 4, level = 51, area = "Eye of Hinekora", info = "Silent Hall",
		node = 9654, stat = "5% increased Maximum Mana" },
	{ id = "questAct 4Eye of HinekoraTribal Medicine", act = 4, level = 51, area = "Eye of Hinekora", info = "Tribal Medicine",
		node = 61963, choice = {
			"30% increased Global Armour, Evasion and Energy Shield",
			"+15% of Armour also applies to Elemental Damage\n\tGain Deflection Rating equal to 12% of Evasion Rating\n\t12% faster start of Energy Shield Recharge",
		} },
	{ id = "questAct 4Halls Of The DeadTawhoa's Test", act = 4, level = 52, area = "Halls Of The Dead", info = "Tawhoa's Test",
		node = 30762, choice = {
			"+5 to Dexterity",
			"+5% to Lightning Resistance",
		} },
	{ id = "questAct 4Halls Of The DeadTasalio's Test", act = 4, level = 52, area = "Halls Of The Dead", info = "Tasalio's Test",
		node = 61559, choice = {
			"+5 to Intelligence",
			"+5% to Cold Resistance",
		} },
	{ id = "questAct 4Halls Of The DeadNgamahu's Test", act = 4, level = 52, area = "Halls Of The Dead", info = "Ngamahu's Test",
		node = 7855, choice = {
			"+5 to Strength",
			"+5% to Fire Resistance",
		} },
	{ id = "questAct 4Trial Of The AncestorsHinekora", act = 4, level = 53, area = "Halls of the Dead", info = "Yama's Silver Coin",
		points = 2, stat = pointStat },
	{ id = "questAct 4Abandoned PrisonGoddess of Justice", act = 4, level = 51, area = "Abandoned Prison", info = "Goddess of Justice",
		node = 64768, choice = {
			"30% increased Life Recovery from Flasks",
			"30% increased Mana Recovery from Flasks",
		} },
	{ id = "questInterlude 1WolvenholdOswin", act = 5, level = 56, area = "The Grand Arena", info = "Thrax",
		points = 2, stat = pointStat },
	{ id = "questInterlude 2Khari BazaarClearing The Way", act = 5, level = 59, area = "Den of Pleasure", info = "Armando",
		points = 2, stat = pointStat },
	{ id = "questInterlude 2Khari CrossingMolten Shrine", act = 5, level = 55, area = "The Cisterns", info = "Mysterious Vial",
		node = 48343, stat = "5% increased maximum Life" },
	{ id = "questInterlude 2QimahSeven Pillars", act = 5, level = 63, area = "Qimah", info = "Seven Pillars",
		choice = {
			"+5% to all Elemental Resistances",
			"3% increased Movement Speed",
			"15% increased Global Armour, Evasion and Energy Shield",
			"20% increased Presence Area Of Effect",
			"12% increased Cooldown Recovery Rate",
			"+5 to all Attributes",
			"5% increased Experience Gain\n\t-5% to all Elemental Resistances\n\t3% reduced Movement Speed\n\t15% reduced Global Armour, Evasion and Energy Shield\n\t20% reduced Presence Area Of Effect\n\t12% reduced Cooldown Recovery Rate\n\t5% reduced Attributes",
		} },
	{ id = "questInterlude 3Kriar VillageLythara", act = 5, level = 58, area = "Blighted Crypt", info = "Gemcrust Skull",
		node = 55625, stat = "+40 to Spirit" },
	{ id = "questInterlude 3Howling CavesAbominable Yeti", act = 6, level = 63, area = "Oriana's Dream", info = "Oriana",
		points = 2, stat = pointStat },
	{ id = "questEpilogKingsmarchSiege Of Oriath", act = 7, level = 65, area = "The Ziggurat Refuge", info = "Doryani",
		points = 2, stat = pointStat },
}, {}
for _, reward in ipairs(campaign) do
	reward.group = reward.info == "Seven Pillars" and "Legacy rewards" or reward.act == 7 and "Epilogue" or "Act " .. reward.act
	rewardById[reward.id] = reward
end

-- Register the old controls for previews, older trees and choices with no native node.
-- Use PoB's parser and only accept the known options from the save format.
local configOptions = require("Modules.ConfigOptions")
table.insert(configOptions, { section = "Quest Rewards", col = 3 })
for _, reward in ipairs(campaign) do
	if not reward.points then
		local option = {
			var = reward.id, label = reward.area, type = "check", tooltip = reward.info,
			apply = function(value, mods)
				local text = reward.stat
				for _, choice in ipairs(reward.choice or {}) do
					if choice == value then text = choice end
				end
				for line in (text or ""):gmatch("[^\r\n]+") do
					local parsed, extra = modLib.parseMod(line:match("^%s*(.-)%s*$"))
					if parsed and not extra then
						for _, mod in ipairs(parsed) do
							mods:AddMod(modLib.setSource(mod, "Quest:" .. reward.area))
						end
					end
				end
			end,
		}
		if reward.choice then
			option.type, option.defaultIndex = "list", 1
			option.list = { { label = "Nothing", val = "None" } }
			for _, choice in ipairs(reward.choice) do
				table.insert(option.list, { label = choice, val = choice })
			end
		end
		table.insert(configOptions, option)
	end
end

local function questNode(spec, reward)
	local node = spec.nodes[reward.node]
	if node and node.isQuestReward then return node end
end

local function setReward(spec, input, reward, value)
	local node = questNode(spec, reward)
	if not node then
		input[reward.id] = value
		return
	end
	if not value or value == "None" then
		input[reward.id] = nil
		if node.alloc then spec:DeallocNode(node) end
		return
	end
	if reward.choice then
		local option
		for index, choice in ipairs(reward.choice) do
			if choice == value then option = spec.tree.nodes[node.id].options[index] end
		end
		-- Preserve unrecognised old strings instead of granting the first choice.
		if not option then return end
		assert(spec:SwitchVariantNode(node.id, option.effectId))
	end
	input[reward.id] = nil
	if not node.alloc then
		local mode = spec.allocMode
		spec.allocMode = 0
		spec:AllocNode(node)
		spec.allocMode = mode
	end
end

local function confirmQuestPoints(input)
	input.wraeforgeTreeRewards = true
	input.atlasforgeQuestPointsConfigured = true
	input.atlasforgeImportedQuestMinimum = nil
end

local function freshCampaign(input)
	confirmQuestPoints(input)
	input.resistancePenalty = 0
	for _, reward in ipairs(campaign) do
		if not reward.choice then input[reward.id] = false end
	end
end

local function campaignPresets(rewards, level)
	local presets = {}
	local function add(name, stage, suggested)
		local values, points = {}, 0
		if stage then values.resistancePenalty = tostring(math.min(stage, 6) + 1) end
		for _, reward in ipairs(rewards) do
			local included = stage and reward.act <= stage or not stage and reward.level <= level
			if not reward.choice then
				values[reward.id] = tostring(included)
				if included then points = points + (reward.points or 0) end
			elseif stage and (not included or reward.group == "Legacy rewards") then
				values[reward.id] = "1"
			end
		end
		table.insert(presets, { name = name, level = suggested, values = values, points = points })
	end
	add("New character", 0, 1)
	for act, cutoff in ipairs(campaignLevels) do
		add(act == 7 and "Epilogue complete" or "Act " .. act .. " complete", act, cutoff)
	end
	add("Select rewards by level")
	return presets
end

function af_new_build(name, classId, ascendancy)
	local ascendId
	if classId then
		local class = assert(__mainObject__.main.tree[latestTreeVersion].classes[classId], "Unknown class")
		ascendId = assert(ascendancyId(class, ascendancy))
	end
	newBuild(name)
	freshCampaign(build.configTab.input)
	build.configTab:UpdateControls()
	build.configTab:BuildModList()
	build.controls.characterLevel:SetText("1", true)
	if classId then
		selectClass(build.spec, classId, ascendId)
		build.buildFlag = true
		runCallback("OnFrame")
	end
	requireCalculated()
	recalculateSettled()
	-- Only loading a saved build starts the tree's and skills' undo history, so in PoB the
	-- first change to a new build can't be undone.
	build.spec:ResetUndo()
	build.skillsTab:ResetUndo()
	build.itemsTab:ResetUndo()
end

function af_build_url(link)
	for _, site in ipairs(buildSites.websiteList) do
		if link:match(site.matchURL) then
			local id = link:match(site.regexURL)
			if id and id:match("^[%w_%-]+$") then
				return "https://" .. site.downloadURL:gsub("%%1", id)
			end
		end
	end
	error("Unsupported build link. Paste a PoB build code instead.")
end

local planner = require("Modules.BuildExportPoE2")

local function exportSites()
	return build.importTab.controls.exportFrom.list
end

function af_export_options()
	requireCalculated()
	local tab = build.importTab
	tab:RefreshBuildPlannerSets()
	local sites = {}
	for _, site in ipairs(exportSites()) do table.insert(sites, site.label) end
	local controls = tab.controls
	local loadouts = {}
	for _, entry in ipairs(planner.GetLoadouts(build)) do
		table.insert(loadouts, {
			name = entry.name, tree = entry.specIndex, skill = entry.skillSetId, item = entry.itemSetId,
		})
	end
	return {
		loadouts = loadouts,
		sites = sites, support = controls.enablePartyExportBuffs.state,
		generated = controls.buildPlannerUseGeneratedItemText.state,
		trees = controls.buildPlannerSpec.list, tree = build.treeTab.activeSpec,
		skills = controls.buildPlannerSkillSet.list, skill = build.skillsTab.activeSkillSetId,
		items = controls.buildPlannerItemSet.list, item = build.itemsTab.activeItemSetId,
	}
end

function af_share_site(label)
	for _, site in ipairs(exportSites()) do
		if site.label == label then
			return { url = site.postUrl, fields = site.postFields, prefix = site.codeOut }
		end
	end
	error("Unknown sharing site")
end

function af_snapshot()
	requireCalculated()
	return assert(build:SaveDB("code"))
end

function af_export_xml(support)
	requireCalculated()
	local control = build.importTab.controls.enablePartyExportBuffs
	local previous = control.state
	local function setSupport(state)
		control.state = state
		control.changeFunc(state)
		af_recalc()
	end
	if previous == support then return af_snapshot() end
	local ok, xml = pcall(function()
		setSupport(support)
		return af_snapshot()
	end)
	setSupport(previous)
	assert(ok, xml)
	return xml
end

function af_planner_filename(name, tree)
	local spec = assert(build.treeTab.specList[tree], "Unknown passive tree")
	return planner.BuildPath(name, spec.treeVersion, "")
end

local function recommendUniques(entries, itemSet)
	for slot, mapping in pairs(data.buildFileInventorySlotMap) do
		local equipped = itemSet[slot]
		local item = equipped and build.itemsTab.items[equipped.selItemId]
		if item and (item.rarity == "UNIQUE" or item.rarity == "RELIC") and item.title and item.title ~= "" then
			local target
			for _, entry in ipairs(entries) do
				if entry.inventory_id == mapping.id and (entry.slot_x or 0) == (mapping.slot_x or 0) then
					target = entry
					break
				end
			end
			if not target then
				target = { inventory_id = mapping.id, slot_x = mapping.slot_x }
				table.insert(entries, target)
			end
			target.unique_name = item.title
		end
	end
end

local function plannerSelection(sets)
	local selection = { specIndex = sets.tree, skillSetId = sets.skill, itemSetId = sets.item }
	local tree, skill, item = planner.ResolveSelection(build, selection)
	assert(tree and skill and item, "Choose an available tree, skill set and item set")
	return selection, tree
end

local function plannerTable(request, selection, name)
	local root = planner.BuildTable(build, {
		name = name, author = request.author, description = request.description,
		useGeneratedItemText = request.generated,
	}, selection)
	if request.link ~= "" then root.link = request.link end
	local _, _, itemSet = planner.ResolveSelection(build, selection)
	if request.uniques and itemSet then recommendUniques(root.inventory_slots, itemSet) end
	return root
end

local function plannerProgression(request)
	local root, firstTree
	for _, stage in ipairs(request.stages) do
		local selection, tree = plannerSelection(stage)
		local part = plannerTable(request, selection, request.name)
		if not root then
			firstTree = tree
			root = { name = part.name, author = part.author, description = part.description, link = part.link,
				passives = {}, skills = {}, inventory_slots = {} }
		end
		assert(tree.treeVersion == firstTree.treeVersion and tree.curClassId == firstTree.curClassId,
			"Progression requires the same class and tree version at every stage")
		assert(not root.ascendancy or not part.ascendancy or root.ascendancy == part.ascendancy,
			"One planner file cannot contain different ascendancies")
		root.ascendancy = part.ascendancy or root.ascendancy
		local interval = { stage.first, stage.last }
		for _, field in ipairs({ "passives", "skills", "inventory_slots" }) do
			for _, entry in ipairs(part[field]) do
				entry.level_interval = interval
				for i, support in ipairs(entry.support_skills or {}) do
					if type(support) == "string" then support = { id = support } end
					support.level_interval = interval
					entry.support_skills[i] = support
				end
				table.insert(root[field], entry)
			end
		end
	end
	return root
end

local function configurePointBudget(owner, budget)
	if not budget then
		owner.savers.AtlasforgePointBudget = nil
		return
	end
	owner.savers.AtlasforgePointBudget = {
		budget = budget,
		Save = function(self, node)
			node.attrib = { passives = tostring(self.budget.passives), perWeaponSet = tostring(self.budget.per_weapon_set) }
		end,
	}
end

local function makeItemSet(tab, title, source)
	local set = tab:NewItemSet(nil, title)
	if source then
		local duplicate = copyTable(source)
		duplicate.id, duplicate.title = set.id, title
		tab.itemSets[set.id] = duplicate
	end
	return set.id
end

local function currentVariant(name)
	return { name = name, tree = build.treeTab.activeSpec, skill = build.skillsTab.activeSkillSetId,
		item = build.itemsTab.activeItemSetId, config = build.configTab.activeConfigSetId }
end

local function variantList()
	local saved = build.savers.AtlasforgeVariants
	if saved then return saved.list end
	local list, seen = {}, {}
	for _, entry in ipairs(planner.GetLoadouts(build)) do
		local sets = build:GetLoadoutByName(entry.fileName)
		if sets and sets.specId and sets.itemSetId and sets.skillSetId and sets.configSetId and not seen[entry.name] then
			seen[entry.name] = true
			table.insert(list, { name = entry.name, tree = sets.specId, skill = sets.skillSetId,
				item = sets.itemSetId, config = sets.configSetId })
		end
	end
	if #list == 0 then table.insert(list, currentVariant("Default")) end
	return list
end

local function activeVariant(v)
	local current = currentVariant()
	return v.tree == current.tree and v.item == current.item and v.skill == current.skill and v.config == current.config
end

local function rememberSelection(v)
	v.main = build.mainSocketGroup
	v.calculator = build.calcsTab.input.skill_number
	v.level = build.characterLevelAutoMode and 0 or build.characterLevel
	local settings = build.savers.AtlasforgePointBudget
	v.passives = settings and settings.budget.passives
	v.perWeaponSet = settings and settings.budget.per_weapon_set
end

local function saveVariants(list)
	build.savers.AtlasforgeVariants = {
		list = list,
		Save = function(self, node)
			for _, variant in ipairs(self.list) do
				if activeVariant(variant) then rememberSelection(variant) end
				local attrs = {}
				for key, value in pairs(variant) do attrs[key] = tostring(value) end
				table.insert(node, { elem = "Variant", attrib = attrs })
			end
		end,
	}
end

local function validateRange(list, first, last, except)
	if not first and not last then return end
	assert(first and last and first >= 1 and last <= 100 and first <= last and first % 1 == 0 and last % 1 == 0,
		"Enter a level range between 1 and 100")
	for _, v in ipairs(list) do
		assert(v == except or not v.first or last < v.first or first > v.last, "Level range overlaps " .. v.name)
	end
end

local function loadVariants(section)
	local list = {}
	for _, node in ipairs(section) do
		if node.elem == "Variant" then
			local a = node.attrib
			local v = { name = a.name, first = tonumber(a.first), last = tonumber(a.last), tree = tonumber(a.tree),
				item = tonumber(a.item), skill = tonumber(a.skill), config = tonumber(a.config),
				main = tonumber(a.main), calculator = tonumber(a.calculator), level = tonumber(a.level),
				passives = tonumber(a.passives), perWeaponSet = tonumber(a.perWeaponSet) }
			for _, key in ipairs({ "level", "main", "calculator", "passives", "perWeaponSet" }) do
				local n = v[key]
				assert(not a[key] or (n and n >= 0 and n <= 4294967295 and n % 1 == 0), "Invalid variant setting")
			end
			assert((not v.level or v.level <= 100) and (not v.passives or v.perWeaponSet), "Invalid variant limits")
			assert(v.name and build.treeTab.specList[v.tree] and build.itemsTab.itemSets[v.item]
				and build.skillsTab.skillSets[v.skill] and build.configTab.configSets[v.config], "Invalid variant sets")
			validateRange(list, v.first, v.last)
			table.insert(list, v)
		end
	end
	if #list > 0 then saveVariants(list) end
end

local function checkVariantSet(key, id)
	local saved = build.savers.AtlasforgeVariants
	for _, v in ipairs(saved and saved.list or {}) do
		assert(v[key] ~= id, "This set belongs to variant " .. v.name .. ". Remove the variant first.")
	end
end

local function orderedVariants()
	local list = {}
	for _, v in ipairs(variantList()) do table.insert(list, copyTable(v)) end
	table.sort(list, function(a, b)
		if a.first == b.first then return a.name < b.name end
		return (a.first or 101) < (b.first or 101)
	end)
	local base, asc, ascName
	for _, v in ipairs(list) do
		local spec = build.treeTab.specList[v.tree]
		if v.first then
			base = base or spec
			local current = spec.curAscendClassId ~= 0 and spec.curAscendClassId or nil
			v.combined = spec.treeVersion == base.treeVersion and spec.curClassId == base.curClassId
				and (not asc or not current or asc == current)
			if v.combined then
				if current then asc, ascName = current, spec.curAscendClassName end
			elseif spec.treeVersion ~= base.treeVersion then
				v.separate_reason = "Tree " .. spec.treeVersion .. " differs from " .. base.treeVersion
			elseif spec.curClassId ~= base.curClassId then
				v.separate_reason = spec.curClassName .. " differs from " .. base.curClassName
			else
				v.separate_reason = spec.curAscendClassName .. " differs from " .. ascName
			end
		else
			v.combined = false
		end
		v.active = activeVariant(v)
	end
	return list
end

function af_variants()
	local list = {}
	for _, v in ipairs(orderedVariants()) do
		table.insert(list, { name = v.name, first = v.first, last = v.last, active = v.active, combined = v.combined,
			tree = v.tree, skill = v.skill, item = v.item, separate_reason = v.separate_reason })
	end
	return list
end

local function duplicateSetup(source, name, tree, items, skills, config)
	local target = { name = name, tree = tree }
	local gear, gems, settings = build.itemsTab, build.skillsTab, build.configTab
	target.item = makeItemSet(gear, name, items and gear.itemSets[source.item])
	target.skill = (skills and gems:CopySkillSet(source.skill, name) or gems:NewSkillSet(nil, name)).id
	target.config = (config and settings:CopyConfigSet(source.config, name) or settings:NewConfigSet(nil, name)).id
	if not config then freshCampaign(settings.configSets[target.config].input) end
	if skills then target.main, target.calculator = source.main, source.calculator end
	if config then target.passives, target.perWeaponSet = source.passives, source.perWeaponSet end
	target.level = source.level or 0
	return target
end

local captureImportedPoints

function af_edit_variant(edit)
	requireCalculated()
	local list = variantList()
	local index, target
	for i, v in ipairs(list) do
		if activeVariant(v) then rememberSelection(v) end
		if v.name == (edit.previous or edit.name) then index, target = i, v end
	end
	if edit.kind == "remove" then
		assert(target and #list > 1, "Keep at least one variant")
		table.remove(list, index)
		if activeVariant(target) then target = list[1] else target = nil end
	elseif edit.kind == "select" then
		assert(target, "Unknown variant")
	else
		local name = edit.name:match("^%s*(.-)%s*$")
		assert(name ~= "" and not name:find("[{}%c]"), "Enter a name without braces or control characters")
		local adding = edit.kind == "add" or edit.kind == "create"
		assert(adding or target, "Unknown variant")
		for _, v in ipairs(list) do
			assert((not adding and v == target) or v.name:lower() ~= name:lower(), "Variant name already in use")
		end
		local first, last = tonumber(edit.first), tonumber(edit.last)
		validateRange(list, first, last, target)
		if adding then
			local source
			for _, v in ipairs(list) do
				if edit.source and v.name == edit.source or not edit.source and activeVariant(v) then source = v end
			end
			assert(source, "Choose a source variant")
			local trees = build.treeTab
			local original = trees.specList[source.tree]
			if edit.copy or edit.tree then
				trees:CopyTree(source.tree, name)
			else
				local spec = new("PassiveSpec"):PassiveSpec(build, original.treeVersion)
				spec.title = name
				selectClass(spec, original.curClassId, original.curAscendClassId)
				table.insert(trees.specList, spec)
			end
			target = duplicateSetup(source, name, #trees.specList, edit.copy or edit.items, edit.copy or edit.skills, edit.copy or edit.config)
			if not (edit.copy or edit.tree) then target.level = 1 end
			table.insert(list, target)
		end
		target.name, target.first, target.last = name, first, last
		if not adding then target = nil end
	end
	saveVariants(list)
	build.modFlag = true
	if target then
		build:SetActiveLoadout({ specId = target.tree, skillSetId = target.skill, itemSetId = target.item, configSetId = target.config })
		configurePointBudget(build, target.passives and { passives = target.passives, per_weapon_set = target.perWeaponSet })
		build.mainSocketGroup = target.main or 1
		build.calcsTab.input.skill_number = target.calculator or 1
		if target.level then
			build.characterLevelAutoMode = target.level == 0
			if target.level > 0 then
				build.characterLevel = target.level
				build.controls.characterLevel:SetText(tostring(target.level))
			end
		end
		recalculateSettled()
		captureImportedPoints()
		build.itemsTab:ResetUndo()
		build.skillsTab:ResetUndo()
		if edit.kind == "add" or edit.kind == "create" then build.spec:ResetUndo() end
	end
end

function af_planner_files(request)
	requireCalculated()
	local files, paths = {}, {}
	local function add(path, root)
		assert(not paths[path:lower()], "Two loadouts would write to " .. path)
		paths[path:lower()] = true
		local contents = assert(require("dkjson").encode(root, { indent = true, level = 0 }))
		table.insert(files, { path = path, contents = contents })
	end
	if request.guide or type(request.variant) == "string" then
		local stages = {}
		for _, v in ipairs(orderedVariants()) do
			if request.guide and v.combined then
				table.insert(stages, v)
			elseif request.guide or v.name == request.variant then
				local selection, spec = plannerSelection(v)
				local path = planner.LoadoutPath(request.path, v.name, spec.treeVersion)
				add(path, plannerTable(request, selection, request.name .. " - " .. v.name))
			end
		end
		if #stages > 0 then
			request.stages = stages
			add(request.path, plannerProgression(request))
		end
		assert(#files > 0, "Unknown variant")
	elseif request.all then
		for _, loadout in ipairs(planner.GetLoadouts(build)) do
			local spec = planner.ResolveSelection(build, loadout)
			local path = planner.LoadoutPath(request.path, loadout.fileName, spec and spec.treeVersion)
			add(path, plannerTable(request, loadout, request.name .. " - " .. loadout.name))
		end
		assert(#files > 0, "No loadouts to export")
	elseif #request.stages > 0 then
		add(request.path, plannerProgression(request))
	else
		add(request.path, plannerTable(request, plannerSelection(request), request.name))
	end
	return files
end

local function separateVariantSets()
	local list = variantList()
	local changed = false
	local copies = {
		item = function(v) return makeItemSet(build.itemsTab, v.name, build.itemsTab.itemSets[v.item]) end,
		skill = function(v) return build.skillsTab:CopySkillSet(v.skill, v.name).id end,
		config = function(v) return build.configTab:CopyConfigSet(v.config, v.name).id end,
		tree = function(v) return build.treeTab:CopyTree(v.tree, v.name).id end,
	}
	if not build.savers.AtlasforgeVariants then
		local titles, used = {}, { tree = {}, item = {}, skill = {}, config = {} }
		for _, v in ipairs(list) do
			titles[v.name] = true
			for k in pairs(used) do used[k][v[k]] = true end
		end
		local function include(key, id, label)
			if used[key][id] then return end
			local name, n = label or "Default", 1
			while titles[name] do
				n = n + 1
				name = (label or "Default") .. " " .. n
			end
			local v = currentVariant(name)
			v[key] = id
			table.insert(list, v)
			titles[name], changed = true, true
		end
		for i, spec in ipairs(build.treeTab.specList) do include("tree", i, spec.title) end
		for _, key in ipairs({ "item", "skill", "config" }) do
			local tab = key == "config" and build.configTab or build[key .. "sTab"]
			for _, id in ipairs(tab[key .. "SetOrderList"]) do include(key, id, tab[key .. "Sets"][id].title) end
		end
	end
	local active
	for _, v in ipairs(list) do if activeVariant(v) then active = v; break end end
	if not active then
		local name, n = "Current", 1
		for _, v in ipairs(list) do if v.name == name then n = n + 1; name = "Current " .. n end end
		active = currentVariant(name)
		table.insert(list, active)
		changed = true
	end
	for key, duplicate in pairs(copies) do
		local used = { [active[key]] = true }
		for _, v in ipairs(list) do
			if v ~= active and used[v[key]] then v[key], changed = duplicate(v), true end
			used[v[key]] = true
		end
	end
	if changed then
		saveVariants(list)
		build:SyncLoadouts()
	end
end

local function migrateCampaign()
	for _, variant in ipairs(variantList()) do
		local spec = build.treeTab.specList[variant.tree]
		local input = build.configTab.configSets[variant.config].input
		-- 0.26 omitted checked stat rewards from XML. Only infer them for old
		-- saves with quest history, never for a native tree or a new empty build.
		local legacy = input.atlasforgeQuestPointsConfigured
		for _, reward in ipairs(campaign) do
			local value = input[reward.id]
			if (reward.node and value == false) or (reward.choice and value and value ~= "None") then legacy = true end
		end
		for _, node in pairs(spec.allocNodes) do
			if node.isQuestReward then legacy = false; break end
		end
		legacy = legacy and not input.wraeforgeTreeRewards
		for _, reward in ipairs(campaign) do
			local value = input[reward.id]
			if legacy and reward.node and not reward.choice and value == nil then value = true end
			local node = questNode(spec, reward)
			if node and node.alloc then
				input[reward.id] = nil
			elseif value and value ~= "None" then
				setReward(spec, input, reward, value)
			end
		end
		input.wraeforgeTreeRewards = true
		spec:ResetUndo()
	end
	build.configTab:BuildModList()
	recalculateSettled()
end

function af_load_xml(xmlText, name)
	loadBuildFromXML(xmlText, name or "Imported build")
	requireCalculated()
	for _, section in ipairs(build.xmlSectionList) do
		if section.elem == "AtlasforgeVariants" then
			loadVariants(section)
		elseif section.elem == "AtlasforgePointBudget" then
			local function read(key)
				local value = tonumber(section.attrib and section.attrib[key])
				assert(value and value >= 0 and value <= 4294967295 and value % 1 == 0, "Invalid saved point budget")
				return value
			end
			configurePointBudget(build, { passives = read("passives"), per_weapon_set = read("perWeaponSet") })
		end
	end
	separateVariantSets()
	migrateCampaign()
	captureImportedPoints()
	build.skillsTab:ResetUndo()
	build.itemsTab:ResetUndo()
end

-- Forces a full recalculation, as PoB does after any change.
function af_recalc()
	requireCalculated()
	build.skillsTab:UpdateGlobalGemCountAssignments()
	build.buildFlag = true
	runCallback("OnFrame")
	settleSkills()
end

local function hexColor(code)
	local hex = type(code) == "string" and code:match("^%^x(%x%x%x%x%x%x)")
	return hex and "#" .. hex or nil
end

local function calcHint(write)
	local lines = {}
	local tip = {}
	function tip:AddLine(_, text)
		table.insert(lines, stripColors(text))
	end
	function tip:AddSeparator()
		table.insert(lines, "")
	end
	write(tip)
	return table.concat(lines, "\n")
end

local function calcSource(source, key)
	local text = source[key] or ""
	local node = source[key .. "Node"]
	local hint, item
	if node then
		hint = stripColors(table.concat(node.sd or {}, "\n"))
	elseif key == "sourceLabel" and source.item then
		item = source.item.id
	elseif key == "sourceName" and source.source == "Item" and source.mod then
		item = tonumber(source.mod.source:match("Item:(%d+)"))
	elseif key == "source" and source.sourceTooltip then
		hint = calcHint(source.sourceTooltip)
	end
	return { text = stripColors(text), color = hexColor(text), item = item, hint = hint }
end

-- PoB's escape colours: ^0-^9 are SimpleGraphic's fixed palette, ^xRRGGBB any colour.
local digitColors = {
	["0"] = "#000000", ["1"] = "#ff0000", ["2"] = "#00ff00", ["3"] = "#0000ff", ["4"] = "#ffff00",
	["5"] = "#ff00ff", ["6"] = "#00ffff", ["7"] = "#ffffff", ["8"] = "#b3b3b3", ["9"] = "#666666",
}

-- One line of tooltip text as runs of colour. `color` is the colour the line starts in, as
-- Tooltip:AddLine carries it over from the wrapped line before; returns the colour it ends in.
local function colorRuns(text, color)
	local runs = { }
	local pos = 1
	while pos <= #text do
		local hex = text:match("^%^x(%x%x%x%x%x%x)", pos)
		local digit = not hex and text:match("^%^(%d)", pos)
		if hex then
			color = "#" .. hex:lower()
			pos = pos + 8
		elseif digit then
			color = digitColors[digit]
			pos = pos + 2
		else
			local stop = text:find("%^[x%d]", pos + 1) or (#text + 1)
			local piece = text:sub(pos, stop - 1)
			if #runs > 0 and runs[#runs].color == color then
				runs[#runs].text = runs[#runs].text .. piece
			else
				table.insert(runs, { text = piece, color = color })
			end
			pos = stop
		end
	end
	return runs, color
end

local function calcDetails(tab, cell, actor)
	local result = {}
	local breakdown = tab.controls.breakdown
	breakdown:SetBreakdownData(cell, false, actor)
	if breakdown.shown then
		for _, section in ipairs(breakdown.sectionList) do
			local detail = {
				title = stripColors(section.label or ""),
				lines = {}, columns = {}, rows = {},
				footer = stripColors(section.footer or ""), radius = section.radius,
			}
			for _, line in ipairs(section.lines or {}) do
				table.insert(detail.lines, (colorRuns(formatNumSep(line), digitColors["7"])))
			end
			local keys = {}
			for _, column in ipairs(section.colList or {}) do
				if column.width then
					table.insert(keys, column.key)
					table.insert(detail.columns, stripColors(column.label))
				end
			end
			for _, source in ipairs(section.rowList or {}) do
				local row = {}
				for _, key in ipairs(keys) do
					table.insert(row, calcSource(source, key))
				end
				table.insert(detail.rows, row)
			end
			table.insert(result, detail)
		end
	end
	breakdown:SetBreakdownData()
	return result
end

local function calcControls(tab, change, value)
	local build = tab.build
	local section = tab.sectionList[1]
	section.controls.showMinion.state = tab.input.showMinion
	section:updateFunc()
	local controls = {}
	for _, row in ipairs(section.subSection[1].data) do
		local id = row[1].controlName
		local control = row[1].control
		if id and (not change or id == change) and control.shown and tab:CheckFlag(row) then
			local field = { id = id, label = stripColors(row.label):gsub("Socket Group", "Skill group"), options = {}, hints = {}, library = {}, value = "" }
			local editing = change == id
			if id == "mainSkillMinionLibrary" or id == "mainSkillBeastLibrary" then
				local beast = id == "mainSkillBeastLibrary"
				local list = beast and build.beastList or build.spectreList
				local selected = {}
				for i, key in ipairs(list) do selected[key] = i end
				for key in pairs(build.data.spectres) do
					local minion = build.data.minions[key]
					if not beast or minion.monsterCategory == "Beast" then
						if editing and key == value then
							if selected[key] then table.remove(list, selected[key]) else table.insert(list, key) end
							return
						end
						table.insert(field.library, {
							id = key, name = minion.name, category = minion.monsterCategory or "",
							selected = selected[key] ~= nil,
							recommended = not not (minion.extraFlags and minion.extraFlags[beast and "recommendedBeast" or "recommendedSpectre"]),
						})
					end
				end
				table.sort(field.library, function(a, b) return a.name < b.name end)
			elseif id == "showMinion" then
				field.value = tostring(not not control.state)
				if editing then
					assert(value == "true" or value == "false", "Invalid minion setting")
					control.changeFunc(value == "true")
					return
				end
			elseif control.list then
				for index, option in ipairs(control.list) do
					table.insert(field.options, stripColors(type(option) == "table" and option.label or option))
					local group = id == "mainSocketGroup" and build.skillsTab.socketGroupList[index]
					if group and not change then
						table.insert(field.hints, calcHint(function(tip) build.skillsTab:AddSocketGroupTooltip(tip, group) end))
					end
				end
				field.value = tostring(control.selIndex or 1)
				if editing then
					local index = tonumber(value)
					assert(#field.options > 1 and control.list[index], "Invalid calculation choice")
					control:SetSel(index)
					return
				end
			else
				field.value = control.buf
				if editing then
					assert(value:match("^%d*$") and #value <= 9, "Invalid count")
					control.changeFunc(value)
					return
				end
			end
			table.insert(controls, field)
		end
	end
	assert(not change, "Calculation option unavailable")
	return controls
end

function af_edit_calcs(change, value)
	requireCalculated()
	if change == "matchSidebar" then
		local index = build.mainSocketGroup
		local group = assert(build.skillsTab.socketGroupList[index], "Choose a sidebar skill first.")
		build.calcsTab.input.skill_number = index
		group.mainActiveSkillCalcs = group.mainActiveSkill or 1
		local active = group.displaySkillList and group.displaySkillList[group.mainActiveSkillCalcs]
		local source = active and active.activeEffect.srcInstance
		if source then
			source.statSetCalcs = source.statSet and copyTable(source.statSet)
			source.skillPartCalcs = source.skillPart
			source.skillStageCountCalcs = source.skillStageCount
			source.skillMineCountCalcs = source.skillMineCount
		end
	else
		calcControls(build.calcsTab, change, value)
	end
	af_recalc()
end

function af_calculations(owner)
	requireCalculated()
	local tab = (owner or build).calcsTab
	local actor = tab.input.showMinion and tab.calcsEnv.minion or tab.calcsEnv.player
	local result = { controls = calcControls(tab), sections = {} }
	for _, section in ipairs(tab.sectionList) do
		if tab:CheckFlag(section) then
			local parts = {}
			local hasRows = false
			for _, sub in ipairs(section.subSection) do
				local rows = {}
				for _, data in ipairs(sub.data) do
					if data[1] and not data[1].controlName and tab:CheckFlag(data) then
						local cells = {}
						for _, cell in ipairs(data) do
							local visible = cell.format and tab:CheckFlag(cell)
							table.insert(cells, {
								value = visible and stripColors(formatCalcStr(cell.format, actor, cell)) or "",
								color = hexColor(cell.format),
								details = visible and #cell > 0 and calcDetails(tab, cell) or {},
							})
						end
						hasRows = true
						table.insert(rows, { label = stripColors(data.label or ""), color = hexColor(data.color or data.label), cells = cells })
					end
				end
				if #rows > 0 or sub.data.extra then
					table.insert(parts, {
						title = stripColors(sub.label), collapsed = not not sub.collapsed,
						summary = stripColors(formatCalcStr(sub.data.extra or "", actor)), rows = rows,
					})
				end
			end
			if hasRows then
				table.insert(result.sections, { id = section.id, group = section.group, parts = parts })
			end
		end
	end
	return result
end

local function unavailableReason(skill, reason)
	local effect = skill and skill.activeEffect
	local gem = effect and effect.srcInstance and effect.srcInstance.gemData
	local requirements = gem and gem.weaponRequirements
	local incompatible = reason and reason:find("weapon", 1, true) and reason:find("usable", 1, true)
	if requirements and requirements ~= "" and (not reason or incompatible) then
		return gem.name .. " requires " .. requirements:gsub(",%s*", " or ") .. "."
	end
	return reason or "This skill can't be used with the current equipment."
end

local function sidebarDetails(stat)
	local key = build:GetStatBreakdownKey(stat, "player")
	if not key then return {} end
	local ignored
	if stat.ignoredSections then
		ignored = {}
		for _, label in ipairs(stat.ignoredSections) do ignored[label] = true end
	end
	local cell = build:GetSidebarBreakdown(key, stat.modNames, ignored, "player")
	return calcDetails(build, cell, "player")
end

function af_stats()
	requireCalculated()
	local output = build.calcsTab.mainOutput
	local player = build.calcsTab.mainEnv and build.calcsTab.mainEnv.player
	local mainSkill = player and player.mainSkill
	local skillFlags = mainSkill and mainSkill.activeEffect and mainSkill.activeEffect.statSet
		and mainSkill.activeEffect.statSet.skillFlags or { }

	local result = { character = { }, display = { }, output = { } }

	result.character.level = build.characterLevel
	if build.spec then
		result.character.class_name = build.spec.curClassName
		local ascendancy = build.spec.curAscendClassName
		if ascendancy and ascendancy ~= "None" then
			result.character.ascendancy = ascendancy
		end
	end
	if mainSkill and mainSkill.activeEffect and mainSkill.activeEffect.grantedEffect then
		result.character.main_skill = mainSkill.activeEffect.grantedEffect.name
	end
	if skillFlags.disable then
		result.character.main_skill_disabled = unavailableReason(mainSkill, mainSkill.disableReason)
	end

	-- The sidebar stats, using the same visibility rules as PoB's sidebar.
	local seen = { }
	local group = 0
	for _, stat in ipairs(build.displayStats or { }) do
		local flagOk = (not stat.flag or skillFlags[stat.flag]) and not (stat.notFlag and skillFlags[stat.notFlag])
		if next(stat) == nil then
			-- An empty entry is PoB's separator between stat groups.
			group = group + 1
		elseif stat.stat and not stat.hideStat and flagOk then
			local key = stat.stat .. (stat.childStat or "")
			local value = output[stat.stat]
			if stat.childStat and type(value) == "table" then
				value = value[stat.childStat]
			end
			if isFinite(value) and not seen[key] then
				local visible
				if stat.condFunc then
					local ok, res = pcall(stat.condFunc, value, output)
					visible = ok and res
				else
					visible = value ~= 0
				end
				if visible then
					seen[key] = true
					table.insert(result.display, {
						key = key,
						details = sidebarDetails(stat),
						label = stripColors(stat.label or stat.stat),
						value = value,
						fmt = stat.fmt,
						-- How PoB scales the raw value for display (the value itself stays raw).
						scale = (stat.pc and "percent") or (stat.mod and "modifier") or nil,
						group = group,
						-- PoB's game colour for the label (life red, fire orange...), as #RRGGBB.
						color = hexColor(stat.color),
					})
				end
			end
		end
	end

	-- Every numeric top-level output value, for reference tests and the MCP server.
	for key, value in pairs(output) do
		if type(key) == "string" and isFinite(value) then
			result.output[key] = value
		end
	end

	return result
end

local function nodeIds(list)
	local ids = { }
	for _, id in ipairs(list or { }) do
		table.insert(ids, id)
	end
	return ids
end

-- A node as PassiveTreeView draws it: an icon (greyed until allocated), a frame per state and
-- a glow behind it. Sizes are half extents in tree units, as PoB's DrawAsset uses them.
local function treeNode(tree, id, node)
	local target = node.targetSize or { }
	local stats = { }
	for _, line in ipairs(node.sd or { }) do
		table.insert(stats, stripColors(line))
	end
	local entry = {
		id = id,
		x = node.x,
		y = node.y,
		kind = node.type,
		name = node.dn or "",
		stats = stats,
		ascendancy = node.ascendancyName,
		radius = node.size or (target.overlay and target.overlay.width) or target.width or 0,
		unlock = nodeIds(node.unlockConstraint and node.unlockConstraint.nodes),
		icon = node.icon,
		icon_size = target.width or 0,
		frame_size = (target.overlay and target.overlay.width) or target.width or 0,
		effect = node.activeEffectImage,
		effect_size = target.effect and target.effect.width or 0,
	}
	if node.overlay then
		entry.frames = { unalloc = node.overlay.unalloc, path = node.overlay.path, alloc = node.overlay.alloc }
	end
	if node.type == "ClassStart" then
		entry.icon, entry.frames = nil, nil
	elseif node.type == "AscendClassStart" then
		local middle = "AscendancyMiddle"
		if node.ascendancyName and tree.secondaryAscendNameMap and tree.secondaryAscendNameMap[node.ascendancyName] then
			middle = "Azmeri" .. middle
		end
		entry.icon, entry.frames = nil, { unalloc = middle, path = middle, alloc = middle }
	elseif node.type == "Socket" or node.containJewelSocket then
		entry.icon = nil
		entry.frame_size = target.width or entry.frame_size
	end
	return entry
end

local function classArt(tree, classId, class)
	local entry = { id = classId, name = class.name, start_node = class.startNodeId, ascendancies = { } }
	local bg = class.background
	if bg then
		entry.background = {
			sprite = bg.image,
			x = bg.x * tree.scaleImage,
			y = bg.y * tree.scaleImage,
			size = bg.width,
			ring_sprite = "BGTree",
			ring_size = bg.bg and bg.bg.width or 0,
			active_sprite = "BGTreeActive",
			active_size = bg.active and bg.active.width or 0,
		}
	end
	for ascendId, ascend in pairs(class.classes or { }) do
		if ascendId ~= 0 and ascend.background then
			table.insert(entry.ascendancies, {
				id = ascend.id or ascend.name,
				sprite = ascend.background.image,
				x = ascend.background.x * tree.scaleImage,
				y = ascend.background.y * tree.scaleImage,
				size = ascend.background.width,
				replace = ascend.replace,
				replace_by = ascend.replaceBy,
			})
		end
	end
	return entry
end

-- The passive tree as PoB's PassiveTreeView draws it, so a canvas outside PoB can draw it the
-- same way. Positions and sizes are tree units (y down). Sprites are regions of sheets and
-- images are whole files, both in TreeData/<version>/. Connectors are PoB's textured link
-- quads, one per line state.
local function treeOwner(other)
	if other then return assert(build.compareTab:GetActiveCompare(), "No comparison selected") end
	return build
end

function af_tree(other, latest)
	if not latest then requireCalculated() end
	local tree = latest and __mainObject__.main.tree[latestTreeVersion] or treeOwner(other).spec.tree
	local result = {
		version = tree.treeVersion,
		nodes = { },
		connectors = { },
		sprites = { },
		images = { },
		classes = { },
		decorations = { },
	}

	for id, node in pairs(tree.nodes) do
		if node.x and node.group and not node.isProxy and not node.group.isProxy then
			if node.type ~= "OnlyImage" then
				table.insert(result.nodes, treeNode(tree, id, node))
			elseif node.activeEffectImage then
				table.insert(result.decorations, {
					x = node.x,
					y = node.y,
					sprite = node.activeEffectImage,
					size = node.targetSize and node.targetSize.width or 0,
					unlock = nodeIds(node.unlockConstraint and node.unlockConstraint.nodes),
				})
			end
		end
	end

	for _, connector in ipairs(tree.connectors or { }) do
		local quads = { }
		for state, vert in pairs(connector.vert or { }) do
			quads[state] = { vert[1], vert[2], vert[3], vert[4], vert[5], vert[6], vert[7], vert[8] }
		end
		local c = connector.c
		table.insert(result.connectors, {
			a = connector.nodeId1,
			b = connector.nodeId2,
			ascendancy = connector.ascendancyName,
			art = connector.connectionArt .. connector.type,
			uv = { c[9], c[10], c[11], c[12], c[13], c[14], c[15], c[16] },
			quads = quads,
		})
	end

	for sheet, entries in pairs(tree.spriteCoords or { }) do
		for name, coords in pairs(entries) do
			local sprite = tree.spriteMap[name]
			if sprite then
				result.sprites[name] = {
					file = sheet,
					u0 = sprite[1],
					v0 = sprite[2],
					u1 = sprite[3],
					v1 = sprite[4],
					w = coords.w,
					h = coords.h,
				}
			end
		end
	end
	-- The desktop protocol packs DDS array layers into a row-major PNG sheet.
	-- Disabled icons share names with the full-colour icons the renderer tints.
	for sheet, entries in pairs(tree.ddsCoords or {}) do
		local width, height, layers, cols, rows = treeSheetInfo("TreeData/" .. tree.treeVersion .. "/" .. sheet)
		for name, coords in pairs(entries) do
			if not result.sprites[name] or sheet:match("^skills_") then
				local x, y, w, h, layer = 0, 0, width, height, coords
				if type(coords) == "table" then x, y, w, h, layer = unpack(coords) end
				assert(layer >= 1 and layer <= layers and x >= 0 and y >= 0 and w > 0 and h > 0
					and x + w <= width and y + h <= height, "Invalid DDS region: " .. name)
				local col, row = (layer - 1) % cols, math.floor((layer - 1) / cols)
				result.sprites[name] = {
					file = sheet, w = w, h = h,
					u0 = (col + x / width) / cols, v0 = (row + y / height) / rows,
					u1 = (col + (x + w) / width) / cols, v1 = (row + (y + h) / height) / rows,
				}
			end
		end
	end
	for name, asset in pairs(tree.assets or { }) do
		if type(asset[1]) == "string" then
			result.images[name] = asset[1]
		end
	end
	for classId, class in pairs(tree.classes) do
		table.insert(result.classes, classArt(tree, classId, class))
	end

	return result
end

local function earnedQuestPoints()
	local points = 0
	for _, reward in ipairs(campaign) do
		if reward.points and build.configTab.input[reward.id] == true then points = points + reward.points end
	end
	return points
end

local function pointAvailability(points, mode)
	local left = points.level_limit - points.passives.used
	if mode == 0 then return math.max(0, left) end
	local set = assert(points.weapon_sets[mode], "Weapon set unavailable")
	local highest = 0
	for _, other in ipairs(points.weapon_sets) do highest = math.max(highest, other.used) end
	return math.max(0, math.min(points.set_limit - set.used, left + highest - set.used))
end

-- PoB's points counter from its top bar (Build:EstimatePlayerProgress), read from the text PoB
-- shows rather than worked out again: "used / max" for passives, each weapon set and the
-- ascendancy, and the tooltip's estimate of level and progress.
local function suggestedCampaign(level, minimum)
	if not minimum then return end
	local match
	for _, preset in ipairs(campaignPresets(campaign, level)) do
		if preset.level and preset.points >= minimum then
			if match and preset.level > level then break end
			match = preset.name
		end
	end
	return match
end

local function passivePoints(capture)
	local display = build.controls and build.controls.pointDisplay
	if not (display and display.str) then
		return nil
	end
	local counts = { }
	for used, max in stripColors(display.str):gmatch("(%-?%d+)%s*/%s*(%-?%d+)") do
		table.insert(counts, { used = tonumber(used), max = tonumber(max) })
	end
	if #counts < 2 then
		return nil
	end
	local weaponSets = { }
	for i = 2, #counts - 1 do
		local code = colorCodes["WEAPONSET" .. (i - 1)]
		counts[i].color = code and code:match("^%^x%x%x%x%x%x%x$") and ("#" .. code:sub(3)) or nil
		table.insert(weaponSets, counts[i])
	end
	local req = stripColors(display.req or "")
	local warnings = { }
	for _, line in ipairs(build.controls.warnings and build.controls.warnings.lines or { }) do
		table.insert(warnings, stripColors(line))
	end
	local levelPoints = build.characterLevel - 1
	local questPoints = earnedQuestPoints()
	local extra = tonumber(req:match("Extra Skillpoints: (%-?%d+)")) or 0
	local bonus = build.calcsTab.mainOutput.PassivePointsToWeaponSetPoints or 0
	local ceiling = math.max(0, counts[1].max - (100 - build.characterLevel))
	local settings = build.savers.AtlasforgePointBudget
	local input = build.configTab.input
	local minimum
	if not settings and not input.atlasforgeQuestPointsConfigured and questPoints == 0 then
		local maximum = math.max(0, ceiling - levelPoints - extra)
		minimum = tonumber(input.atlasforgeImportedQuestMinimum)
		if capture and not minimum then
			-- Freeze the lower bound on import so later tree edits cannot grant more points.
			minimum = math.max(0, counts[1].used - levelPoints - extra)
			for _, set in ipairs(weaponSets) do minimum = math.max(minimum, set.used - bonus) end
			input.atlasforgeImportedQuestMinimum = tostring(math.min(minimum, maximum))
		end
		if minimum then minimum = math.max(0, math.min(math.floor(minimum), maximum)) end
	end
	local budgetPoints = minimum or questPoints
	local levelLimit = math.max(0, levelPoints + budgetPoints + extra)
	local setLimit = math.max(0, math.min(budgetPoints + bonus, levelLimit))
	if settings then
		levelLimit = math.min(settings.budget.passives, ceiling)
		setLimit = math.min(settings.budget.per_weapon_set, weaponSets[1].max, levelLimit)
	end
	local points = {
		manual_budget = settings and settings.budget,
		imported_quest_minimum = minimum,
		suggested_campaign = suggestedCampaign(build.characterLevel, minimum),
		level_points = levelPoints, quest_points = questPoints, automatic_level = build.characterLevelAutoMode == true,
		passive_ceiling = ceiling,
		active_weapon_set = build.calcsTab.mainEnv.weaponSet,
		level_limit = levelLimit,
		set_limit = setLimit,
		passives = counts[1],
		weapon_sets = weaponSets,
		ascendancy = counts[#counts],
		required_level = tonumber(req:match("Required Level: (%d+)")),
		progress = req:match("Act: ([^\n]+)"),
		extra_points = extra,
		warnings = warnings,
	}
	points.available = pointAvailability(points, 0)
	points.set_available = pointAvailability(points, points.active_weapon_set)
	points.joint_available = math.max(points.available, pointAvailability(points, 1), pointAvailability(points, 2))
	return points
end

captureImportedPoints = function()
	passivePoints(true)
end

-- Which nodes the current build has allocated. `weapon_set` is PoE2's weapon-set passive
-- points: 0 for the shared tree, 1 or 2 for nodes that only count with that weapon set.
function af_allocation(owner)
	requireCalculated()
	local spec = (owner or build).spec
	local result = {
		version = spec.tree.treeVersion,
		class_id = spec.curClassId,
		ascendancy = spec.curAscendClassBaseName ~= "None" and spec.curAscendClassBaseName or nil,
		nodes = { },
		points = not owner and passivePoints() or nil,
		can_undo = spec.undo[2] ~= nil,
		can_redo = spec.redo[1] ~= nil,
	}
	for id, node in pairs(spec.allocNodes) do
		local entry = { id = id, weapon_set = node.allocMode or 0 }
		local override = spec.hashOverrides[id]
		if override then
			local stats = { }
			for _, line in ipairs(override.sd or { }) do
				table.insert(stats, stripColors(line))
			end
			entry.chosen = { name = override.dn, stats = stats, icon = override.icon }
		end
		table.insert(result.nodes, entry)
	end
	return result
end

-- PoB's CompareStatList, returning the changes instead of writing tooltip lines: each display
-- stat that differs, formatted as PoB formats it ("+15", "+4.9%"), and whether it is a gain.
local function statChanges(statList, actor, baseOutput, compareOutput, nodeCount, minion)
	local changes = { }
	if not (actor and baseOutput and compareOutput) then
		return changes
	end
	local skillFlags = actor.mainSkill and actor.mainSkill.activeEffect and actor.mainSkill.activeEffect.statSet
		and actor.mainSkill.activeEffect.statSet.skillFlags or { }
	for _, stat in ipairs(statList or { }) do
		if stat.stat and (not stat.flag or skillFlags[stat.flag]) and not stat.childStat and stat.stat ~= "SkillDPS" then
			local after = compareOutput[stat.stat] or 0
			local before = baseOutput[stat.stat] or 0
			local diff = after - before
			if stat.stat == "FullDPS" and not compareOutput[stat.stat] then
				diff = 0
			end
			if (diff > 0.001 or diff < -0.001)
				and (not stat.condFunc or stat.condFunc(after, compareOutput) or stat.condFunc(before, baseOutput)) then
				local scale = (stat.pc or stat.mod) and 100 or 1
				local change = {
					label = stripColors(stat.label or stat.stat),
					color = hexColor(stat.color),
					change = formatNumSep(string.format("%+" .. stat.fmt, diff * scale)),
					better = (stat.lowerIsBetter and diff < 0) or (not stat.lowerIsBetter and diff > 0),
					minion = minion,
				}
				if stat.compPercent and after ~= 0 and before ~= 0 then
					change.percent = string.format("%+.1f%%", after / before * 100 - 100)
				end
				if nodeCount then
					change.per_point = formatNumSep(string.format("%+" .. stat.fmt, diff * scale / nodeCount))
				end
				table.insert(changes, change)
			end
		end
	end
	return changes
end

local function allStatChanges(baseOutput, compareOutput, nodeCount)
	local env = build.calcsTab.mainEnv
	local changes = { }
	if compareOutput then
		if env.player.mainSkill and env.player.mainSkill.minion and baseOutput.Minion and compareOutput.Minion then
			changes = statChanges(build.minionDisplayStats, env.minion, baseOutput.Minion, compareOutput.Minion, nodeCount, true)
		end
		for _, change in ipairs(statChanges(build.displayStats, env.player, baseOutput, compareOutput, nodeCount, false)) do
			table.insert(changes, change)
		end
	end
	return changes
end

-- Stands in for PoB's Tooltip, keeping what PoB adds instead of drawing it. PoB's tips name its
-- own keys and clicks, which Wraeforge doesn't share, so they are left out.
local function tooltipRecorder()
	local recorder = { lines = { } }
	function recorder:AddLine(size, text, font, background)
		if not text or text:sub(1, #colorCodes.TIP) == colorCodes.TIP or stripColors(text):match("^Tip:") then
			return
		end
		local color = "#ffffff"
		for line in (text .. "\n"):gmatch("([^\n]*)\n") do
			local runs
			runs, color = colorRuns(line, color)
			local indent = #(line:gsub("%^x%x%x%x%x%x%x", ""):gsub("%^%d", ""):match("^ *"))
			if runs[1] then
				runs[1].text = runs[1].text:gsub("^ +", "")
				if runs[1].text == "" then
					table.remove(runs, 1)
				end
			end
			if runs[1] then
				table.insert(self.lines, {
					kind = "text",
					size = size,
					font = font or "VAR",
					center = self.center == true,
					striped = background ~= nil,
					indented = indent > 0,
					runs = runs,
				})
			else
				table.insert(self.lines, { kind = "blank", size = size })
			end
		end
	end
	function recorder:AddSeparator(size)
		local last = self.lines[#self.lines]
		if last and last.kind ~= "separator" then
			table.insert(self.lines, { kind = "separator", size = size or 10 })
		end
	end
	function recorder:Clear()
		self.lines = { }
	end
	function recorder:SetRecipe() end
	recorder.AddBuildPlannerNote = new("Tooltip").AddBuildPlannerNote
	return recorder
end

-- A recorder's lines without the separator PoB leaves at the end once the tips are gone.
local function recordedLines(recorder)
	local lines = recorder.lines
	while lines[#lines] and lines[#lines].kind == "separator" do
		table.remove(lines)
	end
	return lines
end

-- PassiveTreeView:AddNodeTooltip for a node as hovering it on PoB's tree shows it, and the
-- tooltips of the skills it grants, which PoB draws beside it.
local function nodeTooltip(node)
	local viewer = build.treeTab.viewer
	local incSmallPassiveSkillEffect = 0
	for _, allocated in pairs(build.spec.allocNodes) do
		incSmallPassiveSkillEffect = incSmallPassiveSkillEffect + allocated.modList:Sum("INC", nil, "SmallPassiveSkillEffect")
	end
	local tooltip, skills = tooltipRecorder(), tooltipRecorder()
	local skillTooltip = viewer.skillTooltip
	viewer.skillTooltip = skills
	local ok, err = pcall(viewer.AddNodeTooltip, viewer, tooltip, node, build, incSmallPassiveSkillEffect)
	viewer.skillTooltip = skillTooltip
	if not ok then
		error(err, 0)
	end
	local title = table.remove(tooltip.lines, 1)
	return {
		header = tooltip.tooltipHeader or "UNKNOWN",
		title = title,
		lines = recordedLines(tooltip),
		skills = recordedLines(skills),
	}
end



-- What hovering a node shows in PoB: its tooltip, and the nodes PoB highlights while hovering.
function af_node_preview(id)
	requireCalculated()
	local spec = build.spec
	local node = spec.nodes[id]
	if not node then
		error("no passive node " .. tostring(id))
	end
	local granted = build.calcsTab.mainEnv.grantedPassives[node.id]
	local leaps = node.intuitiveLeapLikesAffecting or { }

	local highlight = { }
	if node.alloc then
		for _, depNode in pairs(node.depends or { }) do
			table.insert(highlight, depNode.id)
		end
	elseif node.path and #leaps == 0 then
		local effective = spec:GetEffectiveAllocationPath(node) or { }
		for _, pathNode in ipairs(effective) do
			table.insert(highlight, pathNode.id)
		end
		if effective.root then
			table.insert(highlight, effective.root.id)
		end
	end

	return {
		action = (node.alloc and "remove") or (granted and "granted") or "add",
		points = (not node.alloc and node.path and node.pathDist) or 0,
		highlight = highlight,
		tooltip = nodeTooltip(node),
	}
end

-- The options a node asks for before it is allocated, as PoB's popups list them: Strength,
-- Dexterity or Intelligence for attribute nodes, and the variants of multiple-choice notables.
function af_node_choices(id)
	requireCalculated()
	local spec = build.spec
	local node = spec.nodes[id]
	local treeNode = spec.tree.nodes[id]
	if not (node and treeNode) then
		error("no passive node " .. tostring(id))
	end
	local choices = { }
	local override = spec.hashOverrides[id]
	if treeNode.isAttribute then
		local unlocked = { }
		for _, name in ipairs(spec:GetUnlockedAttributeListForNodeId(id)) do
			unlocked[name] = true
		end
		for index, option in ipairs(treeNode.options or { }) do
			if unlocked[option.dn] then
				local stats = { }
				for _, line in ipairs(option.sd or option.stats or { }) do
					table.insert(stats, stripColors(line))
				end
				table.insert(choices, {
					index = index,
					name = option.dn,
					stats = stats,
					color = ("#" .. (colorCodes[option.dn:upper()] or "^xFFFFFF"):sub(3)),
					selected = node.alloc and override ~= nil and override.dn == option.dn or false,
				})
			end
		end
	elseif treeNode.isMultipleChoiceVariant then
		for index, option in ipairs(treeNode.options or { }) do
			local stats = { }
			for _, line in ipairs(option.sd or option.stats or { }) do
				table.insert(stats, stripColors(line))
			end
			table.insert(choices, {
				index = index,
				name = option.name,
				stats = stats,
				selected = override ~= nil and override.variantEffectId == option.effectId or false,
			})
		end
	end
	return choices
end

function af_ascendancy(name)
	requireCalculated()
	local spec = build.spec
	local key = name
	for _, class in pairs(spec.tree.classes) do
		for _, option in ipairs(class.classes or {}) do
			if option.id == name then key = option.replace or name end
		end
	end
	local result = {}
	for id, node in pairsSortByKey(spec.nodes) do
		if node.ascendancyName == key then
			local base = spec.tree.nodes[id]
			local variant = base.isSwitchable and (base.options[name] or base) or node
			local entry = treeNode(spec.tree, id, variant)
			local grants, options = {}, {}
			for _, grant in ipairs(variant.modList:List(nil, "ExtraSkill")) do
				local skill = build.data.skills[grant.skillId]
				table.insert(grants, { id = grant.skillId, name = skill and skill.name or grant.name, level = grant.level })
			end
			for _, other in ipairs(node.linked) do
				if node.isMultipleChoice and other.isMultipleChoiceOption then table.insert(options, other.id) end
			end
			table.insert(result, {
				id = id, name = entry.name, stats = entry.stats, kind = entry.kind,
				allocated = node.alloc == true and (not base.isSwitchable or spec.curAscendClassName == name),
				linked = node.linkedId, unlock = entry.unlock, choices = af_node_choices(id),
				exclusive_options = options, granted_skills = grants,
			})
		end
	end
	assert(#result > 0, "Unknown ascendancy: " .. name)
	return result
end

local function isGlobalNode(node)
	return node.type == "Keystone" or node.type == "Socket" or node.containJewelSocket
end

-- PassiveTreeView:IsConnectedToWeaponSetNodes, which needs a tree view.
local function connectedToWeaponSetNodes(node)
	for i = 2, #(node.path or { }) do
		if node.path[i].alloc and (node.path[i].allocMode or 0) > 0 then
			return true
		end
	end
	for _, linked in ipairs(node.linked or { }) do
		if linked.alloc and (linked.allocMode or 0) > 0 then
			return true
		end
	end
	return false
end

local function switchAscendancy(spec, node)
	local current = spec.curAscendClass
	if spec.curAscendClassId ~= 0 and node.ascendancyName == (current.replace or spec.curAscendClassBaseName) then
		return
	end
	if spec.curSecondaryAscendClass and node.ascendancyName == spec.curSecondaryAscendClass.id then
		return
	end
	local id, reason = ascendancyId(spec.curClass, node.ascendancyName)
	if not id then return reason end
	if spec.curAscendClassId ~= 0 then
		return "Use the ascendancy picker to switch from " .. spec.curAscendClassName .. " to " .. node.ascendancyName .. "."
	end
	spec:SelectAscendClass(id)
end

function af_set_level(level)
	requireCalculated()
	assert(level >= 1 and level <= 100, "Level must be between 1 and 100")
	build.controls.characterLevel:SetText(tostring(level), true)
	recalculateSettled()
end

function af_change_class(classId, name)
	requireCalculated()
	local spec = build.spec
	local class = assert(spec.tree.classes[classId], "Unknown class")
	local id = assert(ascendancyId(class, name))
	if classId == spec.curClassId and id == spec.curAscendClassId then return false end
	selectClass(spec, classId, id)
	spec:AddUndoState()
	recalculateSettled()
	return true
end

-- A left click on a node in PoB's tree: removes an allocated node with the nodes depending on
-- it, or allocates a node with its path. `choice` is an index from af_node_choices, or an
-- attribute name as PoB's hotkeys pick it; for an allocated node it switches the choice instead.
-- Returns the choices when the node needs one, or a message when PoB would refuse.
function af_toggle_node(id, choice)
	requireCalculated()
	local spec = build.spec
	local node = spec.nodes[id]
	if not node then
		error("no passive node " .. tostring(id))
	end
	if type(choice) == "string" then
		choice = node.isAttribute and spec:GetAttributeIndexForNodeId(id, choice) or nil
		if choice == 0 then
			choice = nil
		end
	end
	local function changed()
		spec:AddUndoState()
		recalculateSettled()
		return { changed = true, choices = { } }
	end
	local function applyChoice()
		if node.isAttribute then
			spec.attributeIndex = choice
			spec:SwitchAttributeNode(id, choice)
		else
			local option = spec.tree.nodes[id].options[choice]
			return option and spec:SwitchVariantNode(id, option.effectId)
		end
		return true
	end

	if node.alloc then
		if node.type == "AscendClassStart" then
			return { changed = false, choices = { }, message = "Use the ascendancy picker to change your ascendancy." }
		end
		if choice and (node.isAttribute or node.isMultipleChoiceVariant) then
			if not applyChoice() then
				return { changed = false, choices = { }, message = "That option isn't available for this node." }
			end
			spec:BuildAllDependsAndPaths()
		else
			if node.isAttribute then
				spec.hashOverrides[id] = nil
			end
			spec:DeallocNode(node)
		end
		return changed()
	end

	if node.ascendancyName then
		local refusal = switchAscendancy(spec, node)
		if refusal then
			return { changed = false, choices = { }, message = refusal }
		end
		node = spec.nodes[id]
		if node.alloc then
			return changed()
		end
	end
	if not node.path then
		return { changed = false, choices = { }, message = "This node can't be reached from your tree." }
	end
	if isGlobalNode(node) and connectedToWeaponSetNodes(node) then
		return { changed = false, choices = { }, message = "Keystones and jewel sockets can't be allocated through weapon set passives." }
	end
	if node.isAttribute or node.isMultipleChoiceVariant then
		if not choice then
			return { changed = false, choices = af_node_choices(id) }
		end
		if not applyChoice() then
			return { changed = false, choices = { }, message = "That option isn't available for this node." }
		end
	end
	spec:AllocNode(node)
	return changed()
end

local function configField(tab, control, option, section, group)
	local id = option.var
	local input = tab.input[id]
	local default = tab:GetDefaultState(id)
	local value = tostring(input or "")
	local options = {}
	local help = control.tooltipText() or ""
	if option.type == "list" then
		value = tostring(option.defaultIndex or 1)
		for index, choice in ipairs(option.list) do
			options[index] = stripColors(choice.label):gsub("[\r\n]+", " · ")
			if choice.val == input then
				value = tostring(index)
			end
		end
		if option.tooltipFunc then
			local tip = { Clear = function() end }
			function tip:AddLine(_, text)
				help = help .. text
			end
			option.tooltipFunc(tip, "BODY", tonumber(value), option.list[tonumber(value)])
		end
	elseif option.type == "check" then
		value = tostring(input or false)
	end
	return {
		id = id, section = section, group = group, kind = option.type,
		label = stripColors(option.label or id):gsub(":$",""),
		help = stripColors(help), options = options, value = value,
		placeholder = tostring(tab.placeholder[id] or ""),
		changed = input ~= nil and input ~= default,
	}
end

function af_configuration(owner)
	requireCalculated()
	local tab = (owner or build).configTab
	local active = tab.activeConfigSetId
	local sets, fields, modifiers = {}, {}, {}
	local rewards, questFields = campaign, {}
	for _, id in ipairs(tab.configSetOrderList) do
		table.insert(sets, { id = id, title = tab.configSets[id].title or "Default" })
	end
	for i, block in ipairs(tab.configSets[active].customModsList) do
		modifiers[i] = { title = block.title or "Default", text = block.text or "", enabled = block.enabled ~= false }
	end
	local section, group
	local sectionIndex, controlIndex = 0, 0
	for _, option in ipairs(require("Modules.ConfigOptions")) do
		if option.section then
			sectionIndex, controlIndex = sectionIndex + 1, 0
			section, group = option.section, ""
		else
			controlIndex = controlIndex + 1
			local control = tab.sectionList[sectionIndex].varControlList[controlIndex]
			if not option.var then
				group = stripColors(option.label or ""):gsub(":$", "")
			elseif not option.legacy then
				local forBuild = control:IsShown()
				tab.toggleConfigs = true
				local visible = forBuild or control:IsShown()
				tab.toggleConfigs = false
				if visible then
					local field = configField(tab, control, option, section, group)
					field.for_build = forBuild
					if section == "Quest Rewards" then questFields[field.id] = field else table.insert(fields, field) end
				end
			end
		end
	end
	local ordered = {}
	for i, reward in ipairs(rewards) do
		local field = questFields[reward.id]
		local spec = (owner or build).spec
		local node = questNode(spec, reward)
		if node and field then
			if reward.choice then
				local override = spec.hashOverrides[node.id]
				field.value = tostring(node.alloc and override and override.variantIndex + 1 or 1)
			else
				field.value = tostring(node.alloc == true)
			end
			field.changed = node.alloc == true
		end
		if reward.points then
			local enabled = tab.input[reward.id] == true
			field = { id = reward.id, section = "Quest Rewards", kind = "check", value = tostring(enabled),
				help = reward.info .. "\n" .. reward.stat, placeholder = "", options = {}, for_build = true,
				quest_points = reward.points, changed = enabled }
		end
		if field then
			field.group, field.label = reward.group, reward.area
			if not reward.choice then
				field.help = reward.info .. "\n" .. reward.stat
				field.changed = field.value == "true"
			end
			table.insert(ordered, { field = field, order = (reward.group == "Legacy rewards" and 8 or reward.act) * 1000 + i })
			questFields[reward.id] = nil
		end
	end
	table.sort(ordered, function(a, b) return a.order < b.order end)
	for _, entry in ipairs(ordered) do table.insert(fields, entry.field) end
	for _, field in pairs(questFields) do table.insert(fields, field) end
	return { active = active, sets = sets, fields = fields, modifiers = modifiers,
		presets = campaignPresets(rewards, (owner or build).characterLevel) }
end

local function configValue(id, value)
	for _, option in ipairs(require("Modules.ConfigOptions")) do
		if option.var == id and not option.legacy then
			if option.type == "list" then
				local index = tonumber(value)
				local choice = assert(option.list[index], "Invalid configuration choice")
				return choice.val, choice
			elseif option.type == "check" then
				assert(value == "true" or value == "false", "Expected a checkbox value")
				return value == "true"
			else
				local pattern = option.type == "float" and "^%d*%.?%d*$" or option.type == "count" and "^%d+$" or "^%-?%d+$"
				assert(value == "" or (#value <= 7 and value:match(pattern) and isFinite(tonumber(value))), "Invalid configuration number")
				return tonumber(value)
			end
		end
	end
	error("Unknown configuration option")
end

local function prepareConfigValue(controls, id, value)
	local control = assert(controls[id], "Unknown configuration field")
	local proposed, choice = configValue(id, value)
	if choice then
		control.selIndex = tonumber(value)
	end
	return proposed, choice
end

function af_configuration_preview(id, value)
	requireCalculated()
	local tab = build.configTab
	if rewardById[id] and rewardById[id].points then return {} end
	local calculate, base = build.calcsTab:GetMiscCalculator()
	local active = tab.activeConfigSetId
	local original = tab.configSets[active]
	local mods, enemyMods, level, flag = tab.modList, tab.enemyModList, tab.enemyLevel, build.buildFlag
	-- Boss presets read the selected index and write defaults and locks to other controls.
	local originalControls, controls = tab.varControls, {}
	for key, control in pairs(originalControls) do
		controls[key] = setmetatable({}, { __index = control })
	end
	local preview = copyTable(original)
	preview.input[id] = prepareConfigValue(controls, id, value)
	tab.varControls = controls
	tab.configSets[active], tab.input, tab.placeholder = preview, preview.input, preview.placeholder
	local ok, output = pcall(function()
		tab:BuildModList()
		local node = rewardById[id] and questNode(build.spec, rewardById[id])
		return calculate(node and node.alloc and { removeNodes = { [node] = true } } or nil)
	end)
	tab.configSets[active], tab.input, tab.placeholder = original, original.input, original.placeholder
	tab.modList, tab.enemyModList, tab.enemyLevel, build.buildFlag = mods, enemyMods, level, flag
	tab.varControls = originalControls
	if not ok then
		error(output)
	end
	return allStatChanges(base, output)
end

function af_edit_configuration(edit, owner)
	requireCalculated()
	local tab = (owner or build).configTab
	local active = tab.activeConfigSetId
	local groups = tab.configSets[active].customModsList
	local action = edit.action
	if action == "applyCampaign" then
		local level = tonumber(edit.level)
		assert(not owner and (not level or level >= 1 and level <= 100), "Invalid campaign level")
		local changes = {}
		for id, value in pairs(edit.values) do
			assert(rewardById[id] or id == "resistancePenalty", "This preset contains an unavailable reward. Save a new preset.")
			if rewardById[id] and rewardById[id].points then
				assert(value == "true" or value == "false", "Invalid quest reward")
				changes[id] = value == "true"
			else
				changes[id] = configValue(id, value)
			end
		end
		for id, value in pairs(changes) do
			if rewardById[id] and rewardById[id].points then confirmQuestPoints(tab.input) end
			if rewardById[id] then
				setReward(build.spec, tab.input, rewardById[id], value)
			else
				tab.input[id] = value
			end
		end
		tab.modFlag = true
		configurePointBudget(build, nil)
		tab:UpdateControls()
		tab:BuildModList()
		if level then build.controls.characterLevel:SetText(tostring(level), true) end
	elseif action == "set" and rewardById[edit.id] and rewardById[edit.id].points then
		assert(edit.value == "true" or edit.value == "false", "Invalid quest reward")
		if not owner then assert(not build.savers.AtlasforgePointBudget, "Switch from manual totals to quest rewards first.") end
		confirmQuestPoints(tab.input)
		tab.input[edit.id] = edit.value == "true"
		tab.modFlag = true
	elseif action == "pointBudget" or action == "automaticPoints" then
		if edit.budget then
			local points = assert(passivePoints(), "Point counts unavailable")
			assert(edit.budget.passives <= points.passive_ceiling, "Passive total exceeds the maximum for this level")
			assert(edit.budget.per_weapon_set <= points.weapon_sets[1].max, "Weapon set total exceeds PoB's maximum")
		end
		configurePointBudget(owner or build, edit.budget)
		return
	elseif action == "set" and rewardById[edit.id] then
		setReward((owner or build).spec, tab.input, rewardById[edit.id], configValue(edit.id, edit.value))
		tab.modFlag = true
		tab:BuildModList()
	elseif action == "set" then
		local value, choice = prepareConfigValue(tab.varControls, edit.id, edit.value)
		local control = tab.varControls[edit.id]
		if choice then
			control.selFunc(control.selIndex, choice)
		elseif type(value) == "boolean" then
			control.changeFunc(value)
		else
			control.changeFunc(edit.value)
		end
	elseif action == "activate" then
		assert(tab.configSets[edit.id], "Unknown configuration set")
		tab:SetActiveConfigSet(edit.id)
	elseif action == "create" or action == "copy" then
		local set = action == "create" and tab:NewConfigSet(nil, edit.title) or tab:CopyConfigSet(active, edit.title)
		if action == "create" then confirmQuestPoints(set.input) end
		tab:SetActiveConfigSet(set.id)
	elseif action == "rename" then
		tab:RenameConfigSet(active, edit.title)
	elseif action == "delete" then
		checkVariantSet("config", active)
		assert(#tab.configSetOrderList > 1, "Keep at least one configuration set")
		for index, id in ipairs(tab.configSetOrderList) do
			if id == active then
				tab:DeleteConfigSet(id, index)
				break
			end
		end
		tab:SetActiveConfigSet(tab.configSetOrderList[1])
	else
		if action == "addGroup" then
			table.insert(groups, { title = "Group " .. (#groups + 1), enabled = true, text = "" })
		elseif action == "removeGroup" then
			assert(groups[edit.index] and #groups > 1, "Cannot remove modifier group")
			table.remove(groups, edit.index)
		elseif action == "updateGroup" then
			assert(groups[edit.index], "Unknown modifier group")
			groups[edit.index] = edit.group
		else
			error("Unknown configuration edit")
		end
		tab:BuildModList()
	end
	if owner then owner:Rebuild() else recalculateSettled() end
end

-- The words of a tree search as PassiveTreeView splits them: "quoted phrases" stay whole, the
-- rest is split on spaces, all lower case.
local function searchWords(query)
	local search = query:lower()
	local words = { }
	for phrase in search:gmatch('"([^"]*)"') do
		table.insert(words, phrase)
		search = search:gsub('"' .. phrase:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1") .. '"', "")
	end
	for word in search:gmatch("%S+") do
		table.insert(words, word)
	end
	return words
end

-- The nodes PoB's tree search highlights for `query`: every word must appear in the node's
-- name, a stat line, a modifier's name, its type or its ascendancy (PassiveTreeView
-- DoesNodeMatchSearchParams).
function af_search_nodes(query, other)
	requireCalculated()
	local build = treeOwner(other)
	local viewer = build.treeTab.viewer
	local words = searchWords(query or "")
	local ids = { }
	if #words == 0 then
		return ids
	end
	viewer.searchParams = words
	for id, node in pairs(build.spec.nodes) do
		if viewer:DoesNodeMatchSearchParams(build, node) then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	return ids
end

-- TreeTab's "Reset Tree": removes every allocated node but the class start, and clears the
-- attribute choices. Like PoB, it adds an undo state, so af_undo_tree brings the tree back.
-- Returns whether anything was allocated.
function af_reset_tree()
	requireCalculated()
	local spec = build.spec
	local any = false
	for _, node in pairs(spec.allocNodes) do
		if node.type ~= "ClassStart" and node.type ~= "AscendClassStart" then
			any = true
			break
		end
	end
	if not any then
		return false
	end
	wipeTable(spec.hashOverrides)
	spec:ResetNodes()
	spec:BuildAllDependsAndPaths()
	spec:AddUndoState()
	recalculateSettled()
	return true
end

-- TreeTab's Ctrl+Z. Returns whether there was a change to undo.
function af_undo_tree()
	requireCalculated()
	if not build.spec.undo[2] then
		return false
	end
	build.spec:Undo()
	recalculateSettled()
	return true
end

-- TreeTab's Ctrl+Y. Returns whether there was an undone change to redo.
function af_redo_tree()
	requireCalculated()
	if not build.spec.redo[1] then
		return false
	end
	build.spec:Redo()
	recalculateSettled()
	return true
end

local function attributeColor(effect)
	local name = ({ "STRENGTH", "DEXTERITY", "INTELLIGENCE" })[effect and effect.color or 0] or "NORMAL"
	return hexColor(colorCodes[name])
end

-- Where Tooltip's getSkillAssetByName finds a skill's square icon: "<atlas>/<layer>" in PoB's
-- Data/Skills, layers counted from 1. Nil for skills without art, which is most supports.
local gemIconLayers
local function gemIcon(effect)
	local path = effect and effect.icon
	if not path or not data.skillAssets then
		return nil
	end
	if not gemIconLayers then
		gemIconLayers = { }
		for file, entries in pairs(data.skillAssets.ddsCoords or { }) do
			if file:match("^gem%-icons_") then
				for name, layer in pairs(entries) do
					if type(layer) == "number" then
						gemIconLayers[name] = file .. "/" .. layer
					end
				end
			end
		end
	end
	return gemIconLayers[path]
end

-- SkillsTab's isGeneratedSourceGem: the first gem of a group an item or the tree grants.
local function generatedGem(group, index)
	return index == 1 and (group.source or group.sourceItem or group.sourceNode) ~= nil
end

function af_notes()
	requireCalculated()
	local notes = {}
	local function add(target, label, text, generated)
		table.insert(notes, { target = target, label = label, text = text or "", generated = generated })
	end
	add({ kind = "general" }, "Build notes", build.notesTab.controls.edit.buf)
	for id, text in pairs(build.spec.nodeNotes) do
		local node = build.spec.nodes[id]
		add({ kind = "node", id = id }, node and (node.dn or node.name) or "Passive " .. id, text)
	end
	for groupIndex, group in ipairs(build.skillsTab.socketGroupList) do
		for index, gem in ipairs(group.gemList) do
			if not generatedGem(group, index) and (gem.gemData or gem.note) then
				add({ kind = "gem", group = groupIndex - 1, gem = index - 1 }, gem.nameSpec or "Gem", gem.note)
			end
		end
	end
	local tab = build.itemsTab
	for _, slot in ipairs(tab.orderedSlots) do
		if data.buildFileInventorySlotMap[slot.slotName] then
			local item = tab.items[slot.selItemId]
			add({ kind = "slot", slot = slot.slotName }, slot.slotName, slot.note, item and planner.ItemAdditionalText(item))
		end
	end
	return notes
end

function af_edit_note(target, text)
	requireCalculated()
	local note = text ~= "" and text or nil
	if target.kind == "general" then
		build.notesTab.controls.edit:SetText(text)
	elseif target.kind == "node" then
		assert(build.spec.nodes[target.id] or build.spec.nodeNotes[target.id], "Unknown passive")
		build.spec.nodeNotes[target.id] = note
		build.spec:AddUndoState()
	elseif target.kind == "gem" then
		local tab = build.skillsTab
		local group = assert(tab.socketGroupList[target.group + 1], "Unknown socket group")
		local index = target.gem + 1
		assert(not generatedGem(group, index), "Generated skill")
		local gem = assert(group.gemList[index], "Unknown gem")
		gem.note = note
		tab:AddUndoState()
	elseif target.kind == "slot" then
		local tab = build.itemsTab
		assert(data.buildFileInventorySlotMap[target.slot], "Unsupported equipment slot")
		local slot = assert(tab.slots[target.slot], "Unknown equipment slot")
		slot.note = note
		tab.activeItemSet[target.slot].note = note
		tab:AddUndoState()
	else
		error("Unknown note target")
	end
	build.modFlag = true
end

-- The active skill set's socket groups as SkillsTab and SkillListControl show them. Positions
-- count from 0.
-- SkillsTab shows a gem's Count and Corrupt fields only when it grants a skill of its own
-- (slot.count.shown and slot.corruptLevel.shown); Corrupt also not for skills from items or the tree.
local function grantsSkill(gem)
	local list = gem.gemData and gem.gemData.grantedEffectList or { gem.grantedEffect }
	for index, effect in ipairs(list) do
		if not effect.support and not effect.hideFromSideBar and (not effect.hasGlobalEffect or gem["enableGlobal" .. index]) then
			return true
		end
	end
	return false
end

local function corruptible(gem)
	local effect = gem.grantedEffect or gem.gemData and gem.gemData.grantedEffect
	if gem.fromItem or gem.fromTree or effect and (effect.fromItem or effect.fromTree) then
		return false
	end
	return grantsSkill(gem)
end

-- SkillsTab's corruptOption, by name.
local corruptions = {
	not_corrupted = { corrupted = false, level = 0 },
	plus_one_level = { corrupted = true, level = 1 },
	corrupted = { corrupted = true, level = 0 },
	minus_one_level = { corrupted = true, level = -1 },
}

local function corruption(gem)
	if gem.corruptLevel == 1 then
		return "plus_one_level"
	elseif gem.corruptLevel == -1 then
		return "minus_one_level"
	elseif gem.corrupted == true then
		return "corrupted"
	end
	return "not_corrupted"
end

-- One of a group's active skills, as the sidebar's main skill controls show it (Build.lua's
-- RefreshSkillSelectControls): the gem it comes from, and its stat sets ("Buff", "Explosion") and
-- parts with the one chosen. Supports can grant skills, so the gem is not always the first.
local function groupSkill(group, activeSkill, calculated)
	local effect = activeSkill.activeEffect
	local source = effect and effect.srcInstance
	local granted = effect and effect.grantedEffect
	local gemIndex
	for index, gem in ipairs(group.gemList) do
		if gem == source then
			gemIndex = index - 1
		end
	end
	local statSets, parts = { }, { }
	for _, statSet in ipairs(granted and granted.statSets or { }) do
		table.insert(statSets, statSet.label or "")
	end
	for _, part in ipairs(granted and granted.parts or { }) do
		table.insert(parts, part.name or "")
	end
	local chosenSet = source and source.statSet and granted and source.statSet[granted.id] or 1
	return {
		name = build.calcsTab.calcs.getActiveSkillDisplayName(activeSkill),
		gem = gemIndex,
		stat_sets = statSets,
		stat_set = math.max(chosenSet - 1, 0),
		parts = parts,
		part = math.max((source and source.skillPart or 1) - 1, 0),
		disabled = calculated and calculated.disabled,
	}
end

-- Why the calculation turned each of a group's skills off (Build.lua's "Skill disabled:"), keyed
-- by gem and granted effect, since the calculated skills are copies of the group's.
local function disabledSkills(group)
	local env = build.calcsTab.mainEnv
	local found = { }
	for _, activeSkill in ipairs(env and env.player.activeSkillList or { }) do
		local effect = activeSkill.activeEffect
		local flags = effect and effect.statSet and effect.statSet.skillFlags
		if activeSkill.socketGroup == group and flags and flags.disable then
			found[#found + 1] = {
				source = effect.srcInstance,
				granted = effect.grantedEffect,
				disabled = unavailableReason(activeSkill, activeSkill.disableReason),
			}
		end
	end
	return function(activeSkill)
		local effect = activeSkill.activeEffect
		for _, entry in ipairs(found) do
			if effect and entry.source == effect.srcInstance and entry.granted == effect.grantedEffect then
				return entry
			end
		end
	end
end

-- SkillsTab's Set 1/2/3 checkboxes: which weapon sets the group is used in, which of them its
-- skill can be used with at all, and why the choice may be out of the user's hands.
-- What grants a group, as SkillsTab:AddSocketGroupTooltip names its source. Default attacks
-- come from the item in their slot.
local function grantedBy(group)
	if group.source == nil then
		return nil
	end
	local item = group.sourceItem
	if not item and group.source == "Default Attack" then
		local slot = group.slot and build.itemsTab.slots[group.slot]
		item = slot and build.itemsTab.items[slot.selItemId]
		if not item then
			return { kind = "unarmed" }
		end
	end
	if item then
		return { kind = "item", name = item.title or item.name, color = hexColor(colorCodes[item.rarity or "NORMAL"]) }
	end
	if group.sourceNode then
		return { kind = "passive", id = group.sourceNode.id, name = group.sourceNode.dn or group.sourceNode.name }
	end
	if group.source == "Thorns" then
		return { kind = "thorns" }
	end
	error("unknown source of socket group " .. tostring(group.displayLabel) .. ": " .. tostring(group.source))
end

local function weaponSetReason(group, set)
	local env = build.calcsTab.mainEnv
	local context = env.weaponSet == set and env or env.weaponSetEnvs and env.weaponSetEnvs[set]
	local selected = group.mainActiveSkill or 1
	local skill = group.displaySkillList and group.displaySkillList[selected]
	local reason
	if context then
		for _, candidate in ipairs(context.weaponSetValidationSkillList or context.player.activeSkillList) do
			if candidate.socketGroup == group then
				selected = selected - 1
				if selected == 0 then
					skill = candidate
					reason = candidate.disableReason
					break
				end
			end
		end
	end
	return unavailableReason(skill, reason)
end

local function weaponSets(group)
	local skillsTab = build.skillsTab
	local sets = { }
	for set = 1, build.itemsTab:GetWeaponSetCount() do
		local usable = skillsTab:IsSocketGroupWeaponSetValid(group, set)
		table.insert(sets, {
			enabled = group["set" .. set] ~= false,
			usable = usable,
			disabled_reason = not usable and weaponSetReason(group, set) or nil,
		})
	end
	local fixed
	if skillsTab:IsSocketGroupWeaponSetLocked(group) then
		fixed = group.source == "Default Attack"
			and "Default attacks can only be used in the weapon set that grants them."
			or "Skills from items in weapon slots can only be used in that item's weapon set."
	elseif group.forcedBoth then
		fixed = "This skill reserves Spirit in every weapon set, so it's used in all of them."
	end
	return sets, fixed
end

local weaponSkills = {
	Bow = "MeleeBowPlayer",
	Crossbow = "MeleeCrossbowPlayer",
	Dagger = "MeleeDaggerPlayer",
	Mace = "Melee1HMacePlayer",
	Quarterstaff = "MeleeQuarterstaffPlayer",
	Shield = "ShieldBlockPlayer",
	Spear = "MeleeSpearOffHandPlayer",
	Sword = "Melee1HSwordPlayer",
	Talisman = "BearMaulPlayer",
	Unarmed = "MeleeUnarmedPlayer",
}

-- Uncut support drops depend on area level. Imported builds only supply character level.
local supportTierAreaLevels = { 1, 16, 33, 45, 55 }
local function recommendedSupportTier()
	for tier = #supportTierAreaLevels, 2, -1 do
		if build.characterLevel >= supportTierAreaLevels[tier] then return tier end
	end
	return 1
end

local enemyConditions = {
	shocked = "conditionEnemyShocked", chilled = "conditionEnemyChilled", frozen = "conditionEnemyFrozen",
	ignited = "conditionEnemyIgnited", electrocuted = "conditionEnemyElectrocuted",
}

function af_hit_sample(groupId, skillId, statSet, part, conditions)
	requireCalculated()
	local group = assert(build.skillsTab.socketGroupList[groupId + 1], "Unknown socket group")
	local skill = assert(group.displaySkillList and group.displaySkillList[skillId + 1], "Unknown skill in group")
	local effect = skill.activeEffect
	local source, granted = assert(effect.srcInstance, "Skill has no source"), effect.grantedEffect
	local selected = groupSkill(group, skill)
	assert(not statSet or selected.stat_sets[statSet + 1], "Unknown stat set")
	assert(not part or selected.parts[part + 1], "Unknown skill part")
	local main, active, sets, oldPart = build.mainSocketGroup, group.mainActiveSkill, source.statSet, source.skillPart
	local tab = build.configTab
	local previous = {}
	for _, field in pairs(enemyConditions) do previous[field] = tab.input[field] end
	local ok, result = pcall(function()
		build.mainSocketGroup, group.mainActiveSkill = groupId + 1, skillId + 1
		if statSet then
			source.statSet = copyTable(sets or {})
			source.statSet[granted.id] = statSet + 1
		end
		if part then source.skillPart = part + 1 end
		for _, field in pairs(enemyConditions) do tab.input[field] = nil end
		for _, condition in ipairs(conditions) do tab.input[enemyConditions[condition]] = true end
		tab:BuildModList()
		recalculateSettled()
		local actual = build.calcsTab.mainEnv.player.mainSkill
		assert(actual and actual.socketGroup == group and actual.activeEffect.grantedEffect.id == granted.id,
			"PoB did not select the requested skill")
		assert(not actual.activeEffect.statSet.skillFlags.disable, actual.disableReason or "Skill disabled")
		local out = build.calcsTab.mainOutput
		assert(out.Speed and out.Speed > 0 and out.TotalDPS, "No hit rate or damage for this skill")
		return {
			name = selected.name, conditions = conditions, pob_hit_dps = out.TotalDPS,
			damage_per_use = out.TotalDPS / out.Speed,
			uses_per_second = out.FiringRate or out.Speed,
			magazine = out.EffectiveBoltCount and out.EffectiveBoltCount < math.huge and out.EffectiveBoltCount or nil,
			reload_seconds = out.EffectiveReloadTime or 0, cooldown_seconds = out.Cooldown or 0,
		}
	end)
	build.mainSocketGroup, group.mainActiveSkill, source.statSet, source.skillPart = main, active, sets, oldPart
	for _, field in pairs(enemyConditions) do tab.input[field] = previous[field] end
	tab:BuildModList()
	recalculateSettled()
	if not ok then error(result) end
	return result
end

local function gemTier(data)
	if data and data.Tier and data.Tier > 0 and not data.grantedEffect.isLineage then
		return data.Tier
	end
end

function af_skills()
	requireCalculated()
	local skillsTab = build.skillsTab
	local calcs = build.calcsTab.calcs
	local groups = { }
	for _, group in ipairs(skillsTab.socketGroupList) do
		local skills = { }
		local calculated = disabledSkills(group)
		for _, activeSkill in ipairs(group.displaySkillList or { }) do
			table.insert(skills, groupSkill(group, activeSkill, calculated(activeSkill)))
		end
		local sets, setsFixed = weaponSets(group)
		local gems = { }
		for index, gem in ipairs(group.gemList) do
			local effect = gem.grantedEffect or (gem.gemData and gem.gemData.grantedEffect)
			table.insert(gems, {
				name = (gem.nameSpec or "") ~= "" and gem.nameSpec or (effect and effect.name) or "?",
				gem_id = gem.gemId,
				tier = not generatedGem(group, index) and gemTier(gem.gemData) or nil,
				has_tooltip = gem.gemData ~= nil,
				game_id = gem.gemData and gem.gemData.gameId,
				level = gem.level or 1,
				max_level = gem.gemData and gem.gemData.naturalMaxLevel or nil,
				quality = gem.quality or 0,
				enabled = gem.enabled ~= false,
				support = effect and effect.support == true or false,
				meta = gem.gemData and gem.gemData.tags and gem.gemData.tags.meta == true or false,
				color = hexColor(gem.color),
				icon = gemIcon(effect),
				error = gem.errMsg,
				required_level = gem.reqLevel,
				fixed = generatedGem(group, index),
				count = gem.count or 1,
				has_count = not generatedGem(group, index) and grantsSkill(gem),
				corruption = corruption(gem),
				corruptible = corruptible(gem),
			})
		end
		table.insert(groups, {
			label = group.label or "",
			display_label = group.displayLabel or "",
			enabled = group.enabled ~= false,
			full_dps = group.includeInFullDPS == true,
			granted_by = grantedBy(group),
			slot = group.slot,
			deletable = group.source == nil,
			takes_supports = not group.noSupports,
			main_skill = math.max((group.mainActiveSkill or 1) - 1, 0),
			weapon_sets = sets,
			weapon_sets_fixed = setsFixed,
			skills = skills,
			gems = gems,
		})
	end
	local main = build.mainSocketGroup
	local output = build.calcsTab.mainOutput
	local weaponIcons = { }
	for family, id in pairs(weaponSkills) do
		weaponIcons[family] = gemIcon(build.data.skills[id])
	end
	return {
		groups = groups,
		weapon_icons = weaponIcons,
		recommended_support_tier = recommendedSupportTier(),
		support_tier_area_levels = supportTierAreaLevels,
		spirit = {
			total = output.Spirit,
			-- PoB caps SpiritReserved at total Spirit even when a build overspends it.
			reserved = output.Spirit - output.SpiritUnreserved,
			remaining = output.SpiritUnreserved,
		},
		main_group = main and groups[main] and main - 1 or nil,
		can_undo = skillsTab.undo[2] ~= nil,
		can_redo = skillsTab.redo[1] ~= nil,
	}
end

local function gemWeapons(gemData)
	local weapons = { }
	for weapon in (gemData.weaponRequirements or ""):gmatch("[^,]+") do
		table.insert(weapons, weapon:match("^%s*(.-)%s*$"))
	end
	return weapons
end

local function gemReservesSpirit(gemData)
	for _, effect in ipairs(gemData.grantedEffectList) do
		if not effect.support then
			for _, level in pairs(effect.levels or { }) do
				if (level.spiritReservationFlat or 0) > 0 or (level.spiritReservationPercent or 0) > 0 then
					return true
				end
			end
		end
	end
	return false
end

-- The gems PoB's gem picker offers (GemSelectControl:PopulateGemList and FilterSupport, without
-- legacy gems), less those SkillsTab refuses as active skills, by name.
function af_gem_list()
	local gems = { }
	for id, gemData in pairs(build.data.gems) do
		local effect = gemData.grantedEffect
		if not effect.fromItem and not effect.fromTree and not effect.hideFromSideBar and not gemData.uniqueTriggered then
			local minimum = not effect.support and (gemTier(gemData) or 1) or 1
			local first = effect.levels and effect.levels[minimum]
			table.insert(gems, {
				id = id,
				game_id = gemData.gameId,
				name = gemData.name,
				support = effect.support == true,
				lineage = effect.isLineage == true,
				legacy = effect.legacy == true,
				color = attributeColor(effect),
				icon = gemIcon(effect),
				max_level = gemData.naturalMaxLevel or 1,
				required_level = math.max(first and first.levelRequirement or 1, 1),
				gem_type = gemData.gemType,
				tags = gemData.tagString or "",
				tier = gemTier(gemData),
				weapons = gemWeapons(gemData),
				persistent = gemData.tags and gemData.tags.persistent == true or false,
				reserves_spirit = gemReservesSpirit(gemData),
			})
		end
	end
	table.sort(gems, function(a, b)
		return a.name < b.name
	end)
	return gems
end

-- SkillsTab's Gem Options section, by our names for its values.
local defaultLevels = {
	normal_maximum = "normalMaximum",
	corrupted_maximum = "corruptedMaximum",
	character_level = "characterLevel",
}
local supportShows = { all = "ALL", lineage = "LINEAGE", normal = "NORMAL" }

local function keyOf(map, value, fallback)
	for key, pobValue in pairs(map) do
		if pobValue == value then
			return key
		end
	end
	return fallback
end

function af_gem_options()
	local skillsTab = build.skillsTab
	return {
		sort_by_dps = skillsTab.sortGemsByDPS ~= false,
		sort_field = skillsTab.sortGemsByDPSField or "CombinedDPS",
		default_level = keyOf(defaultLevels, skillsTab.defaultGemLevel, "normal_maximum"),
		default_quality = skillsTab.defaultGemQuality or 0,
		show_supports = keyOf(supportShows, skillsTab.showSupportGemTypes, "all"),
		show_legacy = skillsTab.showLegacyGems == true,
	}
end

function af_set_gem_options(options)
	local skillsTab = build.skillsTab
	skillsTab.sortGemsByDPS = options.sort_by_dps == true
	skillsTab.sortGemsByDPSField = options.sort_field
	skillsTab.defaultGemLevel = defaultLevels[options.default_level] or "normalMaximum"
	skillsTab.defaultGemQuality = math.max(math.min(options.default_quality or 0, 23), 0)
	skillsTab.showSupportGemTypes = supportShows[options.show_supports] or "ALL"
	skillsTab.showLegacyGems = options.show_legacy == true
	skillsTab.controls.defaultQuality:SetText(skillsTab.defaultGemQuality)
	return af_gem_options()
end

local function newSocketGroup()
	return { label = "", enabled = true, gemList = { } }
end

local function gemAtDefaults(id)
	local gemData = build.data.gems[id]
	if not gemData then
		error("no gem " .. tostring(id))
	end
	local skillsTab = build.skillsTab
	local level = skillsTab:ProcessGemLevel(gemData)
	return {
		level = level, naturalMaxLevel = level, quality = skillsTab.defaultGemQuality or 0,
		count = 1, enabled = true, enableGlobal1 = true, enableGlobal2 = true, gemId = id,
		nameSpec = gemData.name, skillId = gemData.grantedEffectId, gemData = gemData,
		corrupted = skillsTab.defaultCorruptionState == true, corruptLevel = skillsTab.defaultCorruptionLevel,
	}
end

local function calcWithGem(calcFunc, group, gem, useFullDPS, options)
	local list = build.skillsTab.socketGroupList
	local prospectiveGroup
	if not group then
		group = newSocketGroup()
		prospectiveGroup = #list + 1
		list[prospectiveGroup] = group
	end
	local slot = #group.gemList + 1
	group.gemList[slot] = gem
	local ok, output = pcall(calcFunc, nil, useFullDPS, options)
	group.gemList[slot] = nil
	if prospectiveGroup then
		table.remove(list, prospectiveGroup)
	end
	return ok, output
end

-- GemSelectControl:UpdateSortCache and CalcOutputWithThisGem: for a gem picker on a group, which
-- supports can support its skills, and the sort stat with each candidate added. Like PoB, only
-- supports that fit and skill gems with a global effect (auras, heralds) are calculated.
function af_rank_gems(groupPosition, supports)
	requireCalculated()
	local skillsTab = build.skillsTab
	local group = groupPosition and skillsTab.socketGroupList[groupPosition + 1]
	if groupPosition and not group then
		error("no socket group " .. tostring(groupPosition))
	end
	local field = skillsTab.sortGemsByDPSField or "CombinedDPS"
	local useFullDPS = field == "FullDPS"
	local function value(output)
		return useFullDPS and output.FullDPS or (output.Minion and output.Minion.CombinedDPS) or output[field] or 0
	end
	local calcFunc, base = build.calcsTab:GetMiscCalculator()
	local options = { nodeAlloc = true, requirementsItems = true, requirementsGems = true, skipEHP = field ~= "TotalEHP", fullDPSOnly = useFullDPS }
	local ranked = { }
	for id, gemData in pairs(build.data.gems) do
		local effect = gemData.grantedEffect
		if (effect.support == true) == (supports == true) and not effect.fromItem and not effect.fromTree then
			local canSupport = false
			if effect.support and group then
				for _, activeSkill in ipairs(group.displaySkillList or { }) do
					if calcLib.canGrantedEffectSupportActiveSkill(effect, activeSkill) then
						canSupport = true
						break
					end
				end
			end
			local entry = { id = id, can_support = canSupport }
			if canSupport or (effect.hasGlobalEffect and not effect.support) then
				local ok, output = calcWithGem(calcFunc, group, gemAtDefaults(id), useFullDPS, options)
				if ok and output then
					entry.value = value(output)
				end
			end
			table.insert(ranked, entry)
		end
	end
	return { field = field, base = value(base), gems = ranked }
end

-- Where getSkillAssetByName finds a skill's background art: "<atlas>/<layer>", and the part of
-- the layer the art fills.
local function gemBackground(id)
	for file, entries in pairs(data.skillAssets and data.skillAssets.ddsCoords or { }) do
		local entry = file:match("^gem%-backgrounds_") and entries[id]
		if type(entry) == "table" and entry[5] then
			local atlasWidth, atlasHeight = file:match("_(%d+)_(%d+)_")
			return {
				art = file .. "/" .. entry[5],
				width = entry[3] + 1,
				height = entry[4] + 1,
				atlas_width = tonumber(atlasWidth),
				atlas_height = tonumber(atlasHeight),
			}
		end
	end
	return nil
end

-- GemSelectControl's tooltip for a gem: a gem in a socket group ({ group, gem }, positions from 0),
-- as when hovering it, or any gem by id ({ id }) at the Gem Options' default level and quality, as
-- in the gem picker's list. With a group ({ id, group }), also what adding the gem to it would
-- change, as the picker's "Selecting this gem will give you:" (CalcOutputWithThisGem, a full calc).
function af_gem_tooltip(target)
	requireCalculated()
	local skillsTab = build.skillsTab
	local gemInstance
	local id = target.id or target.new_group
	if id then
		gemInstance = gemAtDefaults(id)
	else
		local group = skillsTab.socketGroupList[(target.group or -1) + 1]
		gemInstance = group and group.gemList[(target.gem or -1) + 1]
		if not (gemInstance and gemInstance.gemData) then
			error("no gem " .. tostring(target.gem) .. " in socket group " .. tostring(target.group))
		end
	end
	local changes
	if target.new_group or (target.id and target.group) then
		local group = target.group and skillsTab.socketGroupList[target.group + 1]
		if target.group and not group then
			error("no socket group " .. tostring(target.group))
		end
		local calcFunc, calcBase = build.calcsTab:GetMiscCalculator()
		local ok, output = calcWithGem(calcFunc, group, copyTable(gemInstance, true), skillsTab.sortGemsByDPSField == "FullDPS")
		if not ok then
			error(output)
		end
		changes = allStatChanges(calcBase, output)
	end
	local tooltip = tooltipRecorder()
	LoadModule("Classes/GemTooltip").AddGemTooltip(tooltip, build, gemInstance, { })
	local effect = gemInstance.gemData.grantedEffect
	return {
		icon = gemIcon(effect),
		background = gemBackground(effect.id),
		lineage = effect.isLineage == true,
		lines = tooltip.lines,
		changes = changes,
	}
end

-- One change on the Skills tab, made as SkillsTab and SkillListControl make it: the change,
-- ProcessSocketGroup, an undo state, then a calculation. `edit.kind` names it; positions count
-- from 0.
function af_edit_skills(edit)
	requireCalculated()
	local skillsTab = build.skillsTab
	local list = skillsTab.socketGroupList
	local kind = edit.kind
	local function refused(message)
		return { changed = false, message = message }
	end

	if kind == "undo" or kind == "redo" then
		if kind == "undo" and not skillsTab.undo[2] or kind == "redo" and not skillsTab.redo[1] then
			return { changed = false }
		end
		if kind == "undo" then
			skillsTab:Undo()
		else
			skillsTab:Redo()
		end
		recalculateSettled()
		return { changed = true }
	end

	if kind == "new_group" or kind == "new_group_with_gem" then
		local group = newSocketGroup()
		if kind == "new_group_with_gem" then
			group.gemList[1] = gemAtDefaults(edit.gem_id)
		end
		skillsTab:ProcessSocketGroup(group)
		table.insert(list, group)
	else
		local groupIndex = (edit.group or -1) + 1
		local group = list[groupIndex]
		if not group then
			error("no socket group " .. tostring(edit.group))
		end
		if kind == "set_main" then
			build.mainSocketGroup = groupIndex
			if edit.skill then
				group.mainActiveSkill = edit.skill + 1
			end
		elseif kind == "stat_set" or kind == "part" then
			local activeSkill = group.displaySkillList and group.displaySkillList[(edit.skill or 0) + 1]
			local effect = activeSkill and activeSkill.activeEffect
			if not effect or not effect.srcInstance then
				return refused("That skill isn't in this group any more.")
			end
			local source = effect.srcInstance
			if kind == "stat_set" then
				source.statSet = source.statSet or { }
				source.statSet[effect.grantedEffect.id] = edit.index + 1
			else
				source.skillPart = edit.index + 1
			end
		elseif kind == "weapon_set" then
			local set = (edit.set or -1) + 1
			local count = build.itemsTab:GetWeaponSetCount()
			if set < 1 or set > count then
				error("no weapon set " .. tostring(edit.set))
			end
			local _, fixed = weaponSets(group)
			if fixed then
				return refused(fixed)
			end
			if edit.enabled then
				if not skillsTab:IsSocketGroupWeaponSetValid(group, set) then
					return refused("This skill can't be used with the weapons in set " .. set .. ".")
				end
			else
				local otherEnabled = false
				for other = 1, count do
					otherEnabled = otherEnabled or other ~= set and group["set" .. other] ~= false
				end
				if not otherEnabled then
					return refused("A skill has to be used in at least one weapon set.")
				end
			end
			group["set" .. set] = edit.enabled == true
		elseif kind == "group" then
			if edit.enabled ~= nil then
				group.enabled = edit.enabled
			end
			if edit.full_dps ~= nil then
				group.includeInFullDPS = edit.full_dps
			end
			if edit.label ~= nil then
				group.label = edit.label
				skillsTab:ProcessSocketGroup(group)
			end
		elseif kind == "delete_group" then
			if group.source then
				return refused("This group comes from an equipped item, so it can't be deleted.")
			end
			table.remove(list, groupIndex)
			if skillsTab.displayGroup == group then
				skillsTab:SetDisplayGroup()
			end
			if (build.mainSocketGroup or 1) > groupIndex then
				build.mainSocketGroup = build.mainSocketGroup - 1
			end
			local input = build.calcsTab.input
			if (input.skill_number or 1) > groupIndex then
				input.skill_number = input.skill_number - 1
			end
		elseif kind == "add_gem" then
			table.insert(group.gemList, gemAtDefaults(edit.gem_id))
			skillsTab:ProcessSocketGroup(group)
		elseif kind == "gem" or kind == "remove_gem" then
			local gemIndex = (edit.gem or -1) + 1
			local gem = group.gemList[gemIndex]
			if not gem then
				error("no gem " .. tostring(edit.gem) .. " in socket group " .. tostring(edit.group))
			end
			if generatedGem(group, gemIndex) then
				return refused("This skill comes from an equipped item, so it can't be changed here.")
			end
			if kind == "remove_gem" then
				table.remove(group.gemList, gemIndex)
			else
				if edit.level then
					gem.level = edit.level
				end
				if edit.count then
					gem.count = edit.count
				end
				if edit.corruption then
					local option = corruptions[edit.corruption]
					if not option then
						error("unknown corruption " .. tostring(edit.corruption))
					end
					gem.corrupted = option.corrupted
					gem.corruptLevel = option.level
				end
				if edit.quality then
					gem.quality = edit.quality
				end
				if edit.enabled ~= nil then
					if not (gem.gemData and gem.gemData.vaalGem) then
						gem.enableGlobal1 = true
						gem.enableGlobal2 = true
					end
					gem.enabled = edit.enabled
				end
			end
			skillsTab:ProcessSocketGroup(group)
		else
			error("unknown skill edit " .. tostring(kind))
		end
	end
	recalculateSettled()
	skillsTab:AddUndoState()
	return { changed = true }
end

-- Items tab -------------------------------------------------------------------------------------

local function itemRunes(item)
	local runes = {}
	for index = 1, item.itemSocketCount do
		runes[index] = item.runes[index] or "None"
	end
	return runes
end

local function runeOptions(item, equipped)
	local choices = {}
	for _, rune in ipairs(build.itemsTab:GetValidRunesForItem(item)) do
		if not equipped or equipped[rune.name] then
			table.insert(choices, { name = rune.name, category = rune.type or "None", lines = rune.lines, level = rune.req, limit = rune.limit })
		end
	end
	return choices
end

local function equippedRunes(item)
	local equipped = {}
	for _, name in ipairs(itemRunes(item)) do
		if name ~= "None" then equipped[name] = true end
	end
	return next(equipped) and runeOptions(item, equipped) or {}
end

local function itemSummary(item)
	return {
		id = item.id,
		name = item.name,
		title = item.title,
		base = item.baseName and (item.baseName:gsub(" %(.+%)", "")),
		rarity = item.rarity,
		color = hexColor(colorCodes[item.rarity]),
	}
end

local function slotShown(slot)
	if type(slot.shown) == "function" then
		return slot.shown() == true
	end
	return slot.shown ~= false
end

-- PoB keeps a flask's or charm's checkbox on its slot; only those slots have one.
local function slotActive(slot)
	if slot.controls.activate then
		return slot.active == true
	end
	return nil
end

local function craftBase(name)
	return assert(data.itemBases[name] or data.getItemBase(name), "unknown item base " .. name)
end

local function baseFitsSlot(name, slotName, tab)
	local base = craftBase(name)
	return (tab or build.itemsTab):IsItemValidForSlot({
		base = base, baseName = base.name, type = base.type, rarity = "RARE",
	}, slotName)
end

local function offhandBlocker(slot)
	if baseWeaponSlotName(slot.slotName) ~= "Weapon 2" then return nil end
	local tab = build.itemsTab
	local mainHand = tab.activeItemSet[weaponSetSlotName("Weapon 1", slot.weaponSet)]
	local weapon = tab.items[mainHand.selItemId]
	if not weapon then return nil end
	for name in pairs(data.itemBasesByName) do
		if baseFitsSlot(name, slot.slotName) then return nil end
	end
	return itemSummary(weapon)
end

-- The slots PoB's Items tab lists, in its order: the active weapon set's weapons, armour,
-- jewellery, charms, flasks, the tree's allocated jewel sockets and sockets on equipped items.
-- Each slot names the items PoB's dropdown for it offers.
function af_items()
	requireCalculated()
	local itemsTab = build.itemsTab
	itemsTab:UpdateSockets()
	local sets = { }
	for _, id in ipairs(itemsTab.itemSetOrderList) do
		table.insert(sets, { id = id, title = itemsTab.itemSets[id].title or "Default" })
	end
	local slots = { }
	for _, slot in ipairs(itemsTab.orderedSlots) do
		if slotShown(slot) then
			local choices = { }
			for _, id in ipairs(itemsTab.itemOrderList) do
				local item = itemsTab.items[id]
				if item and itemsTab:IsItemValidForSlot(item, slot.slotName) then
					table.insert(choices, id)
				end
			end
			local item = itemsTab.items[slot.selItemId]
			table.insert(slots, {
				name = slot.slotName,
				label = slot.label,
				place = baseWeaponSlotName(slot.slotName),
				blocked_by = not item and #choices == 0 and offhandBlocker(slot) or nil,
				node = slot.nodeId,
				parent = slot.parentSlot and slot.parentSlot.slotName,
				item = item and itemSummary(item),
				runes = item and itemRunes(item) or {},
				equipped_runes = item and equippedRunes(item) or {},
				active = slotActive(slot),
				choices = choices,
			})
		end
	end
	local owners = {}
	for _, v in ipairs(orderedVariants()) do
		local function record(id)
			if not id or id == 0 then return end
			local names = owners[id] or {}
			if names[#names] ~= v.name then table.insert(names, v.name) end
			owners[id] = names
		end
		local slots = v.active and itemsTab.slots or itemsTab.itemSets[v.item]
		for _, slot in pairs(slots) do
			if type(slot) == "table" then record(slot.selItemId) end
		end
		for _, id in pairs(build.treeTab.specList[v.tree].jewels) do record(id) end
	end
	local items = { }
	for _, id in ipairs(itemsTab.itemOrderList) do
		local item = itemsTab.items[id]
		if item then
			local slot, otherSet = itemsTab:GetEquippedSlotForItem(item)
			table.insert(items, { item = itemSummary(item), owners = owners[id] or {}, runes = itemRunes(item), slot = slot and not otherSet and slot.slotName or nil })
		end
	end
	return {
		item_set = itemsTab.activeItemSetId,
		item_sets = sets,
		weapon_set = itemsTab.activeItemSet.weaponSet or 1,
		weapon_sets = itemsTab:GetWeaponSetCount(),
		slots = slots,
		items = items,
		can_undo = itemsTab.undo[2] ~= nil,
		can_redo = itemsTab.redo[1] ~= nil,
	}
end

-- One of PoB's "^7...\n(replacing ^x...)" tooltip headings as lines of colour runs.
local function headingLines(text)
	local lines, color = { }, "#ffffff"
	for line in (text .. "\n"):gmatch("([^\n]*)\n") do
		local runs
		runs, color = colorRuns(line, color)
		if runs[1] then
			table.insert(lines, runs)
		end
	end
	return lines
end

function af_item_bases(slotName)
	if slotName then
		requireCalculated()
		assert(build.itemsTab.slots[slotName], "no item slot " .. slotName)
	end
	local names = {}
	for name in pairsSortByKey(data.itemBasesByName) do
		if not slotName or baseFitsSlot(name, slotName) then
			table.insert(names, name)
		end
	end
	return names
end

local function catalog(rare)
	while main.onFrameFuncs.LoadItems do
		main.onFrameFuncs.LoadItems()
	end
	return (rare and main.rareDB or main.uniqueDB).list
end

local function catalogCopy(name, rare)
	local source = assert(catalog(rare)[name], "Unknown catalog item: " .. name)
	local item = new("Item"):Item(source.raw, source.rarity)
	item:NormaliseQuality()
	return item
end

local function itemScorer(slotName, sort, calculator)
	local field = sort == "Build" and "FullDPS" or sort
	local stat
	for _, option in ipairs(data.powerStatList) do
		if option.stat == field and not option.ignoreForItems then
			stat = option
			break
		end
	end
	assert(stat, "Unknown item sort")
	local calc = calculator or build.calcsTab:GetMiscCalculator()
	return function(item)
		local args = item.base.flask and { toggleFlask = item } or item.base.charm and { toggleCharm = item }
			or { repSlotName = slotName, repItem = item }
		local output = calc(args, sort == "FullDPS" or sort == "Build", nil, sort ~= "Build" and not stat.requiresEHP)
		local value = data.powerStatList.GetFromOutput(output, stat)
		return isFinite(value) and value or -math.huge, output
	end
end

function af_item_catalog(slotName, rare, sort)
	requireCalculated()
	local tab = build.itemsTab
	assert(tab.slots[slotName], "Unknown equipment slot")
	local output = build.calcsTab.mainOutput
	local entries = {}
	for name, item in pairsSortByKey(catalog(rare)) do
		if tab:IsItemValidForSlot(item, slotName) then
			local req = item.requirements or {}
			local summary = itemSummary(item)
			summary.id = #entries + 1
			summary.name = name
			table.insert(entries, {
				item = summary, raw = item:BuildRaw(), category = item.type,
				league = item.league,
				obtainable = item.source ~= "No longer obtainable" and item.league ~= "Race Events",
				meets_level = (req.level or 0) <= build.characterLevel,
				meets_attributes = (req.strMod or 0) <= output.Str and (req.dexMod or 0) <= output.Dex and (req.intMod or 0) <= output.Int,
			})
		end
	end
	if sort ~= "Name" then
		local score = itemScorer(slotName, sort)
		local scores = {}
		for _, entry in ipairs(entries) do
			scores[entry] = score(catalogCopy(entry.item.name, rare))
		end
		table.sort(entries, function(a, b)
			if scores[a] == scores[b] then return a.item.name < b.item.name end
			return scores[a] > scores[b]
		end)
	end
	return entries
end

local function renderItemTooltip(item, slot)
	local itemsTab = build.itemsTab
	local tooltip = tooltipRecorder()
	local comparisons = { }
	local addStatCompares = build.AddStatComparesToTooltip
	build.AddStatComparesToTooltip = function(_, _, baseOutput, compareOutput, header)
		local changes = allStatChanges(baseOutput, compareOutput)
		table.insert(comparisons, { heading = headingLines(header), changes = changes })
		return #changes
	end
	local ok, err = pcall(itemsTab.AddItemTooltip, itemsTab, tooltip, item, slot)
	build.AddStatComparesToTooltip = addStatCompares
	if not ok then
		error(err, 0)
	end
	return {
		rarity = item.rarity,
		color = hexColor(colorCodes[item.rarity]),
		runic = tooltip.runicItem == true,
		lines = recordedLines(tooltip),
		comparisons = comparisons,
	}
end

function af_item_tooltip(target)
	requireCalculated()
	local item = assert(build.itemsTab.items[target.id], "no item " .. tostring(target.id))
	local slot = target.slot and assert(build.itemsTab.slots[target.slot], "no item slot " .. tostring(target.slot))
	return renderItemTooltip(item, slot)
end

function af_catalog_tooltip(slotName, name, rare)
	requireCalculated()
	return renderItemTooltip(catalogCopy(name, rare), assert(build.itemsTab.slots[slotName]))
end

local function referencedItems(includeActive)
	local tab, used = build.itemsTab, {}
	for id, set in pairs(tab.itemSets) do
		if includeActive or id ~= tab.activeItemSetId then
			for _, slot in pairs(set) do
				if type(slot) == "table" and slot.selItemId then used[slot.selItemId] = true end
			end
		end
	end
	for _, spec in ipairs(build.treeTab.specList) do
		if includeActive or spec ~= build.spec then
			for _, id in pairs(spec.jewels) do used[id] = true end
		end
	end
	if includeActive then
		for _, slot in pairs(tab.slots) do
			if slot.selItemId then used[slot.selItemId] = true end
		end
	end
	return used
end

-- One change on the Items tab, made as ItemsTab and ItemSlotControl make it, with an undo state
-- and a calculation. `edit.kind` names it.
function af_edit_items(edit)
	requireCalculated()
	local itemsTab = build.itemsTab
	local kind = edit.kind
	local function refused(message)
		return { changed = false, message = message }
	end
	local function slotNamed(name)
		local slot = itemsTab.slots[name or ""]
		if not slot then
			error("no item slot " .. tostring(name))
		end
		return slot
	end

	if kind == "undo" or kind == "redo" then
		if kind == "undo" and not itemsTab.undo[2] or kind == "redo" and not itemsTab.redo[1] then
			return { changed = false }
		end
		if kind == "undo" then
			itemsTab:Undo()
		else
			itemsTab:Redo()
		end
		for name, slot in pairs(itemsTab.slots) do
			if slot.controls.activate then
				slot.active = itemsTab.activeItemSet[name].active
				slot.controls.activate.state = slot.active
			end
		end
		recalculateSettled()
		return { changed = true }
	end

	if kind == "import_item" then
		local slot = slotNamed(edit.slot)
		local item = catalogCopy(edit.name, edit.rare)
		if not slotShown(slot) or not itemsTab:IsItemValidForSlot(item, slot.slotName) then
			return refused(item.name .. " can't go in " .. slot.label .. ".")
		end
		itemsTab:AddItem(item, true)
		slot:SetSelItemId(item.id)
		itemsTab:PopulateSlots()
		itemsTab:AddUndoState()
		recalculateSettled()
		return { changed = true, item = item.id }
	elseif kind == "equip" then
		local slot = slotNamed(edit.slot)
		local id = edit.item or 0
		if id ~= 0 then
			local item = itemsTab.items[id]
			if not item then
				error("no item " .. tostring(id))
			end
			if not itemsTab:IsItemValidForSlot(item, slot.slotName) then
				return refused(item.name .. " can't go in " .. slot.label .. ".")
			end
		end
		if slot.selItemId == id then
			return { changed = false }
		end
		slot:SetSelItemId(id)
		itemsTab:PopulateSlots()
	elseif kind == "active" then
		local slot = slotNamed(edit.slot)
		if not slot.controls.activate then
			error(slot.slotName .. " can't be switched on or off")
		end
		if slot.selItemId == 0 then
			return refused("There is nothing in " .. slot.label .. " to switch on.")
		end
		slot.active = edit.active == true
		slot.controls.activate.state = slot.active
		itemsTab.activeItemSet[slot.slotName].active = slot.active
	elseif kind == "create_item_set" or kind == "copy_item_set" or kind == "rename_item_set" then
		local source = itemsTab.itemSets[edit.id or -1]
		if kind ~= "create_item_set" and not source then
			error("no item set " .. tostring(edit.id))
		end
		local title = edit.title:match("^%s*(.-)%s*$")
		if title == "" then
			return refused("Enter a name for the item set.")
		end
		if kind == "rename_item_set" then
			if title == (source.title or "Default") then
				return { changed = false }
			end
			itemsTab:RenameItemSet(edit.id, title)
		else
			itemsTab:SetActiveItemSet(makeItemSet(itemsTab, title, source), true)
		end
		build:SyncLoadouts()
	elseif kind == "delete_item_set" then
		local index = isValueInArray(itemsTab.itemSetOrderList, edit.id)
		if not index then
			error("no item set " .. tostring(edit.id))
		end
		if #itemsTab.itemSetOrderList == 1 then
			return refused("Keep at least one item set.")
		end
		checkVariantSet("item", edit.id)
		itemsTab:DeleteItemSet(edit.id, index)
		if itemsTab.activeItemSetId == edit.id then
			itemsTab:SetActiveItemSet(itemsTab.itemSetOrderList[math.max(1, index - 1)], true)
		end
		build:SyncLoadouts()
	elseif kind == "duplicate" or kind == "quick_equip" then
		local item = itemsTab.items[edit.item or -1]
		if not item then
			error("no item " .. tostring(edit.item))
		end
		if kind == "duplicate" then
			itemsTab:AddItem(new("Item"):Item(item:BuildRaw()), true)
		else
			local primary = item:GetPrimarySlot()
			if primary and not itemsTab.slots[primary] and itemsTab.slots[primary .. " 1"] then
				primary = primary .. " 1"
			end
			local slot = itemsTab.slots[primary]
			if not slot then
				return refused("Choose a slot for " .. item.name .. ".")
			end
			local alternate = primary:gsub(" 1$", " 2")
			if slot.weaponSet then
				local weaponSet = itemsTab.activeItemSet.weaponSet or 1
				primary = weaponSetSlotName(primary, weaponSet)
				alternate = weaponSetSlotName(alternate, weaponSet)
			end
			local primaryValid = itemsTab:IsItemValidForSlot(item, primary)
			if (edit.second or not primaryValid) and alternate ~= primary and itemsTab.slots[alternate]
					and itemsTab:IsItemValidForSlot(item, alternate) then
				primary = alternate
			elseif not primaryValid then
				return refused(item.name .. " can't go in " .. slot.label .. ".")
			end
			slot = itemsTab.slots[primary]
			slot:SetSelItemId(slot.selItemId == item.id and 0 or item.id)
		end
		itemsTab:PopulateSlots()
	elseif kind == "sort_items" then
		if #itemsTab.itemOrderList < 2 then
			return { changed = false }
		end
		itemsTab:SortItemList()
		recalculateSettled()
		return { changed = true }
	elseif kind == "delete_unused" then
		local used = referencedItems(true)
		local changed = false
		for index = #itemsTab.itemOrderList, 1, -1 do
			local id = itemsTab.itemOrderList[index]
			if not used[id] then
				itemsTab:DeleteItem(itemsTab.items[id], true)
				changed = true
			end
		end
		if not changed then
			return { changed = false }
		end
		itemsTab:PopulateSlots()
	elseif kind == "weapon_set" then
		local set = edit.set or 0
		if set < 1 or set > itemsTab:GetWeaponSetCount() then
			error("no weapon set " .. tostring(edit.set))
		end
		if itemsTab.activeItemSet.weaponSet == set then
			return { changed = false }
		end
		itemsTab.activeItemSet.weaponSet = set
	elseif kind == "item_set" then
		if not itemsTab.itemSets[edit.id or -1] then
			error("no item set " .. tostring(edit.id))
		end
		if itemsTab.activeItemSetId == edit.id then
			return { changed = false }
		end
		itemsTab:SetActiveItemSet(edit.id)
	elseif kind == "craft" then
		return af_craft_item(edit.draft)
	elseif kind == "paste" then
		itemsTab:SetDisplayItem()
		itemsTab:CreateDisplayItemFromRaw(edit.text or "", true)
		local item = itemsTab.displayItem
		if not item then
			return refused("Path of Building couldn't read that as an item. Copy it in the game with Ctrl+C over the item.")
		end
		itemsTab:AddDisplayItem()
		recalculateSettled()
		return { changed = true, item = item.id }
	elseif kind == "delete" then
		local item = itemsTab.items[edit.item or -1]
		if not item then
			error("no item " .. tostring(edit.item))
		end
		if referencedItems(false)[item.id] then
			return refused("Another item set or passive tree uses this item. Unequip it there before deleting it.")
		end
		itemsTab:DeleteItem(item)
		recalculateSettled()
		return { changed = true }
	else
		error("unknown item edit " .. tostring(kind))
	end
	itemsTab:AddUndoState()
	recalculateSettled()
	return { changed = true }
end

local function newCraftItem(baseName, rarity, quality)
	local base = craftBase(baseName)
	rarity = (rarity or "RARE"):upper()
	assert(rarity == "NORMAL" or rarity == "MAGIC" or rarity == "RARE", "invalid crafting rarity " .. rarity)
	if base.type == "Transcendent Limb" then
		rarity = "NORMAL"
	elseif rarity == "RARE" and (base.flask or base.type == "Charm" or base.type == "Prospero's Coin"
		or (base.type == "Jewel" and base.subType == "Charm")) then
		rarity = "MAGIC"
	end

	local item = new("Item"):Item()
	item.base = base
	item.baseName = base.name
	item.rarity = rarity
	item.title = rarity == "RARE" and "New Item" or nil
	item.crafted = rarity ~= "NORMAL"
	item.charmLimit = base.charmLimit
	item.spiritValue = base.spiritValue
	item.runes = { }
	item.runeModLines = { }
	item.enchantModLines = { }
	item.classRequirementModLines = { }
	item.implicitModLines = { }
	item.explicitModLines = { }
	for index, line in ipairs(base.implicitLines) do
		table.insert(item.implicitModLines, { line = line, modTags = base.implicitModTypes and base.implicitModTypes[index] })
	end
	if base.variantList then
		item.variantList = base.variantList
		item.variant = 1
	end
	if base.type == "Jewel" and base.subType == "Radius" then
		item.jewelRadiusLabel = "Small"
	end
	if base.weapon or base.armour or base.tags.wand or base.tags.staff or base.tags.sceptre then
		item.itemSocketCount = base.socketLimit
	end
	item:NormaliseQuality()
	item.quality = quality or item.quality
	item:BuildAndParseRaw()
	return item
end

function af_base_details(name)
	local item = newCraftItem(name, "NORMAL", 0)
	local req = item.requirements or {}
	local weapon = item.weaponData and item.weaponData[1]
	return {
		name = name, category = item.type, implicits = item.base.implicitLines,
		requirements = { level = req.level or 0, str = req.strMod or 0, dex = req.dexMod or 0, int = req.intMod or 0 },
		physical_dps = weapon and (weapon.PhysicalDPS or 0),
		attacks_per_second = weapon and weapon.AttackRate,
		reload_seconds = weapon and weapon.ReloadTime,
	}
end

local function draftSourceText(existing)
	local source = copyTableSafe(existing, true, true)
	source.runeModLines = { }
	for index, line in ipairs(existing.runeModLines or { }) do
		source.runeModLines[index] = copyTable(line, true)
	end
	return source:BuildRaw()
end

local draftAffixKinds = { "prefix", "suffix" }
local draftAffixLists = { prefix = "prefixes", suffix = "suffixes" }
local draftAffixControls = { controls = { craftingSorting = { GetSelValue = function() return { } end } } }

local function draftRoll(roll)
	assert(isFinite(roll) and roll >= 0 and roll <= 1, "modifier roll must be between 0 and 1")
	return roll
end

local function previewRoll(roll)
	local value = type(roll) == "table" and roll[1] or roll
	return math.max(0, math.min(1, tonumber(value) or 0.5))
end

local function draftAffixGroups(item, kind, index)
	local control = { slider = { } }
	build.itemsTab.UpdateAffixControl(draftAffixControls, control, item, kind == "prefix" and "Prefix" or "Suffix",
		draftAffixLists[kind], index)
	return control.list
end

local function draftAffixChoices(item, kind, index)
	local groups = draftAffixGroups(item, kind, index)
	local choices = { }
	for choiceIndex = 2, #groups do
		for _, id in ipairs(groups[choiceIndex].modList) do
			local mod = item.affixes[id]
			local lines = { unpack(mod) }
			table.insert(choices, {
				id = id,
				label = mod.affix or lines[1] or id,
				lines = lines,
				level = mod.level,
				has_range = table.concat(lines):match("%(%-?[%d%.]+%-%-?[%d%.]+%)") ~= nil,
			})
		end
	end
	return choices
end

function af_regex_affixes(baseName, similar)
	local item = newCraftItem(baseName)
	local result = { similar = {}, mods = {} }
	local function add(kind, group, level, lines)
		if #lines > 0 then
			table.insert(result.mods, { kind = kind, group = group, level = level or 0, lines = lines })
		end
	end
	for name in pairsSortByKey(data.itemBasesByName) do
		local base = craftBase(name)
		if base.type == item.type and name ~= baseName then table.insert(result.similar, name) end
	end
	for _, mod in pairs(item.affixes or {}) do
		if (mod.type == "Prefix" or mod.type == "Suffix") and item:GetModSpawnWeight(mod) > 0 then
			add(mod.type, mod.group, mod.level, { unpack(mod) })
		end
	end
	for _, mod in pairs(data.itemMods.Corruption) do
		if mod.type == "Corrupted" and item:GetModSpawnWeight(mod) > 0 then
			add("Corrupted", mod.group, mod.level, { unpack(mod) })
		end
	end
	for name, unique in pairs(catalog(false)) do
		if unique.baseName == item.baseName or (similar and unique.type == item.type) then
			for _, line in ipairs(unique.explicitModLines) do
				add("Unique", name, 0, { line.line })
			end
		end
	end
	return result
end

local function adviceBase(slotName, effect, calculator, previewTab)
	local main = baseWeaponSlotName(slotName) == "Weapon 1"
	local types = main and effect and effect.weaponTypes
	local families = {}
	for name in pairsSortByKey(data.itemBasesByName) do
		local base = craftBase(name)
		local level = base.req and base.req.level or 1
		local family = base.type .. (base.subType or "")
		local current = families[family]
		local rank = level <= build.characterLevel and level or -level
		if not base.tags.not_for_sale and base.type ~= "Transcendent Limb" and (not current or rank > current.rank)
			and baseFitsSlot(name, slotName, previewTab) then
			families[family] = { name = name, rank = rank }
		end
	end
	local score = itemScorer(slotName, "Build", calculator)
	local best, bestPriority, bestValue
	for _, choice in pairsSortByKey(families) do
		local item = newCraftItem(choice.name)
		if item.affixes and item.affixLimit > 0 then
			local priority = 0
			if types and types[item.type] then priority = 3
			elseif main and effect and effect.skillTypes and effect.skillTypes[SkillType.Minion] and item.type == "Sceptre" then priority = 2
			elseif main and effect and effect.skillTypes and effect.skillTypes[SkillType.Spell] and item.type == "Wand" then priority = 1 end
			local dps, output = score(item)
			local value = main and dps or output.TotalEHP or 0
			if not best or priority > bestPriority or priority == bestPriority and value > bestValue then
				best, bestPriority, bestValue = item, priority, value
			end
		end
	end
	return assert(best, "No rare bases available for this slot")
end

local function adviceCalculator(slotName, effect)
	local env = build.calcsTab.mainEnv
	local mainName = weaponSetSlotName("Weapon 1", env.weaponSet)
	local tab = build.itemsTab
	local slot = tab.slots[slotName]
	if slot.weaponSet and not tab.items[slot.selItemId] then
		local calc = build.calcsTab:GetMiscCalculator()
		local function forGroup(index)
			return function(args, ...)
				args.weaponSet = slot.weaponSet
				args.mainSocketGroup = index
				return calc(args, ...)
			end
		end
		if baseWeaponSlotName(slotName) ~= "Weapon 1" or not effect or not effect.skillTypes[SkillType.ShieldSkill] then
			return forGroup()
		end
		for i, group in ipairs(build.skillsTab.socketGroupList) do
			local active = group.displaySkillList and group.displaySkillList[group.mainActiveSkill or 1]
			local other = active and active.activeEffect.grantedEffect
			if group.enabled and other and other.weaponTypes and other.skillTypes[SkillType.Attack]
				and other.skillTypes[SkillType.Hit] and not other.skillTypes[SkillType.NonWeaponAttack]
				and group["set"..slot.weaponSet] ~= false then
				return forGroup(i), nil, nil, other
			end
		end
		return forGroup()
	end
	if baseWeaponSlotName(slotName) == "Weapon 1" or not effect or not effect.weaponTypes
		or tab.items[tab.slots[mainName].selItemId] then return end
	local weapon = adviceBase(mainName, effect)
	local slots = copyTable(tab.orderedSlots, true)
	local items = copyTable(tab.items, true)
	weapon.id = #items + 1
	items[weapon.id] = weapon
	for index, slot in pairs(slots) do
		if slot.slotName == mainName then
			slots[index] = setmetatable({ selItemId = weapon.id }, { __index = slot })
		end
	end
	local set = setmetatable({ [mainName] = { selItemId = weapon.id } }, { __index = tab.activeItemSet })
	local previewTab = setmetatable({ orderedSlots = slots, items = items, activeItemSet = set }, { __index = tab })
	local preview = setmetatable({ itemsTab = previewTab }, { __index = build })
	return build.calcsTab.calcs.getMiscCalculator(preview), weapon.baseName, previewTab
end

local function gearPriority(before, output, damageGain, effect, modifier, changes, slotName)
	local bonus, reason = 0, nil
	local function prefer(weight, label)
		if weight > bonus then bonus, reason = weight, label end
	end
	local function delta(stat)
		local a, b = before[stat], output[stat]
		if isFinite(a) and isFinite(b) then return b - a end
		return 0
	end
	local function utility(stat, weight, label)
		local increase = delta(stat)
		if increase > 0 and weight > 0 then
			table.insert(changes, { stat = stat, value = increase })
			prefer(weight, label)
		end
	end

	for _, attr in ipairs({ "Str", "Dex", "Int" }) do
		local missing = (before["Req"..attr] or 0) - (before[attr] or 0)
		if missing > 0 then
			utility(attr, 0.20 * math.min(1, delta(attr) / missing), "Attribute shortfall")
		end
	end
	local elemental = 0
	for _, element in ipairs({ "Fire", "Cold", "Lightning", "Chaos" }) do
		local stat = element.."Resist"
		local gap = before["Missing"..stat] or 0
		local covered = math.max(0, math.min(gap, delta(stat)))
		if element == "Chaos" then
			prefer(0.06 * math.min(1, covered / 30), "Chaos resistance gap")
		else
			elemental = elemental + covered
		end
	end
	prefer(0.15 * math.min(1, elemental / 30), "Elemental resistance gap")
	if slotName == "Boots" and delta("EffectiveMovementSpeedMod") > 0 then
		prefer(0.08, "Movement speed")
	end
	local manaGap = (before.ManaPerSecondCost or 0) - (before.ManaRegenRecovery or 0) - (before.ManaLeechGainRate or 0)
	if manaGap > 0 then
		utility("ManaRegenRecovery", 0.06 * math.min(1, delta("ManaRegenRecovery") / manaGap), "Mana sustain")
	end
	utility("StunAvoidChance", 0.04 * math.min(1, delta("StunAvoidChance") / 30), "Stun avoidance")
	if modifier:find("Stun Threshold", 1, true) and (before.StunAvoidChance or 0) < 100 and (before.StunThreshold or 0) > 0 then
		utility("StunThreshold", math.min(0.04, delta("StunThreshold") / before.StunThreshold), "Stun protection")
	end

	local ehp = before.TotalEHP
	if isFinite(ehp) and ehp > 0 and delta("TotalEHP") > 0 then
		for _, stat in ipairs({ "Life", "EnergyShield", "Armour", "Evasion" }) do
			if (before[stat] or 0) > 0 and delta(stat) > 0 then
				prefer(0.04 * math.min(1, 10 * delta("TotalEHP") / ehp),
					stat == "Life" and "Life" or "Scales your defences")
			end
		end
	end
	if damageGain > 0 and effect and effect.skillTypes then
		for _, element in ipairs({ "Physical", "Fire", "Cold", "Lightning", "Chaos" }) do
			if effect.skillTypes[SkillType[element]] and modifier:find(element.." Damage", 1, true) then
				prefer(math.min(0.10, damageGain * 0.25), "Matches skill damage")
			end
		end
		if modifier:find("Level of", 1, true) or modifier:find("Attack Speed", 1, true) or modifier:find("Cast Speed", 1, true) then
			prefer(math.min(0.06, damageGain * 0.20), "Skill scaling")
		end
	end
	return bonus, reason
end

function af_item_stat_gains(slotName, sort, baseName)
	requireCalculated()
	local tab = build.itemsTab
	local slot = assert(tab.slots[slotName], "Unknown equipment slot")
	local equipped = tab.items[slot.selItemId]
	local player = build.calcsTab.mainEnv.player
	local skill = player.mainSkill and player.mainSkill.activeEffect
	local effect = skill and skill.grantedEffect
	local calculator, weapon, previewTab, alternative = adviceCalculator(slotName, effect)
	effect = alternative or effect
	if baseName then assert(not equipped and baseFitsSlot(baseName, slotName, previewTab), "Choose a base for this empty slot") end
	local blank = equipped and newCraftItem(equipped.baseName) or baseName and newCraftItem(baseName) or adviceBase(slotName, effect, calculator, previewTab)
	assert(not (blank.base.flask or blank.base.charm or blank.type == "Jewel"), "Select a gear slot")
	assert(blank.affixes and blank.affixLimit > 0, "This base has no rare modifiers")
	local score = itemScorer(slotName, sort, calculator)
	local raw = draftSourceText(equipped or blank)
	local baseline, before = score(new("Item"):Item(raw))
	assert(isFinite(baseline), "Choose a goal with a finite value")
	local damage = before.FullDPS and "FullDPS" or "CombinedDPS"
	local metrics = {}
	if sort == "Build" then
		table.insert(metrics, { stat = damage, value = baseline })
		for _, stat in ipairs({ "TotalEHP", "Life", "EnergyShield", "Armour", "Evasion",
			"FireResist", "ColdResist", "LightningResist", "ChaosResist" }) do
			local value = before[stat]
			local missing = before["Missing"..stat]
			if value and isFinite(value) and (missing or value > 0) then
				table.insert(metrics, { stat = stat, value = value, missing = missing })
			end
		end
		if slotName == "Boots" and before.EffectiveMovementSpeedMod then
			table.insert(metrics, { stat = "EffectiveMovementSpeedMod", value = before.EffectiveMovementSpeedMod })
		end
		if before.Minion and before.Spirit and before.Spirit > 0 then
			table.insert(metrics, { stat = "Spirit", value = before.Spirit })
		end
	else
		table.insert(metrics, { stat = sort, value = baseline })
	end
	local gains = {}
	local level = build.characterLevel
	for _, kind in ipairs(draftAffixKinds) do
		local groups = draftAffixGroups(blank, kind, 1)
		for index = 2, #groups do
			local best
			for _, id in ipairs(groups[index].modList) do
				local tier = blank.affixes[id].level
				if tier <= level and (not best or tier > blank.affixes[best].level) then best = id end
			end
			if not best then goto nextGroup end
			local sample = newCraftItem(blank.baseName)
			sample[draftAffixLists[kind]][1] = { modId = best, range = 0.5 }
			sample:Craft()
			local candidate = new("Item"):Item(raw)
			local lines = {}
			for _, mod in ipairs(sample.explicitModLines) do
				table.insert(lines, mod.line)
				table.insert(candidate.explicitModLines, mod)
			end
			candidate:BuildModList()
			local value, output = score(candidate)
			local gain = value - baseline
			local changes = {}
			local modifier = table.concat(lines, " / ")
			local reason
			if sort == "Build" then gain = 0 end
			for i, metric in ipairs(metrics) do
				local nextValue = i == 1 and value or output[metric.stat]
				if nextValue and isFinite(nextValue) and nextValue ~= metric.value then
					local delta = nextValue - metric.value
					table.insert(changes, { stat = metric.stat, value = delta })
					local priority = i == 1 or metric.stat == "TotalEHP" or metric.stat == "EffectiveMovementSpeedMod" or metric.stat == "Spirit"
					if sort == "Build" and priority and metric.value > 0 then
						gain = math.max(gain, delta / metric.value)
					end
				end
			end
			if sort == "Build" then
				local extra
				extra, reason = gearPriority(before, output, baseline > 0 and (value - baseline) / baseline or 0, effect, modifier, changes, slotName)
				gain = gain + extra
			end
			if gain > 0 then
				table.insert(gains, { modifier = modifier, kind = kind, gain = gain, changes = changes,
					priority = reason, tier_level = blank.affixes[best].level })
			end
			::nextGroup::
		end
	end
	table.sort(gains, function(a, b)
		if a.gain == b.gain then return a.modifier < b.modifier end
		return a.gain > b.gain
	end)
	return { gains = gains, baseline = metrics, damage_stat = damage, skill = effect and effect.name, character_level = level,
		preview_base = not equipped and blank.baseName or nil, preview_weapon = weapon }
end

local function draftAffixSlot(item, edit)
	local listName = draftAffixLists[edit.kind]
	local list = listName and item.crafted and item[listName]
	assert(list and list[edit.index], "no craftable " .. tostring(edit.kind) .. " slot " .. tostring(edit.index))
	return list
end

local function editDraftAffixes(item, draft)
	local changed = false
	for _, edit in ipairs(draft.affixes or { }) do
		local list = draftAffixSlot(item, edit)
		local current = list[edit.index]
		local id = edit.id or "None"
		assert(id == "None" or item.affixes[id], "unknown item modifier " .. id)
		list[edit.index] = {
			modId = id,
			range = edit.roll ~= nil and draftRoll(edit.roll)
				or (id == current.modId and current.range or main.defaultItemAffixQuality or 0.5),
			fractured = id == current.modId and current.fractured,
		}
		changed = true
	end
	for _, edit in ipairs(draft.rolls or { }) do
		if edit.kind ~= "line" then
			local affix = draftAffixSlot(item, edit)[edit.index]
			assert(affix.modId ~= "None", "cannot roll an empty affix slot")
			affix.range = draftRoll(edit.roll)
			changed = true
		end
	end
	for _, edit in ipairs(draft.affixes or { }) do
		local affix = draftAffixSlot(item, edit)[edit.index]
		if affix.modId ~= "None" then
			local valid = false
			for _, choice in ipairs(draftAffixChoices(item, edit.kind, edit.index)) do
				if choice.id == affix.modId then
					valid = true
					break
				end
			end
			assert(valid, "modifier " .. affix.modId .. " is unavailable in this " .. edit.kind .. " slot")
		end
	end
	if changed then
		item:Craft()
	end
end

local function draftMaxSockets(item)
	if (item.base.socketLimit or 0) > 0 or item.socketedAugmentTypeOverride or item.itemSocketCount > 0 then
		return math.max(6, item.itemSocketCount)
	end
	return 0
end

local function editDraftSockets(item, draft)
	if draft.sockets == nil and draft.runes == nil then
		return
	end
	local count = draft.sockets or item.itemSocketCount
	assert(count <= draftMaxSockets(item), "invalid number of augment sockets")
	local runes = draft.runes or item.runes
	assert(draft.runes == nil or #runes <= count, "more runes than augment sockets")
	local choices = { }
	for _, rune in ipairs(build.itemsTab:GetValidRunesForItem(item)) do
		choices[rune.name] = rune
	end
	local selected, totals = { }, { }
	for index = 1, count do
		local name = runes[index] or "None"
		if draft.runes then
			local rune = assert(choices[name], "rune is unavailable for this item: " .. name)
			totals[name] = (totals[name] or 0) + 1
			assert(not rune.limit or totals[name] <= rune.limit, "too many copies of " .. name)
		end
		selected[index] = name
	end
	item.itemSocketCount = count
	item.runes = selected
	item:UpdateRunes()
	item:BuildAndParseRaw()
end

local function resolveItemDraft(draft)
	local itemsTab = build.itemsTab
	local existing = draft.item and assert(itemsTab.items[draft.item], "no item " .. tostring(draft.item))
	local item
	if draft.text then
		local rarity = draft.rarity and draft.rarity:upper() or (existing and existing.rarity) or "RARE"
		item = new("Item"):Item(draft.text, rarity)
	elseif draft.base then
		item = newCraftItem(draft.base, draft.rarity)
	elseif existing then
		item = new("Item"):Item(draftSourceText(existing))
	else
		error("an item, raw text, or base is required")
	end
	assert(item.base, "Couldn’t identify the item base. Paste the complete item text.")
	if existing and not draft.copy then
		assert(existing.type == item.type, "Choose the same item type when editing, or create a new item.")
	end
	editDraftAffixes(item, draft)
	editDraftSockets(item, draft)
	local changedRolls = false
	for _, edit in ipairs(draft.rolls or { }) do
		if edit.kind == "line" then
			local line = assert(item.rangeLineList[edit.index], "no ranged modifier " .. tostring(edit.index))
			line.range = draftRoll(edit.roll)
			changedRolls = true
		end
	end
	if changedRolls then
		item:BuildAndParseRaw()
	end
	local slot
	if draft.slot then
		assert(not existing or draft.copy, "an equip slot is only accepted for new items and copies")
		slot = assert(itemsTab.slots[draft.slot], "no item slot " .. draft.slot)
		assert(itemsTab:IsItemValidForSlot(item, slot.slotName), item.name .. " can't go in " .. slot.label .. ".")
	end
	return item, existing, slot
end

local function copiedGear(text)
	assert(text:find("Rarity:", 1, true), "Copy a complete item from the game with Ctrl+C.")
	assert(not text:find("\nUnidentified"), "Identify the item before comparing it.")
	return resolveItemDraft({ text = text })
end

function af_compare_drop(text)
	requireCalculated()
	local item = copiedGear(text)
	assert(not (item.base.flask or item.base.charm or item.type == "Jewel"), "Compare a weapon, armour piece or accessory.")
	local colors = {}
	for _, stat in ipairs(build.displayStats) do
		if stat.stat and stat.color then colors[stat.stat] = hexColor(stat.color) end
	end
	local tab = build.itemsTab
	local calc = build.calcsTab:GetMiscCalculator()
	local options = {}
	local function compare(slot)
		local before = calc({ weaponSet = slot.weaponSet }, true)
		local after = calc({ weaponSet = slot.weaponSet, repSlotName = slot.slotName, repItem = item }, true)
		local highlights, warnings = {}, {}
		local better, worse = false, false
		local function highlight(label, a, b, percent, key)
			if not isFinite(a) or not isFinite(b) or math.abs(b - a) < 0.001 then return end
			local delta = b - a
			local change = string.format(math.abs(delta) < 0.1 and "%+.3g" or "%+.1f", delta):gsub("%.0$", "")
			table.insert(highlights, { label = label, color = colors[key or label],
				change = change .. (percent and "%" or ""), better = b > a, minion = false })
			better = better or b > a
			worse = worse or b < a
		end
		local dps = { stat = "FullDPS" }
		highlight(before.FullDPS and "Full DPS" or "Skill DPS", data.powerStatList.GetFromOutput(before, dps), data.powerStatList.GetFromOutput(after, dps))
		highlight("Effective hit pool", before.TotalEHP, after.TotalEHP)
		highlight("Life", before.Life, after.Life)
		highlight("Energy shield", before.EnergyShield, after.EnergyShield, false, "EnergyShield")
		highlight("Spirit", before.Spirit, after.Spirit)
		if before.EffectiveMovementSpeedMod and after.EffectiveMovementSpeedMod then
			highlight("Movement speed", before.EffectiveMovementSpeedMod * 100, after.EffectiveMovementSpeedMod * 100, true)
		end
		for _, element in ipairs({ "Fire", "Cold", "Lightning", "Chaos" }) do
			local key = element.."Resist"
			highlight(element.." resistance", before[key], after[key], true, key)
			local gap = after["Missing"..key] or 0
			if gap > (before["Missing"..key] or 0) then
				table.insert(warnings, element.." resistance would be "..gap.."% below cap.")
			end
		end
		local usable = (item.requirements.level or 0) <= build.characterLevel
		if not usable then table.insert(warnings, "Requires level "..item.requirements.level..".") end
		for _, attr in ipairs({ "Str", "Dex", "Int" }) do
			local gap = (after["Req"..attr] or 0) - (after[attr] or 0)
			if gap > 0 then
				table.insert(warnings, "Build would be short "..gap.." "..attr..".")
				if gap > (before["Req"..attr] or 0) - (before[attr] or 0) then usable = false end
			end
		end
		if (after.SpiritUnreserved or 0) < 0 then table.insert(warnings, "Not enough Spirit for your reservations.") end
		if baseWeaponSlotName(slot.slotName) == "Weapon 1" then
			local off = weaponSetSlotName("Weapon 2", slot.weaponSet)
			local other = tab.items[tab.slots[off].selItemId]
			if other then
				local preview = setmetatable({ items = setmetatable({ [-1] = item }, { __index = tab.items }) }, { __index = tab })
				local set = setmetatable({ [slot.slotName] = { selItemId = -1 } }, { __index = tab.activeItemSet })
				if not preview:IsItemValidForSlot(other, off, set) then
					table.insert(warnings, "This would unequip "..other.name.." from your off hand.")
				end
			end
		end
		local changes = allStatChanges(before, after)
		local verdict = "No clear upgrade"
		if not usable then verdict = "Requirements not met"
		elseif better and (worse or #warnings > 0) then verdict = "Trade-off"
		elseif better then verdict = "Likely upgrade"
		elseif worse then verdict = "Keep current item"
		elseif #changes > 0 then verdict = "Review other changes" end
		table.insert(options, { slot = slot.slotName, highlights = highlights, changes = changes,
			warnings = warnings, verdict = verdict, usable = usable })
	end
	for _, slot in ipairs(tab.orderedSlots) do
		if slotShown(slot) and not slot.parentSlot and not slot.nodeId and slotActive(slot) == nil
			and tab:IsItemValidForSlot(item, slot.slotName) then compare(slot) end
	end
	assert(#options > 0, "No compatible equipment slot in this weapon set.")
	return { tooltip = renderItemTooltip(item, tab.slots[options[1].slot]), options = options }
end

function af_rank_runes(draft, index, sort)
	requireCalculated()
	local item, existing, slot = resolveItemDraft(draft)
	assert(index >= 1 and index <= item.itemSocketCount, "Invalid socket")
	local tab = build.itemsTab
	local score = itemScorer(slot and slot.slotName or tab:GetComparisonSlotNameForItem(existing or item), sort)
	local names, scores, copies = {}, {}, {}
	for i, name in ipairs(item.runes) do
		if i ~= index then copies[name] = (copies[name] or 0) + 1 end
	end
	local raw = item:BuildRaw()
	for _, rune in ipairs(tab:GetValidRunesForItem(item)) do
		if rune.name ~= "None" and (not rune.limit or (copies[rune.name] or 0) < rune.limit) then
			local candidate = new("Item"):Item(raw)
			candidate.runes[index] = rune.name
			candidate:UpdateRunes()
			candidate:BuildAndParseRaw()
			scores[rune.name] = score(candidate)
			table.insert(names, rune.name)
		end
	end
	table.sort(names, function(a, b)
		if scores[a] == scores[b] then return a < b end
		return scores[a] > scores[b]
	end)
	return names
end

function af_item_draft(draft)
	requireCalculated()
	local item, existing, slot = resolveItemDraft(draft)
	local itemsTab = build.itemsTab
	local affixes, rolls, runeChoices = { }, { }, { }
	if item.crafted then
		for _, kind in ipairs(draftAffixKinds) do
			for index, affix in ipairs(item[draftAffixLists[kind]]) do
				table.insert(affixes, {
					kind = kind,
					index = index,
					id = affix.modId ~= "None" and affix.modId or nil,
					roll = affix.modId ~= "None" and previewRoll(affix.range or main.defaultItemAffixQuality) or nil,
					choices = draftAffixChoices(item, kind, index),
				})
			end
		end
	end
	for index, mod in ipairs(item.rangeLineList) do
		table.insert(rolls, { kind = "line", index = index, line = mod.line, roll = previewRoll(mod.range) })
	end
	local maxSockets = draftMaxSockets(item)
	if maxSockets > 0 then
		runeChoices = runeOptions(item)
	end
	if existing and not draft.copy and not slot then
		local equipped, otherSet = itemsTab:GetEquippedSlotForItem(existing)
		slot = not otherSet and equipped or nil
	end
	return {
		name = item.name,
		base = item.baseName,
		rarity = item.rarity,
		text = item:BuildRaw(),
		tooltip = renderItemTooltip(item, slot),
		affixes = affixes,
		rolls = rolls,
		sockets = item.itemSocketCount,
		max_sockets = maxSockets,
		runes = itemRunes(item),
		rune_choices = runeChoices,
	}
end

function af_craft_item(draft)
	local item, existing, slot = resolveItemDraft(draft)
	local itemsTab = build.itemsTab
	local fork = false
	if existing and not draft.copy then
		if item:BuildRaw() == draftSourceText(existing) then
			return { changed = false }
		end
		fork = referencedItems(false)[existing.id] == true
		if not fork then item.id = existing.id end
	end
	itemsTab:AddItem(item, slot ~= nil or draft.copy or fork)
	if fork then
		for _, equipped in pairs(itemsTab.slots) do
			if equipped.selItemId == existing.id then equipped:SetSelItemId(item.id) end
		end
	elseif slot then
		slot:SetSelItemId(item.id)
	end
	itemsTab:PopulateSlots()
	itemsTab:AddUndoState()
	recalculateSettled()
	return { changed = true, item = item.id }
end

local function withEnvironment(method, globals, ...)
	local env = getfenv(method)
	setfenv(method, setmetatable(globals, { __index = env }))
	local ok, err = pcall(method, ...)
	setfenv(method, env)
	if not ok then error(err) end
end

local function recordComparison(method, write, ...)
	withEnvironment(method, { DrawString = write }, ...)
end

local function summaryActor(owner)
	local env = owner.calcsTab.mainEnv
	local minion = env.player.mainSkill and env.player.mainSkill.minion and env.minion
	return minion or env.player, minion and minion.output or owner.calcsTab.mainOutput, minion
end

local function compareSummary(tab, entry, rows)
	local a, left, am = summaryActor(build)
	local b, right, bm = summaryActor(entry)
	local stats = (am or bm) and build.minionDisplayStats or build.displayStats
	local previous
	recordComparison(tab.DrawStatList, function(column, y, _, _, _, text)
		local value = stripColors(text)
		if column == 1 then
			table.insert(rows, { label = value, color = hexColor(text), heading = previous and y > previous + 17 })
			previous = y
		elseif column == 2 then
			rows[#rows].left = value
		elseif column == 3 then
			rows[#rows].right = value
		else
			rows[#rows].difference = value
			rows[#rows].gain = text:sub(1, #colorCodes.POSITIVE) == colorCodes.POSITIVE
		end
	end, tab, 0, stats, left, right, a, b, 1, 4, 2, 3)
end

local function compareSkills(tab, entry, rows)
	local first, split, lines = nil, nil, {}
	recordComparison(tab.DrawSkills, function(x, y, _, size, _, text)
		if not first then first = x return end
		if not split then split = (first + x) / 2 return end
		if not lines[y] then
			lines[y] = { label = "", left = "", right = "", heading = size == 18 }
			table.insert(rows, lines[y])
		end
		local side = x < split and "left" or "right"
		lines[y][side] = stripColors(text)
		lines[y][side .. "_color"] = hexColor(text:match("%^x%x%x%x%x%x%x.*(%^x%x%x%x%x%x%x)") or text)
	end, tab, { x = 0, y = 0, width = 4096, height = 4096 }, entry)
end

local tradeHelpers = LoadModule("Classes/TradeHelpers")

local function compareItems(tab, entry, rows)
	local slots = { "Weapon 1", "Weapon 2", "Weapon 1 Swap", "Weapon 2 Swap" }
	if build.itemsTab:GetWeaponSetCount() == 3 or entry.itemsTab:GetWeaponSetCount() == 3 then
		table.insert(slots, "Weapon 1 Set 3")
		table.insert(slots, "Weapon 2 Set 3")
	end
	for _, name in ipairs({ "Helmet", "Body Armour", "Gloves", "Boots", "Amulet", "Ring 1", "Ring 2" }) do table.insert(slots, name) end
	if tab:ShouldShowRing3(entry) then table.insert(slots, "Ring 3") end
	if tab:ShouldShowProsperosCoins(entry) then
		table.insert(slots, "Prospero's Coin 1")
		table.insert(slots, "Prospero's Coin 2")
	end
	local function equipped(owner, name)
		local slot = owner.itemsTab.slots[name]
		return slot and owner.itemsTab.items[slot.selItemId]
	end
	local function details(item, other)
		if not item then return "" end
		local lines = {}
		recordComparison(tab.DrawItemExpanded, function(_, _, _, _, _, text)
			table.insert(lines, stripColors(text))
		end, tab, item, 0, 0, 2048, tradeHelpers.buildModMap(other))
		return table.concat(lines, "\n")
	end
	local function add(label, slot, a, b)
		table.insert(rows, {
			label = label, slot = b and slot, left = details(a, b), right = details(b, a),
			left_color = a and hexColor(colorCodes[a.rarity]), right_color = b and hexColor(colorCodes[b.rarity]),
			difference = a and (b and (a.raw == b.raw and "Match" or "Different") or "Extra") or (b and "Missing" or "Empty"),
		})
	end
	for _, name in ipairs({ "Belt", "Flask 1", "Flask 2", "Charm 1", "Charm 2", "Charm 3" }) do table.insert(slots, name) end
	for _, name in ipairs(slots) do add(name, name, equipped(build, name), equipped(entry, name)) end
	for _, group in ipairs({ tab:GetJewelComparisonSlots(entry), tab:GetItemJewelComparisonSlots(entry) }) do
		for _, j in ipairs(group) do add(stripColors(j.label), j.cSlotName or j.slotName, j.pItem, j.cItem) end
	end
end

local function compareControls(tab, entry, change)
	local editing = change ~= nil
	tab:UpdateSetSelectors(entry)
	local result = {}
	local function add(id, label, list, selected, apply)
		if editing then
			if change and id == change.id then
				local index = tonumber(change.value)
				if list then assert(list[index], "Invalid selection") end
				apply(index)
				change = nil
				return
			end
			return
		end
		local options = {}
		for i, option in ipairs(list or {}) do
			options[i] = stripColors(type(option) == "table" and (option.label or option.title or "Default") or option)
		end
		table.insert(result, { id = id, label = label, options = options, value = tostring(selected or "") })
	end
	local function version(owner, id)
		local selected
		for i, option in ipairs(tab.treeVersionDropdownList) do
			if option.value == owner.spec.treeVersion then selected = i end
		end
		add(id, "Tree version", tab.treeVersionDropdownList, selected, function(i)
			local target = tab.treeVersionDropdownList[i].value
			local class = main:LoadTree(target).classes[owner.spec.curClassId]
			assert(class and class.name == owner.spec.curClassName, owner.spec.curClassName .. " is unavailable in this tree version")
			if owner == build then
				local used, title = {}, "Tree " .. target:gsub("_", ".")
				for _, v in ipairs(variantList()) do used[v.name:lower()] = true end
				local name, n = title, 1
				while used[name:lower()] do n = n + 1; name = title .. " " .. n end
				af_edit_variant({ kind = "add", name = name, copy = true })
			end
			owner.treeTab:ConvertToVersion(target, true, false, true)
			owner.buildFlag = true
		end)
	end
	local variants, names, active = {}, {}, nil
	local function include(v)
		if not (entry.treeTab.specList[v.tree] and entry.itemsTab.itemSets[v.item]
			and entry.skillsTab.skillSets[v.skill] and entry.configTab.configSets[v.config]) then return end
		table.insert(variants, v)
		table.insert(names, v.name)
		if entry.treeTab.activeSpec == v.tree and entry.itemsTab.activeItemSetId == v.item
			and entry.skillsTab.activeSkillSetId == v.skill and entry.configTab.activeConfigSetId == v.config then
			active = #variants
		end
	end
	for _, section in ipairs(entry.xmlSectionList or {}) do
		if section.elem == "AtlasforgeVariants" then
			for _, node in ipairs(section) do
				local a = node.attrib
				if node.elem == "Variant" and a.name then
					include({ name = a.name, tree = tonumber(a.tree), item = tonumber(a.item), skill = tonumber(a.skill),
						config = tonumber(a.config), level = tonumber(a.level), main = tonumber(a.main) })
				end
			end
		end
	end
	if #variants == 0 then
		for i, spec in ipairs(entry.treeTab.specList) do
			local name = spec.title or "Default"
			local sets = build.GetLoadoutByName(entry, name) or {}
			include({ name = name, tree = i, item = sets.itemSetId or entry.itemsTab.activeItemSetId,
				skill = sets.skillSetId or entry.skillsTab.activeSkillSetId, config = sets.configSetId or entry.configTab.activeConfigSetId })
		end
	end
	add("compareVariant", "Compared variant", names, active, function(i)
		local v = variants[i]
		entry.treeTab:SetActiveSpec(v.tree)
		entry.itemsTab:SetActiveItemSet(v.item)
		entry.skillsTab:SetActiveSkillSet(v.skill)
		entry.configTab:SetActiveConfigSet(v.config)
		entry.mainSocketGroup = v.main or 1
		if v.level then
			entry.characterLevelAutoMode = v.level == 0
			if v.level > 0 then entry.characterLevel = v.level end
		end
		entry:SyncCalcsSkillSelection()
		entry:Rebuild()
	end)
	version(build, "primaryVersion")
	version(entry, "compareVersion")
	add("primaryTree", "Tree set", build.treeTab:GetSpecList(), build.treeTab.activeSpec, function(i) build.treeTab:SetActiveSpec(i) end)
	local function primarySet(id, label, owner, key, activate)
		local list, selected = {}, 1
		for i, setId in ipairs(owner[key .. "SetOrderList"]) do
			list[i] = owner[key .. "Sets"][setId].title or "Default"
			if owner["active" .. key:gsub("^.", string.upper) .. "SetId"] == setId then selected = i end
		end
		add(id, label, list, selected, function(i) activate(owner, owner[key .. "SetOrderList"][i]) end)
	end
	primarySet("primaryItems", "Item set", build.itemsTab, "item", build.itemsTab.SetActiveItemSet)
	primarySet("primaryConfig", "Config set", build.configTab, "config", build.configTab.SetActiveConfigSet)
	for _, field in ipairs({
		{ "compareSpecSelect", "Tree set" }, { "compareSkillSetSelect", "Skill set" },
		{ "compareItemSetSelect", "Item set" }, { "compareConfigSetSelect", "Config set" },
		{ "cmpSocketGroup", "Skill" }, { "cmpMainSkill", "Active skill" }, { "cmpStatSet", "Stat set" },
		{ "cmpSkillPart", "Part" }, { "cmpStageCount", "Stages" }, { "cmpMineCount", "Mines" },
		{ "cmpMinion", "Minion" }, { "cmpMinionSkill", "Minion skill" }, { "cmpMinionSkillStatSet", "Minion stats" },
	}) do
		local control = tab.controls[field[1]]
		if control:IsShown() then
			add(field[1], field[2], control.list, control.selIndex or control.buf, function(index)
				if control.list then control:SetSel(index)
				else
					assert(change.value:match("^%d*$") and #change.value <= 9, "Invalid count")
					control.changeFunc(change.value)
				end
			end)
		end
	end
	assert(not change, "Option unavailable")
	return result
end

local function powerReport(tab, entry, edit, rows)
	local metric = assert(tab.controls.comparePowerStatSelect.list[edit.metric], "Unknown metric")
	assert(metric.stat, "Select a metric")
	local categories = {}
	for _, key in ipairs(edit.categories) do categories[key] = true end
	local task = coroutine.create(tab.ComparePowerBuilder)
	repeat
		local ok, err = coroutine.resume(task, tab, entry, metric, categories)
		if not ok then error(err) end
	until coroutine.status(task) == "dead"
	local results = tab.comparePowerResults or {}
	table.sort(results, function(a, b) return a.impact > b.impact end)
	for _, item in ipairs(results) do
		table.insert(rows, {
			label = item.category, left = stripColors(item.name), right = stripColors(item.combinedImpactStr or item.impactStr),
			difference = item.perPointStr and stripColors(item.perPointStr), color = hexColor(item.categoryColor),
		})
	end
end

local function treeCopyState(spec)
	local state = {}
	spec:Save(state)
	if spec == build.spec then
		for _, slot in pairs(build.itemsTab.slots) do
			if slot.nodeId and (slot.selItemId or 0) > 0 then state[slot.nodeId .. ":jewel"] = slot.selItemId end
		end
	end
	return state
end

local function lastTreeCopy(tab)
	local history = tab.treeCopies
	local copy = history and history[#history]
	local specs = build.treeTab.specList
	if not copy or specs[#specs] ~= copy.spec or specs[copy.previousIndex] ~= copy.previous then return end
	local state = treeCopyState(copy.spec)
	if tableDeepEquals(state, copy.state) and tableDeepEquals(copy.state, state) then return copy end
end

local function syncTreeList(tree)
	tree.modFlag = true
	local selector = build.itemsTab.controls.specSelect
	selector:SetList(tree:GetSpecList())
	selector.selIndex = tree.activeSpec
	build:SyncLoadouts()
end

local function undoTreeCopy(tab)
	local copy = assert(lastTreeCopy(tab), "The copied tree has changed. Select your previous tree under Active tree.")
	local tree = build.treeTab
	local variants = variantList()
	for i, v in ipairs(variants) do
		if v.tree == #tree.specList then
			if activeVariant(v) then
				for _, previous in ipairs(variants) do
					if previous.tree == copy.previousIndex then af_edit_variant({kind = "select", name = previous.name}); break end
				end
			end
			table.remove(variants, i)
			break
		end
	end
	if build.spec == copy.spec then tree:SetActiveSpec(copy.previousIndex) end
	table.remove(tree.specList)
	table.remove(tab.treeCopies)
	syncTreeList(tree)
	recalculateSettled()
end

function af_compare(view, edit)
	requireCalculated()
	local tab = build.compareTab
	local action = edit.action
	if action == "import" then
		assert(tab:ImportBuild(edit.code, edit.name), "Could not import this comparison")
	elseif action == "select" then
		assert(tab.compareEntries[edit.index], "Unknown comparison")
		tab.activeCompareIndex = edit.index
	elseif action == "remove" then
		tab:RemoveBuild(tab.activeCompareIndex)
	end
	local result = { names = {}, active = tab.activeCompareIndex, controls = {}, rows = {}, metrics = {}, configs = {}, calcs = {} }
	for i, other in ipairs(tab.compareEntries) do result.names[i] = other.label end
	local entry = tab:GetActiveCompare()
	if not entry then return result end
	if action == "choose" then
		compareControls(tab, entry, edit)
		if edit.id:match("^primary") then recalculateSettled() end
	elseif action == "copyTree" then
		local tree = build.treeTab
		local variants, source = variantList()
		for _, v in ipairs(variants) do
			if activeVariant(v) then source = v; rememberSelection(v) end
		end
		assert(source, "Select a variant before copying a tree.")
		local copy = { previousIndex = tree.activeSpec, previous = build.spec }
		local count = #tree.specList
		local used = {}
		for _, v in ipairs(variants) do used[v.name] = true end
		for _, spec in ipairs(tree.specList) do used[spec.title or "Default"] = true end
		tab:CopyCompareSpecToPrimary(false)
		assert(#tree.specList == count + 1, "Could not copy the compared tree")
		copy.spec = tree.specList[count + 1]
		local title = copy.spec.title
		local number = 1
		while used[copy.spec.title] do
			number = number + 1
			copy.spec.title = title .. " " .. number
		end
		table.insert(variants, duplicateSetup(source, copy.spec.title, count + 1, true, true, true))
		saveVariants(variants)
		if edit.activate then af_edit_variant({ kind = "select", name = copy.spec.title }) end
		syncTreeList(tree)
		recalculateSettled()
		copy.state = treeCopyState(copy.spec)
		tab.treeCopies = tab.treeCopies or {}
		table.insert(tab.treeCopies, copy)
	elseif action == "undoTreeCopy" then
		undoTreeCopy(tab)
	elseif action == "copyConfig" then
		tab:CopyCompareConfig()
		recalculateSettled()
	elseif action == "copyItem" then
		tab:CopyCompareItemToPrimary(edit.slot, entry, edit.equip)
		recalculateSettled()
	elseif action == "config" then
		af_edit_configuration({ action = "set", id = edit.id, value = edit.value }, edit.other and entry or nil)
	elseif action == "calc" then
		if edit.other then
			calcControls(entry.calcsTab, edit.id, edit.value)
			entry:Rebuild()
		else af_edit_calcs(edit.id, edit.value) end
	end
	if entry.buildFlag then entry:Rebuild() end
	if view == "Tree" then
		local copy = lastTreeCopy(tab)
		if copy then result.undo_tree_copy = copy.spec.title end
	end
	result.controls = compareControls(tab, entry)
	if view == "Summary" then
		for i, option in ipairs(tab.controls.comparePowerStatSelect.list) do result.metrics[i] = stripColors(option.label) end
		if action == "power" then powerReport(tab, entry, edit, result.rows)
		else compareSummary(tab, entry, result.rows) end
	elseif view == "Tree" then result.allocation = af_allocation(entry)
	elseif view == "Items" then compareItems(tab, entry, result.rows)
	elseif view == "Skills" then compareSkills(tab, entry, result.rows)
	elseif view == "Calcs" then result.calcs = { af_calculations(), af_calculations(entry) }
	elseif view == "Config" then result.configs = { af_configuration(), af_configuration(entry) }
	end
	return result
end

local buySimilar = LoadModule("Classes/CompareBuySimilar")

local function applyTradeLimits(url, required, price)
	local prefix, code = url:match("^(.+/)([^/]+)$")
	local json = require("dkjson")
	local query = assert(json.decode(assert(tradeHelpers.B64GzipDecode(code))))
	local stats = {}
	for _, group in ipairs(query.stats) do
		for _, stat in ipairs(group.filters) do
			table.insert(stats, stat)
		end
	end
	if #stats > 0 then
		query.stats = { { type = "count", value = { min = required }, filters = stats } }
	end
	if price then
		query.filters = query.filters or {}
		query.filters.trade_filters = { filters = { price = { option = "exalted", max = price } } }
	end
	return prefix .. tradeHelpers.B64GzipEncode(json.encode(query))
end

function af_trade_search(other, slotName, league, status, filters, preset, text)
	local relaxed = preset == "Similar" or preset == "Budget"
	local selected = 0
	local item
	if text then
		item = copiedGear(text)
		slotName = item:GetPrimarySlot()
	else
		local tab = treeOwner(other).itemsTab
		local slot = assert(tab.slots[slotName], "Unknown slot")
		item = assert(tab.items[slot.selItemId], "Empty slot")
	end
	local result = { item_name = item.name, filters = {}, statuses = {}, url = "" }
	local controls
	local requests = { FetchLeagues = function(_, _, callback) callback({ league }) end }
	local context = { itemsTab = { tradeQuery = { tradeQueryRequests = requests } } }
	local function capture(_, _, _, _, popup) controls = popup end
	withEnvironment(buySimilar.openPopup, {
		main = setmetatable({ OpenPopup = capture }, { __index = main }),
		Copy = function(url) result.url = url end,
		OpenURL = function() end,
	}, item, slotName, context)
	local values = {}
	for _, field in ipairs(filters) do values[field.id] = field end
	local function field(id)
		local check = controls[id .. "Check"]
		local min, max = controls[id .. "Min"], controls[id .. "Max"]
		local value = values[id]
		local enabled = not check or check:IsEnabled()
		local modifier = id:match("^mod")
		if not value and enabled and (id == "baseType" or modifier) then
			check.state = preset == "Exact" or preset == "Comparable" or (controls.baseTypeCheck ~= nil and (not relaxed or id ~= "baseType"))
			if min and tonumber(min.buf) then
				if preset == "Exact" then
					max.buf = min.buf
				elseif preset == "Comparable" then
					local amount = tonumber(min.buf)
					local spread = math.abs(amount) * 0.15
					local scale = amount % 1 == 0 and 1 or 100
					min.buf = tostring(math.ceil((amount - spread) * scale) / scale)
					max.buf = tostring(math.floor((amount + spread) * scale) / scale)
				elseif relaxed then
					local amount = tonumber(min.buf)
					local reduction = preset == "Budget" and 0.4 or 0.25
					min.buf = tostring(math.floor(amount - math.abs(amount) * reduction))
				end
			end
		end
		if value and enabled then
			if check then check.state = value.checked end
			if min then
				min.buf = tonumber(value.min) and value.min or ""
				max.buf = tonumber(value.max) and value.max or ""
			end
		end
		if modifier and enabled and check.state then selected = selected + 1 end
		table.insert(result.filters, {
			id = id, label = stripColors(controls[id .. "Label"].label), enabled = not not enabled,
			checked = not check or not not check.state, min = min and min.buf, max = max and max.buf,
		})
	end
	if controls.baseTypeCheck then field("baseType") end
	if controls.ilvlMin then field("ilvl") end
	for _, prefix in ipairs({ "def", "mod" }) do
		local i = 1
		while controls[prefix .. i .. "Check"] do
			field(prefix .. i)
			i = i + 1
		end
	end
	controls.leagueDrop:SetList({ league })
	controls.leagueDrop.selIndex = 1
	result.statuses = controls.listedDrop.list
	assert(result.statuses[status], "Unknown trade status")
	controls.listedDrop.selIndex = status
	controls.leagueDrop.selFunc(1, league)
	controls.search.onClick()
	if relaxed then
		local price
		if preset == "Budget" then
			local limit = values.price and values.price.max or "10"
			price = tonumber(limit)
			assert(price and price > 0, "Enter a positive price in Exalted Orbs.")
			table.insert(result.filters, 1, { id = "price", label = "Max price (Exalted Orbs)", enabled = true, checked = true, max = limit })
		end
		result.url = applyTradeLimits(result.url, math.min(selected, preset == "Budget" and 1 or 2), price)
	end
	return result
end

local partyFields = {
	["Party Member Stats"] = { "editPartyMemberStats" },
	Aura = { "editAuras", "simpleAuras" },
	Curse = { "editCurses", "simpleCurses" },
	["Warcry Skills"] = { "editWarcries", "simpleWarcries" },
	["Link Skills"] = { "editLinks", "simpleLinks" },
	EnemyConditions = { "enemyCond" },
	EnemyMods = { "enemyMods", "simpleEnemyMods" },
}

function af_party_exports(xml)
	local doc = common.xml.ParseXML(xml)
	assert(doc and doc[1] and doc[1].elem == "PathOfBuilding2", "Expected a Path of Building 2 build.")
	local exports = {}
	for _, tab in ipairs(doc[1]) do
		if type(tab) == "table" and tab.elem == "Party" then
			for _, node in ipairs(tab) do
				if type(node) == "table" and node.elem == "ExportedBuffs" and (node[1] or ""):match("%S") then
					local id = node.attrib.name
					if id == "PartyMemberStats" then id = "Party Member Stats" end
					if partyFields[id] then table.insert(exports, id) end
				end
			end
			break
		end
	end
	return exports
end

local function applyParty(tab, edit, destination)
	local staged = new("PartyTab"):PartyTab(build)
	local controls = staged.controls
	controls.importCodeDestination:SelByValue(destination)
	controls.appendNotReplace.state = tab.controls.appendNotReplace.state
	for _, field in pairs(partyFields) do
		controls[field[1]]:SetText(tab.controls[field[1]].buf)
	end
	if edit.action == "import" then
		local found = false
		for _, id in ipairs(af_party_exports(edit.code)) do
			if destination == "All" or id == destination then found = true end
		end
		assert(found, "No support data for this destination. Enable Export support in PoB and export again.")
		staged.importCodeXML = edit.code
		staged.importCodeValid = true
		controls.importCodeGo.onClick()
	elseif edit.action == "clear" then
		controls.clear.onClick()
	elseif edit.action == "rebuild" then
		for _, change in ipairs(edit.changes) do
			local field = assert(partyFields[change.id], "Unknown party group")
			controls[field[1]]:SetText(change.text)
		end
	end
	controls.rebuild.onClick()
	local disabled = edit.action == "disable" or (edit.action == "clear" and tab.afDisabled)
	if disabled then controls.removeEffects.onClick() end
	local actor, mods = tab.actor, tab.enemyModList
	tab.actor, tab.enemyModList = staged.actor, staged.enemyModList
	local ok, err = pcall(recalculateSettled)
	if not ok then
		tab.actor, tab.enemyModList = actor, mods
		recalculateSettled()
		error(err)
	end
	tab.afDisabled = disabled
	for _, field in pairs(partyFields) do
		tab.controls[field[1]]:SetText(controls[field[1]].buf)
		if field[2] then tab.controls[field[2]].label = controls[field[2]].label end
	end
end

local function partyStats(text)
	local lines = {}
	for line in text:gmatch("[^\r\n]+") do
		local stat, flags, value = line:match("^([^|=]+)([^=]*)=(.+)$")
		if stat then
			local label = stat == "MovementSpeedMod" and "Movement speed" or stat:gsub("(%l)(%u)", "%1 %2"):gsub("%.", " · ")
			table.insert(lines, label .. " " .. value .. (flags:find("|percent") and "%" or ""))
		end
	end
	return table.concat(lines, "\n")
end

function af_party(edit)
	requireCalculated()
	local tab = build.partyTab
	local c = tab.controls
	local select = c.importCodeDestination
	if edit.action == "options" then
		assert(edit.destination == "All" or partyFields[edit.destination], "Unknown destination")
		select:SelByValue(edit.destination)
		c.appendNotReplace.state = edit.append
		c.ShowAdvanceTools.state = edit.advanced
	elseif edit.action ~= "read" then
		applyParty(tab, edit, select.list[select.selIndex])
	end
	local groups = {}
	for _, id in ipairs(select.list) do
		local field = partyFields[id]
		if field then
			local text = c[field[1]].buf
			local summary = field[2] and stripColors(c[field[2]].label) or text
			if id == "Party Member Stats" then summary = partyStats(text) end
			summary = summary:gsub("%-%-%-+", ""):gsub("^%s+", ""):gsub("%s+$", "")
			table.insert(groups, { id = id, text = text, summary = summary })
		end
	end
	return {
		groups = groups, destination = select.list[select.selIndex], append = c.appendNotReplace.state,
		advanced = c.ShowAdvanceTools.state, disabled = not not tab.afDisabled,
	}
end

local function optimizerTree(request, points, mode, marginal, cancelled)
	local source = build.spec
	local locked = {}
	for _, id in ipairs(request.locked_nodes or {}) do
		assert(source.allocNodes[id], "Passive lock is no longer allocated")
		locked[id] = true
	end
	for _, id in ipairs(request.locked_branches or {}) do
		local root = assert(source.allocNodes[id], "Branch lock is no longer allocated")
		locked[id] = true
		for _, dep in ipairs(root.depends) do locked[dep.id] = true end
	end
	if not request.strategy or request.strategy == "extend" then return source, {}, {} end
	local rebuild = request.strategy == "rebuild"
	local spec = new("PassiveSpec"):PassiveSpec(build, source.treeVersion)
	spec.jewels = copyTable(source.jewels)
	spec:RestoreUndoState(source:CreateUndoState())
	spec:BuildClusterJewelGraphs()
	spec.attributeIndex = source.attributeIndex
	for id, node in pairs(source.allocNodes) do
		assert(spec.allocNodes[id], "Could not reproduce the current tree safely")
		local set = node.allocMode or 0
		if node.ascendancyName or node.type == "ClassStart" or node.type == "AscendClassStart"
			or node.isFreeAllocate or node.isMultipleChoice or node.isMultipleChoiceOption or node.isMultipleChoiceVariant
			or node.variantRequirement or node.type == "Mastery" or node.type == "Socket" or node.containJewelSocket
			or #node.intuitiveLeapLikesAffecting > 0 or node.isGrantedPassive or not spec.tree.nodes[id]
			or node.grantedSkills and next(node.grantedSkills)
			or (request.other_group and set > 2 or not request.other_group and set ~= mode) then
			locked[id] = true
		end
	end
	local function removable(node, limit)
		if not node.alloc or locked[node.id] or #node.depends > limit then return false end
		for _, dep in ipairs(node.depends) do
			if locked[dep.id] then return false end
		end
		return true
	end
	local choices = {}
	local limit = rebuild and math.huge or request.points
	for id, node in pairs(spec.allocNodes) do
		if cancelled() then break end
		if removable(node, limit) then
			local removal = {}
			for _, dep in ipairs(node.depends) do
				local original = source.allocNodes[dep.id]
				if original then removal[original] = true end
			end
			local rank = rebuild and #node.depends or marginal(removal) / #node.depends
			choices[#choices + 1] = { id = id, rank = rank }
		end
	end
	table.sort(choices, function(a, b)
		if a.rank ~= b.rank then return a.rank > b.rank end
		return a.id < b.id
	end)
	for _, choice in ipairs(choices) do
		if limit == 0 or cancelled() then break end
		local node = spec.nodes[choice.id]
		if removable(node, limit) then
			limit = limit - #node.depends
			spec:DeallocNode(node)
		end
	end
	local removed, ids = {}, {}
	local previous, current = 0, 0
	for _, set in ipairs(points.weapon_sets) do previous = math.max(previous, set.used) end
	for id, node in pairs(source.allocNodes) do
		if not spec.allocNodes[id] then
			assert(not locked[id], "A protected passive would be disconnected")
			removed[node] = true
			ids[#ids + 1] = id
			local set = points.weapon_sets[node.allocMode]
			if set then set.used = set.used - 1 else points.passives.used = points.passives.used - 1 end
		end
	end
	table.sort(ids)
	assert(rebuild or #ids <= request.points, "Refund would exceed the selected limit")
	for _, set in ipairs(points.weapon_sets) do current = math.max(current, set.used) end
	points.passives.used = points.passives.used + current - previous
	if rebuild then request.points = points.level_limit end
	return spec, removed, ids
end

local function optimizerPaths(spec, points, mode)
	local paths = {}
	if points == 0 then return paths end
	local shadow = setmetatable({ hashOverrides = {}, allocMode = mode }, { __index = spec })
	local copies = {}
	local function pathFor(node)
		if node.alloc or not node.path or node.ascendancyName or node.pathDist > points then return end
		if mode > 0 and isGlobalNode(node) then return end
		local path
		if mode == 0 and node.pathRoot and (node.pathRoot.allocMode or 0) ~= 0 then
			path = spec:GetAllocationPath(node, 0)
		else
			path = shadow:GetEffectiveAllocationPath(node)
		end
		if not path or #path == 0 or #path > points then return end
		local result = {}
		for i = #path, 1, -1 do
			local step = path[i]
			if isGlobalNode(step) and (mode > 0 or connectedToWeaponSetNodes(step)) then return end
			if step.alloc or step.ascendancyName or step.isFreeAllocate or step.isMultipleChoiceOption
				or step.isMultipleChoiceVariant or step.variantRequirement or step.isMultipleChoice
				or step.type == "Mastery" or step.type == "Socket" or step.type == "ClassStart"
				or #step.intuitiveLeapLikesAffecting > 0 then return end
			if step.isAttribute then
				if not shadow.hashOverrides[step.id] then
					shadow:SwitchAttributeNode(step.id, spec.attributeIndex or 1)
				end
				step = shadow.hashOverrides[step.id]
				if not step then return end
			end
			if mode > 0 then
				copies[step.id] = copies[step.id] or setmetatable({ allocMode = mode, grantedSkills = {} }, { __index = step })
				step = copies[step.id]
			end
			result[#result + 1] = step
		end
		return result
	end
	for _, node in pairs(spec.nodes) do
		local path = pathFor(node)
		if path then
			local notable = node.type == "Notable" or node.type == "Keystone"
			paths[#paths + 1] = { path = path, id = node.id, notable = notable, mode = mode }
		end
	end
	table.sort(paths, function(a, b)
		if a.notable ~= b.notable then return a.notable end
		if #a.path ~= #b.path then return #a.path < #b.path end
		return a.id < b.id
	end)
	local ranks = {}
	for _, action in ipairs(paths) do
		local root = action.path[1].id
		ranks[root] = (ranks[root] or 0) + 1
		action.rank = ranks[root]
	end
	table.sort(paths, function(a, b)
		if a.rank ~= b.rank then return a.rank < b.rank end
		if #a.path ~= #b.path then return #a.path < #b.path end
		return a.id < b.id
	end)
	return paths
end

local function jointPaths(spec, request, points, available)
	local sets = points.weapon_sets
	local highest = 0
	for _, set in ipairs(sets) do highest = math.max(highest, set.used) end
	local limit = math.min(request.points, math.max(0, available))
	local shared = optimizerPaths(spec, limit, 0)
	local lookup, paths = {}, {}
	for _, action in ipairs(shared) do lookup[action.id] = action.path end
	local pools = { shared }
	local depth = 0
	for mode = 1, 2 do
		local set = sets[mode]
		local count = math.min(request.points, limit + highest - set.used)
		depth = depth + count
		local pool = optimizerPaths(spec, count, mode)
		for _, action in ipairs(pool) do
			local route = lookup[action.id]
			if route then
				action.shared, action.prefix = route, 0
				for i, node in ipairs(action.path) do
					if not route[i] or route[i].id ~= node.id then break end
					action.prefix = i
				end
			end
		end
		pools[#pools + 1] = pool
	end
	for i = 1, math.max(#shared, #pools[2], #pools[3]) do
		for _, pool in ipairs(pools) do
			if pool[i] then paths[#paths + 1] = pool[i] end
		end
	end
	request.joint = { sets[1], sets[2], highest = highest, depth = depth }
	request.points = limit
	return paths
end

local function optimizerSupports(request)
	local group = build.skillsTab.socketGroupList[build.mainSocketGroup]
	local replaceable, candidates, existing = {}, {}, {}
	if request.supports == 0 then return nil, replaceable, candidates end
	assert(group and group.enabled and not group.noSupports and group.displaySkillList, "Choose an enabled main skill that takes supports")
	local slots, released, locked = 0, {}, {}
	for _, index in ipairs(request.locked_supports or {}) do
		local gem = assert(group.gemList[index + 1], "Locked gem slot no longer exists")
		local effect = gem.grantedEffect or (gem.gemData and gem.gemData.grantedEffect)
		assert(effect and effect.support, "Only support gems can be locked by slot")
		locked[index + 1] = true
	end
	for i, gem in ipairs(group.gemList) do
		local effect = gem.grantedEffect or (gem.gemData and gem.gemData.grantedEffect)
		if effect and effect.support and request.replace_supports and not locked[i] and not generatedGem(group, i) then
			replaceable[i] = { index = i - 1, name = gem.nameSpec or effect.name }
			if gem.enabled and gem.gemData then
				local name = gem.gemData.name
				released[name] = (released[name] or 0) + 1
			end
		else
			if effect and effect.support then
				existing[#existing + 1] = effect
				slots = slots + 1
			end
		end
	end
	assert(slots + request.supports <= 5, "Select fewer supports or replace the current supports")
	local function conflicts(a, b)
		if a == b or a.plusVersionOf == b.id or b.plusVersionOf == a.id then return true end
		for _, x in ipairs(a.gemFamily or {}) do
			for _, y in ipairs(b.gemFamily or {}) do
				if x == y then return true end
			end
		end
		return false
	end
	build.skillsTab:UpdateGlobalGemCountAssignments()
	local lineageLimit = build.calcsTab.mainEnv.modDB:Sum("BASE", nil, "MaxLineageCount")
	local maxTier = request.max_support_tier or recommendedSupportTier()
	assert(supportTierAreaLevels[maxTier], "Choose a support gem tier from 1 to 5")
	local allow = {}
	for _, id in ipairs(request.support_ids or {}) do allow[id] = true end
	local function eligible(id, effect, tier)
		if not effect.support or effect.legacy or effect.fromItem or effect.fromTree or effect.hideFromSideBar then return false end
		if next(allow) and not allow[id] then return false end
		if effect.isLineage then
			if not request.include_lineage then return false end
			local name = build.data.gems[id].name
			local assigned = GlobalGemAssignments[name]
			if (assigned and assigned.count or 0) - (released[name] or 0) >= lineageLimit then return false end
		elseif not tier or tier < 1 or tier > maxTier then
			return false
		end
		for _, used in ipairs(existing) do
			if conflicts(used, effect) then return false end
		end
		for _, skill in ipairs(group.displaySkillList) do
			if calcLib.canGrantedEffectSupportActiveSkill(effect, skill) then return true end
		end
	end
	for id, data in pairs(build.data.gems) do
		local effect = data.grantedEffect
		if eligible(id, effect, data.Tier) then
			local gem = gemAtDefaults(id)
			local level = effect.levels and effect.levels[gem.level]
			if not level or (level.levelRequirement or 0) <= build.characterLevel then
				local candidate = { id = id, name = data.name, effect = effect, conflicts = { [id] = true } }
				for _, other in ipairs(candidates) do
					if conflicts(effect, other.effect) then
						candidate.conflicts[other.id], other.conflicts[id] = true, true
					end
				end
				candidates[#candidates + 1] = candidate
			end
		end
	end
	table.sort(candidates, function(a, b) return a.id < b.id end)
	return group, replaceable, candidates
end

function af_optimization_values(request, null)
	local values = {}
	local function append(output)
		for _, goal in ipairs(request.goals) do
			local value = output[goal.stat]
			values[#values + 1] = isFinite(value) and value or null
		end
	end
	append(build.calcsTab.mainOutput)
	if request.other_group then
		local calc = build.calcsTab:GetMiscCalculator()
		append(calc({ weaponSet = 3 - build.calcsTab.mainEnv.weaponSet, mainSocketGroup = request.other_group + 1 }, true))
	end
	return values
end

function af_optimize(request, search, cancelled, searchId)
	requireCalculated()
	local start = __af_get_time()
	assert(request.supports <= 5 and (request.strategy == "rebuild" or request.points + request.supports > 0), "Choose a passive budget or up to 5 supports")
	assert(request.strategy ~= "refine" or request.points > 0, "Choose a refund limit")
	assert(request.time_ms >= 250 and request.time_ms <= 3600000, "Use a time budget of 250 ms to one hour")
	assert(#request.goals >= 1 and #request.goals <= 3, "Choose one to three goals")
	local baseline, used, full, ehp = {}, {}, false, false
	local direct = { Life = true, EnergyShield = true, Mana = true, Armour = true, Evasion = true,
		AverageDamage = true, TotalDot = true, AreaOfEffectRadiusMetres = true, AreaOfEffectMod = true }
	local output = build.calcsTab.mainOutput
	for i, goal in ipairs(request.goals) do
		local key = goal.stat
		assert(isFinite(output[key]), "No value for " .. key .. " on this build")
		assert(not used[key] and isFinite(goal.weight) and goal.weight ~= 0 and math.abs(goal.weight) <= 100, "Use distinct goals with nonzero weights up to 100")
		used[key], baseline[i] = true, output[key]
		full = full or key == "FullDPS" or key == "FullDotDPS"
		ehp = ehp or not (direct[key] or key:match("DPS$") or key:match("Resist$"))
	end
	local points = assert(passivePoints(), "Point counts unavailable")
	for _, set in ipairs(points.weapon_sets) do set.max = points.set_limit end
	local mode = request.weapon_set or 0
	local paths, otherSet, otherIndex
	if request.other_group then
		assert(mode == 0 and (request.points > 0 or request.strategy == "rebuild"), "For both sets, choose a point budget and omit weapon_set")
		assert(points.active_weapon_set <= 2 and points.weapon_sets[2], "Select a skill in set 1 or 2")
		otherSet, otherIndex = 3 - points.active_weapon_set, request.other_group + 1
		local function checkSkill(index, set)
			local skill = build.skillsTab.socketGroupList[index]
			assert(skill and skill.enabled and skill.displaySkillList and #skill.displaySkillList > 0
				and skill["set" .. set] ~= false and build.skillsTab:IsSocketGroupWeaponSetValid(skill, set),
				"Choose an enabled, usable skill for weapon set " .. set)
		end
		checkSkill(build.mainSocketGroup, points.active_weapon_set)
		checkSkill(otherIndex, otherSet)
	end
	if mode > 0 then assert(mode == points.active_weapon_set, "Select a main skill using the requested weapon set first") end
	local group, replaceable, supports = optimizerSupports(request)
	local calc = build.calcsTab:GetMiscCalculator()
	local goalCount, otherOutput = #request.goals
	if otherSet then
		otherOutput = calc({ weaponSet = otherSet, mainSocketGroup = otherIndex }, full, nil, not ehp)
		for i = 1, goalCount do
			local goal = request.goals[i]
			local value = otherOutput[goal.stat]
			assert(isFinite(value), "No value for " .. goal.stat .. " on weapon set " .. otherSet)
			baseline[goalCount + i] = value
			request.goals[goalCount + i] = goal
		end
	end
	local function marginal(removal)
		local main = calc({ removeNodes = removal }, full, nil, not ehp)
		local other = otherSet and calc({ weaponSet = otherSet, mainSocketGroup = otherIndex, removeNodes = removal }, full, nil, not ehp)
		local score = 0
		for i, goal in ipairs(request.goals) do
			local value = (i > goalCount and other or main)[goal.stat]
			if not isFinite(value) then return -math.huge end
			score = score + goal.weight * (value - baseline[i]) / math.max(1, math.abs(baseline[i]))
		end
		return score
	end
	local tree, removal, refunds = optimizerTree(request, points, mode, marginal, cancelled)
	local planning = request.strategy == "rebuild" or request.points > 0
	if planning and points.passives.used > points.level_limit then
		error("Retained nodes exceed the passive budget. Check Configuration, allow more refunds or release locks.")
	end
	if planning then
		for _, set in ipairs(points.weapon_sets) do
			assert(set.used <= set.max, "Retained weapon set nodes exceed the budget. Check Configuration or replan both sets.")
		end
	end
	local available = pointAvailability(points, mode)
	if otherSet then
		paths = jointPaths(tree, request, points, available)
	else
		request.points = math.min(request.points, math.max(0, available))
		paths = optimizerPaths(tree, request.points, mode)
	end
	local actions = {}
	for i = 1, math.max(#paths, #supports) do
		if paths[i] then actions[#actions + 1] = paths[i] end
		if supports[i] then actions[#actions + 1] = supports[i] end
	end
	local fast = { nodeAlloc = true, skipEHP = not ehp }
	local original = group and group.gemList
	local function gemList(plan, row)
		local list, selected = {}, {}
		for _, gem in ipairs(plan.gems) do selected[gem.id] = true end
		for i, current in ipairs(original) do
			local slot = replaceable[i]
			local id = current.gemId or (current.gemData and current.gemData.id)
			if not slot then
				list[#list + 1] = current
			elseif selected[id] then
				selected[id] = nil
				local instance = current
				if current.enabled == false then
					instance = {}
					for key, value in pairs(current) do instance[key] = value end
					instance.enabled = true
					if row then row.enabled[#row.enabled + 1] = slot end
				end
				list[#list + 1] = instance
			elseif row then
				row.removed[#row.removed + 1] = slot
			end
		end
		for _, gem in ipairs(plan.gems) do
			if selected[gem.id] then
				local instance = gemAtDefaults(gem.id)
				if row then
					row.gems[#row.gems + 1] = { id = gem.id, name = gem.name }
				else
					-- PoB counts support colours from supportEffect, populated only in MAIN.
					instance.supportEffect = { grantedEffect = gem.effect }
				end
				list[#list + 1] = instance
			end
		end
		return list
	end
	local attributes = { "Str", "Dex", "Int" }
	local function feasible(result, base)
		if (result.SpiritUnreserved or 0) < math.min(0, base.SpiritUnreserved or 0) then return false end
		for _, attr in ipairs(attributes) do
			local key = "Req" .. attr
			local source = result[key .. "Item"]
			if source and source.source == "Support Gems" and
				result[key] - (result[attr] or 0) > math.max(0, (base[key] or 0) - (base[attr] or 0)) then
				return false
			end
		end
		return true
	end
	local function calculate(plan)
		local override
		if #plan.nodes > 0 or #refunds > 0 then
			override = { addNodes = {}, removeNodes = removal }
			for _, node in ipairs(plan.nodes) do override.addNodes[node] = true end
		end
		if group then group.gemList = gemList(plan) end
		local result = calc(override, full, not override and fast or nil, not ehp)
		local other
		local valid = feasible(result, output)
		if valid and otherSet then
			other = calc({ weaponSet = otherSet, mainSocketGroup = otherIndex, addNodes = override and override.addNodes, removeNodes = removal }, full, nil, not ehp)
			valid = feasible(other, otherOutput)
		end
		if group then group.gemList = original end
		if not valid then return false end
		local values = {}
		for i, goal in ipairs(request.goals) do
			local v = (i > goalCount and other or result)[goal.stat]
			if not isFinite(v) then return end
			values[i] = v
		end
		return values
	end
	local ok, report, best = pcall(search, request, baseline, actions, calculate, cancelled, __af_get_time)
	if group then group.gemList = original end
	assert(ok, report)
	if request.strategy == "refine" and #refunds > 0 then report.exhaustive = false end
	report.search_id, report.plans = searchId, {}
	report.other_weapon_set = otherSet
	report.active_weapon_set, report.weapon_set, report.point_limit = points.active_weapon_set, mode, request.points
	local function describe(node)
		local stats = {}
		for _, text in ipairs(node.sd or {}) do stats[#stats + 1] = stripColors(text) end
		return { id = node.id, weapon_set = node.allocMode or 0, name = node.dn or node.name or tostring(node.id), stats = stats }
	end
	for i, plan in ipairs(best) do
		local row = { score = plan.score, values = plan.values, point_cost = plan.cost - #plan.gems,
			nodes = {}, gems = {}, refunded = {}, removed = {}, enabled = {} }
		local unchanged = {}
		for _, node in ipairs(plan.nodes) do
			local old = build.spec.allocNodes[node.id]
			if old and old.allocMode == (node.allocMode or 0) and old.dn == node.dn then
				unchanged[node.id] = true
			else
				row.nodes[#row.nodes + 1] = describe(node)
			end
		end
		for _, id in ipairs(refunds) do
			if not unchanged[id] then row.refunded[#row.refunded + 1] = describe(build.spec.allocNodes[id]) end
		end
		if group then plan.finalGems = gemList(plan, row) end
		report.plans[i] = row
	end
	report.elapsed_ms = math.floor(__af_get_time() - start)
	local spec = build.spec
	return report, function(index)
		local plan = assert(best[index + 1], "Unknown search result")
		assert(spec == build.spec and (not group or group == build.skillsTab.socketGroupList[build.mainSocketGroup]), "Build changed. Search again.")
		if #plan.nodes > 0 or #refunds > 0 then
			local before = spec:CountAllocNodes()
			local savedMode = spec.allocMode
			local applied, reason = pcall(function()
				if #refunds > 0 then
					for _, id in ipairs(refunds) do
						spec.hashOverrides[id] = nil
						spec:DeallocSingleNode(spec.nodes[id])
					end
					spec:BuildAllDependsAndPaths()
					for id in pairs(tree.allocNodes) do assert(spec.allocNodes[id], "Protected passive disconnected") end
				end
				for _, pick in ipairs(plan.nodes) do
					local mode = pick.allocMode or 0
					spec.allocMode = mode
					local node = spec.nodes[pick.id]
					local path = spec:GetAllocationPath(node, mode)
					assert(not node.alloc and path and #path == 1, "Passive path changed. Search again.")
					spec:AllocNode(node, path)
					assert(node.alloc and node.allocMode == mode, "Could not allocate this weapon set path")
				end
			end)
			spec.allocMode = savedMode
			assert(applied, reason)
			assert(spec:CountAllocNodes() == before - #refunds + #plan.nodes, "Unexpected point cost")
			spec:AddUndoState()
		end
		local row = report.plans[index + 1]
		if group and (#row.gems > 0 or #row.removed > 0 or #row.enabled > 0) then
			group.gemList = plan.finalGems
			build.skillsTab:ProcessSocketGroup(group)
			build.skillsTab:AddUndoState()
		end
		recalculateSettled()
	end
end
