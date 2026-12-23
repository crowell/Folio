# Folio on Kindle

Folio was tested on a 12th-generation Paperwhite with firmware 5.19.6 and KOReader v2026.07.1. It needs a jailbroken device where KOReader can start a chroot.

## Install

[Build the plugin on a Mac](../docs/build.md). Quit KOReader, connect the Kindle over USB, and copy `build/folio.koplugin` into `koreader/plugins/`. The folder should look like this on the Kindle.

```text
koreader/plugins/folio.koplugin/
├── _meta.lua
├── main.lua
└── payload.bin
```

Unplug the Kindle, open KOReader in portrait, and choose **Tools → More tools → Folio**. If Folio is missing, restart KOReader and check its plugin manager.

## My Books

Home shows your own titles. Tap **View All** or **My Books** for the full list. The six bundled stories stay in **File → Sample Stories**, even when your shelf is empty.

Covers appear as they load. Folio uses thumbnails already on your Kindle and asks KOReader for covers from personal files. If a cover is missing, you can still open the book by title.

**Find** searches titles and available author names. Swipe to change pages. Close and reopen **My Books** to refresh the list.

| Shelf label | Where to read |
| --- | --- |
| Kindle | Tap **Open in Kindle**. If you land on Home, pick the title in the Kindle Library. |
| Cloud | Exit to Kindle and download the book from the Kindle Library. |
| Kindle Doc | Choose the document in the Kindle Library. |
| EPUB, PDF, TXT, File | KOReader opens the file if it has a compatible reader. |

Folio checks the local Kindle catalog and looks in `documents/` and `books/` for EPUB, PDF, TXT, MOBI, FB2, DJVU, and CBZ files. Send to Kindle may turn a file into a Kindle document. Copy the original over USB to open it in KOReader.

Each reader keeps its own bookmarks and reading position. To try Folio’s built-in reader, choose **File → Sample Stories**. Tap the page edges to turn pages, **Aa** to change the type, and the ribbon to save your place.

## Leaving Folio

The small square at the top left closes a window. Hold anywhere in Folio to return to KOReader, or tap **Exit to Kindle** to leave both.

To uninstall, quit KOReader and move `koreader/plugins/folio.koplugin/` off the device. Keep `folio.state` if you want to save your preferences and sample story progress.

## Under the hood

The [launcher](enter-folio.c) starts a temporary Alpine chroot in RAM and drops privileges before launching the [reader](../src/ink.c). KOReader handles touch input and E Ink refreshes. The plugin centers a 1264 × 1680 canvas on the Paperwhite’s 1272 × 1696 screen. Nothing runs at boot.

The [catalog](catalog.lua) reads a snapshot of the Kindle index. Recent changes may take time to appear. The scan covers up to 8,192 catalog entries and 16,000 filesystem entries, skipping hidden folders, sidecar folders, and symlinks. [My Books](books.lua) draws the titles in KOReader. The [cover loader](covers.lua) works offline and keeps up to 20 thumbnails in RAM until you leave Folio. Book files and covers stay outside the chroot. For downloaded Kindle ebooks, the [handoff](handoff.lua) waits for KOReader to close and passes the selected title’s identifier to Amazon’s reader.
