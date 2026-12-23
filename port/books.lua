-- All catalog metadata, open-file choices and text shaping stay on the KOReader
-- side. The guest sees counts and seven one-letter format badges only.
local Books={}
local perpage=7
local function include(b,filter,q)
    if (filter==1 and b.kind~="kindle") or (filter==2 and b.kind~="file") then return false end
    if q=="" then return true end
    return (b.title.." "..(b.author or "")):lower():find(q,1,true)~=nil
end
local function selectBooks(s,filter,q)
    s.filter=filter;s.query=q;s.page=1;s.rows={}
    q=q:lower()
    for _,b in ipairs(s.all) do
        if include(b,filter,q) then s.rows[#s.rows+1]=b end
    end
end
local function code(b)
    if not b then return "-" end
    if b.kind=="kindle" then
        if not b.downloaded then return "C" end
        return b.cde=="EBOK" and "K" or "D"
    end
    return ({EPUB="E",PDF="P",TXT="T"})[b.format] or "F"
end
local function row(s,i) return s.rows[(s.page-1)*perpage+i+1] end
local function frame(s)
    local marks={}
    for i=0,perpage-1 do marks[#marks+1]=code(row(s,i)) end
    return string.format("L %d %d %d %d %d %s",s.page,#s.rows,s.filter,
        s.query~="" and 1 or 0,s.warn,table.concat(marks))
end
function Books.open(w)
    local all,warning=Catalog.load()
    w.catalog=all
    local s={all=all,warn=warning and (warning:find("Kindle",1,true) and 1 or 2) or 0}
    selectBooks(s,0,"")
    w.books=s
    w.deadline=os.time()+8
    send(w,frame(s))
end

local function label(bb,txt,x,cy,width,face,color,center)
    if not txt or txt=="" then return end
    local tw=require("ui/widget/textwidget"):new{
        text=txt:gsub("[%c]"," "),face=face,fgcolor=color,padding=0,
        auto_para_direction=true,max_width=width,
    }
    local size=tw:getSize()
    if center then x=x+math.floor((width-size.w)/2) end
    tw:paintTo(bb,x,cy-math.floor(size.h/2))
    tw:free()
end
local function face(name,height)
    local size=require("ui/widget/textwidget"):getFontSizeToFitHeight(name,height,0)
    return require("ui/font"):getFace(name,size)
end
local function describe(b)
    if b.author and b.author~="" then return b.author end
    if b.kind=="file" then return b.format or "File" end
    return b.downloaded and "Kindle" or "Cloud"
end
-- Keep the last line intact for KOReader's own Unicode-aware ellipsis.
local function tileLines(title,font,maxWidth)
    local tw=require("ui/widget/textwidget")
    local lines={""}
    for word in title:gmatch("%S+") do
        local prev=lines[#lines]
        local nextText=prev=="" and word or prev.." "..word
        if prev~="" and #lines<3 then
            local t=tw:new{text=nextText,face=font,padding=0}
            local width=t:getSize().w
            t:free()
            if width>maxWidth then
                lines[#lines+1]=word
            else lines[#lines]=nextText end
        else lines[#lines]=nextText end
    end
    return lines
end
function Books.redraw(w)
    request(w,w.books and frame(w.books) or timeCommand(w))
end

function Books.paintHome(w,offset,dark,drop)
    local books=w.catalog
    if #books==0 then return end
    local color=dark and BB.COLOR_WHITE or BB.COLOR_BLACK
    if not w.homeFonts then
        w.homeFonts={title=face("tfont",60),author=face("cfont",47),
                     tile=face("tfont",41),small=face("cfont",35)}
    end
    local f=w.homeFonts
    -- Menus are drawn in the guest, on top of the desktop. Keep them
    -- above the host's book art and text as well (see menubar in desktop.h).
    local menu,left,height
    if drop and drop>=0 then
        left=({12,131,289,465})[drop+1]
        height=22+96*({3,6,3,6})[drop+1]
        menu=BB.new(512,height,BB.TYPE_BB8)
        menu:blitFrom(w.back,0,0,left,80,512,height)
    end
    Covers.paint(w,books[1],88,286,343,519,dark,"hero")
    local lines=tileLines(books[1].title,f.title,702)
    for j,line in ipairs(lines) do
        label(w.back,line,474,536+62*(j-(#lines+1)/2),702,f.title,color)
    end
    label(w.back,describe(books[1]),474,660,702,f.author,color)
    for i=0,2 do
        local b=books[offset+i+2]
        if b then
            local x=88+381*i
            if Covers.paint(w,b,x,936,327,377,dark,"tile") then
                label(w.back,b.title,x,1287,327,f.tile,color,true)
            else
                local title=tileLines(b.title,f.tile,254)
                for j,line in ipairs(title) do
                    label(w.back,line,x+44,1082+42*(j-(#title+1)/2),254,f.tile,color,true)
                end
                label(w.back,describe(b),x+44,1202,254,f.small,color,true)
            end
        end
    end
    if menu then
        w.back:blitFrom(menu,left,80,0,0,512,height)
        menu:free()
    end
end
function Books.paint(w)
    local s=w.books
    assert(s and s.dark~=nil,"Missing library frame.")
    if not s.titleface then
        local font=require("ui/font")
        local tw=require("ui/widget/textwidget")
        s.titleface=font:getFace("tfont",tw:getFontSizeToFitHeight("tfont",51,0))
        s.smallface=font:getFace("cfont",tw:getFontSizeToFitHeight("cfont",40,0))
    end
    local color=s.dark and BB.COLOR_WHITE or BB.COLOR_BLACK
    label(w.back,s.query,90,370,520,s.smallface,color)
    for i=0,perpage-1 do
        local b=row(s,i)
        if b then
            local y=430+i*150
            Covers.paint(w,b,67,y+8,94,134,s.dark,"row")
            local sub=b.author
            if not sub or sub=="" then
                sub=b.kind=="file" and ((b.format or "File").."  ·  Open in KOReader")
                    or (b.downloaded and "Open in Kindle" or "Download from the Kindle library")
            end
            label(w.back,b.title,177,y+48,800,s.titleface,color)
            label(w.back,sub,177,y+105,800,s.smallface,color)
        end
    end
    s.dark=nil
end

local function search(w)
    local s=w.books
    if s.query~="" then
        selectBooks(s,s.filter,"")
        return request(w,frame(s))
    end
    local dlg
    dlg=require("ui/widget/inputdialog"):new{
        title="Find in My Books",input="",input_hint="Title or author",
        buttons={{
            {text="Cancel",callback=function() UIManager:close(dlg) end},
            {text="Find",is_enter_default=true,callback=function()
                local q=dlg:getInputText():match("^%s*(.-)%s*$")
                UIManager:close(dlg)
                if w.closed or w.books~=s then return end
                selectBooks(s,s.filter,q)
                request(w,frame(s))
            end},
        }},
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end
function Books.choose(w,b)
    if not b then return end
    if b.kind=="file" then
        local ReaderUI=require("apps/reader/readerui")
        local current=ReaderUI.instance and ReaderUI.instance.document
        if current and current.file==b.path then finish(w,false);return end
        if not require("document/documentregistry"):hasProvider(b.path) then
            return notice("KOReader has no reader for this file.")
        end
        finish(w,false)
        UIManager:nextTick(function()
            local ok=pcall(ReaderUI.showReader,ReaderUI,b.path)
            if not ok then notice("KOReader could not open that file.") end
        end)
        return
    end
    local direct=Handoff.available(b)
    local hint=direct and "Folio will close and ask Kindle to open this book. If you land on Home, choose the title in Library."
        or (b.downloaded and "Folio will close. Select this title in your Kindle Library."
            or "This book is in the cloud. Select it in the Kindle Library to download it.")
    UIManager:show(require("ui/widget/confirmbox"):new{
        text=b.title.."\n\n"..hint,ok_text=direct and "Open in Kindle" or "Exit to Kindle",
        ok_callback=function()
            UIManager:nextTick(function()
                if w.closed then return end
                if direct then pcall(Handoff.start,b) end
                finish(w,true)
            end)
        end,
    })
end
local function interact(w,x,y,dir)
    local s=w.books
    if dir=="south" or (y<84 and x<445) or (x>=55 and x<205 and y>=114 and y<206) then
        w.books=nil
        return request(w,timeCommand(w))
    end
    if y<88 and x>=691 and x<989 then return finish(w,true) end
    if y>=210 and y<325 and x>=80 and x<810 then
        selectBooks(s,x<280 and 0 or (x<520 and 1 or 2),s.query)
        return request(w,frame(s))
    end
    if y>=210 and y<325 and x>=850 and x<1190 then return search(w) end
    if y>=430 and y<1480 and x>=55 and x<1209 then return Books.choose(w,row(s,math.floor((y-430)/150))) end
    local bottom=y>=1480 and y<1610
    if (dir=="west" or (bottom and x>=859 and x<1209)) and s.page*perpage<#s.rows then
        s.page=s.page+1
    elseif (dir=="east" or (bottom and x>=55 and x<405)) and s.page>1 then
        s.page=s.page-1
    else return end
    return request(w,frame(s))
end
function Books.gesture(w,x,y,dir)
    if w.closed or w.busy then return true end
    local ok,err=pcall(interact,w,x,y,dir)
    if not ok then notice(err) end
    return true
end
return Books
