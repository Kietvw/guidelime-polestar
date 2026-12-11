-- GLPolestar - Guidelime guide text -> a Polestar guide table.
--
-- A Guidelime guide is text: every line is a step, and codes in brackets carry
-- the meaning ("Accept [QA33 Wolves Across the Border] [G 48,42 Elwynn Forest]").
-- Parse() splits the text into lines of text and code elements; Build() turns
-- them into Polestar's guide table (docs/PACK_FORMAT.md in the Polestar repo,
-- "RegisterGuide(def)"). Where Polestar's quest database is loaded, quests get
-- their giver, hand-in NPC and objective targets from it, so the arrow can lead.
local _, ns = ...

local C = {}
ns.Convert = C

C.PACK = "guidelime"

local HEARTHSTONE = 8690

---------------------------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------------------------
local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Guidelime's markup out of a text: *highlight* and "\\" line breaks.
local function clean(s)
  -- Colour codes too: Polestar prints "|" as written.
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  s = s:gsub("%*([^\n]-)%*", "%1"):gsub("%*%*", "*"):gsub("\\\\", "\n")
  s = s:gsub("[ \t]+", " "):gsub(" ?\n ?", "\n")
  return trim(s)
end

local function slug(s)
  s = s:lower():gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")
  return s ~= "" and s or "guide"
end

local function num(s)
  return s and s ~= "" and tonumber(s) or nil
end

-- Guidelime names a guide "<min>-<max> <title>" within its group; NX refers to that.
function C.GuideName(minLevel, maxLevel, title)
  title = trim(title or "")
  if minLevel or maxLevel then
    return ((minLevel and tostring(minLevel) or "") .. "-" .. (maxLevel and tostring(maxLevel) or "") .. " " .. title)
  end
  return title
end

function C.GuideId(group, name)
  return C.PACK .. "/" .. slug(group or "guidelime") .. "/" .. slug(name)
end

---------------------------------------------------------------------------------------------
-- Classes, races, factions as Guidelime writes them (upper case, no spaces)
---------------------------------------------------------------------------------------------
local CLASSES = {
  WARRIOR = "WARRIOR", PALADIN = "PALADIN", HUNTER = "HUNTER", ROGUE = "ROGUE", PRIEST = "PRIEST",
  SHAMAN = "SHAMAN", MAGE = "MAGE", WARLOCK = "WARLOCK", DRUID = "DRUID", DEATHKNIGHT = "DEATHKNIGHT",
}
local RACES = {
  HUMAN = "Human", DWARF = "Dwarf", NIGHTELF = "NightElf", GNOME = "Gnome", DRAENEI = "Draenei",
  ORC = "Orc", UNDEAD = "Scourge", SCOURGE = "Scourge", TAUREN = "Tauren", TROLL = "Troll", BLOODELF = "BloodElf",
  SKYBORNE = "Skyborne",
}
-- Skyborne plays on both sides: no entry, so a guide for it takes no side from its races.
local RACE_FACTION = {
  Human = "Alliance", Dwarf = "Alliance", NightElf = "Alliance", Gnome = "Alliance", Draenei = "Alliance",
  Orc = "Horde", Scourge = "Horde", Tauren = "Horde", Troll = "Horde", BloodElf = "Horde",
}
local FACTIONS = { ALLIANCE = "Alliance", HORDE = "Horde" }

-- Guidelime's game flavors (Data.lua D.getFlavor). Polestar runs on WoW Forever only.
local FLAVORS = {
  CLASSIC = "CLASSIC", CLASSICERA = "CLASSIC", VANILLA = "CLASSIC", TBC = "TBC", WOTLK = "WOTLK", WRATH = "WOTLK",
  CATA = "CATA", CATACLYSM = "CATA", MOP = "MOP", MISTS = "MOP", FOREVER = "FOREVER",
}

local SKILLS = {
  FIRSTAID = "First Aid", COOKING = "Cooking", FISHING = "Fishing", ALCHEMY = "Alchemy",
  BLACKSMITHING = "Blacksmithing", ENCHANTING = "Enchanting", ENGINEERING = "Engineering",
  HERBALISM = "Herbalism", LEATHERWORKING = "Leatherworking", MINING = "Mining", SKINNING = "Skinning",
  TAILORING = "Tailoring", RIDING = "Riding", LOCKPICKING = "Lockpicking",
}

-- "Human,!Warrior,Alliance,Forever" -> { classes, races, factions, notClasses, notRaces, notForever }
-- notForever: the tag names game flavors that leave WoW Forever out.
local function appliesTo(tag)
  local out = { classes = {}, races = {}, factions = {}, notClasses = {}, notRaces = {} }
  local flavors, forever = 0, false
  for token in tag:upper():gsub("[%s%-_]", ""):gmatch("[^,]+") do
    local neg = token:sub(1, 1) == "!"
    if neg then token = token:sub(2) end
    if CLASSES[token] then
      table.insert(neg and out.notClasses or out.classes, CLASSES[token])
    elseif RACES[token] then
      table.insert(neg and out.notRaces or out.races, RACES[token])
    elseif FACTIONS[token] and not neg then
      table.insert(out.factions, FACTIONS[token])
    elseif FLAVORS[token] then
      if neg then
        if FLAVORS[token] == "FOREVER" then out.notForever = true end
      else
        flavors = flavors + 1
        if FLAVORS[token] == "FOREVER" then forever = true end
      end
    elseif token == "SOD" and not neg then
      out.notForever = true -- Season of Discovery is a Classic Era realm
    end
    -- Reputation, skill, spell, item, Hardcore conditions: not carried over.
  end
  if flavors > 0 and not forever then out.notForever = true end
  return out
end

---------------------------------------------------------------------------------------------
-- Parse
---------------------------------------------------------------------------------------------
-- Every code Guidelime knows. Longest first when matching: "REP" before "R", "QA" before "Q".
local CODES = {}
for _, c in ipairs({ "N", "NX", "LI", "D", "DL", "GA", "A", "O", "OC", "C", "OR", "Q", "QA", "QC", "QT", "QS",
  "QP", "QW", "G", "L", "XP", "H", "F", "T", "S", "P", "V", "R", "GG", "GL", "CI", "REP", "UI", "GI", "GT",
  "TAR", "SP", "LE", "SK" }) do
  CODES[c] = true
end

local function splitCode(raw)
  for n = 3, 1, -1 do
    local c = raw:sub(1, n)
    if CODES[c] then return c, trim(raw:sub(n + 1)) end
  end
  return nil, raw
end

-- "1-6 Title", "6-12Title", "Title" -> min, max, title
local function levelsAndTitle(tag)
  local a, b, title = tag:match("^%s*(%d*%.?%d*)%s*%-?%s*(%d*%.?%d*)%s*(.-)%s*$")
  return num(a), num(b), title or tag
end

-- text -> { title, minLevel, maxLevel, details, applies, next = { names }, lines = { { elements } } }
-- An element is { text = "..." } or { code = "QA", tag = "33 Wolves Across the Border" }.
function C.Parse(text)
  local g = { next = {}, lines = {}, unknown = {} }
  text = text:gsub("\r\n?", "\n"):gsub("\\\\\n", "\\\\")
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    line = line:gsub("%-%-.*", "")
    if line:find("%S") then
      local elements = {}
      local rest = line:gsub("(.-)%[(.-)%]", function(before, raw)
        if before ~= "" then elements[#elements + 1] = { text = before } end
        local code, tag = splitCode(raw)
        if not code then
          g.unknown[#g.unknown + 1] = raw
          elements[#elements + 1] = { text = raw }
        elseif code == "N" then
          g.minLevel, g.maxLevel, g.title = levelsAndTitle(tag)
        elseif code == "NX" then
          local a, b, t = levelsAndTitle(tag)
          g.next[#g.next + 1] = C.GuideName(a, b, t)
        elseif code == "D" then
          g.details = tag
        elseif code == "GA" then
          g.applies = appliesTo(tag)
        elseif code == "DL" or code == "GG" or code == "GL" or code == "GI" or code == "GT" then
          -- download links and Guidelime's automation switches: nothing to carry over
        else
          elements[#elements + 1] = { code = code, tag = tag }
        end
        return ""
      end)
      if rest ~= "" then elements[#elements + 1] = { text = rest } end
      if #elements > 0 then g.lines[#g.lines + 1] = elements end
    end
  end
  return g
end

---------------------------------------------------------------------------------------------
-- Names and places: Polestar's quest database when it is there, else the client
---------------------------------------------------------------------------------------------
local dbTried = false
local function questDB()
  local Q = Polestar and Polestar.QuestDB
  if not (Q and Q.IsLoaded) then return nil end
  if not Q.IsLoaded() and not dbTried and Q.Load then
    dbTried = true
    pcall(Q.Load)
  end
  return Q.IsLoaded() and Q or nil
end

local function db(fn, ...)
  local Q = questDB()
  if not (Q and Q[fn]) then return nil end
  local ok, v = pcall(Q[fn], ...)
  return ok and v or nil
end

local function given(title)
  return title and title ~= "" and title ~= "-" and title or nil
end

-- titles: the guide's own names for quests so far (a guide names a quest once, at [QA]).
local function questTitle(id, title, titles)
  local t = given(title)
  if t then
    titles[id] = t
    return t
  end
  t = titles[id] or db("GetQuestTitle", id)
  if not t and C_QuestLog and C_QuestLog.GetTitleForQuestID then
    local ok, v = pcall(C_QuestLog.GetTitleForQuestID, id)
    if ok and type(v) == "string" and v ~= "" then t = v end
  end
  return t or ("Quest #" .. id), t == nil
end

local function itemName(id, title)
  local n = given(title)
  if not n then
    local item = db("GetItem", id)
    n = item and item.name
  end
  if not n and C_Item and C_Item.GetItemNameByID then n = C_Item.GetItemNameByID(id) end
  if not n and GetItemInfo then n = GetItemInfo(id) end
  return n or ("Item #" .. id)
end

local function spellName(id)
  local n
  if C_Spell and C_Spell.GetSpellName then n = C_Spell.GetSpellName(id) end
  if not n and GetSpellInfo then n = GetSpellInfo(id) end
  return n
end

-- A flight path by its town ("Astranaar"): the taxi node serving this character, from
-- Polestar's travel data (Nav/TravelData.lua); it has the flight master's spot. -> node | nil
local function taxiNode(name)
  local Nav = Polestar and Polestar.Nav
  if not (Nav and Nav.FindTaxiNode and Nav.GetTaxiNode) then return nil end
  local ok, id = pcall(Nav.FindTaxiNode, name)
  if ok and id then return Nav.GetTaxiNode(id) end
  -- Faction not known yet (guides convert as addons load): any node of that name.
  local data = Nav.GetTravelData and Nav.GetTravelData()
  local want = name:lower()
  for _, node in ipairs(data and data.taxi or {}) do
    local n = type(node.name) == "string" and node.name:lower() or ""
    if n == want or n:match("^([^,]+)") == want then return node end
  end
end

-- The spawn of an NPC or object to lead to: one on `map` if any, else the first.
local function place(entity, map)
  local spawns = entity and entity.spawns
  if type(spawns) ~= "table" or #spawns == 0 then return nil end
  for _, s in ipairs(spawns) do
    if s.map == map then return s end
  end
  return spawns[1]
end

local function locate(goal, spawn)
  if spawn and spawn.map and spawn.x and spawn.y then
    goal.map, goal.x, goal.y, goal.f = spawn.map, spawn.x, spawn.y, spawn.f
  end
end

-- Where an item comes from: a dropper (best chance first) or an object, preferring
-- one with a spawn on `map`. -> spawn | nil
local function itemSource(itemID, map)
  local item = db("GetItem", itemID)
  if not item then return nil end
  local first
  local function try(list, get)
    for _, src in ipairs(list or {}) do
      local e = db(get, src.id)
      local s = place(e, map)
      if s and s.map == map then return s end
      first = first or s
    end
  end
  return try(item.droppers, "GetNpc") or try(item.objects, "GetObject") or first
end

-- A quest objective from the database as a goal with its target and place, or nil
-- when the database cannot say what it is.
local function objectiveGoal(o, name, map)
  if not o then return nil end
  local goal
  if o.kind == "kill" and o.id then
    local e = db("GetNpc", o.id)
    goal = { t = "kill", target = (e and e.name) or name, npc = e and e.name and o.id or nil, count = o.count }
    locate(goal, place(e, map))
  elseif o.kind == "item" and o.id then
    goal = { t = "collect", item = o.id, itemName = itemName(o.id), count = o.count }
    locate(goal, itemSource(o.id, map))
  elseif o.kind == "object" and o.id then
    local e = db("GetObject", o.id)
    if e and e.name then
      goal = { t = "interact", object = o.id, objName = e.name }
      locate(goal, place(e, map))
    end
  end
  return goal
end

-- An accept's giver or a turnin's recipient: npc/npcName or object/objName, placed.
local function questEnd(goal, refs, map)
  if not refs then return end
  local npc = refs.npc and refs.npc[1]
  if npc then
    local e = db("GetNpc", npc)
    goal.npc, goal.npcName = npc, e and e.name or nil
    if not goal.npcName then goal.npc = nil end
    locate(goal, place(e, map))
    return
  end
  local obj = refs.object and refs.object[1]
  if obj then
    local e = db("GetObject", obj)
    if e and e.name then goal.object, goal.objName = obj, e.name end
    locate(goal, place(e, map))
  end
end

---------------------------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------------------------
local LOCATABLE = { accept = true, turnin = true, complete = true, kill = true, collect = true,
  interact = true, use = true, task = true, note = true, vendor = true, train = true,
  getfp = true, sethome = true }

-- Goals done at an NPC: a line's [TAR] names that NPC ("At flightmaster [TAR4267]
-- Get the [P Astranaar] flightpoint"), so the arrow leads to it.
local AT_NPC = { getfp = true, sethome = true, vendor = true, train = true }

-- Goals Polestar checks off wherever the player is, so they work in an `along` step
-- (GUIDE_FORMAT.md "Along the way"); "quest": only as a quest's objective.
local ALONG = { accept = true, turnin = true, complete = true, collect = true, level = true, skill = true,
  kill = "quest", interact = "quest", use = "quest", talk = "quest" }

-- XP from level L to L + 1: Polestar's table (Levels.LEVEL_XP).
local function levelXP(level)
  local t = Polestar and Polestar.Levels and Polestar.Levels.LEVEL_XP
  local v = type(t) == "table" and t[level]
  return type(v) == "number" and v > 0 and v or nil
end

-- [XP tag] -> level, frac. "9+1000": 1000 XP into level 9; "21-5000": 5000 XP short
-- of level 21 (level 20 and some); "45.85": 85% into level 45.
local function xpGoal(level, sign, amount)
  local frac
  if sign == "." and amount ~= "" then
    frac = tonumber("0." .. amount)
  elseif sign == "+" and amount ~= "" then
    local need = levelXP(level)
    frac = need and tonumber(amount) / need
  elseif sign == "-" and amount ~= "" and level > 1 then
    local need = levelXP(level - 1)
    if need then
      level = level - 1
      frac = 1 - tonumber(amount) / need
    end
  end
  if frac and frac <= 0 then frac = nil end
  if frac and frac >= 1 then frac = 0.99 end
  return level, frac
end

-- A goto this close to a goal of its line leads where that goal does already
-- (Polestar's own guide lint: "a goto right before a goal that already leads to the same place").
local NEAR_YARDS = 200
-- Without Polestar's map frames: map percent, about 200 yards on a mid-sized zone.
local NEAR_PERCENT = 4

local function near(a, b)
  local C = Polestar and Polestar.Compat
  if C and C.MapToWorld then
    local ok1, c1, ay, ax = pcall(C.MapToWorld, a.map, a.x, a.y, a.f)
    local ok2, c2, by, bx = pcall(C.MapToWorld, b.map, b.x, b.y, b.f)
    if ok1 and ok2 and c1 and c2 then
      if c1 ~= c2 then return false end
      local dx, dy = ax - bx, ay - by
      return dx * dx + dy * dy <= NEAR_YARDS * NEAR_YARDS
    end
  end
  if a.map ~= b.map then return false end
  local dx, dy = a.x - b.x, a.y - b.y
  return dx * dx + dy * dy <= NEAR_PERCENT * NEAR_PERCENT
end

local function gotos(goals)
  local out = {}
  for _, goal in ipairs(goals) do
    if goal.t == "goto" then out[#out + 1] = goal end
  end
  return out
end

-- goals without the gotos `which` picks (default: all) that lie near a goal of the list
-- that holds the step: the arrow leads there with that goal.
local function withoutNearGotos(goals, which)
  local kept = {}
  for _, goal in ipairs(goals) do
    local drop = false
    if goal.t == "goto" and (not which or which(goal)) then
      for _, other in ipairs(goals) do
        if other.t ~= "goto" and other.t ~= "note" and not other.optional and other.map and near(goal, other) then
          drop = true
          break
        end
      end
    end
    if not drop then kept[#kept + 1] = goal end
  end
  return kept
end

-- [G] on a line with work on it ("Loot Beached Sea Creature [QA4723] [G 42,31.5 Darkshore]"):
-- Guidelime leads the arrow there and finishes the step with the work, the goto counting
-- only on a line of nothing else (CurrentGuide.lua, "go to does not matter when all other
-- objectives are completed"). So the line's last goto places its goals as [L] does (when
-- the line has no [L]), and a goto near a goal of the line is no goal of its own: the arrow
-- leads there with the goal. A goto far from every goal stays, as a waypoint on the way.
local function gotosAsPlaces(goals, loc)
  local work = false
  for _, goal in ipairs(goals) do
    if goal.t ~= "goto" and goal.t ~= "note" and not goal.optional then work = true end
  end
  if not work then return goals end
  local list = gotos(goals)
  local spot = list[#list]
  if not loc then
    for _, goal in ipairs(goals) do
      if LOCATABLE[goal.t] and (not goal.map or goal.oi) then
        goal.map, goal.x, goal.y, goal.f = spot.map, spot.x, spot.y, spot.f
      end
    end
  end
  return withoutNearGotos(goals)
end

-- One step's goals from its elements. st: the guide's running state (current zone).
-- -> step | nil, and "C" or "OC" when the line completes along with the next one.
local function buildStep(elements, st, warn)
  local goals, parts, hasText = {}, {}, false
  local only, optionalStep, loc, withNext, anyOne, excluded
  local last, lastGroup, target

  local function add(goal)
    goals[#goals + 1] = goal
    last, lastGroup = goal, nil
    return goal
  end

  -- x,y[,radius] [zone]
  local function coords(tag)
    local x, y, rest = tag:match("^(%d+%.?%d*)%s*,%s*(%d+%.?%d*)%s*(.*)$")
    if not x then return nil end
    local radius
    local r, z = rest:match("^,%s*(%d*%.?%d*)%s*(.*)$")
    if r then radius, rest = num(r), z end
    rest = trim(rest)
    if rest ~= "" then
      local map = ns.Zones.MapID(rest)
      if map then
        st.zone = map
      else
        warn("unknown zone " .. rest)
        return nil
      end
    end
    if not st.zone then
      warn("coordinates before any zone")
      return nil
    end
    x, y = tonumber(x), tonumber(y)
    if x < 0 or x > 100 or y < 0 or y > 100 then return nil end
    -- No f: Guidelime on WoW Forever reads coordinates in the client's own (live) map frame.
    return { map = st.zone, x = x, y = y }, radius
  end

  for _, el in ipairs(elements) do
    if el.text then
      parts[#parts + 1] = el.text
      if el.text:find("%a") then hasText = true end
    else
      local code, tag = el.code, el.tag
      if code == "QA" or code == "QP" or code == "QT" or code == "QC" or code == "Q" or code == "QW" or code == "QS" then
        local id, oi, title = tag:match("^(%d+)%s*,?%s*(%d*)%s*(.-)%s*$")
        id, oi = num(id), num(oi)
        if not id then
          warn("quest code without an id: " .. tag)
        else
          local name, unnamed = questTitle(id, title, st.titles)
          if title ~= "-" and not unnamed then parts[#parts + 1] = name end
          local q = (code ~= "QS") and db("GetQuest", id) or nil
          if code == "QA" or code == "QP" then
            local goal = add({ t = "accept", quest = id, title = name })
            if q then questEnd(goal, q.start, st.zone) end
          elseif code == "QT" then
            local goal = add({ t = "turnin", quest = id, title = name })
            if q then questEnd(goal, q.finish, st.zone) end
          elseif code == "QS" then
            -- Guidelime's "skip this quest": nothing to do in Polestar.
          elseif oi then
            local o = q and q.objectives and q.objectives[oi]
            local goal = objectiveGoal(o, name, st.zone)
            if goal then
              add(goal)
            else
              -- Anything else: read the goal by its quest log line.
              goal = add({ t = "kill", target = name, logLine = true })
              if o and o.map then locate(goal, o) end
            end
            goal.quest, goal.oi = id, oi
            -- [QW]: Guidelime's old optional step, as [QC][O].
            if code == "QW" then optionalStep = true end
          else
            -- The whole quest: one goal per objective when the database knows them
            -- all, so the arrow leads to each; else a complete goal at the first place.
            local objectives = q and q.objectives or {}
            local each = {}
            for i, o in ipairs(objectives) do
              local goal = objectiveGoal(o, name, st.zone)
              if not goal then
                each = nil
                break
              end
              goal.quest, goal.oi = id, i
              each[#each + 1] = goal
            end
            if each and #each > 0 then
              for _, goal in ipairs(each) do add(goal) end
              lastGroup = each
            else
              local goal = add({ t = "complete", quest = id, title = name })
              for _, o in ipairs(objectives) do
                local g = objectiveGoal(o, name, st.zone) or o
                if g.map then
                  locate(goal, g)
                  break
                end
              end
            end
            if code == "QW" then optionalStep = true end
          end
          -- No zone named yet: the quest's place gives one, as Guidelime takes the quest's zone.
          if not st.zone and last and last.map then st.zone = last.map end
        end
      elseif code == "G" then
        local p, radius = coords(tag)
        if p then
          p.t = "goto"
          if radius and radius > 0 then p.r = radius end
          add(p)
        end
      elseif code == "L" then
        loc = coords(tag) or loc
      elseif code == "XP" then
        local level, sign, amount, text = tag:match("^(%d+)%s*([%+%-%.]?)(%d*)%s*(.-)%s*$")
        level = num(level)
        if level then
          local lv, frac = xpGoal(level, sign, amount)
          local goal = add({ t = "level", level = lv, frac = frac })
          if text ~= "" then goal.text = clean(text) end
          parts[#parts + 1] = text ~= "" and text or ("level " .. tag)
        else
          warn("bad XP code: " .. tag)
        end
      elseif code == "H" then
        if tag ~= "" then
          add({ t = "hearth", location = tag })
        else
          add({ t = "cast", spell = HEARTHSTONE, spellName = spellName(HEARTHSTONE) or "Hearthstone" })
        end
        parts[#parts + 1] = tag
      elseif code == "F" then
        add(tag ~= "" and { t = "fly", location = tag } or { t = "task", text = "Fly" })
        parts[#parts + 1] = tag
      elseif code == "P" then
        add(tag ~= "" and { t = "getfp", location = tag } or { t = "task", text = "Get the flight path" })
        parts[#parts + 1] = tag
      elseif code == "S" then
        add(tag ~= "" and { t = "sethome", location = tag } or { t = "task", text = "Set your hearthstone" })
        parts[#parts + 1] = tag
      elseif code == "T" then
        add({ t = "train", class = true })
        parts[#parts + 1] = tag
      elseif code == "V" or code == "R" then
        add({ t = "vendor", text = code == "R" and "Repair" or nil })
        parts[#parts + 1] = tag
      elseif code == "CI" then
        local id, count, title = tag:match("^(%d+)%s*,?%s*(%d*)%s*(.-)%s*$")
        id = num(id)
        if id then
          local n = itemName(id, title)
          add({ t = "collect", item = id, itemName = n, count = num(count) or 1 })
          if title ~= "-" then parts[#parts + 1] = n end
        end
      elseif code == "UI" then
        local id, _, title = tag:match("^(%d+)%s*,?%s*(%d*)%s*(.-)%s*$")
        id = num(id)
        if id then
          -- Guidelime's use-item button; in Polestar an optional goal with the item to click.
          add({ t = "use", item = id, itemName = itemName(id, title), optional = true })
        end
      elseif code == "TAR" then
        local id, title = tag:match("^(%d+)%s*(.-)%s*$")
        local e = num(id) and db("GetNpc", num(id))
        local n = given(title) or (e and e.name)
        if e and not target then target = { id = num(id), name = n, entity = e } end
        if n then
          add({ t = "note", text = "Target: " .. n })
          parts[#parts + 1] = n
        end
      elseif code == "SP" then
        local id, _, title = tag:match("^(%d+)%s*,?%s*(%d*)%s*(.-)%s*$")
        id = num(id)
        local n = id and (given(title) or spellName(id))
        if n then
          add({ t = "cast", spell = id, spellName = n })
          parts[#parts + 1] = n
        else
          parts[#parts + 1] = tag
        end
      elseif code == "LE" then
        -- "SP 20271" or several: "SP 20271, SP 19740"
        local names = {}
        for id in tag:gmatch("[Ss][Pp]%s*(%d+)") do
          id = tonumber(id)
          local n = spellName(id)
          if n then
            add({ t = "learn", spell = id, spellName = n })
            names[#names + 1] = n
          end
        end
        parts[#parts + 1] = #names > 0 and table.concat(names, ", ") or tag
      elseif code == "SK" then
        local skill, value = tag:match("^([^%d]+)%s*(%d*)")
        local name = skill and SKILLS[skill:upper():gsub("%s", "")]
        if name then
          add({ t = "skill", skill = name, level = num(value) or 1 })
          parts[#parts + 1] = name .. (value ~= "" and (" " .. value) or "")
        end
      elseif code == "REP" then
        parts[#parts + 1] = tag
      elseif code == "LI" then
        local _, _, t = levelsAndTitle(tag)
        parts[#parts + 1] = t
      elseif code == "A" then
        local a = appliesTo(tag)
        if a.notForever then excluded = true end
        only = only or {}
        local function put(key, list, prefix)
          for _, v in ipairs(list) do
            only[key] = only[key] or {}
            table.insert(only[key], prefix .. v)
          end
        end
        put("classes", a.classes, ""); put("classes", a.notClasses, "!")
        put("races", a.races, ""); put("races", a.notRaces, "!")
        put("factions", a.factions, "")
      elseif code == "O" then
        if tag ~= "" then parts[#parts + 1] = tag end
        if lastGroup then
          for _, goal in ipairs(lastGroup) do goal.optional = true end
        elseif last then
          last.optional = true
        else
          optionalStep = true
        end
      elseif code == "OC" then
        withNext = "OC"
        if tag ~= "" then parts[#parts + 1] = tag end
      elseif code == "C" then
        withNext = withNext or "C"
        if tag ~= "" then parts[#parts + 1] = tag end
      elseif code == "OR" then
        anyOne = true
      end
    end
  end
  if excluded then return nil end

  if target then
    for _, goal in ipairs(goals) do
      if AT_NPC[goal.t] and not goal.npc then
        goal.npc, goal.npcName = target.id, target.name
        if not goal.map then locate(goal, place(target.entity, st.zone)) end
      end
    end
  end
  for _, goal in ipairs(goals) do
    -- The quest database leaves most flight masters out; the flight path's node has the spot.
    if goal.t == "getfp" and not goal.map and goal.location then
      locate(goal, taxiNode(goal.location))
    end
  end

  if loc then
    for _, goal in ipairs(goals) do
      -- The author's spot wins over the database's for quest objectives (mobs spawn in many places).
      if LOCATABLE[goal.t] and (not goal.map or goal.oi) then
        goal.map, goal.x, goal.y, goal.f = loc.map, loc.x, loc.y, loc.f
      end
    end
  end

  if #gotos(goals) > 0 and not (optionalStep and not withNext) then
    goals = gotosAsPlaces(goals, loc)
  end

  local note = hasText and clean(table.concat(parts, "")) or nil
  if note == "" then note = nil end
  if #goals == 0 and withNext then
    -- A heading or remark for the next step ("[OC]South at Sentinel Hill"): Build carries it over.
    if not note then return nil end
  elseif #goals == 0 then
    if not note then return nil end
    -- A line of text only: Guidelime ticks it by hand, and so does Polestar.
    local goal = add({ t = "task", text = note })
    if loc then goal.map, goal.x, goal.y, goal.f = loc.map, loc.x, loc.y, loc.f end
    note = nil
  end
  local along
  if optionalStep and not withNext then
    -- Guidelime's optional step stays up beside the steps after it until it is done.
    -- Polestar's `along` step is that, for goals it can check wherever the player is;
    -- a step of other goals goes into the next step instead, as optional goals there.
    local kept, place = {}, nil
    for _, goal in ipairs(goals) do
      if ALONG[goal.t] == true or (ALONG[goal.t] == "quest" and goal.quest) then
        kept[#kept + 1] = goal
      elseif goal.t == "note" then
        kept[#kept + 1] = goal
      elseif goal.t == "goto" then
        place = place or goal
      end
    end
    local work = false
    for _, goal in ipairs(kept) do
      if goal.t ~= "note" then work = true end
    end
    if work then
      along = true
      goals = kept
      for _, goal in ipairs(goals) do
        if place and LOCATABLE[goal.t] and not goal.map then
          goal.map, goal.x, goal.y = place.map, place.x, place.y
        end
      end
    else
      withNext = "OC"
    end
  end
  if only then
    for key, list in pairs(only) do
      if #list == 0 then only[key] = nil end
    end
    if next(only) == nil then only = nil end
  end
  if anyOne then
    -- [OR]: any one goal completes the step; Polestar's `either` set (pack format 11).
    local set = {}
    for _, goal in ipairs(goals) do
      if goal.t ~= "note" and not goal.optional then set[#set + 1] = goal end
    end
    if #set > 1 then
      for _, goal in ipairs(set) do goal.either = true end
    end
  end
  if not along and not withNext then
    -- Nothing that holds the step ("Equip [UI 1234]"): Polestar would pass it at once,
    -- Guidelime has it ticked by hand.
    local holds = false
    for _, goal in ipairs(goals) do
      if goal.t ~= "note" and not goal.optional then holds = true end
    end
    if not holds then
      goals[#goals + 1] = { t = "task", text = note or "Done" }
      note = nil
    end
  end
  -- An along step shows only its title and goals (not its note) in "Along the way",
  -- under that heading: Sage's "Ongoing" in front would say it twice.
  if along and note then note = note:gsub("^[Oo]ngoing:?%s*", "") end
  if note == "" then note = nil end
  return { note = note, only = only, goals = goals, along = along, title = along and note or nil }, withNext
end

-- Guidelime's [OC]/[C] line completes together with the next step. Polestar has no
-- such step (and skips a step of optional goals at once), so the line goes into the
-- next step: a bare heading as its title, anything else as goals ahead of its own,
-- each kept to the line's classes/races. [OC]'s goals are optional there.
local function carry(pending, step, kind)
  if #step.goals == 0 and not step.only then
    pending.titles[#pending.titles + 1] = step.note
    return
  end
  if step.note then
    pending.goals[#pending.goals + 1] = { t = "note", text = step.note, only = step.only }
  end
  for _, goal in ipairs(step.goals) do
    -- The line's own text already names its target; its "Target:" notes would repeat it.
    if not (goal.t == "note" and step.note) then
      goal.only = goal.only or step.only
      if kind == "OC" and goal.t ~= "note" then goal.optional = true end
      pending.goals[#pending.goals + 1] = goal
    end
  end
end

local function land(pending, step)
  if #pending.titles > 0 and not step.title then
    step.title = table.concat(pending.titles, " - ")
  end
  local carried = {}
  for i = #pending.goals, 1, -1 do
    carried[pending.goals[i]] = true
    table.insert(step.goals, 1, pending.goals[i])
  end
  -- "[OC]Northeast at the ship wreckage [G 39.5,27.5]" over the line that loots there:
  -- the heading's goto leads where the step's goal does.
  step.goals = withoutNearGotos(step.goals, function(goal) return carried[goal] and goal.optional end)
  pending.titles, pending.goals = {}, {}
end

-- parsed: C.Parse's result; group: the guide's group (Guidelime's guide list heading).
-- -> def, warnings | nil, err
function C.Build(parsed, group)
  if not parsed.title or parsed.title == "" then return nil, "the guide has no [N ...] name" end
  local warnings = {}
  local function warn(msg) warnings[#warnings + 1] = msg end
  for _, raw in ipairs(parsed.unknown) do warn("unknown code [" .. raw .. "]") end

  local name = C.GuideName(parsed.minLevel, parsed.maxLevel, parsed.title)
  local def = {
    id = C.GuideId(group, name),
    pack = C.PACK,
    title = clean(parsed.title),
    minLevel = parsed.minLevel,
    maxLevel = parsed.maxLevel,
    category = "Leveling",
    folder = group,
    author = group,
    steps = {},
  }

  local a = parsed.applies
  if a then
    if a.notForever then return nil, "the guide is for another game than WoW Forever", true end
    if #a.factions > 0 then def.faction = a.factions[1] end
    -- Polestar reads "!X" as "not X" in a guide's lists as in a step's.
    local function list(yes, no)
      local out = {}
      for _, v in ipairs(yes) do out[#out + 1] = v end
      for _, v in ipairs(no) do out[#out + 1] = "!" .. v end
      return #out > 0 and out or nil
    end
    def.classes = list(a.classes, a.notClasses)
    def.races = list(a.races, a.notRaces)
    -- A guide for races of one side is that side's.
    if not def.faction and #a.races > 0 then
      local side = RACE_FACTION[a.races[1]]
      for _, r in ipairs(a.races) do
        if RACE_FACTION[r] ~= side then side = nil end
      end
      def.faction = side
    end
  end

  if parsed.details then
    local d = clean(parsed.details)
    if d ~= "" then def.pitch = #d > 240 and (d:sub(1, 237) .. "...") or d end
  end

  if #parsed.next > 0 then
    -- Every NX the player fits is offered; guides that are not there are left out by Polestar.
    def.nextChoices = {}
    for _, n in ipairs(parsed.next) do
      def.nextChoices[#def.nextChoices + 1] = C.GuideId(group, n)
    end
  end

  local st = { titles = {} }
  local pending = { titles = {}, goals = {} }
  for i, elements in ipairs(parsed.lines) do
    local step, withNext = buildStep(elements, st, function(msg) warn(("line %d: %s"):format(i, msg)) end)
    if step and withNext then
      carry(pending, step, withNext)
    elseif step and step.along then
      -- The route passes over it: carried lines wait for the next step it stops at.
      def.steps[#def.steps + 1] = step
    elseif step then
      land(pending, step)
      def.steps[#def.steps + 1] = step
    end
  end
  -- [OC] lines at the very end: a step of their own, ticked by hand.
  if #pending.titles > 0 or #pending.goals > 0 then
    local text = table.concat(pending.titles, "\n")
    local step = { goals = { { t = "task", text = text ~= "" and text or "Done" } } }
    land(pending, step)
    step.title = nil
    def.steps[#def.steps + 1] = step
  end
  if #def.steps == 0 then return nil, "the guide has no steps" end
  return def, warnings
end

-- text, group -> def, warnings | nil, err, skipped (true: a guide for another game, left out)
function C.Convert(text, group)
  if type(text) ~= "string" then return nil, "the guide is not text" end
  local ok, parsed = pcall(C.Parse, text)
  if not ok then return nil, "could not read the guide: " .. tostring(parsed) end
  local ok2, def, warnings, skipped = pcall(C.Build, parsed, group)
  if not ok2 then return nil, "could not convert the guide: " .. tostring(def) end
  return def, warnings, skipped
end
