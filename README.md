# usbmtp

A [KOReader](https://github.com/koreader/koreader) plugin for jailbroken Kindles. It lets you copy
books from a computer over USB **while KOReader stays open**, even with a book open.

Normally that isn't possible: while KOReader runs, the Kindle's USB drive mode is switched off,
so you have to exit KOReader every time you want to add a book. This plugin connects the Kindle
to the computer in one of two ways, without exiting:

- **MTP**: the computer browses the Kindle's folders, like a phone. Built into Windows and Linux.
- **USB drive**: the computer sees a temporary drive called **TO KINDLE**. Drop books on it and eject
  it, and the Kindle adds them to its library. Works on any computer, including a Mac, with
  nothing to install.

> This plugin was coded with AI by someone who isn't a developer. All of the code is open here
> for anyone to use and audit.

## Which Kindles

| Kindle | Released | Status |
|---|---|---|
| Kindle (10th generation) | 2019 | **Works.** Tested on firmware 5.16.8 |
| Kindle Paperwhite (10th generation, "PW4") | 2018 | Should work, not tested yet. Same kernel as the Kindle 10th gen¹ |
| Kindle Oasis (10th generation, "Oasis 3") | 2019 | Should work, not tested yet. Same kernel¹ |
| Kindle Oasis (9th generation, "Oasis 2") | 2017 | Unknown. Kernel not confirmed. The plugin checks the kernel and refuses to start if it doesn't match |
| Older Kindles (Paperwhite 3 and earlier, Voyage, Oasis 1, Kindle 8th gen and earlier) | 2016 and before | Not supported. Older kernel (3.0.35); the plugin refuses to start |
| Kindles that show up as an **MTP device** on their own (Kindle Scribe since firmware 5.16.3, and other recent models) | | Use [kindlemtp.koplugin](https://github.com/danihrndzld/kindlemtp.koplugin) instead. It uses Amazon's own MTP |

¹ Owners report kernel `4.1.15-lab126` for the Paperwhite 4
([report](https://github.com/zampierilucas/kindle-hid-passthrough/issues/167)) and the Oasis 3
([report](https://github.com/zampierilucas/kindle-hid-passthrough/issues/314)), the same as the
Kindle 10th gen this was built on.

**Quick check:** exit KOReader and plug the Kindle into a computer.
- If it shows up as a **USB drive**, this plugin is for you (if your model is in the table).
- If it shows up as an **MTP device**, use kindlemtp.

Either plugin refuses to start on the wrong Kindle, so trying the wrong one does no harm.

You also need:
- **A jailbroken Kindle with KOReader installed.** The [Kindle Modding wiki](https://kindlemodding.org/)
  has the current jailbreaks and which firmware each supports. Not every firmware can be jailbroken.
- **A USB cable that carries data**, not just power.

If you try it on a model marked "not tested yet", please open an issue saying whether it worked.

## Install

1. Download `usbmtp.koplugin-vX.Y.zip` from [Releases](https://github.com/AnonyMap/usbmtp/releases)
   and unzip it. You get a folder called `usbmtp.koplugin`.
2. Exit KOReader, plug the Kindle into the computer, and copy that folder into
   `koreader/plugins/` on the Kindle. If an older `usbmtp.koplugin` is there, replace it.
3. Eject and unplug the Kindle, then start KOReader **from KUAL** as usual.
4. Check it's there: Tools (wrench icon) → **USB file transfer** → **About**.

After this, the plugin can update itself over Wi-Fi (see [Updating](#updating)).

## Use

Start it from **Tools → USB file transfer → Start USB file transfer**. You can also:
- **Start it when plugged in:** in the same menu, set *When plugged into a computer* to **ask
  first** or **start automatically**. Wall chargers are ignored.
- **Use a gesture:** Settings → Taps and gestures → Gesture manager → *General* → **USB file
  transfer (start, or show / stop)**.

While it's on, a window shows the status:
- **Stop** ends it. Then you can unplug.
- **Hide** lets you keep reading. Reopen the window from the menu or gesture.

When it stops, any new books get an **Open** button.

It also stops by itself if you unplug the cable, the Kindle goes to sleep, KOReader closes, or no
computer connects within 10 minutes.

**Connection** in the same menu picks between **MTP** (the default) and **USB drive**. It's
remembered, so you only set it once per computer you use.

### Windows

Use **MTP** (the default):
1. Start USB file transfer on the Kindle, then plug it in.
2. The Kindle appears in File Explorer under *This PC*. Copy books into its `documents` folder.
3. Tap **Stop** on the Kindle, then unplug.

MTP on Windows hasn't been tested yet. If it doesn't show up, use **USB drive** instead (see the
Mac steps below; on Windows, eject the drive by right-clicking **TO KINDLE** → **Eject**).

### Mac

macOS can't use MTP devices without an extra app, so use **USB drive**:
1. On the Kindle: Tools → USB file transfer → **Connection** → **USB drive**. You only do this once.
2. Plug the Kindle into the Mac and tap **Start USB file transfer**. The Kindle takes a
   moment to prepare a fresh drive after each complete import.
3. A drive called **TO KINDLE** appears in Finder. Drag your books onto it. Folders are kept.
4. **Eject TO KINDLE** in Finder (the ⏏ button next to it). The Kindle adds the books to its
   library, removes the temporary drive, and offers to open them.

**Always eject before unplugging.** If the drive is marked in use, the Kindle keeps it
for another try. Start again with a trusted computer, choose **Share again** and eject it.

Identical files are skipped. A different book with an existing name gets a number,
such as `Dune (2).epub`. The original and its reading progress stay in place.

The drive only adds books. It can't show you or delete what's already on the Kindle. For that,
use an MTP app such as [OpenMTP](https://openmtp.ganeshrvel.com/) with the **MTP** connection.
Quit Photos and Image Capture first, because macOS's photo import grabs MTP devices.

### Linux

Use **MTP** (the default):
1. Start USB file transfer on the Kindle, then plug it in.
2. "Kindle (MTP)" appears in your file manager (Dolphin, GNOME Files and others). Copy books
   into `documents`.
3. Tap **Stop** on the Kindle, then unplug.

**USB drive** works on Linux too. Eject TO KINDLE from the file manager when you're done.

### Calibre

Calibre talks to the Kindle over **MTP**. It sends EPUBs to the `documents` folder, which suits
KOReader.

1. Start USB file transfer and plug in. Calibre asks **"Manage the Kindle (MTP)?"**. Choose
   **Yes**.
2. Recommended, once: right-click Calibre's device icon → **Configure this device** → under
   **Ignored folders**, untick `koreader`. That makes Calibre's scan much faster.
3. Send books as usual, then tap **Stop** on the Kindle.

**Calibre doesn't see the Kindle on Linux?** Only one program can use an MTP device at a time,
and KDE's `kiod6` grabs it in the background. Quit Calibre, run `killall kiod6`, start Calibre,
and replug. Or skip the cable: KOReader's own wireless Calibre connection (Tools → Calibre) has
no such conflict.

*Installed the udev rule earlier versions offered (`69-zz-usbmtp-calibre.rules` or
`69-zz-kindle-mtp-calibre.rules`)?* Remove it: on some desktops it makes the Kindle show up as a
read-only camera. `sudo rm /etc/udev/rules.d/69-zz-*-calibre.rules`, then
`sudo udevadm control --reload` and replug.

KOReader's own Calibre plugin can then search your books by series, tags and author: Tools →
Calibre → Search settings → Manage libraries → **Rescan disk for calibre libraries**.

On a Mac, use Calibre with the USB drive: *Connect/share → Connect to folder*, pick TO KINDLE,
send the books, then eject.

## How it works

**Why KOReader can't do this on its own.** A stock Kindle shares its storage as a USB drive by
handing the whole partition to the computer, which means unmounting it on the Kindle. KOReader
lives on that partition, so its launcher pauses Amazon's USB service for as long as KOReader
runs.

The plugin gets around that without ever unmounting the Kindle's storage:

- **MTP mode** swaps the Kindle's USB driver for its own. A small bundled program,
  [uMTP-Responder](https://github.com/viveris/uMTP-Responder), copies files in and out of the
  Kindle's storage while it stays mounted.
- **USB drive mode** shares a separate 256 MB disk image (`koreader/usbmtp-drive.img`) instead of
  the Kindle's storage. When the computer ejects it, the Kindle reads the image and copies the
  books into `documents/`.

The details:
- Shell scripts in `usbmtp.koplugin/mtp/` do the system work, and the Lua plugin is the
  interface and safety checks around them.
- Before changing anything, the start script checks that it's safe to start, and saves the
  stock USB driver's settings. If any step fails, everything is rolled back.
- Stop restores the stock driver exactly as it was, and checks it isn't sharing the Kindle's
  storage while it's still mounted.
- A small watcher stops the transfer if KOReader crashes. Rebooting the Kindle always restores
  stock USB.
- In USB drive mode, the Kindle formats and reads the image itself (`usbmtp_fat.lua`), so it
  needs nothing beyond the Kindle's own kernel modules. It only imports a drive the computer
  marked clean. After a successful import it flushes the files and folders to storage and
  removes the image. A failed import leaves the image available for retry.
- For a full MTP upload, the responder writes a temporary file in the destination folder.
  It replaces an existing book only after a complete write and sync. Leave enough free space
  for the new copy. A computer that deletes the original first or makes edits in place can
  still cause data loss.

The scripts also run without the plugin, from KOReader's terminal or SSH:

```sh
sh /mnt/us/koreader/plugins/usbmtp.koplugin/mtp/mtp-start.sh
sh /mnt/us/koreader/plugins/usbmtp.koplugin/mtp/mtp-status.sh
sh /mnt/us/koreader/plugins/usbmtp.koplugin/mtp/mtp-stop.sh
```

## Updating

**Tools → USB file transfer → Check for updates** looks for a newer release on this page over
Wi-Fi. It shows the release notes and asks before installing. Then restart KOReader.

It only runs when you tap it, never on its own. It only talks to GitHub over HTTPS with the
certificate and hostname checked. On a KOReader too old to check hostnames, it refuses and asks
you to update KOReader or install by hand. It also refuses a download that doesn't match its
checksum or is missing files. The previous version is kept until the new one has loaded
successfully, so a bad update can be undone by renaming `usbmtp.koplugin.old` back.

## Limits and concerns

- **It runs as root and swaps kernel modules** while KOReader runs. Nothing is written to the
  Kindle's system partitions, and a reboot always restores stock USB. Still, it's worth reading
  [How it works](#how-it-works), or the code, before trusting it.
- **Tested on one Kindle so far** (the Kindle 10th gen, with Linux and Calibre). Not yet
  confirmed on real hardware:
  - Windows and macOS;
  - USB drive mode on any computer, including whether ejecting is noticed;
  - large files (50 MB+);
  - the plug-in prompt;
  - updating over Wi-Fi.
  
  Automated tests simulate the Kindle and USB operations on each change.
- **USB drive mode** uses 256 MB of temporary space plus room for new books.
  Tools → USB file transfer → Connection → **Erase the USB drive** discards a retained image,
  including any books still awaiting import.
- **Most of the `koreader` folder is read-only over MTP** (see [Security](#security)).

### Security

**Over MTP, the connected computer can read everything on the Kindle's storage**, including
KOReader's settings and any passwords saved in them, and change your books and files. A stock
Kindle gives any computer the same access in its normal USB mode. The difference is that with
*When plugged into a computer → start automatically*, this happens while KOReader is running. So:
- Only use **start automatically** with computers you trust. The default does nothing until you
  tap Start.
- **USB drive** limits access to the transfer image. A retained image may contain files
  from an earlier session, including deleted data from older versions. Only choose
  **Share again** with a trusted computer. Cancel to keep the image private.
  The importer skips `.lua` files and `.sdr` folders. Only open books from trusted sources.

The plugin also limits what a computer can do over MTP:
- **Nothing that runs as root can be changed.** The computer can read, but not add, change,
  rename or delete, anything in `koreader` (KOReader's program, plugins and settings files),
  `extensions` (KUAL), `mrpackages`, `usbnet`, or `.bin` update packages at the top level.
  Inside `koreader`, these folders stay open for your own files: `fonts`, `data/dict`,
  `data/tessdata`, `screenshots`, `clipboard`, `styletweaks` and `news`.
- **No `.lua` files, `.sdr` folders or hidden files** anywhere, because KOReader runs Lua code it
  finds in those places. MTP refuses to delete a folder containing protected files.
- To install KOReader plugins, patches, KUAL extensions or updates, exit KOReader and use the
  Kindle's normal USB mode.
- **No deleting the whole storage at once.** The bundled uMTP-Responder would otherwise delete
  everything on the Kindle if asked to delete the storage's root.

These limits and transfer fixes are in our patches to uMTP-Responder (in
`usbmtp.koplugin/mtp/umtprd-source/`). The shipped binary rebuilds byte for byte from upstream
source plus our patches with `tools/build-umtprd.sh`, so anyone can check it matches.

Updates only come from this repository's GitHub releases, over verified HTTPS. Anyone with
access to the repository could publish a release, but nothing installs until you tap **Check for
updates** and confirm.

To report a security problem privately, use GitHub's
[private vulnerability reporting](https://github.com/AnonyMap/usbmtp/security/advisories/new)
rather than a public issue.

## Troubleshooting

- **The computer doesn't see the Kindle:**
  - check the plugin says it's on;
  - try another cable (some only charge);
  - on a Mac, use **USB drive**.
- **Something on the Kindle seems stuck:** Tools → USB file transfer → **Reset USB (after a crash)**, or reboot
  the Kindle.
- **Details:** **Status / diagnostics** in the plugin's menu shows the current state and recent
  log lines. The full logs are `mtp.log` and `umtprd-last.log` in
  `koreader/plugins/usbmtp.koplugin/mtp/` (`mtp.log.1` is the session before). They hide the
  Kindle's serial number but do list file names.
- **Linux:** [`tools/host-check.sh`](tools/host-check.sh) shows whether the computer sees the
  Kindle and which program is holding it.

When reporting a problem, [open an issue](https://github.com/AnonyMap/usbmtp/issues) with your
Kindle model, the plugin version (from **About**), and the two log files.

## For developers

| Path | What it is |
|---|---|
| `usbmtp.koplugin/` | The plugin, the only folder that goes on the Kindle |
| `usbmtp.koplugin/mtp/` | Start, stop, status and watcher scripts; the umtprd binary and its config |
| `usbmtp.koplugin/mtp/umtprd-source/` | uMTP-Responder source, license (GPLv3), our patches, and the binary's checksum |
| `usbmtp.koplugin/usbmtp_drive.lua`, `usbmtp_fat.lua` | USB drive mode |
| `usbmtp.koplugin/usbmtp_updater.lua` | The self-updater |
| `tools/` | umtprd build script, release script, Linux diagnostics |
| `tests/` | The test suite |

- **Tests:** `sudo --preserve-env=KOREADER_BASE sh tests/run.sh` runs the real scripts and plugin code against a simulated
  Kindle in a private mount namespace. `.github/actions-test-deps.sh` installs what the full
  suite needs (set KOREADER_BASE to the koreader-base checkout it prints). GitHub runs it on every
  push and pull request.
- **The umtprd binary** is a reproducible static ARMv7 build of uMTP-Responder v1.10.1 with our
  three patches for shutdown, file protection and transfer integrity.
  `sh tools/build-umtprd.sh` prints its SHA-256, which must match `umtprd-source/BUILD.txt`.
- **Releasing:** bump `usbmtp.koplugin/mtp/VERSION` and merge. Then publish a GitHub release with
  the tag `v<VERSION>`. The Release workflow tests, builds and attaches the zip and its checksums.
  If that fails, re-run it from **Actions → Release → Run workflow**.

## License

The plugin and scripts are MIT (see `LICENSE`). The bundled `umtprd` binary is uMTP-Responder by
Viveris Technologies, licensed GPLv3. Its license, full source and our patches are in
`usbmtp.koplugin/mtp/umtprd-source/`.
