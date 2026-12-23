-- Optional handoff to Amazon's own reader for a downloaded Kindle ebook.
-- Neither this helper nor Folio opens the Amazon book file. Only the selected
-- item's ordinary catalog identifier is passed to the native reader.
local Handoff={}
local function exists(path)
    return require("libs/libkoreader-lfs").attributes(path,"mode")=="file"
end
function Handoff.available(b)
    if not (b.downloaded and b.cde=="EBOK" and type(b.asin)=="string"
            and #b.asin==10 and b.asin:match("^[A-Z0-9]+$")) then return false end
    if os.getenv("STOP_FRAMEWORK")=="yes" then return false end
    return exists("/usr/bin/lipc-set-prop") or exists("/bin/lipc-set-prop")
end

-- KOReader's shell launcher can navigate Home *after* the Lua process exits.
-- Wait briefly for both to finish. If either is still up, simply do nothing.
-- The shell source is fixed. The ASIN is an argv item, never shell source.
local afterExit=[[
exec </dev/null >/dev/null 2>&1
cd / || exit 1
for n in 1 2 3 4 5 6 7 8; do
    if [ ! -d "/proc/$1" ] && [ ! -d "/proc/$2" ]; then
        sleep 1
        exec lipc-set-prop com.lab126.kppReader openDocumentWithParams "$3"
    fi
    sleep 1
done
]]
function Handoff.start(b)
    if not Handoff.available(b) then return false end
    local argv=ffi.new("const char *[8]")
    local env=ffi.new("const char *[2]")
    local mypid,launcher=tostring(tonumber(C.getpid())),tostring(tonumber(C.getppid()))
    local payload='{"asin":"'..b.asin..'","type":"EBOK"}'
    -- Close inherited handles (including framebuffer and input devices)
    -- in the one-shot child before replacing it with a plain shell.
    local lfs=require("libs/libkoreader-lfs")
    local fds={}
    for file in lfs.dir("/proc/self/fd") do
        local n=tonumber(file)
        if n and n>2 then fds[#fds+1]=n end
    end
    local pid=util.runInSubProcess(function()
        for _,fd in ipairs(fds) do C.close(fd) end
        argv[0]="/bin/sh";argv[1]="-c";argv[2]=afterExit;argv[3]="folio-open"
        argv[4]=mypid;argv[5]=launcher;argv[6]=payload
        env[0]="PATH=/usr/bin:/bin"
        C.execve("/bin/sh",ffi.cast("char **",argv),ffi.cast("char **",env))
        C._exit(127)
    end,false,true)
    return not not pid
end
return Handoff
