-- Chat Scribe: the debug report. Escape > Options > AddOns > Chat Scribe > Debug report.
-- Says whether it's really saving chat: is the game's log on, when the last line was saved, how many of each kind, how often the game
-- hid a message, and the add-on's own errors. It never shows what anybody said, so it's fine to send to someone.
local ADDON = ...
local Dbg = {}
_G.ChatScribeDebug = Dbg

local function Try(fn, ...) local ok, v = pcall(fn, ...); if ok then return v end return "couldn't read: " .. tostring(v) end
local function Version()
  local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  return get and Try(get, ADDON, "Version") or "?"
end

function Dbg.Report()
  local out = {}
  local function add(s) out[#out + 1] = s end
  local db = ChatScribeDB or {}
  local lines = db.lines or {}
  add("Chat Scribe " .. tostring(Version()) .. "  |  game " .. tostring(GetBuildInfo and (GetBuildInfo()) or "?") .. "  |  " .. date("%Y-%m-%d %H:%M:%S"))
  add("Saved data: " .. (ChatScribeDB and "loaded" or "MISSING"))
  local on = LoggingChat and Try(LoggingChat)
  add("The game's own chat log: " .. (on == true and "on" or on == nil and "the game won't say" or on == false and "OFF" or tostring(on)))
  add("Backup copy: " .. #lines .. " lines, and " .. #(db.archive or {}) .. " packed blocks of 1000 before those")
  add("Last line saved: " .. (type(lines[#lines]) == "string" and lines[#lines]:sub(1, 19) or "none yet"))
  local kinds, order, hidden, names = {}, {}, 0, 0
  for _, l in ipairs(lines) do
    local k = type(l) == "string" and l:match("^%S+ %S+ %[(.-)%]")
    if k then
      if not kinds[k] then kinds[k] = 0; order[#order + 1] = k end
      kinds[k] = kinds[k] + 1
      if l:find("(message hidden by the game)", 1, true) then hidden = hidden + 1 end
      if l:find("(hidden name)", 1, true) then names = names + 1 end
    end
  end
  table.sort(order, function(a, b) if kinds[a] ~= kinds[b] then return kinds[a] > kinds[b] end return a < b end)
  add("In those " .. #lines .. " lines, by kind:")
  for i, k in ipairs(order) do if i > 25 then add("  and " .. (#order - 25) .. " more kinds") break end add("  " .. k .. ": " .. kinds[k]) end
  add("Hidden by the game: " .. hidden .. " messages, " .. names .. " names")
  add("")
  add("Guild history pictures:")
  local any
  for _, g in pairs(db.history or {}) do
    any = true
    add("  last run " .. (type(g.ran) == "number" and date("%b %d, %Y %H:%M", g.ran) or "never") .. ", " .. (g.mark and "has a bookmark" or "no bookmark") .. ", " .. #(g.stretches or {}) .. " stretches already in the log")
  end
  if not any then add("  none yet") end
  add("")
  add("Errors: " .. #(db.errors or {}))
  for i = math.max(1, #(db.errors or {}) - 14), #(db.errors or {}) do add("  " .. tostring(db.errors[i])) end
  add("")
  add("Settings and saved data live in WTF\\Account\\<account>\\SavedVariables\\ChatScribe.lua")
  return table.concat(out, "\n")
end

-- One line that says if everything's all right.
function Dbg.Check()
  if not ChatScribeDB then return false, "its saved data didn't load" end
  local on = LoggingChat and Try(LoggingChat)
  if #(ChatScribeDB.lines or {}) == 0 and #(ChatScribeDB.archive or {}) == 0 then return false, "nothing has been saved yet" end
  if on == false then return false, "the game's own log is off, so only the backup copy is being kept" end
  return true, "chat is being saved"
end

local win
function Dbg.Show()
  if not win then
    win = CreateFrame("Frame", "ChatScribeDebugFrame", UIParent, "BasicFrameTemplateWithInset")
    win:SetSize(600, 440); win:SetPoint("CENTER"); win:SetFrameStrata("DIALOG"); win:SetToplevel(true); win:SetClampedToScreen(true)
    win:SetMovable(true); win:EnableMouse(true); win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving); win:SetScript("OnDragStop", win.StopMovingOrSizing)
    if UISpecialFrames then tinsert(UISpecialFrames, "ChatScribeDebugFrame") end
    local t = win:CreateFontString(nil, "OVERLAY", "GameFontNormal"); t:SetPoint("TOP", 0, -6); t:SetText("Chat Scribe debug report")
    win.state = win:CreateFontString(nil, "OVERLAY", "GameFontHighlight"); win.state:SetPoint("TOPLEFT", 16, -32)
    local hint = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"); hint:SetPoint("TOPLEFT", 16, -52)
    hint:SetText("It's all selected: press Ctrl+C to copy it. It never includes what anybody said.")
    local sf = CreateFrame("ScrollFrame", nil, win, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 14, -70); sf:SetPoint("BOTTOMRIGHT", -34, 44)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true); eb:SetAutoFocus(false); eb:SetFontObject(ChatFontNormal); eb:SetWidth(540)
    eb:SetScript("OnEscapePressed", function() win:Hide() end)
    sf:SetScrollChild(eb); win.eb = eb
    local b = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    b:SetSize(110, 24); b:SetPoint("BOTTOMRIGHT", -14, 12); b:SetText("Check again"); b:SetScript("OnClick", function() Dbg.Show() end)
    local K = _G.DevVulxSkin
    if K and K.Button then pcall(K.Button, b) end
  end
  local ok, why = Dbg.Check()
  win.state:SetText((ok and "|cff40ff40All good:|r " or "|cffff6060Something's off:|r ") .. why .. ".")
  win:Show()
  win.eb:SetText(Dbg.Report()); win.eb:SetFocus(); win.eb:HighlightText()
end
SLASH_CHATSCRIBE1 = "/chatscribe"
SlashCmdList.CHATSCRIBE = function() Dbg.Show() end
