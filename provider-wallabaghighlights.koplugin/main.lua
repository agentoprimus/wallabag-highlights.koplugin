local Provider = require("provider")
local WidgetContainer = require("ui/widget/container/widgetcontainer")

-- Loaded by path: short names like "target" could clash with other plugins.
local dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
package.loaded["wallabaghighlights_locate"] = dofile(dir .. "/locate.lua")

-- Registered while loading, not in init(): the exporter reads the list when it starts. KOReader loads plugins
-- first if their folder's name starts with "provider".
Provider:register("exporter", "wallabag", dofile(dir .. "/target.lua"))

return WidgetContainer:extend{
    name = "provider-wallabaghighlights",
    is_doc_only = false,
}
