-- Kindle library metadata. No database handle or directory iterator is kept
-- between refreshes. Book contents never enter the catalog code.
local Catalog = {}
local DATABASE = "file:/var/local/cc.db?mode=ro&immutable=1"
local ROOTS = {"/mnt/us/documents", "/mnt/us/books"}
local FORMATS = {epub=true, pdf=true, txt=true, mobi=true, cbz=true, fb2=true, djvu=true}
local MAX_ROWS, MAX_VISITS, MAX_DEPTH = 8192, 16000, 16

local function clean(value)
    return (value:gsub("[%c%s]+"," "):gsub("^ ",""):gsub(" $",""))
end

-- Only direct children of the Kindle thumbnail cache can become image
-- candidates. The UI checks the file when the book is actually displayed.
local function thumbnailPath(uri)
    local path = uri:gsub("^file://localhost/","/"):gsub("^file:///","/"):gsub("^file:/mnt/","/mnt/")
    path = path:gsub("%%(%x%x)",function(hex) return string.char(tonumber(hex,16)) end)
    if path:match("^thumbnail_[^/]+$") then path = "/mnt/us/system/thumbnails/"..path end
    local name = path:match("^/mnt/us/system/thumbnails/([%w_%-][%w_%-. ]*)$")
    if not name or #name > 255 or name:find("..",1,true) then return nil end
    local ext = name:lower():match("%.([a-z]+)$")
    if ext == "jpg" or ext == "jpeg" or ext == "png" or ext == "webp" then return path end
end

local function timestamp(value)
    local time = tonumber(value) or 0
    -- cc.db normally has milliseconds since 1970, lfs reports seconds.
    if time > 1e14 then return time / 1e6 end
    if time > 1e11 then return time / 1000 end
    return time
end

-- Use our own FFI names so KOReader's SQLite bindings and declarations
-- remain untouched. loadlib also handles KOReader's monolithic library.
local function sqlite(ffi)
    if not ffi.loadlib then pcall(require, "ffi/loadlib") end
    ffi.cdef[[
        int folio_db_open(const char *, void **, int, const char *) __asm__("sqlite3_open_v2");
        int folio_db_close(void *) __asm__("sqlite3_close");
        int folio_db_prepare(void *, const char *, int, void **, const char **) __asm__("sqlite3_prepare_v2");
        int folio_db_step(void *) __asm__("sqlite3_step");
        int folio_db_finish(void *) __asm__("sqlite3_finalize");
        const char *folio_db_text(void *, int) __asm__("sqlite3_column_text");
        int folio_db_size(void *, int) __asm__("sqlite3_column_bytes");
    ]]
    if ffi.loadlib then return ffi.loadlib("sqlite3", 0) end
    return ffi.load("libsqlite3.so.0")
end

local function readKindle(add)
    local ffi = require("ffi")
    local sql = sqlite(ffi)
    local db, stmt = ffi.new("void *[1]"), ffi.new("void *[1]")
    local function field(index, max)
        local p = sql.folio_db_text(stmt[0], index)
        if p == nil then return "" end
        local len = sql.folio_db_size(stmt[0], index)
        if len > max then return "" end
        return ffi.string(p, len)
    end
    local function query(statement, process)
        assert(sql.folio_db_prepare(db[0], statement, -1, stmt, nil) == 0)
        while true do
            local code = sql.folio_db_step(stmt[0])
            if code == 101 then break end -- SQLITE_DONE
            assert(code == 100) -- SQLITE_ROW
            process()
        end
        sql.folio_db_finish(stmt[0])
        stmt[0] = nil
    end
    local limited = false
    local ok = pcall(function()
        -- SQLITE_OPEN_READONLY | SQLITE_OPEN_URI. immutable prevents even
        -- auxiliary WAL/shm file creation. Pending changes may lag a refresh.
        assert(sql.folio_db_open(DATABASE, db, 0x41, nil) == 0)
        local columns = {}
        query("PRAGMA table_info(Entries)", function()
            columns[field(1,128):lower()] = true
        end)
        assert(columns.p_cdetype and (columns.p_titles_0_nominal or columns.p_titles_0_collation))
        -- Only known identifiers can enter this query. Missing optional
        -- fields become NULL on firmware with a different Entries schema.
        local names = {"p_cdeType", "p_type", "p_titles_0_nominal", "p_titles_0_collation",
            "p_credits_0_name_nominal", "p_credits_0_name_collation", "p_cdeKey",
            "p_contentState", "p_location", "p_lastAccess", "p_modificationTime", "p_isArchived",
            "p_thumbnail", "p_cover"}
        for i, name in ipairs(names) do
            if not columns[name:lower()] then names[i] = "NULL" end
        end
        -- No index lookup, comparison or sorting against COLLATE icu.
        -- Filter in Lua so both SQLite BLOB and TEXT values work.
        local seen = 0
        query("SELECT "..table.concat(names,",").." FROM Entries NOT INDEXED LIMIT "..(MAX_ROWS+1), function()
            seen = seen + 1
            if seen > MAX_ROWS then limited = true; return end
            local cde, category = field(0,16), field(1,96)
            if cde ~= "EBOK" and cde ~= "PDOC" then return end
            if category ~= "" and category ~= "Entry:Item" then return end
            local title = clean(field(2,1024))
            if title == "" then title = clean(field(3,1024)) end
            if title == "" then return end
            local author = clean(field(4,512))
            if author == "" then author = clean(field(5,512)) end
            local asin = field(6,128)
            if not asin:match("^[%w_%-]+$") then asin = nil end
            local path = field(8,4096):gsub("^file://localhost/","/"):gsub("^file:/+","/")
            path = path:gsub("%%(%x%x)",function(hex) return string.char(tonumber(hex,16)) end)
            if not path:match("^/mnt/us/") then path = "" end
            if path:lower():match("/my clippings%.txt$") or title:lower() == "my clippings" then return end
            local archived = field(11,8)
            local downloaded = archived == "0" or
                (archived ~= "1" and (field(7,8) == "1" or path ~= ""))
            add({title=title,author=author,kind="kindle",asin=asin,cde=cde,downloaded=downloaded,
                thumbnail=thumbnailPath(field(12,1024)) or thumbnailPath(field(13,1024)),
                _time=math.max(timestamp(field(9,32)),timestamp(field(10,32)))}, path)
        end)
    end)
    if stmt[0] ~= nil then sql.folio_db_finish(stmt[0]) end
    if db[0] ~= nil then sql.folio_db_close(db[0]) end
    assert(ok)
    return limited
end

local function scanFiles(add)
    local loaded, lfs = pcall(require, "libs/libkoreader-lfs")
    if not loaded then lfs = require("lfs") end
    local visits, limited = 0, false
    local function walk(folder, depth)
        if visits >= MAX_VISITS or depth > MAX_DEPTH then limited = true; return end
        local ok, nextName, dir = pcall(lfs.dir, folder)
        if not ok then return end
        for name in nextName, dir do
            visits = visits + 1
            if visits > MAX_VISITS then
                limited = true
                if dir then pcall(function() dir:close() end) end
                break
            end
            local lower = name:lower()
            if name:sub(1,1) ~= "." and not lower:match("%.sdr$") and lower ~= "my clippings.txt" then
                local path = folder.."/"..name
                local info = lfs.symlinkattributes(path)
                if info and info.mode == "directory" then
                    walk(path, depth+1)
                elseif info and info.mode == "file" then
                    local ext = lower:match("%.([^.]+)$")
                    if FORMATS[ext] then
                        local title = clean(name:sub(1,-#ext-2))
                        if title ~= "" then
                            add({kind="file",title=title,author="",path=path,
                                format=ext:upper(),_time=timestamp(info.modification)})
                        end
                    end
                end
            end
        end
    end
    for _,root in ipairs(ROOTS) do
        if lfs.symlinkattributes(root, "mode") == "directory" then walk(root, 0) end
    end
    return limited
end

function Catalog.load()
    local books, paths, byTitle, records = {}, {}, {}, {}
    local filesOK, fileLimit = pcall(scanFiles, function(book)
        books[#books+1] = book
        paths[book.path:lower()] = book
        local key = book.title:lower()
        byTitle[key] = byTitle[key] == nil and book or false
    end)
    local dbOK, dbLimit = pcall(readKindle, function(book, path)
        local key = book.cde.."\0"..(book.asin or (book.title:lower().."\0"..book.author:lower()))
        local existing = records[key]
        if not existing or (book.downloaded and not existing.downloaded)
            or (existing.downloaded == book.downloaded and book._time > existing._time) then
            if existing then book.thumbnail = book.thumbnail or existing.thumbnail end
            book._path = path
            records[key] = book
        elseif not existing.thumbnail then
            existing.thumbnail = book.thumbnail
        end
    end)
    for _, book in pairs(records) do
        local file = paths[book._path:lower()]
        if not file and book.cde == "PDOC" and book._path == "" then
            file = byTitle[book.title:lower()]
        end
        if file then
            file.title, file.author = book.title, book.author
            file.asin, file.cde = book.asin or file.asin, book.cde
            file.thumbnail = book.thumbnail or file.thumbnail
            file._time = math.max(file._time,book._time)
        else
            book._path = nil
            books[#books+1] = book
        end
    end
    table.sort(books, function(a,b)
        if a._time ~= b._time then return a._time > b._time end
        if a.title ~= b.title then return a.title < b.title end
        return (a.path or a.asin or a.author) < (b.path or b.asin or b.author)
    end)
    for _,book in ipairs(books) do book._time = nil end
    local warnings = {}
    if not dbOK then warnings[#warnings+1] = "Kindle catalog unavailable." end
    if not filesOK then warnings[#warnings+1] = "Personal file scan unavailable." end
    if dbLimit == true or fileLimit == true then warnings[#warnings+1] = "Library scan limit reached." end
    return books, #warnings > 0 and table.concat(warnings," ") or nil
end

return Catalog
