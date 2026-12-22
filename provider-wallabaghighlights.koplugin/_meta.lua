local _ = require("gettext")
return {
    name = "provider-wallabaghighlights", -- App Store compares it when updating
    fullname = _("Wallabag highlights"),
    description = _([[Sends the highlights and notes you make in Wallabag articles back to Wallabag. Adds "Wallabag" to the formats of Export highlights.]]),
    version = "0.1.1",
}
