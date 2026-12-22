-- luajit tests/locate_test.lua (or any Lua 5.1+), from the repository's folder
package.path = "provider-wallabaghighlights.koplugin/?.lua;" .. package.path
local Locate = require("locate")
local fail = 0
local function check(name, html, quote, xp, want)
    local r = Locate.find(Locate.index(html), quote, xp)
    local got = r and ("%s:%d %s:%d"):format(r.start, r.startOffset, r["end"], r.endOffset) or "nil"
    if got ~= want then fail = fail + 1 end
    print((got == want and "ok   " or "FAIL ") .. name .. (got == want and "" or ("\n       got  " .. got .. "\n       want " .. want)))
end
check("inside one paragraph", "<p>One two three</p>", "two", nil, "/p[1]:4 /p[1]:7")
check("across paragraphs, joined differently", "<p>End.</p>\n<p>Start here</p>", "End.\nStart", nil, "/p[1]:0 /p[2]:5")
check("inline elements", "<p>a <b>bold <i>it</i></b> b</p>", "bold it b", nil, "/p[1]:2 /p[1]:11")
check("entities count as one character", "<p>a &amp; b &lt;c&gt;</p>", "b <c>", nil, "/p[1]:4 /p[1]:9")
check("soft hyphen and no-break space", "<p>So\194\173ft&nbsp;word</p>", "Soft word", nil, "/p[1]:0 /p[1]:10")
check("emoji takes two units", "<p>\240\159\152\128 hi \240\159\152\128</p>", "hi \240\159\152\128", nil, "/p[1]:3 /p[1]:8")
check("same words: element chosen by the e-reader's position", "<p>same words</p><p>same words</p>", "same words", "/body/DocFragment[2]/body/p[2]/text().0", "/p[2]:0 /p[2]:10")
check("same words in one paragraph: chosen by offset", "<p>word and word</p>", "word", "/body/DocFragment[2]/body/p/text().9", "/p[1]:9 /p[1]:13")
check("first line break in pre is dropped", "<pre>\nab cd</pre>", "cd", nil, "/pre[1]:3 /pre[1]:5")
check("table without tbody", "<table><tr><td>x</td><td>yes</td></tr></table>", "yes", nil, "/table[1]/tbody[1]/tr[1]/td[2]:0 /table[1]/tbody[1]/tr[1]/td[2]:3")
check("unclosed list items", "<ul><li>a<li>bee</ul>", "bee", nil, "/ul[1]/li[2]:0 /ul[1]/li[2]:3")
check("nested list", "<ul><li>a<ul><li>b</li></ul></li><li>cc</li></ul>", "cc", nil, "/ul[1]/li[2]:0 /ul[1]/li[2]:2")
check("> inside an attribute, comments, br", "<p><!-- <p> --><img alt=\"a > b\">x<br/>yy</p>", "yy", nil, "/p[1]:1 /p[1]:3")
check("a lone < is text", "<p>1 < 2 yes</p>", "yes", nil, "/p[1]:6 /p[1]:9")
check("noscript in a paragraph", "<p><noscript><b>x</b></noscript>yes</p>", "yes", nil, "/p[1]:8 /p[1]:11")
check("div inside p", "<p>a<div>b</div></p><p>yes</p>", "yes", nil, "/p[3]:0 /p[3]:3")
check("text outside any element: never an empty path", "bare text<p>x</p>", "bare", nil, "nil")
check("not in the article", "<p>x</p>", "zzz", nil, "nil")
check("nothing but spaces", "<p>x</p>", "  \n", nil, "nil")
check("empty article", "", "x", nil, "nil")
os.exit(fail == 0 and 0 or 1)
