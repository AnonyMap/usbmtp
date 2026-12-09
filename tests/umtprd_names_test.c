/* Unit test for the usbmtp-security.patch filters in umtprd: the names and
 * locations a connected computer may not create, rename to, write or delete.
 * Built by tests/run.sh against the bundled source with our patches applied. */
#include <stdio.h>
#include "mtp_sanitize.h"

static int fails = 0;
static void expect(const char *name, int want)
{
	int got = usbmtp_protected_name(name);
	printf("%s protected(\"%s\") = %d\n", got == want ? "PASS" : "FAIL", name, got);
	if (got != want)
		fails++;
}

#define ROOT "/mnt/base-us"
static void expect_path(const char *rel, int want)
{
	char path[512];
	int got;
	snprintf(path, sizeof(path), "%s%s", ROOT, rel);
	got = usbmtp_protected_path(ROOT, path);
	printf("%s protected_path(\"%s\") = %d\n", got == want ? "PASS" : "FAIL", path, got);
	if (got != want)
		fails++;
}

int main(void)
{
	/* KOReader runs these: settings, book metadata sidecars, plugins */
	expect("settings.reader.lua", 1);
	expect("metadata.epub.lua", 1);
	expect("MAIN.LUA", 1);
	expect("Dune.sdr", 1);
	expect("Dune.SDR", 1);
	/* vfat drops trailing dots and spaces, so these are stored as the above */
	expect("x.lua.", 1);
	expect("x.lua ", 1);
	expect("Book.sdr ", 1);
	expect("Book.SDR. .", 1);
	expect(" ", 1);
	expect("Dune.epub.", 0);
	/* hidden files */
	expect(".hidden", 1);
	expect(".DS_Store", 1);
	/* ordinary books and Calibre's files stay writable */
	expect("Dune.epub", 0);
	expect("a.lua.epub", 0);
	expect("lua", 0);
	expect("sdr", 0);
	expect("x.luax", 0);
	expect("metadata.calibre", 0);
	expect("driveinfo.calibre", 0);
	expect("documents", 0);

	/* Locations that run as root or load code: never writable */
	expect_path("/koreader", 1);
	expect_path("/koreader/koreader.sh", 1);
	expect_path("/koreader/luajit", 1);
	expect_path("/koreader/plugins/usbmtp.koplugin/mtp/mtp-start.sh", 1);
	expect_path("/koreader/plugins/new.koplugin", 1);
	expect_path("/koreader/libs/libkoreader-lfs.so", 1);
	expect_path("/koreader/data/ca-bundle.crt", 1); /* the updater trusts it */
	expect_path("/koreader/data", 1);
	expect_path("/koreader/data/dictionaries", 1);
	expect_path("/koreader/ota/koreader-kindle.targz", 1);
	expect_path("/KOReader/koreader.sh", 1);        /* vfat ignores case */
	expect_path("/koreader./koreader.sh", 1);       /* and trailing dots and spaces */
	expect_path("/koreader /koreader.sh", 1);
	expect_path("//koreader//koreader.sh", 1);
	expect_path("/extensions", 1);
	expect_path("/extensions/kual/bin/start.sh", 1);
	expect_path("/Extensions/x", 1);
	expect_path("/mrpackages/Update_hack.bin", 1);
	expect_path("/usbnet/etc/authorized_keys", 1);
	expect_path("/update_kindle_5.16.bin", 1);
	expect_path("/Update.BIN ", 1);
	/* Places people fill with their own files */
	expect_path("/documents/Dune.epub", 0);
	expect_path("/documents/extensions/x.epub", 0);
	expect_path("/documents/koreader/x.epub", 0);
	expect_path("/documents/x.bin", 0);
	expect_path("/koreader/fonts/Literata.ttf", 0);
	expect_path("/koreader/fonts", 0);
	expect_path("/KOREADER/Fonts/x.otf", 0);
	expect_path("/koreader/screenshots/a.png", 0);
	expect_path("/koreader/clipboard/a.txt", 0);
	expect_path("/koreader/settings/statistics.sqlite3", 1);
	expect_path("/koreader/settings/SSH/authorized_keys", 1); /* KOReader's SSH server: root */
	expect_path("/koreader/settings/ssh/authorized_keys", 1);
	expect_path("/koreader/styletweaks/a.css", 0);
	expect_path("/koreader/news/feed.epub", 0);
	expect_path("/koreader/data/dict/en/en.ifo", 0);
	expect_path("/koreader/data/dict", 0);
	expect_path("/koreader/data/tessdata/eng.traineddata", 0);
	expect_path("/fonts/x.ttf", 0);
	expect_path("/koreader.epub", 0);
	expect_path("/usbnetx", 0);
	expect_path("", 0); /* the storage root itself */
	expect_path("/", 0);
	/* Not under the storage root at all: refused */
	if (usbmtp_protected_path(ROOT, "/mnt/base-usx/x.epub") != 1 || usbmtp_protected_path(ROOT, "/etc/passwd") != 1
	    || usbmtp_protected_path(NULL, "/x") != 1) {
		printf("FAIL outside the root\n");
		fails++;
	} else
		printf("PASS outside the root\n");
	return fails ? 1 : 0;
}
