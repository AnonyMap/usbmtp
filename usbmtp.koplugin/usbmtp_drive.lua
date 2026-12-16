--[[
usbmtp_drive: the "USB drive" mode's files.

The drive is a disk image in KOReader's folder (never in documents/, and never
inside the plugin, which updates replace). The computer sees it as a plain USB
stick called TO KINDLE, which every OS can write to with no extra app; the
Kindle's own storage stays mounted here the whole time, so KOReader keeps
running. After the computer ejects it, import() copies what's on it into
documents/ and wipe() retires the image. The next session starts with zeros.

  Drive.create(path)        -> true | nil, err   (SIZE_MB, formatted; takes a while)
  Drive.pending(path)       -> number of files on the drive not yet added (or nil, err)
  Drive.import(path, opts)  -> result | nil, err [, "dirty"]
        result = { added = {us paths}, same = n, empty = n, skipped = n, owned = n,
                   failed = { {name=, err=} } }
        owned: .lua files and .sdr folders, which are never copied (KOReader runs/reads them)
        "dirty": the computer didn't eject it, so nothing was touched; the books
        wait on the drive until it's ejected properly
        opts.free_space(dir)          bytes available (default: util.diskUsage)
  Drive.wipe(path), Drive.erase(path)
]]

local Fat = require("usbmtp_fat")
local ffi = require("ffi")
require("ffi/posix_h")
local function newHash()
    return require("ffi/sha2").sha256()
end
local lfs = require("libs/libkoreader-lfs")

local Drive = {
    IMAGE = "/mnt/base-us/koreader/usbmtp-drive.img", -- base-us: the kernel must not go through Amazon's FUSE layer
    BOOKS = "/mnt/base-us/documents",
    MB = 1024 * 1024,
    SIZE_MB = 256,
}

-- KOReader knows files by their /mnt/us path.
function Drive.usPath(p)
    return (p:gsub("^/mnt/base%-us/", "/mnt/us/"))
end

local function mkdirs(dir)
    if lfs.attributes(dir, "mode") == "directory" then return true end
    local path = ""
    for part in dir:gmatch("[^/]+") do
        path = path .. "/" .. part
        if lfs.attributes(path, "mode") ~= "directory" then
            local ok, err = lfs.mkdir(path)
            if not ok and lfs.attributes(path, "mode") ~= "directory" then return nil, err end
        end
    end
    return true
end

local function defaultFreeSpace(dir)
    local ok, util = pcall(require, "util")
    if not ok or not util.diskUsage then return nil end
    local u = util.diskUsage(dir)
    return u and u.available
end

function Drive.size(path)
    return lfs.attributes(path, "size")
end

-- Zeros first (vfat on this kernel can't make a large file any other way), then
-- the filesystem; renamed into place only when complete.
function Drive.create(path, free_space)
    local mb = Drive.SIZE_MB
    local dir = path:match("^(.*)/[^/]+$")
    local ok, err = mkdirs(dir)
    if not ok then return nil, err end
    local avail = (free_space or defaultFreeSpace)(dir)
    if avail and avail < (mb + 32) * Drive.MB then
        return nil, string.format("not enough space on the Kindle (%d MB needed, %d MB free)",
                                  mb + 32, math.floor(avail / Drive.MB))
    end
    -- Never reuse the retry record from an old or manually removed image.
    local journal = path .. ".imported"
    if lfs.attributes(journal) and not os.remove(journal) then return nil, "cannot clear old import record" end
    local tmp = path .. ".part"
    local f
    f, err = io.open(tmp, "wb")
    if not f then return nil, err end
    local zero = string.rep("\0", Drive.MB)
    for _ = 1, mb do
        if not f:write(zero) then f:close(); os.remove(tmp); return nil, "write failed (Kindle full?)" end
    end
    ok = f:close()
    if ok then ok, err = Fat.format(tmp) end
    if ok then ok, err = os.rename(tmp, path) end
    if not ok then os.remove(tmp); return nil, err or "write failed (Kindle full?)" end
    return true
end


-- vfat drops trailing dots and spaces from names it stores ("x.lua." is saved
-- as "x.lua"), so names are judged, and written, the way they'll end up.
local function vfatName(name)
    return (name:gsub("[%. ]+$", ""))
end

-- KOReader's own files: it runs the Lua in settings and in each book's .sdr
-- folder, and an old .sdr would replace a book's reading progress and
-- highlights. A drive, whoever wrote it, never supplies these.
local function koreaderOwned(rel)
    for part in rel:gmatch("[^/]+") do
        local l = part:lower()
        if l:match("%.sdr$") or l:match("%.lua$") then return true end
    end
    return false
end

-- The retry record describes the source, so a Kindle-side edit or deletion is
-- respected. A same-size correction on the drive is a different source.
local function importedListPath(path) return path .. ".imported" end

local function readImported(path)
    local done = {}
    local f = io.open(importedListPath(path), "r")
    if f then
        for line in f:lines() do
            local digest, rel = line:match("^(%x+)\t(.+)$")
            if digest and #digest == 64 then done[rel] = digest end
        end
        f:close()
    end
    return done
end

local function digest(vol, file)
    local hash = newHash()
    local ok, err = vol:stream(file, hash)
    if not ok then return nil, err end
    return hash()
end

function Drive.pending(path)
    if not Drive.size(path) then return 0 end
    local vol, err = Fat.open(path)
    if not vol then return nil, err end
    local list, why = vol:list()
    if not list then vol:close(); return nil, why end
    local done, n = readImported(path), 0
    for _, file in ipairs(list) do
        if not done[file.path] or done[file.path] ~= digest(vol, file) then n = n + 1 end
    end
    vol:close()
    return n
end

-- Flush both file contents and the directory entries that make them reachable.
function Drive.sync(path)
    local fd = ffi.C.open(path, ffi.C.O_RDONLY)
    if fd < 0 then return nil, "could not reopen " .. path end
    local ok = ffi.C.fsync(fd) == 0
    if ffi.C.close(fd) ~= 0 or not ok then return nil, "could not sync " .. path end
    return true
end

local function syncBook(dest)
    while dest do
        local ok, err = Drive.sync(dest)
        if not ok then return nil, err end
        if dest == Drive.BOOKS then return Drive.sync(dest:match("^(.*)/")) end
        dest = dest:match("^(.+)/[^/]+$")
    end
    return true
end

local function matches(vol, file, dest)
    local f = io.open(dest, "rb")
    if not f then return false end
    local hash = newHash()
    local ok = vol:stream(file, function(data)
        if f:read(#data) ~= data then return false end
        hash(data)
        return true
    end)
    f:close()
    return ok and hash() or nil
end

function Drive.import(path, opts)
    opts = opts or {}
    local vol, err = Fat.open(path)
    if not vol then return nil, err end
    if vol:dirty() then
        vol:close()
        return nil, "the drive wasn't ejected on the computer", "dirty"
    end
    local list, skipped = vol:list()
    if not list then vol:close(); return nil, skipped end
    local done, taken = readImported(path), {}
    local result = { added = {}, same = 0, empty = 0, skipped = skipped or 0, owned = 0, failed = {} }
    local logpath = importedListPath(path)
    local log, logerr = io.open(logpath, "a")
    if not log then vol:close(); return nil, logerr end
    local freeSpace = opts.free_space or defaultFreeSpace

    local function importOne(file, index)
        local parts = {}
        for part in file.path:gmatch("[^/]+") do
            local clean = vfatName(part)
            if clean == "" then return nil, "unusable filename" end
            parts[#parts + 1] = clean
        end
        local rel = table.concat(parts, "/"):gsub("^[Dd][Oo][Cc][Uu][Mm][Ee][Nn][Tt][Ss]/", "")
        if koreaderOwned(rel) then return "owned" end
        if file.size == 0 then return "empty" end
        if done[file.path] and done[file.path] == digest(vol, file) then return "same" end

        local base = Drive.BOOKS .. "/" .. rel
        local dir = base:match("^(.*)/[^/]+$")
        local ok, why = mkdirs(dir)
        if not ok then return nil, why end
        local dest, n, sum = base, 1, nil
        while true do
            local existing = lfs.attributes(dest)
            if existing and existing.mode ~= "file" then return nil, "a folder of that name is in the way" end
            if not taken[dest:lower()] then
                if not existing then break end
                if existing.size == file.size then
                    sum = matches(vol, file, dest)
                    if sum then break end
                end
            end
            n = n + 1
            local stem, ext = base:match("^(.*)(%.[^./]+)$")
            dest = (stem or base) .. " (" .. n .. ")" .. (ext or "")
        end
        taken[dest:lower()] = true
        local status = sum and "same" or "added"
        if not sum then
            local avail = freeSpace(dir)
            if avail and avail < file.size + 8 * Drive.MB then return nil, "not enough space on the Kindle" end
            local tmp = dir .. "/.usbmtp-part-" .. index
            while lfs.attributes(tmp) do
                index = index + 1
                tmp = dir .. "/.usbmtp-part-" .. index
            end
            local hash = newHash()
            ok, why = vol:extract(file, tmp, hash)
            if not ok then return nil, why end
            sum = hash()
            if lfs.attributes(dest) then os.remove(tmp); return nil, "destination changed during import" end
            ok, why = os.rename(tmp, dest)
            if not ok then os.remove(tmp); return nil, why end
        end
        ok, why = syncBook(dest)
        if not ok then return nil, why end
        if not log:write(sum, "\t", file.path, "\n") or not log:flush() then
            return nil, "could not record import"
        end
        return status, dest
    end

    for i, file in ipairs(list) do
        local status, value = importOne(file, i)
        if status == "added" then
            result.added[#result.added + 1] = Drive.usPath(value)
        elseif status then
            result[status] = result[status] + 1
        else
            result.failed[#result.failed + 1] = { name = file.path, err = tostring(value) }
        end
    end
    vol:close()
    if not log:close() or not Drive.sync(logpath) then
        result.failed[#result.failed + 1] = { name = "Import log", err = "could not save import record" }
    end
    table.sort(result.added)
    return result
end

-- A quick format leaves previous books readable through raw USB sectors.
-- Retire the entire image. Drive.create writes zeros before the next export.
function Drive.wipe(path)
    local ok, err = os.remove(path)
    if not ok then return nil, err end
    os.remove(importedListPath(path))
    return Drive.sync(path:match("^(.*)/"))
end

function Drive.erase(path)
    os.remove(path .. ".part")
    return Drive.wipe(path)
end

return Drive
