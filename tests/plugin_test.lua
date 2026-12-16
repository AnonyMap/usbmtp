local function note(s) print("  ["..s.."]") end
local tasks, shown = {}, {}
local UIManager = {}
function UIManager:scheduleIn(_, f) tasks[#tasks+1] = f end
function UIManager:nextTick(f) tasks[#tasks+1] = f end
function UIManager:unschedule(f) for i=#tasks,1,-1 do if tasks[i]==f then table.remove(tasks,i) end end end
local starts = 0
function UIManager:show(w) shown[#shown+1]=w; if (w.text or ""):find("^Starting USB file transfer") then starts = starts + 1 end; note("show "..w.kind.." "..((w.text or w.title or ""):gsub("\n+"," | "):sub(1,140))) end
function UIManager:close(w) for i=#shown,1,-1 do if shown[i]==w then table.remove(shown,i) end end end
function UIManager:forceRePaint() end
function UIManager:askForRestart(msg) UIManager.restart_msg = msg end
function UIManager:restartKOReader() UIManager.restarted = true end
function UIManager:flushSettings() local R = package.loaded["apps/reader/readerui"]; if R and R.instance then R.instance:saveSettings() end end
function UIManager:getTopmostVisibleWidget() return shown[#shown] end
local function runTasks(n) for _=1,(n or 1) do local t = tasks; tasks = {}; for _,f in ipairs(t) do f() end end end
local function widget(kind) return { new = function(_, o) o = o or {}; o.kind = kind; o.text = o.text or o.title; return o end } end
local settings = {}
G_reader_settings = { isTrue=function(_,k) return settings[k]==true end,
  flipNilOrFalse=function(_,k) settings[k] = not settings[k] end, saveSetting=function(_,k,v) settings[k]=v end,
  readSetting=function(_,k) return settings[k] end,
  nilOrTrue=function(_,k) return settings[k] == nil or settings[k] == true end,
  flipNilOrTrue=function(_,k) if settings[k] == nil or settings[k] == true then settings[k] = false else settings[k] = nil end end }
local broadcasts = {}
function UIManager:broadcastEvent(ev) broadcasts[#broadcasts+1] = ev.name end
local notes = {}
local exited = 0
local inhibited = 0
local Device = { isKindle=function() return true end, exit=function() exited = exited + 1 end,
  input = { inhibitInputUntil=function() inhibited = inhibited + 1 end } }
local capacity = 100
function Device:getPowerDevice() return { getCapacity=function() return capacity end } end
package.preload["device"] = function() return Device end
package.preload["ui/widget/confirmbox"] = function() return widget("ConfirmBox") end
package.preload["ui/widget/buttondialog"] = function() return widget("ButtonDialog") end
package.preload["document/documentregistry"] = function() return { hasProvider=function(_, f)
  return f:lower():match("%.epub$") or f:lower():match("%.pdf$") or f:lower():match("%.jpg$") or f:lower():match("%.azw3$") or f:lower():match("%.cbz$") end } end
local opened = {}
package.preload["apps/filemanager/filemanagerutil"] = function() return { openFile=function(ui, file, _, no_dialog)
  opened[#opened+1] = { ui = ui, file = file, no_dialog = no_dialog } end } end
package.preload["ui/widget/infomessage"] = function() return widget("InfoMessage") end
package.preload["ui/widget/textviewer"] = function() return widget("TextViewer") end
package.preload["ui/widget/notification"] = function() return { SOURCE_ALWAYS_SHOW=0x8000,
  notify=function(_, t) notes[#notes+1]=t; note("notify "..t) end } end
package.preload["ui/event"] = function() return { new=function(_, name) return { name=name } end } end
package.path = assert(os.getenv("KOREADER_BASE"), "set KOREADER_BASE") .. "/?.lua;" .. package.path
require("ffi").libc = "gnu"
package.preload["dispatcher"] = function() return { registerAction=function() end } end
package.preload["datastorage"] = function() return { getDataDir=function() return "/tmp/kmtp-test/fake/koreader" end } end
local wifi_off_calls = 0
package.preload["ui/network/manager"] = function() return { runWhenOnline=function(_, cb) cb() end,
  afterWifiAction=function() wifi_off_calls = wifi_off_calls + 1 end } end
package.preload["ffi/util"] = function() return { template=function(fmt, ...) local a = {...}; return (fmt:gsub("%%(%d)", function(i) return tostring(a[tonumber(i)]) end)) end } end
-- Stand-in updater: scripted results, records calls
local FakeUpdater = { calls = {} }
function FakeUpdater.check(cur) FakeUpdater.calls[#FakeUpdater.calls+1] = "check "..cur; return FakeUpdater.next_check, FakeUpdater.next_err end
function FakeUpdater.install(info, root) FakeUpdater.calls[#FakeUpdater.calls+1] = "install "..info.version.." "..root; return FakeUpdater.next_install, FakeUpdater.next_install_err end
package.preload["usbmtp_updater"] = function()
  -- Real helpers, scripted network/install.
  local real = dofile("/tmp/kmtp-test/plugin/usbmtp.koplugin/usbmtp_updater.lua")
  FakeUpdater.shortNotes = real.shortNotes
  FakeUpdater.cleanupAfterUpdate = function() end
  return FakeUpdater
end
package.preload["pluginshare"] = function() return {} end
package.preload["ui/uimanager"] = function() return UIManager end
package.preload["logger"] = function() local n=function() end; return {info=n,warn=n,dbg=n,err=n} end
package.preload["gettext"] = function() return function(s) return s end end
package.preload["libs/libkoreader-lfs"] = function() return require("lfs") end
-- Like KOReader's PluginLoader: the plugin's own modules are found next to main.lua.
package.path = "/tmp/kmtp-test/plugin/usbmtp.koplugin/?.lua;" .. package.path
package.preload["ui/widget/container/widgetcontainer"] = function()
  local WC = {}; function WC:extend(o) o = o or {}; setmetatable(o,{__index=self}); o.__index=o
    function o:new(i) i = i or {}; setmetatable(i, self); if i.init then i:init() end; return i end; return o end
  return WC end
-- Fake FileManager / ReaderUI
local refreshed = 0
package.loaded["apps/filemanager/filemanager"] = { instance = { onRefresh=function() refreshed = refreshed+1 end } }
local saved, homed = 0, 0
local edited_at_close
local ReaderUI = { instance = nil }
package.loaded["apps/reader/readerui"] = ReaderUI
local BOOK = "/tmp/kmtp-test/fake/book.epub"
local function openBook()
  if ReaderUI.instance then UIManager:close(ReaderUI.instance) end
  os.execute("echo epubdata > "..BOOK)
  local r
  r = { kind="ReaderUI", document = { file = BOOK }, saveSettings=function() saved = saved+1 end,
    handleEvent=function() end,
    onHome=function() edited_at_close = r.document.is_edited; homed = homed+1; UIManager:close(r); ReaderUI.instance = nil end }
  ReaderUI.instance = r
  table.insert(shown, 1, r)   -- the reader sits at the bottom of the window stack
end

local Plugin = dofile("/tmp/kmtp-test/plugin/usbmtp.koplugin/main.lua")
Plugin.path = "/tmp/kmtp-test/plugin/usbmtp.koplugin"
local menu_items = {}
local function mkui(doc) return { menu = { registerToMainMenu=function(_, p) p:addToMainMenu(menu_items) end }, document=doc } end
local function udc(s) local f=io.open("/sys/class/udc/ci_hdrc.0/state","w"); f:write(s.."\n"); f:close() end
local fake_pid -- (only the current daemon's: a stale one could match a recycled pid)
local function fakeProcStat(state)
  local pid = io.open("/var/tmp/kmtp/umtprd.pid"):read("*l")
  if fake_pid and fake_pid ~= pid then os.execute("rm -rf /proc/"..fake_pid) end
  fake_pid = pid
  os.execute("mkdir -p /proc/"..pid); local f=io.open("/proc/"..pid.."/stat","w"); f:write(pid.." (umtprd) "..state.." 1 1\n"); f:close() end
local function modules() local f=io.open("/proc/modules"); local s=f:read("*a"); f:close(); return (s:gsub(" [^\n]*",""):gsub("\n"," ")) end
local function top() return shown[#shown] end
local pass, fail = 0, 0
local function check(c, m) if c then pass=pass+1 else fail=fail+1 end; print((c and "PASS " or "FAIL ")..m) end
local function startNow() menu_items.usbmtp.sub_item_table[1].callback(); fakeProcStat("S") end
local Ctl = Plugin._controller
local V = (io.open("/tmp/kmtp-test/plugin/usbmtp.koplugin/mtp/VERSION"):read("*l"):gsub("%s", ""))
local NEXT = (function() local a, b = V:match("^(%d+)%.(%d+)"); return a .. "." .. (tonumber(b) + 1) end)()
local function esc(x) return (x:gsub("%p", "%%%0")) end

print("== A. start from inside a book")
openBook(); udc("not attached")
local rp = Plugin:new{ ui = mkui(ReaderUI.instance.document) }
startNow()
check(saved == 1, "book's settings saved exactly once before sharing")
check(top().flush_events_on_show == true, "taps made during start are flushed")
check(top().kind=="ConfirmBox" and top().dismissable==false and top().ok_text=="Hide" and top().cancel_text=="Stop", "dialog with Hide + Stop")
check(modules():find("usb_f_fs") ~= nil, "MTP gadget up")
local PS = require("pluginshare")
check(PS.pause_auto_suspend == true and PS.keepalive == true, "kept awake while sharing (AutoSuspend paused, and its Kindle timer left alone)")

local wp = io.open("/var/tmp/kmtp/watcher.pid"); check(wp ~= nil, "crash watcher started with KOReader's pid"); if wp then wp:close() end

local about
for _, it in ipairs(menu_items.usbmtp.sub_item_table) do
  if it.text_func and it.text_func():find("^About") then about = it end
end
check(about and about.text_func() == "About (v" .. V .. ")", "About shows the installed version")

print("== B. Hide, then computer connects")
local d = top(); UIManager:close(d); d.ok_callback()
check(Ctl.hidden and Ctl.dialog == nil, "dialog hidden, still active")
check(notes[#notes]:find("still on"), "told how to stop later")
udc("configured"); runTasks()
check(notes[#notes]:find("Computer connected"), "connection shown as notification while hidden")
check(Ctl.dialog == nil and not (top() and top().kind=="ConfirmBox"), "dialog not forced back while hidden")

print("== C. computer overwrites the open book (with a dictionary popup open)")
local popup = { kind="DictQuickLookup", text="popup" }; UIManager:show(popup)
ReaderUI.instance.document.is_edited = true -- e.g. a highlight made meanwhile
os.execute("echo 'newer version of the book' >> "..BOOK); runTasks(); runTasks()
check(homed == 1 and ReaderUI.instance == nil, "book closed back to file browser")
check(edited_at_close == false, "closed without writing the old copy back over the new one")
local still = false; for _, w in ipairs(shown) do if w == popup then still = true end end
check(not still, "popup above the reader closed before the book")
check(top().kind=="InfoMessage" and top().text:find("changed from the computer"), "explained why")
check(Ctl.active, "transfer keeps running")

print("== D. book opened during transfer, then deleted while dialog showing")
openBook()
local rp2 = Plugin:new{ ui = mkui(ReaderUI.instance.document) }
rp2:onReaderReady(); runTasks()       -- hidden -> stays hidden
check(Ctl.dialog == nil, "opening a book while hidden doesn't nag")
menu_items.usbmtp.sub_item_table[1].callback()   -- "Show transfer / Stop"
check(top().kind=="ConfirmBox" and Ctl.dialog ~= nil, "menu re-shows dialog")
os.remove(BOOK); runTasks(); runTasks()
check(homed == 2, "deleted book closed")
check(Ctl.dialog ~= nil, "dialog restored on top of file browser")
check(shown[#shown].kind=="InfoMessage" and shown[#shown].text:find("deleted"), "explained deletion")

print("== E0. computer goes to sleep / re-enumerates: keep going")
udc("suspended"); runTasks(); runTasks(); runTasks()
udc("addressed"); runTasks(); runTasks()
check(Ctl.active, "suspended/addressed states don't count as unplug")
udc("configured"); runTasks()

print("== E. unplug from inside a book auto-stops")
openBook(); Ctl:rememberOpenBook(); udc("not attached"); runTasks(); runTasks()
check(not Ctl.active and modules():find("g_mass_storage"), "stopped, stock driver back")
check(ReaderUI.instance ~= nil, "book left open")
check(not PS.pause_auto_suspend and not PS.keepalive, "keep-awake undone after stopping")

print("== F. KOReader exits while sharing (from a book)")
startNow(); Device.exit(Device)
check(exited == 1 and not Ctl.active and modules():find("g_mass_storage") and not modules():find("usb_f_fs"), "stopped on exit, then real exit ran")

print("== G. prompt on plug-in from inside a book")
settings.usbmtp_prompt_on_plug = true; udc("not attached"); rp2:onCharging(); runTasks(2); udc("configured"); runTasks()
check(top().kind=="ConfirmBox" and top().text:find("Computer detected"), "offered from inside the book")
local pr = top(); UIManager:close(pr); pr.ok_callback(); runTasks(); fakeProcStat("S") -- (a ConfirmBox closes itself first)
check(Ctl.active, "started from the prompt")
Ctl:stop()
local function promptsShown() local n = 0; for _, x in ipairs(shown) do if (x.text or ""):find("^Computer detected") then n = n + 1 end end; return n end
udc("not attached"); rp2:onCharging(); runTasks(2); udc("configured"); runTasks()
udc("not attached"); rp2:onCharging(); runTasks(2); udc("configured"); runTasks()
check(promptsShown() == 1, "plugged in twice: one prompt, not two stacked")
PS.keepalive = true -- the KeepAlive plugin is on
startNow()
check(promptsShown() == 0 and Ctl.active, "started from the menu instead: the prompt goes")
Ctl:stop()
check(PS.keepalive == true, "KeepAlive's own setting is left as it was")
PS.keepalive = nil
udc("not attached"); rp2:onCharging(); runTasks(2); udc("configured"); runTasks()
check(promptsShown() == 1, "prompt again")
udc("not attached"); rp2:onNotCharging()
check(promptsShown() == 0, "unplugged: the prompt goes")

print("== H. charger is ignored")
udc("powered"); local n = #shown; rp2:onCharging(); runTasks(20)
check(#shown == n, "no prompt")

print("== I. daemon death / sleep / start failure")
startNow(); fakeProcStat("Z"); runTasks()
check(top().text:find("stopped unexpectedly") and not Ctl.active, "daemon death handled")
startNow(); rp2:onSuspend(); check(not Ctl.active, "stopped on sleep")
rp2:onResume(); runTasks(); check(top().text:find("went to sleep"), "told after wake")
os.execute("touch /tmp/kmtp-test/fake/umtprd_fail"); Ctl:start()
check(top().text:find("Could not start") and top().text:find("umtprd exited"), "start failure explained")
check(modules():find("g_mass_storage"), "rolled back")
os.remove("/tmp/kmtp-test/fake/umtprd_fail")

print("== J. crash recovery")
os.execute("mkdir -p /var/tmp/kmtp && echo STARTED=1 > /var/tmp/kmtp/state")
local P2 = dofile("/tmp/kmtp-test/plugin/usbmtp.koplugin/main.lua"); P2.path = Plugin.path
P2:new{ ui = mkui(nil) }; runTasks()
check(top().text:find("left running"), "offers cleanup")
top().ok_callback(); check(top().text:find("Safe to unplug"), "cleanup ran")

print("== K. stock driver can't be restored after a failed start")
os.execute("touch /tmp/kmtp-test/fake/umtprd_fail /tmp/kmtp-test/fake/fail_insmod_g_mass_storage")
Ctl:start()
check(top().text:find("umtprd exited during startup") and top().text:find("could not be restored"), "says the real cause AND that a reboot is needed")
os.remove("/tmp/kmtp-test/fake/umtprd_fail")
print("== L. retry after restore failure keeps working")
local P3 = dofile("/tmp/kmtp-test/plugin/usbmtp.koplugin/main.lua"); P3.path = Plugin.path
P3:new{ ui = mkui(nil) }; runTasks()
check(top().text:find("left running"), "state kept, so cleanup is offered again")
os.remove("/tmp/kmtp-test/fake/fail_insmod_g_mass_storage")
top().ok_callback()
check(top().text:find("Safe to unplug") and modules():find("g_mass_storage"), "retry restored stock USB")
print("== M. check for updates")
local function menuItem(label)
  for _, it in ipairs(menu_items.usbmtp.sub_item_table) do
    local t = it.text or (it.text_func and it.text_func())
    if t == label or t:sub(1, #label + 2) == label .. " (" then return it end
  end
end
local upd = menuItem("Check for updates")
check(upd ~= nil, "menu has Check for updates")
-- Scenarios J/L reloaded the plugin module; the menu now belongs to the newest copy.
local CtlM = P3._controller
startNow(); FakeUpdater.calls = {}
upd.callback()
check(#FakeUpdater.calls == 0 and top().text:find("Stop the USB file transfer first"), "refuses while a transfer is running")
CtlM:stop()
os.execute("mkdir -p /var/tmp/kmtp && echo STARTED=1 > /var/tmp/kmtp/state")
upd.callback()
check(top().text:find("Stop the USB file transfer first"), "refuses while a session it didn't start is running")
os.remove("/var/tmp/kmtp/state")
FakeUpdater.next_check = { newer = false, version = V }
local w0 = wifi_off_calls
upd.callback()
check(top().text:find("You have the latest version %(v" .. esc(V) .. "%)"), "says up to date")
check(wifi_off_calls == w0 + 1, "hands Wi-Fi back (user's after-Wi-Fi setting)")
FakeUpdater.next_check, FakeUpdater.next_err = nil, "Could not reach GitHub: timeout"
upd.callback()
check(top().text:find("Could not reach GitHub"), "shows network errors")
FakeUpdater.next_check = { newer = true, version = NEXT, notes = "Faster stop." }
upd.callback()
check(top().kind == "ConfirmBox" and top().text:find("Version " .. esc(NEXT) .. " is available %(you have " .. esc(V) .. "%)") and top().text:find("Faster stop."), "offers the update with notes")
check(top().flush_events_on_show == true, "taps made while checking can't press Install")
FakeUpdater.next_install, FakeUpdater.next_install_err = nil, "Checksum mismatch (download corrupted?). Nothing was changed."
top().ok_callback()
check(top().text:find("Update failed.") and top().text:find("Checksum mismatch"), "explains a failed install")
check(not CtlM.update_pending, "a failed install doesn't lock anything")
upd.callback()
FakeUpdater.next_install = true
top().ok_callback()
check(FakeUpdater.calls[#FakeUpdater.calls]:find("^install " .. esc(NEXT) .. " .*/usbmtp.koplugin$"), "installs into the plugin folder")
check(top().kind == "ConfirmBox" and top().text:find("Updated to v" .. esc(NEXT)) and top().flush_events_on_show, "offers a restart (taps flushed)")
top().cancel_callback = top().cancel_callback or function() end
UIManager:close(top()) -- "Later"
menuItem("Start USB file transfer").callback()
check(not CtlM.active and top().text:find("Restart KOReader to finish updating"), "Start waits for the restart (old code + new scripts never mix)")
upd.callback()
check(top().text:find("Updated to v"), "Check for updates offers the restart again instead of re-downloading")
top().ok_callback()
check(UIManager.restarted, "Restart now restarts KOReader")
CtlM.update_pending = nil

print("== N. what happens when plugged into a computer")
CtlM = P3._controller
CtlM.active = false
settings.usbmtp_on_plug = nil; settings.usbmtp_prompt_on_plug = true
local plugItem
for _, it in ipairs(menu_items.usbmtp.sub_item_table) do
  if it.text_func and it.text_func():find("^When plugged into a computer") then plugItem = it end
end
check(plugItem and plugItem.text_func():find("ask first"), "old 'ask' setting carries over")
settings.usbmtp_on_plug = "auto"; udc("not attached")
P3:new{ ui = mkui(nil) }  -- an instance to receive the event
CtlM:onCharging(); runTasks(2); udc("configured"); runTasks()
check(CtlM.active and top().kind == "ConfirmBox" and top().cancel_text == "Stop", "auto: starts with no prompt")
fakeProcStat("S"); CtlM:stop()
settings.usbmtp_on_plug = "off"; udc("not attached"); local n0 = #shown
CtlM:onCharging(); runTasks(2); udc("configured"); runTasks(20)
check(not CtlM.active and #shown == n0, "off: does nothing")
settings.usbmtp_on_plug = "auto"; udc("not attached"); CtlM:onCharging(); runTasks()
plugItem.sub_item_table[3].callback(); udc("configured"); runTasks(3)
check(not CtlM.active, "changing to Do nothing cancels a pending automatic start")
settings.usbmtp_on_plug = nil; settings.usbmtp_prompt_on_plug = nil

print("== O. new books are listed after Stop")
os.execute("mkdir -p /mnt/base-us/documents/Old.sdr && echo old > /mnt/base-us/documents/Old.epub && touch -d '2 days ago' /mnt/base-us/documents/Old.epub")
local O = menuItem("Start USB file transfer"); O.callback(); fakeProcStat("S")
os.execute("sleep 1; mkdir -p '/mnt/base-us/documents/Sci-Fi' && echo new > '/mnt/base-us/documents/Sci-Fi/Dune - Frank Herbert.epub'"
  .. " && echo meta > /mnt/base-us/documents/Old.sdr/metadata.epub.lua && echo x > /mnt/base-us/documents/.hidden")
os.execute("echo cal > /mnt/base-us/documents/metadata.calibre && echo jpg > /mnt/base-us/documents/cover.jpg")
local d = top(); UIManager:close(d); d.cancel_callback()
local function rowTexts(w) local t = {}; for _, r in ipairs(w.buttons or {}) do t[#t+1] = r[1].text end; return table.concat(t, " / ") end
check(top().kind == "ButtonDialog" and top().text:find("1 new book%(s%) on the Kindle") and top().text:find("Plus 2 other file"), "counts the new book, and other files separately")
check(rowTexts(top()) == "Open Dune - Frank Herbert.epub / Close", "an Open button for the book (not for metadata.calibre, nor a cover image KOReader could open)")
check(not rowTexts(top()):find("Old") and not rowTexts(top()):find("metadata") and not rowTexts(top()):find("hidden"), "skips old books, .sdr metadata and dot-files")
check(inhibited > 0, "taps made while stopping can't press Open")
local i0 = #shown
top().buttons[1][1].callback()
check(#opened == 1 and opened[1].file == "/mnt/us/documents/Sci-Fi/Dune - Frank Herbert.epub" and opened[1].no_dialog
  and opened[1].ui == (ReaderUI.instance or package.loaded["apps/filemanager/filemanager"].instance), "Open opens it from wherever we are")
check(#shown == i0 - 1, "and closes the message")
os.remove("/mnt/base-us/documents/metadata.calibre"); os.remove("/mnt/base-us/documents/cover.jpg")
check(io.open("/tmp/kmtp-test/plugin/usbmtp.koplugin/mtp/received.txt") == nil, "the list is deleted once shown (not shown again next time)")
O.callback(); fakeProcStat("S"); d = top(); UIManager:close(d); d.cancel_callback()
check(top().text:find("Safe to unplug") and not top().text:find("new file") and top().timeout == 4, "nothing new: plain message that times out")

openBook(); O.callback(); fakeProcStat("S")
ReaderUI.instance.document.is_edited = true
os.execute("echo replacement > " .. BOOK .. ".new && mv " .. BOOK .. ".new " .. BOOK)
CtlM.dialog.cancel_callback()
check(not ReaderUI.instance and edited_at_close == false, "manual Stop catches a replacement since the last poll")

print("== P. status-bar marker while sharing")
local footer_items = {}
local footer = { addAdditionalFooterContent=function(_, f) footer_items[#footer_items+1] = f end,
  removeAdditionalFooterContent=function(_, f) for i=#footer_items,1,-1 do if footer_items[i]==f then table.remove(footer_items,i) end end end }
openBook()
local readerP = P3:new{ ui = { menu = { registerToMainMenu=function() end }, document = ReaderUI.instance.document, view = { footer = footer } } }
readerP:onReaderReady()
check(#footer_items == 0, "no marker when not sharing")
O.callback(); fakeProcStat("S")
check(#footer_items == 1 and footer_items[1]() == "ᴍᴛᴘ", "marker shown while sharing")
d = top(); UIManager:close(d); d.cancel_callback()
check(#footer_items == 0, "marker removed after Stop (footer settings restored)")
settings.usbmtp_footer = false
O.callback(); fakeProcStat("S")
check(#footer_items == 0, "opt-out respected")
CtlM:stop(); settings.usbmtp_footer = nil
readerP:onCloseWidget()
check(CtlM.reader_plugin == nil, "reader closing clears its reference")

print("== Q. cable in but no computer ever connected, then unplugged")
O.callback(); fakeProcStat("S")
udc("powered"); runTasks()          -- a cable (charger, or a Mac with no MTP app)
check(CtlM.active, "keeps waiting while the cable is in")
udc("not attached"); runTasks(); runTasks()
check(not CtlM.active and top().text:find("cable was unplugged"), "stops when it's pulled, so the Kindle can sleep")

print("== R. nothing connects for 10 minutes")
O.callback(); fakeProcStat("S")
CtlM.started_at = os.time() - 601; runTasks()
check(not CtlM.active and top().text:find("No computer connected within 10 minutes"), "gives up after 10 minutes")

print("== S. stopping during sleep fails: reported on wake")
O.callback(); fakeProcStat("S")
os.execute("touch /tmp/kmtp-test/fake/fail_insmod_g_mass_storage")
local readerS = P3:new{ ui = mkui(nil) }
readerS:onSuspend()
os.remove("/tmp/kmtp-test/fake/fail_insmod_g_mass_storage")
readerS:onResume(); runTasks()
check(top().text:find("went to sleep") and top().text:find("Stock USB was not restored"), "tells the user stock USB needs a reboot")
check(top().timeout == nil, "and that message stays up")
P3._controller:stop() -- clean up (retries the restore)

print("== T. battery tops up with the cable in: not a plug-in")
CtlM = P3._controller
local function noPrompt() for _, w in ipairs(shown) do if w.text and w.text:find("Computer detected") then return false end end; return true end
local function clearShown() for i = #shown, 1, -1 do if shown[i].kind ~= "ReaderUI" then table.remove(shown, i) end end end
settings.usbmtp_on_plug = "ask"; clearShown()
udc("configured"); CtlM.plug_armed = false; CtlM.stopped_at = os.time() - 3600
CtlM:onNotCharging(); runTasks(6)   -- battery full: the cable stays in
check(CtlM.plug_armed == false, "a full battery isn't an unplug")
CtlM:onCharging(); runTasks(20)     -- charging resumes later
check(noPrompt() and not CtlM.active, "no prompt when charging resumes")
settings.usbmtp_on_plug = "auto"; local s0 = starts
CtlM:onCharging(); runTasks(20)
check(starts == s0, "and auto mode doesn't start sharing")

print("== U. Stop with the cable still in (auto mode): stays stopped")
O.callback(); fakeProcStat("S"); udc("configured"); runTasks()
d = top(); UIManager:close(d); d.cancel_callback()
local s1 = starts
udc("addressed"); CtlM:onCharging(); runTasks(2); udc("configured"); runTasks(20)
check(starts == s1, "the computer re-enumerating after Stop doesn't restart it")

print("== V. real unplug, then plug back in (event arrives after the computer connected)")
settings.usbmtp_on_plug = "ask"; clearShown()
udc("not attached"); CtlM:onNotCharging(); runTasks(6)
check(CtlM.plug_armed == true, "unplug seen")
udc("configured"); CtlM:onCharging(); runTasks(3)
check(not noPrompt(), "prompted")
clearShown()

print("== W. woke up with the cable still in: Start again")
O.callback(); fakeProcStat("S"); udc("configured"); runTasks()
local readerW = P3:new{ ui = mkui(nil) }
readerW:onSuspend(); readerW:onResume(); runTasks()
check(top().kind == "ButtonDialog" and top().text:find("went to sleep") and top().buttons[1][1].text == "Start again", "offers to start again")
top().buttons[1][1].callback(); fakeProcStat("S")
check(CtlM.active and top().cancel_text == "Stop", "Start again starts it")
CtlM:stop()
udc("not attached"); O.callback(); fakeProcStat("S"); readerW:onSuspend(); readerW:onResume(); runTasks()
check(top().kind == "InfoMessage" and top().timeout == 8, "cable out: plain message")
udc("not attached"); O.callback(); fakeProcStat("S"); readerW:onSuspend(); udc("powered"); readerW:onResume(); runTasks()
check(top().kind == "InfoMessage", "on a charger: no Start again (it would only wait for a computer)")

print("== X. many new books: first five get buttons")
O.callback(); fakeProcStat("S")
os.execute("sleep 1; for i in 1 2 3 4 5 6 7; do echo b > /mnt/base-us/documents/Book$i.epub; done")
d = top(); UIManager:close(d); d.cancel_callback()
check(top().text:find("7 new book%(s%)") and top().text:find("first 5") and #top().buttons == 6, "5 Open buttons + Close, rest pointed to the file browser")
top().buttons[6][1].callback()
check(top() == nil or top().kind ~= "ButtonDialog", "Close closes it")

print("== Y. plug-in bookkeeping edge cases")
capacity = 60; udc("configured"); CtlM.plug_armed = false
CtlM:onNotCharging()
check(CtlM.plug_armed == true, "charging stopped well below full: that was an unplug (even if the port lags)")
capacity = 99; CtlM.plug_armed = false
CtlM:onNotCharging()
check(CtlM.plug_armed == false, "at 99%: maybe just charge-complete, so not assumed")
CtlM:onCharging()                          -- quick re-plug while the check is pending
udc("not attached"); runTasks(6)          -- a stale reading must not re-arm
check(CtlM.plug_armed == false, "a pending unplug check is cancelled by the next plug-in")
capacity = 100
settings.usbmtp_on_plug = "off"; CtlM.plug_armed = true; udc("configured"); CtlM:onCharging()
check(CtlM.plug_armed == false, "with 'do nothing', a plug-in still counts as used (switching to auto later won't fire on a top-up)")
udc("not attached"); CtlM:onResume()
check(CtlM.plug_armed == true, "seeing the cable out on wake arms it")
CtlM.plug_armed = false; P3:new{ ui = mkui(nil) }
check(CtlM.plug_armed == true, "so does opening/closing a book")
settings.usbmtp_on_plug = nil

print("== Z. USB drive mode (Mac/Windows, no app)")
local Drive = require("usbmtp_drive")
local Fat0 = require("usbmtp_fat")
local IMG = Drive.IMAGE
local DOCS = "/mnt/base-us/documents"
-- os.execute: 0 in Lua 5.1 mode, true/"exit"/0 in a LuaJIT built with 5.2 compat
local function ran(a, _, c) if type(a) == "number" then return a == 0 end; return a == true and (c == nil or c == 0) end
local function sh0(cmd) return ran(os.execute("export MTOOLS_SKIP_CHECK=1 LANG=C.UTF-8; " .. cmd .. " >/dev/null 2>&1")) end
local function writef(p, c) local f = assert(io.open(p, "wb")); f:write(c); f:close() end
local function readf(p) local f = io.open(p, "rb"); if not f then return nil end; local c = f:read("*a"); f:close(); return c end
local function onDrive(name, content) -- the computer copies a file onto the drive
  writef("/tmp/kmtp-test/fake/src", content)
  assert(sh0(string.format("mcopy -o -i %s@@1M /tmp/kmtp-test/fake/src '::%s'", IMG, name)), "mcopy " .. name)
end
local function shareAgain()
  local prompt = top()
  check(not CtlM.active and prompt.ok_text == "Share again", "sharing an old image requires explicit approval")
  UIManager:close(prompt); prompt.ok_callback()
end
local function eject() writef(CtlM.lun, "\n") end -- what the kernel does when the computer ejects it
local function texts() local t = {}; for _, w in ipairs(shown) do t[#t+1] = w.text or "" end; return table.concat(t, " || ") end
local function buttonTexts(w) local t = {}; for _, r in ipairs(w.buttons or {}) do t[#t+1] = r[1].text end; return table.concat(t, " / ") end
CtlM = P3._controller
clearShown(); udc("not attached")
settings.usbmtp_mode = "drive"; Drive.SIZE_MB = 64 -- (256 MB on the Kindle; smaller keeps the tests quick)
check(menuItem("Start USB file transfer").text_func():find("%(USB drive%)"), "menu says which connection it'll use")
local preparing = false
local show0 = UIManager.show
UIManager.show = function(self, w) if (w.text or ""):find("^Preparing the USB drive") then preparing = true end; return show0(self, w) end
menuItem("Start USB file transfer").callback()
UIManager.show = show0
check(preparing, "first start prepares the drive (and says so)")
fakeProcStat = function() end -- (no MTP daemon in drive mode)
check(Drive.size(IMG) == 64 * 1024 * 1024 and Drive.pending(IMG) == 0, "a 64 MB empty FAT drive")
check(CtlM.active and CtlM.mode == "drive" and readf(CtlM.lun):find(IMG, 1, true), "then shares it")
check(top().kind == "ConfirmBox" and top().text:find("USB drive is on") and top().cancel_text == "Stop", "drive dialog")
udc("configured"); runTasks()
check(top().text:find('copy books onto the "TO KINDLE" drive, then eject it'), "connected: tells you what to do")

-- The computer: new books, a "documents" folder (stripped), Mac junk, a cover,
-- a book that's already here, and a newer copy of the open book.
writef(DOCS .. "/Same.epub", "same bytes"); writef(DOCS .. "/Open.epub", "old")
assert(sh0("mmd -i " .. IMG .. "@@1M ::documents ::documents/Sub ::.fseventsd"))
onDrive("Dune.epub", string.rep("D", 70000)); onDrive("documents/Sub/Two.pdf", "pdf")
onDrive(".fseventsd/junk", "x"); onDrive("._Dune.epub", "x"); onDrive("cover.jpg", "jpg")
onDrive("Same.epub", "same bytes"); onDrive("Open.epub", "new")
local homed0 = homed
local rO; rO = { kind = "ReaderUI", document = { file = "/mnt/us/documents/Open.epub" }, saveSettings = function() end,
  handleEvent = function() end, onHome = function() homed = homed + 1; UIManager:close(rO); ReaderUI.instance = nil end }
if ReaderUI.instance then UIManager:close(ReaderUI.instance) end
ReaderUI.instance = rO; table.insert(shown, 1, rO)
eject(); runTasks()
local lunNow = readf("/sys/devices/soc0/ci_hdrc.0/gadget/lun0/file")
check(not CtlM.active and modules():find("g_mass_storage") and (lunNow == "" or lunNow == "\n"),
      "ejecting on the computer stops it; stock driver back, exporting nothing")
check(readf(DOCS .. "/Dune.epub") == string.rep("D", 70000) and readf(DOCS .. "/Sub/Two.pdf") == "pdf", "books copied into documents/ (a dropped \"documents\" folder is merged)")
check(not readf(DOCS .. "/._Dune.epub") and not readf(DOCS .. "/.fseventsd/junk"), "Mac junk not copied")
check(readf(DOCS .. "/Open.epub") == "old" and readf(DOCS .. "/Open (2).epub") == "new" and homed == homed0,
      "a different edition gets its own file and leaves the open book alone")
check(not Drive.size(IMG), "no data from the previous image can be shared after import")
local leftovers = io.popen("find " .. DOCS .. " -name '.usbmtp-*'"):read("*a")
check(leftovers == "", "no temp files left behind")
check(Drive.pending(IMG) == 0, "drive emptied after a complete import")
local res = top()
check(res.kind == "ButtonDialog" and res.text:find("ejected on the computer") and res.text:find("3 new book%(s%)")
      and res.text:find("Plus 1 other file") and res.text:find("1 file%(s%) were already on the Kindle"), "summary: added / other / already there")
check(buttonTexts(res) == "Open Dune.epub / Open Open (2).epub / Open Two.pdf / Close", "Open buttons for the new books")
local o0 = #opened; res.buttons[1][1].callback()
check(#opened == o0 + 1 and opened[#opened].file == "/mnt/us/documents/Dune.epub", "Open uses the /mnt/us path")

print("== Z2. files left on the drive (KOReader exited before the computer ejected it)")
clearShown(); udc("not attached")
menuItem("Start USB file transfer").callback()
udc("configured"); runTasks()
onDrive("Later.epub", "later")
local ex0 = exited; Device.exit(Device)
check(exited == ex0 + 1 and not CtlM.active and Drive.pending(IMG) == 1, "exit stops at once; the book waits on the drive")
menuItem("Start USB file transfer").callback()
local privacy = top(); UIManager:close(privacy); privacy.cancel_callback()
check(not CtlM.active and Drive.pending(IMG) == 1, "cancelling re-share keeps private books offline")
menuItem("Start USB file transfer").callback(); shareAgain()
eject(); runTasks()
check(readf(DOCS .. "/Later.epub") == "later" and Drive.pending(IMG) == 0, "and adds it on eject")

print("== Z3. asleep mid-session: import on wake")
clearShown(); udc("not attached")
menuItem("Start USB file transfer").callback(); udc("configured"); runTasks()
onDrive("Night.epub", "night")
local rz = P3:new{ ui = mkui(nil) }
rz:onSuspend()
check(not CtlM.active and Drive.pending(IMG) == 1, "sleep stops it without touching the drive")
rz:onResume(); runTasks()
check(top().text:find("went to sleep") and top().text:find("1 new book") and readf(DOCS .. "/Night.epub") == "night", "wake: imported and reported")
check(top().buttons[1][1].text == "Start again", "computer still connected: Start again offered")
UIManager:close(top())

clearShown(); CtlM:start(); onDrive("Wake.epub", "queued")
rz:onSuspend(); rz:onResume()
CtlM:start(); shareAgain(); runTasks()
check(CtlM.active and Drive.pending(IMG) == 1 and not readf(DOCS .. "/Wake.epub"), "old wake callback leaves the active drive intact")
eject(); runTasks()
check(readf(DOCS .. "/Wake.epub") == "queued", "new session imports on its own eject")

print("== Z4. the computer reformatted the drive")
clearShown(); udc("not attached")
menuItem("Start USB file transfer").callback(); udc("configured"); runTasks()
local h = io.open(IMG, "r+b"); h:write(string.rep("\0", 512)); h:seek("set", 1024 * 1024); h:write("\235\118\144EXFAT   " .. string.rep("\0", 499) .. "\85\170"); h:close()
eject(); runTasks()
check(top().text:find("Couldn't read the USB drive") and top().text:find("Erase the USB drive"), "reported, with the way out")
check(Drive.size(IMG) == 64 * 1024 * 1024, "drive left alone")
local conn
for _, it in ipairs(menu_items.usbmtp.sub_item_table) do if it.text_func and it.text_func():find("^Connection: ") then conn = it end end
local erase
for _, it in ipairs(conn.sub_item_table) do if it.text_func and it.text_func():find("^Erase") then erase = it end end
check(erase and erase.text_func() == "Erase the USB drive (frees 64 MB)" and erase.enabled_func(), "Erase offered, with the space it frees")
erase.callback()
check(top().kind == "ConfirmBox" and top().text:find("can't be read"), "unreadable drive: asks before erasing")
top().ok_callback()
check(not Drive.size(IMG), "erased")

print("== Z6. one file can't be copied: the rest are, and the drive keeps everything")
clearShown(); udc("not attached")
menuItem("Start USB file transfer").callback()
udc("configured"); runTasks()
os.execute("mkdir -p " .. DOCS .. "/Blocked.epub") -- a folder where the book should go
onDrive("Blocked.epub", "b"); onDrive("Fine.epub", "f")
eject(); runTasks()
check(readf(DOCS .. "/Fine.epub") == "f", "the other book is copied")
check(top().text:find("1 file%(s%) couldn't be copied") and top().text:find("Blocked.epub: a folder of that name is in the way"), "the failure is named, with why")
check(Drive.pending(IMG) == 1 and Fat0.open(IMG):list()[2], "drive not emptied (nothing lost); only the failed one counts as waiting")
os.execute("rmdir " .. DOCS .. "/Blocked.epub")
CtlM:start(); shareAgain(); udc("configured"); runTasks(); eject(); runTasks()
check(readf(DOCS .. "/Blocked.epub") == "b" and top().text:find("1 file%(s%) were already on the Kindle") and Drive.pending(IMG) == 0,
      "next time: the missing one is added, the other recognised as already there, drive emptied")

print("== Z7. not ejected on the computer: nothing imported until it is")
clearShown(); udc("not attached")
menuItem("Start USB file transfer").callback(); udc("configured"); runTasks()
writef(DOCS .. "/Keep.epub", "the good copy")
onDrive("Keep.epub", "NEWER"); onDrive("Fresh.epub", "fresh")
onDrive("Empty.epub", "")
writef(DOCS .. "/Whole.epub", "whole book"); onDrive("Whole.epub", "")
local long = string.rep("L", 240) .. ".epub"; onDrive(long, "long")
assert(sh0("mmd -i " .. IMG .. "@@1M ::documents")); onDrive("documents/Dup.epub", "one"); onDrive("DUP.epub", "two")
onDrive("Secret.epub", "s"); assert(sh0("mattrib -i " .. IMG .. "@@1M +h ::Secret.epub"))
local function mountedOnComputer(yes) -- the "clean" bit Windows/macOS clear while it's mounted
  local h = io.open(IMG, "r+b"); h:seek("set", 1024 * 1024 + 4 * 512 + 3); h:write(yes and "\127" or "\255"); h:close()
end
mountedOnComputer(true)
CtlM:stop()  -- tapped Stop without ejecting
check(Drive.pending(IMG) == 7 and readf(DOCS .. "/Keep.epub") == "the good copy" and not readf(DOCS .. "/Fresh.epub"), "nothing imported, nothing wiped")
local w = top()
check(w.kind == "ButtonDialog" and w.text:find("wasn't ejected") and w.text:find("still on the drive")
      and w.buttons[1][1].text == "Start again", "says why, and offers Start again to eject it properly")
w.buttons[1][1].callback(); shareAgain(); udc("configured"); runTasks()
check(CtlM.active, "started again")
mountedOnComputer(false); eject(); runTasks()  -- ejected properly this time
w = top()
check(readf(DOCS .. "/Fresh.epub") == "fresh" and readf(DOCS .. "/Keep.epub") == "the good copy" and readf(DOCS .. "/Keep (2).epub") == "NEWER" and Drive.pending(IMG) == 0, "then everything is added, drive emptied")
check(readf(DOCS .. "/Whole.epub") == "whole book" and not readf(DOCS .. "/Empty.epub") and w.text:find("2 empty file%(s%) were skipped"),
      "empty files never imported, never replace a book")
check(readf(DOCS .. "/" .. long) == "long", "a 245-character name imports (short temp names)")
check(readf(DOCS .. "/Dup.epub") and readf(DOCS .. "/DUP (2).epub") and readf(DOCS .. "/Dup.epub") ~= readf(DOCS .. "/DUP (2).epub"),
      "two files landing on one name (case-insensitively): the second gets (2)")
check(w.text:find("1 hidden file%(s%) were skipped"), "a hidden file is reported, not silently dropped")
-- (On the Kindle's vfat "dune2.epub" and "Dune2.epub" are one file; this tmpfs isn't, so the
-- file is stored under the drive's spelling and the book is open under the other.)
writef(DOCS .. "/Dune2.epub", "old")
local rK; rK = { kind = "ReaderUI", document = { file = "/mnt/us/documents/dune2.epub" }, saveSettings = function() end,
  handleEvent = function() end, onHome = function() homed = homed + 1; UIManager:close(rK); ReaderUI.instance = nil end }
rO:onHome()
local homedBeforeK = homed
ReaderUI.instance = rK; table.insert(shown, 1, rK)
CtlM:start(); udc("configured"); runTasks(); onDrive("Dune2.epub", "new"); eject(); runTasks()
check(readf(DOCS .. "/Dune2.epub") == "old" and readf(DOCS .. "/Dune2 (2).epub") == "new" and homed == homedBeforeK,
      "even with case differences, an open book stays untouched")
rK:onHome()

print("== Z7b. retries, duplicates, and storage errors")
clearShown(); CtlM:start()
onDrive("Retry.epub", "first")
onDrive("Same.epub", "same bytes")
local extract = Fat0.open(IMG)
local methods = getmetatable(extract); extract:close()
local real_extract = methods.extract
local writes = 0
methods.extract = function(self, file, ...)
  writes = writes + 1
  return real_extract(self, file, ...)
end
CtlM:stop(nil, true)
local first = Drive.import(IMG, {free_space=function() return 0 end})
check(first.same == 1 and #first.failed == 1 and writes == 0, "duplicates need no temp write; new files respect free space")
methods.extract = real_extract
CtlM:start(); shareAgain()
local sync = Drive.sync
Drive.sync = function(path)
  if path == DOCS then return nil, "directory sync failed" end
  return sync(path)
end
eject(); runTasks()
check(Drive.pending(IMG) == 1 and readf(DOCS .. "/Retry.epub") == "first", "sync failure retains source for retry")
Drive.sync = sync
local retry = Drive.import(IMG)
check(retry.same == 2 and Drive.pending(IMG) == 0, "retry records both successful imports")
CtlM:start(); shareAgain(); onDrive("Retry.epub", "other")
check(Drive.pending(IMG) == 1, "same size correction on the drive is pending")
eject(); runTasks()
check(readf(DOCS .. "/Retry (2).epub") == "other" and readf(DOCS .. "/Retry.epub") == "first",
      "retry keeps the corrected edition as well as the original")

print("== Z8. a drive never supplies KOReader's own files")
clearShown(); udc("not attached")
CtlM:start(); udc("configured"); runTasks()
assert(sh0("mmd -i " .. IMG .. "@@1M ::Book.sdr ::koreader ::Note.sdrZ"))
onDrive("Book.sdr/metadata.epub.lua", "return {}"); onDrive("koreader/settings.reader.lua", "os.exit()")
onDrive("evil.LUA", "x"); onDrive("Trick.luaQ", "x"); onDrive("Note.sdrZ/x.epub", "x"); onDrive("Real.epub", "r")
do -- vfat drops trailing dots and spaces: make the names "Trick.lua." and "Note.sdr " (mtools won't write them)
  local data = readf(IMG)
  local h = io.open(IMG, "r+b")
  for _, sub in ipairs({ { "a\0Q\0", "a\0.\0" }, { "r\0Z\0", "r\0 \0" } }) do
    local i = data:find(sub[1], 1, true); assert(i, "patch"); h:seek("set", i - 1); h:write(sub[2])
  end
  h:close()
end
local names = {}; for _, f in ipairs(Fat0.open(IMG):list()) do names[f.path] = true end
assert(names["Trick.lua."] and names["Note.sdr /x.epub"], "names patched")
eject(); runTasks()
local found = io.popen("cd " .. DOCS .. " && find . -iname '*.lua*' -o -iname '*.sdr*' -o -iname 'koreader' -o -iname 'Trick*'"):read("*a")
check(readf(DOCS .. "/Real.epub") == "r" and found:gsub("%./Old%.sdr[^\n]*\n", "") == "", "only the book is copied: no .lua, no .sdr, however spelled (" .. found:gsub("\n", " ") .. ")")
check(top().text:find("5 file%(s%) of KOReader's own"), "and the summary says why the rest weren't")
check(Drive.pending(IMG) == 0, "drive emptied")

print("== Z9. a stopped import never brings back a book deleted since; the rest are offered on the next start")
clearShown(); CtlM:start(); udc("configured"); runTasks()
os.execute("mkdir -p " .. DOCS .. "/Stuck.epub")
onDrive("Kept.epub", "k"); onDrive("Stuck.epub", "s")
eject(); runTasks()
check(readf(DOCS .. "/Kept.epub") == "k" and Drive.pending(IMG) == 1, "one added, one waits")
os.remove(DOCS .. "/Kept.epub"); os.execute("rmdir " .. DOCS .. "/Stuck.epub") -- deleted on the Kindle meanwhile
clearShown(); CtlM.stale_checked = nil; P3:new{ ui = mkui(nil) }; runTasks(3) -- KOReader started again
check(top() and top().kind == "ConfirmBox" and top().text:find("^1 file%(s%) copied to the USB drive last time"), "next start: offered")
top().ok_callback(); runTasks()
check(readf(DOCS .. "/Stuck.epub") == "s" and not readf(DOCS .. "/Kept.epub"), "the waiting one is added; the deleted one stays deleted")
check(top().kind == "ButtonDialog" and top().text:find("1 new book"), "and reported")
check(Drive.pending(IMG) == 0 and not readf(IMG .. ".imported"), "drive emptied, its list gone")
clearShown(); CtlM.stale_checked = nil; P3:new{ ui = mkui(nil) }; runTasks(3)
check(#shown == 0, "nothing waiting: no offer")

print("== Z5. erasing a drive that still has books asks first; the prompt names the mode")
clearShown(); udc("not attached")
menuItem("Start USB file transfer").callback()
onDrive("Pending.epub", "p"); CtlM:stop(nil, true); clearShown()
erase = nil
for _, it in ipairs(conn.sub_item_table) do if it.text_func and it.text_func():find("^Erase") then erase = it end end
erase.callback()
check(top() and top().kind == "ConfirmBox" and top().text:find("1 file%(s%) that weren't added"), "asks first")
check(Drive.size(IMG), "nothing erased yet")
top().ok_callback()
check(not Drive.size(IMG), "erased when confirmed")
settings.usbmtp_on_plug = "ask"; CtlM.plug_armed = true; CtlM.stopped_at = os.time() - 3600
udc("configured"); CtlM:onCharging(); runTasks(3)
check(top().text:find("Start USB file transfer %(USB drive%)%?"), "prompt names the mode")
top().ok_callback(); UIManager:close(top()); runTasks()
check(CtlM.active and CtlM.mode == "drive", "and starts it")
CtlM:stop(); settings.usbmtp_on_plug = nil; settings.usbmtp_mode = nil

print("== os.execute results in both Lua modes (KOReader: 5.1 numbers; some LuaJIT builds: 5.2 triples)")
do
  local real = os.execute
  local cases = { { { 0 }, true }, { { 256 }, false }, { { true, "exit", 0 }, true }, { { nil, "exit", 1 }, false },
                  { { nil, "signal", 9 }, false } }
  local all = true
  for _, c in ipairs(cases) do
    os.execute = function() return unpack(c[1]) end
    if CtlM:runScript("mtp-status.sh") ~= c[2] then all = false end
  end
  os.execute = real
  check(all, "script success/failure read correctly either way")
end

print(string.format("\n%d passed, %d failed", pass, fail))
