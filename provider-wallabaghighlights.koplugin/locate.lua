--[[--
Finds a highlighted text in an article's HTML and describes its place the way Wallabag's web page (annotator.js) needs it:
start/end element as a path like "/div[1]/p[2]", and offsets counted in UTF-16 units over all text inside that element.

Pure Lua, no KOReader dependency. White space is ignored in the comparison, because the e-reader joins lines and paragraphs differently.
]]
local Locate = {}

local VOID = {}
for tag in ("area base br col embed hr img input link meta param source track wbr"):gmatch("%a+") do VOID[tag] = true end
-- Their content is not shown, and is not HTML for a browser.
local RAW = { script = true, style = true, noscript = true, iframe = true }
-- A browser closes these by itself when the next one starts.
local CLOSES = {
    li = { li = true }, dt = { dt = true, dd = true }, dd = { dt = true, dd = true }, option = { option = true },
    tr = { tr = true, td = true, th = true }, td = { td = true, th = true }, th = { td = true, th = true },
}
local BLOCK = {}
for tag in ("address article aside blockquote center details div dl fieldset figcaption figure footer form h1 h2 h3 h4 h5 h6 header hr main menu nav ol p pre section table ul"):gmatch("%w+") do BLOCK[tag] = true end

local ENTITIES = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = "\194\160", shy = "\194\173",
    ndash = "–", mdash = "—", hellip = "…", lsquo = "‘", rsquo = "’", ldquo = "“", rdquo = "”", laquo = "«", raquo = "»" }

local function utf8char(n)
    if n < 0x80 then return string.char(n) end
    if n < 0x800 then return string.char(0xC0 + math.floor(n / 0x40), 0x80 + n % 0x40) end
    if n < 0x10000 then return string.char(0xE0 + math.floor(n / 0x1000), 0x80 + math.floor(n / 0x40) % 0x40, 0x80 + n % 0x40) end
    return string.char(0xF0 + math.floor(n / 0x40000), 0x80 + math.floor(n / 0x1000) % 0x40, 0x80 + math.floor(n / 0x40) % 0x40, 0x80 + n % 0x40)
end

local function decode(s)
    if not s:find("&", 1, true) then return s end
    return (s:gsub("&(#?[xX]?%w+);", function(name)
        local n = name:match("^#(%d+)$")
        n = n and tonumber(n) or tonumber(name:match("^#[xX](%x+)$") or "", 16)
        if n then return n > 0 and n < 0x110000 and utf8char(n) or nil end
        return ENTITIES[name]
    end))
end

-- White space and invisible characters: left out of the comparison.
local IGNORED = {
    [" "] = true, ["\t"] = true, ["\n"] = true, ["\r"] = true, ["\f"] = true, ["\v"] = true,
    ["\194\160"] = true, ["\194\173"] = true, ["\227\128\128"] = true, ["\239\187\191"] = true,
}
for i = 0x80, 0x8F do IGNORED["\226\128" .. string.char(i)] = true end -- U+2000–U+200F
IGNORED["\226\128\168"], IGNORED["\226\128\169"], IGNORED["\226\128\175"], IGNORED["\226\129\160"] = true, true, true, true
local UTF8 = "[%z\1-\127\194-\244][\128-\191]*"

--- Text without white space and invisible characters.
function Locate.squeeze(s)
    return (s:gsub(UTF8, function(c) if IGNORED[c] then return "" end end))
end

--- Reads the HTML once. Returns an index that find() can use for any number of highlights.
function Locate.index(html)
    local root = { counts = {}, len = 0, path = "" }
    local stack, node = { root }, root
    local parts, from, size = {}, {}, 0 -- squeezed text; for each text run: where it starts in it

    local function open(tag)
        node.counts[tag] = (node.counts[tag] or 0) + 1
        return { tag = tag, counts = {}, len = 0, parent = node, path = ("%s/%s[%d]"):format(node.path, tag, node.counts[tag]) }
    end
    local function push(tag) node = open(tag); stack[#stack + 1] = node end
    local function pop() stack[#stack] = nil; node = stack[#stack] end
    local function closeTo(i) while #stack >= i and #stack > 1 do pop() end end

    local function text(raw)
        local s = decode(raw)
        if s == "" then return end
        node.texts = (node.texts or 0) + 1
        local units, run, map = 0, {}, {}
        local base = {}
        local n = node
        while n do base[n] = n.len; n = n.parent end
        for c in s:gmatch(UTF8) do
            if not IGNORED[c] then
                run[#run + 1] = c
                map[#map + 1] = units
            end
            units = units + (#c == 4 and 2 or 1)
        end
        n = node
        while n do n.len = n.len + units; n = n.parent end
        if #run > 0 then
            local joined = table.concat(run)
            parts[#parts + 1] = joined
            from[#from + 1] = { at = size + 1, node = node, bases = base, map = map, text = joined, nth = node.texts }
            size = size + #joined
        end
    end

    local pos, lower = 1, nil
    while true do
        local lt = html:find("<", pos, true)
        if not lt then text(html:sub(pos)); break end
        if lt > pos then text(html:sub(pos, lt - 1)) end
        if html:sub(lt, lt + 3) == "<!--" then
            local _, e = html:find("-->", lt + 4, true)
            if not e then break end
            pos = e + 1
        else
            local closing, tag = html:match("^<(/?)(%a[%w:-]*)", lt)
            if not tag then
                if html:find("^<[!?/]", lt) then
                    pos = (html:find(">", lt, true) or #html) + 1
                else -- a lone "<" is text
                    text("<"); pos = lt + 1
                end
            else
                tag = tag:lower()
                -- the end of the tag, skipping quoted attribute values
                local p = lt + 1 + #closing + #tag
                while true do
                    local q = html:find("[\"'>]", p)
                    if not q then p = #html; break end
                    local c = html:sub(q, q)
                    if c == ">" then p = q; break end
                    p = (html:find(c, q + 1, true) or #html) + 1
                end
                pos = p + 1
                if closing == "/" then
                    local found
                    for i = #stack, 2, -1 do
                        if stack[i].tag == tag then closeTo(i); found = true; break end
                    end
                    if tag == "p" and not found then open("p") end -- browsers add an empty one
                elseif VOID[tag] then
                    open(tag)
                elseif RAW[tag] then
                    push(tag)
                    lower = lower or html:lower()
                    local s, e = lower:find("</" .. tag .. "%s*>", pos)
                    -- its text counts for the offsets of the elements around it, but is not searched
                    local units = 0
                    for c in html:sub(pos, (s or #html + 1) - 1):gmatch(UTF8) do units = units + (#c == 4 and 2 or 1) end
                    local n = node
                    while n do n.len = n.len + units; n = n.parent end
                    pop()
                    pos = (e or #html) + 1
                else
                    if CLOSES[tag] then
                        for i = #stack, 2, -1 do
                            local t = stack[i].tag
                            if CLOSES[tag][t] then closeTo(i); if tag ~= "tr" or t == "tr" then break end
                            elseif t == "ul" or t == "ol" or t == "dl" or t == "table" or t == "tbody" or t == "thead" or t == "tfoot" or (t == "tr" and tag ~= "tr") then break end
                        end
                    elseif BLOCK[tag] and node.tag == "p" then
                        pop()
                    end
                    if tag == "tr" and node.tag == "table" then push("tbody") end -- browsers add it
                    push(tag)
                    if tag == "pre" then pos = html:match("^\r?\n()", pos) or pos end -- browsers drop this line break
                end
            end
        end
    end
    return { text = table.concat(parts), runs = from }
end

-- The run and the character number in it for a byte position in the squeezed text.
local function runAt(index, at)
    local lo, hi = 1, #index.runs
    while lo < hi do
        local mid = math.ceil((lo + hi) / 2)
        if index.runs[mid].at <= at then lo = mid else hi = mid - 1 end
    end
    local run = index.runs[lo]
    local n = 1
    for i = 1, at - run.at do
        local b = run.text:byte(i + 1)
        if b < 128 or b >= 192 then n = n + 1 end
    end
    return run, n
end

local function steps(path)
    local t = {}
    for tag, n in path:gmatch("/([%a][%w]*)%[?(%d*)%]?") do t[#t + 1] = tag .. (n == "" and "1" or n) end
    return t
end

-- How far the start is from where the e-reader says it is: other text nodes of the same element count more than characters.
local function distance(run, n, xpointer)
    local nth = tonumber(xpointer:match("/text%(%)%[(%d+)%]")) or 1
    local offset = tonumber(xpointer:match("%.(%d+)$")) or 0
    return math.abs(run.nth - nth) * 100000 + math.abs(run.map[n] - offset)
end

--- How many path steps are equal, counted from the inside out. xpointer: e.g. /body/DocFragment[3]/body/p[2]/b/text().5
local function likeness(path, xpointer)
    local inner = xpointer:gsub("^.*/body", ""):gsub("/text%(%).*$", ""):gsub("%.%d+$", "")
    local a, b, n = steps(path), steps(inner), 0
    while n < #a and n < #b and a[#a - n] == b[#b - n] do n = n + 1 end
    return n * 2 - math.abs(#a - #b)
end

--[[--
@param index from Locate.index()
@param quote the highlighted text
@param xpointer optional: where the highlight starts in the EPUB, to choose between equal passages
@return range {start, startOffset, ["end"], endOffset}, or nil if the text is not in the article, or starts or ends outside any
  element: Wallabag's page can't show that, and an empty path would even stop it from showing the article's other annotations
]]
function Locate.find(index, quote, xpointer)
    local want = Locate.squeeze(quote)
    if want == "" then return nil end
    local best, score, far
    local at = 1
    while true do
        local s, e = index.text:find(want, at, true)
        if not s then break end
        local run, n = runAt(index, s)
        local like = xpointer and likeness(run.node.path, xpointer) or 0
        local dist = xpointer and distance(run, n, xpointer) or 0
        if not best or like > score or (like == score and dist < far) then best, score, far = { s, e }, like, dist end
        at = s + 1
    end
    if not best then return nil end
    local r1, n1 = runAt(index, best[1])
    local r2, n2 = runAt(index, best[2])
    if r1.node.path == "" or r2.node.path == "" then return nil end
    local last = r2.map[n2]
    local units = 1
    do -- the last character can take two UTF-16 units
        local i = 0
        for c in r2.text:gmatch(UTF8) do i = i + 1; if i == n2 then units = #c == 4 and 2 or 1; break end end
    end
    -- If one element is inside the other, describe both places in the outer one: annotator.js fails when a highlight starts at the
    -- beginning of an inline element and ends after it.
    local e1, e2 = r1.node, r2.node
    if r1.bases[e2] then e1 = e2 elseif r2.bases[e1] then e2 = e1 end
    return {
        start = e1.path, startOffset = r1.bases[e1] + r1.map[n1],
        ["end"] = e2.path, endOffset = r2.bases[e2] + last + units,
    }
end

return Locate
