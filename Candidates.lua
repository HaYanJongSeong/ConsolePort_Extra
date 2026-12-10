-- Candidates module (0.13.0 split of ConsolePort_SmartExtraButton.lua):
-- questlog + bag quest-item discovery, candidate model, ranking/locality,
-- selection/cycling. Shared state lives on ns.S (see Core.lua); cross-module
-- calls go through ns.<Module>.<fn> at call time.
local ns = select(2, ...)
if type(ns) ~= 'table' then ns = rawget(_G, 'ConsolePortExtraSmartNS') end
if type(ns) ~= 'table' then ns = {} end
_G.ConsolePortExtraSmartNS = ns
if type(ns.S) ~= 'table' then ns.S = { db = {}, lootRefresh = { requested = {} } } end
local S = ns.S
local M = ns.M or {}
if ns.M == nil then ns.M = M end
local db = S.db
local lootRefresh = S.lootRefresh
local say = ns.Core.say
local inCombat = ns.Core.inCombat
local readable = ns.Core.readable
local safeCall = ns.Core.safeCall
local resolveExtraActionId = ns.Core.resolveExtraActionId
local isAddonLoaded = ns.Core.isAddonLoaded

local function questLogCount()
	local C_QuestLog = rawget(_G, 'C_QuestLog')
	if not C_QuestLog or type(C_QuestLog.GetNumQuestLogEntries) ~= 'function' then
		return nil
	end
	local num = safeCall(C_QuestLog.GetNumQuestLogEntries)
	if type(num) ~= 'number' or num <= 0 then return nil end
	return num
end

-- Quest special item by LOG INDEX through the global function, which is the
-- only form 12.1.x ships. An absent API simply yields no item.
local function questSpecialItem(logIndex)
	return safeCall(rawget(_G, 'GetQuestLogSpecialItemInfo'), logIndex)
end

local function isPositiveInt(v)
	if not readable(v) then return nil end
	local n = tonumber(v)
	if not (n and n > 0 and n < math.huge and n == math.floor(n)) then return nil end
	return math.floor(n)
end

local function questItemLinkId(v)
	if readable(v) and type(v) == 'string' then
		return isPositiveInt(v:match('item:(%d+)'))
	end
end

local function parseQuestItem(first, ...)
	-- Native returns link, texture, charges, ... . Only an item link
	-- or a legacy ID in the first (item) slot identifies the item.
	local id = questItemLinkId(first)
	if id then return id end
	for i = 1, select('#', ...) do
		id = questItemLinkId(select(i, ...))
		if id then return id end
	end
	return isPositiveInt(first)
end

local function itemIdFromQuestInfo(index, questID, questLog)
	if not index then return nil end
	local link, texture, charges, showWhenComplete, r5, r6 = questSpecialItem(index)
	local id = parseQuestItem(link, texture, charges, showWhenComplete, r5, r6)
	-- Unknown completion or visibility is not evidence that the item should disappear.
	if id and questID and readable(showWhenComplete) and showWhenComplete == false
		and type(questLog.IsComplete) == 'function' then
		local ok, complete = pcall(questLog.IsComplete, questID)
		if ok and readable(complete) and complete == true then return nil, id end
	end
	return id
end

-- 표시 여부와 실제 추가 액션 유무는 별개다. 키 양도는 [extrabar]가 맡는다.
local function hasNativeExtraAction()
	local actionBar = rawget(_G, 'C_ActionBar')
	local function readPresence(fn)
		if type(fn) ~= 'function' then return nil end
		local ok, active = pcall(fn)
		if ok and readable(active) and type(active) == 'boolean' then return active end
	end
	local active = readPresence(actionBar and actionBar.HasExtraActionBar)
	if active ~= nil then return active end
	return readPresence(rawget(_G, 'HasExtraActionBar')) == true
end

--------------------------------------------------------------------------------
-- AUTO CANDIDATES (0.10.0) -- read-only discovery, OUR CPEQDB only            --
--------------------------------------------------------------------------------
-- Every client call below is a read (S.wrapped in pcall through safeCall where it
-- can fail). The result is persisted in CPEQDB.candidates / candidateIndex;
-- nothing here writes a ConsolePort setting, a binding, a CVar or another
-- addon's state. Protected S.button writes stay in the apply*State functions.
local MAX_NONQUEST_CANDIDATES = 8

-- Borean Tundra: this quest can require the item without a native special link.
local function ownedQuest11617Item(questLog)
	local complete = safeCall(questLog.IsComplete, 11617)
	if not readable(complete) or complete ~= false then return nil end
	local items = rawget(_G, 'C_Item')
	-- Default count excludes bank and charge counts.
	if isPositiveInt(safeCall(items and items.GetItemCount, 34772)) then return 34772 end
end

-- A bag quest marker is independent of a quest association and does not
-- identify a quest. Marker-only rows still need a confirmed use spell.
-- Read only carried bags (including the reagent bag), not bank/account slots.

-- Cold item data can hide the use spell or icon just after loot. Request it
-- for eligible bag rows; the matching item event takes the normal rescan path.
function lootRefresh.requestBagItemData(items, itemID)
	if not items or type(items.IsItemDataCachedByID) ~= 'function'
		or type(items.RequestLoadItemDataByID) ~= 'function' or lootRefresh.requested[itemID] then return end
	local cached = safeCall(items.IsItemDataCachedByID, itemID)
	if not readable(cached) or cached ~= false then return end
	lootRefresh.requested[itemID] = true
	if not pcall(items.RequestLoadItemDataByID, itemID) then lootRefresh.requested[itemID] = nil end
end

local function scanBagQuestItems(questLog)
	local list, seen, excluded = { carried = {} }, {}, {}
	local container = rawget(_G, 'C_Container')
	if not (container
		and type(container.GetContainerNumSlots) == 'function'
		and type(container.GetContainerItemID) == 'function'
		and type(container.GetContainerItemQuestInfo) == 'function') then return list end
	local lastBag = isPositiveInt(rawget(_G, 'NUM_TOTAL_EQUIPPED_BAG_SLOTS')) or 5
	local active = {}
	for bag = 0, lastBag do
		for slot = 1, isPositiveInt(safeCall(container.GetContainerNumSlots, bag)) or 0 do
			local itemID = isPositiveInt(safeCall(container.GetContainerItemID, bag, slot))
			if itemID then list.carried[itemID] = true end
			local info = itemID and safeCall(container.GetContainerItemQuestInfo, bag, slot)
			-- Blizzard's bag UI treats questID and isQuestItem as independent
			-- markers. A readable active association is stronger than either.
			if readable(info) and type(info) == 'table' then
				local questID = isPositiveInt(info.questID)
				local isActive = info.isActive
				local verified = false
				if questID then
					if active[questID] == nil then
						local onQuest = safeCall(questLog and questLog.IsOnQuest, questID)
						local complete = safeCall(questLog and questLog.IsComplete, questID)
						active[questID] = ((readable(complete) and complete == true)
							or (readable(onQuest) and onQuest == false)) and 'excluded'
							or (readable(onQuest) and onQuest == true)
					end
					if active[questID] == 'excluded' or (readable(isActive) and isActive == false) then
						excluded[itemID] = true
					end
					verified = active[questID] == true and readable(isActive) and isActive == true
				end
				-- Blizzard marks starters with a positive quest ID and isActive=false.
				-- Without an ID, isActive may be false even on quest-marked items.
				if verified or (not questID and readable(info.isQuestItem) and info.isQuestItem == true) then
					local row = seen[itemID]
					if not row then
						row = { itemID = itemID, questID = questID }
						seen[itemID], list[#list + 1] = row, row
					elseif verified then
						-- A macro uses the item ID, not an individual stack.
						if row.questID and row.questID ~= questID then row.ambiguous = true end
						row.questID = row.questID or questID
					end
				end
			end
		end
	end
	list.excluded = excluded
	for itemID in pairs(lootRefresh.requested) do
		if not list.carried[itemID] then lootRefresh.requested[itemID] = nil end
	end
	return list
end

local function addCandidate(list, seen, kind, id, meta)
	local n = isPositiveInt(id)
	if not n then return end
	local key = kind .. ':' .. n
	if seen[key] then return end -- dedupe on kind:id, first source wins
	seen[key] = true
	list[#list + 1] = { kind = kind, id = n, key = key, meta = meta or {} }
end

-- questID -> log index for the global GetQuestLogSpecialItemInfo.
local function questLogIndex(questID, fallback)
	local C_QuestLog = rawget(_G, 'C_QuestLog')
	if not C_QuestLog then return fallback end
	local index
	if type(C_QuestLog.GetLogIndexForQuestID) == 'function' then
		index = safeCall(C_QuestLog.GetLogIndexForQuestID, questID)
	end
	index = isPositiveInt(index)
	if not index and type(C_QuestLog.GetQuestLogIndexForQuestID) == 'function' then
		index = safeCall(C_QuestLog.GetQuestLogIndexForQuestID, questID)
	end
	return isPositiveInt(index) or fallback
end

-- 0.11.1 world quest watch count. ExtraQuestButton reads the same pair
-- (C_QuestLog.GetNumWorldQuestWatches / GetQuestIDForWorldQuestWatchIndex,
-- ExtraQuestButton/utils.lua:207-208). A client that ships neither API simply
-- yields nil here and the source is skipped; nothing else in this file changes.
local function worldWatchCount()
	local C_QuestLog = rawget(_G, 'C_QuestLog')
	if not C_QuestLog or type(C_QuestLog.GetNumWorldQuestWatches) ~= 'function' then
		return nil
	end
	local num = isPositiveInt(safeCall(C_QuestLog.GetNumWorldQuestWatches))
	return num or 0
end

local function indexedCandidate()
	if type(db.candidates) ~= 'table' then return nil end
	return db.candidates[isPositiveInt(db.candidateIndex) or 1]
end

-- Exact-map objective POIs are positive evidence only; a missing row says
-- nothing about locality. The Retail distance API reports distance squared
-- and a separate onContinent flag, not a usable distance in every case.
local function localQuestIDs(questLog)
	local map = rawget(_G, 'C_Map')
	local ids = {}
	if not (map and type(map.GetBestMapForUnit) == 'function'
		and questLog and type(questLog.GetQuestsOnMap) == 'function') then return ids end
	local ok, mapID = pcall(map.GetBestMapForUnit, 'player')
	if not (ok and readable(mapID) and type(mapID) == 'number'
		and mapID > 0 and mapID < math.huge and mapID == math.floor(mapID)) then return ids end
	local gotRows, rows = pcall(questLog.GetQuestsOnMap, mapID)
	if not (gotRows and readable(rows) and type(rows) == 'table') then return ids end
	for _, row in ipairs(rows) do
		if readable(row) and type(row) == 'table' and readable(row.mapID) and row.mapID == mapID
			and readable(row.isQuestStart) and row.isQuestStart == false and readable(row.questID)
			and type(row.questID) == 'number' and row.questID > 0 and row.questID < math.huge
			and row.questID == math.floor(row.questID) then
			ids[row.questID] = true
		end
	end
	return ids
end

local function questDistanceSq(questLog, questID)
	if not questID or type(questLog.GetDistanceSqToQuest) ~= 'function' then return nil end
	local ok, distance, onContinent = pcall(questLog.GetDistanceSqToQuest, questID)
	if ok and readable(onContinent) and onContinent == false then return nil, true end
	if ok and readable(onContinent) and onContinent == true and readable(distance)
		and type(distance) == 'number' and distance >= 0 and distance < math.huge then
		return distance
	end
end

-- Proximity ranks eligible items; it does not decide eligibility.
local NEARBY_QUEST_DISTANCE_SQ = 1000 * 1000

-- Quest-blob membership (LAB area-cue idiom, LibActionButton
-- CrossbarFlag: pcall + readable guards, boolean result only).
local function questInsideBlob(questID)
	if not questID then return false end
	local cm = rawget(_G, 'C_Minimap')
	local fn = cm and cm.IsInsideQuestBlob
	if type(fn) ~= 'function' then return false end
	local ok, v = pcall(fn, questID)
	return ok and readable(v) and v == true
end

-- Ranking tiers (0.13.7): autoEligible first (unchanged), then
--   1. inside the quest blob (blob-inside beats everything linked)
--   2. finite quest distance ascending (nil = farthest)
--   3. local POI without blob/finite distance
--   4. markerOnly (unknown-locality bag markers) last among equals
-- Finite distance now outranks localPOI: a far same-zone POI must not beat
-- an actually-nearby item. Blob is re-sampled on every collectCandidates
-- (per-scan cache only), so the proximity ticker sees players leave blobs.
local function rankBefore(a, b)
	if a.autoEligible ~= b.autoEligible then return a.autoEligible end
	if a.blob ~= b.blob then return a.blob end
	if a.distance ~= b.distance then return (a.distance or math.huge) < (b.distance or math.huge) end
	if a.localPOI ~= b.localPOI then return a.localPOI end
	if a.markerOnly ~= b.markerOnly then return not a.markerOnly end
	return a.order < b.order
end

-- Visual-only proof from this scan, never a saved candidate or map/range guess.
lootRefresh.questArea = {}
local function collectCandidates()
	local previous = S.candidateActive and indexedCandidate()
	local previousKey = previous and (previous.kind .. ':' .. previous.id)
	local loggedStale = false
	local list, seen = {}, {}
	local C_QuestLog = rawget(_G, 'C_QuestLog')
	-- Bag snapshot first: same cached table the bag rows below use
	-- (invalidated by bag events before recollect).
	S.bagQuestItems = S.bagQuestItems or scanBagQuestItems(C_QuestLog)
	local ranks, distances, excluded, byItem = {}, {}, {}, {}
	local blobs = {}
	local localIDs
	local function questItem(index, questID)
		local itemID, hiddenID = itemIdFromQuestInfo(index, questID, C_QuestLog)
		if hiddenID then excluded[hiddenID] = true end
		return itemID
	end
	local function addQuestItem(itemID, questID, source, ownedQuestItem)
		if not itemID then return end
		local markerOnly = source == 'bag' and not questID
		-- 0.13.8 stale gate: a questlog/watch/bag item with a provable bag
		-- count of 0 is gone (consumed/dropped). Only an explicit readable
		-- count of 0 gates; absent/unreadable count API keeps the candidate.
		local itemsApi = rawget(_G, 'C_Item')
		local getCount = itemsApi and itemsApi.GetItemCount
		if type(getCount) == 'function' then
			local okC, cnt = pcall(getCount, itemID)
			if okC and readable(cnt) and type(cnt) == 'number' and cnt <= 0 then
				if previousKey == 'item:' .. itemID then
					loggedStale = true
					say('CPEQ: stale-clear reason=item-gone item=' .. itemID)
				end
				return
			end
		end
		-- A native special item or the explicit quest S.fallback is already use
		-- evidence. Carried bag items additionally need a confirmed use spell.
		-- Current usability (e.g. target or range) is not eligibility evidence.
		local hasUseSpell = true
		if source == 'bag' then
			local items = rawget(_G, 'C_Item')
			lootRefresh.requestBagItemData(items, itemID)
			local getSpell = items and items.GetItemSpell or rawget(_G, 'GetItemSpell')
			if type(getSpell) == 'function' then
				local ok, _, spellID = pcall(getSpell, itemID)
				hasUseSpell = ok and isPositiveInt(spellID) ~= nil
			else
				hasUseSpell = false
			end
			if markerOnly and not hasUseSpell then return end
		end
		local onQuest = questID and safeCall(C_QuestLog.IsOnQuest, questID)
		local complete = questID and safeCall(C_QuestLog.IsComplete, questID)
		local active = questID ~= nil and (readable(onQuest) and onQuest == true
			or ((source == 'questlog' or ownedQuestItem ~= nil)
				and not (readable(onQuest) and onQuest == false)))
		local completed = readable(complete) and complete == true
		-- Only a positively active, incomplete quest can supply area proof.
		-- Competing associations fail closed, regardless of the winning rank.
		if questID then
			local previousQuest = byItem[itemID]
			if previousQuest ~= nil and previousQuest ~= questID then
				byItem[itemID] = false
			elseif readable(onQuest) and onQuest == true and readable(complete) and complete == false then
				byItem[itemID] = questID
			else
				byItem[itemID] = false
			end
		end
		if completed or (readable(onQuest) and onQuest == false) then excluded[itemID] = true end
		localIDs = localIDs or localQuestIDs(C_QuestLog)
		if questID and distances[questID] == nil then
			local distance, offContinent = questDistanceSq(C_QuestLog, questID)
			distances[questID] = { distance = distance, offContinent = offContinent }
		end
		local key = 'item:' .. itemID
		local prior = ranks[key]
		local location = distances[questID]
		local distance = location and location.distance
		local offContinent = location and location.offContinent
		if questID and blobs[questID] == nil then
			blobs[questID] = questInsideBlob(questID)
		end
		local rank = { localPOI = not offContinent and localIDs[questID] == true, distance = distance,
			blob = questID and blobs[questID] or false,
			nearby = distance ~= nil and distance <= NEARBY_QUEST_DISTANCE_SQ,
			markerOnly = markerOnly,
			order = prior and prior.order or #list + 1 }
		rank.autoEligible = (active or markerOnly) and not completed and hasUseSpell
		local reason = markerOnly and 'unknown-locality-fallback' or not questID and 'no-quest-id'
			or not active and 'quest-not-active' or completed and 'quest-complete'
			or not hasUseSpell and 'no-use-spell'
			or rank.blob and 'in-quest-area' or rank.nearby and 'nearby' or rank.localPOI and 'local-poi'
			or distance and 'distant-fallback' or offContinent and 'off-continent-fallback'
			or 'unknown-locality-fallback'
		local meta = { questID = questID, source = source, autoEligible = rank.autoEligible, autoReason = reason,
			inBlob = rank.blob or false }
		if not prior then
			addCandidate(list, seen, 'item', itemID, meta)
			ranks[key] = rank
		elseif rankBefore(rank, prior) then
			list[prior.order].meta = meta
			ranks[key] = rank
		end
	end

	-- 1. Full quest log: count from C_QuestLog, item from the GLOBAL
	-- GetQuestLogSpecialItemInfo(logIndex). GetInfo may hand back questLogIndex.
	if C_QuestLog and type(C_QuestLog.GetNumQuestLogEntries) == 'function' then
		local num = questLogCount()
		if num then
			for i = 1, num do
				local info = safeCall(C_QuestLog.GetInfo, i)
				if not readable(info) or type(info) ~= 'table' then info = nil end
				local questID = info and isPositiveInt(info.questID)
				if not questID and type(C_QuestLog.GetQuestIDForLogIndex) == 'function' then
					questID = isPositiveInt(safeCall(C_QuestLog.GetQuestIDForLogIndex, i))
				end
				if not questID and type(C_QuestLog.GetQuestIDForQuestLogIndex) == 'function' then
					questID = isPositiveInt(safeCall(C_QuestLog.GetQuestIDForQuestLogIndex, i))
				end
				-- GetInfo.questLogIndex wins outright.
				local index = info and isPositiveInt(info.questLogIndex)
				if questID and not index then index = questLogIndex(questID, i) end
				local itemID = questItem(index or i, questID)
				local ownedQuestItem
				if questID == 11617 and (not itemID or itemID == 34772) then
					ownedQuestItem = ownedQuest11617Item(C_QuestLog)
				end
				-- Ownership and quest state are enough for this item; do not
				-- require it to be usable before the player has a valid target.
				addQuestItem(itemID or ownedQuestItem, questID,
					itemID and 'questlog' or 'questfallback', ownedQuestItem)
			end
		end
	end

	-- 2. Watched quests: watch index -> questID -> log index -> item.
	if C_QuestLog and type(C_QuestLog.GetNumQuestWatches) == 'function'
		and type(C_QuestLog.GetQuestIDForQuestWatchIndex) == 'function' then
		local num = isPositiveInt(safeCall(C_QuestLog.GetNumQuestWatches))
		if num then
			for i = 1, num do
				local questID = isPositiveInt(safeCall(C_QuestLog.GetQuestIDForQuestWatchIndex, i))
				if questID then
					local itemID = questItem(questLogIndex(questID, nil), questID)
					addQuestItem(itemID, questID, 'watch')
				end
			end
		end
	end

	-- 2b. World quest watches (ExtraQuestButton reads these too): watch index
	-- -> questID -> log index -> item. Same item path and the same
	-- addCandidate(kind:id) dedupe as the regular watch list above, so a quest
	-- seen in the log or in a watch is never added twice.
	if C_QuestLog and type(C_QuestLog.GetNumWorldQuestWatches) == 'function'
		and type(C_QuestLog.GetQuestIDForWorldQuestWatchIndex) == 'function' then
		local num = isPositiveInt(safeCall(C_QuestLog.GetNumWorldQuestWatches))
		if num then
			for i = 1, num do
				local questID = isPositiveInt(safeCall(C_QuestLog.GetQuestIDForWorldQuestWatchIndex, i))
				if questID then
					local itemID = questItem(questLogIndex(questID, nil), questID)
					addQuestItem(itemID, questID, 'worldwatch')
				end
			end
		end
	end

	for _, row in ipairs(S.bagQuestItems) do
		if row.ambiguous then byItem[row.itemID] = false end
		if not row.ambiguous and (row.questID or not (excluded[row.itemID] or S.bagQuestItems.excluded[row.itemID])) then
			addQuestItem(row.itemID, row.questID, 'bag')
		end
	end

	table.sort(list, function(a, b) return rankBefore(ranks[a.key], ranks[b.key]) end)

	-- 3. Zone abilities NOT already present as action-bar buttons.
	local questCount = #list
	local C_ZoneAbility = rawget(_G, 'C_ZoneAbility')
	if C_ZoneAbility and type(C_ZoneAbility.GetActiveAbilities) == 'function' then
		local abilities = safeCall(C_ZoneAbility.GetActiveAbilities)
		if type(abilities) == 'table' then
			for _, ability in ipairs(abilities) do
				if #list - questCount >= MAX_NONQUEST_CANDIDATES then break end
				if type(ability) == 'table' then
					local spellID = isPositiveInt(ability.spellID or ability.id)
					if spellID then
						local onBar = false
						local C_ActionBar = rawget(_G, 'C_ActionBar')
						if C_ActionBar and type(C_ActionBar.FindSpellActionButtons) == 'function' then
							local buttons = safeCall(C_ActionBar.FindSpellActionButtons, spellID)
							if type(buttons) == 'table' and #buttons > 0 then onBar = true end
						end
						if not onBar then
							addCandidate(list, seen, 'spell', spellID, { source = 'zone' })
						end
					end
				end
			end
		end
	end

	-- 4. Native extra action, following the db.extra policy ('off' = no action).
	if #list - questCount < MAX_NONQUEST_CANDIDATES
		and (db.extra == 'on' or (db.extra == 'auto' and hasNativeExtraAction())) then
		addCandidate(list, seen, 'action', resolveExtraActionId(), { source = 'extra' })
	end

	if previousKey and not seen[previousKey] and not loggedStale then
		say('CPEQ: stale-clear reason=item-gone item=' .. tostring(previous and previous.id))
	end
	lootRefresh.questArea.byItem = byItem
	db.candidates = list
	db.candidateIndex = 1
	for i, c in ipairs(list) do
		if c.key == previousKey then
			db.candidateIndex = i
			return list
		end
	end
	S.candidateActive = false -- the explicit key disappeared; resume AUTO, do not pin a replacement
	return list
end

local function selectedCandidate()
	return S.candidateActive and indexedCandidate() or nil
end

local function candidateLabel(c)
	if not c then return 'none' end
	local extra
	if c.kind == 'item' and c.meta and c.meta.questID then
		extra = 'quest=' .. c.meta.questID
	elseif c.kind == 'spell' and c.meta and c.meta.source == 'zone' then
		extra = 'zone'
	elseif c.kind == 'action' then
		extra = 'extra'
	end
	return c.key .. (extra and ('(' .. extra .. ')') or '')
end

-- 0.11.0 -- ITEM / SPELL ATTRIBUTES (pattern borrowed from ExtraQuestButton,
-- ExtraQuestButton/addon.lua:234-246 UpdateAttributes).
--
-- The secure `item` and `spell` attributes are kept in step with the action
-- state OUT OF COMBAT only:
--   * quest item -> SetAttribute('item', 'item:' .. itemID)
--   * no item, an assigned spell -> spell=<spellID>
--   * neither -> both nil (the state driver / S.useAction branch takes over)
-- They are read by the ATTRIBUTE_HANDLER snippet above (that is what shows the
-- S.button and registers the key) and they are set DIRECTLY -- no macro '/click'
-- chaining is ever needed or emitted (macro /click is blocked since 11.0.2).
--
-- The non-nil value is always written FIRST, so the S.button never sees a
-- transient 'nothing to run' state and flickers to hidden between the two
-- writes.

local function applyRefreshedCandidate(previous)
	if not S.candidateActive and not previous then return end
	local c = selectedCandidate()
	if not c then S.candidateActive = false end
	if inCombat() then S.pending = true
	elseif c then
		ns.Actions.stampCandidate(c, not S.pending and previous and previous.key == c.key)
	else
		ns.Actions.refreshItemMacro()
		if not S.useAction and db.mode == 'spell' and db.spell then
			ns.Actions.stampSpell(db.spell.id, db.spell.name)
		end
		if S.button then S.button:SetAttribute('step', 1) end
		ns.Presentation.refreshIcon()
	end
	return true
end

local function refreshCandidates()
	local previous = selectedCandidate()
	collectCandidates()
	return applyRefreshedCandidate(previous)
end

-- COMMAND ONLY (a Y press never advances this). Writes db.candidateIndex only;
-- db.mode stays exactly as the player set it. The next out-of-combat moment
-- stamps the new candidate immediately; combat defers via `S.pending`.
local function nextCandidate()
	local previous = selectedCandidate()
	S.bagQuestItems = nil
	local list = collectCandidates()
	local n = #list
	if n == 0 then
		applyRefreshedCandidate(previous)
		say('CPEQ: no candidates detected')
		return nil
	end
	local index = previous and not S.candidateActive and 0 or (isPositiveInt(db.candidateIndex) or 0)
	index = (index % n) + 1
	db.candidateIndex = index
	S.candidateActive = true
	local c = db.candidates[index]
	if S.button and inCombat() then
		S.pending = true
		say('CPEQ: candidate ' .. index .. '/' .. n .. ' -> ' .. candidateLabel(c)
			.. ' (applies after combat)')
		return c
	end
	if S.button then ns.Actions.stampCandidate(c) end
	say('CPEQ: candidate ' .. index .. '/' .. n .. ' -> ' .. candidateLabel(c))
	return c
end


ns.Candidates.collectCandidates = collectCandidates
ns.Candidates.refreshCandidates = refreshCandidates
ns.Candidates.nextCandidate = nextCandidate
ns.Candidates.applyRefreshedCandidate = applyRefreshedCandidate
ns.Candidates.selectedCandidate = selectedCandidate
ns.Candidates.indexedCandidate = indexedCandidate
ns.Candidates.candidateLabel = candidateLabel
ns.Candidates.worldWatchCount = worldWatchCount
ns.Candidates.hasNativeExtraAction = hasNativeExtraAction
ns.Candidates.isPositiveInt = isPositiveInt
M.CollectCandidates = collectCandidates
M.GetCandidates = function() return db.candidates end
M.GetCandidateIndex = function() return db.candidateIndex end
M.GetCandidate = indexedCandidate
M.IsCandidateActive = function() return S.candidateActive end
M.NextCandidate = nextCandidate
M.CandidateLabel = candidateLabel
