-- Chat Scribe: keeps a log of chat, nothing else.
-- 1) Turns on the game's own chat log every login (Logs\WoWChatLog.txt).
-- 2) Keeps its own backup copy in WTF\Account\<account>\SavedVariables\ChatScribe.lua.

-- Nothing is ever deleted. Older lines are packed a thousand at a time into ChatScribeDB.archive, because the
-- game can't load a saved file with too many separate lines in it.
local PACK = 1000

local CHANNELS = {
  CHAT_MSG_GUILD = "Guild",
  CHAT_MSG_OFFICER = "Officer",
  CHAT_MSG_PARTY = "Party",
  CHAT_MSG_PARTY_LEADER = "Party",
  CHAT_MSG_RAID = "Raid",
  CHAT_MSG_RAID_LEADER = "Raid",
  CHAT_MSG_RAID_WARNING = "Raid Warning",
  CHAT_MSG_INSTANCE_CHAT = "Instance",
  CHAT_MSG_INSTANCE_CHAT_LEADER = "Instance",
  CHAT_MSG_WHISPER = "Whisper from",
  CHAT_MSG_WHISPER_INFORM = "Whisper to",
  CHAT_MSG_SAY = "Say",
  CHAT_MSG_YELL = "Yell",
  CHAT_MSG_EMOTE = "Emote",
  CHAT_MSG_CHANNEL = "Channel",
  CHAT_MSG_SYSTEM = "System",
  CHAT_MSG_BN_WHISPER = "Battle.net whisper from",
  CHAT_MSG_BN_WHISPER_INFORM = "Battle.net whisper to",
  CHAT_MSG_TEXT_EMOTE = "Emote",
  CHAT_MSG_AFK = "AFK reply",
  CHAT_MSG_DND = "DND reply",
  CHAT_MSG_GUILD_ACHIEVEMENT = "Guild achievement",
  CHAT_MSG_ACHIEVEMENT = "Achievement",
  CHAT_MSG_MONSTER_SAY = "NPC says",
  CHAT_MSG_MONSTER_YELL = "NPC yells",
  CHAT_MSG_MONSTER_WHISPER = "NPC whispers",
  CHAT_MSG_MONSTER_EMOTE = "NPC emote",
  CHAT_MSG_RAID_BOSS_EMOTE = "Boss emote",
  CHAT_MSG_RAID_BOSS_WHISPER = "Boss whisper",
  CHAT_MSG_LOOT = "Loot",
  CHAT_MSG_MONEY = "Money",
  CHAT_MSG_SKILL = "Skill",
  CHAT_MSG_COMBAT_XP_GAIN = "XP",
  CHAT_MSG_COMBAT_HONOR_GAIN = "Honor",
  CHAT_MSG_COMBAT_FACTION_CHANGE = "Reputation",
}

local f = CreateFrame("Frame")
local lines, errors

local function Note(msg)
  do local R = _G.DevVulxErrors; if R and R.Note then pcall(R.Note, "ChatScribe", msg) end end
  if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffd4af37Chat Scribe:|r " .. msg) end
end

-- Some chat values are "secret" in Forever: add-ons can't read or compare them,
-- and trying to throws an error. This returns the string only when it is safe to use.
local function Plain(v)
  if type(v) ~= "string" then return nil end
  if issecretvalue and issecretvalue(v) then return nil end
  local ok, nonEmpty = pcall(function() return v ~= "" end)
  if not ok or not nonEmpty then return nil end
  return v
end

local function Pack()
  local archive, done = ChatScribeDB.archive, 0
  while #lines - done >= PACK * 2 do
    archive[#archive + 1] = table.concat(lines, "\n", done + 1, done + PACK)
    done = done + PACK
  end
  if done == 0 then return end
  local keep = {}
  for i = done + 1, #lines do keep[#keep + 1] = lines[i] end
  lines = keep
  ChatScribeDB.lines = lines
end

local function Save(event, text, sender, _, _, _, _, _, _, channelName)
  if type(text) ~= "string" then return end
  local label = CHANNELS[event] or event
  local channel = Plain(channelName)
  if event == "CHAT_MSG_CHANNEL" and channel then label = channel end
  local name = Plain(sender)
  local who = name and (name:gsub("%-.*$", "") .. ": ") or ""
  if not name and type(sender) == "string"
    and ((issecretvalue and issecretvalue(sender)) or not pcall(function() return sender == "" end)) then
    who = "(hidden name): "
  end
  local body = Plain(text)
  if not body then
    local ok, empty = pcall(function() return text == "" end)
    if ok and empty then return end
    body = "(message hidden by the game)"
    local H = _G.ChatScribeHistory
    if event == "CHAT_MSG_GUILD" and H then pcall(H.MissedOne) end   -- so the guild history pictures include it
  end
  lines[#lines + 1] = date("%Y-%m-%d %H:%M:%S") .. " [" .. label .. "] " .. who .. body
  if #lines >= PACK * 2 then Pack() end
end

f:SetScript("OnEvent", function(self, event, ...)
  if event == "PLAYER_LOGIN" then
    ChatScribeDB = ChatScribeDB or {}
    ChatScribeDB.lines = ChatScribeDB.lines or {}
    ChatScribeDB.archive = ChatScribeDB.archive or {}
    ChatScribeDB.errors = ChatScribeDB.errors or {}
    lines, errors = ChatScribeDB.lines, ChatScribeDB.errors
    Pack()
    local ok, on = pcall(function()
      if LoggingChat then
        LoggingChat(true)
        return LoggingChat()
      end
    end)
    if ok and on then
      Note("on. Chat goes to WoWChatLog.txt in your Logs folder, with a backup in SavedVariables.")
    else
      errors[#errors + 1] = date("%Y-%m-%d %H:%M:%S") .. " game chat log could not be turned on: " .. tostring(on)
      Note("on (backup copy only; the game's own chat log wouldn't switch on).")
    end
    for e in pairs(CHANNELS) do pcall(self.RegisterEvent, self, e) end
    return
  end
  local ok, err = pcall(Save, event, ...)
  if not ok then
    do local R = _G.DevVulxErrors; if R and R.Caught then pcall(R.Caught, "ChatScribe", err) end end
    if #errors < 50 then errors[#errors + 1] = date("%Y-%m-%d %H:%M:%S") .. " " .. tostring(err) end
  end
end)
f:RegisterEvent("PLAYER_LOGIN")
