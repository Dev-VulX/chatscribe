-- Chat Scribe: guild chat from before you logged in.
--
-- The game keeps guild chat on its server and will hand the older messages over, but it gives add-ons the
-- words as a code (like "|Kw84|k"). The game draws the real words on screen, an add-on can't read or save
-- them. So this shows the history one page at a time and takes a screenshot of each page.
--
-- The "Save guild history" button sits on top of the Guild window (also Escape > Options > AddOns > Chat Scribe).
-- Each run carries on from the last page saved, and leaves out what the text log already caught.
--
-- "Save officer chat" does the same for officer chat. The game never writes officer chat's words to the text log,
-- so nothing is left out there, and it keeps its own bookmark.

local ADDON = ...
local PAGE = 100          -- messages per request, the same as Blizzard's own guild window
local ANSWER_WAIT = 10    -- seconds to wait for the server before asking again
local MAX_TRIES = 3
local SHOT_GAP = 1.6      -- screenshots are named by the second, so two in one second would overwrite each other
local MARGIN = 15         -- seconds of slack around a logged stretch
local MAX_ROWS = 60
local KEEPS = 8 * 86400   -- the server keeps nine days; past its limit it goes quiet instead of saying "that's all"
local REMIND_AFTER = 5 * 86400   -- the server only seems to keep about nine days, so remind well before that

local H = {}
_G.ChatScribeHistory = H

local function Log(msg)
  local R = _G.DevVulxErrors
  if R and R.Note then pcall(R.Note, ADDON, "[history] " .. msg) end
end

local function Say(msg)
  Log(msg)
  if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffd4af37Chat Scribe:|r " .. msg) end
end

local function Caught(err)
  local R = _G.DevVulxErrors
  if R and R.Caught then pcall(R.Caught, ADDON, err) end
end

local function Secret(v) return issecretvalue and issecretvalue(v) or false end
local function Locked()
  return C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() or false
end
local function Day(epoch) return date("%b %d, %Y", math.floor(epoch / 1e6)) end
local function Older(a, b) if a.e ~= b.e then return a.e < b.e end return a.p < b.p end

-- What can be saved. `key` goes on the end of the guild's id in the saved file (guild chat has always had none).
local KINDS = {
  guild = { word = "guild", title = "Guild chat history", stream = "Guild", number = 1, key = "" },
  officer = { word = "officer", title = "Officer chat history", stream = "Officer", number = 2, key = ":officer" },
}

-- A chat stream: club id, stream id.
local function GuildStream(kind)
  kind = kind or KINDS.guild
  if not (C_Club and C_Club.GetGuildClubId and IsInGuild and IsInGuild()) then return nil end
  local club = C_Club.GetGuildClubId()
  if not club then return nil end
  local want = Enum and Enum.ClubStreamType and Enum.ClubStreamType[kind.stream] or kind.number
  for _, s in ipairs(C_Club.GetStreams(club) or {}) do
    if s.streamType == want then return club, s.streamId end
  end
end

---------------------------------------------------------------------------
-- Which stretches of time the text log already covers, per guild
---------------------------------------------------------------------------
local stretch   -- { from =, to = } for right now
local function Saved(club)
  ChatScribeDB.history = ChatScribeDB.history or {}
  local key = tostring(club)
  local g = ChatScribeDB.history[key]
  if not g then g = { stretches = {} }; ChatScribeDB.history[key] = g end
  return g
end

local function EndStretch(at)
  if stretch and stretch.club and at > stretch.from then
    local list = Saved(stretch.club).stretches
    list[#list + 1] = { from = stretch.from, to = at }
  end
  stretch = nil
end

function H.StartStretch(at)
  if not (C_Club and C_Club.GetGuildClubId and IsInGuild and IsInGuild()) then return end
  local ok, club = pcall(C_Club.GetGuildClubId)
  if ok and club then stretch = { club = club, from = at } end
end

-- The game hid a guild message from the text log, so this moment is not covered after all.
function H.MissedOne()
  if not stretch then return end
  local now = time()
  EndStretch(now)
  H.StartStretch(now)
end

local function InLog(club, epoch)
  local t = epoch / 1e6
  local function Inside(s, to) return t > s.from + MARGIN and t < to - MARGIN end
  for _, s in ipairs(Saved(club).stretches) do if Inside(s, s.to) then return true end end
  return stretch and stretch.club == club and Inside(stretch, time()) or false
end

---------------------------------------------------------------------------
-- The page window
---------------------------------------------------------------------------
local win, run
local notice, snoozed   -- the reminder pop-up, and whether it was put off this session

local function BuildWindow()
  if win then return win end
  -- Covers the whole screen, so nothing else ends up in the pictures.
  win = CreateFrame("Frame", "DevVulxScribeHistory", UIParent)
  win:SetAllPoints(UIParent)
  win:SetFrameStrata("FULLSCREEN_DIALOG")
  win:EnableMouse(true)
  win:Hide()
  local bg = win:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(); bg:SetColorTexture(0.055, 0.060, 0.170, 1)
  win.title = win:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  win.title:SetPoint("TOPLEFT", 40, -24)
  win.info = win:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  win.info:SetPoint("TOPLEFT", win.title, "BOTTOMLEFT", 0, -6)
  local stop = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
  stop:SetSize(110, 24); stop:SetPoint("TOPRIGHT", -40, -24); stop:SetText("Stop")
  stop:SetScript("OnClick", function() H.Finish("Stopped. The next run carries on from the last page saved.") end)
  if UISpecialFrames then tinsert(UISpecialFrames, "DevVulxScribeHistory") end   -- Escape stops it
  win.rows = {}
  for i = 1, MAX_ROWS do
    local r = win:CreateFontString(nil, "OVERLAY")
    r:SetFont(STANDARD_TEXT_FONT, 15, "")
    r:SetTextColor(1, 1, 1)
    r:SetJustifyH("LEFT"); r:SetWordWrap(true)
    if i == 1 then r:SetPoint("TOPLEFT", 40, -78) else r:SetPoint("TOPLEFT", win.rows[i - 1], "BOTTOMLEFT", 0, -3) end
    win.rows[i] = r
  end
  win:SetScript("OnHide", function() if run then H.Finish("Stopped. The next run carries on from the last page saved.") end end)
  return win
end

-- Fills a page starting at message `first`; returns the last message that fit.
local function FillPage(list, first)
  local room = UIParent:GetHeight() - 78 - 30
  local width = UIParent:GetWidth() - 80
  local used, last = 0, first - 1
  for _, r in ipairs(win.rows) do r:SetText("") end
  for i, r in ipairs(win.rows) do
    local m = list[first + i - 1]
    if not m then break end
    r:SetWidth(width)
    r:SetText("|cff9fb0ff" .. date("%Y-%m-%d %H:%M:%S", math.floor(m.e / 1e6)) .. "|r |cffffd15c" .. m.name .. ":|r " .. m.text)
    local h = r:GetStringHeight()
    if Secret(h) or type(h) ~= "number" or h <= 0 then h = 54 end   -- can't measure: leave room for three lines
    if used + h > room and i > 1 then r:SetText(""); break end
    used = used + h + 3
    last = first + i - 1
  end
  return last
end

---------------------------------------------------------------------------
-- A run: ask for older and older messages, then photograph them oldest first
---------------------------------------------------------------------------
local function Guard(fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then
      Caught(err)
      H.Finish("Something went wrong. It's saved in the add-on errors list.")
    end
  end
end

-- Runs fn later, but only if the same run is still going.
local function Later(seconds, fn)
  local mine, guarded = run, Guard(fn)
  C_Timer.After(seconds, function() if run and run == mine then guarded() end end)
end

-- done: the run got everything, so whatever is lined up behind it can start.
function H.Finish(msg, done)
  local r = run
  if not r then return end
  run = nil
  if r.quality and SetCVar then pcall(SetCVar, "screenshotQuality", r.quality) end
  if win then win:Hide() end
  if msg then Say(msg) end
  if done and r.after then
    local nextOne = r.after
    C_Timer.After(1.5, function() local ok, err = pcall(H.Start, nextOne); if not ok then Caught(err) end end)
  end
end

local Collect, Ask, Shoot

local function Blocked()
  if Locked() then
    H.Finish("The game hides chat from add-ons right now (dungeon, raid, battleground or fight). Try again after.")
    return true
  end
end

local function StartPictures()
  table.sort(run.list, Older)
  local n = #run.list
  Log(("have %d new messages, %d already in the text log, %d scrambled, %d readable, reached the start: %s")
    :format(n, run.logged, run.coded, run.plain, tostring(run.reachedStart)))
  if n == 0 then
    if run.trouble then return H.Finish("The server didn't send the " .. run.kind.word .. " chat history. Try again in a minute.") end
    Saved(run.save).ran = time()
    return H.Finish("Nothing new in " .. run.kind.word .. " chat to save. You already have it all.", true)
  end
  if run.trouble and run.mark then
    -- Pictures of only the newest part would move the bookmark past messages we never got.
    return H.Finish("The server stopped answering partway. Nothing was skipped; try again in a minute.")
  end
  run.quality = GetCVar and GetCVar("screenshotQuality") or nil
  if SetCVar then pcall(SetCVar, "screenshotQuality", "10") end
  run.at, run.page = 1, 0
  Later(0.5, Shoot)
end

-- Take everything downloaded before run.oldest, then ask for what comes before that.
function Collect()
  if Blocked() then return end
  local list = C_Club.GetMessagesBefore(run.club, run.stream, run.oldest, PAGE) or {}
  local before = run.oldest
  local reachedMark
  for i = #list, 1, -1 do
    local m = list[i]
    local id = m.messageId
    if Secret(id) or Secret(id.epoch) or Secret(m.content) then
      return H.Finish("The game is hiding chat from add-ons right now. Try again in a minute.")
    end
    local key = ("%.0f:%.0f"):format(id.epoch, id.position)
    if not run.seen[key] then
      run.seen[key] = true
      if run.mark and id.epoch <= run.mark then reachedMark = true; break end
      if not m.destroyed then
        if m.content:find("|K", 1, true) then run.coded = run.coded + 1 else run.plain = run.plain + 1 end
        if run.kind == KINDS.guild and InLog(run.club, id.epoch) then
          run.logged = run.logged + 1
        else
          local name = m.author and m.author.name
          if Secret(name) or type(name) ~= "string" then name = "(unknown)" end
          run.list[#run.list + 1] = { e = id.epoch, p = id.position, name = name, text = m.content }
        end
      end
    end
  end
  if #list > 0 then run.oldest = list[1].messageId end
  win.info:SetText(("Getting older messages: %d so far, back to %s"):format(#run.list, Day(run.oldest.epoch)))
  if reachedMark then return StartPictures() end
  if C_Club.IsBeginningOfStream(run.club, run.stream, run.oldest) then
    run.reachedStart = true
    return StartPictures()
  end
  local moved = run.oldest.epoch ~= before.epoch or run.oldest.position ~= before.position
  if moved then
    run.tries, run.empty = 0, 0
  elseif run.answered then
    -- The server answered but had nothing older: that's as far back as it keeps chat.
    run.empty = (run.empty or 0) + 1
    if run.empty >= 2 then
      Log("the server has nothing older")
      run.reachedStart = true
      return StartPictures()
    end
  end
  run.answered = false
  Ask()
end

function Ask()
  if Blocked() then return end
  if run.tries >= MAX_TRIES then
    if time() - run.oldest.epoch / 1e6 >= KEEPS then
      Log("reached the server's limit, back to " .. Day(run.oldest.epoch))
      run.reachedStart = true
    else
      Log("the server stopped sending older messages")
      run.trouble = true
    end
    return StartPictures()
  end
  run.tries = run.tries + 1
  run.waiting = (run.waiting or 0) + 1
  local ticket = run.waiting
  local have = C_Club.RequestMoreMessagesBefore(run.club, run.stream, run.oldest, PAGE)
  Later(have and 0.1 or ANSWER_WAIT, function()
    if run.waiting ~= ticket then return end   -- already answered
    run.waiting = ticket + 1
    run.answered = have
    Collect()
  end)
end

-- The newest message the game has downloaded, or nil when it has none yet.
local function Newest()
  local ranges = C_Club.GetMessageRanges(run.club, run.stream)
  local r = ranges and ranges[#ranges]
  if not r or Secret(r.newestMessageId) or Secret(r.newestMessageId.epoch) then return nil end
  local new, old = r.newestMessageId, r.oldestMessageId
  if new.epoch < old.epoch or (new.epoch == old.epoch and new.position < old.position) then return nil end
  return new
end

local function Begin()
  if Blocked() then return end
  local id = Newest()
  if id then
    run.oldest, run.tries = id, 0
    return Collect()
  end
  run.starts = (run.starts or 0) + 1
  if run.starts > MAX_TRIES * 2 then
    return H.Finish("The server didn't send the " .. run.kind.word .. " chat history. Try again in a minute.")
  end
  C_Club.RequestMoreMessagesBefore(run.club, run.stream, nil)
  Later(2.5, function() if not run.oldest then Begin() end end)
end

function Shoot()
  if run.at > #run.list then
    if not run.trouble then Saved(run.save).ran = time() end   -- a finished run; the reminder counts from here
    local from, to = Day(run.list[1].e), Day(run.list[#run.list].e)
    return H.Finish(("Done. %d %s messages in %d pictures, %s to %s. They're in your Screenshots folder.")
      :format(#run.list, run.kind.word, run.page, from, to)
      .. (run.trouble and " The server stopped answering there, so there may be older ones. Run it again later to try for them." or ""), not run.trouble)
  end
  run.page = run.page + 1
  run.upTo = FillPage(run.list, run.at)
  win.title:SetText(run.kind.title .. ", page " .. run.page)
  win.info:SetText(("Messages %d to %d of %d"):format(run.at, run.upTo, #run.list))
  -- One moment for the page to be drawn, then the picture. The answer comes as an event.
  Later(0.4, function()
    run.shooting = (run.shooting or 0) + 1
    local ticket = run.shooting
    run.shotPending = true
    Screenshot()
    Later(8, function()
      if run.shotPending and run.shooting == ticket then H.Finish("The game didn't take the screenshot. Try again.") end
    end)
  end)
end

local function ShotTaken()
  if not (run and run.shotPending) then return end
  run.shotPending = false
  -- Bookmark as text: the game saves very large numbers with fewer digits.
  -- Not set when the server went quiet partway, so the next run tries for the missing older part again.
  if not run.trouble then Saved(run.save).mark = ("%.0f"):format(run.list[run.upTo].e) end
  run.at = run.upTo + 1
  Later(SHOT_GAP, Shoot)
end

-- what: "guild" or "officer". after: which one to save next, if any.
function H.Start(what, after)
  if run then return end
  local kind = KINDS[what or "guild"]
  if Locked() then return Say("The game hides chat from add-ons right now (dungeon, raid, battleground or fight). Try again after.") end
  if InCombatLockdown and InCombatLockdown() then return Say("Finish the fight first, then try again.") end
  local ok, club, stream = pcall(GuildStream, kind)
  if not ok then Caught(club) end
  if not ok or not stream then 
    return Say(kind == KINDS.officer and "Can't find officer chat. Either your rank can't see it, or the game needs a few more seconds."
      or "Can't find your guild's chat yet. Give it a few seconds and try again.")
  end
  local save = tostring(club) .. kind.key
  run = { club = club, stream = stream, kind = kind, save = save, after = after, list = {}, seen = {}, tries = 0, logged = 0, coded = 0, plain = 0,
          mark = tonumber(Saved(save).mark or "") }
  Log("started, " .. kind.word .. " chat" .. (run.mark and (", carrying on from " .. Day(run.mark)) or ", first time"))
  Guard(function()
    BuildWindow()
    if notice then notice:Hide() end
    if CommunitiesFrame and CommunitiesFrame:IsShown() and HideUIPanel then HideUIPanel(CommunitiesFrame) end
    for _, r in ipairs(win.rows) do r:SetText("") end
    win.title:SetText(kind.title)
    win.info:SetText("Asking the server...")
    win:Show()
    Log("watching " .. kind.word .. " chat: " .. tostring(C_Club.FocusStream(club, stream)))
    Later(0.5, Begin)
  end)()
end

---------------------------------------------------------------------------
-- The reminder: a small pop-up in game when it's been a while since the last finished run
---------------------------------------------------------------------------
-- Days since the last finished run (0 or more), or nil when it has never been run.
local function DaysSince(club)
  local g = Saved(club)
  -- Runs from before the reminder existed only left a bookmark: the time of the last message saved.
  local at = g.ran or (tonumber(g.mark or "") and tonumber(g.mark) / 1e6)
  return at and math.max(0, (time() - at) / 86400) or nil
end

local function ShowNotice(days)
  if not notice then
    local n = CreateFrame("Frame", "DevVulxScribeReminder", UIParent, "BackdropTemplate")
    n:SetSize(380, 112)
    n:SetPoint("TOP", UIParent, "TOP", 0, -140)
    n:SetFrameStrata("DIALOG"); n:SetClampedToScreen(true)
    n:EnableMouse(true); n:SetMovable(true); n:RegisterForDrag("LeftButton")
    n:SetScript("OnDragStart", n.StartMoving); n:SetScript("OnDragStop", n.StopMovingOrSizing)
    local bg = n:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(0.055, 0.060, 0.170, 0.96)
    n.title = n:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    n.title:SetPoint("TOPLEFT", 16, -14); n.title:SetText("Time to save guild chat")
    n.text = n:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    n.text:SetPoint("TOPLEFT", n.title, "BOTTOMLEFT", 0, -8); n.text:SetPoint("RIGHT", -16, 0); n.text:SetJustifyH("LEFT")
    local go = CreateFrame("Button", nil, n, "UIPanelButtonTemplate")
    go:SetSize(110, 24); go:SetPoint("BOTTOMRIGHT", -114, 12); go:SetText("Save now")
    go:SetScript("OnClick", function()
      n:Hide()
      local ok, _, officers = pcall(GuildStream, KINDS.officer)
      H.Start("guild", ok and officers and "officer" or nil)
    end)
    local later = CreateFrame("Button", nil, n, "UIPanelButtonTemplate")
    later:SetSize(90, 24); later:SetPoint("BOTTOMRIGHT", -16, 12); later:SetText("Later")
    later:SetScript("OnClick", function() snoozed = true; n:Hide(); Log("reminder put off until next login") end)
    n.go, n.later = go, later
    notice = n
  end
  notice.text:SetText(days and ("It's been " .. math.floor(days) .. " days. It covers your screen for a minute or two.")
    or "Older guild chat hasn't been saved yet. It covers your screen for a minute or two.")
  notice:Show()
  Log("reminder shown, " .. (days and ("%.1f days since the last run"):format(days) or "never run"))
end

function H.CheckReminder()
  if snoozed or run or (notice and notice:IsShown()) then return end
  if Locked() or (InCombatLockdown and InCombatLockdown()) then return end   -- not in a fight or a dungeon; it checks again
  local club, stream = GuildStream()
  if not stream then return end
  local days = DaysSince(club)
  if not days or days * 86400 >= REMIND_AFTER then ShowNotice(days) end
end

local function KeepChecking()
  local ok, err = pcall(H.CheckReminder)
  if not ok then Caught(err); return end   -- written down once, not every five minutes
  if not snoozed then C_Timer.After(300, KeepChecking) end
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------
local function GuildWindowButton()
  if H.button or not CommunitiesFrame then return end
  local b = CreateFrame("Button", nil, CommunitiesFrame, "UIPanelButtonTemplate")
  b:SetSize(160, 24)
  b:SetPoint("BOTTOMRIGHT", CommunitiesFrame, "TOPRIGHT", -4, 3)
  b:SetText("Save guild history")
  b:SetScript("OnClick", function() H.Start("guild") end)
  local o = CreateFrame("Button", nil, CommunitiesFrame, "UIPanelButtonTemplate")
  o:SetSize(160, 24)
  o:SetPoint("RIGHT", b, "LEFT", -6, 0)
  o:SetText("Save officer chat")
  o:SetScript("OnClick", function() H.Start("officer") end)
  -- Only there for people who can see officer chat.
  local function Check() local ok, _, stream = pcall(GuildStream, KINDS.officer); o:SetShown(ok and stream and true or false) end
  Check()
  CommunitiesFrame:HookScript("OnShow", Check)
  local K = _G.DevVulxSkin
  if K and K.Button then pcall(K.Button, b); pcall(K.Button, o) end
  H.button, H.officerButton = b, o
  Log("button added to the guild window")
end

local function OptionsPage()
  if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
  local p = CreateFrame("Frame")
  local title = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 16, -16); title:SetText("Chat Scribe")
  local txt = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  txt:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10); txt:SetWidth(560); txt:SetJustifyH("LEFT")
  txt:SetText("Gets older guild chat or officer chat and takes a screenshot of every page. The pictures go in your "
    .. "Screenshots folder. The screen is covered while it works, so do it somewhere safe.")
  local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  b:SetSize(180, 26); b:SetPoint("TOPLEFT", txt, "BOTTOMLEFT", 0, -16); b:SetText("Save guild history")
  b:SetScript("OnClick", function()
    if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
    H.Start("guild")
  end)
  local o = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  o:SetSize(180, 26); o:SetPoint("LEFT", b, "RIGHT", 10, 0); o:SetText("Save officer chat")
  o:SetScript("OnClick", function()
    if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
    H.Start("officer")
  end)
  local d = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  d:SetSize(180, 26); d:SetPoint("LEFT", o, "RIGHT", 10, 0); d:SetText("Debug report")
  d:SetScript("OnClick", function()
    if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
    if _G.ChatScribeDebug then _G.ChatScribeDebug.Show() end
  end)
  Settings.RegisterAddOnCategory((Settings.RegisterCanvasLayoutCategory(p, "Chat Scribe")))
end

local f = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_LOGOUT", "ADDON_LOADED", "PLAYER_REGEN_DISABLED",
  "CLUB_MESSAGE_HISTORY_RECEIVED", "SCREENSHOT_SUCCEEDED", "SCREENSHOT_FAILED" }) do pcall(f.RegisterEvent, f, e) end
f:SetScript("OnEvent", Guard(function(_, event, a, b)
  if event == "PLAYER_LOGIN" then
    ChatScribeDB = ChatScribeDB or {}
    -- 1.3.0 and 1.4.0 didn't record a run that ended at the server's limit. This puts back the bookmark for the one
    -- run that hit it (Dec 24, 2026), so those pictures aren't all taken again. Matches that one saved file only.
    for _, g in pairs(ChatScribeDB.history or {}) do
      local first = g.stretches and g.stretches[1]
      if not g.mark and not g.ran and first and first.from == 1798134143 then
        g.mark, g.ran = "1798134333999999", 1798134881
        Log("put back the bookmark from the Dec 24 run")
      end
    end
    local at = time()
    local function Try(left)
      if stretch then return end
      H.StartStretch(at)
      if not stretch and left > 0 then C_Timer.After(5, function() Try(left - 1) end) end
    end
    Try(6)
    C_Timer.After(20, KeepChecking)
    GuildWindowButton()
    local ok, err = pcall(OptionsPage)
    if not ok then Caught(err) end
  elseif event == "PLAYER_LOGOUT" then
    if run and run.quality and SetCVar then pcall(SetCVar, "screenshotQuality", run.quality) end
    EndStretch(time())
  elseif event == "ADDON_LOADED" then
    if a == "Blizzard_Communities" then GuildWindowButton() end
  elseif event == "PLAYER_REGEN_DISABLED" then
    if run then H.Finish("You got into a fight, so it stopped. The next run carries on from the last page saved.") end
  elseif event == "CLUB_MESSAGE_HISTORY_RECEIVED" then
    if run and run.oldest and not run.at and a == run.club and b == run.stream then
      if run.due then return end   -- several answers at once are handled together
      run.due = true
      run.waiting = (run.waiting or 0) + 1
      Later(0.2, function() run.due = false; run.answered = true; if not run.at then Collect() end end)
    elseif run and not run.oldest and a == run.club and b == run.stream then
      Later(0.1, function() if not run.oldest then Begin() end end)
    end
  elseif event == "SCREENSHOT_SUCCEEDED" then
    ShotTaken()
  elseif event == "SCREENSHOT_FAILED" then
    if run and run.shotPending then H.Finish("The game couldn't save the screenshot. Check the disk has room, then try again.") end
  end
end))
