--[[--
"Wallabag" as a target of KOReader's Export highlights plugin.

One way only: adds highlights to the article they were made in. Never deletes or changes an annotation in Wallabag,
except that a note is filled in if the same highlight is there without one.
]]
local InfoMessage = require("ui/widget/infomessage")
local LuaSettings = require("luasettings")
local DataStorage = require("datastorage")
local Locate = require("wallabaghighlights_locate")
local UIManager = require("ui/uimanager")
local http = require("socket.http")
local logger = require("logger")
local ltn12 = require("ltn12")
local rapidjson = require("rapidjson")
local socket = require("socket")
local socketutil = require("socketutil")
local T = require("ffi/util").template
local _ = require("gettext")

local MAX_QUOTE = 10000 -- characters; Wallabag refuses longer ones

local Target = {
    name = "wallabag",
    is_remote = true,
    settings_file = DataStorage:getSettingsDir() .. "/wallabaghighlights.lua",
}

-- Settings of the built-in Wallabag plugin: the server and login are entered there, once.
function Target:account()
    local s = LuaSettings:open(DataStorage:getSettingsDir() .. "/wallabag.lua"):readSetting("wallabag") or {}
    for _i, key in ipairs({ "server_url", "client_id", "client_secret", "username", "password" }) do
        if type(s[key]) ~= "string" or s[key] == "" then return nil end
    end
    s.server_url = s.server_url:gsub("/+$", "")
    return s
end

function Target:store()
    if not self.data then self.data = LuaSettings:open(self.settings_file) end
    return self.data
end

function Target:isReadyToExport()
    return self:account() ~= nil
end

function Target:isEnabled()
    return self:store():isTrue("enabled") and self:isReadyToExport()
end

function Target:toggleEnabled()
    self:store():flipNilOrFalse("enabled")
    self:store():flush()
end

function Target:getMenuTable()
    return {
        text = _("Wallabag"),
        checked_func = function() return self:isEnabled() end,
        sub_item_table = {
            {
                text = _("Export to Wallabag"),
                checked_func = function() return self:isEnabled() end,
                callback = function()
                    UIManager:flushSettings() -- the Wallabag plugin saves a login that was just entered only then
                    if self:isReadyToExport() then
                        self:toggleEnabled()
                    else
                        UIManager:show(InfoMessage:new{
                            text = _("Enter your server and login in the settings of KOReader's Wallabag plugin first. This plugin uses the same ones."),
                        })
                    end
                end,
            },
            {
                text = _("Forget which highlights were sent"),
                help_text = _("Highlights you deleted in Wallabag are not sent again. After this, they are. Highlights that are still in Wallabag are never sent twice."),
                keep_menu_open = true,
                callback = function()
                    self:store():delSetting("sent")
                    self:store():flush()
                    UIManager:show(InfoMessage:new{ text = _("Done."), timeout = 2 })
                end,
            },
        },
    }
end

--- @return decoded answer, or nil and the HTTP status (nil without a connection)
function Target:request(method, path, body)
    local sink = {}
    local headers = { ["Accept"] = "application/json" }
    local source
    if self.token then headers["Authorization"] = "Bearer " .. self.token end
    if body then
        local json = rapidjson.encode(body)
        headers["Content-Type"] = "application/json"
        headers["Content-Length"] = tostring(#json)
        source = ltn12.source.string(json)
    end
    socketutil:set_timeout(socketutil.LARGE_BLOCK_TIMEOUT, socketutil.LARGE_TOTAL_TIMEOUT)
    local code, answer_headers, status = socket.skip(1, http.request{
        url = self.server .. path, method = method, headers = headers, source = source, sink = ltn12.sink.table(sink),
    })
    socketutil:reset_timeout()
    if answer_headers == nil or type(code) ~= "number" then
        logger.warn("WallabagHighlights: no connection:", status or code)
        return nil
    end
    local ok, answer = pcall(rapidjson.decode, table.concat(sink))
    if code ~= 200 or not ok or type(answer) ~= "table" then
        logger.warn("WallabagHighlights:", method, path, "answered", code)
        return nil, code
    end
    return answer
end

function Target:login()
    local account = self:account()
    if not account then return false end
    self.server, self.token = account.server_url, nil
    local answer = self:request("POST", "/oauth/v2/token", {
        grant_type = "password", client_id = account.client_id, client_secret = account.client_secret,
        username = account.username, password = account.password,
    })
    if not answer or type(answer.access_token) ~= "string" then return false end
    self.token = answer.access_token
    return true
end

--- Article number of a file the built-in plugin downloaded: "[w-id_123] Title.epub"
function Target.articleId(file)
    if type(file) ~= "string" or not file:lower():match("%.epub$") then return nil end
    return file:match("([^/]*)$"):match("^%[w%-id_(%d+)%] ")
end

--- @return the text, shortened if needed, and whether it was
local function cut(s)
    local n = 0
    for at in s:gmatch("()[%z\1-\127\194-\244]") do
        n = n + 1
        if n == MAX_QUOTE and not s:sub(at):match("^[%z\1-\127\194-\244][\128-\191]*$") then return s:sub(1, at - 1), true end
    end
    return s, false
end

local function idString(id)
    return type(id) == "number" and ("%d"):format(id) or tostring(id)
end

local function sameText(row, quote)
    return type(row.quote) == "string" and Locate.squeeze((row.quote:gsub("…$", ""))) == Locate.squeeze((quote:gsub("…$", "")))
end

local function samePlace(row, range)
    local r = type(row.ranges) == "table" and row.ranges[1]
    if not range or type(r) ~= "table" then return not range and type(r) ~= "table" end
    return r.start == range.start and tonumber(r.startOffset) == range.startOffset
end

--- Sends one article's highlights. Returns false if the connection failed.
-- sent: highlight (text and place in the EPUB, or the time it was made) -> number of its annotation in Wallabag
function Target:exportArticle(id, booknotes, sent, count)
    local todo = {}
    for _i, chapter in ipairs(booknotes) do
        for _j, clipping in ipairs(chapter) do
            local text = type(clipping.text) == "string" and Locate.squeeze(clipping.text) or ""
            if text ~= "" then
                local xpointer = type(clipping.pn_xp) == "string" and clipping.pn_xp or nil
                local quote, shortened = cut(clipping.text)
                -- KOReader before 2025.10 does not tell the place. After an update of KOReader, find what was sent without it.
                local byTime = text .. "@time " .. tostring(clipping.time or "")
                local key = xpointer and text .. "@" .. xpointer or byTime
                if not sent[key] then sent[key] = sent[byTime] end
                table.insert(todo, {
                    key = key, quote = quote, shortened = shortened, xpointer = xpointer,
                    note = type(clipping.note) == "string" and clipping.note or "",
                })
            end
        end
    end
    if #todo == 0 then return true end

    local answer, code = self:request("GET", "/api/annotations/" .. id .. ".json")
    if not answer or type(answer.rows) ~= "table" then
        if code == 404 or code == 403 then count.gone = count.gone + 1; return true end
        return false
    end
    local rows, claimed = {}, {}
    for _i, a in ipairs(answer.rows) do rows[idString(a.id)] = a end
    for _i, h in ipairs(todo) do
        -- Wallabag can give the number of a deleted annotation to a new one: the text must match too.
        local n = sent[h.key]
        if n and rows[n] and sameText(rows[n], h.quote) then claimed[n] = true end
    end

    local index
    for _i, h in ipairs(todo) do
        local number, range = sent[h.key], nil
        if not number then
            if not index then
                local entry = self:request("GET", "/api/entries/" .. id .. ".json")
                if not entry then return false end
                index = Locate.index(type(entry.content) == "string" and entry.content or "")
            end
            range = Locate.find(index, h.quote, h.xpointer)
            -- The same text at the same place is the same highlight, for example sent from another device.
            for _j, a in ipairs(answer.rows) do
                local n = idString(a.id)
                if not claimed[n] and sameText(a, h.quote) and samePlace(a, range) then
                    if a.text == h.note then number = n; break end -- the best match
                    number = number or n
                end
            end
            if number then sent[h.key], claimed[number] = number, true end
        end
        if number then
            local a = rows[number] -- nil if it was deleted in Wallabag: then it stays deleted
            if a and sameText(a, h.quote) and h.note ~= "" and (type(a.text) ~= "string" or a.text == "") then
                if not self:request("PUT", "/api/annotations/" .. number .. ".json", { text = h.note }) then return false end
                a.text = h.note
                count.notes = count.notes + 1
            else
                count.known = count.known + 1
            end
        else
            local ranges = {}
            if range then
                ranges[1] = {
                    start = range.start, startOffset = tostring(range.startOffset),
                    ["end"] = range["end"], endOffset = tostring(range.endOffset),
                }
            end
            local created, status = self:request("POST", "/api/annotations/" .. id .. ".json",
                { quote = h.quote .. (h.shortened and "…" or ""), text = h.note, ranges = rapidjson.array(ranges) })
            if created then
                sent[h.key] = idString(created.id)
                count.sent = count.sent + 1
                if not range then count.unplaced = count.unplaced + 1 end
            elseif status and status >= 400 and status < 500 and status ~= 401 then
                count.refused = count.refused + 1
            else
                return false
            end
        end
    end
    return true
end

function Target:export(t)
    UIManager:flushSettings()
    local articles = {}
    for _i, booknotes in ipairs(t) do
        local id = self.articleId(booknotes.file)
        if id then table.insert(articles, { id = id, notes = booknotes }) end
    end
    local count = { sent = 0, known = 0, notes = 0, unplaced = 0, gone = 0, refused = 0 }
    local ok, text = true, nil
    if #articles == 0 then
        text = _("Nothing to send to Wallabag: these highlights are not from articles downloaded by KOReader's Wallabag plugin as EPUB.")
    elseif not self:login() then
        ok, text = false, _("Could not log in to Wallabag. Check the connection, and the server and login in the settings of KOReader's Wallabag plugin.")
    else
        local all = self:store():readSetting("sent", {})
        for _i, article in ipairs(articles) do
            local key = self.server .. " " .. article.id
            all[key] = all[key] or {}
            ok = self:exportArticle(article.id, article.notes, all[key], count)
            if next(all[key]) == nil then all[key] = nil end
            if not ok then break end
        end
        self:store():flush()
        local lines = { T(_("Highlights sent to Wallabag: %1"), count.sent) }
        if count.notes > 0 then table.insert(lines, T(_("Notes added to highlights that were already there: %1"), count.notes)) end
        if count.known > 0 then table.insert(lines, T(_("Sent before: %1"), count.known)) end
        if count.unplaced > 0 then
            table.insert(lines, T(_("%1 of them could not be found in the article, for example because you edited the text. Wallabag has them, but does not mark them on its page."), count.unplaced))
        end
        if count.refused > 0 then table.insert(lines, T(_("Refused by Wallabag: %1"), count.refused)) end
        if count.gone > 0 then table.insert(lines, T(_("Articles that are no longer in Wallabag: %1"), count.gone)) end
        if not ok then table.insert(lines, _("Then the connection failed. Export again to send the rest.")) end
        text = table.concat(lines, "\n")
    end
    self.token = nil
    self.last_message = text
    UIManager:nextTick(function() UIManager:show(InfoMessage:new{ text = text }) end) -- on top of the exporter's own message
    return ok
end

return Target
