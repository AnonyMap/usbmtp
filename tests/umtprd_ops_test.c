/* End-to-end test of umtprd's write operations with our patches applied: the
 * real MTP operation code runs against a temporary folder, with USB replaced
 * by in-memory packets. Checks that ordinary copies work, and that protected
 * names and locations are refused before anything on disk changes.
 *   built by tests/run.sh:  umtprd_ops_test <scratch dir>
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <unistd.h>
#include <sys/stat.h>
#include <signal.h>
#include <pthread.h>
#include <errno.h>

/* Swap only the responder's write calls, leaving the test filesystem intact. */
static int disk_full, short_write;
ssize_t __real_write(int, const void *, size_t);
ssize_t __wrap_write(int fd, const void *buf, size_t len)
{
	if (disk_full) { errno = ENOSPC; return -1; }
	if (short_write && len > 1) len /= 2;
	return __real_write(fd, buf, len);
}

#include "mtp.h"
#include "mtp_cfg.h"
#include "mtp_constant.h"
#include "fs_handles_db.h"

volatile sig_atomic_t shutdown_requested = 0;       /* (defined in umtprd.c, not built here) */
fs_entry *find_entry(fs_handles_db *db, char *name, uint32_t parent, uint32_t storage_id);
int process_in_packet(mtp_ctx *ctx, MTP_PACKET_HEADER *mtp_packet_hdr, int rawsize);

/* ---- USB, in memory ---- */
static unsigned char inq[8][70000];
static int inq_len[8], inq_n, inq_pos;
static unsigned char last_resp[512];

int read_usb(void *ctx, unsigned char *buffer, int maxsize)
{
	int n;
	(void)ctx;
	if (inq_pos >= inq_n)
		return -1;
	n = inq_len[inq_pos] < maxsize ? inq_len[inq_pos] : maxsize;
	memcpy(buffer, inq[inq_pos], n);
	inq_pos++;
	return n;
}

int write_usb(void *ctx, int channel, unsigned char *buffer, int size)
{
	(void)ctx;
	(void)channel;
	if (size >= 12 && buffer[4] == 3) /* a response container */
		memcpy(last_resp, buffer, size < (int)sizeof(last_resp) ? size : (int)sizeof(last_resp));
	return size;
}

/* ---- MTP containers ---- */
static uint32_t tx = 1;
static void put16(unsigned char *p, uint16_t v) { p[0] = v; p[1] = v >> 8; }
static void put32(unsigned char *p, uint32_t v) { put16(p, v); put16(p + 2, v >> 16); }
static uint16_t get16(const unsigned char *p) { return p[0] | p[1] << 8; }
static uint32_t get32(const unsigned char *p) { return get16(p) | (uint32_t)get16(p + 2) << 16; }

static unsigned char cmdbuf[64];
static int command(mtp_ctx *ctx, uint16_t op, int np, uint32_t p1, uint32_t p2, uint32_t p3)
{
	int len = 12 + 4 * np;
	put32(cmdbuf, len);
	put16(cmdbuf + 4, 1);
	put16(cmdbuf + 6, op);
	put32(cmdbuf + 8, tx);
	put32(cmdbuf + 12, p1);
	put32(cmdbuf + 16, p2);
	put32(cmdbuf + 20, p3);
	memset(last_resp, 0, sizeof(last_resp));
	process_in_packet(ctx, (MTP_PACKET_HEADER *)cmdbuf, len);
	inq_n = inq_pos = 0;
	tx++;
	return get16(last_resp + 6);
}

static void queue_data(uint16_t op, const unsigned char *payload, int n)
{
	unsigned char *b = inq[inq_n];
	put32(b, 12 + n);
	put16(b + 4, 2);
	put16(b + 6, op);
	put32(b + 8, tx);
	memcpy(b + 12, payload, n);
	inq_len[inq_n++] = 12 + n;
}

static int mtp_string(unsigned char *p, const char *s) /* ASCII only */
{
	int i, n = strlen(s) + 1;
	p[0] = n;
	for (i = 0; i < n; i++)
		put16(p + 1 + 2 * i, (unsigned char)s[i]);
	return 1 + 2 * n;
}

static uint32_t storage, new_handle;
static int send_info(mtp_ctx *ctx, uint32_t parent, const char *name, int folder, uint32_t size)
{
	unsigned char d[600];
	int n;
	memset(d, 0, sizeof(d));
	put32(d + 0x00, storage);
	put16(d + 0x04, folder ? MTP_FORMAT_ASSOCIATION : 0x3000);
	put32(d + 0x08, size);
	put32(d + 0x26, parent);
	put16(d + 0x2A, folder ? 1 : 0);
	n = 0x34 + mtp_string(d + 0x34, name);
	n += mtp_string(d + n, ""); /* dates, keywords */
	n += mtp_string(d + n, "");
	n += mtp_string(d + n, "");
	queue_data(MTP_OPERATION_SEND_OBJECT_INFO, d, n);
	int r = command(ctx, MTP_OPERATION_SEND_OBJECT_INFO, 2, storage, parent, 0);
	new_handle = r == MTP_RESPONSE_OK ? get32(last_resp + 20) : 0;
	return r;
}

/* An operation whose data comes in a second container, through the same path
 * as commands (SendObject, SetObjectPropValue) */
static int command_then_data(mtp_ctx *ctx, uint16_t op, int np, uint32_t p1, uint32_t p2,
                             const unsigned char *data, int n)
{
	static unsigned char b[70000];
	int len = 12 + 4 * np;
	put32(cmdbuf, len);
	put16(cmdbuf + 4, 1);
	put16(cmdbuf + 6, op);
	put32(cmdbuf + 8, tx);
	put32(cmdbuf + 12, p1);
	put32(cmdbuf + 16, p2);
	if (op == MTP_OPERATION_SEND_PARTIAL_OBJECT) {
		put32(cmdbuf + 20, 0);
		put32(cmdbuf + 24, n);
	}
	process_in_packet(ctx, (MTP_PACKET_HEADER *)cmdbuf, len);
	put32(b, 12 + n);
	put16(b + 4, 2);
	put16(b + 6, op);
	put32(b + 8, tx);
	memcpy(b + 12, data, n);
	memset(last_resp, 0, sizeof(last_resp));
	int first = 12 + n;
	if (first > ctx->usb_rd_buffer_max_size) {
		first = ctx->usb_rd_buffer_max_size;
		for (int i = first; i < 12 + n; i += first) {
			int chunk = 12 + n - i < first ? 12 + n - i : first;
			memcpy(inq[inq_n], b + i, chunk);
			inq_len[inq_n++] = chunk;
		}
	}
	process_in_packet(ctx, (MTP_PACKET_HEADER *)b, first);
	inq_n = inq_pos = 0;
	tx++;
	return get16(last_resp + 6);
}

static int send_data(mtp_ctx *ctx, const char *data)
{
	return command_then_data(ctx, MTP_OPERATION_SEND_OBJECT, 0, 0, 0, (const unsigned char *)data, strlen(data));
}

static int rename_to(mtp_ctx *ctx, uint32_t handle, const char *name)
{
	unsigned char d[600];
	return command_then_data(ctx, MTP_OPERATION_SET_OBJECT_PROP_VALUE, 2, handle, MTP_PROPERTY_OBJECT_FILE_NAME,
	                         d, mtp_string(d, name));
}

static uint32_t handle_of(mtp_ctx *ctx, uint32_t parent, const char *name)
{
	fs_entry *e;
	command(ctx, MTP_OPERATION_GET_OBJECT_HANDLES, 3, storage, 0, parent ? parent : 0xFFFFFFFF);
	e = find_entry(ctx->fs_db, (char *)name, parent, storage);
	return e ? e->handle : 0;
}

/* ---- checks ---- */
static char root[512];
static int fails;
static void check(int ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		fails++;
}
static char *content(const char *rel)
{
	static char buf[256];
	char p[1024];
	FILE *f;
	snprintf(p, sizeof(p), "%s/%s", root, rel);
	f = fopen(p, "rb");
	if (!f)
		return NULL;
	buf[fread(buf, 1, sizeof(buf) - 1, f)] = 0;
	fclose(f);
	return buf;
}
static void mkfile(const char *rel, const char *data)
{
	char p[1024];
	FILE *f;
	snprintf(p, sizeof(p), "%s/%s", root, rel);
	f = fopen(p, "wb");
	fputs(data, f);
	fclose(f);
}
static int exists(const char *rel)
{
	char p[1024];
	struct stat st;
	snprintf(p, sizeof(p), "%s/%s", root, rel);
	return stat(p, &st) == 0;
}

int main(int argc, char **argv)
{
	char conf[1024], cmd[2800];
	FILE *f;
	mtp_ctx *ctx;
	uint32_t docs, kor, fonts, h;
	int r;

	setvbuf(stdout, NULL, _IONBF, 0);
	if (argc < 2)
		return 2;
	snprintf(root, sizeof(root), "%s/base-us", argv[1]);
	snprintf(cmd, sizeof(cmd), "rm -rf '%s' && mkdir -p '%s/documents' '%s/koreader/fonts' '%s/koreader/plugins' '%s/koreader/settings'", root, root, root, root, root);
	if (system(cmd))
		return 2;
	mkfile("koreader/koreader.sh", "original launcher");
	mkfile("update_kindle.bin", "original update");
	mkfile("a.epub", "a");

	snprintf(conf, sizeof(conf), "%s/umtprd.conf", argv[1]);
	f = fopen(conf, "w");
	fprintf(f, "storage \"%s\" \"Kindle\" \"rw\"\nshow_hidden_files 0\nsync_when_close 0x1\n"
	        "usb_max_rd_buffer_size 0x2000\nusb_max_wr_buffer_size 0x2000\n", root); /* as on the Kindle */
	fclose(f);

	ctx = mtp_init_responder();
	mtp_load_config_file(ctx, conf);
	mtp_set_usb_handle(ctx, (void *)1, 512);
	ctx->wrbuffer = malloc(ctx->usb_wr_buffer_max_size); /* (done by the USB layer, not built here) */
	ctx->rdbuffer = malloc(ctx->usb_rd_buffer_max_size);
	ctx->rdbuffer2 = malloc(ctx->usb_rd_buffer_max_size);
	storage = ctx->storages[0].storage_id;

	check(command(ctx, MTP_OPERATION_OPEN_SESSION, 1, 1, 0, 0) == MTP_RESPONSE_OK, "session opens");
	docs = handle_of(ctx, 0, "documents");
	kor = handle_of(ctx, 0, "koreader");
	fonts = handle_of(ctx, kor, "fonts");
	check(docs && kor && fonts, "folders found");

	/* Ordinary copies work */
	r = send_info(ctx, docs, "Dune.epub", 0, 5);
	check(r == MTP_RESPONSE_OK && send_data(ctx, "hello") == MTP_RESPONSE_OK
	      && content("documents/Dune.epub") && !strcmp(content("documents/Dune.epub"), "hello"),
	      "a book copied into documents/ arrives");
	r = send_info(ctx, 0xFFFFFFFF, "Top.pdf", 0, 3);
	check(r == MTP_RESPONSE_OK && send_data(ctx, "top") == MTP_RESPONSE_OK
	      && content("Top.pdf") && !strcmp(content("Top.pdf"), "top"),
	      "a file copied to the top of the storage arrives");
	r = send_info(ctx, docs, "Sci-Fi", 1, 0);
	h = new_handle;
	check(r == MTP_RESPONSE_OK && exists("documents/Sci-Fi"), "a folder can be made in documents/");
	r = send_info(ctx, h, "Foundation.epub", 0, 1);
	check(r == MTP_RESPONSE_OK && send_data(ctx, "f") == MTP_RESPONSE_OK && exists("documents/Sci-Fi/Foundation.epub"),
	      "and a book copied into it");
	r = send_info(ctx, fonts, "Literata.ttf", 0, 4);
	check(r == MTP_RESPONSE_OK && send_data(ctx, "font") == MTP_RESPONSE_OK && exists("koreader/fonts/Literata.ttf"),
	      "a font copied into koreader/fonts arrives");
	h = handle_of(ctx, docs, "Dune.epub");
	check(h && rename_to(ctx, h, "Dune (1965).epub") == MTP_RESPONSE_OK && exists("documents/Dune (1965).epub"),
	      "a book can be renamed");
	usleep(300000); /* umtprd's inotify thread may give the renamed file a new handle */
	h = handle_of(ctx, docs, "Dune (1965).epub");
	check(h && command(ctx, MTP_OPERATION_DELETE_OBJECT, 1, h, 0, 0) == MTP_RESPONSE_OK && !exists("documents/Dune (1965).epub"),
	      "and deleted");

	/* No upload may truncate an existing book until all bytes are safe. */
	mkfile("documents/Keep.epub", "old");
	r = send_info(ctx, docs, "Keep.epub", 0, 8);
	check(r == MTP_RESPONSE_OK && !strcmp(content("documents/Keep.epub"), "old"), "metadata leaves the old book intact");
	disk_full = 1;
	r = send_data(ctx, "new-data");
	disk_full = 0;
	check(r == MTP_RESPONSE_STORAGE_FULL && !strcmp(content("documents/Keep.epub"), "old"), "full disk preserves the original");
	r = send_info(ctx, docs, "Keep.epub", 0, 100);
	check(r == MTP_RESPONSE_OK && send_data(ctx, "begin") == MTP_RESPONSE_INCOMPLETE_TRANSFER &&
	      !strcmp(content("documents/Keep.epub"), "old"), "short transfer is refused");
	r = send_info(ctx, docs, "Keep.epub", 0, 8);
	ctx->cancel_req = 1;
	send_data(ctx, "new-data");
	check(r == MTP_RESPONSE_OK && !strcmp(content("documents/Keep.epub"), "old"), "cancel keeps the original");
	r = send_info(ctx, docs, "Keep.epub", 0, 8);
	short_write = 1;
	check(r == MTP_RESPONSE_OK && send_data(ctx, "new-data") == MTP_RESPONSE_OK &&
	      !strcmp(content("documents/Keep.epub"), "new-data"), "short writes are retried until complete");
	short_write = 0;
	h = new_handle;
	check(command_then_data(ctx, MTP_OPERATION_SEND_PARTIAL_OBJECT, 4, h, 4, (unsigned char *)"edit", 4) == MTP_RESPONSE_OK &&
	      !strcmp(content("documents/Keep.epub"), "new-edit"), "partial edit preserves surrounding data");
	char large[24588], back[sizeof(large)];
	for (int i = 0; i < sizeof(large); i++) large[i] = 'A' + i % 26;
	r = send_info(ctx, docs, "Large.epub", 0, sizeof(large));
	check(r == MTP_RESPONSE_OK && command_then_data(ctx, MTP_OPERATION_SEND_OBJECT, 0, 0, 0,
	      (unsigned char *)large, sizeof(large)) == MTP_RESPONSE_OK, "multi-buffer upload completes");
	char largepath[1024];
	snprintf(largepath, sizeof(largepath), "%s/documents/Large.epub", root);
	f = fopen(largepath, "rb");
	check(f && fread(back, 1, sizeof(back), f) == sizeof(back) && !memcmp(large, back, sizeof(back)) &&
	      fgetc(f) == EOF, "multi-buffer upload matches the source byte for byte");
	if (f) fclose(f);

	r = send_info(ctx, docs, "Temporary", 1, 0);
	uint32_t removed = new_handle;
	check(r == MTP_RESPONSE_OK && command(ctx, MTP_OPERATION_DELETE_OBJECT, 1, removed, 0, 0) == MTP_RESPONSE_OK,
	      "a plain folder can be deleted");
	r = send_info(ctx, docs, "First.epub", 0, 5);
	check(r == MTP_RESPONSE_OK && send_data(ctx, "first") == MTP_RESPONSE_OK, "first upload succeeds");
	r = send_info(ctx, removed, "Next.epub", 0, 6);
	check(r != MTP_RESPONSE_OK && send_data(ctx, "second") != MTP_RESPONSE_OK &&
	      !strcmp(content("documents/First.epub"), "first"), "missing parent cannot redirect a transfer");

	r = send_info(ctx, docs, "Series", 1, 0);
	h = new_handle;
	char sub[1100];
	snprintf(sub, sizeof(sub), "%s/documents/Series/Dune.sdr", root);
	mkdir(sub, 0700);
	mkfile("documents/Series/Dune.sdr/notes.txt", "progress");
	mkfile("documents/Series/Dune.epub", "book");
	check(r == MTP_RESPONSE_OK && command(ctx, MTP_OPERATION_DELETE_OBJECT, 1, h, 0, 0) == MTP_RESPONSE_OBJECT_WRITE_PROTECTED &&
	      exists("documents/Series/Dune.sdr/notes.txt") && exists("documents/Series/Dune.epub"),
	      "preflight preserves the entire folder when it contains protected data");

	/* GetObjectHandles registers a real inotify watch. Wait for a later
	 * marker event, so every event for the staging file has been processed. */
	r = send_info(ctx, docs, "Watched", 1, 0);
	h = new_handle;
	check(r == MTP_RESPONSE_OK && command(ctx, MTP_OPERATION_GET_OBJECT_HANDLES, 3, storage, 0, h) == MTP_RESPONSE_OK,
	      "folder watch installed");
	r = send_info(ctx, h, "Book.epub", 0, 4);
	check(r == MTP_RESPONSE_OK && send_data(ctx, "book") == MTP_RESPONSE_OK, "upload into watched folder");
	mkfile("documents/Watched/after.txt", "marker");
	int observed = 0, stray = 0;
	for (int i = 0; i < 200 && !observed; i++) {
		usleep(10000);
		pthread_mutex_lock(&ctx->inotify_mutex);
		observed = find_entry(ctx->fs_db, "after.txt", h, storage) != NULL;
		for (fs_entry *e = ctx->fs_db->entry_list; e; e = e->next)
			if (e->parent == h && (!e->name[0] || !strncmp(e->name, ".usbmtp-", 8))) stray = 1;
		pthread_mutex_unlock(&ctx->inotify_mutex);
	}
	check(observed && !stray, "watcher publishes neither staging files nor empty names");
	r = send_info(ctx, h, "Unused.epub", 0, 5);
	uint32_t abandoned = new_handle;
	command(ctx, MTP_OPERATION_GET_STORAGE_IDS, 0, 0, 0, 0);
	pthread_mutex_lock(&ctx->inotify_mutex);
	int cleared = !get_entry_by_handle(ctx->fs_db, abandoned);
	pthread_mutex_unlock(&ctx->inotify_mutex);
	check(r == MTP_RESPONSE_OK && cleared && !exists("documents/Watched/Unused.epub"), "unused reservation is retired");
	check(command(ctx, MTP_OPERATION_DELETE_OBJECT, 1, h, 0, 0) == MTP_RESPONSE_OK && !exists("documents/Watched"),
	      "watched folder can still be deleted in full");

	/* Protected: refused, and nothing changes on disk */
	r = send_info(ctx, kor, "koreader.sh", 0, 4);
	check(r == MTP_RESPONSE_ACCESS_DENIED && !strcmp(content("koreader/koreader.sh"), "original launcher"),
	      "replacing koreader/koreader.sh is refused, and the file is not emptied");
	r = send_info(ctx, handle_of(ctx, kor, "plugins"), "evil.koplugin", 1, 0);
	check(r == MTP_RESPONSE_ACCESS_DENIED && !exists("koreader/plugins/evil.koplugin"), "no new folder in koreader/plugins");
	r = send_info(ctx, handle_of(ctx, kor, "settings"), "SSH", 1, 0);
	check(r == MTP_RESPONSE_ACCESS_DENIED && !exists("koreader/settings/SSH"),
	      "no koreader/settings/SSH (where KOReader's SSH server reads authorized_keys)");
	r = send_info(ctx, handle_of(ctx, kor, "settings"), "statistics.sqlite3", 0, 1);
	check(r == MTP_RESPONSE_ACCESS_DENIED && !exists("koreader/settings/statistics.sqlite3"), "nothing else in koreader/settings either");
	r = send_info(ctx, 0xFFFFFFFF, "extensions", 1, 0);
	check(r == MTP_RESPONSE_ACCESS_DENIED && !exists("extensions"), "no extensions/ folder");
	r = send_info(ctx, 0xFFFFFFFF, "update_kindle.bin", 0, 3);
	check(r == MTP_RESPONSE_ACCESS_DENIED && !strcmp(content("update_kindle.bin"), "original update"), "no .bin update package");
	r = send_info(ctx, docs, "settings.reader.lua", 0, 3);
	check(r == MTP_RESPONSE_ACCESS_DENIED && !exists("documents/settings.reader.lua"), "no .lua file");
	h = handle_of(ctx, kor, "koreader.sh");
	check(h && command(ctx, MTP_OPERATION_DELETE_OBJECT, 1, h, 0, 0) == MTP_RESPONSE_OBJECT_WRITE_PROTECTED
	      && exists("koreader/koreader.sh"), "deleting koreader/koreader.sh is refused");
	check(command(ctx, MTP_OPERATION_DELETE_OBJECT, 1, kor, 0, 0) == MTP_RESPONSE_OBJECT_WRITE_PROTECTED
	      && exists("koreader/koreader.sh"), "deleting koreader/ is refused");
	h = handle_of(ctx, 0, "a.epub");
	check(h && rename_to(ctx, h, "update.bin") == MTP_RESPONSE_OBJECT_WRITE_PROTECTED && exists("a.epub") && !exists("update.bin"),
	      "renaming a file into a protected name is refused");

	printf("%s\n", fails ? "SOME FAILED" : "all passed");
	return fails ? 1 : 0;
}
