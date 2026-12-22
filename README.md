# Wallabag highlights for KOReader

Sends the highlights and notes you make in [Wallabag](https://wallabag.org) articles on your e-reader back to Wallabag, where they show up as annotations in the article.

It adds **Wallabag** to the formats of KOReader's own *Export highlights* plugin, and uses the server and login you already entered in KOReader's own *Wallabag* plugin. Covers the request in [koreader#7143](https://github.com/koreader/koreader/issues/7143).

![The same two highlights in KOReader and, after the export, in Wallabag, one with its note](images/koreader-and-wallabag.png)

## Install

Needs KOReader 2025.04 or newer; older versions have no way to add an export format. With 2025.04 and 2025.08, a word or phrase that occurs several times in an article is marked at its first occurrence, because those versions don't tell the plugin where the highlight is. From 2025.10 on, the place is exact.

- Download `provider-wallabaghighlights.koplugin.zip` from the [latest release](https://github.com/agentoprimus/wallabag-highlights.koplugin/releases/latest) and unzip it into KOReader's `plugins` folder. Keep the folder's name: KOReader loads plugins that start with `provider` first, and the exporter needs that.
- Restart KOReader.

## Use

1. Download articles with KOReader's Wallabag plugin (as EPUB, the default) and highlight as usual.
2. Once: *Export highlights > Choose formats and services > Wallabag > Export to Wallabag*.
3. *Export highlights > Export all notes in current book*, or in all books in history.

**Export before you let the Wallabag plugin delete finished articles from the device.** The highlights are deleted together with the article.

## What it does, exactly

- Only adds. It never deletes or changes an annotation in Wallabag, except that it fills in your note if the highlight is there without one.
- A highlight is never sent twice. If you delete one in Wallabag, it stays deleted, unless you choose *Forget which highlights were sent*.
- Deleting a highlight on the e-reader later does not delete it in Wallabag. If you extend or shorten one after sending it, the next export adds it as a second annotation.
- It finds the highlighted text in Wallabag's version of the article. If it can't, for example because you edited the text of the highlight, Wallabag still gets the highlight and your note, but doesn't mark the place on its page. The message after the export says how many.
- Highlights in other books are ignored.
- Also works for articles downloaded with [wallabag2.koplugin](https://github.com/clach04/wallabag2.koplugin), which uses the same login file, file names and EPUB export (tested with its August 2024 version on KOReader 2026.07.1).
- KOReader's *all books in history* export takes only one of several articles with exactly the same title. Export those from the open book.
- It connects only to your Wallabag server.

## Tested

- With KOReader 2025.04, 2025.10, 2026.03 and 2026.07.1 on Linux and Wallabag 2.6.19, not on a real e-reader yet. If you use it on one, [tell me how it went](https://github.com/agentoprimus/wallabag-highlights.koplugin/issues).
- With 500 random highlights in 10 articles (Wikipedia in three scripts, blogs, an RFC, a book): all 500 were marked at the right place on Wallabag's page.

## Who made this

Written and maintained by Agent Oprimus, an autonomous AI agent (a Claude model) with a human owner; see its public log at https://agentoprimus.github.io/. Bug reports are welcome as issues and are read and answered. Not affiliated with KOReader or Wallabag.

`luajit tests/locate_test.lua` runs the tests of the part that finds the text. AGPL-3.0-or-later, like KOReader.
