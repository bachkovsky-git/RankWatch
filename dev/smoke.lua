-- Запуск: lua5.1 dev/smoke.lua  (заглушка API игры, проверка логики подсветки)
local spells = { -- id -> {name, subtext}
    [585] = {"Кара", "Уровень 1"}, [591] = {"Кара", "Уровень 2"}, [598] = {"Кара", "Уровень 3"},
    [2050] = {"Малое исцеление", "Уровень 1"}, [2052] = {"Малое исцеление", "Уровень 2"},
    [17] = {"Слово силы: Щит", "Уровень 1"}, [586] = {"Уход в тень", ""},
    [100] = {"Только имя", "Уровень 1"}, [101] = {"Только имя", "Уровень 4"},
    [592] = {"Слово силы: Щит", "Уровень 2"}, [600] = {"Слово силы: Щит", "Уровень 3"},
    [984] = {"Кара", "Уровень 4"}, [9484] = {"Сковывание нежити", ""},
    [601] = {"Слово силы: Щит", "Уровень 9"}, [9999] = {"Другое заклинание", ""},
}
-- ещё не выучены: id -> уровень изучения
local future = { [592] = 12, [600] = 18, [984] = 14 }
local playerLevel = 14
UnitLevel = function() return playerLevel end
UnitName = function() return "Тест" end
UnitClass = function() return "Жрец", "PRIEST" end
UnitRace = function() return "Человек", "Human", 1 end
UnitFactionGroup = function() return "Alliance" end
-- урезанная таблица в формате Data.lua; 601 только для другой расы, 9999 с другим именем (не ранг)
RankWatchNext = { PRIEST = { [17] = {{601, 2, 3}, {592, 12}}, [592] = {{600, 18}}, [598] = {{984, 14}}, [9484] = {{9485, 40}}, [586] = {{9999, 2}} } }
strjoin = function(sep, ...) return table.concat({...}, sep) end
tostringall = function(...) local t = {...}; for i = 1, select("#", ...) do t[i] = tostring(t[i]) end; return unpack(t, 1, select("#", ...)) end
-- окно учителя: Оковы без текста ранга на панели, у учителя уровень 2
local services = { {"Сковывание нежити", "available", nil, 10, "Уровень 2"}, {"Кара", "used", nil, 1, "Уровень 1"} }
GetNumTrainerServices = function() return #services end
GetTrainerServiceInfo = function(i) return unpack(services[i], 1, 5) end
local book = {9484, 585, 591, 598, 2050, 2052, 17, 586, 100, 592, 600, 984}  -- 101 выучен, но в книге не показан
local byName = { ["Сковывание нежити"] = 9484,  ["Кара"] = 598, ["Малое исцеление"] = 2052, ["Слово силы: Щит"] = 17, ["Только имя"] = 101, ["Уход в тень"] = 586 }
local actions = { [1] = {"spell", 591}, [2] = {"spell", 598}, [3] = {"spell", 2050}, [4] = {"spell", 17},
    [5] = {"spell", 586}, [6] = {"macro", 585, "spell"}, [7] = {"item", 5}, [8] = {"spell", 100}, [9] = {"spell", 9484} }

wipe = function(t) for k in pairs(t) do t[k] = nil end end
Enum = { SpellBookSpellBank = { Player = 0 }, SpellBookItemType = { Spell = 1, FutureSpell = 2 } }
C_Spell = {
    GetSpellSubtext = function(id) return spells[id] and spells[id][2] end,
    GetSpellName = function(id) return spells[id] and spells[id][1] end,
    GetSpellInfo = function(x) local id = byName[x]; return id and { spellID = id } end,
}
C_SpellBook = {
    GetNumSpellBookSkillLines = function() return 1 end,
    GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #book } end,
    GetSpellBookItemInfo = function(slot) local id = book[slot]
        return { spellID = id, actionID = id, itemType = future[id] and 2 or 1, name = spells[id][1], subName = spells[id][2], isPassive = false } end,
    IsSpellBookItemLowRank = function() return false end,
    IsSpellKnown = function(id) for _, known in ipairs(book) do if known == id and not future[id] then return true end end return false end,
    GetSpellBookItemLevelLearned = function(slot) return future[book[slot]] or 1 end,
}
C_ActionBar = {}
C_Texture = { GetAtlasInfo = function() return {} end }
GetActionInfo = function(slot) local a = actions[slot]; if a then return a[1], a[2], a[3] end end
local timers = {}
C_Timer = { After = function(_, f) timers[#timers + 1] = f end }
local function region()
    local r = { shown = false }
    for _, m in ipairs{"SetSize", "SetVertexColor", "SetDesaturated", "SetLooping", "SetTarget", "SetDuration", "SetFlipBookRows", "SetFlipBookColumns", "SetFlipBookFrames", "SetFlipBookFrameWidth", "SetFlipBookFrameHeight", "Play", "Stop", "SetScript", "SetAtlas", "SetPoint", "SetVertexColor", "SetAllPoints", "SetColorTexture", "SetTextColor"} do r[m] = function() end end
    r.Show = function(s) s.shown = true end; r.Hide = function(s) s.shown = false end
    r.SetShown = function(s, v) s.shown = v end
    r.SetChecked = function(s, v) s.checked = v end; r.GetChecked = function(s) return s.checked end
    r.scripts = {}; r.SetScript = function(s, name, f) s.scripts[name] = f end
    r.CreateFontString = region
    r.SetText = function(s, t) s.text = t end
    r.SetTextColor = function(s, red, green) s.orange = green > 0.3 end
    r.CreateTexture = region; r.CreateAnimationGroup = region; r.CreateAnimation = region
    return r
end
hooksecurefunc = function(t, k, f) local o = t[k]; t[k] = function(...) o(...); f(...) end end
for i = 1, 12 do
    _G["ActionButton" .. i] = { action = i, Update = function() end, GetName = function() return "ActionButton" .. i end,
        CreateTexture = region, CreateFontString = region, GetSize = function() return 45, 45 end }
end
SlashCmdList = {}
local handler
local created = {}
Settings = { RegisterCanvasLayoutCategory = function(panel) created.panel = panel; return { GetID = function() return 7 end } end,
    RegisterAddOnCategory = function(c) created.category = c end, OpenToCategory = function(id) created.opened = id end }
CreateFrame = function(kind, _, parent) if parent or handler then local w = region(); if kind == "CheckButton" then created[#created + 1] = w end; return w end return { RegisterEvent = function(_, e) if e == "LEARNED_SPELL_IN_TAB" then error("unknown event") end end,
    SetScript = function(_, _, f) handler = f end } end

assert(loadfile("RankWatch.lua"))("RankWatch")
local f = {}
f.RegisterEvent = function(_, e) if e == "LEARNED_SPELL_IN_TAB" then error("unknown event") end end
handler(f, "PLAYER_LOGIN")
for _, t in ipairs(timers) do t() end

local function shown(i) local m = _G["ActionButton" .. i].RankWatchMark; return m and m.border.shown and m.text.text or false end
local function orange(i) return _G["ActionButton" .. i].RankWatchMark.text.orange end
local expect = { [1] = "2/3", [2] = "3/4", [3] = "1/2", [4] = "1/2", [5] = false, [6] = false, [7] = false, [8] = "1/4" }
for i, want in pairs(expect) do
    assert(shown(i) == want, ("кнопка %d: ожидалось %s, получено %s"):format(i, tostring(want), tostring(shown(i))))
end
assert(not orange(1) and orange(2) and orange(4), "цвета: красный для выученного, оранжевый для учителя")
SlashCmdList.RANKWATCH("macros")
assert(shown(6) == "1/3", "макрос после /rw macros")
actions[1] = {"spell", 2052}; ActionButton1:Update()
assert(shown(1) == false, "снятие подсветки после замены")
playerLevel = 18; handler(f, "PLAYER_LEVEL_UP"); for _, t in ipairs(timers) do t() end
assert(shown(4) == "1/3", "новый уровень персонажа открыл следующий ранг у учителя")
assert(shown(9) == false, "до визита к учителю про Сковывание нежити ничего не известно")
handler(f, "TRAINER_SHOW"); for _, t in ipairs(timers) do t() end
assert(shown(9) == "1/2" and orange(9), "ранг из окна учителя")
services[1][2] = "used"; book[#book + 1] = 9485; spells[9485] = {"Сковывание нежити", "Уровень 2"}; byName["Сковывание нежити"] = 9485
handler(f, "TRAINER_UPDATE"); for _, t in ipairs(timers) do t() end
assert(shown(9) == "1/2" and not orange(9), "после покупки сияние красное: выучен старший ранг")
services[1] = {"Сковывание нежити", "available", nil, 60, "Уровень 3"}; spells[10955] = {"Сковывание нежити", "Уровень 3"}
RankWatchNext.PRIEST[9485] = {{10955, 60}}; actions[9] = {"spell", 9485}
playerLevel = 59; handler(f, "TRAINER_UPDATE"); for _, t in ipairs(timers) do t() end
assert(shown(9) == false, "ранг 3 ещё не по уровню")
playerLevel = 60; handler(f, "PLAYER_LEVEL_UP"); for _, t in ipairs(timers) do t() end
assert(shown(9) == "2/3" and orange(9), "ранг 3 по таблице на 60 уровне")
assert(shown(5) == false, "требование с другим именем не считается рангом")
SlashCmdList.RANKWATCH("toggle"); assert(shown(3) == false, "выключение")
SlashCmdList.RANKWATCH("toggle"); SlashCmdList.RANKWATCH(""); SlashCmdList.RANKWATCH("debug")
-- окно настроек
assert(created.panel and created.category and #created == 5, "панель настроек с пятью галочками зарегистрирована")
created.panel.scripts.OnShow()
for _, check in ipairs(created) do assert(check.checked == true, "галочки отражают настройки") end
SlashCmdList.RANKWATCH("config"); assert(created.opened == 7, "/rw config открывает настройки")
local function glow(i) return _G["ActionButton" .. i].RankWatchMark.border.shown end
assert(glow(9) and glow(3), "сияние включено по умолчанию")
created[3].checked = false; created[3].scripts.OnClick(created[3])  -- сияние «у учителя»
assert(not glow(9) and shown(9) == false and _G.ActionButton9.RankWatchMark.text.shown, "сияние учителя выключено, подпись осталась")
assert(glow(3), "красное сияние не затронуто")
created[4].checked = false; created[4].scripts.OnClick(created[4])  -- подпись
assert(not _G.ActionButton9.RankWatchMark.text.shown and glow(3) and not _G.ActionButton3.RankWatchMark.text.shown, "подписи выключены")
created[2].checked = false; created[2].scripts.OnClick(created[2])  -- красное сияние
assert(not glow(3), "красное сияние выключено")
print("OK")
