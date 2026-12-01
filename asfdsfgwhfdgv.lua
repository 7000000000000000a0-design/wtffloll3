Warning: truncated output (original token count: 62930)
Total output lines: 4980

-- Matcha version. Drawing menu provided by Nova (Martinikaws).
local old = _G.NanamiTimingMatcha
assert(Drawing and type(Drawing.new) == "function", "Matcha Drawing API is required")
local startupToken={}
_G.ABAStartupToken=startupToken
local function resolveService(name)
    local result
    -- Use literal paths and assignments inside protected calls. This avoids
    -- depending on instance values being returned across a VM callback.
    if name=="Players" then
        pcall(function() result=game.Players end)
        if not result then pcall(function() result=game:GetService("Players") end) end
        if not result then pcall(function() result=game:FindFirstChild("Players") end) end
        if not result then pcall(function() result=game:FindFirstChildOfClass("Players") end) end
    elseif name=="Workspace" then
        pcall(function() result=workspace end)
        if not result then pcall(function() result=game.Workspace end) end
        if not result then pcall(function() result=game:GetService("Workspace") end) end
        if not result then pcall(function() result=game:FindFirstChild("Workspace") end) end
        if not result then pcall(function() result=game:FindFirstChildOfClass("Workspace") end) end
    end
    local function searchRoot(root)
        if not root or result then return end
        pcall(function() result=root:FindFirstChild(name) end)
        if result then return end
        pcall(function() result=root:FindFirstChildOfClass(name) end)
        if result then return end
        local children
        pcall(function() children=root:GetChildren() end)
        if type(children)~="table" then return end
        for _,service in ipairs(children) do
            local className,serviceName
            pcall(function() className=service.ClassName end)
            pcall(function() serviceName=service.Name end)
            if className==name or serviceName==name then result=service;break end
        end
    end
    if not result then searchRoot(game) end
    if not result then
        -- Workspace may remain readable while the global DataModel service
        -- lookup is stale. Discover its sibling services through its parent.
        local currentWorld,root
        pcall(function() currentWorld=workspace end)
        if not currentWorld then pcall(function() currentWorld=game.Workspace end) end
        if not currentWorld then pcall(function() currentWorld=game:GetService("Workspace") end) end
        pcall(function() root=currentWorld.Parent end)
        searchRoot(root)
    end
    return result
end
local startupPlayers,startupWorld
-- Resolve services before unloading a previous working copy or creating UI.
do
    local waitFn=task and task.wait or wait
    local now=tick or os.clock
    local deadline=now()+15
    local reported=false
    repeat
        if _G.ABAStartupToken~=startupToken then return end
        -- Re-resolve every pass so a stale startup wrapper is not cached.
        startupPlayers=resolveService("Players")
        startupWorld=resolveService("Workspace")
        local localPlayer
        pcall(function() localPlayer=startupPlayers.LocalPlayer end)
        if startupPlayers and startupWorld and localPlayer then break end
        if not reported and (type(waitFn)~="function" or now()>=deadline) then
            local missing={}
            if not startupPlayers then missing[#missing+1]="Players" end
            if not startupWorld then missing[#missing+1]="Workspace" end
            if not localPlayer then missing[#missing+1]="LocalPlayer" end
            print("[Startup] Waiting for Matcha access to "..table.concat(missing,", ")..". Startup will resume automatically when access returns.")
            reported=true
        end
        if type(waitFn)~="function" then
            print("[Startup] No wait API is available; rerun after reconnecting Matcha.");return
        end
        waitFn(reported and .5 or .1)
    until false
end
if _G.ABAStartupToken~=startupToken then return end
local memoryLayoutCache={}
local function compatibleMemoryLayout()
    if type(getbase)~="function" or type(memory_read)~="function" then return false end
    local ok,valid=pcall(function()
        local base=getbase()
        if type(base)~="number" or base<4096 then return false end
        local now=tick and tick() or os.clock()
        if memoryLayoutCache.base==base and now<(memoryLayoutCache.nextCheck or 0) then return memoryLayoutCache.valid end
        memoryLayoutCache={base=base,nextCheck=now+.5,valid=false}
        if memory_read("int",base)%65536~=0x5A4D then return false end
        local pe=memory_read("int",base+0x3C)
        if type(pe)~="number" or pe<64 or pe>4096 then return false end
        if memory_read("int",base+pe)~=0x4550 then return false end
        local valid=memory_read("int",base+pe+8)==1327875843
            and memory_read("int",base+pe+24+56)==154566656
        memoryLayoutCache.valid=valid
        return valid
    end)
    return ok and valid==true
end
local url = "https://raw.githubusercontent.com/Martinikaws/Nova/88f5bd44551d03d6a01ba07b761519eb3d8ccb34/Nova.lua"
local source
if type(httpget) == "function" then source = httpget(url) else source = game:HttpGet(url) end
if _G.ABAStartupToken~=startupToken then return end
local wheelSource=table.concat({
    "    local function colorPopup(el, x, y, w, bottom)",
    "        local pw, ph = math.min(260, w), 220",
    "        local px, py = x + w - pw, y + 38",
    "        if py + ph > bottom and y - ph - 4 > 0 then py = y - ph - 4 end",
    "        return function()",
    "            rect(px, py, pw, ph, C.panel, 20, 6)",
    "            border(px, py, pw, ph, C.line, 21, 6)",
    "            el.hsv = el.hsv or {toHSV(el.Value)}",
    "            local hsv = el.hsv",
    "            local radius = math.min(70, (pw - 82) / 2)",
    "            local cx, cy = px + radius + 14, py + radius + 14",
    "            local function hue(dx, dy)",
    "                local angle",
    "                if math.atan2 then angle = math.atan2(dy, dx) else angle = math.atan(dy, dx) end",
    "                return (angle / (math.pi * 2)) % 1",
    "            end",
    "            local wheelDrawn=opts.ColorWheelImage and picture(el.id..\":wheel-art\",opts.ColorWheelImage,cx-radius,cy-radius,radius*2,radius*2,22)",
    "            if not wheelDrawn then",
    "            local cell = 3",
    "            for gy = -radius, radius, cell do",
    "                for gx = -radius, radius, cell do",
    "                    local dx, dy = gx + cell / 2, gy + cell / 2",
    "                    local distance = math.sqrt(dx * dx + dy * dy)",
    "                    if distance <= radius then",
    "                        local halfWidth=math.sqrt(math.max(0,radius*radius-dy*dy))",
    "                        local left=math.max(gx,-halfWidth)",
    "                        local right=math.min(gx+cell,halfWidth)",
    "                        rect(cx + left, cy + gy, right-left, cell,",
    "                            fromHSV(hue(dx, dy), distance / radius, 1), 22, 0)",
    "                    end",
    "                end",
    "            end",
    "            end",
    "            local angle = hsv[1] * math.pi * 2",
    "            local sx, sy = cx + math.cos(angle) * hsv[2] * radius, cy + math.sin(angle) * hsv[2] * radius",
    "            circle(sx, sy, 5, RGB(0, 0, 0), 24, false, 3)",
    "            circle(sx, sy, 4, RGB(255, 255, 255), 25, false, 1)",
    "            local dx, dy = M.x - cx, M.y - cy",
    "            local distance = math.sqrt(dx * dx + dy * dy)",
    "            if distance <= radius and pressed(cx - radius, cy - radius, radius * 2, radius * 2, true) then",
    "                drag = el.id .. \":wheel\"; M.claimed = true",
    "            end",
    "            if drag == el.id .. \":wheel\" then",
    "                if M.down then",
    "                    M.claimed, M.dragged = true, true",
    "                    if distance > 0.001 then hsv[1] = hue(dx, dy) end",
    "                    hsv[2] = clamp(distance / radius, 0, 1)",
    "                    el:Set(fromHSV(hsv[1], hsv[2], hsv[3]))",
    "                else drag = nil end",
    "            end",
    "            local bx, by, bw, bh = px + pw - 45, py + 14, 20, radius * 2",
    "            for i = 0, 27 do",
    "                rect(bx, by + bh * i / 28, bw, math.ceil(bh / 28) + 1,",
    "                    fromHSV(hsv[1], hsv[2], 1 - i / 27), 22, 0)",
    "            end",
    "            border(bx, by, bw, bh, C.line, 23, 2)",
    "            rect(bx - 3, by + bh * (1 - hsv[3]) - 2, bw + 6, 4, C.text, 24, 1)",
    "            if pressed(bx - 5, by - 4, bw + 10, bh + 8, true) then drag = el.id .. \":value\"; M.claimed = true end",
    "            if drag == el.id .. \":value\" then",
    "                if M.down then",
    "                    M.claimed, M.dragged = true, true",
    "                    hsv[3] = 1 - clamp((M.y - by) / bh, 0, 1)",
    "                    el:Set(fromHSV(hsv[1], hsv[2], hsv[3]))",
    "                else drag = nil end",
    "            end",
    "            local hx, hy, hw = px + 12, py + 177, pw - 24",
    "            local fieldWidth=(hw-12)/3",
    "            local labels={\"R\",\"G\",\"B\"}",
    "            for channel=1,3 do",
    "                local index=channel",
    "                local id=el.id..\":rgb\"..index",
    "                local fx=hx+(index-1)*(fieldWidth+6)",
    "                local focused=focus==id",
    "                local values={el.Value.R,el.Value.G,el.Value.B}",
    "                local value=math.floor(clamp(values[index],0,1)*255+.5)",
    "                rect(fx,hy,fieldWidth,28,C.card,22,5)",
    "                border(fx,hy,fieldWidth,28,focused and C.accent or C.line,23,5)",
    "                mtext(labels[index],fx+6,hy+14,C.dim,12,24)",
    "                mtext(focused and focusValue or tostring(value),fx+23,hy+14,C.text,13,24)",
    "                if clicked(fx,hy,fieldWidth,28,true) and not focused then",
    "                    blur();focus,focusValue=id,tostring(value)",
    "                    focusCommit=function(text)",
    "                        local number=tonumber(text)",
    "                        if not number then return end",
    "                        local rgb={el.Value.R,el.Value.G,el.Value.B}",
    "                        rgb[index]=math.floor(clamp(number,0,255)+.5)/255",
    "                        el:Set(Color3.new(rgb[1],rgb[2],rgb[3]))",
    "                        el.hsv={toHSV(el.Value)}",
    "                    end",
    "                end",
    "            end",
    "            return {x = px, y = py, w = pw, h = ph}",
    "        end",
    "    end",
    "",
    "",
}, "\n")
local wheelStart=source:find("    local function colorPopup(",1,true)
local wheelEnd=wheelStart and source:find("    function DRAW.Colorpicker(",wheelStart,true)
assert(wheelStart and wheelEnd,"Nova color picker layout changed")
source=source:sub(1,wheelStart-1)..wheelSource..source:sub(wheelEnd)
local menuColorSource=table.concat({
    "        local function applyMenuColor(c)",
    "            local function shade(delta)",
    "                return Color3.new(clamp(c.R+delta,0,1),clamp(c.G+delta,0,1),clamp(c.B+delta,0,1))",
    "            end",
    "            C.bg=c",
    "            local light=(c.R*.299+c.G*.587+c.B*.114)>.55",
    "            local direction=light and -1 or 1",
    "            C.side=shade(direction*.018)",
    "            C.panel=shade(direction*.032)",
    "            C.card=shade(direction*.052)",
    "            C.cardHover=shade(direction*.085)",
    "            C.line=shade(direction*.13)",
    "            C.text=light and RGB(20,22,28) or RGB(235,238,245)",
    "            C.dim=light and RGB(65,70,82) or RGB(160,168,185)",
    "            C.faint=light and RGB(90,95,108) or RGB(105,115,135)",
    "        end",
    "        if type(saved.__menu)==\"string\" then applyMenuColor(hexToColor(saved.__menu) or C.bg) end",
    "        settings:Colorpicker({Name=\"Menu color\",Default=C.bg,Callback=function(c) applyMenuColor(c); Window:Save() end})",
    "",
}, "\n")
local accentMarker="        accentEl.menuAccent = true"
local accentStart,accentEnd=source:find(accentMarker,1,true)
assert(accentStart,"Nova Settings layout changed")
source=source:sub(1,accentEnd).."\n"..menuColorSource..source:sub(accentEnd+1)
source=source:gsub("__accent = accentHex, __mouseoffset", "__accent = accentHex, __menu = colorToHex(C.bg), __mouseoffset")
source=source:gsub("applyAccent%(c%); markChanged%(%)", "applyAccent(c); markChanged(); Window:Save()")
local smoothScrollSource=table.concat({
    "    local wheelDelta, nativeWheelDelta, lastNativeWheel = 0, 0, -math.huge",
    "    local wheelConnection",
    "    local wheelSignal = folder .. \"/menu-wheel.txt\"",
    "    local wheelSession, wheelTotal, nextWheelRead = nil, 0, 0",
    "    local function readWheelBridge(now)",
    "        if type(readfile) ~= \"function\" or now < nextWheelRead then return 0 end",
    "        nextWheelRead = now + 0.05",
    "        local ok, signal = pcall(readfile, wheelSignal)",
    "        if not ok or type(signal) ~= \"string\" then return 0 end",
    "        local session, count = signal:match(\"^(%d+):(%-?%d+)$\")",
    "        if not session then return 0 end",
    "        count = tonumber(count)",
    "        local delta = wheelSession == session and count - wheelTotal or 0",
    "        wheelSession, wheelTotal = session, count",
    "        return clamp(delta, -12, 12)",
    "    end",
    "    pcall(function()",
    "        local input = game:GetService(\"UserInputService\")",
    "        wheelConnection = input.InputChanged:Connect(function(event)",
    "            if tostring(event.UserInputType):find(\"MouseWheel\", 1, true) then",
    "                nativeWheelDelta = nativeWheelDelta + event.Position.Z",
    "                lastNativeWheel = tick()",
    "            end",
    "        end)",
    "    end)",
    "    local function drawPage(tab,x,y,w,h)",
    "        local s=tab.scroll",
    "        local list,total={},0",
    "        for _,el in ipairs(tab.elements)do",
    "            if not el.Hidden then list[#list+1]=el;total=total+heightOf(el,w)end",
    "        end",
    "        local maxScroll=math.max(0,total-h)",
    "        s.target=clamp(s.target or 0,0,maxScroll)",
    "        s.visual=clamp(s.visual or 0,0,maxScroll)",
    "        local hovered=over(x,y,w+14,h)",
    "        if hovered and not focus and not popup then",
    "            if open then s.target=s.target+wheelDelta*48 end",
    "            if key(0x28) then s.target=s.target+42 end",
    "            if key(0x26) then s.target=s.target-42 end",
    "            if key(0x22) then s.target=s.target+h*.85 end",
    "            if key(0x21) then s.target=s.target-h*.85 end",
    "            if pressed(x,y,w,h)then s.grab=M.y;s.grabTarget=s.target end",
    "        end",
    "        if not M.down then s.grab=nil;s.bar=nil end",
    "        if s.grab and M.dragged then s.target=s.grabTarget-(M.y-s.grab) end",
    "        local barH=math.max(28,h*h/math.max(h,total))",
    "        local bx=x+w+4",
    "        local barY=y+(h-barH)*s.visual/math.max(1,maxScroll)",
    "        if maxScroll>0 then",
    "            local onBar=over(bx-3,y,12,h)",
    "            if pressed(bx-3,y,12,h)then",
    "                s.bar=clamp(M.y-barY,0,barH);s.grab=nil",
    "                M.claimed,M.dragged=true,true",
    "            end",
    "            if s.bar then",
    "                s.target=(M.y-y-s.bar)/math.max(1,h-barH)*maxScroll",
    "                M.claimed,M.dragged=true,true",
    "            end",
    "            rect(bx,y,6,h,C.card,3,3)",
    "            rect(bx,barY,6,barH,(onBar or s.bar)and C.accent or C.faint,4,3)",
    "        end",
    "        s.target=clamp(s.target,0,maxScroll)",
    "        local dt=math.min(.1,math.max(0,frameDt or 1/60))",
    "        s.visual=s.visual+(s.target-s.visual)*(1-math.exp(-18*dt))",
    "        if math.abs(s.target-s.visual)<.1 then s.visual=s.target end",
    "        local cy=y-s.visual",
    "        for _,el in ipairs(list)do",
    "            local eh=heightOf(el,w)",
    "            if cy>=y-.1 and cy+eh-8<=y+h then",
    "                local fn=DRAW[el.Kind]",
    "                if fn then fn(el,x,cy,w,eh,y+h)end",
    "            end",
    "            cy=cy+eh",
    "        end",
    "    end",
    "",
    "",
}, "\n")
local menuBackgroundSource=table.concat({
    "        local backgroundPath = folder .. \"/menu-background\"",
    "        local background, backgroundVersion, nextBackgroundRead",
    "        local alphabet = \"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/\"",
    "        local digits = {}",
    "        for i = 1, #alphabet do digits[alphabet:byte(i)] = i - 1 end",
    "        local function decodeBackground(encoded)",
    "            if #encoded > 2796204 or #encoded % 4 ~= 0 then return nil end",
    "            local chunks = {}",
    "            for i = 1, #encoded, 4 do",
    "                local a, b, c, d = encoded:byte(i, i + 3)",
    "                local first, second, third, fourth = digits[a], digits[b], digits[c], digits[d]",
    "                if not first or not second then return nil end",
    "                local high = first * 4 + math.floor(second / 16)",
    "                if third and fourth then",
    "                    chunks[#chunks + 1] = string.char(high, (second % 16) * 16 + math.floor(third / 4), (third % 4) * 64 + fourth)",
    "                elseif i + 3 == #encoded and d == 61 and (third or c == 61) then",
    "                    chunks[#chunks + 1] = third and string.char(high, (second % 16) * 16 + math.floor(third / 4)) or string.char(high)",
    "                else",
    "                    return nil",
    "                end",
    "            end",
    "            local data = table.concat(chunks)",
    "            if data:sub(1, 4) == \"\\137PNG\" or data:sub(1, 3) == \"\\255\\216\\255\" then return data end",
    "        end",
    "        local function drawBackground(x, y, w, h)",
    "            local now = tick()",
    "            if type(readfile) == \"function\" and now >= (nextBackgroundRead or 0) then",
    "                nextBackgroundRead = now + 0.75",
    "                local ok, version = pcall(readfile, backgroundPath .. \"-version.txt\")",
    "                if ok and version ~= backgroundVersion then",
    "                    local loaded, encoded = pcall(readfile, backgroundPath .. \".txt\")",
    "                    if loaded and type(encoded) == \"string\" then",
    "                        local decoded = decodeBackground(encoded)",
    "                        if decoded then background, backgroundVersion = decoded, version end",
    "                    end",
    "                end",
    "            end",
    "            if background then picture(\"__menu_background\", background, x, y, w, h, 2, 0.42) end",
    "        end",
}, "\n") .. "\n"
local pageStart=source:find("    local function drawPage(",1,true)
local pageEnd=pageStart and source:find("    local function drawWindow(",pageStart,true)
assert(pageStart and pageEnd,"Nova scroll layout changed")
source=source:sub(1,pageStart-1)..smoothScrollSource..menuBackgroundSource..source:sub(pageEnd)
-- Consume wheel updates even while the menu is closed so old input is discarded.
local wheelFrame = "        readInput()"
local wheelFrameStart, wheelFrameEnd = source:find(wheelFrame, 1, true)
assert(wheelFrameStart, "Nova input loop changed")
source = source:sub(1, wheelFrameEnd) .. [=[

        local wheelNow = tick()
        local bridgeDelta = readWheelBridge(wheelNow)
        wheelDelta = -nativeWheelDelta
        nativeWheelDelta = 0
        if wheelNow - lastNativeWheel > 0.2 then
            wheelDelta = bridgeDelta
        end
        if type(isrbxactive) == "function" and not isrbxactive() then wheelDelta = 0 end]=] .. source:sub(wheelFrameEnd + 1)
source = source:gsub("alive = false\n        if saveAt", "alive = false\n        if wheelConnection then pcall(function() wheelConnection:Disconnect() end) end\n        if saveAt", 1)
local ownedDrawings={}
local removedDrawings=setmetatable({}, {__mode="k"})
local function removeOwnedDrawing(drawing)
    if not drawing or removedDrawings[drawing] then return true end
    -- Mark BEFORE invoking native destruction: nested unloads and the menu's
    -- own wipe must never remove the same native handle twice.
    removedDrawings[drawing]=true
    pcall(function() drawing.Visible=false end)
    local ok,result=pcall(function() return drawing:Remove() end)
    if not ok or result==false then
        ok,result=pcall(function() return drawing:Destroy() end)
    end
    return ok and result~=false
end
ownedDrawings.remove=removeOwnedDrawing
local function clearOwnedDrawings()
    while #ownedDrawings>0 do
        removeOwnedDrawing(table.remove(ownedDrawings))
    end
end
-- Track only objects created by this copy of Nova, without replacing global Drawing.
-- Matcha may not run short-lived spawned button callbacks reliably.
source=source:gsub("task%.spawn%(callback, el%)","callback(el)")
-- A button can unload during frame(); remove anything drawn later in that frame.
source=source:gsub("local ok, err = pcall%(frame%)","local ok, err = pcall(frame)\n        if not alive then pcall(wipe) end")
source=source:gsub("Drawing%.new","abaOwnedDrawingNew")
source=source:gsub("([%w_%.]+):Remove%(%)","abaOwnedDrawingRemove(%1)")
source=table.concat({
    "local abaNativeDrawingNew=Drawing.new",
    "local abaOwnedDrawings=_G.ABATimingOwnedDrawings",
    "local abaOwnedDrawingRemove=abaOwnedDrawings.remove",
    "local function abaOwnedDrawingNew(kind)",
    "    local object=abaNativeDrawingNew(kind)",
    "    abaOwnedDrawings[#abaOwnedDrawings+1]=object",
    "    return object",
    "end",
    "",
}, "\n")..source
-- Let Nova display, save and capture the Gojo middle-mouse shortcut.
source=source:gsub("local KEY_NAME = {}", 'VK.MButton=0x04\nKEY_LABEL[0x04]="Middle Mouse"\nlocal KEY_NAME = {}',1)
-- Add a numeric entry field to Head Ride sliders using Nova's text focus.
local sliderValueStart, sliderValueEnd = source:find([=[
        local shown = tostring(el.Value) .. (el.Suffix or "")
        mtext(shown, x + w - 12 - textWidth(shown, 13), y + 15, C.dim, 13, 5)]=], 1, true)
assert(sliderValueStart, "Nova slider layout changed")
source = source:sub(1, sliderValueStart - 1) .. [=[
        local shown = tostring(el.Value) .. (el.Suffix or "")
        if el.Flag and el.Flag:sub(1, 5) == "ride_" then
            local bx, by, bw, bh = x + w - 88, y + 4, 76, 21
            local focused = focus == el.id
            rect(bx, by, bw, bh, C.panel, 4, 4)
            border(bx, by, bw, bh, focused and C.accent or C.line, 4, 4)
            if focused then shown = focusValue .. "|" end
            if clicked(bx, by, bw, bh) and not focused then
                blur()
                focus, focusValue = el.id, ""
                focusCommit = function(value)
                    local number = tonumber(value)
                    if number and number == number and math.abs(number) < math.huge then
                        el:Set(number)
                    end
                end
            end
        end
        mtext(shown, x + w - 17 - textWidth(shown, 13), y + 15, C.dim, 13, 5)]=] .. source:sub(sliderValueEnd + 1)
-- Sample key state even while a text field or key picker owns the input.
source = source:gsub("        if binding or focus then return end\n        for _, tab", "        local acceptsKeys = not binding and not focus and (not isrbxactive or isrbxactive() == true)\n        for _, tab", 1)
source = source:gsub("local hit, down = key%(el.Value%)", "local hit, down = key(el.Value)\n                    hit, down = hit and acceptsKeys, down and acceptsKeys", 1)
source = source:gsub("local function picture%(key, data, x, y, w, h, z%)", "local function picture(key, data, x, y, w, h, z, alpha)", 1)
source = source:gsub('put%(o, c, "ZIndex", z or 4%) put%(o, c, "Transparency", Fade%)', 'put(o, c, "ZIndex", z or 4) put(o, c, "Transparency", (alpha or 1) * Fade)', 1)
source = source:gsub("        rect%(x, y, w, h, C.bg, 1, 10%)", "        rect(x, y, w, h, C.bg, 1, 10)\n        drawBackground(x + SIDEBAR, y, w - SIDEBAR, h)", 1)
-- Toggles are session-only. Keep persistence for sliders, binds and colours.
source=source:gsub('local hint = keyLabel%(toggleVK%) %.%. " hides"','',1)
local footerChanges
source,footerChanges=source:gsub('text%(fitText%(hint, SIDEBAR %- 28, 12%), x %+ 16, y %+ h %- 26, C.faint, 12, 5%)','',1)
assert(footerChanges==1,"Nova footer layout changed")
local toggleLoadChanges,toggleSaveChanges
source,toggleLoadChanges=source:gsub('if el.Flag and saved%[el.Flag%] ~= nil then',
    'if el.Kind ~= "Toggle" and el.Flag and saved[el.Flag] ~= nil then',1)
source,toggleSaveChanges=source:gsub('data%[flag%] = v',
    'if el.Kind ~= "Toggle" then data[flag] = v end',1)
assert(toggleLoadChanges==1 and toggleSaveChanges==1,"Nova toggle persistence layout changed")
local colorWheelImage
pcall(function()
    local wheelURL="https://raw.githubusercontent.com/7000000000000000a0-design/wtffloll3/main/assets/color-wheel.png"
    if type(httpget)=="function" then colorWheelImage=httpget(wheelURL)else colorWheelImage=game:HttpGet(wheelURL)end
end)
local positionOffset,guiSizeOffset,visualEngineOffset,viewMatrixOffset,renderDimensionsOffset,partPrimitiveOffset,primitivePositionOffset
-- Matcha's screen coordinates can be unreliable on rotated BillboardGui bars.
-- The reference script reads the UDim2 X.Scale float instead; never write memory.
if type(memory_read) == "function" then
    local ok,data=pcall(function()
        local body
        if type(httpget)=="function" then body=httpget("https://offsets.imtheo.lol/Offsets.json")
        else body=game:HttpGet("https://offsets.imtheo.lol/Offsets.json") end
        return game:GetService("HttpService"):JSONDecode(body)
    end)
    if not ok or type(data)~="table" or type(data.Offsets)~="table" then
        data=nil
    else
        for _,name in ipairs({"GuiObject","BasePart","Primitive","VisualEngine"}) do
            if type(data.Offsets[name])~="table" then data.Offsets[name]=nil end
        end
    end
    local value=ok and data and data.Offsets and data.Offsets.GuiObject and data.Offsets.GuiObject.Position
    if type(value)=="string" then value=tonumber(value) end
    if type(value)=="number" and value>0 and value<8192 and value%4==0 then positionOffset=value end
    local sizeValue=ok and data and data.Offsets and data.Offsets.GuiObject and data.Offsets.GuiObject.Size
    if type(sizeValue)=="string" then sizeValue=tonumber(sizeValue) end
    if type(sizeValue)=="number" and sizeValue>0 and sizeValue<8192 and sizeValue%4==0 then guiSizeOffset=sizeValue end
    local offsets=ok and data and data.Offsets
    local primitive=offsets and offsets.BasePart and tonumber(offsets.BasePart.Primitive)
    local position=offsets and offsets.Primitive and tonumber(offsets.Primitive.Position)
    if primitive and position and primitive>0 and primitive<8192 and position>0 and position<8192 then
        partPrimitiveOffset,primitivePositionOffset=primitive,position
    end
    local visual=ok and data and data.Offsets and data.Offsets.VisualEngine
    if visual then
        local pointer,matrix=tonumber(visual.Pointer),tonumber(visual.ViewMatrix)
        if pointer and pointer>4096 and pointer<1073741824 and matrix and matrix>0 and matrix<8192 then
            visualEngineOffset,viewMatrixOffset=pointer,matrix
            renderDimensionsOffset=tonumber(visual.Dimensions)
        end
    end
end
if _G.ABAStartupToken~=startupToken then return end
local previousNova,previousDrawings=_G.Nova,_G.ABATimingOwnedDrawings
_G.ABATimingOwnedDrawings=ownedDrawings
_G.Nova=nil
local loaded,library=pcall(function() return loadstring(source)() end)
local Nova=loaded and (library or _G.Nova) or nil
if not Nova or type(Nova.CreateWindow)~="function" then
    _G.Nova=previousNova;_G.ABATimingOwnedDrawings=previousDrawings
    clearOwnedDrawings()
    error("Nova menu library did not load; existing menu was preserved")
end
_G.ABATimingOwnedDrawings=ownedDrawings
_G.Nova=Nova
local state
local windowOK,window=pcall(function() return Nova:CreateWindow({Title="lol", ColorWheelImage=colorWheelImage, Folder="hahahahahaha", ConfigName="menu-colors", ToggleKey="RightShift", Open=false, Size={480,380}, OnUnload=function()
    if state then state.Destroy() end
end}) end)
if not windowOK or not window then
    _G.Nova=previousNova;_G.ABATimingOwnedDrawings=previousDrawings
    clearOwnedDrawings();error("Menu construction failed; existing menu was preserved")
end
if _G.ABAStartupToken~=startupToken then
    pcall(function() window:Destroy() end);clearOwnedDrawings();return
end
_G.ABAStartupToken=nil
if old and old.Destroy then pcall(old.Destroy) end
pcall(function() window:Toggle(true) end)
if window.SettingsTab and window.SettingsTab.elements then
    local rows=window.SettingsTab.elements
    for i=#rows,1,-1 do
        local name=tostring(rows[i].Name or "")
        local text=tostring(rows[i].Text or "")
        if name:find("Mouse offset",1,true)==1 or text:find("Made with Nova",1,true)==1 or name:find("Made with Nova",1,true)==1 then
            table.remove(rows,i)
        elseif name=="Unload" then
            rows[i].Callback=function() if state then state.Destroy()end end
        end
    end
end
local tab = window:Tab("Timings")

local enabled, alive, clicked = false, true, false
-- Matcha builds may omit RunService signals. Keep each subscription owned
-- by this script and fall back to a cancellable task loop when necessary.
local inputOwnerToken={}
local releaseHub=_G.ABAInputReleaseHub
if type(releaseHub)~="table" or type(releaseHub.owners)~="table" or type(releaseHub.pending)~="table" then
    releaseHub={owners={},pending={}};_G.ABAInputReleaseHub=releaseHub
end
local function tryPhysicalRelease(key)
    local fn
    if key==1 then fn=mouse1release elseif key==2 then fn=mouse2release else fn=keyrelease end
    if type(fn)~="function" then return false end
    local ok,result
    if key==1 or key==2 then ok,result=pcall(fn) else ok,result=pcall(fn,key) end
    return ok and result~=false
end
local function drainPendingReleases()
    for key,owner in pairs(releaseHub.pending) do
        if releaseHub.owners[key]~=owner then releaseHub.pending[key]=nil
        elseif tryPhysicalRelease(key) then
            releaseHub.pending[key]=nil;releaseHub.owners[key]=nil
        end
    end
end
local function startReleaseWorker()
    if releaseHub.running then return end
    local spawnFn=task and task.spawn or spawn
    local waitFn=task and task.wait or wait
    if type(spawnFn)~="function" or type(waitFn)~="function" then return end
    releaseHub.running=true
    local started=pcall(spawnFn,function()
        while next(releaseHub.pending)~=nil do
            waitFn(.05);drainPendingReleases()
        end
        releaseHub.running=false
    end)
    if not started then releaseHub.running=false end
end
local function claimInput(key)
    releaseHub.owners[key]=inputOwnerToken;releaseHub.pending[key]=nil
end
local function releaseOwnedInput(key)
    if releaseHub.owners[key]~=inputOwnerToken then return true end
    if tryPhysicalRelease(key) then
        releaseHub.pending[key]=nil;releaseHub.owners[key]=nil;return true
    end
    releaseHub.pending[key]=inputOwnerToken;startReleaseWorker();return false
end
local refreshServices
local function connectFrame(signalName,callback,interval)
    interval=interval or 1/60
    local stopped,lastError,running=false,nil,false
    local function dispatch(dt)
        if stopped or not alive or running then return end
        running=true
        drainPendingReleases()
        if refreshServices then pcall(refreshServices) end
        local ok,err=pcall(callback,dt)
        running=false
        if not ok and tostring(err)~=lastError then
            lastError=tostring(err);print("[Update loop] "..lastError)
        elseif ok then lastError=nil end
    end
    local lastSignal=tick and tick() or os.clock()
    local ok,connection=pcall(function()
        local service=game:GetService("RunService")
        local signal=service and service[signalName]
        if signal then return signal:Connect(function(dt)
            lastSignal=tick and tick() or os.clock()
            dispatch(dt)
        end) end
    end)
    if ok and connection then
        if task and type(task.spawn)=="function" and type(task.wait)=="function" then
            task.spawn(function()
                local previous=lastSignal
                while alive and not stopped do
                    task.wait(interval)
                    if stopped or not alive then break end
                    drainPendingReleases()
                    local now=tick and tick() or os.clock()
                    if now-lastSignal>.1 then
                        dispatch(math.max(0,now-previous))
                    end
                    previous=now
                end
            end)
        end
        return {Disconnect=function()
            stopped=true;pcall(function() connection:Disconnect() end)
        end}
    end
    local spawnFn=task and task.spawn or spawn
    local waitFn=task and task.wait or wait
    if type(spawnFn)~="function" or type(waitFn)~="function" then
        print("[Update loop] No signal or task scheduler available for "..signalName)
        return {Disconnect=function() stopped=true end}
    end
    spawnFn(function()
        local previous=tick and tick() or os.clock()
        while alive and not stopped do
            waitFn(interval)
            local now=tick and tick() or os.clock()
            dispatch(math.max(0,now-previous));previous=now
        end
    end)
    return {Disconnect=function() stopped=true end}
end
local lastNanamiClick=-math.huge
local prompts = {}
local armedUntil,lastKeys,lastNanamiCharacter=0,{},nil
local connection, lastStatus, lastError
local destroyHeadRide
local destroyMahoragaCounter
local destroyPlayerESP
local destroyPlayersTab
local releaseMacroInputs
local macroBusy=false
local destroyInputBuffer,suspendInputBuffer,inputBufferToggleKey
local destroyBlockWatcher,blockDetectionHeld,blockDetectionClaimsKey

local function message(text)
    if text~=lastStatus then
        lastStatus=text
    end
end
tab:Toggle({Name="Auto Nanami", Default=false, Callback=function(on)
    enabled=on; prompts={}; clicked=false;armedUntil=0;lastKeys={};lastNanamiCharacter=nil
    message(on and "Waiting for your Nanami move..." or "Auto Nanami: OFF")
end})

state = {}
function state.Destroy()
    if not alive then return end
    alive=false; enabled=false
    if destroyBlockWatcher then pcall(destroyBlockWatcher) end
    if releaseMacroInputs then pcall(releaseMacroInputs) end
    if destroyInputBuffer then pcall(destroyInputBuffer) end
    if destroyPlayersTab then pcall(destroyPlayersTab) end
    if destroyPlayerESP then pcall(destroyPlayerESP) end
    if destroyMahoragaCounter then pcall(destroyMahoragaCounter) end
    if destroyHeadRide then pcall(destroyHeadRide) end
    if connection then pcall(function()connection:Disconnect()end);connection=nil end
    pcall(function()window:Toggle(false)end)
    pcall(function()window:Destroy()end)
    clearOwnedDrawings()
    -- Also catch any final objects created by a menu frame already in progress.
    if task and type(task.spawn)=="function" then
        task.spawn(function()
            for _=1,3 do task.wait();clearOwnedDrawings() end
        end)
    end
    if _G.NanamiTimingMatcha == state then _G.NanamiTimingMatcha=nil end
    if _G.ABATimingOwnedDrawings==ownedDrawings then _G.ABATimingOwnedDrawings=nil end
end
_G.NanamiTimingMatcha=state

local players=startupPlayers
local world=startupWorld
-- Shared whitelist: stable account IDs, plus a username fallback for runtimes
-- which do not expose UserId. All player-aware features consult this service.
local playerWhitelist={}
_G.ABAPlayerWhitelist=playerWhitelist
local rosterPlayers={}
local nextServiceRefresh=0
refreshServices=function()
    local now=tick and tick() or os.clock()
    if now<nextServiceRefresh then return end
    nextServiceRefresh=now+.75
    local fresh=resolveService("Players")
    local localPlayer
    pcall(function() localPlayer=fresh.LocalPlayer end)
    if fresh and localPlayer and fresh~=players then players=fresh;rosterPlayers={} end
    local freshWorld=resolveService("Workspace")
    if freshWorld then world=freshWorld end
end
local function whitelistIdentity(player)
    if not player then return nil end
    local ok,name=pcall(function() return tostring(player.Name) end)
    if not ok then return nil end
    local idOK,id=pcall(function() return player.UserId end)
    if idOK and type(id)=="number" and id>0 then return "id:"..tostring(id),name end
    return "name:"..name:lower(),name
end
local function isPlayerWhitelisted(player)
    local identity,name=whitelistIdentity(player)
    return identity~=nil and (playerWhitelist[identity]==true
        or playerWhitelist["name:"..name:lower()]==true)
end
local function setPlayerWhitelist(identity,name,on)
    playerWhitelist[identity]=on and true or nil
    playerWhitelist["name:"..name:lower()]=on and true or nil
end
local function playerOwner(object)
    if not object then return nil end
    local current=object
    for depth=1,8 do
        local ok,address=pcall(function() return current.Address end)
        for _,player in ipairs(rosterPlayers) do
            if current==player then return player end
            local match,found=pcall(function()
                local character=player.Character
                return character and (current==character or (ok and address and address>0 and character.Address==address))
            end)
            if match and found then return player end
        end
        local parentOK,parent=pcall(function() return current.Parent end)
        if not parentOK or not parent or parent==current then break end
        current=parent
    end
    return nil
end
local function isWhitelistedObject(object)
    local owner=playerOwner(object)
    return owner and isPlayerWhitelisted(owner) or false
end
local function whitelistBlocksInput()
    if next(playerWhitelist)==nil then return false end
    -- Only block inputs when an exposed target belongs to a protected player.
    -- This does not attempt to intercept manual actions or game damage.
    local targetGetters={get_aimbot_target,get_silent_aim_target,get_triggerbot_target}
    for i=1,3 do
        local getter=targetGetters[i]
        if type(getter)=="function" then
            local ok,target=pcall(getter)
            if ok and target and isWhitelistedObject(target) then return true end
        end
    end
    local ok,target=pcall(function() return players.LocalPlayer:GetMouse().Target end)
    return ok and target and isWhitelistedObject(target) or false
end
local function mountDisplayNameResolver()
    local cache={}
    local function userId(player)
        local id
        pcall(function() id=player.UserId end)
        if type(id)=="number" and id==id and id>0 and id<9007199254740991 and id%1==0 then return id end
    end
    local function validName(value)
        return type(value)=="string" and value~="" and #value<=256
    end
    local function accountName(id)
        if type(httpget)~="function" then return nil end
        local body=httpget("https://users.roblox.com/v1/users/"..string.format("%.0f",id))
        if type(body)~="string" or #body>65536 then return nil end
        local data
        pcall(function()
            local http=game:GetService("HttpService")
            data=http:JSONDecode(body)
        end)
        if type(data)=="table" and tonumber(data.id)==id and validName(data.displayName) then return data.displayName end
        -- Some Matcha builds omit HttpService. Plain JSON strings can still
        -- be read safely; escaped strings require the proper decoder above.
        local returnedId=tonumber(body:match([=["id"%s*:%s*(%d+)]=]))
        local name=body:match([=["displayName"%s*:%s*"([^"\]*)"]=])
        if returnedId==id and validName(name) then return name end
    end
    if task and type(task.spawn)=="function" and type(task.wait)=="function" then
        task.spawn(function()
            while alive do
                local now=tick and tick() or os.clock()
                local present={}
                local pending
                for _,player in ipairs(rosterPlayers) do
                    local id=userId(player)
                    if id then
                        present[id]=true
                        local entry=cache[id]
                        if not entry then entry={nextTry=0};cache[id]=entry end
                        entry.lastSeen=now
                        if not pending and now>=entry.nextTry then pending=id end
                    end
                end
                for id,entry in pairs(cache) do
                    if not present[id] and now-(entry.lastSeen or now)>60 then cache[id]=nil end
                end
                if pending then
                    local entry=cache[pending]
                    entry.nextTry=now+60
                    local ok,name=pcall(accountName,pending)
                    if not alive then break end
                    if ok and validName(name) then entry.name=name;entry.nextTry=now+600 end
                end
                task.wait(.5)
            end
        end)
    end
    return function(player,fallback)
        local id=userId(player)
        local entry=id and cache[id]
        if entry and validName(entry.name) then return entry.name end
        local direct,humanoidName
        pcall(function() direct=player.DisplayName end)
        if validName(direct) and direct~=fallback then return direct end
        pcall(function()
            local character=player.Character
            local humanoid=character and character:FindFirstChildOfClass("Humanoid")
            humanoidName=humanoid and humanoid.DisplayName
        end)
        if validName(humanoidName) and humanoidName~=fallback then return humanoidName end
        return validName(direct) and direct or fallback
    end
end
local displayNameFor=mountDisplayNameResolver()

local function mountPlayersTab()
    local page=window:Tab("Players")
    page:Paragraph({Name="Whitelist",Content="Turn on a player to exclude them from targeting, ESP and player counters."})
    local status=page:Paragraph({Name="Server players",Content="Loading players..."})
    local rows={}
    local stopped=false
    local function refreshRoster()
        refreshServices()
        local ok,list=pcall(function() return players:GetPlayers() end)
        if not ok or type(list)~="table" then return end
        rosterPlayers=list
        table.sort(list,function(a,b) return tostring(a.Name):lower()<tostring(b.Name):lower() end)
        local visibleRows={}
        for _,player in ipairs(list) do
            local identity,name=whitelistIdentity(player)
            if identity then
                local row=rows[identity]
                local display=name
                pcall(function()
                    if player.DisplayName and player.DisplayName~=name then display=tostring(player.DisplayName).." (@"..name..")" end
                end)
                if player==players.LocalPlayer then display=display.." (you)" end
                if not row then
                    local flag="player_whitelist_"..identity:gsub("[^%w_]","_")
                    row=page:Toggle({Name=display,Flag=flag,Default=isPlayerWhitelisted(player),
                        Callback=function(on) setPlayerWhitelist(identity,name,on==true) end})
                    row.whitelistRosterRow=true
                    rows[identity]=row
                    setPlayerWhitelist(identity,name,row.Value==true)
                end
                row.Name=display
                visibleRows[#visibleRows+1]=row
            end
        end
        -- Reuse controls and their saved flags. Remove departed rows from the
        -- visible page without creating duplicates when accounts respawn/rejoin.
        for i=#page.elements,1,-1 do
            if page.elements[i].whitelistRosterRow then table.remove(page.elements,i) end
        end
        for _,row in ipairs(visibleRows) do page.elements[#page.elements+1]=row end
        local count=0
        for _,player in ipairs(list) do if isPlayerWhitelisted(player) then count=count+1 end end
        status:Set(string.format("%d players · %d whitelisted",#list,count))
    end
    pcall(refreshRoster)
    local elapsed=0
    local refreshConnection=connectFrame("Heartbeat",function(dt)
        if stopped or not alive then return end
        elapsed=elapsed+(tonumber(dt) or .016)
        if elapsed<.75 then return end
        elapsed=0;pcall(refreshRoster)
    end)
    return function()
        stopped=true
        if refreshConnection then pcall(function() refreshConnection:Disconnect() end) end
        rosterPlayers={}
    end
end
destroyPlayersTab=mountPlayersTab()


local function readRatio(bar,cutter)
    local ok,value=pcall(function()return cutter.Position.X.Scale end)
    if ok and type(value)=="number" and value>=0 and value<=1 then return value,"local" end
    if positionOffset and type(memory_read)=="function" then
        local success,scale=pcall(function()return memory_read("float",cutter.Address+positionOffset) end)
        if success and type(scale)=="number" and scale==scale and scale>=0 and scale<=1 then return scale,"cursor" end
    end
    local size,pos=bar.AbsoluteSize,bar.AbsolutePosition
    local cutSize,cutPos=cutter.AbsoluteSize,cutter.AbsolutePosition
    if size and pos and cutSize and cutPos and size.X>1 then
        return (cutPos.X+cutSize.X*.5-pos.X)/size.X,"screen fallback"
    end
end
-- Other explicit reaction checks found in .RunOnceLocal.
local flashTab=tab

local function timingIdentity(object)
    if not object then return nil end
    local ok,address=pcall(function() return object.Address end)
    if ok and type(address)=="number" and address==address and address>0 and address<math.huge then return address end
    return object
end
local flash={last=nil,minimum=math.huge,descending=false,fired=false}
local cameraTimingsOn=false
local m1Cooldown,quietAfterNanami=.2,.6
local lastProfileClick=-math.huge


-- GT Goku profiles use the saved camera animation's 60-fps timeline.
-- Cues reproduce the existing downward-then-upward zoom rule, not verified QTE windows.
local gtCameraProfiles={
    ["115027682223739"]={name="SSJ4",frames={40,200,364,507}},
    ["114729164555197"]={name="FullPower",frames={23,62,103,219}},
    ["106522529146940"]={name="QuickSSJ4",frames={33,69,223}},
    ["117772961044160"]={name="Mini4Ku",frames={183,212}},
    ["75854246118526"]={name="AdultDaima4",frames={169,433}},
    ["97822073349491"]={name="ExplosiveKame",frames={95,105,850}},
    ["81873132751170"]={name="SpiritBomb",frames={}},
    ["101369743951516"]={name="GoldenApe",frames={}}, -- Fixed FOV; suppress generic clicks.
}
local gtTrackStates=setmetatable({}, {__mode="k"})
local function updateGTCamera(cam,now)
    local found=false
    local active={}
    for _,rig in ipairs(cam:GetChildren()) do
        if rig.Name=="GTKuCam" then
            local controller=rig:FindFirstChildOfClass("AnimationController")
            local animator=controller and controller:FindFirstChildOfClass("Animator")
            local ok,tracks=pcall(function()
                return animator and animator:GetPlayingAnimationTracks() or controller:GetPlayingAnimationTracks()
            end)
            if ok and tracks then
                for _,track in ipairs(tracks) do
                    local animation=track.Animation
                    local id=animation and tostring(animation.AnimationId):match("%d+")
                    local profile=id and gtCameraProfiles[id]
                    if profile and track.IsPlaying then
                        found=true;active[track]=true
                        local frame=track.TimePosition*60
                        local entry=gtTrackStates[track]
                        if not entry or frame<entry.last-1 then
                            -- Starting midway through a cutscene must not replay old cues.
                            entry={last=frame,fired={}}
                            gtTrackStates[track]=entry
                        else
                            for index,cue in ipairs(profile.frames) do
                                if not entry.fired[index] and frame>cue then
                                    entry.fired[index]=true
                                    -- Cross the start of the outward zoom once; discard stale cues after a stall.
                                    if entry.last<=cue and frame-cue<=6
                                        and now-lastProfileClick>=m1Cooldown
                                        and now-lastNanamiClick>=quietAfterNanami
                                        and type(mouse1click)=="function" then
                                        mouse1click();lastProfileClick=now
                                        print("[ABA Timings] GT Goku "..profile.name.." zoom click; frame="..tostring(cue))
                                    end
                                end
                            end
                            entry.last=frame
                        end
                    end
                end
            end
        end
    end
    for track in pairs(gtTrackStates) do
        if not active[track] then gtTrackStates[track]=nil end
    end
    return found
end

-- Shared camera detector, including GT Goku animation-specific zoom cues.
flashTab:Toggle({Name="Camera Timings",Flag="auto_camera_timings_all",Default=false,Callback=function(on)
    cameraTimingsOn=on
    gtTrackStates=setmetatable({}, {__mode="k"})
    flash={last=nil,minimum=math.huge,descending=false,fired=false}
end})

local resetKokushibo
local cameraTimingSuspended=false
local function suspendCameraTimings()
    if not cameraTimingSuspended then
        if resetKokushibo then resetKokushibo() end
        prompts={};armedUntil=0
        cameraTimingSuspended=true
    end
end

local kokuTab=tab

local kokuOn=false

local koku
resetKokushibo=function() koku={gui=nil,positions={},moved=false,stable=0,fired=false} end
resetKokushibo()
kokuTab:Toggle({Name="Auto Kokushibo",Default=false,Callback=function(on)
    kokuOn=on;resetKokushibo()
end})
local function localXY(obj)
    local function finite(value) return type(value)=="number" and value==value and math.abs(value)<math.huge end
    local ok,x,y=pcall(function() return obj.Position.X.Scale,obj.Position.Y.Scale end)
    if ok and finite(x) and finite(y) then return x,y end
    if positionOffset and type(memory_read)=="function" then
        local success,a,b=pcall(function()
            return memory_read("float",obj.Address+positionOffset),memory_read("float",obj.Address+positionOffset+8)
        end)
        if success and finite(a) and finite(b) then return a,b end
    end
end
local function updateKokushibo(now)
    local player=players.LocalPlayer
    local pg=player and player:FindFirstChild("PlayerGui")
    local gui=pg and pg:FindFirstChild("FrenchKokushibo")
    if not gui then resetKokushibo();return end
    local enabledOK,visible=pcall(function() return gui.Enabled end)
    if enabledOK and visible==false then resetKokushibo();return end
    local key=timingIdentity(gui)
    if key~=koku.gui or (koku.seen and (now<koku.seen or now-koku.seen>.25)) then
        resetKokushibo();koku.gui=key
    end
    koku.seen=now
    local ok,eyes=pcall(function() return gui:GetChildren() end)
    if not ok or type(eyes)~="table" then resetKokushibo();return end
    local changed,count=false,0
    local positions={}
    for _,eye in ipairs(eyes) do
        local readable,x,y=pcall(localXY,eye)
        if readable and x~=nil and y~=nil then
            count=count+1
            local id=timingIdentity(eye)
            local previous=koku.positions[id]
            if previous and (math.abs(x-previous.x)>.000001 or math.abs(y-previous.y)>.000001) then changed=true end
            positions[id]={x=x,y=y}
        end
    end
    if count==0 then resetKokushibo();return end
    if koku.count~=count then koku.moved=false;koku.stable=0;koku.stoppedAt=nil end
    koku.positions=positions;koku.count=count
    if changed then
        koku.moved=true;koku.stable=0;koku.stoppedAt=nil;koku.fired=false
    elseif koku.moved then
        koku.stable=koku.stable+1;koku.stoppedAt=koku.stoppedAt or now
    end
    if koku.fired or not koku.stoppedAt then return end
    if now-koku.stoppedAt>.15 then koku.fired=true;return end
    if koku.stable>=2 and now-koku.stoppedAt>=.035 and type(mouse2click)=="function" then
        if suspendInputBuffer then suspendInputBuffer() end
        local sent,result=pcall(mouse2click)
        if sent and result~=false then koku.fired=true end
    end
end
local function updateOtherTimings()
    if not alive or macroBusy or whitelistBlocksInput() then suspendCameraTimings();return end
    cameraTimingSuspended=false
    local now=tick and tick() or os.clock()
    if cameraTimingsOn then
        local cam=world.CurrentCamera
        local fov=cam and cam.FieldOfView
        if cam and updateGTCamera(cam,now) then
            flash={last=nil,minimum=math.huge,descending=false,fired=false}
        elseif type(fov)=="number" then
            if flash.last then
                local delta=fov-flash.last
                if delta<-.05 then flash.descending=true end
                flash.minimum=math.min(flash.minimum,fov)
                -- Reference MYABA uses a downward-FOV latch followed by any upward edge.
                local endpoint=delta>.0001
                if flash.descending and endpoint and not flash.fired then
                    local ready=now-lastProfileClick>=m1Cooldown and now-lastNanamiClick>=quietAfterNanami
                    if ready and type(mouse1click)=="function" then
                        mouse1click();flash.fired=true
                        lastProfileClick=now
                        
                        print("[ABA Timings v8] Black Flash zoom click; FOV="..tostring(fov)..", minimum="..tostring(flash.minimum))
                    end
                end
            end
            if fov>=65 then flash={last=fov,minimum=fov,descending=false,fired=false}
            else flash.minimum=math.min(flash.minimum,fov);flash.last=fov end
        end
    end
    if kokuOn then updateKokushibo(now) end
end

local function child(parent,name) return parent and parent:FindFirstChild(name) end
local function barsIn(model, results)
    local root=child(model,"HumanoidRootPart")
    if not root then return end
    for _,gui in ipairs(root:GetChildren()) do
        if gui.Name == "NanamiCutGUI" then
            local bar=child(gui,"MainBar")
            local cutter=child(bar,"Cutter")
            if bar and cutter then results[#results+1]={gui=gui,bar=bar,cutter=cutter} end
        end
    end
end
local function locate(character)
    local results={}
    pcall(barsIn,character,results)
    local live=child(world,"Live")
    if live then
        local ok,models=pcall(function() return live:GetChildren() end)
        if ok and type(models)=="table" then
            for _,model in ipairs(models) do
                if model ~= character then pcall(barsIn,model,results) end
            end
        end
    end
    return results
end
local function update()
    if not enabled or not alive then return end
    if type(mouse1click) ~= "function" then message("This runner has no mouse1click API."); return end
    local player=players.LocalPlayer
    local character=player and player.Character
    local identity=timingIdentity(character)
    if identity~=lastNanamiCharacter then
        lastNanamiCharacter=identity;prompts={};armedUntil=0;lastKeys={}
    end
    -- Some builds do not expose NANAMIAIM; arm only from the local move keys.
    local now=tick and tick() or os.clock()
    if type(iskeypressed)=="function" then
        for key=0x31,0x34 do
            local ok,down=pcall(iskeypressed,key)
            if ok and type(down)=="boolean" then
                if down and not lastKeys[key] then armedUntil=now+5 end
                lastKeys[key]=down
            end
        end
    end
    local aiming
    pcall(function() aiming=character and character:GetAttribute("NANAMIAIM") end)
    if not character or (not aiming and now>armedUntil) then
        prompts={}; message("Waiting for your Nanami move..."); return
    end
    local candidates=locate(character)
    local seen={}
    local sent=false
    if #candidates == 0 then message("Waiting for the game's ratio bar...") end
    for _,candidate in ipairs(candidates) do
        local gui,bar,cutter=candidate.gui,candidate.bar,candidate.cutter
        local key=timingIdentity(gui)
        seen[key]=true
        local prompt=prompts[key] or {fired=false}
        prompts[key]=prompt
        local ratio,method=readRatio(bar,cutter)
        if ratio then
            if ratio == ratio and ratio >= -.1 and ratio <= 1.1 then
                -- A reused GUI can contain multiple timing rounds within one move.
                if prompt.last and prompt.last >= .65 and ratio < .3 then prompt.fired=false end
                prompt.last=ratio
                if not prompt.fired then
                    if math.abs(ratio-.7) < .018 and not sent then
                        if suspendInputBuffer then suspendInputBuffer() end
                        local accepted,result=pcall(mouse1click)
                        if accepted and result~=false then
                            prompt.fired=true;sent=true
                            lastNanamiClick=tick and tick() or os.clock()
                            print("[Nanami Timing v3] Click at "..tostring(ratio).." via "..method)
                            message("Timing click sent; watching for the next prompt...")
                        end
                    elseif ratio <= .72 then
                        message("Tracking: "..tostring(math.floor(ratio*100+.5)).."%")
                    end
                end
            …32930 tokens truncated…correct
            -- HUD variant/InfoTag also works for moves lacking Slot markers.
            if move.moveObject then
                local title,target=selectedMove(player,character,move.moveObject,move.moveConfig,move.slot)
                move.name=title
                move.guardbreak=readGuardbreak(player,move.moveObject,move.moveConfig,move.slot,title,target)
            end
            if move.guardbreak==nil then move.guardbreak=hudGuardbreak(player,move.slot,move.name) end
            if record then
                move.cd,move.source=trackCooldown(record.cooldowns,tostring(move.instance),move.cd,move.source,now)
            end
            local history=record and record.cooldowns[tostring(move.instance)]
            if number(move.cd) and move.cd<20 and history and number(history.endsAt) then
                move.cooldownEndsAt=history.endsAt
                move.cooldownSeconds=cooldownSeconds(history,now)
                move.cooldownFreshUntil=(history.seen or now)+.5
            end
        end
        if record then
            for key in pairs(record.cooldowns) do if not present[key] then record.cooldowns[key]=nil end end
        end
        table.sort(moves,function(a,b)
            if (a.slot or 99)~=(b.slot or 99) then return (a.slot or 99)<(b.slot or 99) end
            return a.name<b.name
        end)
        return moves
    end
    local function notify(title,text)
        pcall(function() window:Notify({Title=title,Content=text}) end)
    end
    local function captureTick(list,now)
        if not capture then return end
        local job=capture
        local function line(text) if #job.lines<1400 then job.lines[#job.lines+1]=text end end
        for _,player in ipairs(list) do
            local key=playerKey(player)
            local rows=readMoves(player,player.Character)
            local using=child(player.Character,"UsingSkill")
            local skill="none"
            if using then pcall(function() skill=tostring(using.Value) end) end
            local parts={"skill="..skill,"character="..tostring(characterKey(player.Character))}
            local record=records[key]
            for _,move in ipairs(rows) do
                local displayed="not rendered"
                for _,shown in ipairs(record and record.moves or {}) do
                    if shown.slot==move.slot and shown.name==move.name then
                        displayed=tostring(shown.cd).."/"..shown.source;break
                    end
                end
                parts[#parts+1]=tostring(move.slot)..":"..move.name.."="..tostring(move.cd).."/"..move.source.." display="..displayed
            end
            local state=table.concat(parts,"; ")
            local changed=job.last[key]~=state
            if changed then
                job.last[key]=state
                line(string.format("%.2fs %s%s %s",now-job.start,key,key==playerKey(players.LocalPlayer) and " SELF" or " OTHER",state))
            end
            if changed then
                local pack=child(player,"Backpack")
                local ok,children=pcall(function() return pack and pack:GetChildren() or {} end)
                if ok then
                    for _,move in ipairs(children) do
                        if child(move,".Config") then
                            local ok,address=pcall(function() return move.Address end)
                            if ok and number(address) and address>0 and type(memory_read)=="function" then
                                local success,header=pcall(function()
                                    local container=memory_read("uintptr_t",address+0x48)
                                    if not number(container) or container<4096 then return "no storage" end
                                    local values={}
                                    for offset=0,0x30,8 do values[#values+1]=string.format("+%X=%s",offset,tostring(memory_read("uintptr_t",container+offset))) end
                                    return table.concat(values," ")
                                end)
                                local storageKey=key.."/"..tostring(move.Name)
                                local text=success and header or "unreadable"
                                if job.headers[storageKey]~=text then
                                    job.headers[storageKey]=text
                                    line("STORAGE "..storageKey.." "..text)
                                end
                            end
                        end
                    end
                end
            end
        end
        if now>=job.finish then
            capture=nil
            local report=table.concat(job.lines,"\n")
            local copied=false
            if type(setclipboard)=="function" then copied=pcall(setclipboard,report) end
            if not copied and type(toclipboard)=="function" then copied=pcall(toclipboard,report) end
            local saved=false
            if type(writefile)=="function" then saved=pcall(writefile,"aba-cooldown-timeline.txt",report) end
            print(report)
            notify("Cooldown recording finished",copied and "Report copied. Paste it into this chat." or saved and "Saved aba-cooldown-timeline.txt in the Matcha workspace." or "Report printed in Matcha output.")
        end
    end
    local function set(d,key,value)
        if removedDrawings[d] then return end
        local values=drawingValues[d]
        if not values then values={};drawingValues[d]=values end
        if values[key]~=value then d[key]=value;values[key]=value end
    end
    local function hide(record)
        for _,d in pairs(record.drawings) do pcall(function() set(d,"Visible",false) end) end
    end
    local function release(record)
        hide(record)
        for _,d in pairs(record.drawings) do
            removeOwnedDrawing(d)
            for i=#ownedDrawings,1,-1 do if ownedDrawings[i]==d then table.remove(ownedDrawings,i);break end end
            drawingValues[d]=nil
        end
        record.drawings={}
    end
    local function project(position,camera,frame)
        return projectToScreen(position,camera,frame)
    end
    local function projectAnchor(record,position,camera,frame,now)
        -- Root position is the sole world anchor; never average screen samples.
        return project(position,camera,frame)
    end
    local function object(record,key,kind)
        local d=record.drawings[key]
        if d then return d end
        d=Drawing.new(kind);record.drawings[key]=d;ownedDrawings[#ownedDrawings+1]=d
        d.Visible=false;d.Transparency=1;d.ZIndex=kind=="Text" and 902 or 900
        if kind=="Text" then d.Size=14;d.Font=2;d.Center=false;d.Outline=true
        else d.Filled=true end
        return d
    end
    local function label(record,key,text,x,y,color)
        if not number(x) or not number(y) or math.abs(x)>1e7 or math.abs(y)>1e7 then return end
        local d=object(record,key,"Text")
        set(d,"Text",text);set(d,"Position",Vector2.new(x,y));set(d,"Color",color);set(d,"Visible",true)
        record.used[key]=true
    end
    local function square(record,key,x,y,w,h,color)
        if not number(x) or not number(y) or not number(w) or not number(h)
            or math.abs(x)>1e7 or math.abs(y)>1e7 or w<0 or h<0 or w>16384 or h>16384 then return end
        local d=object(record,key,"Square")
        set(d,"Position",Vector2.new(x,y));set(d,"Size",Vector2.new(w,h));set(d,"Color",color);set(d,"Visible",w>0 and h>0)
        record.used[key]=true
    end
    local function refreshBodyBounds(record,character,root,now)
        if record.bounds and now<(record.nextBounds or 0) then return end
        local function dimension(part,axis,fallback)
            local ok,value=pcall(function() return part.Size[axis] end)
            if ok and number(value) and value>0 then return value end
            return fallback
        end
        local head=child(character,"Head")
        local torso=child(character,"UpperTorso") or child(character,"Torso")
        local arm=child(character,"LeftUpperArm") or child(character,"Left Arm")
        local leg=child(character,"Left Leg") or child(character,"Right Leg")
        local foot=child(character,"LeftFoot") or child(character,"RightFoot")
        local rootHalf=dimension(root,"Y",2)/2
        local headHeight=dimension(head,"Y",1)
        local legHeight=dimension(leg,"Y",2)
        if foot then
            legHeight=dimension(child(character,"LeftUpperLeg"),"Y",1)
                +dimension(child(character,"LeftLowerLeg"),"Y",1)+dimension(foot,"Y",1)
        end
        local hip
        pcall(function()
            local hum=character:FindFirstChildOfClass("Humanoid")
            if number(hum.HipHeight) and hum.HipHeight>=0 then hip=hum.HipHeight end
        end)
        local upper=rootHalf+headHeight+.5
        local lower=rootHalf+(foot and (hip or legHeight) or legHeight+(hip or 0))
        local halfWidth=dimension(torso,"X",2)/2+dimension(arm,"X",1)+.15
        record.bounds={upper=upper,lower=lower,halfWidth=halfWidth}
        record.nextBounds=now+.25
    end
    local function freshRootPosition(root)
        if partPrimitiveOffset and primitivePositionOffset and type(memory_read)=="function" then
            local ok,result=pcall(function()
                local primitive=memory_read("uintptr_t",root.Address+partPrimitiveOffset)
                if not number(primitive) or primitive<4096 then return nil end
                local address=primitive+primitivePositionOffset
                local x=memory_read("float",address)
                local y=memory_read("float",address+4)
                local z=memory_read("float",address+8)
                if not number(x) or not number(y) or not number(z) or math.abs(x)>1e7 or math.abs(y)>1e7 or math.abs(z)>1e7 then return nil end
                return Vector3.new(x,y,z)
            end)
            if ok and result then return result end
        end
        return root.Position
    end
    local function bodyBounds(record,character,root,camera,rootPosition,rootPoint,frame,now)
        local bounds=record.bounds
        if not bounds then return nil end
        local upper,lower,halfWidth=bounds.upper,bounds.lower,bounds.halfWidth
        local center=rootPosition or root.Position
        local point=rootPoint or project(center,camera,frame)
        if not point or not number(point.X) or not number(point.Y) then return nil end
        frame=frame or screenProjection(camera)
        local scale
        -- Derive size from one captured camera pose, not differences between
        -- screen projections sampled at different points in camera motion.
        if frame and frame.nativeESP then
            -- One captured camera pose determines scale analytically. Never
            -- subtract projections sampled on opposite sides of a camera update,
            -- which amplifies a small timing difference into a large size jump.
            local m=frame.scaleCamera
            if m and frame.focal then
                local depth=-((center.X-m[1])*m[6]+(center.Y-m[2])*m[9]+(center.Z-m[3])*m[12])
                if depth>.01 then scale=frame.focal/depth end
            end
            if (not number(scale) or scale<=0) and number(record.lastScale) then scale=record.lastScale end
        elseif frame and frame.renderer then
            local m=frame.renderer
            local depth=m[13]*center.X+m[14]*center.Y+m[15]*center.Z+m[16]
            if depth>.01 then scale=frame.pixelsPerDepth/depth end
        elseif frame and frame.focal then
            local depth
            if frame.matrix then
                local m=frame.matrix
                depth=-((center.X-m[1])*m[6]+(center.Y-m[2])*m[9]+(center.Z-m[3])*m[12])
            elseif frame.position and frame.forward then
                pcall(function()
                    local relative=center-frame.position
                    depth=relative.X*frame.forward.X+relative.Y*frame.forward.Y+relative.Z*frame.forward.Z
                end)
            end
            if (not number(depth) or depth<=.01) and frame.position then
                pcall(function() depth=(center-frame.position).Magnitude end)
            end
            if number(depth) and depth>.01 then scale=frame.focal/depth end
        end
        if not number(scale) or scale<=0 then
            -- Older runners may not expose camera basis/FOV. This is only a size
            -- fallback; the position still comes from the single root projection.
            local top,topVisible=project(center+Vector3.new(0,upper,0),camera,frame)
            local bottom,bottomVisible=project(center-Vector3.new(0,lower,0),camera,frame)
            if top and bottom and topVisible~=false and bottomVisible~=false then
                scale=math.abs(bottom.Y-top.Y)/(upper+lower)
            end
            if not number(scale) or scale<.1 then scale=record.lastScale or 12 end
        end
        -- Position and scale share one world anchor and projection backend.
        -- No screen-space inertia, prediction, median sampling or catch-up drift.
        record.lastScale=scale
        local height=(upper+lower)*scale
        if height<3 then height=3;scale=height/(upper+lower) end
        if not number(height) or height<=0 then return nil end
        local maxHeight=math.max(64,(frame and frame.height or camera.ViewportSize.Y)*2)
        if height>maxHeight then scale=maxHeight/(upper+lower);height=maxHeight end
        record.lastScale=scale
        return point.X-halfWidth*scale,point.X+halfWidth*scale,
            point.Y-upper*scale,math.max(3,height)
    end
    local function verticalMeter(record,key,ratio,x,top,height,color)
        -- Keep a small percentage just outside each vertical mode line.
        local percentKey=key.."Percent"
        local percent=object(record,percentKey,"Text")
        local uiScale=math.min(1.35,math.max(.3,height/160))
        set(percent,"Size",math.max(6,math.floor(12*uiScale+.5)))
        set(percent,"Center",true)
        local percentGap=math.max(7,22*uiScale)
        local percentX=key=="mode2" and x+percentGap or x-percentGap
        local lineWidth=math.max(1,2*uiScale)
        local borderWidth=math.max(.5,uiScale)
        local value=ratio~=nil and string.format("%.0f%%",math.max(0,math.min(1,ratio))*100) or "--%"
        label(record,percentKey,value,percentX,top,color)
        square(record,key.."Outline",x-borderWidth,top-borderWidth,lineWidth+borderWidth*2,height+borderWidth*2,Color3.fromRGB(15,15,18))
        set(record.drawings[key.."Outline"],"ZIndex",900)
        if ratio~=nil then
            local fill=height*math.max(0,math.min(1,ratio))
            square(record,key.."Fill",x,top+height-fill,lineWidth,fill,color)
            set(record.drawings[key.."Fill"],"ZIndex",901)
        end
    end
    local function moveBox(record,index,move,x,y,w,h,now)
        local key="moveBox"..index
        local value=move.cd
        local known=number(value)
        local ready=known and value>=20
        local tint=move.guardbreak==true and Color3.fromRGB(0,110,255) or Color3.fromRGB(250,0,0)
        local radius=math.min(w,h)*.16
        square(record,key.."Body",x,y,w,h,tint)
        set(record.drawings[key.."Body"],"ZIndex",901)
        pcall(function() set(record.drawings[key.."Body"],"Corner",radius) end)
        -- cd is readiness on a 0..20 scale: 0 = just used, 20 = ready.
        -- Keep the bottom edge fixed so the gray area drains downward.
        local remaining=known and (1-math.max(0,math.min(20,value))/20) or 0
        local overlayHeight=h*remaining
        -- Clip the cooldown fill to the rounded silhouette so gray does not
        -- square off the bottom corners as the move approaches readiness.
        if overlayHeight>0 then
            local cuts={0}
            for part=1,8 do cuts[#cuts+1]=radius*part/8 end
            cuts[#cuts+1]=h-radius
            for part=1,8 do cuts[#cuts+1]=h-radius+radius*part/8 end
            for part=1,#cuts-1 do
                local first=math.max(cuts[part],h-overlayHeight)
                local last=cuts[part+1]
                if last>first then
                    local edge=math.min(first,h-last)
                    local inset=0
                    if edge<radius then
                        local dy=radius-math.max(0,edge)
                        inset=radius-math.sqrt(math.max(0,radius*radius-dy*dy))
                    end
                    local fillKey=key.."Cooldown"..part
                    square(record,fillKey,x+inset,y+first,math.max(0,w-inset*2),last-first,Color3.fromRGB(11,2,2))
                    set(record.drawings[fillKey],"ZIndex",902)
                    set(record.drawings[fillKey],"Transparency",1)
                end
            end
        end
        local function text(suffix,text,tx,ty,size,center)
            local d=object(record,key..suffix,"Text")
            size=math.max(1,math.min(32,math.floor(size+.5)))
            set(d,"Size",size);set(d,"Center",center);set(d,"ZIndex",903)
            label(record,key..suffix,text,tx,ty,white)
        end
        local textScale=math.min(w/64,h/64)
        local stateSize=math.max(2,math.floor(8*textScale+.5))
        local slotSize=math.max(2,math.floor(10*textScale+.5))
        local padding=math.max(1,2*textScale)
        text("Slot",tostring(move.slot or index),x+padding,y+padding,slotSize,false)
        local name=tostring(move.name or "Unknown")
        local width=math.max(1,w-padding*2)
        local top=y+padding+slotSize
        local bottom=y+h-padding-(not ready and stateSize+1 or 0)
        local available=math.max(1,bottom-top)
        local longest=1
        for word in name:gmatch("%S+") do longest=math.max(longest,#word) end
        -- Fit complete words first, then wrap all lines. Never abbreviate names.
        local nameSize=math.max(1,math.floor(math.min(14*textScale,width/(longest*.65))))
        local function wrap(size)
            local maxChars=math.max(1,math.floor(width/(size*.65)))
            local lines,current={},""
            for token in name:gmatch("%S+") do
                local word=token
                while #word>maxChars do
                    if current~="" then lines[#lines+1]=current;current="" end
                    lines[#lines+1]=word:sub(1,maxChars);word=word:sub(maxChars+1)
                end
                if #current+#word+1>maxChars and current~="" then
                    lines[#lines+1]=current;current=word
                else current=current=="" and word or current.." "..word end
            end
            if current~="" then lines[#lines+1]=current end
            if #lines==0 then lines={"Unknown"} end
            return lines
        end
        local lines=wrap(nameSize)
        while nameSize>1 and #lines*(nameSize+1)>available do
            nameSize=nameSize-1;lines=wrap(nameSize)
        end
        local lineHeight=math.min(nameSize+1,available/math.max(1,#lines))
        local nameY=top+math.max(0,(available-#lines*lineHeight)/2)
        for row,line in ipairs(lines) do
            text("Name"..row,line,x+w/2,nameY+(row-1)*lineHeight,nameSize,true)
        end
        local seconds=number(move.cooldownSeconds) and move.cooldownSeconds or nil
        if seconds and number(move.cooldownEndsAt) then
            if now>(move.cooldownFreshUntil or 0) then seconds=nil
            else seconds=math.min(seconds,math.max(1,math.ceil(move.cooldownEndsAt-now-.000001))) end
        end
        local state=not known and "UNKNOWN" or ready and "READY"
            or (seconds and (math.max(1,math.ceil(seconds-.000001)).."s") or "...")
        local stateY=y+h-stateSize-padding
        if not ready then text("State",state,x+w/2,stateY,stateSize,true) end
    end
    local function spectatorState(player)
        local teamName
        pcall(function()
            local team=player.Team
            teamName=type(team)=="string" and team or team.Name
        end)
        if type(teamName)=="string" then
            teamName=teamName:lower():gsub("[^%w]","")
            if teamName:find("spectat",1,true) then return "Spectator" end
            if teamName:find("bench",1,true) then return "Benched" end
            -- ABA's leaderboard uses both "AFK" and ".AFK".
            if teamName:find("afk",1,true) then return "AFK" end
            if teamName:find("lobby",1,true) or teamName:find("waiting",1,true) then return "Lobby" end
        end
        local character
        pcall(function() character=player.Character end)
        for _,container in pairs({player,character}) do
            for _,key in ipairs({"Spectating","Spectator","IsSpectator","SpectatorMode"}) do
                local ok,value=pcall(function() return container:GetAttribute(key) end)
                if ok and value==true then return "Spectator" end
                local marker=child(container,key)
                pcall(function() value=marker and marker.Value end)
                if value==true then return "Spectator" end
            end
        end
        local gui=child(child(player,"PlayerGui"),"Spectate")
        if gui then
            local disabled=false
            pcall(function() disabled=gui.Enabled==false or gui.Visible==false end)
            if not disabled then return "Spectator" end
        end
        return nil
    end
    local espView={spectating=false,teams={},roles={},reference=nil,team=nil}
    local nextESPViewRead,teamReferenceSignature,lastTeamStatus=0,nil,nil
    local function espTeamKey(player)
        local neutral
        pcall(function() neutral=player.Neutral end)
        if neutral==true then return nil end
        local team
        pcall(function() team=player.Team end)
        local name
        if type(team)=="string" then name=team
        elseif team then pcall(function() name=team.Name end) end
        if type(name)~="string" or name=="" then return nil end
        name=name:lower():match("^%s*(.-)%s*$")
        local normalized=name:gsub("[^%w]","")
        if normalized=="" or normalized=="neutral" then return nil end
        return name
    end
    local function refreshESPView(list,now)
        if now<nextESPViewRead then return end
        nextESPViewRead=now+.1
        local me=players.LocalPlayer
        local teams,roles,owners,byName={},{},{},{}
        local options={}
        for _,player in ipairs(list) do
            local key=playerKey(player)
            teams[key]=espTeamKey(player)
            roles[key]=spectatorState(player)
            byName[key]=player
            if player~=me and not roles[key] and teams[key] then options[#options+1]=key end
            local character
            pcall(function() character=player.Character end)
            if character then
                owners[characterKey(character)]=player
                local root=child(character,"HumanoidRootPart")
                local hum
                pcall(function() hum=character:FindFirstChildOfClass("Humanoid") end)
                if root then owners[characterKey(root)]=player end
                if hum then owners[characterKey(hum)]=player end
            end
        end
        table.sort(options);table.insert(options,1,"Auto")
        local signature=table.concat(options,"\0")
        if signature~=teamReferenceSignature then teamReference:Refresh(options,true);teamReferenceSignature=signature end
        local camera=world.CurrentCamera
        local subject,watched
        pcall(function() subject=camera.CameraSubject end)
        for _=1,8 do
            if not subject then break end
            watched=owners[characterKey(subject)]
            if watched then break end
            local parent
            pcall(function() parent=subject.Parent end)
            if parent==subject then break end
            subject=parent
        end
        local inactive=true
        pcall(function()
            local character=me.Character
            local hum=character and character:FindFirstChildOfClass("Humanoid")
            inactive=not character or not hum or hum.Health<=0
        end)
        local spectating=roles[playerKey(me)]~=nil or (inactive and watched~=nil and watched~=me)
        -- Resolve only current camera evidence. A saved team reference is never
        -- evidence of which player the camera is currently following.
        if spectating then
            if watched and (watched==me or roles[playerKey(watched)] or not teams[playerKey(watched)]) then watched=nil end
            local focus
            pcall(function() focus=camera.Focus.Position end)
            if focus then
                local focused,nearest,second,subjectDistance
                for _,player in ipairs(list) do
                    if player~=me and not roles[playerKey(player)] and teams[playerKey(player)] then
                        local ok,distance=pcall(function()
                            local root=child(player.Character,"HumanoidRootPart")
                            return root and (root.Position-focus).Magnitude
                        end)
                        if ok and number(distance) then
                            if watched and playerKey(player)==playerKey(watched) then subjectDistance=distance end
                            if not nearest or distance<nearest then
                                second=nearest;nearest=distance;focused=player
                            elseif not second or distance<second then second=distance end
                        end
                    end
                end
                local clearFocus=nearest and nearest<=6 and (not second or second-nearest>=2)
                if not watched then
                    if clearFocus then watched=focused end
                elseif subjectDistance and subjectDistance>12 then
                    -- Scripted spectator cameras can leave CameraSubject pointing
                    -- at the old fighter after changing their actual focus.
                    watched=clearFocus and focused or nil
                end
            end
        end
        local reference=me
        if spectating then
            local choice=tostring(teamReference.Value or "Auto")
            reference=choice~="Auto" and byName[choice] or watched
            if reference and (roles[playerKey(reference)] or not teams[playerKey(reference)]) then reference=nil end
        end
        local referenceKey=reference and playerKey(reference)
        espView={spectating=spectating,teams=teams,roles=roles,reference=reference,
            watched=spectating and watched or nil,team=referenceKey and teams[referenceKey]}
        local text
        if not spectating then text="Playing · using your team"
        elseif watched then text="Watching "..displayNameFor(watched,playerKey(watched)).." · team filter: "..tostring(espView.team or "no team")
        elseif reference then text="Spectating · team reference: "..displayNameFor(reference,referenceKey)
        else text="Spectating · select a Spectator team reference to hide teammates" end
        if text~=lastTeamStatus then pcall(function() teamStatus:Set(text) end);lastTeamStatus=text end
    end
    local function espPlayerVisible(player)
        if isPlayerWhitelisted(player) then return false end
        local key=playerKey(player)
        if espView.spectating then
            -- Only match participants belong in spectator ESP. An avatar can
            -- still be alive elsewhere in the map while AFK, neutral or benched.
            if not spectatingOn.Value or espView.roles[key] or not espView.teams[key] then return false end
        end
        if teamFilter.Value and player~=players.LocalPlayer and espView.team then
            local team=espView.teams[key]
            if team and team==espView.team then return false end
        end
        return true
    end
    local function espViewOrigin(camera)
        -- Visibility range follows the view, including spectating/freecam.
        -- An inactive local avatar can be parked far outside the arena.
        local origin
        pcall(function() origin=camera.CFrame.Position end)
        if not origin then pcall(function() origin=camera.Position end) end
        if not origin then
            pcall(function()
                local me=players.LocalPlayer
                local root=child(me and me.Character,"HumanoidRootPart")
                origin=root and root.Position
            end)
        end
        return origin
    end
    local function preparePlayer(player,record,now)
        if isPlayerWhitelisted(player) then hide(record);return end
        local character=player.Character
        local identity=characterKey(character)
        if record.character~=identity then
            hide(record);record.character=identity;record.bounds=nil;record.poseMotion=nil;record.lastScale=nil;record.moveTextLayouts=nil;record.boxSide=nil;record.nextRead=0;record.mode=nil;record.lastModeRead=nil;record.lastMode2Read=nil;record.mode2=nil;record.mode2Source=nil;record.showMode2=false;record.previousModeCharge=nil;record.inferredMode=false;record.moves={};record.cooldowns={};record.lastMovesRead=nil
        end
        if not modeOn.Value and not movesOn.Value then hide(record);return end
        local me=players.LocalPlayer
        if not espPlayerVisible(player) then hide(record);return end
        local head=child(character,"Head") or child(character,"HumanoidRootPart")
        local root=child(character,"HumanoidRootPart") or child(character,"UpperTorso") or child(character,"Torso")
        local humanoid=character and character:FindFirstChildOfClass("Humanoid")
        local camera=world.CurrentCamera
        if not head or not root or not camera or (humanoid and humanoid.Health<=0) then hide(record);return end
        local healthOK,health,maximum=pcall(function() return humanoid.Health,humanoid.MaxHealth end)
        record.healthRatio=healthOK and number(health) and number(maximum) and maximum>0
            and math.max(0,math.min(1,health/maximum)) or nil
        record.health=record.healthRatio~=nil and math.max(0,math.min(maximum,health)) or nil
        record.maxHealth=record.healthRatio~=nil and maximum or nil
        local okDistance,distance=pcall(function()
            local origin=espViewOrigin(camera)
            return (head.Position-origin).Magnitude
        end)
        if not espView.spectating and okDistance and number(distance) and distance>range.Value then hide(record);return end
        if now>=record.nextRead then
            if modeOn.Value then
                local success,value=pcall(readMode,player,character)
                if success and number(value) then
                    record.mode=value;record.lastModeRead=now
                end
                -- A transient wrapper/discovery failure must not erase a valid
                -- reading. Character changes already clear this cached value.
                local secondOk,secondValue,secondSource=pcall(readMode,player,character,true)
                if secondOk and number(secondValue) then
                    record.mode2=secondValue;record.mode2Source=secondSource;record.lastMode2Read=now
                elseif not record.lastMode2Read or now-record.lastMode2Read>.5 then
                    record.mode2=nil;record.mode2Source=nil;record.showMode2=false
                end
                if not record.lastModeRead or now-record.lastModeRead>.5 then record.mode=nil end
            end
            if movesOn.Value then
                local success,value=pcall(readMoves,player,character,record,now)
                if success and type(value)=="table" and #value>0 then
                    record.moves=value;record.lastMovesRead=now
                elseif not record.lastMovesRead or now-record.lastMovesRead>.5 then
                    record.moves={}
                end
            end
            record.showMode2=showSecondaryMode(player,character,record,record.mode2Source)
            record.nextRead=now+.05
        end
        refreshBodyBounds(record,character,root,now)
        return {player=player,record=record,character=character,root=root}
    end
    local function updatePlayer(player,record,now,frame,sample)
        local character,root=sample.character,sample.root
        local camera=frame and frame.camera
        local rootPosition=sample.position
        if not camera or not rootPosition then hide(record);return end
        local point,visible,depth=projectAnchor(record,rootPosition,camera,frame,now)
        if not point or (depth and depth<=0) then hide(record);return end
        local left,right,top,bodyHeight=bodyBounds(record,character,root,camera,rootPosition,point,frame,now)
        local view=frame and {X=frame.width,Y=frame.height} or camera.ViewportSize
        local inside=point.X>=0 and point.Y>=0 and point.X<=view.X and point.Y<=view.Y
        if not left or right<0 or left>view.X or top+bodyHeight<0 or top>view.Y
            or (visible==false and inside) then hide(record);return end
        record.used={}
        if modeOn.Value and not sidebarOn.Value then
            local ratio=record.mode
            if left then
                if ratio~=nil then verticalMeter(record,"mode",ratio,left-5,top,bodyHeight,modeRed) end
                if record.mode2~=nil and record.showMode2 then
                    verticalMeter(record,"mode2",record.mode2,right+3,top,bodyHeight,secondPurple)
                end
            end
        end
        if movesOn.Value then
            local slotCount=math.max(1,#record.moves)
            for _,move in ipairs(record.moves) do
                if number(move.slot) and move.slot>=1 and move.slot<=99 and move.slot%1==0 then
                    slotCount=math.max(slotCount,move.slot)
                end
            end
            -- At 100%, fit the full stack to the mode lines. Scale only the
            -- move cards, their text and gaps by the user's size preference.
            local gap=math.min(4,bodyHeight/(slotCount*12))
            local available=math.max(0,bodyHeight-gap*(slotCount-1))
            local sizeMultiplier=math.max(.25,math.min(2,(tonumber(moveSize.Value) or 100)/100))
            local cardSize=available/slotCount*sizeMultiplier
            gap=gap*sizeMultiplier
            local cardScale=cardSize/64
            -- Stable player-relative offsets. Do not flip sides or clamp the
            -- stack against the screen edge independently of the character.
            local boxX=right+math.max(18,math.min(64,46*cardScale))
            local boxY=top
            if #record.moves==0 then
                moveBox(record,1,{name="Moves",source="unknown"},boxX,boxY,cardSize,cardSize,now)
            else
                for i,move in ipairs(record.moves) do
                    local slot=number(move.slot) and move.slot>=1 and move.slot<=99
                        and move.slot%1==0 and move.slot or i
                    moveBox(record,i,move,boxX,boxY+(slot-1)*(cardSize+gap),cardSize,cardSize,now)
                end
            end
        end
        for key,d in pairs(record.drawings) do if not record.used[key] then set(d,"Visible",false) end end
    end
    local preparedPlayers,latestPlayerList={},{}
    local function reportPlayerError(record,player,err)
        hide(record)
        local message=tostring(err)
        if record.lastError~=message then
            record.lastError=message
            print("[ESP] "..tostring(player.Name)..": "..message)
        end
    end
    local lastRefreshError
    local function refreshPlayerData()
        while not stopped and alive do
            local passOK,passError=pcall(function()
            if refreshServices then refreshServices() end
            local ok,list=pcall(function() return players:GetPlayers() end)
            if ok and type(list)=="table" then
                latestPlayerList=list
                refreshESPView(list,tick and tick() or os.clock())
                local present={}
                local me=playerKey(players.LocalPlayer)
                local batchStarted=tick and tick() or os.clock()
                for _,player in ipairs(list) do
                    if stopped or not alive then return end
                    local identity=playerKey(player)
                    if (identity~=me or selfOn.Value) and not isPlayerWhitelisted(player) then
                        present[identity]=true
                        local record=records[identity]
                        if not record then record={drawings={},nextRead=0,moves={}};records[identity]=record end
                        local now=tick and tick() or os.clock()
                        local success,sample=pcall(preparePlayer,player,record,now)
                        if success then preparedPlayers[identity]=sample
                        else preparedPlayers[identity]=nil;reportPlayerError(record,player,sample) end
                    end
                    local batchNow=tick and tick() or os.clock()
                    if batchNow-batchStarted>=.003 then
                        task.wait()
                        batchStarted=tick and tick() or os.clock()
                    end
                end
                local removed={}
                for identity in pairs(records) do
                    if not present[identity] then removed[#removed+1]=identity end
                end
                for _,identity in ipairs(removed) do
                    preparedPlayers[identity]=nil
                    release(records[identity]);records[identity]=nil
                    if sidebarRecords[identity] then release(sidebarRecords[identity]);sidebarRecords[identity]=nil end
                end
            else
                preparedPlayers={}
                for _,record in pairs(records) do hide(record) end
            end
            end)
            if not passOK then
                preparedPlayers={}
                for _,record in pairs(records) do hide(record) end
                if lastRefreshError~=tostring(passError) then
                    lastRefreshError=tostring(passError);print("[ESP refresh] "..lastRefreshError)
                end
            else lastRefreshError=nil end
            task.wait(.025)
        end
    end
    local function sidebarMoveCount(moves)
        local count=math.max(4,#moves)
        for _,move in ipairs(moves) do
            local slot=tonumber(move.slot)
            if slot and slot>=1 and slot<=99 and slot%1==0 then count=math.max(count,slot) end
        end
        return count
    end
    local function sidebarMoveSize(width,count,scale)
        local gap=4*scale
        local multiplier=math.max(.25,math.min(2,(tonumber(moveSize.Value) or 100)/100))
        local groups=math.ceil(math.max(4,count)/2)
        local nameWidth=math.min(110*scale,width*.34)
        local base=math.max(1,(width-nameWidth-2*groups*gap)/(groups*2))
        local size=base*multiplier
        -- Larger preferences wrap each side into rows instead of silently
        -- clamping the slider. The username keeps its reserved centre column.
        local columns=math.max(1,math.min(groups,math.floor((width-nameWidth)/(2*(size+gap))+.00001)))
        local rows=math.ceil(groups/columns)
        return size,gap,columns,rows*size+(rows-1)*gap
    end
    local function sidebarLayout(viewWidth,viewHeight,count,requestedPage,entries)
        local scale=math.max(.65,math.min(1.3,viewHeight/900))
        local left=16*scale
        local top=viewHeight*.20
        local width=math.min(viewWidth-left*2,math.max(220*scale,math.min(340*scale,viewWidth*.21)))
        local rowHeight=82*scale
        if movesOn.Value then
            local largestCard=0
            for _,entry in ipairs(entries or {}) do
                local _,_,_,height=sidebarMoveSize(width,sidebarMoveCount(entry.sample.record.moves),scale)
                largestCard=math.max(largestCard,height)
            end
            rowHeight=rowHeight+math.max(0,largestCard+8*scale-23*scale)
        end
        local rows=math.max(1,math.floor((viewHeight-top-42*scale)/rowHeight))
        local pages=math.max(1,math.ceil(count/rows))
        local page=math.max(1,math.min(pages,math.floor(requestedPage or 1)))
        return {scale=scale,left=left,top=top,width=width,rowHeight=rowHeight,
            rows=rows,pages=pages,page=page,first=(page-1)*rows+1,last=math.min(count,page*rows)}
    end
    local function hideSidebar()
        for _,record in pairs(sidebarRecords) do hide(record) end
        hide(sidebarFooter)
    end
    local function sidebarMeter(record,key,ratio,x,y,width,height,segments,color,scale)
        local border=2*scale
        local dark=Color3.fromRGB(32,35,38)
        square(record,key.."Border",x-border,y-border,width+border*2,height+border*2,dark)
        set(record.drawings[key.."Border"],"Corner",3*scale)
        set(record.drawings[key.."Border"],"ZIndex",900)
        local trackColor=Color3.fromRGB(175,195,205)
        square(record,key.."Track",x,y,width,height,trackColor)
        set(record.drawings[key.."Track"],"ZIndex",901)
        set(record.drawings[key.."Track"],"Transparency",.13)
        if number(ratio) then
            local fill=width*math.max(0,math.min(1,ratio))
            if fill>0 then
                square(record,key.."Fill",x,y,fill,height,color)
                set(record.drawings[key.."Fill"],"ZIndex",902)
            end
        end
        -- The reference uses four health sections and ten dashed mode sections.
        for section=1,segments-1 do
            local sx=x+width*section/segments
            for dash=0,2 do
                local stripe=key.."Tick"..section.."_"..dash
                square(record,stripe,sx-scale*.5,y+height*dash/3,scale,math.max(scale,height/4),dark)
                set(record.drawings[stripe],"ZIndex",903)
            end
        end
    end
    local function renderSidebar()
        if not sidebarOn.Value or not modeOn.Value then hideSidebar();return end
        local camera=world.CurrentCamera
        if not camera then hideSidebar();return end
        local view=camera.ViewportSize
        local entries={}
        for identity,sample in pairs(preparedPlayers) do
            if espPlayerVisible(sample.player) then entries[#entries+1]={identity=identity,sample=sample} end
        end
        -- Alphabetical order is independent of camera direction and distance.
        table.sort(entries,function(a,b) return a.identity<b.identity end)
        local layout=sidebarLayout(view.X,view.Y,#entries,sidebarPage,entries)
        sidebarPage=layout.page
        local scale=layout.scale
        local now=tick and tick() or os.clock()
        local green=Color3.fromRGB(0,255,0)
        local sidebarModeRed=Color3.fromRGB(235,35,35)
        local seen={}
        for index=layout.first,layout.last do
            local entry=entries[index]
            local identity=entry.identity
            local displayName=displayNameFor(entry.sample.player,identity)
            seen[identity]=true
            local data=entry.sample.record
            local row=sidebarRecords[identity]
            if not row then row={drawings={},used={}};sidebarRecords[identity]=row end
            row.used={}
            local x,y=layout.left,layout.top+(index-layout.first)*layout.rowHeight
            local width=layout.width
            local moveCount=sidebarMoveCount(data.moves)
            local size,gap,columns,headerHeight=sidebarMoveSize(width,moveCount,scale)
            local groupCount=math.ceil(moveCount/2)
            local headerShift=movesOn.Value and math.max(0,headerHeight+8*scale-23*scale) or 0
            local nameWidth=movesOn.Value and width-2*columns*(size+gap) or width
            local name=object(row,"Name","Text")
            set(name,"Size",math.max(1,math.floor(math.min(16*scale,nameWidth/(math.max(1,#displayName)*.65)))))
            set(name,"Center",true)
            label(row,"Name",displayName,x+width/2,y+(movesOn.Value and headerHeight/2 or 0),modeRed)
            sidebarMeter(row,"Health",data.healthRatio,x,y+23*scale+headerShift,width,15*scale,4,green,scale)
            if data.health~=nil and data.maxHealth~=nil then
                local hpText=object(row,"HealthText","Text")
                local hpSize=math.max(8,math.floor(12*scale+.5))
                set(hpText,"Size",hpSize);set(hpText,"Center",true);set(hpText,"ZIndex",904)
                label(row,"HealthText",string.format("%.0f / %.0f",math.ceil(data.health),math.ceil(data.maxHealth)),
                    x+width/2,y+(23+15/2)*scale+headerShift,white)
            end
            sidebarMeter(row,"Mode",data.mode,x+4*scale,y+44*scale+headerShift,width-8*scale,12*scale,10,sidebarModeRed,scale)
            if data.mode2~=nil and data.showMode2 then
                -- The third row is exclusively the actual secondary-mode reading.
                sidebarMeter(row,"Mode2",data.mode2,x+4*scale,y+62*scale+headerShift,width-8*scale,12*scale,10,secondPurple,scale)

            end
            if movesOn.Value then
                local moves={}
                for _,move in ipairs(data.moves) do moves[#moves+1]=move end
                table.sort(moves,function(a,b) return (tonumber(a.slot) or 99)<(tonumber(b.slot) or 99) end)
                if #moves==0 then moves[1]={name="Moves",source="unknown"} end
                for index,move in ipairs(moves) do
                    local slot=tonumber(move.slot) or index
                    if slot<1 or slot>99 or slot%1~=0 then slot=index end
                    local onRight=slot>groupCount
                    local sideIndex=(onRight and slot-groupCount or slot)-1
                    local column=sideIndex%columns
                    local rowIndex=math.floor(sideIndex/columns)
                    local cardX=onRight and x+width-columns*size-(columns-1)*gap+column*(size+gap)
                        or x+column*(size+gap)
                    moveBox(row,index,move,cardX,y+rowIndex*(size+gap),size,size,now)
                end
            end
            for key,drawing in pairs(row.drawings) do
                if not row.used[key] then set(drawing,"Visible",false) end
            end
        end
        for identity,record in pairs(sidebarRecords) do
            if not seen[identity] then hide(record) end
        end
        hide(sidebarFooter)
        if layout.pages>1 then
            sidebarFooter.used={}
            local footer=object(sidebarFooter,"Page","Text")
            set(footer,"Size",math.max(8,math.floor(11*scale+.5)))
            set(footer,"Center",true)
            label(sidebarFooter,"Page",string.format("Page %d/%d · Players %d–%d of %d",layout.page,layout.pages,layout.first,layout.last,#entries),
                layout.left+layout.width/2,layout.top+layout.rows*layout.rowHeight,white)
        end
    end
    local sidebarLastError
    local function renderESP()
        if stopped or not alive then return end
        local sidebarOK,sidebarError=pcall(renderSidebar)
        if not sidebarOK then
            hideSidebar()
            if tostring(sidebarError)~=sidebarLastError then
                sidebarLastError=tostring(sidebarError)
                print("[Mode sidebar] "..sidebarLastError)
            end
        else sidebarLastError=nil end
        if sidebarOn.Value and modeOn.Value then
            for _,record in pairs(records) do hide(record) end
            return
        end
        if not modeOn.Value and not movesOn.Value then
            for _,record in pairs(records) do hide(record) end
            return
        end
        local now=tick and tick() or os.clock()
        local list=latestPlayerList
        local samples={}
        -- Only current root positions, one camera and drawing updates run here.
        -- No GetPlayers, move discovery, HUD scans, tags or rig-size reads.
        for _,cached in pairs(preparedPlayers) do
            if not espPlayerVisible(cached.player) then hide(cached.record)
            else
                local sample={player=cached.player,record=cached.record,character=cached.character,root=cached.root}
                local success,position=pcall(freshRootPosition,sample.root)
                if success and position then
                    sample.position=position;samples[#samples+1]=sample
                else reportPlayerError(sample.record,sample.player,position) end
            end
        end
        -- Native ESP frames bypass the strict raw-matrix acceptance gate which
        -- froze old drawings during camera movement and caused catch-up jumps.
        local frame=screenProjection(world.CurrentCamera,true)
        if not frame then
            for _,sample in ipairs(samples) do hide(sample.record) end
            return
        end
        for _,sample in ipairs(samples) do
            local success,err=pcall(updatePlayer,sample.player,sample.record,now,frame,sample)
            if not success then reportPlayerError(sample.record,sample.player,err)
            else sample.record.lastError=nil end
        end
        if capture then
            local success,err=pcall(captureTick,list,now)
            if not success then
                capture=nil
                print("[ESP recording] "..tostring(err))
                notify("Cooldown recording failed","See Matcha output for the recording error.")
            end
        end
    end
    local renderConnection,renderBinding
    local lastRenderSignal=-math.huge
    local function onRender()
        if stopped or not alive then return end
        lastRenderSignal=tick and tick() or os.clock()
        renderESP()
    end
    pcall(function()
        if type(RunService.BindToRenderStep)=="function" then
            local name="ABAModeESP_"..tostring(state)
            RunService:BindToRenderStep(name,201,onRender)
            renderBinding=name
        end
    end)
    if not renderBinding then
        pcall(function() renderConnection=connectFrame("RenderStepped",onRender) end)
    end
    heartbeat=connectFrame("Heartbeat",function()
        if stopped or not alive then return end
        local now=tick and tick() or os.clock()
        if now-lastRenderSignal>.1 then renderESP() end
    end)
    task.spawn(refreshPlayerData)
    return function()
        if stopped then return end
        stopped=true
        capture=nil
        preparedPlayers={}
        if renderBinding then pcall(function() RunService:UnbindFromRenderStep(renderBinding) end) end
        if renderConnection then pcall(function() renderConnection:Disconnect() end) end
        if heartbeat then pcall(function() heartbeat:Disconnect() end) end
        for _,record in pairs(records) do release(record) end
        for _,record in pairs(sidebarRecords) do release(record) end
        release(sidebarFooter)
        sidebarRecords={};records={}
    end
end
destroyPlayerESP=mountPlayerESP()


-- Reads the same replicated value as aba.rbxl's built-in spin GUI.
local function mountMahoragaCounter()
    local RunService = game:GetService("RunService")
    local counterTab = window:Tab("Mahoraga")
    counterTab:Section("Wheel spin counter")
    local showSelf = counterTab:Toggle({Name="Show my wheel bar", Default=true, Flag="mahoraga_self"})
    local barColor = counterTab:Colorpicker({Name="Bar colour", Default=Color3.fromRGB(35,255,0), Flag="mahoraga_bar_color"})

    local stopped, elapsed = false, 0
    local bar = {}
    local barSignature, barVisible
    local heartbeat
    local function hide(drawing)
        if drawing then pcall(function() if drawing.Visible then drawing.Visible=false end end) end
    end
    local function barObject(key, kind, layer)
        if bar[key] then return bar[key] end
        local d=Drawing.new(kind)
        bar[key]=d
        ownedDrawings[#ownedDrawings+1]=d
        d.Visible=false; d.Transparency=1; d.ZIndex=layer
        if kind=="Square" or kind=="Circle" then d.Filled=true end
        if kind=="Circle" then d.NumSides=24 end
        return d
    end
    local function rectangle(key,x,y,w,h,r,g,b,layer)
        local d=barObject(key,"Square",layer)
        d.Position=Vector2.new(x,y); d.Size=Vector2.new(w,h)
        d.Color=Color3.fromRGB(r,g,b); d.Visible=w>0 and h>0
        return d
    end
    local function hideBar()
        if not barVisible then return end
        for _,d in pairs(bar) do hide(d) end
        barVisible=false
        barSignature=nil
    end
    local function roundedRectangle(key,x,y,w,h,r,color,layer)
        if w<=0 or h<=0 then
            for _,suffix in ipairs({"body","middle","tl","tr","bl","br"}) do hide(bar[key..suffix]) end
            return
        end
        r=math.min(r,w/2,h/2)
        local function square(suffix,px,py,pw,ph)
            local d=rectangle(key..suffix,px,py,pw,ph,0,0,0,layer)
            d.Color=color
        end
        square("body",x+r,y,w-r*2,h)
        square("middle",x,y+r,w,h-r*2)
        local corners={{"tl",x+r,y+r},{"tr",x+w-r,y+r},{"bl",x+r,y+h-r},{"br",x+w-r,y+h-r}}
        for _,corner in ipairs(corners) do
            local d=barObject(key..corner[1],"Circle",layer)
            d.Position=Vector2.new(corner[2],corner[3]); d.Radius=r
            d.Color=color; d.Visible=true
        end
    end
    local function roundedOutline(x,y,w,h)
        -- Pixel strips form a continuous hollow frame without line-join spikes.
        local thickness,r=7,9
        local innerRadius=r-thickness
        for row=0,r-1 do
            local dy=r-row-.5
            local outer=math.floor(r-math.sqrt(math.max(0,r*r-dy*dy))+.5)
            local inner=w/2
            if row>=thickness then
                local iy=innerRadius-(row-thickness)-.5
                inner=thickness+innerRadius-math.sqrt(math.max(0,innerRadius*innerRadius-iy*iy))
            end
            local edge=math.max(0,math.ceil(inner)-outer)
            if row<thickness then
                rectangle("borderTop"..row,x+outer,y+row,w-outer*2,1,45,45,45,1000)
                rectangle("borderBottom"..row,x+outer,y+h-row-1,w-outer*2,1,45,45,45,1000)
            else
                rectangle("borderTL"..row,x+outer,y+row,edge,1,45,45,45,1000)
                rectangle("borderTR"..row,x+w-outer-edge,y+row,edge,1,45,45,45,1000)
                rectangle("borderBL"..row,x+outer,y+h-row-1,edge,1,45,45,45,1000)
                rectangle("borderBR"..row,x+w-outer-edge,y+h-row-1,edge,1,45,45,45,1000)
            end
        end
        rectangle("borderLeft",x,y+r,thickness,h-r*2,45,45,45,1000)
        rectangle("borderRight",x+w-thickness,y+r,thickness,h-r*2,45,45,45,1000)
    end
    local function drawBar(camera,count)
        local viewport=camera.ViewportSize
        local spins=math.max(0,math.min(4,math.floor(count)))
        local tint=barColor.Value
        local signature=table.concat({viewport.X,viewport.Y,spins,tint.R,tint.G,tint.B},":")
        if barVisible and barSignature==signature then return end
        -- Keep the existing objects on screen; never hide/re-show a healthy bar.
        barVisible=true
        local h=math.floor(math.max(120,math.min(640,viewport.Y*.44))+.5)
        h=math.min(h,math.max(20,viewport.Y-32))
        local w=math.floor(math.max(52,math.min(60,viewport.Y*.04))+.5)
        local x,y=4,math.floor(math.max(8,math.min(viewport.Y*.29,viewport.Y-h-8))+.5)
        local inset=7
        local ix,iy,iw,ih=x+inset,y+inset,w-inset*2,h-inset*2
        local ratio=spins/4
        -- A hollow outline keeps the unfilled area fully see-through.
        roundedOutline(x,y,w,h)
        local fillHeight=math.floor(ih*ratio+.5)
        roundedRectangle("fill",ix,iy+ih-fillHeight,iw,fillHeight,4,tint,1002)
        local dark=Color3.new(tint.R*.12,tint.G*.58,tint.B*.12)
        roundedRectangle("shade",ix+iw-7,iy+ih-fillHeight,7,fillHeight,3,dark,1003)
        -- Three interior dividers and the frame define four 25% sections.
        for i=1,3 do
            local gap=4
            local dash=(iw-gap*2)/3
            for j=0,2 do
                rectangle("tick"..i.."_"..j,ix+j*(dash+gap),math.floor(iy+ih*i/4-2),dash,4,45,45,45,1004)
            end
        end
        -- Individual lines avoid executor-specific multiline text layout glitches.
        local lines={"WHEEL","SPINS",spins.."/4",(spins*25).."%"}
        for i,text in ipairs(lines) do
            local label=barObject("label"..i,"Text",1005)
            label.Center=true; label.Outline=true; label.Font=2; label.Size=14
            label.Color=Color3.fromRGB(255,255,255); label.Text=text
            label.Position=Vector2.new(x+w/2,math.floor(y+h/2-38+(i-1)*19))
            label.Visible=true
        end
        barSignature=signature
    end
    local function spinValue(character)
        -- Character wrappers can briefly be unavailable during a respawn.
        local ok,count=pcall(function()
            local value=character and character:FindFirstChild("WheelSpins")
            return value and value.Value
        end)
        if ok and type(count)=="number" and count==count and count>=0 and count<math.huge then
            return count
        end
        return nil
    end
    local lastCounterError
    local function refresh()
        local camera = world.CurrentCamera
        local localPlayer = players.LocalPlayer
        local localCount = localPlayer and spinValue(localPlayer.Character)
        if camera and showSelf.Value and localCount~=nil and not isPlayerWhitelisted(localPlayer) then
            local humanoid=localPlayer.Character:FindFirstChildOfClass("Humanoid")
            if not humanoid or humanoid.Health>0 then drawBar(camera,localCount) else hideBar() end
        else
            hideBar()
        end
    end
    heartbeat = connectFrame("Heartbeat",function(dt)
        if stopped or not alive then return end
        elapsed = elapsed + (tonumber(dt) or 0.1)
        if elapsed < 0.1 then return end
        elapsed = 0
        local ok, err = pcall(refresh)
        if not ok then
            hideBar()
            local text = "Wheel counter unavailable: "..tostring(err)
            if text ~= lastCounterError then
                lastCounterError=text
                print("[Mahoraga] "..text)
            end
        end
    end)
    return function()
        if stopped then return end
        stopped=true
        if heartbeat then pcall(function() heartbeat:Disconnect() end) end
        for _,drawing in pairs(bar) do
            hide(drawing)
            removeOwnedDrawing(drawing)
            for i=#ownedDrawings,1,-1 do
                if ownedDrawings[i]==drawing then table.remove(ownedDrawings,i); break end
            end
        end
        bar={}
    end
end
destroyMahoragaCounter = mountMahoragaCounter()


print("[hahahahahaha] Loaded. Open Timings for Nanami, Camera Timings and Kokushibo, or Head Ride for Head Ride controls. Right Shift shows/hides the menu.")

