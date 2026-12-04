-- Rank Watch: marks action bar spells that are below the highest learned rank.
local ADDON = ...

local BARS = {
    "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
    "MultiBarRightButton", "MultiBarLeftButton",
    "MultiBar5Button", "MultiBar6Button", "MultiBar7Button",
}
local BORDER_ATLAS = "UI-HUD-ActionBar-IconFrame-Border"
local GLOW_ATLAS = "UI-HUD-ActionBar-Proc-Loop-Flipbook"
local GLOW_COLOR = { 1, 0.1, 0.1 }    -- a higher rank is learned
local TRAIN_COLOR = { 1, 0.55, 0 }   -- a higher rank waits at the trainer
local PREFIX = "|cffff9933Rank Watch:|r "

local DB
local CHAR -- per character part of DB: what the trainer was seen to offer
local defaults = { enabled = true, macros = false }

local buttons = {}
local best = {}      -- spell name -> highest learned rank number
local trainable = {} -- spell name -> highest rank the trainer can teach at the current level,
                      -- or true when the rank number of that spell is not known yet
local lowBook = {}   -- spellID -> true when the spellbook itself calls it a low rank
local bookDirty = true
local futureCount = 0 -- not yet learned spells the spellbook lists, for /rw debug
local pending = false

local PLAYER_BANK = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
local SPELL_ITEM = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell or 1
local FUTURE_ITEM = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.FutureSpell or 2

local function RankNumber(text)
    return text and tonumber(text:match("%d+")) or nil
end

local function SpellRank(spellID)
    return RankNumber(C_Spell.GetSpellSubtext(spellID))
end

-- Raw findings of the last scan, saved with the settings so they can be read from disk.
local function Note(...)
    local dump = DB.dump
    if #dump < 300 then
        dump[#dump + 1] = strjoin("|", tostringall(...))
    end
end

local function Offer(name, rank)
    local have = trainable[name]
    if rank == true then
        trainable[name] = have or true
    elseif have == nil or have == true or rank > have then
        trainable[name] = rank
    end
end

local function ScanSpellBook()
    wipe(best)
    wipe(lowBook)
    wipe(trainable)
    futureCount = 0
    DB.dump = {}
    bookDirty = false
    local level = UnitLevel("player")
    for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
        local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
        if info then
            for slot = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
                local item = C_SpellBook.GetSpellBookItemInfo(slot, PLAYER_BANK)
                if item and item.itemType == SPELL_ITEM and not item.isPassive then
                    local id = item.spellID or item.actionID
                    local rank = RankNumber(item.subName) or (id and SpellRank(id))
                    if rank and item.name and rank > (best[item.name] or 0) then
                        best[item.name] = rank
                    end
                    if id and C_SpellBook.IsSpellBookItemLowRank
                        and C_SpellBook.IsSpellBookItemLowRank(slot, PLAYER_BANK) then
                        lowBook[id] = true
                    end
                elseif item and item.itemType == FUTURE_ITEM and not item.isPassive and not item.isOffSpec then
                    -- Not learned yet. The spellbook treats such a spell as waiting at the
                    -- trainer once the character has reached the level it is learned at.
                    local id = item.spellID or item.actionID
                    local rank = RankNumber(item.subName) or (id and SpellRank(id))
                    local learnedAt = C_SpellBook.GetSpellBookItemLevelLearned(slot, PLAYER_BANK)
                    Note("future", id, item.name, item.subName, learnedAt)
                    if not rank and id and C_Spell.RequestLoadSpellData then
                        C_Spell.RequestLoadSpellData(id) -- SPELL_TEXT_UPDATE brings the rank text
                    end
                    if item.name and learnedAt and learnedAt <= level then
                        Offer(item.name, rank or true)
                    end
                end
            end
        end
    end
    -- Second source: the list of spells the class gets at each level up to the current one.
    if C_SpellBook.GetCurrentLevelSpells then
        for lvl = 1, level do
            for _, id in ipairs(C_SpellBook.GetCurrentLevelSpells(lvl) or {}) do
                local known = C_SpellBook.IsSpellKnownOrInSpellBook and C_SpellBook.IsSpellKnownOrInSpellBook(id)
                if not known then
                    local name, rank = C_Spell.GetSpellName(id), SpellRank(id)
                    Note("level", id, name, rank, lvl)
                    if name and rank then
                        Offer(name, rank)
                    end
                end
            end
        end
    end
    -- Third source: what the class trainer listed the last time its window was open.
    for name, ranks in pairs(CHAR.trainer) do
        for rank, reqLevel in pairs(ranks) do
            if reqLevel <= level then
                Offer(name, rank)
            end
        end
    end
end

-- Remembers the trainer's list: spell name -> rank -> required level, for every
-- spell not learned yet. Learned ones are dropped.
local function ScanTrainer()
    if not GetNumTrainerServices or (IsTradeskillTrainer and IsTradeskillTrainer()) then
        return
    end
    for index = 1, GetNumTrainerServices() do
        local name, kind, _, reqLevel, subText = GetTrainerServiceInfo(index)
        if name and (kind == "available" or kind == "unavailable" or kind == "used") then
            local rank = RankNumber(subText) or 1
            if kind == "used" then
                if CHAR.trainer[name] then
                    CHAR.trainer[name][rank] = nil
                end
            else
                CHAR.trainer[name] = CHAR.trainer[name] or {}
                CHAR.trainer[name][rank] = reqLevel or 0
            end
        end
    end
    bookDirty = true
end

-- Highest learned rank of the spell with this name. A lookup by name resolves
-- to the highest known rank, which covers a spellbook that lists only one rank.
local function BestRank(name)
    local rank = best[name] or 0
    local info = C_Spell.GetSpellInfo(name)
    if info and info.spellID then
        local byName = SpellRank(info.spellID)
        if byName and byName > rank then
            rank = byName
        end
    end
    return rank
end

-- Returns rank, bestRank, color when spellID is a lower rank of a learned spell
-- or of a spell the trainer can teach now.
local function LowRank(spellID)
    if bookDirty then
        ScanSpellBook()
    end
    local name = C_Spell.GetSpellName(spellID)
    local rank = SpellRank(spellID)
    if name then
        -- A spell with a single learned rank may carry no rank text at all.
        local top = BestRank(name)
        if (rank or 1) < top then
            return rank or 1, top, GLOW_COLOR
        end
    end
    local train = name and trainable[name]
    if train == true and rank then
        return rank, "+", TRAIN_COLOR
    elseif train and train ~= true and (rank or 1) < train then
        return rank or 1, train, TRAIN_COLOR
    end
    if lowBook[spellID] then
        return rank or 0, nil, GLOW_COLOR
    end
end

local function ActionSpell(slot)
    local kind, id, subType = GetActionInfo(slot)
    if kind == "spell" then
        return id
    elseif kind == "macro" and DB.macros then
        if subType == "spell" then
            return id
        end
        return id and GetMacroSpell and GetMacroSpell(id) or nil
    end
end

local function HasAtlas(atlas)
    return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) ~= nil
end

local function Mark(button)
    local mark = button.RankWatchMark
    if mark then
        return mark
    end
    mark = {}
    local border
    if HasAtlas(GLOW_ATLAS) then
        -- The game's own proc glow that runs around the button, recoloured red.
        border = CreateFrame("Frame", nil, button)
        local width, height = button:GetSize()
        border:SetSize(width * 1.4, height * 1.4)
        border:SetPoint("CENTER")
        local glow = border:CreateTexture(nil, "ARTWORK")
        glow:SetAtlas(GLOW_ATLAS)
        glow:SetAllPoints()
        glow:SetDesaturated(true)
        mark.tint = glow
        local loop = border:CreateAnimationGroup()
        loop:SetLooping("REPEAT")
        local flip = loop:CreateAnimation("FlipBook")
        flip:SetTarget(glow)
        flip:SetDuration(1)
        flip:SetFlipBookRows(6)
        flip:SetFlipBookColumns(5)
        flip:SetFlipBookFrames(30)
        flip:SetFlipBookFrameWidth(0)
        flip:SetFlipBookFrameHeight(0)
        border:SetScript("OnShow", function() loop:Play() end)
        border:SetScript("OnHide", function() loop:Stop() end)
        loop:Play()
    else
        border = button:CreateTexture(nil, "OVERLAY", nil, 2)
        if HasAtlas(BORDER_ATLAS) then
            border:SetAtlas(BORDER_ATLAS, true)
            border:SetPoint("TOPLEFT")
            mark.tint = border
        else
            border:SetAllPoints(button.icon or button)
            border:SetColorTexture(1, 1, 1, 0.3)
            mark.tint = border
        end
    end
    mark.border = border
    local text = (button.TextOverlayContainer or button):CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    text:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 4, 4)
    mark.text = text
    button.RankWatchMark = mark
    return mark
end

local function UpdateButton(button)
    local rank, top, color
    if DB.enabled and button.action then
        local spellID = ActionSpell(button.action)
        if spellID then
            rank, top, color = LowRank(spellID)
        end
    end
    if rank then
        local mark = Mark(button)
        mark.tint:SetVertexColor(color[1], color[2], color[3])
        mark.text:SetTextColor(color[1], color[2], color[3])
        mark.border:Show()
        mark.text:SetText(top == "+" and (rank .. "+") or top and (rank .. "/" .. top) or tostring(rank))
        mark.text:Show()
    elseif button.RankWatchMark then
        button.RankWatchMark.border:Hide()
        button.RankWatchMark.text:Hide()
    end
end

local function UpdateAll()
    pending = false
    if bookDirty then
        ScanSpellBook()
        Note("player", UnitLevel("player"))
        for _, button in ipairs(buttons) do
            local kind, id = GetActionInfo(button.action or 0)
            if kind == "spell" and id then
                Note("bar", button:GetName(), id, C_Spell.GetSpellName(id), C_Spell.GetSpellSubtext(id))
            end
        end
    end
    for _, button in ipairs(buttons) do
        UpdateButton(button)
    end
end

local function Schedule()
    if not pending then
        pending = true
        C_Timer.After(0.1, UpdateAll)
    end
end

local function CollectButtons()
    for _, prefix in ipairs(BARS) do
        for i = 1, 12 do
            local button = _G[prefix .. i]
            if button then
                buttons[#buttons + 1] = button
                if button.Update then
                    hooksecurefunc(button, "Update", UpdateButton)
                end
            end
        end
    end
end

local function Report()
    ScanSpellBook()
    local found = 0
    for _, button in ipairs(buttons) do
        local spellID = button.action and ActionSpell(button.action)
        local rank, top, color
        if spellID then
            rank, top, color = LowRank(spellID)
        end
        if rank then
            found = found + 1
            local known = color == TRAIN_COLOR and ", у учителя доступен " or ", выучен "
            print(("  %s: %s, уровень %d%s"):format(button:GetName(), C_Spell.GetSpellName(spellID) or spellID,
                rank, top and (known .. (top == "+" and "следующий" or top)) or ""))
        end
    end
    if found == 0 then
        print(PREFIX .. "на панелях все заклинания максимального доступного уровня.")
    else
        print(PREFIX .. "заклинаний не максимального уровня: " .. found .. ".")
    end
end

-- Raw data for every spell button, to check what the game reports.
local function Debug()
    ScanSpellBook()
    print(PREFIX .. "невыученных заклинаний в книге: " .. futureCount .. ".")
    for name, rank in pairs(trainable) do
        print(("  у учителя: %s, уровень %s"):format(name, tostring(rank)))
    end
    for _, button in ipairs(buttons) do
        local kind, id, subType = GetActionInfo(button.action or 0)
        if kind == "spell" or kind == "macro" then
            local spellID = kind == "spell" and id or (subType == "spell" and id) or (GetMacroSpell and GetMacroSpell(id))
            if spellID then
                local name = C_Spell.GetSpellName(spellID)
                local byName = name and C_Spell.GetSpellInfo(name)
                local highest = C_ActionBar.IsHighestSpellRank and C_ActionBar.IsHighestSpellRank(spellID)
                print(("%s %s id=%s name=%s sub=%s book=%s train=%s byName=%s lowBook=%s highest=%s"):format(
                    button:GetName(), kind, tostring(spellID), tostring(name),
                    tostring(C_Spell.GetSpellSubtext(spellID)), tostring(name and best[name]), tostring(name and trainable[name]),
                    tostring(byName and byName.spellID), tostring(lowBook[spellID]), tostring(highest)))
            end
        end
    end
end

local function OnOff(value)
    return value and "включена" or "выключена"
end

SLASH_RANKWATCH1 = "/rankwatch"
SLASH_RANKWATCH2 = "/rw"
SlashCmdList.RANKWATCH = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    if msg == "" or msg == "list" then
        Report()
    elseif msg == "toggle" then
        DB.enabled = not DB.enabled
        print(PREFIX .. "подсветка " .. OnOff(DB.enabled) .. ".")
    elseif msg == "macros" then
        DB.macros = not DB.macros
        print(PREFIX .. "проверка макросов " .. OnOff(DB.macros) .. ".")
    elseif msg == "debug" then
        Debug()
    else
        print(PREFIX .. "команды: /rw (список), /rw toggle (вкл/выкл), /rw macros (проверять макросы), /rw debug.")
    end
    UpdateAll()
end

local SPELL_EVENTS = {
    SPELLS_CHANGED = true, LEARNED_SPELL_IN_SKILL_LINE = true, LEARNED_SPELL_IN_TAB = true,
    SPELL_TEXT_UPDATE = true, SPELL_DATA_LOAD_RESULT = true, PLAYER_ENTERING_WORLD = true, PLAYER_LEVEL_UP = true,
}
local BAR_EVENTS = {
    "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR",
    "UPDATE_SHAPESHIFT_FORM", "UPDATE_MACROS", "TRAINER_SHOW", "TRAINER_UPDATE",
}

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" then
        RankWatchDB = RankWatchDB or {}
        DB = RankWatchDB
        for key, value in pairs(defaults) do
            if DB[key] == nil then
                DB[key] = value
            end
        end
        DB.dump = {}
        DB.chars = DB.chars or {}
        local key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
        DB.chars[key] = DB.chars[key] or {}
        CHAR = DB.chars[key]
        CHAR.trainer = CHAR.trainer or {}
        CollectButtons()
        -- An event name this client does not know makes RegisterEvent throw.
        for name in pairs(SPELL_EVENTS) do
            pcall(self.RegisterEvent, self, name)
        end
        for _, name in ipairs(BAR_EVENTS) do
            pcall(self.RegisterEvent, self, name)
        end
    elseif event == "TRAINER_SHOW" or event == "TRAINER_UPDATE" then
        ScanTrainer()
    elseif SPELL_EVENTS[event] then
        bookDirty = true
    end
    Schedule()
end)
