# Folio

A classic Mac–style desktop for the Kindle Paperwhite. Folio runs inside [KOReader](https://github.com/koreader/koreader) and leaves the stock firmware in place.

<p align="center">
  <a href="docs/screenshots/desktop.png"><img src="docs/screenshots/desktop.png" width="32%" alt="Folio home screen with an example library of four classic novels"></a>
  <a href="docs/screenshots/my-books.png"><img src="docs/screenshots/my-books.png" width="32%" alt="My Books showing a cover beside each title and author"></a>
  <a href="docs/screenshots/reading.png"><img src="docs/screenshots/reading.png" width="32%" alt="Reading Options over the first page of The Tide Table"></a>
</p>

Home and **[My Books](port/README.md#my-books)** show your library with covers from the device. Kindle books open in Amazon’s reader. EPUBs and PDFs open in KOReader.

The screenshots use an example library. Folio’s six [short stories](docs/screenshots/stories.png) live under **File → Sample Stories**.

## Try it

Tested on a jailbroken 12th-generation Paperwhite running firmware 5.19.6 and KOReader v2026.07.1.

1. On a Mac with the [build tools](docs/build.md), run `make kindle` from the project folder.
2. Quit KOReader and copy `build/folio.koplugin` into `koreader/plugins/` on the Kindle.
3. Unplug, open KOReader in portrait, and tap **Tools → More tools → Folio**.

Hold anywhere in Folio to return to KOReader, or tap **Exit to Kindle** to go home.
