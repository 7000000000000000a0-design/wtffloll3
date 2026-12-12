-- Matcha version. Drawing menu provided by Nova (Martinikaws).

-- Background threads: errors inside task.spawn/delay/defer threads used to
-- print as a bare "attempt to call a nil value" with no line number. Route
-- every thread through a guard that prints the error with its traceback,
-- and reports a nil function handed to the scheduler with the caller's line.
local task = (function(real)
    if type(real) ~= "table" or type(real.spawn) ~= "function" then return real end
    local trace = (debug and type(debug.traceback) == "function") and debug.traceback or function(m) return tostring(m) end
    local function guard(fn, where)
        if type(fn) == "thread" then return fn end
        if type(fn) ~= "function" then
            local caller = trace(where .. " was given " .. type(fn) .. " instead of a function", 3)
            return function() print("[hahahahahaha] " .. caller) end
        end
        return function(...)
            local ok, err
            if type(xpcall) == "function" then
                ok, err = xpcall(fn, function(e) return trace(tostring(e), 2) end, ...)
            else
                ok, err = pcall(fn, ...)
            end
            if not ok then print("[hahahahahaha] background error: " .. tostring(err)) end
        end
    end
    local wrapped = setmetatable({}, { __index = real })
    wrapped.spawn = function(fn, ...) return real.spawn(guard(fn, "task.spawn"), ...) end
    if type(real.defer) == "function" then
        wrapped.defer = function(fn, ...) return real.defer(guard(fn, "task.defer"), ...) end
    end
    if type(real.delay) == "function" then
        wrapped.delay = function(t, fn, ...) return real.delay(t, guard(fn, "task.delay"), ...) end
    end
    return wrapped
end)(task)
-- Head Ride used bare wait(); use task.wait so it never depends on a global
-- wait existing in this executor.
local wait = (task and type(task.wait) == "function" and task.wait) or wait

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
-- Set later by the player ESP: reads a value whose correct answer is known
-- (your character name attribute) through the raw attribute reader.
-- Returns true (layout good), false (layout moved) or nil (can't tell yet).
local layoutProbe
local function compatibleMemoryLayout()
    if type(getbase)~="function" or type(memory_read)~="function" then return false end
    -- the probe itself uses the readers that call this function
    if memoryLayoutCache.probing then return true end
    local ok,valid=pcall(function()
        local base=getbase()
        if type(base)~="number" or base<4096 then return false end
        local now=tick and tick() or os.clock()
        if memoryLayoutCache.base==base and now<(memoryLayoutCache.nextCheck or 0) then return memoryLayoutCache.valid end
        local probed=memoryLayoutCache.base==base and memoryLayoutCache.probed or nil
        memoryLayoutCache={base=base,nextCheck=now+.5,valid=false,probed=probed}
        if memory_read("int",base)%65536~=0x5A4D then return false end
        local pe=memory_read("int",base+0x3C)
        if type(pe)~="number" or pe<64 or pe>4096 then return false end
        if memory_read("int",base+pe)~=0x4550 then return false end
        -- The Roblox build these readers were written against.
        local knownBuild=memory_read("int",base+pe+8)==1327875843
            and memory_read("int",base+pe+24+56)==154566656
        if knownBuild then memoryLayoutCache.valid=true;return true end
        -- Any other build (Roblox updates weekly): instead of switching the
        -- attribute/tag readers off, check live whether they still read a
        -- known value correctly. A moved layout fails the probe -> stays off.
        if probed==nil and layoutProbe then
            memoryLayoutCache.probing=true
            local pok,result=pcall(layoutProbe)
            memoryLayoutCache.probing=false
            if pok and type(result)=="boolean" then
                probed=result
                memoryLayoutCache.probed=result
                print("[hahahahahaha] Memory layout check for this Roblox build: "..(result and "OK, cooldown/guardbreak readers on" or "changed, readers off"))
            end
        end
        memoryLayoutCache.valid=probed==true
        return memoryLayoutCache.valid
    end)
    return ok and valid==true
end
local url = "https://raw.githubusercontent.com/Martinikaws/Nova/88f5bd44551d03d6a01ba07b761519eb3d8ccb34/Nova.lua"
local source
if type(httpget) == "function" then source = httpget(url) else source = game:HttpGet(url) end
if _G.ABAStartupToken~=startupToken then return end
do -- scoped: keeps the main chunk under Luau's 200-local limit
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
end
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
-- Every toggle starts OFF when the menu opens: ignore saved toggle states and
-- "on" defaults. Player whitelist rows are a saved list, not a feature, so
-- they keep their saved value.
do
    local find='        startValue(el, o.Default == true or o.CurrentValue == true, function(v) return v == true end)\n'
    local replace='        if el.Flag and tostring(el.Flag):sub(1,17) == "player_whitelist_" then\n'
        ..'            startValue(el, o.Default == true or o.CurrentValue == true, function(v) return v == true end)\n'
        ..'        else el.Value = false end\n'
    local i,j=source:find(find,1,true)
    if i then source=source:sub(1,i-1)..replace..source:sub(j+1) end
end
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
do -- scoped: keeps the main chunk under Luau's 200-local limit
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
-- Matcha autoexec: a RenderStepped connection is accepted but never fires,
-- and Nova only fell back to a task loop if :Connect() failed. So when the
-- menu was started from autoexec, Nova never drew the window or saw Right
-- Shift. Keep the connection, and always run a backup loop that steps Nova
-- whenever the signal has been quiet for 0.1s (normal runs: no change).
do
    local target = "    local okC = pcall(function() conn = RunService.RenderStepped:Connect(step) end)\n"
        .. "    if not okC or not conn then\n"
        .. "        task.spawn(function()\n"
        .. "            while alive do step(); task.wait() end\n"
        .. "        end)\n"
        .. "    end"
    local replacement = "    local __lastStepAt = 0\n"
        .. "    local function __clock() return (type(tick) == \"function\" and tick()) or os.clock() end\n"
        .. "    local function __timedStep() __lastStepAt = __clock(); step() end\n"
        .. "    pcall(function() conn = RunService.RenderStepped:Connect(__timedStep) end)\n"
        .. "    task.spawn(function()\n"
        .. "        while alive do\n"
        .. "            if __clock() - __lastStepAt > 0.1 then __timedStep() end\n"
        .. "            task.wait()\n"
        .. "        end\n"
        .. "    end)"
    local s, e = source:find(target, 1, true)
    if s then
        source = source:sub(1, s - 1) .. replacement .. source:sub(e + 1)
    else
        print("[hahahahahaha] Nova frame-loop patch not applied (Nova changed); menu may not draw under autoexec")
    end
end
local toggleLoadChanges,toggleSaveChanges
source,toggleLoadChanges=source:gsub('if el.Flag and saved%[el.Flag%] ~= nil then',
    'if el.Kind ~= "Toggle" and el.Flag and saved[el.Flag] ~= nil then',1)
source,toggleSaveChanges=source:gsub('data%[flag%] = v',
    'if el.Kind ~= "Toggle" then data[flag] = v end',1)
assert(toggleLoadChanges==1 and toggleSaveChanges==1,"Nova toggle persistence layout changed")
end
local colorWheelImage
pcall(function()
    local wheelURL="https://raw.githubusercontent.com/7000000000000000a0-design/wtffloll3/main/assets/color-wheel.png"
    if type(httpget)=="function" then colorWheelImage=httpget(wheelURL)else colorWheelImage=game:HttpGet(wheelURL)end
end)
local positionOffset,guiSizeOffset,visualEngineOffset,viewMatrixOffset,renderDimensionsOffset,partPrimitiveOffset,primitivePositionOffset
local cameraFovOffset,cameraTypeOffset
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
        -- The offsets site has nothing for a brand-new Roblox build for a
        -- few days ("Could not find offsets for the current version"), and
        -- every memory read (Nanami bar, Kokushibo eyes, rope animation,
        -- camera FOV) used to switch off until it caught up. These fields
        -- rarely move: checked against rbxoffsets.com, the Dec 8 build
        -- (version-70bb79661b974de9) kept every one of them from the Dec 1
        -- build. Each reader still range-checks what it reads. (No
        -- VisualEngine: that's an address that changes with every build.)
        ok=true
        data={Offsets={
            GuiObject={Position=680,Size=712},
            BasePart={Primitive=376},
            Primitive={Position=212},
            Camera={FieldOfView=296,CameraType=288},
            Animator={ActiveAnimations=2336},
            AnimationTrack={Animation=160,TimePosition=192,Speed=188},
            Misc={AnimationId=168},
        }}
        print("[hahahahahaha] offsets site has no data for this Roblox build: using built-in offsets")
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
    local camera=ok and data and data.Offsets and data.Offsets.Camera
    local fovOffset=type(camera)=="table" and tonumber(camera.FieldOfView)
    if fovOffset and fovOffset>0 and fovOffset<8192 and fovOffset%4==0 then cameraFovOffset=fovOffset end
    local typeOffset=type(camera)=="table" and tonumber(camera.CameraType)
    if typeOffset and typeOffset>0 and typeOffset<8192 and typeOffset%4==0 then cameraTypeOffset=typeOffset end
    -- animation-track offsets (jump rope reads Luffy's Jumping animation)
    pcall(function()
        local active=offsets.Animator and tonumber(offsets.Animator.ActiveAnimations)
        local track=offsets.AnimationTrack
        local animId=offsets.Misc and tonumber(offsets.Misc.AnimationId)
        if active and track and animId and tonumber(track.Animation) and tonumber(track.TimePosition) and tonumber(track.Speed) then
            _G.ABAAnimOffsets={active=active,anim=tonumber(track.Animation),time=tonumber(track.TimePosition),
                speed=tonumber(track.Speed),animId=animId}
        end
    end)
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
local windowOK,window=pcall(function() return Nova:CreateWindow({Title="hahahahahaha", ColorWheelImage=colorWheelImage, Folder="hahahahahaha", ConfigName="menu-colors", ToggleKey="RightShift", Open=false, Size={480,420}, OnUnload=function()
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
-- Small event log for the timing features (Nanami, Kokushibo, Black Flash):
-- <Matcha workspace>/aba-timings-log.txt, written at most every 2 seconds.
local timingLogLines,timingLogDirty,timingLogFlushAt={},false,0
local function timingLog(...)
    local parts={}
    for i=1,select("#",...) do parts[i]=tostring((select(i,...))) end
    local now=tick and tick() or os.clock()
    if #timingLogLines>=400 then table.remove(timingLogLines,1) end
    timingLogLines[#timingLogLines+1]=string.format("%.3f ",now)..table.concat(parts," ")
    timingLogDirty=true
end
local function flushTimingLog(now)
    if not timingLogDirty or now<timingLogFlushAt or type(writefile)~="function" then return end
    timingLogDirty=false;timingLogFlushAt=now+2
    pcall(writefile,"aba-timings-log.txt",table.concat(timingLogLines,"\n"))
end
-- Right click: mouse2click when available, else press+release.
local function rightClick()
    if type(mouse2click)=="function" then
        local ok,result=pcall(mouse2click)
        return ok and result~=false,"mouse2click"
    end
    if type(mouse2press)=="function" and type(mouse2release)=="function" then
        local ok=pcall(mouse2press)
        local okRelease=pcall(mouse2release)
        return ok and okRelease,"mouse2press/release"
    end
    return false,"no right-click API"
end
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
local stopAutoMiku
local releaseRopeKey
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
tab:Toggle({Name="Auto Nanami", Default=false, Flag="timing_auto_nanami", Callback=function(on)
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
    if stopAutoMiku then pcall(stopAutoMiku) end
    if releaseRopeKey then pcall(releaseRopeKey) end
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
    -- Direct memory read first: it's current on every call, while Matcha's
    -- property read can be ~0.07s stale.
    if positionOffset and type(memory_read)=="function" then
        local success,scale=pcall(function()return memory_read("float",cutter.Address+positionOffset) end)
        if success and type(scale)=="number" and scale==scale and scale>=0 and scale<=1 then return scale,"cursor" end
    end
    local ok,value=pcall(function()return cutter.Position.X.Scale end)
    if ok and type(value)=="number" and value>=0 and value<=1 then return value,"local" end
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
-- Luffy Gear 5 jump rope (game module LfyJumpRope). Each Space press does
-- one 0.3s hop (presses mid-hop are ignored). Every time the rope's "Trip"
-- keyframe hits, being in the air counts a jump (the rope then speeds up,
-- 0.4 -> 2.0); being on the ground is a trip, and 2 trips end it (5s max).
-- So the best play at every speed is to start the next hop the instant the
-- last one lands: tap Space every other frame while the minigame is up.
-- It's detected by its "JUMP OVER THE ROPE!" label; the game also hides the
-- HUD meanwhile, so the PlayerGui is only scanned while the HUD is hidden.
local ropeOn=false
local rope={active=false,down=false,watching=false,presses=0,resyncs=0}
releaseRopeKey=function()
    if rope.down and type(keyrelease)=="function" then pcall(keyrelease,0x20) end
    rope.down=false
end
-- The game's HUD turns off as the minigame's first step (0.1s before the
-- rope starts) and back on at its end. That's a property of an existing
-- object, so unlike the new screen it can't lag behind in Matcha's child
-- list (which delayed the start by up to ~1s and broke some runs).
local function hudEnabled()
    local on
    pcall(function()
        local pg=players.LocalPlayer:FindFirstChild("PlayerGui")
        local hud=pg and pg:FindFirstChild("HUD")
        if hud then on=hud.Enabled end
    end)
    return on
end
-- Camera type: LfyJumpRope sets it to Scriptable (6) in the same frame it
-- starts the rope, and back to Custom (5) at the end. Read from memory
-- (current every read; ScreenGui.Enabled turned out unreadable in Matcha).
local cameraMemoryTrusted=nil -- nil until checked against the property
local function cameraTypeNow()
    local cam
    pcall(function() cam=world.CurrentCamera end)
    if not cam then return nil end
    local okP,property=pcall(function() return cam.CameraType.Value end)
    if not okP or type(property)~="number" then property=nil end
    if cameraTypeOffset and type(memory_read)=="function" and cameraMemoryTrusted~=false then
        local ok,value=pcall(function() return memory_read("int",cam.Address+cameraTypeOffset) end)
        if ok and type(value)=="number" and value>=0 and value<=7 then
            -- trust memory once it matches the (possibly slower) property
            if property and cameraMemoryTrusted==nil then
                cameraMemoryTrusted=(value==property)
                timingLog("Jump rope: camera type from memory "..(cameraMemoryTrusted and "OK" or "does NOT match, using the property"))
            end
            if cameraMemoryTrusted or property==nil then return value end
        end
    end
    return property
end
local function jumpRopeActive()
    local player=players.LocalPlayer
    local pg=player and player:FindFirstChild("PlayerGui")
    if not pg then return false end
    local ok,items=pcall(function() return pg:GetChildren() end)
    if not ok or type(items)~="table" then return false end
    for _,item in ipairs(items) do
        local isGui=false
        pcall(function() isGui=item.Name=="ScreenGui" end)
        if isGui then
            local text
            pcall(function()
                local label=item:FindFirstChild("TextLabel")
                text=label and label.Text
            end)
            if text=="JUMP OVER THE ROPE!" then return true end
        end
    end
    return false
end
-- Jump only when the rope needs it. Rope animation ("TheRope", read from
-- the game with KeyframeSequenceProvider): length 0.3833s, "Trip" keyframe
-- at 0.1s. LfyJumpRope starts it 0.1s after the minigame screen appears, at
-- position 0.2, speed 0.4, +0.2 per successful jump (max 2), and only checks
-- Trips after the first loop. So every Trip moment can be predicted. Each
-- press is sent to the server (spamming ~30/s got the player kicked), so:
--   * slow rope: one press per Trip, timed so the Trip falls mid-hop
--   * fast rope (Trips closer than a hop): one press per landing
-- A success raises the hop height by 0.5 at the exact Trip moment; spotting
-- that re-syncs the schedule (removes the start-detection error).
-- Simulated against the game's rules: median 16 jumps in 5s (perfect play
-- 16), at most ~2.8 presses/s. Hard cap: never more than 5 presses in 1s.
local ROPE_L,ROPE_TRIP,ROPE_START,ROPE_S0,ROPE_DS,ROPE_SMAX=.3833,.1,.2,.4,.2,2
local function ropeRootY()
    local player=players.LocalPlayer
    local character=player and player.Character
    local root=character and character:FindFirstChild("HumanoidRootPart")
    if not root then return nil end
    if partPrimitiveOffset and primitivePositionOffset and type(memory_read)=="function" then
        local ok,y=pcall(function()
            local primitive=memory_read("uintptr_t",root.Address+partPrimitiveOffset)
            if type(primitive)~="number" or primitive<4096 then return nil end
            return memory_read("float",primitive+primitivePositionOffset+4)
        end)
        if ok and type(y)=="number" and y==y and math.abs(y)<1e6 then return y end
    end
    local ok,y=pcall(function() return root.Position.Y end)
    if ok and type(y)=="number" then return y end
end
local function runRopeSession(tplay,clock,waitFn)
    local P={speed=ROPE_S0,k=0,rise=.035,air=.28,wasAir=false,lead=0,earlySent=false,earlyIgnored=false,
        hops={},fails=0}
    rope.early,rope.earlyMissed=0,0
    -- per-run trace for aba-timings-log.txt (times are seconds after the rope started)
    local trace={}
    local function note(text) if #trace<160 then trace[#trace+1]=text end end
    -- were we in the air at time t? (from our own lift-off / landing times)
    local function airborneAt(t)
        for i=#P.hops,math.max(1,#P.hops-5),-1 do
            local hop=P.hops[i]
            if hop.lift<=t and (hop.land or math.huge)>=t then return true end
        end
        return false
    end
    local sawScriptable=false
    P.nextTrip=tplay+(ROPE_L-ROPE_START)/ROPE_S0+ROPE_TRIP/ROPE_S0
    local M=.02
    local function advance(now)
        -- The game (LfyJumpRope) speeds the rope up only after a successful
        -- jump; a trip leaves the speed alone. This used to count every
        -- predicted Trip as a success, so after the first miss every
        -- following Trip was predicted too early (runs ended at ~2.7 s).
        while P.nextTrip<now-.05 do
            local ok=airborneAt(P.nextTrip)
            if ok then
                P.k=P.k+1;P.speed=math.min(P.speed+ROPE_DS,ROPE_SMAX)
            else
                P.fails=P.fails+1
            end
            P.lastTripAt,P.lastTripOk=P.nextTrip,ok
            note(string.format("trip %.3f %s (k=%d)",P.nextTrip-tplay,ok and "in air" or "ON GROUND",P.k))
            P.nextTrip=P.nextTrip+ROPE_L/P.speed
        end
    end
    local function trips(t0)
        local out,t,s={},P.nextTrip,P.speed
        while #out<8 do
            if t>=t0 then out[#out+1]=t end
            s=math.min(s+ROPE_DS,ROPE_SMAX);t=t+ROPE_L/s
        end
        return out
    end
    local function cooldown(k)
        if k<4 then return .03/math.min(ROPE_S0+ROPE_DS*k,ROPE_SMAX) end
        return 0
    end
    local baseY,downAt,recent=nil,0,{}
    local started,guiCheck=clock(),clock()
    -- One step of the rope logic. It runs from the loop below and also from
    -- the quick check the Mode ESP already calls between its draws
    -- (_G.ABATimingTick), so ESP work can't hold the rope up. (The ESP
    -- itself is unchanged.)
    local readRopeAnim
    local animOff=_G.ABAAnimOffsets
    local ropeTrack,lastFind=nil,0
    local function readString(addr)
        local len,cap=memory_read("uintptr_t",addr+0x10),memory_read("uintptr_t",addr+0x18)
        if type(len)~="number" or type(cap)~="number" or len<1 or len>200 or cap<len then return nil end
        local data=cap>=16 and memory_read("uintptr_t",addr) or addr
        if type(data)~="number" or data<65536 then return nil end
        local text=memory_read("string",data)
        return type(text)=="string" and text:sub(1,len) or nil
    end
    -- Checked live (rope_probe.txt): during the rope there are TWO tracks
    -- of Luffy's Jumping animation - a leftover one whose speed value drifts
    -- (0.30, 0.52, 0.80, 1.06...) and the real one, which starts at 0.2 with
    -- speed exactly 0.40, wraps at 0.3833 and steps +0.2 exactly when the
    -- rope passes (same values as the rope's own track on the target).
    -- Lock onto the real one: speed 0.40 and position near 0.2 at the
    -- start; if several qualify, the newest (last in the list).
    local function findJumpingTrack()
        local character=players.LocalPlayer and players.LocalPlayer.Character
        local hum=character and character:FindFirstChildOfClass("Humanoid")
        local animator=hum and hum:FindFirstChildOfClass("Animator")
        if not animator then return nil end
        local base=animator.Address+animOff.active
        local head,size=memory_read("uintptr_t",base),memory_read("uintptr_t",base+8)
        if type(head)~="number" or head<65536 or type(size)~="number" or size<1 or size>32 then return nil end
        local node,found=memory_read("uintptr_t",head),{}
        for _=1,size do
            if type(node)~="number" or node<65536 or node==head then break end
            local track=memory_read("uintptr_t",node+16)
            if type(track)=="number" and track>65536 then
                local anim=memory_read("uintptr_t",track+animOff.anim)
                local id=type(anim)=="number" and anim>65536 and readString(anim+animOff.animId)
                if id and id:find("106193864468620",1,true) then
                    local position=memory_read("float",track+animOff.time)
                    local speed=memory_read("float",track+animOff.speed)
                    if type(position)=="number" and type(speed)=="number" and math.abs(speed-ROPE_S0)<.005
                        and position>=0 and position<ROPE_L then
                        found[#found+1]={track=track,position=position}
                    end
                end
            end
            node=memory_read("uintptr_t",node)
        end
        return found
    end
    -- the rope's speed only ever takes the values 0.4, 0.6 ... 2.0
    local function validSpeed(speed)
        local k=math.floor((speed-ROPE_S0)/ROPE_DS+.5)
        return k>=0 and k<=8 and math.abs(speed-(ROPE_S0+ROPE_DS*k))<.01
    end
    local badReads,ropeCandidates=0,{}
    -- returns the rope's phase (0..0.3833) and speed, or nil (then predict)
    readRopeAnim=function(now)
        if not animOff or type(memory_read)~="function" then return nil end
        if not ropeTrack then
            if now-lastFind<.02 or now-started>1.5 then return nil end
            lastFind=now
            local ok,found=pcall(findJumpingTrack)
            if not ok or not found then return nil end
            -- the leftover track's drifting speed passes 0.40 too: only the
            -- real track reads exactly 0.40 twice with its position moving
            -- at 0.4 per second in between
            for _,candidate in ipairs(found) do
                local before=ropeCandidates[candidate.track]
                if before and now-before.at>=.02 then
                    local moved=(candidate.position-before.position)%ROPE_L
                    if math.abs(moved-ROPE_S0*(now-before.at))<.015 then
                        ropeTrack,badReads=candidate.track,0
                    end
                end
                ropeCandidates[candidate.track]={position=candidate.position,at=now}
            end
            if not ropeTrack then return nil end
            note(string.format("rope animation locked %.3f",now-tplay))
        end
        local ok,position,speed=pcall(function()
            return memory_read("float",ropeTrack+animOff.time),memory_read("float",ropeTrack+animOff.speed)
        end)
        if ok and type(position)=="number" and type(speed)=="number" and position>=0
            and position<=ROPE_L+.01 and validSpeed(speed) then
            badReads=0
            return position,speed
        end
        -- skip a bad read but keep the track; give up only after many
        badReads=badReads+1
        if badReads>=30 then
            note(string.format("rope animation lost %.3f",now-tplay))
            ropeTrack=nil
        end
        return nil
    end
    local finished=false
    local function step()
        if finished or not ropeOn or not alive then return end
        local now=clock()
        if P.lastStepAt and now-P.lastStepAt>(P.maxStepGap or 0) then
            P.maxStepGap=now-P.lastStepAt;P.maxStepGapAt=now-tplay
        end
        -- typical gap between rope checks: ~4-8 ms on a fast PC, 16-33 ms
        -- at 60/30 fps. Lift-off and landing are only seen at a check, so
        -- both are seen up to one gap late.
        if P.lastStepAt then
            local gap=now-P.lastStepAt
            if gap>0 and gap<.1 then P.gap=P.gap and (P.gap*.9+gap*.1) or gap end
        end
        P.lastStepAt=now
        if rope.down and now-downAt>=.02 then releaseRopeKey() end
        if now-guiCheck>=.05 then
            guiCheck=now
            -- the game restores the camera (and HUD) at the end
            local ct=cameraTypeNow()
            if ct==6 then sawScriptable=true end
            if (sawScriptable and ct~=nil and ct~=6) or hudEnabled()==true then finished=true;return end
            if ct==nil and hudEnabled()==nil and not jumpRopeActive() then finished=true;return end
        end
        if now-started>7 then finished=true;return end
        if _G.ABAInputBlockedLong(now) then
            releaseRopeKey()
        else
            local y=ropeRootY()
            local height
            if y then
                if not baseY or y<baseY then baseY=y end
                height=y-baseY
            end
            local airborne=height~=nil and height>=.1
            -- learn our real lift-off delay and airborne time
            if airborne and not P.wasAir then
                -- early press feedback: ignored (too soon, we landed first)
                -- -> press a bit later next time; accepted -> a bit earlier
                if P.earlySent then
                    -- an ignored early press needs a backup press, and with the
                    -- Mode ESP on that backup can come late (seen: 72 ms), so
                    -- aim at the landing itself: creep at most 8 ms earlier
                    if P.earlyIgnored then P.lead=math.max(-.004-(P.gap or 0)/2,P.lead-.006);rope.earlyMissed=rope.earlyMissed+1
                    else P.lead=math.min(.008,P.lead+.001) end
                end
                P.earlySent,P.earlyIgnored=false,false
                P.liftAt=now;P.prevImplied=nil;P.lastH=nil
                P.hops[#P.hops+1]={lift=now}
                while #P.hops>8 do table.remove(P.hops,1) end
                note(string.format("lift %.3f",now-tplay))
                if P.pressedAt then
                    local r=now-P.pressedAt
                    if r>0 and r<.2 then P.rise=P.rise*.5+r*.5 end
                end
            elseif not airborne and P.wasAir and P.liftAt then
                if P.hops[#P.hops] and not P.hops[#P.hops].land then P.hops[#P.hops].land=now end
                note(string.format("land %.3f",now-tplay))
                if P.earlySent then P.earlyIgnored=true end
                local a=now-P.liftAt
                if a>.15 and a<.4 then P.air=P.air*.5+a*.5 end
                P.pressedAt=nil
            end
            P.wasAir=airborne
            -- Where the rope really is: the game plays Luffy's "Jumping"
            -- animation in lockstep with the rope (same start 0.2, same speed,
            -- sped up together), so its TimePosition/Speed from memory give
            -- the rope's phase and speed exactly. Trips are where the phase
            -- crosses 0.1 (after the first loop). (The old hop-height check
            -- was removed: the game's hop height never changes on screen.)
            local phase,animSpeed=readRopeAnim(now)
            if phase then
                if (P.lastPhase and phase<P.lastPhase-.05) or (not P.lastPhase and phase<ROPE_START-.01) then
                    P.looped=true
                end
                P.lastPhase=phase
                local toTrip
                if not P.looped then toTrip=(ROPE_L-phase)+ROPE_TRIP
                else
                    toTrip=(ROPE_TRIP-phase)%ROPE_L
                    if toTrip<.001 then toTrip=toTrip+ROPE_L end
                end
                P.nextTrip=now+toTrip/animSpeed
                P.speed=animSpeed
                P.k=math.max(0,math.floor((animSpeed-ROPE_S0)/ROPE_DS+.5))
            else
                advance(now)
            end
            local press=false
            local waitingLift=P.pressedAt and now-P.pressedAt<P.rise+.06 and not P.earlyIgnored
            local fast=ROPE_L/P.speed<.36 and P.k>=3
            local early=false
            -- Fast rope (from the 4th jump on): only ~0.04 s on the ground
            -- between hops. Lift-off is seen up to one check late, so the
            -- predicted landing is late by about half a check gap - on a
            -- slow PC (30-60 fps) that alone used to miss the 4th Trip.
            -- Aim half a gap earlier, and if the aim falls before the next
            -- check would come, wait for it here instead of a whole gap.
            local landAim=P.liftAt and (P.liftAt+P.air-P.lead-(P.gap or 0)/2)
            if fast and airborne and landAim and not P.earlySent and not rope.down
                and now<landAim and landAim-now<math.min(.04,(P.gap or 0)*1.2) then
                while clock()<landAim do end
                now=clock()
            end
            if fast and airborne and landAim and not P.earlySent and now>=landAim then
                -- Fast rope: waiting to SEE the landing before pressing
                -- leaves us on the ground for our read delay + input delay,
                -- long enough for a Trip to catch us. Press just before the
                -- predicted landing instead (the hop is a fixed 0.3s), so the
                -- next hop starts right as this one ends. If it arrives too
                -- soon the game ignores it and we press again on landing.
                press,early=true,true
            elseif baseY and not airborne and not waitingLift then
                local ts=trips(now+P.rise)
                local T=ts[1]
                if ROPE_L/P.speed<.36 and P.k>=3 then
                    press=true          -- fast rope: hop again as soon as we land
                else
                    local lo,hi=T+M-P.air-P.rise,T-M-P.rise
                    if now>hi then
                        press=now<=T-P.rise
                    elseif now>=lo then
                        -- best press: Trip centred in the hop, next hop in time
                        local bestP,best=nil,-math.huge
                        local p=now
                        while p<=hi+1e-9 do
                            local up,down=p+P.rise,p+P.rise+P.air
                            local cover,inside=math.huge,0
                            for _,t in ipairs(ts) do
                                if t>=up and t<=down then
                                    inside=inside+1
                                    cover=math.min(cover,t-up,down-t)
                                end
                            end
                            local nextUp=down+cooldown(P.k+inside)+P.rise
                            local score
                            for _,t in ipairs(ts) do
                                if t>down-1e-9 and t<nextUp+M then score=-1;break end
                            end
                            if not score then
                                local nx
                                for _,t in ipairs(ts) do if t>=nextUp then nx=t;break end end
                                score=math.min(cover,nx and nx-nextUp or 1)
                            end
                            if score>best then best,bestP=score,p end
                            p=p+.004
                        end
                        press=bestP~=nil and bestP-now<.002
                    end
                end
            end
            if press and not rope.down then
                while recent[1] and now-recent[1]>1 do table.remove(recent,1) end
                if #recent<5 and pcall(keypress,0x20) then
                    recent[#recent+1]=now
                    rope.down=true;downAt=now;P.pressedAt=now
                    P.earlyIgnored=false
                    if early then P.earlySent=true;rope.early=rope.early+1 end
                    rope.presses=rope.presses+1
                    note(string.format("press %.3f%s next trip %.3f",now-tplay,early and " (early)" or "",P.nextTrip-tplay))
                end
            end
        end
    end
    rope.step=step
    while ropeOn and alive and not finished do
        pcall(step)
        waitFn()
    end
    rope.step=nil
    releaseRopeKey()
    if P.maxStepGap then
        note(string.format("longest pause between rope checks %.0f ms (at %.2f s), typical %.0f ms",
            P.maxStepGap*1000,P.maxStepGapAt or 0,(P.gap or 0)*1000))
    end
    rope.trace=table.concat(trace," | ")
    return P.k
end
local function startRopeWatcher()
    if rope.watching then return end
    if type(keypress)~="function" or type(keyrelease)~="function" then
        timingLog("Jump rope: no keypress API");return
    end
    local spawnFn=task and task.spawn or spawn
    local waitFn=task and task.wait or wait
    if type(spawnFn)~="function" or type(waitFn)~="function" then return end
    rope.watching=true
    spawnFn(function()
        local clock=tick or os.clock
        local scriptableAt,hudOffAt,lastScan=nil,nil,0
        while ropeOn and alive do
            local now=clock()
            local ct=cameraTypeNow()
            if ct==6 then
                -- the quick check between ESP draws may have seen it first
                local early=rope.earlySeen
                scriptableAt=scriptableAt or ((early and early<=now and now-early<.5) and early or now)
            else scriptableAt=nil end
            local hudOn=hudEnabled()
            if hudOn==false then hudOffAt=hudOffAt or now else hudOffAt=nil end
            -- the screen confirms it's the jump rope (other cutscenes also take
            -- the camera / hide the HUD); it may show up late, the timing is
            -- anchored to the camera or HUD change
            local anchor=scriptableAt or hudOffAt
            -- fast scan right after a camera/HUD change; otherwise a slow
            -- background scan, so detection is never worse than before
            local scanEvery=(anchor and now-anchor<3) and .05 or .25
            local confirmed=false
            if now-lastScan>=scanEvery then
                lastScan=now
                confirmed=jumpRopeActive()
            end
            if confirmed then
                local tplay,how
                if scriptableAt then
                    tplay,how=scriptableAt-.004,"camera"            -- same frame as the rope start
                elseif hudOffAt then
                    tplay,how=hudOffAt-.01+.108,"HUD"               -- 0.1s + a frame before the rope
                else
                    tplay,how=now-.03+.108,"screen"                 -- least precise
                end
                rope.active=true;rope.presses=0;rope.resyncs=0
                timingLog(string.format("Jump rope: started (timed from the %s, confirmed %.2fs later)",how,now-(anchor or now)))
                local jumps=runRopeSession(tplay,clock,waitFn)
                rope.active=false
                local took=clock()-tplay
                timingLog(string.format("Jump rope: ended after %.1fs, about %d jumps, %d presses (%.1f/s), %d re-syncs, %d early presses (%d too soon)",
                    took,jumps,rope.presses,took>0 and rope.presses/took or 0,rope.resyncs,rope.early or 0,rope.earlyMissed or 0))
                if rope.trace and rope.trace~="" then timingLog("Jump rope trace: "..rope.trace) end
                -- don't restart on the same minigame while it closes
                local deadline=clock()+3
                while ropeOn and alive and clock()<deadline
                    and (cameraTypeNow()==6 or hudEnabled()==false) do waitFn(.1) end
                scriptableAt,hudOffAt=nil,nil
            end
            waitFn(.01)
        end
        releaseRopeKey()
        rope.watching=false
    end)
end
local function updateJumpRope(now)
    if not rope.watching then startRopeWatcher() end
end
local function suspendCameraTimings()
    -- Inputs blocked (Matcha menu open, Roblox not focused, typing, block
    -- key held, mouse over a whitelisted player, macro running). A blip
    -- (e.g. the mouse crossing a whitelisted teammate) used to kill a jump
    -- rope run or a Kokushibo attempt on the spot. Camera timings still
    -- pause at once; the rope and Kokushibo only stop after 0.3 s of
    -- continuous blocking. (_G: the main scope is at the 200-local limit.)
    local now=tick and tick() or os.clock()
    _G.ABABlockedSince=_G.ABABlockedSince or now
    cameraTimingSuspended=true
    if now-_G.ABABlockedSince>=.3 then
        if releaseRopeKey then releaseRopeKey() end
        if not _G.ABABlockedReset then
            _G.ABABlockedReset=true
            if resetKokushibo then resetKokushibo() end
            -- Only forget Nanami bars after a real block: wiping them on a
            -- blip also forgot which bar was already clicked, so the same
            -- bar (still in the zone) could get a second click.
            prompts={};armedUntil=0
        end
    end
end
-- true only once inputs have been blocked for 0.3 s straight
_G.ABAInputBlockedLong=function(now)
    return cameraTimingSuspended and _G.ABABlockedSince~=nil and now-_G.ABABlockedSince>=.3
end

local kokuTab=tab

local kokuOn=false

local koku
resetKokushibo=function() koku={gui=nil,positions={},moved=false,stable=0,fired=false,maxGap=nil,changes=0,lastChange=nil,logged=false,result=nil,resultUntil=nil} end
resetKokushibo()
kokuTab:Toggle({Name="Auto Kokushibo",Default=false,Flag="timing_auto_kokushibo",Callback=function(on)
    kokuOn=on;resetKokushibo()
end})

-- Auto Miku: loads the Miku auto-circle script (both of Miku's timing
-- minigames). That script runs its own loop and stops itself whenever
-- MikuACRunId changes, so turning the toggle off just changes the id.
-- Pinned to an exact commit: GitHub caches /main for minutes, which served an
-- old version (with the status bar) after updates.
do -- scoped: the main chunk is at Luau's 200-local limit
local MIKU_URL="https://raw.githubusercontent.com/7000000000000000a0-design/miku-autocircle/3a2b664c2a49a7013f7ed8cd0df40cc9eab87cd5/miku_autocircle_matcha.lua"
local mikuEnv=(type(getgenv)=="function" and getgenv()) or _G
-- Auto Miku and Auto Tengen share that script (same minigame frame); it
-- reads AutoMikuOn / AutoTengenOn to know which to press for.
local autoCircle={miku=false,tengen=false,running=false}
stopAutoMiku=function()
    mikuEnv.MikuACRunId="stopped-by-menu"
    autoCircle.running=false
end
local function syncAutoCircle()
    mikuEnv.AutoMikuOn=autoCircle.miku
    mikuEnv.AutoTengenOn=autoCircle.tengen
    if not (autoCircle.miku or autoCircle.tengen) then stopAutoMiku();return end
    if autoCircle.running then return end
    stopAutoMiku() -- a stray older copy
    autoCircle.running=true
    local run=(task and task.spawn) or spawn or function(f) f() end
    run(function()
        local ok,err=pcall(function()
            local source=httpget(MIKU_URL)
            assert(type(source)=="string" and #source>0,"empty response")
            local fn,compileErr=loadstring(source)
            assert(fn,compileErr)
            fn()
        end)
        if not ok then
            autoCircle.running=false
            print("[Auto Miku/Tengen] failed to load: "..tostring(err))
        end
    end)
end
kokuTab:Toggle({Name="Auto Miku",Default=false,Flag="timing_auto_miku",Callback=function(on)
    autoCircle.miku=on;syncAutoCircle()
end})
kokuTab:Toggle({Name="Auto Tengen",Default=false,Flag="timing_auto_tengen",Callback=function(on)
    autoCircle.tengen=on;syncAutoCircle()
end})
end
kokuTab:Toggle({Name="Auto Jump Rope (Luffy G5)",Default=false,Flag="timing_auto_jump_rope",Callback=function(on)
    ropeOn=on
    if not on then rope.active=false;releaseRopeKey() end
end})
local function localXY(obj)
    local function finite(value) return type(value)=="number" and value==value and math.abs(value)<math.huge end
    -- Memory first: it is current on every read. Matcha's property read
    -- only refreshes every ~0.04-0.08 s, so "unchanged" didn't mean
    -- "stopped" and the click had to wait 0.04-0.10 s after the stop.
    if positionOffset and type(memory_read)=="function" then
        local success,a,b=pcall(function()
            return memory_read("float",obj.Address+positionOffset),memory_read("float",obj.Address+positionOffset+8)
        end)
        if success and finite(a) and finite(b) and a>-2 and a<3 and b>-2 and b<3 then return a,b,"memory" end
    end
    local ok,x,y=pcall(function() return obj.Position.X.Scale,obj.Position.Y.Scale end)
    if ok and finite(x) and finite(y) then return x,y,"property" end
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
    local changed,count,fromMemory=false,0,true
    local positions={}
    for _,eye in ipairs(eyes) do
        local readable,x,y,source=pcall(localXY,eye)
        if readable and x~=nil and y~=nil then
            count=count+1
            if source~="memory" then fromMemory=false end
            local id=timingIdentity(eye)
            local previous=koku.positions[id]
            if previous and (math.abs(x-previous.x)>.000001 or math.abs(y-previous.y)>.000001) then changed=true end
            positions[id]={x=x,y=y}
        end
    end
    if count==0 then resetKokushibo();return end
    if koku.count~=count then koku.moved=false;koku.stable=0;koku.stoppedAt=nil end
    koku.positions=positions;koku.count=count
    if not koku.logged then koku.logged=true;timingLog("Kokushibo: eyes appeared, count="..count) end
    -- Game source (KokushiboCheck): the eyes tween linearly, then the right
    -- click window opens the moment they stop; a click before that fails.
    -- Matcha only refreshes these positions every ~0.04-0.08s (the log showed
    -- it), so "no change on this read" doesn't mean stopped. Use the largest
    -- gap seen between changes during THIS drift: once nothing has changed
    -- for 1.25x that, the eyes have stopped (a moving eye would have changed).
    -- Measured from the last real change, so the click lands ~0.03-0.09s
    -- after the true stop instead of 0.12-0.23s.
    if changed then
        if koku.lastChange then
            local gap=now-koku.lastChange
            if gap>0 and gap<.25 then koku.maxGap=math.max(koku.maxGap or 0,gap) end
        end
        koku.changes=(koku.changes or 0)+1
        koku.lastChange=now
        koku.moved=true;koku.stable=0;koku.stoppedAt=nil;koku.fired=false;koku.result=nil
    elseif koku.moved then
        koku.stable=koku.stable+1;koku.stoppedAt=koku.stoppedAt or now
    end
    -- After the click: read the result back. On a hit the game scales the
    -- eyes up (UIScale 1.2) and tints them blue; on a miss it scales them down.
    if koku.fired and koku.resultUntil and not koku.result then
        local scale
        for _,eye in ipairs(eyes) do
            local ok,value=pcall(function()
                local uiScale=eye:FindFirstChild("UIScale")
                return uiScale and uiScale.Scale
            end)
            if ok and type(value)=="number" then scale=value;break end
        end
        if scale and scale>1.03 then koku.result="HIT"
        elseif scale and scale<.97 then koku.result="MISS"
        elseif now>koku.resultUntil then koku.result="unknown" end
        if koku.result then timingLog("Kokushibo: result "..koku.result..(scale and string.format(" (eye scale %.2f)",scale) or "")) end
        return
    end
    if koku.fired or not koku.stoppedAt or not koku.lastChange then return end
    local still=now-koku.lastChange
    if still>.45 then koku.fired=true;timingLog("Kokushibo: gave up, no click within 0.45s of stop");return end
    local threshold
    if fromMemory then
        -- memory reads change on every frame while the eyes move: no change
        -- for 1.5x the longest gap between changes while moving (about one
        -- frame, so it adapts to the frame rate) means they have stopped
        threshold=math.min(.1,math.max(.025,(koku.maxGap or .02)*1.5))
    elseif (koku.changes or 0)>=3 and koku.maxGap then
        threshold=math.min(.2,math.max(.03,koku.maxGap*1.25))
    else
        threshold=math.max(.05,(koku.maxGap or .03)*2)
    end
    if koku.stable>=1 and still>=threshold then
        if suspendInputBuffer then suspendInputBuffer() end
        local sent,how=rightClick()
        if sent then koku.fired=true;koku.resultUntil=now+.6 end
        timingLog("Kokushibo: right click "..(sent and "sent" or "FAILED").." via "..how
            ..string.format(" %.3fs after last move, max gap %.3fs, threshold %.3fs, %d moves",
                still,koku.maxGap or -1,threshold,koku.changes or 0))
    end
end
-- Camera FOV straight from memory. Matcha's cam.FieldOfView only refreshes
-- every ~0.07s, and after a Black Flash the camera snaps back from 6 to 70
-- in about that long, so the first rise it showed was often 61-70 with the
-- window nearly over (6 of 15 Yuji clicks in the log). The memory value is
-- current on every read. Its unit (degrees or radians) is calibrated against
-- the property while the camera is still; until then the property is used.
local fovScale,fovCalibrationHits=nil,0
local function readFov(cam)
    local property
    pcall(function() property=cam.FieldOfView end)
    if not cameraFovOffset or type(memory_read)~="function" then return property,"property" end
    local okRaw,raw=pcall(function() return memory_read("float",cam.Address+cameraFovOffset) end)
    if not okRaw or type(raw)~="number" or raw~=raw then return property,"property" end
    if not fovScale and type(property)=="number" and property>=40 and property<=120 then
        local degrees=math.abs(raw-property)<.5
        local radians=math.abs(raw*57.29578-property)<.5
        if degrees or radians then
            fovCalibrationHits=fovCalibrationHits+1
            if fovCalibrationHits>=10 then
                fovScale=degrees and 1 or 57.29578
                timingLog("Black Flash: camera FOV read from memory ("..(degrees and "degrees" or "radians")..")")
            end
        else
            fovCalibrationHits=0
        end
    end
    if fovScale then
        local value=raw*fovScale
        if value>=1 and value<=120 then return value,"memory" end
    end
    return property,"property"
end
-- a jump rope run, a live Nanami ratio bar or Kokushibo's eyes
_G.ABATimingInProgress=function(now)
    if rope.active or rope.step~=nil or (kokuOn and koku and koku.gui~=nil and not koku.fired) then return true end
    for _,prompt in pairs(prompts) do
        if not prompt.fired and prompt.seenAt and now-prompt.seenAt<.3 then return true end
    end
    return false
end
local function updateOtherTimings()
    if not alive or macroBusy or whitelistBlocksInput() then
        suspendCameraTimings()
        -- keep Kokushibo going through a brief block
        if alive and kokuOn and not _G.ABAInputBlockedLong(tick and tick() or os.clock()) then
            pcall(updateKokushibo,tick and tick() or os.clock())
        end
        return
    end
    cameraTimingSuspended=false;_G.ABABlockedSince=nil;_G.ABABlockedReset=nil
    local now=tick and tick() or os.clock()
    -- While another timing is in progress (your jump rope, a Nanami ratio
    -- bar, Kokushibo's eyes) the camera timings stand down: no FOV reads or
    -- camera scans to slow the other timing's checks, and no Black Flash /
    -- GT click from a cutscene zoom that could land on top of it (a stray
    -- left click on a Nanami bar is an instant fail).
    local otherTiming=_G.ABATimingInProgress(now)
    if cameraTimingsOn and otherTiming then
        if flash.last or flash.trace then flash={last=nil,minimum=math.huge,descending=false,fired=false} end
    elseif cameraTimingsOn then
        local cam=world.CurrentCamera
        local fov,fovSource
        if cam then fov,fovSource=readFov(cam) end
        if cam and updateGTCamera(cam,now) then
            flash={last=nil,minimum=math.huge,descending=false,fired=false}
        elseif type(fov)=="number" then
            -- trace each zoom for aba-timings-log.txt: every FOV the script
            -- saw (time since the zoom began) and when it clicked
            if fov<60 then
                flash.trace=flash.trace or {start=now,parts={}}
                if #flash.trace.parts<60 then
                    flash.trace.parts[#flash.trace.parts+1]=string.format("%.3f:%.1f",now-flash.trace.start,fov)
                end
            elseif flash.trace and fov>=65 then
                timingLog("Camera zoom: min FOV "..string.format("%.1f",flash.minimum<math.huge and flash.minimum or fov)
                    ..(flash.fired and ", clicked" or ", NO click").." | "..table.concat(flash.trace.parts," "))
                flash.trace=nil
            end
            if flash.last then
                local delta=fov-flash.last
                if delta<-.05 then flash.descending=true end
                flash.minimum=math.min(flash.minimum,fov)
                -- Game source (BlackFlashCheck): the zoom tweens down to FOV
                -- 6, and the click window opens on the game tick AFTER the
                -- zoom finishes, as it starts zooming back out. Click on the
                -- first frame the FOV rises (window definitely open). Clicking
                -- the instant it reads 6 could land a hair early, which the
                -- game locks as a fail.
                -- Only a real Black Flash zooms to FOV 6; other moves' zooms
                -- (e.g. to 50 and back) must not trigger, so require the zoom
                -- to have gone deep (<=15 allows for Matcha's read lag).
                local deepEnough=flash.minimum<=15
                local endpoint=delta>.0001 and deepEnough
                if flash.descending and endpoint and not flash.fired then
                    local ready=now-lastProfileClick>=m1Cooldown and now-lastNanamiClick>=quietAfterNanami
                    if ready and type(mouse1click)=="function" then
                        mouse1click();flash.fired=true
                        if flash.trace then flash.trace.parts[#flash.trace.parts+1]="CLICK" end
                        lastProfileClick=now
                        
                        print("[ABA Timings v8] Black Flash zoom click; FOV="..tostring(fov)..", minimum="..tostring(flash.minimum))
                        timingLog("Black Flash: click on rise, FOV "..string.format("%.1f",fov).." min "..string.format("%.1f",flash.minimum).." via "..tostring(fovSource))
                    end
                end
            end
            if fov>=65 then flash={last=fov,minimum=fov,descending=false,fired=false}
            else flash.minimum=math.min(flash.minimum,fov);flash.last=fov end
        end
    end
    if kokuOn then updateKokushibo(now) end
    if ropeOn then updateJumpRope(now) end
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
local nanamiScanAt=0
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
    if not character then prompts={}; message("Waiting for your Nanami move..."); return end
    local candidates
    if not aiming and now>armedUntil then
        -- Not armed by a key press or NANAMIAIM (Matcha may not read that
        -- attribute, and the aim can outlast 5s): still look for the ratio bar
        -- itself every 0.15s so a prompt is never missed.
        if now<nanamiScanAt then prompts={}; message("Waiting for your Nanami move..."); return end
        nanamiScanAt=now+.15
        candidates=locate(character)
        if #candidates==0 then prompts={}; message("Waiting for your Nanami move..."); return end
    end
    candidates=candidates or locate(character)
    -- keep tracking for as long as a ratio bar is on screen
    if #candidates>0 then armedUntil=math.max(armedUntil,now+1) end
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
        prompt.bar,prompt.cutter,prompt.seenAt=bar,cutter,now
        if ratio then
            if ratio == ratio and ratio >= -.1 and ratio <= 1.1 then
                -- A reused GUI can contain multiple timing rounds within one move.
                if prompt.last and prompt.last >= .65 and ratio < .3 then prompt.fired=false end
                prompt.last=ratio
                -- Game source (NanamiCheck): a click counts while the cutter is
                -- within 0.02 of 0.7, and the game slows the cutter 4-8x near
                -- 0.7. The reading is current (direct memory read), so click on
                -- the actual value inside the zone, with a small margin. (A
                -- speed-based prediction here clicked at 0.65-0.68: too early.)
                if not prompt.fired then
                    -- The game judges a click by the cutter's value one frame
                    -- BEFORE the one drawn (u44 is set from the old value), and
                    -- a click outside the zone is an instant fail. Clicks at
                    -- 0.684-0.686 sat right on the edge and sometimes failed at
                    -- lower FPS, so aim for the middle: the cutter crawls (8x
                    -- slower) there, leaving ~0.2s of safe time either side.
                    if ratio>=.692 and ratio<=.719 and not sent then
                        if suspendInputBuffer then suspendInputBuffer() end
                        local accepted,result=pcall(mouse1click)
                        if accepted and result~=false then
                            prompt.fired=true;sent=true
                            lastNanamiClick=tick and tick() or os.clock()
                            print("[Nanami Timing v3] Click at "..tostring(ratio).." via "..method)
                            timingLog("Nanami: click at ratio "..string.format("%.4f",ratio).." via "..method)
                            message("Timing click sent; watching for the next prompt...")
                        end
                    elseif ratio <= .72 then
                        message("Tracking: "..tostring(math.floor(ratio*100+.5)).."%")
                    end
                end
            end
        else
            message("Ratio bar screen coordinates unavailable.")
        end
    end
    for key in pairs(prompts) do if not seen[key] then prompts[key]=nil end end
end
-- Quick Nanami check the Mode ESP calls between each player it reads or
-- draws. Matcha runs every feature on one thread, so without this a long
-- ESP pass could hold up the bar reads; this way the ESP keeps running and
-- Nanami never waits more than one player's worth of ESP work. It only
-- touches bars update() is already tracking (one memory read each).
-- (Stored in _G: the main scope is at Luau's 200-local limit.)
_G.ABATimingTick=function()
    if not alive then return end
    local now=tick and tick() or os.clock()
    -- camera timings (Black Flash / Toji / Yuji / GT Goku), Kokushibo and
    -- Nanami's bar search, when the main timing loop is being held up
    if _G.ABAOtherTimingsTick then pcall(_G.ABAOtherTimingsTick) end
    -- Luffy jump rope: run a rope step here too (at most every 4 ms), and
    -- watch for the rope's camera switch (every 10 ms) so its start time
    -- isn't noticed late while the Mode ESP is busy.
    if rope.step and now-(rope.stepAt or 0)>=.004 then
        rope.stepAt=now
        pcall(rope.step)
    elseif ropeOn and not rope.active and now-(rope.earlyCheckAt or 0)>=.01 then
        rope.earlyCheckAt=now
        local ok,ct=pcall(cameraTypeNow)
        if ok and ct==6 then rope.earlySeen=rope.earlySeen or now
        elseif ok then rope.earlySeen=nil end
    end
    if not enabled then return end
    if now-(_G.ABANanamiTickAt or 0)<.002 then return end
    _G.ABANanamiTickAt=now
    for _,prompt in pairs(prompts) do
        if not prompt.fired and prompt.cutter and prompt.seenAt and now-prompt.seenAt<.3 then
            local ratio,method=readRatio(prompt.bar,prompt.cutter)
            if ratio and ratio==ratio and ratio>=-.1 and ratio<=1.1 then
                if prompt.last and prompt.last>=.65 and ratio<.3 then prompt.fired=false end
                prompt.last=ratio
                if ratio>=.692 and ratio<=.719 then
                    if suspendInputBuffer then suspendInputBuffer() end
                    local accepted,result=pcall(mouse1click)
                    if accepted and result~=false then
                        prompt.fired=true
                        lastNanamiClick=now
                        timingLog("Nanami: click at ratio "..string.format("%.4f",ratio).." via "..tostring(method).." (between ESP draws)")
                        message("Timing click sent; watching for the next prompt...")
                    end
                end
            end
        end
    end
end

-- Lua equivalent of x.ahk. All key codes below are Windows virtual-key codes.
local macrosTab=window:Tab("Macros")
local macrosOn=false
local gojoOn=false
local aizenOn=false
local aizenToggle,gojoToggle,dioToggle,yusukeToggle
local dioOn=false
local yusukeOn=false
local macroHeldKeys={}
local macroMouseHeld=false
releaseMacroInputs=function()
    for key in pairs(macroHeldKeys) do
        local ok=releaseOwnedInput(key)
        if ok then macroHeldKeys[key]=nil end
    end
    if macroMouseHeld and releaseOwnedInput(1) then macroMouseHeld=false end
end
local macroError
local macroBindings={
    {trigger=0x45,first=0x32,second=0x31,delay=.020},
    {trigger=0x54,first=0x32,second=0x34,delay=.040},
    {trigger=0x5A,first=0x33,second=0x31,delay=.040},
    {trigger=0x58,first=0x33,second=0x34,delay=.040},
    {trigger=0x43,first=0x32,second=0x32,delay=.040},
}
local function robloxFocused()
    if type(isrbxactive)~="function" then return false end
    local ok,active=pcall(isrbxactive)
    return ok and active==true
end
local _, chatConfig = pcall(function()
    return game:GetService("TextChatService"):FindFirstChild("ChatInputBarConfiguration")
end)
local _, inputService = pcall(function() return game:GetService("UserInputService") end)
local chatFromShortcut, slashWasDown = false, false

local function robloxTextFocused()
    local chatOK, chatFocused = pcall(function() return chatConfig.IsFocused end)
    if chatOK and chatFocused == true then return true end
    local boxOK, textBox = pcall(function() return inputService:GetFocusedTextBox() end)
    if boxOK then return not not textBox end
    if chatOK and chatFocused == false then return false end
end

local function macroInputAllowed(forBlockDetection)
    -- Reserve the held detection key for this feature. In particular, default C
    -- must not also run Aizen's 2 > 2 macro while block detection is armed.
    if not forBlockDetection and blockDetectionHeld and blockDetectionHeld() then return false end
    if whitelistBlocksInput() then return false end
    if not robloxFocused() then return false end
    local menuOK,menuOpen=pcall(function() return window:IsOpen() end)
    if not menuOK or menuOpen then return false end
    local focused = robloxTextFocused()
    if focused ~= nil then return not focused end

    -- External runtimes may only expose raw keyboard state.
    if type(iskeypressed) ~= "function" then return false end
    local slashDown = iskeypressed(0xBF)
    if slashDown and not slashWasDown then chatFromShortcut = true end
    slashWasDown = slashDown
    if iskeypressed(0x0D) or iskeypressed(0x1B) then chatFromShortcut = false end
    return not chatFromShortcut
end

local function macroReady()
    if releaseMacroInputs then releaseMacroInputs() end
    if next(macroHeldKeys)~=nil or macroMouseHeld then return false end
    return type(iskeypressed)=="function" and type(keypress)=="function"
        and type(keyrelease)=="function" and type(isrbxactive)=="function"
        and task and type(task.spawn)=="function" and type(task.wait)=="function"
end
local function macroReport(text)
    if macroError~=text then macroError=text;print("[Macros] "..text) end
end
local macroNotice
local macroNoticeUntil=0
local function noticeDrawing(kind,props)
    local object=Drawing.new(kind)
    ownedDrawings[#ownedDrawings+1]=object
    for key,value in pairs(props)do object[key]=value end
    return object
end
local function showToggleNotice(on, feature)
    if not macroNotice then
        macroNotice={parts={}}
        local function background(kind)
            local object=noticeDrawing(kind,{
                Filled=true,Color=Color3.fromRGB(16,16,20),
                Transparency=1,ZIndex=1000,Visible=false,
            })
            macroNotice.parts[#macroNotice.parts+1]=object
            return object
        end
        macroNotice.horizontal=background("Square")
        macroNotice.vertical=background("Square")
        macroNotice.corners={}
        for i=1,4 do
            local corner=background("Circle")
            corner.Radius=10
            corner.NumSides=24
            macroNotice.corners[i]=corner
        end
        macroNotice.dot=noticeDrawing("Circle",{
            Filled=true,Radius=3,NumSides=16,Color=Color3.fromRGB(235,235,240),
            Transparency=1,ZIndex=1001,Visible=false,
        })
        macroNotice.title=noticeDrawing("Text",{
            Text="ahahaha",Size=13,Font=2,Center=false,Outline=false,
            Color=Color3.fromRGB(240,240,245),Transparency=1,ZIndex=1001,Visible=false,
        })
        macroNotice.text=noticeDrawing("Text",{
            Size=13,Font=2,Center=false,Outline=false,
            Color=Color3.fromRGB(150,150,160),Transparency=1,ZIndex=1001,Visible=false,
        })
        macroNotice.parts[#macroNotice.parts+1]=macroNotice.dot
        macroNotice.parts[#macroNotice.parts+1]=macroNotice.title
        macroNotice.parts[#macroNotice.parts+1]=macroNotice.text
    end
    macroNotice.text.Text=feature .. (on and " is ON" or " is OFF")
    macroNoticeUntil=(tick and tick() or os.clock())+2
end
local function updateMacroNotice()
    if not macroNotice then return end
    local visible=alive and (tick and tick() or os.clock())<macroNoticeUntil
    local camera=world.CurrentCamera
    local size=camera and camera.ViewportSize
    if not size or size.X<=0 then visible=false end
    if visible then
        local width,height,radius=244,38,10
        local x,y=math.max(0,size.X-width-16),16
        macroNotice.horizontal.Position=Vector2.new(x+radius,y)
        macroNotice.horizontal.Size=Vector2.new(width-radius*2,height)
        macroNotice.vertical.Position=Vector2.new(x,y+radius)
        macroNotice.vertical.Size=Vector2.new(width,height-radius*2)
        macroNotice.corners[1].Position=Vector2.new(x+radius,y+radius)
        macroNotice.corners[2].Position=Vector2.new(x+width-radius,y+radius)
        macroNotice.corners[3].Position=Vector2.new(x+radius,y+height-radius)
        macroNotice.corners[4].Position=Vector2.new(x+width-radius,y+height-radius)
        macroNotice.dot.Position=Vector2.new(x+14,y+height/2)
        macroNotice.title.Position=Vector2.new(x+25,y+11)
        macroNotice.text.Position=Vector2.new(x+89,y+11)
    end
    for _,object in ipairs(macroNotice.parts)do object.Visible=visible end
end
-- The master switch starts off on every load.
local macroMasterSwitch=macrosTab:Toggle({
    Name="Macros Enabled",Default=false,Flag="macros_enabled",
    Callback=function(on) macrosOn=on end,
})
macrosOn=macroMasterSwitch.Value==true
macrosTab:Keybind({Name="Toggle Macros",Default="F2",Flag="macro_toggle_key",Mode="Press",Callback=function()
    if not alive or not robloxFocused() or robloxTextFocused() then return end
    macroMasterSwitch:Set(not macroMasterSwitch.Value)
    macrosOn=macroMasterSwitch.Value==true
    print("[Macros] "..(macrosOn and "ON" or "OFF"))
    local noticeOK,noticeErr=pcall(showToggleNotice,macrosOn,"Macro")
    if not noticeOK then macroReport(tostring(noticeErr)) end
    if macrosOn and not macroReady() then
        macroReport("Requires iskeypressed, keypress, keyrelease, isrbxactive and task APIs.")
    end
end})
local function macroTap(vk)
    macroHeldKeys[vk]=true;claimInput(vk)
    local result=keypress(vk)
    if not releaseOwnedInput(vk) then error("Key release failed; macro cancelled") end
    macroHeldKeys[vk]=nil
    if result==false then error("Keypress API rejected input") end
end
local function mountInputBuffer()
    local page=window:Tab("Input Buffer")
    page:Paragraph({Name="Hold to repeat",Content="Choose inputs, then hold 1–4, G or a mouse button to repeat at a 20 ms target interval. Release to stop. After pausing, release held inputs before using them again. Close the menu while playing."})
    local status=page:Paragraph({Name="Input status",Content="Off"})
    local held,blockedUntilUp={},{}
    local stopped=false
    local repeatInterval=.020
    local inputs={
        {key=0x31,name="1"},{key=0x32,name="2"},{key=0x33,name="3"},{key=0x34,name="4"},
        {key=0x47,name="G"},{key=0x01,mouse=1,name="M1"},{key=0x02,mouse=2,name="M2"}
    }
    local function readDown(input)
        if type(iskeypressed)~="function" then return nil end
        local ok,down=pcall(iskeypressed,input.key)
        if not ok or type(down)~="boolean" then return nil end
        return down
    end
    local function releaseInput(input)
        if macroBusy and ((input.mouse==1 and macroMouseHeld) or macroHeldKeys[input.key]) then return true end
        return releaseOwnedInput(input.key)
    end
    local function clearInput(input,requireRelease)
        local state=held[input.key]
        local down=readDown(input)
        if requireRelease and (state or down==true or down==nil) then blockedUntilUp[input.key]=true end
        if state and state.owned and not releaseInput(input) then
            state.pendingRelease=true
            return false
        end
        held[input.key]=nil
        return true
    end
    local function releaseAll()
        for _,input in ipairs(inputs) do clearInput(input,true) end
    end
    local toggle=page:Toggle({Name="20 ms input buffer",Default=false,Flag="input_buffer_25ms",
        Callback=function(on) if not on then releaseAll() end end})
    local toggleKey
    toggleKey=page:Keybind({Name="Toggle input buffer",Default="F3",Mode="Press",Flag="input_buffer_toggle_key",
        Callback=function()
            if stopped or not alive or not robloxFocused() or robloxTextFocused() then return end
            if blockDetectionClaimsKey and blockDetectionClaimsKey(toggleKey and toggleKey.Value) then return end
            toggle:Set(not toggle.Value)
            pcall(showToggleNotice,toggle.Value,"Input buffer")
        end})
    inputBufferToggleKey=toggleKey
    for _,input in ipairs(inputs) do
        local selected=input
        selected.toggle=page:Toggle({Name="Buffer "..selected.name,Default=true,
            Flag="input_buffer_input_"..selected.name:lower(),Callback=function(on)
                if not on then clearInput(selected,true) end
            end})
    end
    local lastStatus
    local function message(text)
        if text~=lastStatus then
            local ok=pcall(function() status:Set(text) end)
            if ok then lastStatus=text end
        end
    end
    local function supported(input)
        if input.mouse==1 then return type(mouse1release)=="function" and type(mouse1press)=="function" end
        if input.mouse==2 then return type(mouse2release)=="function" and type(mouse2press)=="function" end
        return type(keyrelease)=="function" and type(keypress)=="function"
    end
    local function repeatInput(input,state)
        state.owned=true;claimInput(input.key)
        local function send(fn,key)
            local result
            if key then result=fn(key) else result=fn() end
            if result==false then error("Input API rejected event") end
        end
        if input.mouse==1 then send(mouse1release);send(mouse1press)
        elseif input.mouse==2 then send(mouse2release);send(mouse2press)
        else send(keyrelease,input.key);send(keypress,input.key) end
    end
    local lastUpdate
    local function updateBuffer(now)
        if type(now)~="number" or now~=now then releaseAll();message("Waiting for clock");return end
        if lastUpdate and now<lastUpdate then
            lastUpdate=now;releaseAll();message("Clock reset · release held inputs to resume");return
        end
        lastUpdate=now
        for _,input in ipairs(inputs) do
            local state=held[input.key]
            if state and state.pendingRelease then clearInput(input,true) end
        end
        if stopped or not alive then releaseAll();return end
        if not toggle.Value then releaseAll();message("Off");return end
        if macroBusy then releaseAll();message("Paused during macro");return end
        local menuOK,menuOpen=pcall(function() return window:IsOpen() end)
        if not menuOK or menuOpen then releaseAll();message("Paused while menu is open");return end
        local allowedOK,allowed=pcall(macroInputAllowed)
        if not allowedOK or not allowed then releaseAll();message("Paused: focus, chat or whitelist");return end
        if type(iskeypressed)~="function" then releaseAll();message("Key-state API unavailable");return end
        local missing,failed,selectedCount=false,false,0
        for _,input in ipairs(inputs) do
            local down=readDown(input)
            if down==false then blockedUntilUp[input.key]=nil end
            local reserved=toggleKey.Value==input.key
                or (blockDetectionClaimsKey and blockDetectionClaimsKey(input.key))
            if not input.toggle.Value or reserved then
                clearInput(input,true)
            elseif not supported(input) then
                clearInput(input,true);missing=true
            elseif down==nil then
                clearInput(input,true);failed=true
            elseif held[input.key] and held[input.key].pendingRelease then
                failed=true
            elseif blockedUntilUp[input.key] then
                clearInput(input,true)
            else
                selectedCount=selectedCount+1
                local state=held[input.key]
                if not down then
                    clearInput(input,false)
                elseif not state then
                    held[input.key]={nextAt=now+repeatInterval,owned=false}
                elseif now>=state.nextAt then
                    local ok=pcall(repeatInput,input,state)
                    if not ok then clearInput(input,true);failed=true
                    else state.nextAt=now+repeatInterval end
                end
            end
        end
        message(failed and "Input read/send failed · release affected inputs to retry"
            or missing and "Active: some input APIs unavailable"
            or selectedCount==0 and "No available inputs · check toggles or release held inputs"
            or "Active · 20 ms target")
    end
    local function poll()
        local ok,err=pcall(updateBuffer,tick and tick() or os.clock())
        if not ok then releaseAll();message("Retrying buffer: "..tostring(err)) end
    end
    local fallback
    if task and type(task.spawn)=="function" and type(task.wait)=="function" then
        task.spawn(function()
            while alive and not stopped do
                poll()
                task.wait(toggle.Value and .005 or .05)
            end
            releaseAll()
        end)
    else fallback=connectFrame("Heartbeat",poll) end
    return function()
        stopped=true;releaseAll()
        if fallback then pcall(function() fallback:Disconnect() end) end
    end,releaseAll
end

destroyInputBuffer,suspendInputBuffer=mountInputBuffer()

local function mountBlockWatcher()
    local page=window:Tab("Block Detection")
    page:Paragraph({Name="Use a move when unblocked",Content="Enable detection, then hold its key while the target blocks. Presses the chosen move when they unblock within range. Releasing the hold key cancels detection. Aim the move yourself."})
    local enabled=page:Toggle({Name="Enable block detection",Default=false,Flag="auto_unblock_enabled"})
    local activation=page:Keybind({Name="Hold detection",Default="C",Mode="Hold",Flag="auto_unblock_hold_key"})
    local function activationHeld()
        if not enabled.Value or not activation.Value then return false end
        if type(iskeypressed)=="function" then
            local ok,down=pcall(iskeypressed,activation.Value)
            return ok and down==true
        end
        return activation.State==true
    end
    blockDetectionHeld=activationHeld
    blockDetectionClaimsKey=function(key) return enabled.Value and activation.Value~=nil and key==activation.Value end
    local target=page:Dropdown({Name="Target player",Options={"Select a player"},Default="Select a player",Flag="auto_unblock_target"})
    local move=page:Dropdown({Name="Move key",Options={"1","2","3","4"},Default="1",Flag="auto_unblock_move"})
    local range=page:Slider({Name="Maximum distance (studs)",Min=1,Max=500,Default=25,Increment=1,Flag="auto_unblock_range"})
    local status=page:Paragraph({Name="Detection status",Content="Off"})
    local activeStatus=page:Paragraph({Name="Last active status",Content="No active check yet"})
    local stopped=false
    local context,fired=nil,false
    local previousBlocking,openingAt
    local heldKey,releaseAt
    local cachedName,cachedRoster,cachedPlayer
    local openingLifetime=.080
    local function releaseMoveKey()
        if not heldKey then return end
        local key=heldKey
        heldKey=nil;releaseAt=nil
        local released=releaseOwnedInput(key)
        if released then macroHeldKeys[key]=nil end
        macroBusy=false
    end
    local function resetWatch()
        releaseMoveKey()
        context=nil;fired=false;previousBlocking=nil;openingAt=nil
    end
    enabled.Callback=function(on) if not on then resetWatch() end end
    local nextRosterRead,rosterSignature=0,nil
    local lastMessage,lastActiveMessage
    local function message(text)
        if text~=lastMessage then
            local ok=pcall(function() status:Set(text) end)
            if ok then lastMessage=text end
        end
        local ok,menuOpen=pcall(function() return window:IsOpen() end)
        if ok and not menuOpen and lastActiveMessage~=text then
            local updated=pcall(function() activeStatus:Set(text) end)
            if updated then lastActiveMessage=text end
        end
    end
    local function refreshTargets(now)
        if now<nextRosterRead then return end
        nextRosterRead=now+.75
        local names={}
        local me=players.LocalPlayer
        for _,player in ipairs(rosterPlayers) do
            if player~=me then names[#names+1]=tostring(player.Name) end
        end
        table.sort(names,function(a,b) return a:lower()<b:lower() end)
        table.insert(names,1,"Select a player")
        local signature=table.concat(names,"\0")
        if signature~=rosterSignature then target:Refresh(names,true);rosterSignature=signature end
    end
    page:Keybind({Name="Select nearest player",Default="F4",Mode="Press",Flag="auto_unblock_nearest_key",
        Callback=function()
            if stopped or not alive or not robloxFocused() or robloxTextFocused() then return end
            local me=players.LocalPlayer
            local ownCharacter=me and me.Character
            local ownRoot=ownCharacter and ownCharacter:FindFirstChild("HumanoidRootPart")
            if not ownRoot then message("Cannot select nearest: your character is unavailable");return end
            local nearest,nearestDistance
            for _,player in ipairs(rosterPlayers) do
                if player~=me and not isPlayerWhitelisted(player) then
                    local ok,distance=pcall(function()
                        local character=player.Character
                        local root=character and character:FindFirstChild("HumanoidRootPart")
                        local humanoid=character and character:FindFirstChildOfClass("Humanoid")
                        if not root or not humanoid or humanoid.Health<=0 then return nil end
                        return (root.Position-ownRoot.Position).Magnitude
                    end)
                    if ok and type(distance)=="number" and distance==distance
                        and (not nearestDistance or distance<nearestDistance) then
                        nearest=player;nearestDistance=distance
                    end
                end
            end
            if not nearest then message("No eligible nearby player found");return end
            resetWatch()
            nextRosterRead=0
            refreshTargets(tick and tick() or os.clock())
            target:Set(tostring(nearest.Name))
            cachedName=nil;cachedRoster=nil;cachedPlayer=nil
            message("Selected nearest: "..tostring(nearest.Name))
        end})
    local function blockingState(character)
        local marker=character:FindFirstChild("Blocking")
        local function decode(value)
            if type(value)=="boolean" then return value end
            if value==0 then return false end
            if value==1 then return true end
            return nil
        end
        if marker then
            local ok,value=pcall(function() return marker.Value end)
            if ok then
                local flag=decode(value)
                if flag~=nil then return flag end
            end
        end
        local ok,value=pcall(function() return character:GetAttribute("Blocking") end)
        if ok then return decode(value) end
        return nil
    end
    local function resolveMoveSkill(player,character,slot)
        -- SlotN children are absent on some live character kits. They cannot
        -- be a prerequisite for pressing a user-selected key.
        local hudName
        pcall(function()
            local gui=player:FindFirstChild("PlayerGui")
            local hud=gui and gui:FindFirstChild("HUD")
            local moves=hud and hud:FindFirstChild("Moves")
            local row=moves and moves:FindFirstChild(tostring(slot))
            local label=row and row:FindFirstChild("TextLabel")
            if label and type(label.Text)=="string" and label.Text~="" then
                hudName=label.Text:gsub("<.->","")
            end
        end)
        local function matchesHUD(skill,config)
            if not hudName then return false end
            if tostring(skill.Name)==hudName then return true end
            for _,key in ipairs({"NewName","ChangedName","AirVar","AttackVariant","EvasiveVariant","RunVar","BlockVar","MoveVar","NeutralVar"}) do
                local alias=config:FindFirstChild(key)
                if alias then
                    local ok,value=pcall(function() return alias.Value end)
                    if ok and value==hudName then return true end
                end
            end
            return false
        end
        local slotMatch
        local containers={player:FindFirstChild("Backpack"),character}
        for i=1,2 do
            local container=containers[i]
            if container then
                for _,skill in ipairs(container:GetChildren()) do
                    local config=skill:FindFirstChild(".Config")
                    if config then
                        if matchesHUD(skill,config) then return skill end
                        if config:FindFirstChild("Slot"..tostring(slot)) then slotMatch=skill end
                        local value=config:FindFirstChild("Slot")
                        local ok,index=pcall(function() return value and value.Value end)
                        if ok and tonumber(index)==slot then slotMatch=skill end
                    end
                end
            end
        end
        if slotMatch then return slotMatch end
        -- Unknown readiness is not the same as an active cooldown. Let Roblox
        -- handle the chosen key instead of silently blocking unsupported kits.
        return nil
    end
    local function characterIdentity(character)
        local ok,address=pcall(function() return character.Address end)
        if ok and type(address)=="number" and address>0 then return address end
        return character
    end
    local function updateWatcher(now)
        if stopped or not alive then return end
        if heldKey then
            local menuOK,menuOpen=pcall(function() return window:IsOpen() end)
            local allowedOK,allowed=pcall(macroInputAllowed,true)
            if now>=releaseAt or not activationHeld() or not menuOK or menuOpen or not allowedOK or not allowed then releaseMoveKey() end
        end
        -- A temporary dropdown refresh failure must not stop input cleanup or detection.
        pcall(refreshTargets,now)
        if not enabled.Value then resetWatch();message("Off");return end
        if not activationHeld() then resetWatch();message("Hold the detection key to arm");return end
        local name=tostring(target.Value)
        if cachedName~=name or cachedRoster~=rosterPlayers then
            cachedName=name;cachedRoster=rosterPlayers;cachedPlayer=nil
            for _,player in ipairs(rosterPlayers) do
                if tostring(player.Name)==name then cachedPlayer=player;break end
            end
        end
        local chosen=cachedPlayer
        local me=players.LocalPlayer
        if not chosen or chosen==me then resetWatch();message("Choose a player in this server");return end
        if isPlayerWhitelisted(chosen) then resetWatch();message("Paused: selected player is whitelisted");return end
        local character=chosen.Character
        local ownCharacter=me and me.Character
        if not character or not ownCharacter then resetWatch();message("Waiting for characters");return end
        local slot=tonumber(move.Value)
        if not slot or slot<1 or slot>4 or slot%1~=0 then resetWatch();message("Choose move key 1–4");return end
        if activation.Value==0x30+slot then
            resetWatch();message("Choose a hold key different from the move key");return
        end
        local identity=whitelistIdentity(chosen)
        local targetCharacter,localCharacter=characterIdentity(character),characterIdentity(ownCharacter)
        if not context or context.player~=identity or context.character~=targetCharacter
            or context.ownCharacter~=localCharacter or context.slot~=slot or context.holdKey~=activation.Value then
            resetWatch()
            context={player=identity,character=targetCharacter,ownCharacter=localCharacter,slot=slot,holdKey=activation.Value}
        end
        local root=character:FindFirstChild("HumanoidRootPart")
        local ownRoot=ownCharacter:FindFirstChild("HumanoidRootPart")
        local humanoid=character:FindFirstChildOfClass("Humanoid")
        local ownHumanoid=ownCharacter:FindFirstChildOfClass("Humanoid")
        if not root or not ownRoot or not humanoid or not ownHumanoid
            or humanoid.Health<=0 or ownHumanoid.Health<=0 then
            resetWatch();message("Waiting for living characters");return
        end
        local blocking=blockingState(character)
        if blocking==nil then
            previousBlocking=nil;openingAt=nil
            message("Waiting for readable blocking state");return
        end
        if blocking then
            previousBlocking=true;openingAt=nil;fired=false
            -- Resolve HUD names and skill metadata while the target is blocking,
            -- never in the time-sensitive unblock-to-keypress path.
            if now>=(context.nextSkillRead or 0) then
                context.nextSkillRead=now+.1
                local ok,skill=pcall(resolveMoveSkill,me,ownCharacter,slot)
                context.skill=ok and skill or nil
            end
            message("Armed · waiting for target to unblock");return
        end
        if previousBlocking==true then openingAt=now end
        previousBlocking=false
        if heldKey then return end
        if fired then
            if context.skill and not context.confirmed then
                local ok,value=pcall(function() return context.skill:GetAttribute("COOLDOWN") end)
                if ok and type(value)=="number" and value>=0 and value<19.999 then context.confirmed=true end
            end
            if context.confirmed then message("Move "..tostring(slot).." use confirmed · waiting for another block")
            elseif now-(context.sentAt or now)>.25 then message("Move "..tostring(slot).." key sent · game use not confirmed")
            else message("Move "..tostring(slot).." key sent · checking game response") end
            return
        end
        if not openingAt then message("Waiting for target to block, then unblock");return end
        if now-openingAt>openingLifetime then
            openingAt=nil;message("Opening passed · waiting for another block");return
        end
        local distance=(root.Position-ownRoot.Position).Magnitude
        if type(distance)~="number" or distance~=distance or distance>tonumber(range.Value) then
            message("Target outside maximum distance");return
        end
        local menuOK,menuOpen=pcall(function() return window:IsOpen() end)
        if not menuOK or menuOpen or not macroInputAllowed(true) then message("Paused: menu, focus, chat or whitelist");return end
        if macroBusy then message("Paused during macro");return end
        if type(keypress)~="function" or type(keyrelease)~="function" then message("Keyboard APIs unavailable");return end
        if context.skill then
            local ok,value=pcall(function() return context.skill:GetAttribute("COOLDOWN") end)
            if ok and type(value)=="number" and value==value and value>=0 and value<19.999 then
                message("Waiting for selected move cooldown");return
            end
        end
        -- Recheck at dispatch: do not send a late key after a slow lookup or
        -- after the target has already raised their guard again.
        local dispatchTime=tick and tick() or os.clock()
        if dispatchTime-openingAt>openingLifetime then
            openingAt=nil;message("Opening passed · waiting for another block");return
        end
        local finalBlocking=blockingState(character)
        if finalBlocking~=false then
            previousBlocking=finalBlocking;openingAt=nil
            message("Target re-blocked before dispatch");return
        end
        if context.nextAttemptAt and dispatchTime<context.nextAttemptAt then return end
        if suspendInputBuffer then suspendInputBuffer() end
        macroBusy=true
        local key=0x30+slot
        heldKey=key;releaseAt=dispatchTime+.020;macroHeldKeys[key]=true;claimInput(key)
        local ok,result=pcall(keypress,key)
        if ok and result~=false then
            fired=true;openingAt=nil;context.sentAt=dispatchTime;context.confirmed=false
            message("Sent move "..tostring(slot).." on unblock · awaiting game response")
        else
            releaseMoveKey();context.nextAttemptAt=dispatchTime+.020
            message("Input rejected; retrying while the opening is fresh: "..tostring(result))
        end
    end
    local function poll()
        if stopped or not alive then releaseMoveKey();return end
        local ok,err=pcall(updateWatcher,tick and tick() or os.clock())
        if not ok then resetWatch();message("Retrying detection: "..tostring(err)) end
    end
    local heartbeat
    if task and type(task.spawn)=="function" and type(task.wait)=="function" then
        -- Separate the time-sensitive state read from the emulated Heartbeat
        -- cadence. The 1ms target still depends on Matcha scheduling.
        task.spawn(function()
            while alive and not stopped do
                poll()
                task.wait(enabled.Value and (activationHeld() and .001 or .01) or .05)
            end
            releaseMoveKey()
        end)
    else heartbeat=connectFrame("Heartbeat",poll) end
    return function()
        stopped=true;resetWatch()
        blockDetectionHeld=nil;blockDetectionClaimsKey=nil
        if heartbeat then pcall(function() heartbeat:Disconnect() end) end
    end
end

destroyBlockWatcher=mountBlockWatcher()


macrosTab:Section("Aizen Macros")
aizenToggle=macrosTab:Toggle({Name="Use Aizen Macro",Default=false,Flag="macro_use_aizen",Callback=function(on)
    aizenOn=on
    if on and yusukeOn then
        yusukeOn=false
        if yusukeToggle then yusukeToggle:Set(false) end
    end
    if on and dioOn then
        dioOn=false
        if dioToggle then dioToggle:Set(false) end
    end
    if on and gojoOn then
        gojoOn=false
        if gojoToggle then gojoToggle:Set(false) end
    end
end})
local function runMacro(selected)
    if not alive or not macrosOn or not aizenOn or gojoOn or macroBusy or not macroInputAllowed() then return end
    if not macroReady() then
        macroReport("Requires iskeypressed, keypress, keyrelease, isrbxactive and task APIs.")
        return
    end
    if suspendInputBuffer then suspendInputBuffer() end
    macroBusy=true
    task.spawn(function()
        local ok,err=pcall(function()
            if not alive or not macrosOn or not aizenOn or gojoOn or not macroInputAllowed() then return end
            macroTap(selected.first)
            task.wait(selected.delay)
            if alive and macrosOn and aizenOn and not gojoOn and macroInputAllowed() then macroTap(selected.second) end
        end)
        releaseMacroInputs()
        macroBusy=false
        if not ok then macroReport(tostring(err)) end
    end)
end
for index,binding in ipairs(macroBindings)do
    local selected=binding
    macrosTab:Keybind({
        Name=string.char(selected.first).." > "..string.char(selected.second).." ("..tostring(math.floor(selected.delay*1000+.5)).." ms)",
        Default=selected.trigger,
        Flag="macro_sequence_"..tostring(index),
        Mode="Press",
        Callback=function() runMacro(selected) end,
    })
end


macrosTab:Section("Gojo Macros")
gojoToggle=macrosTab:Toggle({Name="Use Gojo Macros",Default=false,Flag="macro_use_gojo",Callback=function(on)
    gojoOn=on
    if on and yusukeOn then
        yusukeOn=false
        if yusukeToggle then yusukeToggle:Set(false) end
    end
    if on and dioOn then
        dioOn=false
        if dioToggle then dioToggle:Set(false) end
    end
    if on and aizenOn then
        aizenOn=false
        if aizenToggle then aizenToggle:Set(false) end
    end
end})
local gojoBindings={
    {name="TP + Pull Blue",key="Z",steps={{0x33,.072},{0x33,.020},{0x51,0}}},
    {name="Instant Blue TP",key="T",steps={{0x33,.092},{0x51,0}}},
    {name="Purple Combo",key="MButton",steps={{0x33,.010},{0x32,1.550},{0x20,0},{0x51,0}}},
    {name="TP + Blue (blue)",key="V",steps={{0x33,.020},{0x51,0}}},
}
local function runGojoMacro(selected)
    if not alive or not macrosOn or not gojoOn or macroBusy or not macroInputAllowed() then return end
    if not macroReady() then
        macroReport("Requires iskeypressed, keypress, keyrelease, isrbxactive and task APIs.")
        return
    end
    if suspendInputBuffer then suspendInputBuffer() end
    macroBusy=true
    task.spawn(function()
        local ok,err=pcall(function()
            for _,step in ipairs(selected.steps)do
                if not alive or not macrosOn or not gojoOn or not macroInputAllowed() then return end
                macroTap(step[1])
                if step[2]>0 then task.wait(step[2]) end
            end
        end)
        releaseMacroInputs()
        macroBusy=false
        if not ok then macroReport(tostring(err)) end
    end)
end
for index,binding in ipairs(gojoBindings)do
    local selected=binding
    macrosTab:Keybind({
        Name=selected.name,Default=selected.key,
        Flag="gojo_macro_sequence_"..tostring(index),Mode="Press",
        Callback=function() runGojoMacro(selected) end,
    })
end


macrosTab:Section("DIO Macros")
dioToggle=macrosTab:Toggle({Name="Use DIO Macros",Default=false,Flag="macro_use_dio",Callback=function(on)
    dioOn=on
    if on and yusukeOn then
        yusukeOn=false
        if yusukeToggle then yusukeToggle:Set(false) end
    end
    if on then
        aizenOn=false;gojoOn=false
        if aizenToggle then aizenToggle:Set(false) end
        if gojoToggle then gojoToggle:Set(false) end
    end
end})
local function runUptiltMacro(profile, isSelected)
    if not alive or not macrosOn or not isSelected() or macroBusy or not macroInputAllowed() then return end
    if not macroReady() or type(mouse1press)~="function" or type(mouse1release)~="function" then
        macroReport(profile.." requires mouse1press and mouse1release plus the keyboard macro APIs.")
        return
    end
    if suspendInputBuffer then suspendInputBuffer() end
    macroBusy=true
    task.spawn(function()
        local mouseHeld,spaceHeld=false,false
        local function active() return alive and macrosOn and isSelected() and macroInputAllowed() end
        local ok,err=pcall(function()
            if not active() then return end
            mouseHeld=true;macroMouseHeld=true;claimInput(1)
            if mouse1press()==false then error("Mouse press API rejected input") end
            task.wait(.230)
            if not active() then return end
            spaceHeld=true;macroHeldKeys[0x20]=true;claimInput(0x20)
            if keypress(0x20)==false then error("Keypress API rejected input") end
            task.wait(.210)
            if not active() then return end
            macroTap(0x33)
        end)
        if spaceHeld or mouseHeld then releaseMacroInputs() end
        releaseMacroInputs()
        macroBusy=false
        if not ok then macroReport(tostring(err)) end
    end)
end
macrosTab:Keybind({Name="Uptilt",Default="X",Flag="dio_uptilt_key",Mode="Press",
    Callback=function() runUptiltMacro("DIO", function() return dioOn end) end})

macrosTab:Section("Yusuke Macros")
yusukeToggle=macrosTab:Toggle({Name="Use Yusuke Macros",Default=false,Flag="macro_use_yusuke",Callback=function(on)
    yusukeOn=on
    if on then
        aizenToggle:Set(false)
        gojoToggle:Set(false)
        dioToggle:Set(false)
    end
end})
macrosTab:Keybind({Name="Uptilt",Default="X",Flag="yusuke_uptilt_key",Mode="Press",
    Callback=function() runUptiltMacro("Yusuke", function() return yusukeOn end) end})

connection=connectFrame("Heartbeat",function()
    _G.ABAMainTimingAt=tick and tick() or os.clock()
    pcall(updateMacroNotice)
    if not macroBusy and releaseMacroInputs then pcall(releaseMacroInputs) end
    if not alive then return end
    local inputOK, acceptsInput = pcall(macroInputAllowed)
    if not inputOK or not acceptsInput then
        suspendCameraTimings()
        local now=tick and tick() or os.clock()
        if kokuOn and not _G.ABAInputBlockedLong(now) then pcall(updateKokushibo,now) end
        return
    end
    local ok,err=pcall(update)
    if not ok then
        message("Tracking unavailable; see Matcha output.")
        if tostring(err) ~= lastError then lastError=tostring(err); print("[Nanami Timing] "..lastError) end
    end
    local otherOK,otherError=pcall(updateOtherTimings)
    do
        local now=tick and tick() or os.clock()
        local okBusy,busy=pcall(_G.ABATimingInProgress,now)
        if not (okBusy and busy) then pcall(flushTimingLog,now) end
    end
    if not otherOK and tostring(otherError)~=lastError then
        lastError=tostring(otherError);print("[ABA Timings] "..lastError)
    end
end)
-- The same timing checks, run from the quick check the Mode ESP already
-- calls between players (_G.ABATimingTick). Matcha runs everything on one
-- thread: with the ESP on, the loop above could stall for over 0.1 s, and
-- Toji's camera zoom (in to FOV 6 in ~0.12 s, window right after) was
-- missed completely (traced: readings stopped at FOV 28.6 / 18.3). Runs
-- only when the loop above hasn't had a turn for a frame, so never more
-- often than normal. The ESP itself is unchanged. (_G: the main scope is
-- at Luau's 200-local limit.)
_G.ABAOtherTimingsTick=function()
    if not alive or _G.ABAOtherTimingsBusy then return end
    local now=tick and tick() or os.clock()
    if now-(_G.ABAMainTimingAt or 0)<.016 then return end
    _G.ABAMainTimingAt=now
    _G.ABAOtherTimingsBusy=true
    local inputOK,acceptsInput=pcall(macroInputAllowed)
    if inputOK and acceptsInput then
        pcall(update)
        pcall(updateOtherTimings)
    end
    _G.ABAOtherTimingsBusy=false
end
-- Capture camera orientation once; use the runner's native projection for drawing.
local rendererProjectionActive=false
local function screenProjection(camera,nativeESP)
    if not camera then return nil end
    local view=camera.ViewportSize
    local frame={camera=camera,width=view.X,height=view.Y}
    if nativeESP and type(WorldToScreen)=="function" then
        -- Native projection reads the renderer through Matcha itself. Do not
        -- discard moving-camera updates because 32 separate float reads differ.
        frame.nativeESP=true
        frame.backend="WorldToScreen"
        pcall(function()
            local fov=camera.FieldOfView
            if type(fov)=="number" and fov>0 and fov<180 then
                frame.focal=view.Y/(2*math.tan(math.rad(fov)/2))
            end
            local matrix={camera.CFrame:GetComponents()}
            if #matrix~=12 then return end
            for i=1,12 do
                if type(matrix[i])~="number" or matrix[i]~=matrix[i] then return end
            end
            local length=matrix[6]^2+matrix[9]^2+matrix[12]^2
            if length>.99 and length<1.01 then frame.scaleCamera=matrix end
        end)
        return frame
    end
    -- One renderer matrix for the whole draw pass. Native projection calls and
    -- camera properties can otherwise come from different camera updates.
    if visualEngineOffset and viewMatrixOffset and type(getbase)=="function" and type(memory_read)=="function" then
        pcall(function()
            local engine=memory_read("uintptr_t",getbase()+visualEngineOffset)
            if type(engine)~="number" or engine<4096 then return end
            if renderDimensionsOffset and renderDimensionsOffset>0 and renderDimensionsOffset<8192 then
                local width=memory_read("float",engine+renderDimensionsOffset)
                local height=memory_read("float",engine+renderDimensionsOffset+4)
                if type(width)=="number" and type(height)=="number" and width>=64 and height>=64 and width<=32768 and height<=32768 then
                    frame.width,frame.height=width,height
                end
            end
            local address=engine+viewMatrixOffset
            local m={}
            for i=1,16 do
                local v=memory_read("float",address+(i-1)*4)
                if type(v)~="number" or v~=v or math.abs(v)>1e12 then return end
                m[i]=v
            end
            -- Reject a matrix that changed while its rows were being read.
            for i=1,16 do
                if memory_read("float",address+(i-1)*4)~=m[i] then return end
            end
            local upLength=math.sqrt(m[5]^2+m[6]^2+m[7]^2)
            local forwardLength=math.sqrt(m[13]^2+m[14]^2+m[15]^2)
            if upLength<.01 or upLength>100 or forwardLength<.9 or forwardLength>1.1 then return end
            frame.renderer=m
            frame.pixelsPerDepth=frame.height*.5*upLength
        end)
    end
    if frame.renderer then rendererProjectionActive=true;return frame end
    -- Once renderer projection is established, never jump to a differently
    -- timed Camera.CFrame / native projection on a rejected matrix sample.
    -- The caller retains the previous drawings until the next valid snapshot.
    if rendererProjectionActive then return nil end
    pcall(function()
        local fov=camera.FieldOfView
        if type(fov)=="number" and fov>0 and fov<180 then
            frame.fov=fov
            frame.focal=view.Y/(2*math.tan(math.rad(fov)/2))
        end
    end)
    pcall(function() frame.position=camera.CFrame.Position end)
    pcall(function()
        local matrix={camera.CFrame:GetComponents()}
        if #matrix~=12 then return end
        for i=1,12 do
            if type(matrix[i])~="number" or matrix[i]~=matrix[i] then return end
        end
        local rightLength=matrix[4]^2+matrix[7]^2+matrix[10]^2
        local upLength=matrix[5]^2+matrix[8]^2+matrix[11]^2
        local backLength=matrix[6]^2+matrix[9]^2+matrix[12]^2
        if math.abs(rightLength-1)>.01 or math.abs(upLength-1)>.01 or math.abs(backLength-1)>.01 then return end
        frame.right=Vector3.new(matrix[4],matrix[7],matrix[10])
        frame.up=Vector3.new(matrix[5],matrix[8],matrix[11])
        frame.forward=Vector3.new(-matrix[6],-matrix[9],-matrix[12])
        if frame.focal then frame.matrix=matrix end
    end)
    local function readDirection(name)
        local ok,value=pcall(function() return camera.CFrame[name] end)
        if not ok or not value then return nil end
        local valid,x,y,z=pcall(function() return value.X,value.Y,value.Z end)
        if not valid or type(x)~="number" or type(y)~="number" or type(z)~="number" then return nil end
        local length=x*x+y*y+z*z
        if length<.99 or length>1.01 then return nil end
        return Vector3.new(x,y,z)
    end
    if not frame.right then frame.right=readDirection("RightVector") end
    if not frame.up then frame.up=readDirection("UpVector") end
    if not frame.forward then frame.forward=readDirection("LookVector") end
    return frame
end
local function projectToScreen(position,camera,frame)
    if not camera or not position then return nil,false end
    frame=frame or screenProjection(camera)
    if frame and frame.renderer then
        local m=frame.renderer
        local x,y,z=position.X,position.Y,position.Z
        local depth=m[13]*x+m[14]*y+m[15]*z+m[16]
        if depth<=.01 then return nil,false,depth end
        local sx=frame.width*.5*(1+(m[1]*x+m[2]*y+m[3]*z+m[4])/depth)
        local sy=frame.height*.5*(1-(m[5]*x+m[6]*y+m[7]*z+m[8])/depth)
        return Vector2.new(sx,sy),sx>=0 and sy>=0 and sx<=frame.width and sy<=frame.height,depth
    end
    -- Use the captured camera pose before APIs which re-sample the camera.
    if frame and frame.matrix then
        local m=frame.matrix
        local dx,dy,dz=position.X-m[1],position.Y-m[2],position.Z-m[3]
        local depth=-(dx*m[6]+dy*m[9]+dz*m[12])
        if depth<=.01 then return nil,false,depth end
        local x=frame.width/2+(dx*m[4]+dy*m[7]+dz*m[10])*frame.focal/depth
        local y=frame.height/2-(dx*m[5]+dy*m[8]+dz*m[11])*frame.focal/depth
        return Vector2.new(x,y),x>=0 and y>=0 and x<=frame.width and y<=frame.height,depth
    end
    local function accept(point,visible,is2D)
        if not point then return nil,false end
        local ok,x,y=pcall(function() return point.X,point.Y end)
        if not ok or type(x)~="number" or type(y)~="number" or x~=x or y~=y then return nil,false end
        local depth
        -- WorldToScreen returns Vector2; it has no camera-space Z component.
        if not is2D then pcall(function() local z=point.Z;if type(z)=="number" then depth=z end end) end
        if depth and depth<=0 then return nil,false,depth end
        if visible==nil then
            local v=camera.ViewportSize
            visible=x>=0 and y>=0 and x<=v.X and y<=v.Y
        end
        return point,visible,depth
    end
    -- Keep every point in a frame on the same native projection backend.
    if (not frame or not frame.backend or frame.backend=="WorldToScreen") and type(WorldToScreen)=="function" then
        local ok,point,visible=pcall(WorldToScreen,position)
        if ok and point then
            local accepted,onScreen,depth=accept(point,visible,true)
            if accepted or depth then
                if frame then frame.backend="WorldToScreen" end
                return accepted,onScreen,depth
            end
        end
        if frame and frame.backend=="WorldToScreen" then return nil,false end
    end
    if not frame or not frame.backend or frame.backend=="Viewport" then
        local ok,point,visible=pcall(function() return camera:WorldToViewportPoint(position) end)
        if ok and point then
            local accepted,onScreen,depth=accept(point,visible)
            if accepted or depth then
                if frame then frame.backend="Viewport" end
                return accepted,onScreen,depth
            end
        end
        if frame and frame.backend=="Viewport" then return nil,false end
    end
    -- Older runners lacking both methods can still use a valid camera matrix.
    if frame and frame.matrix then
        local m=frame.matrix
        local dx,dy,dz=position.X-m[1],position.Y-m[2],position.Z-m[3]
        local depth=-(dx*m[6]+dy*m[9]+dz*m[12])
        if depth<=.01 then return nil,false,depth end
        local x=frame.width/2+(dx*m[4]+dy*m[7]+dz*m[10])*frame.focal/depth
        local y=frame.height/2-(dx*m[5]+dy*m[8]+dz*m[11])*frame.focal/depth
        frame.backend="Matrix"
        return Vector2.new(x,y),x>=0 and y>=0 and x<=frame.width and y<=frame.height,depth
    end
    return nil,false
end

local function mountHeadRide()
    --[[
        Anime Battle Arena - Head Ride 

        gotta use or own settings 
    depends on ping and  what not
    ]]

    local controls = {}
    local connections = {}
    local RunService  = game:GetService("RunService")
    local LocalPlayer = players.LocalPlayer

    -- ===========================================================================
    -- helpers
    -- ===========================================================================
    local function safe(fn, fallback)
        local ok, res = pcall(fn)
        if ok then return res end
        return fallback
    end

    local function notify(content,title,duration)
        pcall(function() window:Notify({Title=title or "Head Ride",Content=tostring(content),Duration=duration or 4}) end)
    end
    local function finiteVector(vector,limit)
        limit=limit or 1e7
        local ok,valid=pcall(function()
            for _,key in ipairs({"X","Y","Z"}) do
                local value=vector[key]
                if type(value)~="number" or value~=value or math.abs(value)>limit then return false end
            end
            return true
        end)
        return ok and valid==true
    end
    -- Crash safety: in Matcha, setting a property writes straight into
    -- Roblox's memory. Writing to a part that was just destroyed (death,
    -- respawn, teleport) writes into freed memory and can crash the game, and
    -- pcall can't prevent that. So only ever write to the part that is, right
    -- now, the living local character's root part, compared by address
    -- (Matcha returns a new wrapper object on every read).
    local function addressOf(object)
        local ok,address=pcall(function() return object.Address end)
        if ok and type(address)=="number" and address>4096 then return address end
    end
    local liveRootAddress -- defined after myRoot/isAlive below
    local velocityPart,velocityAddress
    local function stopRideVelocity()
        local part,address=velocityPart,velocityAddress
        velocityPart,velocityAddress=nil,nil
        if not part or not address then return end
        -- the part we sped up must still be our live root; otherwise it's gone
        -- (or about to be) and writing to it is what crashes the game
        if not liveRootAddress or liveRootAddress()~=address then return end
        local zero=Vector3.new(0,0,0)
        pcall(function() part.AssemblyLinearVelocity=zero end)
        pcall(function() part.Velocity=zero end)
    end

    local function gv(id, default)
        local control = controls[id]
        if control and control.Value ~= nil then
            if control.Options then return (table.find(control.Options, control.Value) or 1) - 1 end
            return control.Value
        end
        return default
    end

    local function charOf(plr)
        return safe(function() return plr.Character end, nil)
    end

    local function partOf(model, name)
        if not model then return nil end
        return safe(function() return model:FindFirstChild(name) end, nil)
    end

    local function rootOf(model)
        if not model then return nil end
        return safe(function()
            return model:FindFirstChild("HumanoidRootPart")
                or model:FindFirstChild("UpperTorso")
                or model:FindFirstChild("Torso")
        end, nil)
    end

    local function humOf(model)
        if not model then return nil end
        return safe(function() return model:FindFirstChildOfClass("Humanoid") end, nil)
            or safe(function() return model:FindFirstChild("Humanoid") end, nil)
    end

    local function myRoot()  return rootOf(charOf(LocalPlayer)) end
    local function myPos()
        local r = myRoot()
        if not r then return nil end
        return safe(function() return r.Position end, nil)
    end

    -- Velocity is a documented BasePart property; AssemblyLinearVelocity is too.
    local function velOf(part)
        local v = safe(function() return part.AssemblyLinearVelocity end, nil)
        if finiteVector(v,10000) then return v end
        v=safe(function() return part.Velocity end,nil)
        if finiteVector(v,10000) then return v end
        return Vector3.new(0,0,0)
    end

    local function isAlive(plr)
        local hum = humOf(charOf(plr))
        if not hum then return false end
        local hp = safe(function() return hum.Health end, 0) or 0
        return hp > 0
    end
    -- address of the living local root part right now (nil while dead,
    -- respawning or teleporting); every physics write is checked against it
    liveRootAddress=function()
        LocalPlayer=players.LocalPlayer
        if not isAlive(LocalPlayer) then return nil end
        local root=myRoot()
        local address=root and addressOf(root)
        if not address then return nil end
        -- the root must still be parented to our current character
        local character=charOf(LocalPlayer)
        local parent=safe(function() return root.Parent end,nil)
        if not character or not parent or addressOf(parent)~=addressOf(character) then return nil end
        return address
    end

    local function sameTeam(plr)
        if safe(function() return LocalPlayer.Neutral end,false)==true
            or safe(function() return plr.Neutral end,false)==true then return false end
        local a = safe(function() return LocalPlayer.Team end, nil)
        local b = safe(function() return plr.Team end, nil)
        if a == nil or b == nil then return false end
        local an=type(a)=="string" and a or safe(function() return a.Name end,nil)
        local bn=type(b)=="string" and b or safe(function() return b.Name end,nil)
        if type(an)=="string" and type(bn)=="string" then
            return an~="" and an:lower()~="neutral" and an:lower()==bn:lower()
        end
        return a == b
    end

    -- ===========================================================================
    -- state
    -- ===========================================================================
    local targets      = {}     -- refreshed by a polling loop
    local currentTarget = nil
    local rideKb
    local lockedTarget = nil
    local lastStatus   = "idle"
    local stepCount    = 0
    local stepRate     = 0

    -- ===========================================================================
    -- target list (polled - cheap, and avoids leaning on join/leave events)
    -- ===========================================================================
    task.spawn(function()
        while alive do
            LocalPlayer=players.LocalPlayer
            local list = {}
            for _, plr in ipairs(safe(function() return players:GetPlayers() end, {}) or {}) do
                if plr ~= LocalPlayer and not isPlayerWhitelisted(plr) then
                    list[#list + 1] = plr
                end
            end
            targets = list
            wait(0.25)
        end
    end)

    -- ===========================================================================
    -- target selection
    -- ===========================================================================
    local function screenDistToCentre(pos)
        local cam = safe(function() return world.CurrentCamera end, nil)
        local screen,onScreen=projectToScreen(pos,cam)
        if not screen or not onScreen then return nil end
        local vps  = cam and safe(function() return cam.ViewportSize end, nil)
        if not vps then return nil end
        local dx = screen.X - (vps.X / 2)
        local dy = screen.Y - (vps.Y / 2)
        return math.sqrt((dx * dx) + (dy * dy))
    end

    local function pickTarget()
        local origin = myPos()
        if not origin then return nil end

        local maxDist   = tonumber(gv("ride_range", 150)) or 150
        local teamCheck = gv("ride_team", false)
        local mode      = tonumber(gv("ride_target", 0)) or 0   -- 0 = nearest, 1 = crosshair

        local best, bestScore = nil, nil

        for _, plr in ipairs(targets) do
            if not isPlayerWhitelisted(plr) and isAlive(plr) and not (teamCheck and sameTeam(plr)) then
                local root = rootOf(charOf(plr))
                local pos  = root and safe(function() return root.Position end, nil)
                if pos then
                    local dist = (pos - origin).Magnitude
                    if dist <= maxDist then
                        local score
                        if mode == 1 then
                            score = screenDistToCentre(pos)      -- nil when off screen
                        else
                            score = dist
                        end
                        if score and (not bestScore or score < bestScore) then
                            best, bestScore = plr, score
                        end
                    end
                end
            end
        end

        return best
    end

    local function targetValid(plr)
        if not plr or isPlayerWhitelisted(plr) then return false end
        if not isAlive(plr) or (gv("ride_team", false) and sameTeam(plr)) then return false end
        local origin = myPos()
        local root   = rootOf(charOf(plr))
        local pos    = root and safe(function() return root.Position end, nil)
        if not origin or not pos then return false end
        local maxDist = tonumber(gv("ride_range", 150)) or 150
        return (pos - origin).Magnitude <= maxDist * 1.25
    end

    -- ===========================================================================
    -- keybind gate
    -- ===========================================================================
    local function keybindActive()
        return rideKb and rideKb.Value and rideKb.State == true
    end

    local function rideEnabled()
        return gv("ride_on", false) and keybindActive() and macroInputAllowed()
    end

    -- ===========================================================================
    -- the ride
    -- ===========================================================================
    local function goalPosition(targetPlr)
        local char = charOf(targetPlr)
        local head = partOf(char, "Head")
        local root = rootOf(char)
        local anchor = head or root
        if not anchor then return nil end

        local pos = safe(function() return anchor.Position end, nil)
        if not finiteVector(pos) then return nil end

        -- sit above the head, not inside it
        local height = tonumber(gv("ride_height", 4.0)) or 4.0
        if not head and root then
            height = height + 1.5          -- root sits lower than the head
        end

        local goal = pos + Vector3.new(0, height, 0)

        -- lead a moving target
        local pred = (tonumber(gv("ride_pred", 0.08)) or 0.08)
        if pred > 0 then
            goal = goal + (velOf(anchor) * pred)
        end

        return goal
    end

    -- where the correction runs: 0 Heartbeat, 1 RenderStepped, 2 dedicated loop
    local function updateSource()
        return tonumber(gv("ride_tick", 2)) or 2
    end

    local lastStep = nil

    local function rideStep()
        LocalPlayer=players.LocalPlayer
        local now = safe(function() return tick() end, nil)
        local dt  = (lastStep and now) and (now - lastStep) or 0.016
        lastStep  = now
        -- a long gap (alt-tab, lag spike) must not turn into one huge step
        dt = math.clamp(dt, 0.001, 0.1)

        if not rideEnabled() then
            stopRideVelocity()
            currentTarget, lockedTarget = nil, nil
            lastStatus = "idle"
            return
        end

        local me = myRoot()
        if not me or not isAlive(LocalPlayer) then
            stopRideVelocity()
            currentTarget, lockedTarget = nil, nil
            lastStatus = "no living character"
            return
        end

        -- keep the locked target while it is still valid
        if gv("ride_lock", true) and targetValid(lockedTarget) then
            currentTarget = lockedTarget
        else
            currentTarget = pickTarget()
            lockedTarget  = currentTarget
        end

        if not currentTarget then
            stopRideVelocity()
            lastStatus = "no target"
            return
        end

        local goal = goalPosition(currentTarget)
        if not finiteVector(goal) then
            stopRideVelocity()
            lastStatus = "target has no head"
            return
        end

        local here = safe(function() return me.Position end, nil)
        if not finiteVector(here) then
            stopRideVelocity()
            lastStatus = "cannot read position"
            return
        end

        local mode = tonumber(gv("ride_mode", 0)) or 0   -- 0 = position, 1 = velocity

        local delta   = goal - here
        local dist    = delta.Magnitude
        local climb   = tonumber(gv("ride_climb", 45)) or 45   -- studs/s, 0 = instant
        local arrived = dist <= 1.0

        if mode == 0 then
            stopRideVelocity()
            local dest
            if climb > 0 then
                -- travel at a fixed speed, so the approach reads as a climb
                local maxStep = climb * dt
                if dist > maxStep then
                    dest = here + (delta.Unit * maxStep)
                else
                    dest = goal
                end
            else
                dest = goal
            end
            if not finiteVector(dest) then stopRideVelocity();lastStatus="invalid movement reading";return end
            -- re-check right before writing: never write to a part that just died
            if liveRootAddress()~=addressOf(me) then stopRideVelocity();lastStatus="character changed";return end
            if pcall(function() me.Position = dest end) then
                stepCount = stepCount + 1
                lastStatus = arrived and "riding (position)" or "climbing"
            else
                lastStatus = "position write failed"
            end
        else
            local gain = tonumber(gv("ride_gain", 12)) or 12
            local want = delta * gain
            if climb > 0 and want.Magnitude > climb then
                want = want.Unit * climb
            end
            if not finiteVector(want,10000) then stopRideVelocity();lastStatus="invalid velocity reading";return end
            local meAddress=liveRootAddress()
            if not meAddress or meAddress~=addressOf(me) then stopRideVelocity();lastStatus="character changed";return end
            -- compare by address: Matcha returns a new wrapper every read
            if velocityAddress and velocityAddress~=meAddress then stopRideVelocity() end
            local ok = pcall(function() me.AssemblyLinearVelocity = want end)
            if not ok then
                ok = pcall(function() me.Velocity = want end)
            end
            if ok then
                velocityPart,velocityAddress=me,meAddress
                stepCount = stepCount + 1
                lastStatus = arrived and "riding (velocity)" or "climbing"
            else
                stopRideVelocity()
                lastStatus = "velocity write failed"
            end
        end
    end

    local function updateRide()
        local ok, err = pcall(rideStep)
        if not ok then
            stopRideVelocity()
            currentTarget, lockedTarget = nil, nil
            lastStatus = tostring(err)
        end
    end

    connections[#connections + 1] = connectFrame("Heartbeat",function()
        if not alive then return end
        if updateSource() == 0 then updateRide() end
    end)

    connections[#connections + 1] = connectFrame("RenderStepped",function()
        if not alive then return end
        if updateSource() == 1 then updateRide() end
    end)

    -- dedicated loop, so the correction rate is not capped by your frame rate
    task.spawn(function()
        while alive do
            if updateSource() == 2 then
                updateRide()
                local hz = math.clamp(tonumber(gv("ride_hz", 120)) or 120, 30, 240)
                wait(1 / hz)
            else
                wait(0.1)
            end
        end
    end)

    -- sample the achieved rate once a second so the menu can show it
    task.spawn(function()
        while alive do
            wait(1)
            stepRate  = stepCount
            stepCount = 0
        end
    end)

    -- ===========================================================================
    -- target indicator
    -- ===========================================================================
    local circle, label, line

    local function makeDrawing(kind, configure)
        local drawing = safe(function() return Drawing.new(kind) end, nil)
        if drawing then
            pcall(function() drawing.Visible = false end)
            pcall(configure, drawing)
        end
        return drawing
    end

    local function hideDrawings()
        for _, drawing in pairs({circle, label, line}) do
            pcall(function() drawing.Visible = false end)
        end
    end

    local function indicatorColour()
        local v = gv("ride_colour", nil)
        if typeof and typeof(v) == "Color3" then return v end
        if type(v) == "table" then
            local r = v.r or v[1] or 120
            local g = v.g or v[2] or 220
            local b = v.b or v[3] or 255
            if r > 1 or g > 1 or b > 1 then return Color3.fromRGB(r, g, b) end
            return Color3.new(r, g, b)
        end
        return Color3.fromRGB(120, 220, 255)
    end

    connections[#connections + 1] = connectFrame("RenderStepped",function()
        if not alive then return end
        local showMarker = gv("ride_marker", true)
        local showTracer = gv("ride_tracer", false)
        if not currentTarget or isPlayerWhitelisted(currentTarget) or not rideEnabled() or not (showMarker or showTracer) then
            hideDrawings()
            return
        end

        local char = charOf(currentTarget)
        local head = partOf(char, "Head") or rootOf(char)
        local pos  = head and safe(function() return head.Position end, nil)
        if not pos then
            hideDrawings()
            return
        end

        local screen,onScreen=projectToScreen(pos,world.CurrentCamera)
        if not screen or not onScreen then
            hideDrawings()
            return
        end

        local col    = indicatorColour()
        local origin = myPos()
        local dist   = origin and (pos - origin).Magnitude or 0

        if showMarker then
            circle = circle or makeDrawing("Circle", function(draw)
                draw.Thickness, draw.Radius = 2, 14
            end)
            label = label or makeDrawing("Text", function(draw)
                draw.Center, draw.Outline = true, true
                draw.FontSize = 13
            end)
            if circle then
                pcall(function()
                    circle.Color, circle.Position = col, Vector2.new(screen.X, screen.Y)
                    circle.Visible = true
                end)
            end
            if label then
                pcall(function()
                    label.Color = col
                    label.Text = safe(function() return currentTarget.Name end, "?")
                        .. "  " .. math.floor(dist) .. " studs"
                    label.Position, label.Visible = Vector2.new(screen.X, screen.Y - 30), true
                end)
            end
        else
            if circle then pcall(function() circle.Visible = false end) end
            if label then pcall(function() label.Visible = false end) end
        end

        local viewport = showTracer and safe(function() return workspace.CurrentCamera.ViewportSize end, nil)
        if viewport then
            line = line or makeDrawing("Line", function(draw) draw.Thickness = 1 end)
            if line then
                pcall(function()
                    line.Color = col
                    line.From = Vector2.new(viewport.X / 2, viewport.Y)
                    line.To = Vector2.new(screen.X, screen.Y)
                    line.Visible = true
                end)
            end
        elseif line then
            pcall(function() line.Visible = false end)
        end
    end)

    -- ===========================================================================
    -- UI
    -- ===========================================================================

    local tab = window:Tab("Head Ride")
    local function toggle(id, name, default)
        controls[id] = tab:Toggle({Name = name, Default = default, Flag = id})
    end
    local function slider(id, name, min, max, default, increment)
        controls[id] = tab:Slider({Name = name, Min = min, Max = max, Default = default, Increment = increment, Flag = id})
    end
    local function dropdown(id, name, options, default)
        controls[id] = tab:Dropdown({Name = name, Options = options, Default = options[default + 1], Flag = id})
    end

    controls.ride_on = tab:Toggle({Name = "Enabled", Default = false, Flag = "ride_on"})
    local rideToggleKey
    rideToggleKey=tab:Keybind({
        Name = "Toggle Head Ride", Default = "F8", Mode = "Press", Flag = "ride_toggle_key",
        Callback = function()
            if inputBufferToggleKey and rideToggleKey and inputBufferToggleKey.Value==rideToggleKey.Value then
                notify("Choose a Head Ride toggle key different from the Input Buffer toggle key.","Keybind conflict");return
            end
            if macroInputAllowed() then
                local enabled = controls.ride_on
                enabled:Set(not enabled.Value)
                pcall(showToggleNotice, enabled.Value, "Head Ride")
            end
        end,
    })
    tab:Section("Head Ride Settings")
    rideKb = tab:Keybind({
        Name = "Hold to Head Ride", Default = "9", Mode = "Hold", Flag = "ride_kb",
    })
    slider("ride_height", "Height above head", 0, 12, 1.5, 0.1)
    slider("ride_pred", "Prediction (s)", 0, 0.5, 0.32, 0.01)
    slider("ride_range", "Max range", 10, 500, 10, 1)
    dropdown("ride_mode", "Move by", {"Set position", "Velocity"}, 1)
    slider("ride_climb", "Rise speed (studs/s)", 0, 300, 87, 1)
    slider("ride_gain", "Velocity gain", 1, 40, 12, 0.1)
    dropdown("ride_tick", "Update on", {"Heartbeat", "RenderStepped", "Fast loop"}, 2)
    slider("ride_hz", "Fast loop rate (per second)", 30, 240, 120, 1)

    tab:Section("Target")
    dropdown("ride_target", "Pick by", {"Nearest", "Closest to crosshair"}, 0)
    toggle("ride_lock", "Stay on one target", true)
    toggle("ride_team", "Ignore teammates", true)
    tab:Button({Name = "Drop target", Callback = function()
        lockedTarget, currentTarget = nil, nil
        stopRideVelocity()
    end})

    tab:Section("Indicator")
    toggle("ride_marker", "Show target marker", true)
    controls.ride_colour = tab:Colorpicker({Name = "Marker color", Default = Color3.fromRGB(255, 255, 255), Flag = "ride_colour"})
    toggle("ride_tracer", "Tracer line", true)

    tab:Section("Misc")
    local status = tab:Paragraph({Name = "Live status", Content = "idle"})
    task.spawn(function()
        while alive do
            local targetName = currentTarget and safe(function() return currentTarget.Name end, "?") or "none"
            local ping = safe(function() return GetPingValue() end, "?")
            status:Set(string.format("Status: %s | Updates: %d/s\nTarget: %s | players: %d | Ping: %s ms",
                lastStatus, stepRate, targetName, #targets, tostring(ping)))
            wait(0.25)
        end
    end)
    tab:Button({Name = "Test movement write", Callback = function()
            -- yielding inside the render callback would stall the UI, so spawn it
            task.spawn(function()
                if not alive or not robloxFocused() then return end
                local r = myRoot()
                if not r then
                    notify("No character found", "Head Ride", 3)
                    return
                end
                local before = safe(function() return r.Position end, nil)
                if not before then
                    notify("Cannot read Position at all", "Head Ride", 4)
                    return
                end
                if liveRootAddress()~=addressOf(r) then
                    notify("Character not ready", "Head Ride", 3)
                    return
                end
                pcall(function() r.Position = before + Vector3.new(0, 6, 0) end)
                wait(0.2)
                if not alive then return end
                local after = safe(function() return r.Position end, nil)
                if not after then
                    notify("Could not read position back", "Head Ride", 4)
                    return
                end
                local moved = (after - before).Magnitude
                if moved > 1.5 then
                    notify(string.format("Position writes work (moved %.1f studs)", moved),
                        "Head Ride", 5)
                else
                    notify("Position write did nothing - switch Move by to Velocity",
                        "Head Ride", 6)
                end
            end)
        end})
    tab:Button({Name = "Reset", Callback = function()
        controls.ride_on:Set(false)
        stopRideVelocity()
        lockedTarget, currentTarget = nil, nil
        hideDrawings()
    end})

    return function()
        stopRideVelocity()
        for _, connection in ipairs(connections) do
            pcall(function() connection:Disconnect() end)
        end
        hideDrawings()
        for _, drawing in pairs({circle, label, line}) do
            removeOwnedDrawing(drawing)
        end
    end
end
destroyHeadRide = mountHeadRide()

local function mountPlayerESP()
    local RunService=game:GetService("RunService")
    local espTab=window:Tab("ESP")
    espTab:Section("Display")
    local modeOn=espTab:Toggle({Name="Mode bars",Default=true,Flag="player_mode_esp"})
    local movesOn=espTab:Toggle({Name="Move cards",Default=true,Flag="player_move_esp"})
    local sidebarOn=espTab:Toggle({Name="Screen sidebar",Default=modeOn.Value,Flag="mode_screen_sidebar"})
    espTab:Section("Players")
    local selfOn=espTab:Toggle({Name="Show yourself",Default=false,Flag="player_esp_show_self"})
    local teamFilter=espTab:Toggle({Name="Hide teammates",Default=false,Flag="player_esp_hide_team"})
    local spectatingOn=espTab:Toggle({Name="ESP while spectating",Default=true,Flag="player_esp_while_spectating"})
    -- Records every cooldown read for 90 s to aba-cooldown-debug.txt so a
    -- wrong countdown can be replayed from real match data.
    espTab:Button({Name="Record cooldown debug log (90 s)",Callback=function()
        local stamp=tick and tick() or os.clock()
        _G.ABACooldownDebug=stamp
        -- write the file right away, with the settings the log depends on
        local header=string.format("debug log started %.3f | Mode bars=%s Move cards=%s Show yourself=%s",
            stamp,tostring(modeOn.Value),tostring(movesOn.Value),tostring(selfOn.Value))
        _G.ABACooldownDebugState={flag=stamp,started=stamp,nextWrite=stamp+2,
            lines={header,"time\tplayer\tmove\traw\tsource\tactive\tstep\tshown_left\tlearned"}}
        local ok=pcall(writefile,"aba-cooldown-debug.txt",header)
        local text=ok and "Recording for 90 s: use moves and fight." or "Could not write aba-cooldown-debug.txt"
        if not movesOn.Value then text=text.." Turn on Move cards first!" end
        pcall(function() window:Notify({Title="Cooldown debug",Content=text}) end)
    end})
    espTab:Section("Value")
    local moveSize=espTab:Slider({Name="Move size (%)",Min=25,Max=200,Default=100,Increment=5,Flag="player_move_esp_size"})
    local range=espTab:Slider({Name="Maximum distance",Min=100,Max=3000,Default=1000,Increment=50,Flag="player_esp_range"})
    local expanded=false
    local refreshOptions
    local moreOptions=espTab:Button({Name="More options",Callback=function()
        expanded=not expanded
        if refreshOptions then refreshOptions() end
    end})
    local spectatingSection=espTab:Section("Spectating")
    local teamReference=espTab:Dropdown({Name="Team reference",Options={"Auto"},Default="Auto",Flag="player_esp_team_reference"})
    local teamStatus=espTab:Paragraph({Name="Team filter",Content="Uses your team while playing and the watched player's team while spectating."})
    local sidebarSection=espTab:Section("Sidebar shortcuts")
    local records={}
    local sidebarRecords={}
    local sidebarPage=1
    local nextSidebarPage=espTab:Keybind({Name="Next page",Default="F6",Mode="Press",Flag="sidebar_next_page",Callback=function()
        if robloxFocused() and not robloxTextFocused() then sidebarPage=sidebarPage+1 end
    end})
    local previousSidebarPage=espTab:Keybind({Name="Previous page",Default="F7",Mode="Press",Flag="sidebar_previous_page",Callback=function()
        if robloxFocused() and not robloxTextFocused() then sidebarPage=math.max(1,sidebarPage-1) end
    end})
    refreshOptions=function()
        moreOptions.Name=expanded and "Fewer options" or "More options"
        sidebarOn:SetVisible(modeOn.Value)
        moveSize:SetVisible(movesOn.Value)
        spectatingSection:SetVisible(expanded)
        local showTeamReference=expanded and spectatingOn.Value and teamFilter.Value
        teamReference:SetVisible(showTeamReference)
        teamStatus:SetVisible(showTeamReference)
        local showSidebar=expanded and sidebarOn.Value and modeOn.Value
        sidebarSection:SetVisible(showSidebar)
        nextSidebarPage:SetVisible(showSidebar)
        previousSidebarPage:SetVisible(showSidebar)
    end
    modeOn.Callback=function(on)
        if on then sidebarOn:Set(true) end
        refreshOptions()
    end
    movesOn.Callback=refreshOptions
    sidebarOn.Callback=refreshOptions
    teamFilter.Callback=refreshOptions
    spectatingOn.Callback=refreshOptions
    refreshOptions()
    local sidebarFooter={drawings={},used={}}
    local drawingValues={}
    local stopped=false
    local capture
    local heartbeat
    local green=Color3.fromRGB(90,245,125)
    local modeRed=Color3.fromRGB(235,65,65)
    local secondPurple=Color3.fromRGB(170,85,255)
    local red=Color3.fromRGB(255,110,110)
    local gray=Color3.fromRGB(185,185,195)
    local white=Color3.fromRGB(245,245,250)
    local function number(value)
        return type(value)=="number" and value==value and value>-math.huge and value<math.huge
    end
    local function playerKey(player)
        if not player then return "none" end
        return tostring(player.Name)
    end
    local function characterKey(character)
        if not character then return nil end
        local ok,address=pcall(function() return character.Address end)
        if ok and number(address) and address>0 then return address end
        return character
    end
    local function child(parent,name)
        if not parent then return nil end
        local ok,result=pcall(function() return parent:FindFirstChild(name) end)
        if ok then return result end
    end
    _G.ABAComponentKinds={}
    local function componentCooldown(move,attributeName,readString)
        if not compatibleMemoryLayout() then return nil end
        -- version-2c6fd5e09aaf4cfa: Instance.ComponentMap (+0x38) is a
        -- vector of {component pointer, type id} entries, each 0x10 bytes.
        -- Component 9 owns either one attribute (+0x08) or a counted attribute
        -- array (count +0x08, capacity +0x0C, data +0x18). Both layouts verified live.
        if type(memory_read)~="function" then return nil end
        attributeName=attributeName or "COOLDOWN"
        local ok,result=pcall(function()
            local address=move.Address
            if not number(address) or address<4096 then return nil end
            local map=memory_read("uintptr_t",address+0x38)
            if not number(map) or map<4096 then return nil end
            local first,last=memory_read("uintptr_t",map),memory_read("uintptr_t",map+8)
            if not number(first) or not number(last) or first<4096 or last<first
                or (last-first)%16~=0 or last-first>16*64 then return nil end
            -- The kind numbers aren't fixed: tags went 12 -> 13 in early
            -- December, and on 8 Dec attributes weren't kind 9 any more on the
            -- same Roblox build (version-a6be0dc9d0dd480e), so they can change
            -- between sessions. So find the attribute block by what it holds:
            -- any component that parses as an attribute block AND contains
            -- this exact attribute name. The kind that matched is remembered.
            local function readComponent(entry)
                local component=memory_read("uintptr_t",entry)
                if not number(component) or component<4096 then return nil,false end
                local layout=memory_read("int",component)
                local count,data=1,memory_read("uintptr_t",component+8)
                if layout==1 then
                    count=memory_read("int",component+8)
                    local capacity=memory_read("int",component+12)
                    if not number(count) or not number(capacity) or count<0 or count>128 or capacity<count or capacity>512 then return nil,false end
                    data=memory_read("uintptr_t",component+0x18)
                elseif layout~=0 then return nil,false end
                if not number(data) or data<4096 then return nil,false end
                for index=0,count-1 do
                    local attribute=data+index*0x58
                    local key=memory_read("uintptr_t",attribute)
                    if not number(key) or key<4096 then return nil,false end
                    local length=memory_read("int",key+0x10)
                    if length==#attributeName then
                        local capacity=memory_read("int",key+0x18)
                        if number(capacity) and capacity>=8 and capacity<=256 then
                            local text=key
                            if capacity>=16 then text=memory_read("uintptr_t",key) end
                            if number(text) and text>=4096 and memory_read("string",text)==attributeName then
                                if readString then
                                    local address=attribute+0x18
                                    local size=memory_read("int",address+0x10)
                                    local cap=memory_read("int",address+0x18)
                                    if not number(size) or not number(cap) or size<1 or size>100 or cap<size or cap>256 then return nil,true end
                                    local dataAddress=cap>=16 and memory_read("uintptr_t",address) or address
                                    if not number(dataAddress) or dataAddress<4096 then return nil,true end
                                    local text=memory_read("string",dataAddress)
                                    if type(text)=="string" and #text==size then return text,true end
                                    return nil,true
                                end
                                local value=memory_read("double",attribute+0x18)
                                if number(value) and value>=0 and value<=20 then return value,true end
                                return nil,true
                            end
                        end
                    end
                end
                return nil,false
            end
            local kinds=_G.ABAComponentKinds
            for entry=first,last-1,16 do
                local rawKind=memory_read("int",entry+8)
                local kind=number(rawKind) and rawKind%65536 or -1
                if kind==kinds.attr or (kinds.attr==nil and kind>=0 and kind<64) then
                    local value,matched=readComponent(entry)
                    if matched then
                        if kinds.attr~=kind then kinds.attr=kind end
                        return value
                    end
                end
            end
            return nil
        end)
        if ok then return result end
        return nil
    end
    local function attribute(parent,name)
        if not parent then return nil end
        local ok,value=pcall(function() return parent:GetAttribute(name) end)
        if ok and value~=nil then return value end
        local success,attributes=pcall(function() return parent:GetAttributes() end)
        if success and type(attributes)=="table" and attributes[name]~=nil then return attributes[name] end
    end
    -- Live check used by compatibleMemoryLayout() on Roblox builds other than
    -- the one the raw readers were written for: read your character's name
    -- attribute through the raw reader and see if it's correct.
    layoutProbe=function()
        -- Any one value that reads the same from memory and through the
        -- normal attribute API proves the layout. Only a real disagreement
        -- (with nothing agreeing) turns the memory readers off - that used
        -- to rest on a single name comparison, and when it failed every
        -- memory reader (fast cooldowns, guardbreak tags) stayed off.
        local me=players.LocalPlayer
        local character=me and me.Character
        local mismatches,cleanName={},nil
        for _,holder in ipairs({character,me}) do
            if holder then
                for _,key in ipairs({"SpawnChar","LastLoadedChar"}) do
                    local raw=componentCooldown(holder,key,true)
                    if type(raw)=="string" then
                        local expected=attribute(holder,key)
                        if type(expected)=="string" and expected~="" then
                            if raw==expected then _G.ABALayoutProbeInfo="ok ("..key..")";return true end
                            mismatches[#mismatches+1]=key.." memory '"..raw:sub(1,30).."' vs '"..expected:sub(1,30).."'"
                        elseif #raw>=2 and #raw<=60 and not raw:find("[%c\128-\255]") then
                            cleanName=raw
                        end
                    end
                end
            end
        end
        -- Moves' COOLDOWN, on every player. Finding that exact attribute name
        -- in memory with a 0-20 value already proves the layout. (Checked
        -- live: on some accounts the character's first attribute in memory
        -- is SpawnTime, not SpawnChar, and GetAttribute("COOLDOWN") returns
        -- nothing in Matcha, so the name/value comparisons had nothing to
        -- compare and memory reading stayed off.)
        local found
        for _,plr in ipairs(players:GetPlayers()) do
            local pack=plr:FindFirstChild("Backpack")
            local ok,moves=pcall(function() return pack and pack:GetChildren() or {} end)
            for _,move in ipairs(ok and moves or {}) do
                local fromMemory=componentCooldown(move)
                if number(fromMemory) then
                    local fromApi=attribute(move,"COOLDOWN")
                    if number(fromApi) and math.abs(fromMemory-fromApi)>=.001 then
                        mismatches[#mismatches+1]="COOLDOWN memory "..fromMemory.." vs "..fromApi
                    elseif fromMemory>=0 and fromMemory<=20 then
                        found=true
                    end
                end
            end
        end
        if found and #mismatches==0 then _G.ABALayoutProbeInfo="ok (move COOLDOWN found in memory)";return true end
        if #mismatches>0 then
            _G.ABALayoutProbeInfo="MISMATCH: "..table.concat(mismatches,"; ")
            return false
        end
        if cleanName then _G.ABALayoutProbeInfo="ok (clean name, unconfirmed)";return true end
        local seen={}
        pcall(function()
            local pack=me and me:FindFirstChild("Backpack")
            local move=pack and pack:GetChildren()[1]
            local map=move and memory_read("uintptr_t",move.Address+0x38)
            local first,last=memory_read("uintptr_t",map),memory_read("uintptr_t",map+8)
            for entry=first,math.min(last-1,first+16*15),16 do
                seen[#seen+1]=tostring(memory_read("int",entry+8)%65536)
            end
        end)
        _G.ABALayoutProbeInfo="waiting (nothing to compare yet; move kinds "..(#seen>0 and table.concat(seen,",") or "?")..")"
        return nil
    end
    local function numeric(parent,name)
        local value=attribute(parent,name)
        if number(value) then return value end
        local obj=child(parent,name)
        if not obj then return nil end
        local ok,result=pcall(function() return obj.Value end)
        if ok and number(result) then return result end
    end
    local function constrainedCharge(charge)
        if not compatibleMemoryLayout() then return nil end
        -- Verified constrained-value layout for Roblox version-2c6fd5e09aaf4cfa:
        -- MaxValue +0xA0, MinValue +0xA8, Value +0xB0.
        -- DoubleConstrainedValue uses Float64; IntConstrainedValue uses integers.
        -- Matcha's generic Value offset (+0xA0) can return the maximum as Value.
        -- Read exactly these fields, never write memory or assume a charge cap.
        if type(memory_read)~="function" then return nil end
        local ok,current,minimum,maximum=pcall(function()
            local class=charge.ClassName
            if class~="DoubleConstrainedValue" and class~="IntConstrainedValue" then return nil end
            local address=charge.Address
            if not number(address) or address<=0 then return nil end
            local kind=class=="IntConstrainedValue" and "int" or "double"
            if kind=="int" then
                -- These nonnegative meter values must fit the bounded low word.
                for _,offset in ipairs({0xA4,0xAC,0xB4}) do
                    if memory_read("int",address+offset)~=0 then return nil end
                end
            end
            return memory_read(kind,address+0xB0),memory_read(kind,address+0xA8),memory_read(kind,address+0xA0)
        end)
        if ok and number(current) and number(minimum) and number(maximum)
            and minimum>=0 and maximum>minimum and maximum<=1000000
            and current>=-1000000 and current<=1000000 then
            -- A drain/update can briefly cross a bound. Preserve the known cap
            -- and clamp the actual reading rather than losing the entire meter.
            return math.max(0,math.min(1,(current-minimum)/(maximum-minimum))),current,minimum,maximum
        end
        return nil
    end
    -- Read replicated value instances directly. This path does not depend on
    -- Matcha returning the right wrapper class, Value, or FindFirstChild result.
    local rawMeterSources={}
    local function rawMeterMode(player,character,secondary)
        if not compatibleMemoryLayout() then return nil end
        if type(memory_read)~="function" then return nil end
        local ok,ratio,source=pcall(function()
            local function pointer(value)
                return number(value) and value>=4096 and value<140737488355328
            end
            local function stringAt(address)
                if not pointer(address) then return nil end
                local length=memory_read("uintptr_t",address+0x10)
                local capacity=memory_read("uintptr_t",address+0x18)
                if not number(length) or not number(capacity) or length<1 or length>128
                    or capacity<length or capacity>4096 then return nil end
                local data=capacity>=16 and memory_read("uintptr_t",address) or address
                if not pointer(data) then return nil end
                local value=memory_read("string",data)
                if type(value)=="string" and #value==length then return value end
            end
            local function nameOf(address)
                return stringAt(memory_read("uintptr_t",address+0x68))
            end
            local function classOf(address)
                local descriptor=memory_read("uintptr_t",address+0x18)
                if pointer(descriptor) then return stringAt(memory_read("uintptr_t",descriptor+8)) end
            end
            local function children(address)
                local out={}
                if not pointer(address) then return out end
                local vector=memory_read("uintptr_t",address+0x70)
                if not pointer(vector) then return out end
                local first=memory_read("uintptr_t",vector)
                local last=memory_read("uintptr_t",vector+8)
                if not pointer(first) or not number(last) or last<first
                    or last-first>16*512 or (last-first)%16~=0 then return out end
                for entry=first,last-1,16 do
                    local object=memory_read("uintptr_t",entry)
                    if pointer(object) then
                        local name=nameOf(object)
                        if name then out[name]=object end
                    end
                end
                return out
            end
            local function scalar(address)
                if not pointer(address) then return nil end
                local class=classOf(address)
                if class=="NumberValue" then return memory_read("double",address+0xA0) end
                if class=="IntValue" then
                    local low=memory_read("int",address+0xA0)
                    local high=memory_read("int",address+0xA4)
                    if high==0 then return low<0 and low+4294967296 or low end
                end
            end
            local playerAddress=player.Address
            local characterAddress=character and character.Address
            local identity=tostring(playerAddress)
            local cache=rawMeterSources[identity]
            if not cache or cache.character~=characterAddress then
                cache={character=characterAddress};rawMeterSources[identity]=cache
            end
            local cacheKey=secondary and "secondary" or "primary"
            local cached=cache[cacheKey]
            if cached and pointer(cached.address) and pointer(cached.parent)
                and memory_read("uintptr_t",cached.address+0x60)==cached.parent
                and nameOf(cached.address)==cached.name and classOf(cached.address)==cached.class then
                local kind=cached.class=="IntConstrainedValue" and "int" or "double"
                local maximum=memory_read(kind,cached.address+0xA0)
                local minimum=memory_read(kind,cached.address+0xA8)
                local current=memory_read(kind,cached.address+0xB0)
                if number(current) and number(minimum) and number(maximum)
                    and maximum>minimum and math.abs(minimum)<=1000000 and maximum<=1000000
                    and math.abs(current)<=1000000 then
                    return math.max(0,math.min(1,(current-minimum)/(maximum-minimum))),cached.name
                end
            end
            cache[cacheKey]=nil
            local containers={}
            local function add(address)
                if pointer(address) then containers[#containers+1]=children(address) end
            end
            add(playerAddress);add(characterAddress)
            local playerChildren=containers[1] or {}
            local characterChildren=pointer(characterAddress) and children(characterAddress) or {}
            add(playerChildren.Stats);add(playerChildren.PlayerData)
            add(playerChildren.ReplicatedStats);add(characterChildren.Stats)
            local names=secondary and {"GatesBar","BloodBar","RoomBar","KaidoBar","AstaBar","TimeStopBar","RagnaBar","SungJinWooBar","IndraArrowBar","SecondBar","Charge2","SecondCharge","SecondaryCharge","SecondModeCharge","SecondModeBar","SecondaryBar","ModeBar2","Mode2","SecondMode","Awakening2","Ultimate2"}
                or {"Charge","ModeCharge","AwakeningCharge","UltimateCharge"}
            local function read(address,siblings,name)
                local class=classOf(address)
                local current,minimum,maximum
                if class=="DoubleConstrainedValue" or class=="IntConstrainedValue" then
                    local kind=class=="IntConstrainedValue" and "int" or "double"
                    maximum=memory_read(kind,address+0xA0)
                    minimum=memory_read(kind,address+0xA8)
                    current=memory_read(kind,address+0xB0)
                    cache[cacheKey]={address=address,parent=memory_read("uintptr_t",address+0x60),name=name,class=class}
                elseif class=="NumberValue" or class=="IntValue" then
                    current=scalar(address)
                    local fields=children(address)
                    minimum=scalar(fields.MinValue) or scalar(fields.Min) or 0
                    maximum=scalar(fields.MaxValue) or scalar(fields.Max) or scalar(fields.Capacity)
                        or scalar(siblings["Max"..name]) or scalar(siblings[name.."Max"])
                        or scalar(siblings[secondary and "MaxCharge2" or "MaxCharge"])
                end
                if number(current) and number(minimum) and number(maximum)
                    and maximum>minimum and math.abs(minimum)<=1000000 and maximum<=1000000
                    and math.abs(current)<=1000000 then
                    return math.max(0,math.min(1,(current-minimum)/(maximum-minimum)))
                end
            end
            -- Zenitsu's second meter isn't one of the known names: for him
            -- only, take any constrained (min/max) meter that isn't his main
            -- mode charge, health or block.
            local zenitsu=false
            if secondary then
                for _,who in ipairs({attribute(character,"LastLoadedChar"),attribute(player,"LastLoadedChar"),
                    componentCooldown(player,"LastLoadedChar",true)}) do
                    if type(who)=="string" and who:lower():gsub("[^%w]",""):match("^zenitsu") then zenitsu=true;break end
                end
            end
            local notSecond={Charge=true,ModeCharge=true,AwakeningCharge=true,UltimateCharge=true,
                BlockBar=true,HealthBar=true,Health=true,MaxCharge=true}
            for _,siblings in ipairs(containers) do
                local checked={}
                for _,name in ipairs(names) do
                    local address=siblings[name]
                    if address then
                        checked[name]=true
                        local value=read(address,siblings,name)
                        if value~=nil then return value,name end
                    end
                end
                if secondary then
                    for name,address in pairs(siblings) do
                        local low=name:lower()
                        local secondaryName=low:find("second",1,true) or low:match("2$")
                        local meterName=low:find("bar",1,true) or low:find("charge",1,true)
                            or low:find("mode",1,true) or low:find("awak",1,true)
                        -- Character-specific resource bars are constrained meters;
                        -- discover them without requiring another roster whitelist.
                        local resource=low:match("bar$") and name~="BlockBar" and name~="HealthBar"
                        local zenitsuMeter=false
                        if zenitsu and not checked[name] and not notSecond[name] then
                            local class=classOf(address)
                            zenitsuMeter=class=="DoubleConstrainedValue" or class=="IntConstrainedValue"
                        end
                        if not checked[name] and ((secondaryName and meterName) or resource or zenitsuMeter) then
                            local value=read(address,siblings,name)
                            if value~=nil then return value,name end
                        end
                    end
                end
            end
        end)
        if ok and number(ratio) then return ratio,source end
        return nil
    end
    local function readMode(player,character,secondary)
        local direct,source=rawMeterMode(player,character,secondary)
        if direct~=nil then return direct,source end
        -- ABA stores awakening charge on the Player as a constrained value.
        -- Read its actual maximum; do not assume that 100 or 1 means full.
        local names=secondary and {"GatesBar","BloodBar","RoomBar","KaidoBar","AstaBar","TimeStopBar","RagnaBar","SungJinWooBar","IndraArrowBar","SecondBar","Charge2","SecondCharge","SecondaryCharge","SecondModeCharge","SecondModeBar","SecondaryBar","ModeBar2","Mode2","SecondMode","Awakening2","Ultimate2"} or {"Charge"}
        local sources={player,character,child(player,"Stats"),child(player,"PlayerData"),child(character,"Stats")}
        for i=1,5 do
            local candidates={}
            for _,name in ipairs(names) do
                local meter=child(sources[i],name)
                if meter then candidates[#candidates+1]=meter end
            end
            if secondary and sources[i] then
                -- Discover shared secondary meters without a character whitelist.
                -- Require both a secondary name and a meter name to avoid health,
                -- souls, kill counters, and other unrelated constrained values.
                local ok,children=pcall(function() return sources[i]:GetChildren() end)
                if ok and type(children)=="table" and #children<=256 then
                    for _,meter in ipairs(children) do
                        local low=tostring(meter.Name):lower()
                        local second=low:find("second",1,true) or low:match("2$")
                        local bar=low:find("bar",1,true) or low:find("charge",1,true)
                            or low:find("mode",1,true) or low:find("awak",1,true) or low:find("ultimate",1,true)
                        if second and bar then
                            local found=false
                            for _,candidate in ipairs(candidates) do
                                if characterKey(candidate)==characterKey(meter) then found=true;break end
                            end
                            if not found then candidates[#candidates+1]=meter end
                        end
                    end
                end
            end
            for _,charge in ipairs(candidates) do
                if charge then
                    local ratio=constrainedCharge(charge)
                    if ratio~=nil then return ratio,tostring(charge.Name) end
                    local ok,current,maximum=pcall(function() return charge.Value,charge.MaxValue end)
                    local minOk,minimum=pcall(function() return charge.MinValue end)
                    if not minOk then minimum=nil end
                    if not ok or not number(maximum) then
                        local valueOk,value=pcall(function() return charge.Value end)
                        current=valueOk and value or nil
                        maximum=numeric(charge,"MaxValue") or numeric(charge,"Max")
                            or numeric(sources[i],secondary and "MaxCharge2" or "MaxCharge")
                    end
                    minimum=number(minimum) and minimum or 0
                    if number(current) and number(maximum) and maximum>minimum and current>=minimum and current<=maximum then
                        return (current-minimum)/(maximum-minimum),tostring(charge.Name)
                    end
                end
            end
        end
        local containers={}
        local function add(obj) if obj then containers[#containers+1]=obj end end
        add(character);add(player);add(child(player,"Stats"));add(child(player,"PlayerData"))
        add(child(character,"Stats"))
        for _,obj in ipairs(containers) do
            for _,key in ipairs(secondary and {"Mode2Percent","SecondModePercent","SecondModePercentage","Awakening2Percent"} or {"ModePercent","ModePercentage","AwakeningPercent"}) do
                local value=numeric(obj,key)
                if number(value) and value>=0 and value<=100 then return value/100,key end
            end
            for _,key in ipairs(secondary and {"Mode2Ratio","SecondModeRatio","Awakening2Ratio"} or {"ModeRatio","AwakeningRatio"}) do
                local value=numeric(obj,key)
                if number(value) and value>=0 and value<=1 then return value,key end
            end
            for _,pair in ipairs(secondary and {{"Mode2","MaxMode2"},{"SecondMode","MaxSecondMode"},{"SecondModeCharge","MaxSecondModeCharge"},{"Awakening2","MaxAwakening2"}} or {{"Mode","MaxMode"},{"Mode","ModeMax"},{"ModeCharge","MaxModeCharge"},{"Awakening","MaxAwakening"}}) do
                local value,maximum=numeric(obj,pair[1]),numeric(obj,pair[2])
                local meter=child(obj,pair[1])
                if not number(maximum) and meter then maximum=attribute(meter,"MaxValue") or attribute(meter,"Max") end
                if number(value) and number(maximum) and maximum>0 and value>=0 and value<=maximum then
                    return value/maximum,pair[1]
                end
            end
        end
        if secondary then
            -- GT Goku's extra awakening uses replicated damage, not Charge2.
            -- Verified against Ultimate2.Bar: normal stage /300; FullPower /225.
            local damage=child(character,"DamageDone")
            if damage then
                -- Some characters (including Jogo) expose a constrained damage
                -- meter with its own actual limits, unlike GT Goku's NumberValue.
                local ratio=constrainedCharge(damage)
                if ratio~=nil then return ratio,"DamageDone" end
                local ok,value=pcall(function() return damage.Value end)
                if ok and number(value) and value>=0 then
                    local maximum=numeric(damage,"MaxValue") or numeric(damage,"Max")
                        or numeric(character,"MaxDamageDone")
                    local name=componentCooldown(player,"LastLoadedChar",true)
                        or attribute(player,"LastLoadedChar") or attribute(character,"SpawnChar")
                        or attribute(character,"LastLoadedChar")
                    if not number(maximum) and name=="Goku [GT]" then
                        local sidebar=componentCooldown(damage,"Sidebar",true) or attribute(damage,"Sidebar")
                        maximum=sidebar=="FullPower" and 225 or 300
                    end
                    if number(maximum) and maximum>0 then return math.min(1,value/maximum),"DamageDone" end
                end
            end
        end
        return nil
    end
    local function hudCooldown(player,slot,name)
        if not slot then return nil end
        -- Only inspect THIS player's GUI. Never substitute the local player's HUD
        -- for another player's hidden data.
        local rows=child(child(child(player,"PlayerGui"),"HUD"),"Moves")
        local row=child(rows,tostring(slot))
        local cd=child(row,"CD")
        if not cd then return nil end
        local display=child(row,"TextLabel")
        local ok,title=pcall(function() return display and display.Text end)
        if ok and type(title)=="string" and title~="" and title~=name then return nil end
        local function progress(scale)
            if number(scale) and scale>=-1.001 and scale<=.001 then
                return math.max(0,math.min(20,(1+scale)*20))
            end
        end
        local ok,scale=pcall(function() return cd.Size.Y.Scale end)
        if ok then local value=progress(scale);if value~=nil then return value end end
        if guiSizeOffset and type(memory_read)=="function" then
            local success,value=pcall(function() return memory_read("float",cd.Address+guiSizeOffset+8) end)
            if success then local result=progress(value);if result~=nil then return result end end
        end
        local success,height,rowHeight=pcall(function() return cd.AbsoluteSize.Y,row.AbsoluteSize.Y end)
        if success and number(height) and number(rowHeight) and rowHeight>0 then
            local fraction=math.abs(height)/rowHeight
            if fraction>=0 and fraction<=1.001 then return math.max(0,math.min(20,(1-fraction)*20)) end
        end
        return nil
    end
    local function readCooldown(move)
        local direct=componentCooldown(move)
        if direct~=nil then return direct,"component attribute" end
        local ok,value=pcall(function() return move:GetAttribute("COOLDOWN") end)
        if ok and number(value) then return value,"attribute" end
        local obj=child(move,"COOLDOWN")
        if obj then
            local readable,current=pcall(function() return obj.Value end)
            if readable and number(current) then return current,"value" end
        end
        -- Match ABA's own client: (GetAttribute("COOLDOWN") or 20).
        -- Reports confirm that the same move gains this attribute while recharging
        -- and can lose it again. Successful nil reads are READY for every player.
        -- GetAttributes can return a value dictionary or a names-only array.
        -- Names-only entries cannot recover a failed numeric read.
        local readable,attributes=pcall(function() return move:GetAttributes() end)
        if readable and type(attributes)=="table" and number(attributes.COOLDOWN) then
            return attributes.COOLDOWN,"attribute fallback"
        end
        if ok and value==nil then return 20,"ready default" end
        return nil,"read failed"
    end
    -- Exact cooldown lengths per character+move, learned by watching a full
    -- cooldown from use to ready. With the length known, the end time follows
    -- directly from any single reading: end = t + (20-progress)/20 * length.
    -- Saved to the Matcha workspace so they carry over between sessions.
    local DURATION_FILE="aba-cooldown-durations.txt"
    local learnedDurations={}
    local durationsDirty,nextDurationSave=false,0
    pcall(function()
        if type(readfile)~="function" then return end
        if type(isfile)=="function" and not isfile(DURATION_FILE) then return end
        local text=readfile(DURATION_FILE)
        for key,value in tostring(text):gmatch("([^\t\n]+)\t([%d%.]+)") do
            local seconds=tonumber(value)
            if seconds and seconds>.2 and seconds<600 then learnedDurations[key]=seconds end
        end
    end)
    -- Built-in lengths learned in matches so far (character|move), so they
    -- are never lost and every copy of the script starts with them. The
    -- game client has no cooldown table (the server owns them): every other
    -- character's moves are learned by watching anyone in the server use
    -- them, and saved to the file above. Learned values win over these.
    for key,seconds in pairs({
        ["Future Trunks|After Image"]=5.3693,
        ["Future Trunks|Blazing Rush"]=10.5270,
        ["Future Trunks|Burning Attack"]=10.6673,
        ["Future Trunks|Buster Cannon"]=20.6044,
        ["Future Trunks|Rapid Sword Stream"]=20.3689,
        ["Gin|Rapid Thrusts"]=15.5682,
        ["Gin|Shoot to Kill"]=15.5656,
        ["Gin|Sweep"]=15.5065,
        ["Hatsune Miku|Virtual Idol!"]=13.2688,
        ["Inosuke Hashibira|Boar Rush"]=13.9820,
        ["Inosuke Hashibira|Slice N' Dice"]=15.2820,
        ["Inosuke Hashibira|Sudden-Throwing Pierce"]=12.6890,
        ["Inosuke Hashibira|Whirling Fang"]=17.9609,
        ["Ishtar|Gem Shot"]=8.5150,
        ["Ishtar|Maana Blast"]=22.0846,
        ["Ishtar|Starlight Shot"]=15.8418,
        ["Itachi|Amaterasu"]=18.0879,
        ["Itachi|Demonic Illusion"]=20.4775,
        ["Itachi|Fireball Jutsu"]=20.7749,
        ["Luffy [Emporer]|Hydra"]=15.3609,
        ["Luffy [Emporer]|Jumprope"]=15.2324,
        ["Luffy [Emporer]|Rubberize"]=10.2391,
        ["Luffy [Emporer]|Toon Force"]=10.2418,
        ["Nanami|7:3 Combo"]=14.5803,
        ["Nanami|Bisecting Slash"]=17.6202,
        ["Nanami|Ratio Technique"]=12.6334,
        ["Nanami|Retirement Kick"]=10.6093,
        ["Tengen Uzui|Assistance"]=10.6457,
        ["Tengen Uzui|Constant Resounding Slashes"]=24.5752,
        ["Tengen Uzui|Esoteric Combo"]=15.6790,
        ["Tengen Uzui|Explosive Beads"]=16.5652,
        ["Tengen Uzui|Perfect Tempo"]=15.5020,
        ["Tengen Uzui|Smoke Bomb"]=24.6071,
        ["Tengen Uzui|String Performance: Rhythm"]=35.5567,
        ["Tengen Uzui|Tempo"]=15.6523,
        ["Toji|Jump"]=13.5550,
        ["Toji|Knife"]=12.5556,
        ["Toji|Slasher"]=16.5342,
        ["Toji|Throw"]=8.6146,
        ["Toji|Worm"]=10.5071,
        ["Vegeta [Android Saga]|Amazing Impact"]=15.2828,
        ["Vegeta [Android Saga]|Big Bang"]=18.9871,
        ["Vegeta [Android Saga]|Final Flash"]=35.4778,
        ["Vegeta [Android Saga]|Punch Barrage"]=10.3745,
        ["Yuji Itadori|Black Flash"]=7.6197,
        ["Yuji Itadori|Divergent Fists"]=4.2260,
        ["Yuji Itadori|Skull Smash"]=5.4296,
        ["Zoro [Pre-Timeskip]|Onigiri"]=21.1627,
        ["Zoro [Pre-Timeskip]|Saikuru"]=20.7392,
        ["Zoro [Pre-Timeskip]|Shishi Sonson"]=20.5710,
        ["Zoro [Pre-Timeskip]|Toru"]=25.8267,
    }) do
        if learnedDurations[key]==nil then learnedDurations[key]=seconds end
    end
    local function saveDurations(now)
        if not durationsDirty or now<nextDurationSave or type(writefile)~="function" then return end
        durationsDirty=false;nextDurationSave=now+5
        local lines={}
        for key,value in pairs(learnedDurations) do lines[#lines+1]=key.."\t"..string.format("%.4f",value) end
        table.sort(lines)
        pcall(writefile,DURATION_FILE,table.concat(lines,"\n"))
    end
    local function characterNameOf(player,character)
        return componentCooldown(character,"SpawnChar",true) or attribute(character,"SpawnChar")
            or componentCooldown(character,"LastLoadedChar",true) or attribute(character,"LastLoadedChar")
            or componentCooldown(player,"LastLoadedChar",true) or attribute(player,"LastLoadedChar")
    end
    local function trackCooldown(history,key,cd,source,now,durationKey)
        local state=history[key]
        if not state then state={sources={},cycle=0,revision=0};history[key]=state end
        -- when this move was last read (any value): a step seen now happened
        -- somewhere between that read and this one
        local previousRead=state.seen
        local ranks={HUD=1,["attribute fallback"]=2,value=3,attribute=3,["component attribute"]=4}
        local live=ranks[source]~=nil
        local function beginCycle()
            state.sources={};state.active=true;state.rate=nil;state.endsAt=nil
            state.pendingReset=nil;state.correction=nil;state.readySince=nil
            state.last=nil;state.seen=nil;state.fitAt=now
            state.cycle=state.cycle+1;state.revision=state.revision+1
            state.displaySeconds=nil
        end
        local function prediction()
            if state.active and state.rate and state.last and state.seen
                and now-state.seen<=.5 and state.endsAt and state.endsAt>now then
                return math.min(19.999,state.last+math.max(0,now-state.seen)*state.rate),"estimated"
            end
            return nil,"unavailable"
        end
        local function learnDuration()
            -- Only from a cycle whose start we actually saw (progress < 4/20),
            -- using the most direct source, so a half-seen cycle can't teach
            -- a wrong length.
            if not state.active or not durationKey then return end
            local readyAt=state.readySince or now
            local best,bestRank
            for name,entry in pairs(state.sources) do
                local rank=ranks[name]
                if entry.first and rank and (not bestRank or rank>bestRank) then best,bestRank=entry,rank end
            end
            if not best or best.first.cd>4 then return end
            -- Off: lengths are now learned by stepCountdown from the fast
            -- cooldown reader (0.03 s reads). This one, fed by ~0.6 s reads,
            -- kept learning wrong lengths (Bisecting Slash 17.4 s -> 8.9 s).
            if true then return end
            local duration=(readyAt-best.first.time)*20/(20-best.first.cd)
            -- whole-step meters: the step length from the first and last
            -- steps' windows is far more exact than one read-late timestamp
            local steps=best.steps
            if steps and #steps>=2 then
                -- Only an ordinary cooldown teaches a length: every step seen
                -- one at a time (+1 each). The game sometimes refills a
                -- cooldown in a fraction of a second (seen live: 1->20 in
                -- 0.33 s); reads then skip values, and learning from that
                -- once turned 17.4 s into 0.42 s.
                if #steps<5 then return end
                for i=2,#steps do
                    if steps[i].v-steps[i-1].v~=1 then return end
                end
                local first,last=steps[1],steps[#steps]
                local span=(last.lo+last.hi)/2-(first.lo+first.hi)/2
                if span<=0 then return end
                duration=span/(last.v-first.v)*20
            end
            if duration<1 or duration>300 then return end
            local old=learnedDurations[durationKey]
            -- small differences are read jitter: average. A big change (mode,
            -- cooldown reduction) must show up in two cycles in a row before
            -- it replaces the known length. (Pending values live in _G: the
            -- script's main scope is at Luau's 200-local limit.)
            local pendingDurations=_G.ABAPendingDurations or {}
            _G.ABAPendingDurations=pendingDurations
            if old and math.abs(duration-old)/old<.04 then
                duration=old*.5+duration*.5;pendingDurations[durationKey]=nil
            elseif old then
                local pending=pendingDurations[durationKey]
                if not pending or math.abs(duration-pending)/pending>=.04 then
                    pendingDurations[durationKey]=duration;return
                end
                duration=(duration+pending)/2;pendingDurations[durationKey]=nil
            end
            learnedDurations[durationKey]=duration;durationsDirty=true
        end
        local function markReady()
            learnDuration()
            state.active=false;state.last=20;state.seen=now;state.endsAt=nil;state.rate=nil
            state.readySince=nil;state.pendingReset=nil;state.displaySeconds=nil
            return 20,source
        end
        -- Actual absent-attribute readiness does not depend on estimating a rate.
        local readyRead=(live and number(cd) and cd>=20 and cd<=20.001)
            or source=="ready default"
        if readyRead then
            if not state.active then return markReady() end
            state.readySince=state.readySince or now
            if now-state.readySince>=.04 then return markReady() end
            if state.last then return math.min(19.999,state.last),"last observed" end
            return nil,"unavailable"
        end
        state.readySince=nil
        if not live or not number(cd) or cd<0 or cd>=20 then return prediction() end
        if not state.active then beginCycle() end
        local series=state.sources[source]
        if not series then
            series={points={},seen=now,progressAt=now,high=cd,first={cd=cd,time=now}}
            state.sources[source]=series
        end
        -- Compare only against this source's own progress, never a different HUD.
        local tolerance=source=="HUD" and .15 or .05
        if series.last and cd<series.last-tolerance then
            local pending=state.pendingReset
            if not pending or pending.source~=source or cd<pending.value-tolerance then
                pending={source=source,value=cd,since=now,count=1}
                state.pendingReset=pending
            else pending.count=pending.count+1;pending.value=cd end
            if pending.count>=3 and now-pending.since>=.08 then
                beginCycle()
                series={points={},seen=now,progressAt=now,high=cd,first={cd=cd,time=now}}
                state.sources[source]=series
            else return prediction() end
        elseif state.pendingReset and state.pendingReset.source==source then
            state.pendingReset=nil
        end
        -- A stalled progress feed invalidates its clock, even if reads succeed.
        local meaningful=source=="HUD" and .08 or .02
        if cd>(series.high or cd)+meaningful then
            local interval=now-(series.progressAt or now)
            if interval>0 then series.cadence=series.cadence and series.cadence*.7+interval*.3 or interval end
            if series.paused then series.points={};series.rate=nil;series.endsAt=nil end
            series.high=cd;series.progressAt=now;series.paused=false
        end
        -- ABA counts COOLDOWN up in whole steps (1 when the move ends, +1
        -- every length/20 s, 20 = ready; checked live). Record each step with
        -- the window it happened in, for the exact end time below.
        if math.abs(cd-math.floor(cd+.5))<.001 then
            local stepped=(series.last==nil and cd<=1.5) or (series.last and cd>=series.last+.5)
            if stepped then
                series.steps=series.steps or {}
                local lo=previousRead and previousRead<now and previousRead>=now-3 and previousRead or now-.05
                series.steps[#series.steps+1]={v=math.floor(cd+.5),lo=lo,hi=now}
                while #series.steps>24 do table.remove(series.steps,1) end
            end
        else series.steps=nil end
        series.last=cd;series.seen=now
        local stallLimit=math.max(.75,math.min(3,(series.cadence or .5)*3))
        series.paused=now-(series.progressAt or now)>stallLimit
        local points=series.points
        if #points==0 or (math.abs(cd-points[#points].cd)>.001 and now-points[#points].time>=.025) then
            points[#points+1]={cd=cd,time=now}
            while #points>32 or (#points>2 and now-points[1].time>1.6) do table.remove(points,1) end
        end
        if series.paused then series.endsAt=nil;series.rate=nil end
        if not series.paused and #points>=2 and now-points[1].time>=.15 then
            local slopes={}
            for i=1,#points-1 do
                for j=i+1,#points do
                    local dt=points[j].time-points[i].time
                    if dt>=.1 then
                        local rate=(points[j].cd-points[i].cd)/dt
                        if rate>.01 and rate<=400 then slopes[#slopes+1]=rate end
                    end
                end
            end
            if #slopes>=1 then
                local function median(values)
                    table.sort(values)
                    local n=#values
                    if n%2==0 then return (values[n/2]+values[n/2+1])/2 end
                    return values[(n+1)/2]
                end
                local rate=median(slopes)
                local low=slopes[math.max(1,math.floor(#slopes*.25))]
                local high=slopes[math.max(1,math.floor(#slopes*.75))]
                local first=points[1]
                local span=now-first.time
                local gain=cd-first.cd
                local consistent=#slopes<6 or (high-low)/rate<=.5
                -- Coarse/unevenly replicated meters can lack a tight slope cluster.
                -- Their longer observed span still gives a useful seconds estimate.
                if not consistent and span>=.4 and gain>.05 then
                    rate=gain/span;consistent=rate>.01 and rate<=400
                end
                if consistent then
                    local intercepts={}
                    for _,point in ipairs(points) do intercepts[#intercepts+1]=point.cd-rate*(point.time-first.time) end
                    local candidate=first.time+(20-median(intercepts))/rate
                    series.slope=rate
                    if candidate>now then series.rate=rate;series.endsAt=candidate end
                end
            end
        end
        -- Exact path: with the move's cooldown length learned, every reading
        -- gives the end time directly (end = t + (20-progress)/rate). The
        -- median over recent readings removes per-read jitter. Used unless the
        -- live slope clearly disagrees (>15%: cooldown reduction, mode, etc.).
        series.exact=false
        local learned=durationKey and learnedDurations[durationKey]
        if learned and not series.paused and #points>=1 then
            local learnedRate=20/learned
            if not series.slope or math.abs(series.slope-learnedRate)/learnedRate<=.15 then
                local ends={}
                for _,point in ipairs(points) do ends[#ends+1]=point.time+(20-point.cd)/learnedRate end
                table.sort(ends)
                local n=#ends
                local candidate=n%2==0 and (ends[n/2]+ends[n/2+1])/2 or ends[(n+1)/2]
                -- Sharper: every step v seen in (lo, hi] puts the end in
                -- (lo+(20-v)*step, hi+(20-v)*step]. Intersecting those windows
                -- pins the end down far tighter than any single read.
                if series.steps and #series.steps>0 then
                    local step=learned/20
                    -- two or more steps seen one at a time measure the real
                    -- step; trust that over a stored length that disagrees
                    local st=series.steps
                    local a,b=st[1],st[#st]
                    if #st>=2 and b.v-a.v==#st-1 then
                        local measured=((b.lo+b.hi)/2-(a.lo+a.hi)/2)/(b.v-a.v)
                        if measured>0 and math.abs(measured-step)/step>.15 then step=measured end
                    end
                    local low,highEnd=-math.huge,math.huge
                    for _,st in ipairs(series.steps) do
                        low=math.max(low,st.lo+(20-st.v)*step)
                        highEnd=math.min(highEnd,st.hi+(20-st.v)*step)
                    end
                    if low<=highEnd then candidate=(low+highEnd)/2
                    else
                        -- windows disagree (length changed): newest step only
                        local st=series.steps[#series.steps]
                        candidate=(st.lo+st.hi)/2+(20-st.v)*step
                    end
                end
                if candidate>now then series.rate=learnedRate;series.endsAt=candidate;series.exact=true end
            end
        end
        -- Source histories survive switching. Prefer fresh direct data to the HUD.
        local chosen,chosenSource,rank
        for name,entry in pairs(state.sources) do
            if now-entry.seen<=.5 and not entry.paused and entry.endsAt
                and entry.endsAt>now and (not rank or ranks[name]>rank) then
                chosen,chosenSource,rank=entry,name,ranks[name]
            end
        end
        if chosen then
            state.progressAt=chosen.progressAt
            local candidate=chosen.endsAt
            if chosen.exact then
                -- exact end time: take it as is (no gradual smoothing)
                if not state.endsAt or math.abs(candidate-state.endsAt)>.0005 then state.revision=state.revision+1 end
                state.endsAt=candidate;state.correction=nil
            elseif not state.endsAt then
                state.endsAt=candidate;state.revision=state.revision+1
                state.correction=nil
            elseif math.abs(candidate-state.endsAt)>.35 then
                local correction=state.correction
                if not correction or correction.source~=chosenSource or math.abs(candidate-correction.value)>.35 then
                    state.correction={source=chosenSource,value=candidate,since=now,count=1}
                else
                    correction.count=correction.count+1;correction.value=correction.value*.5+candidate*.5
                    if correction.count>=3 and now-correction.since>=.15 then
                        state.endsAt=correction.value;state.revision=state.revision+1;state.correction=nil
                    end
                end
            else
                local limit=math.max(0,now-(state.fitAt or now))*.1
                state.endsAt=state.endsAt+math.max(-limit,math.min(limit,candidate-state.endsAt))
                state.correction=nil
            end
            state.rate=chosen.rate
        else
            state.endsAt=nil;state.rate=nil;state.correction=nil
        end
        state.fitAt=now;state.last=cd;state.seen=now
        return cd,source
    end
    local function cooldownSeconds(state,now)
        if not state or not state.active or not number(state.endsAt) then return nil end
        if not number(state.seen) or now-state.seen>.5 then return nil end
        local remaining=math.max(0,state.endsAt-now)
        local seconds=math.max(1,math.ceil(remaining-.000001))
        if state.displayCycle~=state.cycle then
            state.displayCycle=state.cycle
            state.displaySeconds=nil;state.displayIncrease=nil
        end
        local previous=state.displaySeconds
        if previous and seconds>previous then
            local allowIncrease=false
            -- Absorb small boundary corrections by holding the current number.
            -- A real extension must persist, rather than be one revised estimate.
            if remaining-previous>=.75 then
                local pending=state.displayIncrease
                if not pending or math.abs(state.endsAt-pending.endsAt)>.2 then
                    pending={since=now,endsAt=state.endsAt,count=1}
                    state.displayIncrease=pending
                else
                    pending.count=pending.count+1
                    pending.endsAt=pending.endsAt*.8+state.endsAt*.2
                end
                local fraction=remaining-math.floor(remaining)
                local awayFromBoundary=fraction>=.25 or fraction<.000001
                if pending.count>=5 and now-pending.since>=.6 and awayFromBoundary then
                    allowIncrease=true
                    state.displayIncrease=nil
                end
            else state.displayIncrease=nil end
            if not allowIncrease then seconds=previous end
        else
            state.displayIncrease=nil
        end
        state.displaySeconds=seconds;state.displayRevision=state.revision
        return seconds
    end
    -- ABA's COOLDOWN meter (checked live): set to 1 when a move ends, +1
    -- every length/20 s, 20 = ready. A dedicated countdown for it: every
    -- step is kept with the window it happened in (previous read .. this
    -- read) and the windows are intersected for the end time; the step
    -- length comes from the learned length, or is measured from the steps
    -- themselves. A single stray "ready"/missed read never interrupts it.
    -- Fast COOLDOWN read for the fast reader. Walking a move's component
    -- map takes ~20 memory reads; this remembers where the value sits
    -- (attribute component, attribute array, slot) and checks that with 3-4
    -- reads, re-walking whenever anything moved and at least every 0.5 s.
    -- Same layout as componentCooldown above.
    local function locateCooldownSlot(move)
        local address=move.Address
        if not number(address) or address<4096 then return nil end
        local map=memory_read("uintptr_t",address+0x38)
        if not number(map) or map<4096 then return nil end
        local first,last=memory_read("uintptr_t",map),memory_read("uintptr_t",map+8)
        if not number(first) or not number(last) or first<4096 or last<first
            or (last-first)%16~=0 or last-first>16*64 then return nil end
        -- the attribute block's kind number isn't fixed: use the one
        -- componentCooldown found by name (it runs first, in the layout check)
        local kinds=_G.ABAComponentKinds
        local attrKind=kinds and kinds.attr or 9
        for entry=first,last-1,16 do
            local rawKind=memory_read("int",entry+8)
            if number(rawKind) and rawKind%65536==attrKind then
                local component=memory_read("uintptr_t",entry)
                if not number(component) or component<4096 then return nil end
                local layout=memory_read("int",component)
                local count,data=1,memory_read("uintptr_t",component+8)
                if layout==1 then
                    count=memory_read("int",component+8)
                    local capacity=memory_read("int",component+12)
                    if not number(count) or not number(capacity) or count<0 or count>128 or capacity<count or capacity>512 then return nil end
                    data=memory_read("uintptr_t",component+0x18)
                elseif layout~=0 then return nil end
                if not number(data) or data<4096 then return nil end
                local slot={component=component,layout=layout,data=data,count=count}
                for index=0,count-1 do
                    local attribute=data+index*0x58
                    local key=memory_read("uintptr_t",attribute)
                    if not number(key) or key<4096 then return nil end
                    if memory_read("int",key+0x10)==8 then
                        local capacity=memory_read("int",key+0x18)
                        if number(capacity) and capacity>=8 and capacity<=256 then
                            local text=key
                            if capacity>=16 then text=memory_read("uintptr_t",key) end
                            if number(text) and text>=4096 and memory_read("string",text)=="COOLDOWN" then
                                slot.attr,slot.key=attribute,key
                                return slot
                            end
                        end
                    end
                end
                return slot -- attributes, but no COOLDOWN: the move is ready
            end
        end
        return {map=map,first=first,last=last} -- no attributes at all: ready
    end
    -- returns ok, value (value nil = no COOLDOWN attribute = ready)
    local function fastCooldown(entry,now)
        local slot=entry.slot
        if slot and now<(slot.checkUntil or 0) then
            local ok,valid,value=pcall(function()
                if slot.map then
                    return memory_read("uintptr_t",slot.map)==slot.first
                        and memory_read("uintptr_t",slot.map+8)==slot.last,nil
                end
                local count,data
                if slot.layout==1 then
                    count=memory_read("int",slot.component+8)
                    data=memory_read("uintptr_t",slot.component+0x18)
                else count,data=1,memory_read("uintptr_t",slot.component+8) end
                if count~=slot.count or data~=slot.data then return false end
                if not slot.attr then return true,nil end
                if memory_read("uintptr_t",slot.attr)~=slot.key then return false end
                return true,memory_read("double",slot.attr+0x18)
            end)
            if ok and valid then
                if value==nil or (number(value) and value>=0 and value<=20) then return true,value end
            end
        end
        local ok,found=pcall(locateCooldownSlot,entry.move)
        if not ok or not found then entry.slot=nil;return false end
        found.checkUntil=now+.5
        entry.slot=found
        if not found.attr then return true,nil end
        local readOk,value=pcall(memory_read,"double",found.attr+0x18)
        if readOk and number(value) and value>=0 and value<=20 then return true,value end
        entry.slot=nil
        return false
    end
    local function stepCountdown(state,cd,source,now,learned)
        local t=state.stepTrack
        if not t then t={active=false};state.stepTrack=t end
        local direct=source=="component attribute" or source=="attribute" or source=="value"
            or source=="attribute fallback" or source=="ready default"
        if not direct or not number(cd) then return t.active and t or nil end
        local v=math.floor(cd+.5)
        if math.abs(cd-v)>.001 then t.active=false;return nil end
        -- Two readers feed this (the fast reader and the slow full scan,
        -- which hands the fast reader turns mid-scan): a read taken before
        -- the newest one already used is stale - ignore it. Seen in a log:
        -- the scan reported 13 after the fast reader had seen 14, which
        -- looked like a new cooldown and threw away every measured step.
        if t.lastRead and now<t.lastRead then return t.active and t or nil end
        if t.active and t.v and v<20 and v<t.v and v>2 and t.v-v<=3 then
            return t -- a lagging value, not a new cooldown (those restart at 1)
        end
        if v>=20 then
            if t.active then
                -- a lone "ready" mid-cooldown is a misread: end only when the
                -- countdown is nearly done, or after 3 ready reads over 0.25 s
                t.readyReads=(t.readyReads or 0)+1
                t.readyAt=t.readyAt or now
                if (t.shownEnd and t.shownEnd-now<.4) or (t.readyReads>=3 and now-t.readyAt>=.25) then
                    -- finished on time after a precisely measured run: learn
                    -- this move's length (used before the next run's steps)
                    if t.precise and t.durationKey and t.shownEnd and math.abs(t.shownEnd-now)<.4 then
                        local length=t.precise*20
                        local old=learnedDurations[t.durationKey]
                        -- a very different length must show up in two
                        -- cooldowns in a row before it replaces the saved
                        -- one. The first sighting is saved in the same file
                        -- ("<move>:pending"), so it survives reloading the
                        -- script (kept in memory, it never got confirmed).
                        local pendingKey=t.durationKey..":pending"
                        local accept=true
                        if length<3 then
                            -- the game sometimes refills a cooldown almost at
                            -- once (seen: Worm 1 -> 20 in 1.5 s): not a length
                            accept=false
                        elseif old and math.abs(length-old)/old<.04 then
                            length=old*.5+length*.5;learnedDurations[pendingKey]=nil
                        elseif not old and (t.preciseCount or 0)>=15 then
                            -- a move's first length from ONE clean cooldown:
                            -- 15+ steps at one steady pace, finished on time
                            learnedDurations[pendingKey]=nil
                        elseif not old or math.abs(length-old)/old>.15 then
                            -- otherwise a first length, or a big change, must
                            -- repeat in two cooldowns (Worm once saved an
                            -- instant refill as 1.57 s; Throw 8.6 s, later ~17 s)
                            local pending=learnedDurations[pendingKey]
                            if pending and math.abs(length-pending)/pending<.08 then
                                length=(length+pending)/2;learnedDurations[pendingKey]=nil
                            else
                                learnedDurations[pendingKey]=length;accept=false;durationsDirty=true
                            end
                        end
                        if accept and length>=1 and length<=300 then
                            learnedDurations[t.durationKey]=length;durationsDirty=true
                        end
                    end
                    t.active=false;t.endedAt=now
                end
            end
            -- only a read that returned a number is a timing point; "ready"
            -- because the value was missing tells us nothing about when
            if source~="ready default" then t.lastRead=now end
            return t.active and t or nil
        end
        local previousRead=t.lastRead
        t.lastRead=now
        local recent=previousRead and now-previousRead<.6 and previousRead or now-.6
        t.readyReads=nil;t.readyAt=nil
        if not t.active and t.endedAt and now-t.endedAt<1.5 and t.v and v>=t.v then
            t.active=true -- the "ready" was a misread: carry on
        end
        if not t.active or v<(t.v or 0) then
            t.active=true;t.steps={};t.shownEnd=nil
            -- at = best guess of when this value appeared (middle of the
            -- read window); unknown when first seen part-way through
            t.steps[1]={v=v,at=v<=1 and (recent+now)/2 or nil}
            t.v=v;t.vSince=now
        elseif v>t.v then
            t.steps[#t.steps+1]={v=v,at=(recent+now)/2}
            while #t.steps>24 do table.remove(t.steps,1) end
            t.v=v;t.vSince=now
        end
        local function median(values)
            table.sort(values)
            local n=#values
            if n==0 then return nil end
            if n%2==0 then return (values[n/2]+values[n/2+1])/2 end
            return values[(n+1)/2]
        end
        local learnedStep=learned and learned/20 or nil
        -- Change times to trust (checked live on match logs): never step 1
        -- (the meter can sit at 1 while the move runs), and only after the
        -- last pause (a player's cooldowns can all stall for a second or two).
        local pts={}
        for _,st in ipairs(t.steps) do
            if st.at and st.v>=2 then pts[#pts+1]=st end
        end
        -- Where the current pace began. Seen in logs: a cooldown can switch
        -- pace mid-way (Bisecting Slash 0.45 -> 0.89 s/step at step 12) and
        -- can pause for a step. A pace change = two steps in a row both
        -- >1.5x faster/slower than before and agreeing with each other; a
        -- pause = one step >1.8x long with a normal step after it. Either
        -- way, measure only from there on.
        if #pts>=3 then
            local gaps={}
            for i=1,#pts-1 do gaps[i]=(pts[i+1].at-pts[i].at)/(pts[i+1].v-pts[i].v) end
            local cut=1
            for k=2,#gaps-1 do
                local window={}
                for i=cut,k-1 do window[#window+1]=gaps[i] end
                local ref=median(window)
                if ref and ref>0 then
                    local a,b=gaps[k],gaps[k+1]
                    if a>0 and b>0 and ((a>ref*1.5 and b>ref*1.5) or (a<ref/1.5 and b<ref/1.5))
                        and math.max(a,b)/math.min(a,b)<1.35 then
                        cut=k
                    elseif a>ref*1.8 and math.abs(b-ref)/ref<.35 then
                        cut=k+1
                    end
                end
            end
            if cut>1 then
                local kept={}
                for i=cut,#pts do kept[#kept+1]=pts[i] end
                pts=kept
            end
        end
        -- Robust step time: the median of every pair's step time, so one
        -- uneven step barely moves it. A saved length is kept unless six or
        -- more steps clearly disagree with it (more than 12%).
        local step=learnedStep
        t.precise=nil
        if #pts>=2 then
            local slopes={}
            for i=1,#pts-1 do
                for j=i+1,#pts do
                    slopes[#slopes+1]=(pts[j].at-pts[i].at)/(pts[j].v-pts[i].v)
                end
            end
            local measured=median(slopes)
            if measured and measured>0 then
                if not learnedStep then step=measured
                -- some moves have two cooldown lengths (Bisecting Slash: 9.0 s
                -- or 17.8 s, both seen in one log): a clearly different pace
                -- takes over after 2 steps, a smaller difference after 3 / 6
                elseif math.abs(measured-learnedStep)/learnedStep>.45 then step=measured
                elseif #pts>=3 and math.abs(measured-learnedStep)/learnedStep>.3 then step=measured
                elseif #pts>=6 and math.abs(measured-learnedStep)/learnedStep>.12 then step=measured end
                if #pts>=8 then t.precise=measured end
                t.preciseCount=#pts
            end
        end
        t.step=step
        if not step or step<=0 then t.shownEnd=nil;return t end
        -- end time: the median of what each recent step says
        local endAt
        if #pts>0 then
            local ends={}
            for i=math.max(1,#pts-7),#pts do ends[#ends+1]=pts[i].at+(20-pts[i].v)*step end
            endAt=median(ends)
        elseif t.steps[1] and t.steps[1].at and v<=1 then
            endAt=t.steps[1].at+19*step
        else
            endAt=t.vSince+(20-v-.5)*step
        end
        -- the steps still to come can't be skipped: while the meter holds,
        -- the countdown holds too instead of running out early
        local floor=now+(19-v)*step
        if endAt<floor then endAt=floor end
        -- steady countdown: small corrections ease in, real changes snap
        if not t.shownEnd or math.abs(endAt-t.shownEnd)>1 then t.shownEnd=endAt
        else t.shownEnd=t.shownEnd+(endAt-t.shownEnd)*.35 end
        if t.shownEnd<floor then t.shownEnd=floor end
        return t
    end
    -- Fast cooldown reader: only each move's COOLDOWN value (3-4 cached
    -- memory reads per move). Matcha runs everything on one thread and the
    -- full move scan reads a player in one ~0.3 s chunk, so a loop of its
    -- own only got a turn every ~0.6 s (seen in the debug log). The scan and
    -- the drawing code therefore call this between moves/players too; it
    -- runs at most every 0.025 s.
    local lastCooldownPoll=0
    local function pollCooldowns()
        local clock=tick and tick() or os.clock()
        if clock-lastCooldownPoll<.025 then return end
        lastCooldownPoll=clock
        if movesOn.Value and compatibleMemoryLayout() then
            local now=tick and tick() or os.clock()
            _G.ABAFastLoops=(_G.ABAFastLoops or 0)+1
            for _,record in pairs(records) do
                local poll,cooldowns=record.cooldownPoll,record.cooldowns
                if poll and cooldowns then
                    for key,entry in pairs(poll) do
                        local state=cooldowns[key]
                        if not state or now-entry.seen>3 then poll[key]=nil
                        else
                            local ok,cd=fastCooldown(entry,now)
                            if ok then
                                local source="component attribute"
                                if cd==nil then cd,source=20,"ready default" end
                                local learned=entry.durationKey and learnedDurations[entry.durationKey] or nil
                                pcall(stepCountdown,state,cd,source,now,learned)
                                -- debug log: record the fast reader's value changes
                                local dbg=_G.ABACooldownDebugState
                                if dbg and _G.ABACooldownDebug==dbg.flag and cd~=entry.lastCd then
                                    local t=state.stepTrack
                                    dbg.lines[#dbg.lines+1]=string.format("%.3f\tFAST\t%s\t%s\t%s\t%s\t%s\t%s\t%s",
                                        now,tostring(entry.durationKey),tostring(cd),source,tostring(t and t.active),
                                        t and t.step and string.format("%.4f",t.step) or "-",
                                        t and t.shownEnd and string.format("%.3f",t.shownEnd-now) or "-",tostring(learned))
                                end
                                entry.lastCd=cd
                            end
                        end
                    end
                end
            end
            saveDurations(now)
        end
    end
    local guardbreakKeys={"Guardbreak","GuardBreak","Guardbreaks","GuardBreaks",
        "GUARDBREAK","GUARDBREAKS","GuardBreakMove","CanGuardBreak","BreaksGuard","BlockBreak","Blockbreak","GB"}
    local function guardbreakBoolean(value)
        if type(value)=="boolean" then return value end
        if number(value) then return value>0 end
        if type(value)=="string" then
            local low=value:lower():gsub("[%s_%-]","")
            if low=="true" or low=="yes" or low=="1" or low=="on"
                or low=="guardbreak" or low=="guardbreaks" or low=="blockbreak" then return true end
            if low=="false" or low=="no" or low=="0" or low=="off" or low=="none" then return false end
        end
        return nil
    end
    -- Game source: LocalCharacterScriptNew.UpdateMoveNames uses
    -- move:HasTag("Guardbreaks"), or that tag on the selected variant value.
    local guardCollection
    pcall(function() guardCollection=game:GetService("CollectionService") end)
    local taggedGuardMoves,nextGuardScan={},0
    local function refreshGuardbreakTags(now)
        now=now or (tick and tick() or os.clock())
        if now<nextGuardScan then return end
        nextGuardScan=now+.25
        local ok,items=pcall(function() return guardCollection:GetTagged("Guardbreaks") end)
        if ok and type(items)=="table" then
            local found={}
            for _,item in ipairs(items) do found[characterKey(item)]=true end
            taggedGuardMoves=found
        end
    end
    local function memoryGameTag(instance,tag)
        if not compatibleMemoryLayout() then return nil end
        if not instance or type(memory_read)~="function" then return nil end
        -- Roblox component map: the NUL-separated tag string is kind 12 on
        -- older builds and kind 13 since early December 2026 (checked live:
        -- kind 13 holds "Guardbreaks"/"MoveModule" on move objects).
        -- Matcha's string reader stops at NUL, so read every byte explicitly.
        local ok,result=pcall(function()
            local address=instance.Address
            if not number(address) or address<4096 then return nil end
            local map=memory_read("uintptr_t",address+0x38)
            if not number(map) or map<4096 then return nil end
            local first=memory_read("uintptr_t",map)
            local last=memory_read("uintptr_t",map+8)
            if not number(first) or not number(last) or first<4096 or last<first
                or last-first>16*64 or (last-first)%16~=0 then return nil end
            for entry=first,last-1,16 do
                local kind=memory_read("int",entry+8)%65536
                local kinds=_G.ABAComponentKinds or {}
                if kind==kinds.tag or (kinds.tag==nil and kind>=0 and kind<64) then
                    -- check every candidate entry: a non-tag string entry in
                    -- front of the tags must not end the search
                    local component=memory_read("uintptr_t",entry)
                    local length=number(component) and component>=4096 and memory_read("uintptr_t",component+0x10)
                    local capacity=number(component) and component>=4096 and memory_read("uintptr_t",component+0x18)
                    if number(length) and number(capacity) and length>=0 and length<=(kinds.tag and 2048 or 256)
                        and capacity>=length and capacity<=4096 then
                        local data=capacity>=16 and memory_read("uintptr_t",component) or component
                        if number(data) and data>=4096 then
                            local current={}
                            for i=0,length-1 do
                                local byte=memory_read("byte",data+i)
                                if not number(byte) or byte<0 or byte>255 then break end
                                if byte==0 then
                                    local word=table.concat(current)
                                    if word=="MoveModule" or word==tag then kinds.tag=kind end
                                    if word==tag then return true end
                                    current={}
                                else current[#current+1]=string.char(byte) end
                            end
                            local word=table.concat(current)
                            if word=="MoveModule" or word==tag then kinds.tag=kind end
                            if word==tag then return true end
                        end
                    end
                end
            end
            return nil
        end)
        if ok then return result end
        return nil
    end
    local function gameTag(instance,tag)
        if not instance then return nil end
        -- The raw memory tag read uses a fixed Roblox layout; after an update
        -- it can come back "no" for a tagged move. Only trust it for "yes"
        -- and let the other checks decide otherwise.
        local direct=memoryGameTag(instance,tag)
        if direct==true then return true end
        if tag=="Guardbreaks" and taggedGuardMoves[characterKey(instance)] then return true end
        local knownFalse=false
        local ok,value=pcall(function() return instance:HasTag(tag) end)
        if ok and type(value)=="boolean" then
            if value then return true end
            knownFalse=true
        end
        local tagsOK,tags=pcall(function() return instance:GetTags() end)
        if tagsOK and type(tags)=="table" then
            for key,value in pairs(tags) do
                if value==tag or (key==tag and value==true) then return true end
            end
            knownFalse=true
        end
        local collectionOK,present=pcall(function() return guardCollection:HasTag(instance,tag) end)
        if collectionOK and type(present)=="boolean" then
            if present then return true end
            knownFalse=true
        end
        if knownFalse then return false end
        return nil
    end
    local function activeMode(player,character,record)
        local function modeStateFlag(value,key)
            -- "Mode" is also used by numeric charge meters. Only boolean
            -- state can decide awakening for that ambiguous field.
            if key=="Mode" and type(value)=="number" then return nil end
            return guardbreakBoolean(value)
        end
        -- Prefer explicit replicated state. A full charge alone is not mode.
        local previous=record.previousModeCharge
        record.previousModeCharge=record.mode
        if number(record.mode) and record.mode<=0 then record.inferredMode=false
        elseif number(previous) and number(record.mode) and previous-record.mode>.00001 then
            record.inferredMode=true
        end
        -- Game source (MusicPlayer and character FX) uses these exact markers
        -- for awakening, including Sung Jin Woo; they are not charge amounts.
        if child(character,"State2") or child(character,"State3") then return true end
        local containers={character,child(character,"Stats"),player}
        for i=1,3 do
            local container=containers[i]
            if container then
                for _,key in ipairs({"InMode","ModeActive","Awakened","UsingMode","AwakeningActive","IsAwakened","UltimateActive","Mode"}) do
                    local flag=modeStateFlag(attribute(container,key),key)
                    if flag~=nil then return flag end
                    local marker=child(container,key)
                    if marker then
                        local ok,value=pcall(function() return marker.Value end)
                        if ok then flag=modeStateFlag(value,key) else flag=nil end
                        if flag~=nil then return flag end
                        local class=marker.ClassName
                        if class=="Folder" or class=="Configuration" then return true end
                    end
                end
            end
        end
        for _,tag in ipairs({"Mode","InMode","Awakened"}) do
            if gameTag(character,tag)==true then return true end
        end
        return record.inferredMode==true
    end
    -- User-selected secondary-meter visibility. Resolve the actual character,
    -- because shared meter names (e.g. TimeStopBar) have different policies.
    local secondaryVisibility={
        asta="always",ragna="always",sungjinwoo="always",zenitsu="always",zenitsuagatsuma="always",
        mightguy="always",mightgai="always",guy="always",denji="always",
        hit="mode",jogo="mode",rukia="mode",rukiakuchiki="mode",
        alucard="mode",alucardhellsing="mode",alucardadrianfahrenheit="mode",
        sasukewararc="mode",sasukeuchihawararc="mode",wararcsasuke="mode",
        sasukewar="mode",warsasuke="mode",
        gokugt="mode",songokugt="mode",gtgoku="mode"
    }
    local function secondaryCharacterPolicy(player,character)
        local names={
            componentCooldown(character,"SpawnChar",true),
            attribute(character,"SpawnChar"),
            componentCooldown(character,"LastLoadedChar",true),
            attribute(character,"LastLoadedChar"),
            componentCooldown(player,"LastLoadedChar",true),
            attribute(player,"LastLoadedChar")
        }
        -- Fixed indices preserve later identity sources when earlier ones are nil.
        for i=1,6 do
            if type(names[i])=="string" then
                local normalized=names[i]:lower():gsub("[^%w]","")
                local policy=secondaryVisibility[normalized]
                if policy then return policy end
                if normalized:find("sasuke",1,true) and normalized:find("war",1,true) then return "mode" end
                if normalized:find("goku",1,true) and normalized:find("gt",1,true) then return "mode" end
                if normalized:match("^alucard") then return "mode" end
                if normalized:match("^zenitsu") then return "always" end
                if normalized:match("^asta") or normalized:match("^ragna")
                    or normalized:find("sungjinwoo",1,true) then return "always" end
            end
        end
        return nil
    end
    local function showSecondaryMode(player,character,record,source)
        if record.mode2==nil then return false end
        -- The character's name read fails now and then (debug log: Might Guy
        -- showed as "?" with GatesBar at 61% and the bar hidden). Keep the
        -- last policy found for this character instead of dropping to the
        -- generic rules for that moment.
        local policy=secondaryCharacterPolicy(player,character)
        if policy then record.mode2Policy=policy else policy=record.mode2Policy end
        if policy=="always" then return true end
        local inMode=activeMode(player,character,record)
        -- Explicit user choices take precedence over generic resource-bar rules
        -- and meter attributes. Hit's TimeStopBar must therefore be mode-only.
        if policy=="mode" then return inMode end
        if source=="AstaBar" or source=="RagnaBar" or source=="SungJinWooBar" or source=="GatesBar" then return true end
        if source=="IndraArrowBar" then return inMode end
        local meter=child(player,source) or child(character,source)
        if meter then
            local base=guardbreakBoolean(attribute(meter,"ShowInBase"))
            if base~=nil then return base or inMode end
            local modeOnly=guardbreakBoolean(attribute(meter,"ModeOnly"))
            if modeOnly~=nil then return not modeOnly or inMode end
        end
        if source=="BloodBar" or source=="RoomBar" or source=="TimeStopBar" then return true end
        return inMode
    end
    local function moveHUDRow(player,slot)
        if not slot then return nil end
        return child(child(child(child(player,"PlayerGui"),"HUD"),"Moves"),tostring(slot))
    end
    local function valueOf(object)
        if not object then return nil end
        local ok,value=pcall(function() return object.Value end)
        if ok then return value end
    end
    local function selectedMove(player,character,move,config,slot)
        local name=valueOf(child(config,"NewName"))
        if type(name)~="string" or name=="" then name=tostring(move.Name) end
        -- The player's own visible HUD already resolves air/block/run variants.
        local row=moveHUDRow(player,slot)
        local ok,hudName=pcall(function() return child(row,"TextLabel").Text end)
        if ok and type(hudName)=="string" and hudName~="" then
            for _,key in ipairs({"AirVar","AttackVariant","EvasiveVariant","RunVar","BlockVar","MoveVar","NeutralVar"}) do
                local variant=child(config,key)
                if variant and valueOf(variant)==hudName then return hudName,variant end
            end
            if hudName==name or hudName==valueOf(child(config,"ChangedName")) then return hudName,move end
        end
        -- Mirror the source's variant priority when replicated state is exposed.
        local humanoid=character and character:FindFirstChildOfClass("Humanoid")
        local air=false
        pcall(function()
            local current=tostring(humanoid:GetState())
            air=current:find("Freefall",1,true)~=nil or current:find("Jumping",1,true)~=nil
        end)
        local moving
        pcall(function() moving=humanoid.MoveDirection.Magnitude>0 end)
        local running=guardbreakBoolean(attribute(character,"Running"))
            or guardbreakBoolean(attribute(character,"Sprinting"))
            or guardbreakBoolean(valueOf(child(character,"Running")))
        local blocking=guardbreakBoolean(valueOf(child(character,"Blocking")))==true
        local choices={
            {"AirVar",air},
            {"AttackVariant",gameTag(character,"AttackVariant")==true},
            {"EvasiveVariant",gameTag(character,"creator")==true},
            {"RunVar",running==true},
            {"BlockVar",blocking},
            {"MoveVar",moving==true},
            {"NeutralVar",moving==false},
        }
        for _,choice in ipairs(choices) do
            local variant=choice[2] and child(config,choice[1]) or nil
            local title=valueOf(variant)
            if variant and type(title)=="string" and title~="" then return title,variant end
        end
        return name,move
    end
    local function hudGuardbreak(player,slot,name)
        if not slot then return nil end
        local rows=child(child(child(player,"PlayerGui"),"HUD"),"Moves")
        local row=child(rows,tostring(slot))
        if not row then return nil end
        local title=child(row,"TextLabel")
        local titleOK,titleText=pcall(function() return title and title.Text end)
        if titleOK and type(titleText)=="string" and titleText~="" and titleText~=name then return nil end
        local rowOK,rowVisible=pcall(function() return row.Visible end)
        if rowOK and rowVisible==false then return nil end
        local info=child(row,"InfoTag")
        if info then
            local infoOK,visible=pcall(function() return info.Visible end)
            if infoOK and type(visible)=="boolean" then return visible end
        end
        local ok,labels=pcall(function() return row:GetChildren() end)
        if not ok or type(labels)~="table" then return nil end
        for _,label in ipairs(labels) do
            local readable,text,visible=pcall(function() return label.Text,label.Visible end)
            if readable and visible==true and type(text)=="string" then
                local low=text:lower():gsub("[%s_%-]","")
                if low=="guardbreak" or low=="guardbreaks" or low=="blockbreak" then return true end
            end
        end
        return nil
    end
    local function readGuardbreak(player,move,config,slot,name,target)
        -- UpdateMoves also listens to this exact attribute for runtime changes.
        local override=guardbreakBoolean(attribute(move,"GUARDBREAKS"))
        if override~=nil then return override end
        target=target or move
        local tagged=gameTag(target,"Guardbreaks")
        if tagged==true then return true end
        local hud=hudGuardbreak(player,slot,name)
        if hud==true then return true end
        local containers=target==move and {config,move} or {target}
        for _,container in ipairs(containers) do
            for _,key in ipairs(guardbreakKeys) do
                local flag=guardbreakBoolean(attribute(container,key))
                if flag~=nil then return flag end
                local marker=child(container,key)
                if marker then
                    local ok,value=pcall(function() return marker.Value end)
                    if ok then
                        local markerFlag=guardbreakBoolean(value)
                        if markerFlag~=nil then return markerFlag end
                    end
                    local classOK,class=pcall(function() return marker.ClassName end)
                    if classOK and (class=="Folder" or class=="Configuration") then return true end
                end
            end
        end
        if hud~=nil then return hud end
        return tagged
    end
    -- Let every other feature run while the ESP reads players. Matcha runs
    -- the whole script on one thread and the full move scan reads a player
    -- in one ~0.3 s chunk, which held up Kokushibo, Black Flash, Miku and
    -- the jump rope (seen in the cooldown logs). Inside the ESP's own data
    -- loop the scan now pauses for a moment every 4 ms. (Not when called
    -- while drawing - that code must not pause.)
    local scanCanYield,lastScanYield=false,0
    local function scanYield()
        -- only the ESP data loop's own thread may pause here
        if not scanCanYield or coroutine.running()~=scanCanYield then return end
        local t=tick and tick() or os.clock()
        if t-lastScanYield>=.004 then
            task.wait()
            lastScanYield=tick and tick() or os.clock()
        end
    end
    local function readMoves(player,character,record,now)
        local moves,seen={},{}
        refreshGuardbreakTags(now)
        if record then record.cooldowns=record.cooldowns or {} end
        local present={}
        local foldersSeen={}
        local function scan(container,depth)
            if not container or foldersSeen[container] then return end
            foldersSeen[container]=true
            local success,children=pcall(function() return container:GetChildren() end)
            if not success then return end
            for _,move in ipairs(children) do
                pcall(pollCooldowns)
                scanYield()
                local config=child(move,".Config")
                local identity=characterKey(move)
                if config and move.ClassName=="Configuration" and not seen[identity] then
                    seen[identity]=true
                    local slot
                    local ok,markers=pcall(function() return config:GetChildren() end)
                    if ok then
                        for _,marker in ipairs(markers) do
                            local candidate=tonumber(tostring(marker.Name):match("^Slot(%d+)$"))
                            if candidate and candidate>=1 and candidate<=99 and (not slot or candidate<slot) then slot=candidate end
                        end
                    end
                    if not slot then
                        local candidate=numeric(config,"Slot")
                        if number(candidate) and candidate>=1 and candidate<=99 and candidate%1==0 then slot=candidate end
                    end
                    local name,guardTarget=selectedMove(player,character,move,config,slot)
                    local cd,source=readCooldown(move)
                    local hud=hudCooldown(player,slot,tostring(name))
                    local previous=record and record.cooldowns[tostring(identity)]
                    local primary=previous and previous.sources and previous.sources[source]
                    local stalled=primary and number(cd) and number(primary.last)
                        and cd<=primary.last+.02 and now-(primary.progressAt or now)>.35
                    if number(hud) and (not number(cd) or source=="ready default"
                        or (stalled and math.abs(hud-cd)>.15)) then
                        cd,source=hud,"HUD"
                    end
                    if not number(cd) then cd,source=nil,"unavailable" end
                    -- NewName can change with charges/variants; the underlying move
                    -- instance owns the cooldown independently of its display name.
                    local key=tostring(identity)
                    present[key]=true
                    moves[#moves+1]={name=tostring(name),slot=slot,cd=number(cd) and cd or nil,
                        source=source,instance=identity,moveObject=move,moveConfig=config}
                elseif depth>0 and move.ClassName=="Folder" and move.Name~=".Config" then
                    scan(move,depth-1)
                end
            end
        end
        scan(child(player,"Backpack"),2);scan(character,2)
        -- character name, for the learned cooldown lengths (read once per pass)
        local charName=record and characterNameOf(player,character) or nil
        -- Match ABA's fallback assignment for moves without a Slot marker.
        local occupied={}
        for _,move in ipairs(moves) do if move.slot then occupied[move.slot]=true end end
        for _,move in ipairs(moves) do
            if not move.slot then
                for slot=1,5 do
                    if not occupied[slot] then move.slot=slot;occupied[slot]=true;break end
                end
                local value=hudCooldown(player,move.slot,move.name)
                if value~=nil and move.source~="component attribute" and move.source~="attribute"
                    and move.source~="value" and move.source~="attribute fallback" then
                    move.cd,move.source=value,"HUD"
                end
            end
        end
        for _,move in ipairs(moves) do
            pcall(pollCooldowns)
            scanYield()
            -- Resolve again after inferred slots are assigned, so the correct
            -- HUD variant/InfoTag also works for moves lacking Slot markers.
            if move.moveObject then
                local title,target=selectedMove(player,character,move.moveObject,move.moveConfig,move.slot)
                move.name=title
                move.guardbreak=readGuardbreak(player,move.moveObject,move.moveConfig,move.slot,title,target)
            end
            if move.guardbreak==nil then move.guardbreak=hudGuardbreak(player,move.slot,move.name) end
            if record then
                local moveName
                pcall(function() moveName=move.moveObject and tostring(move.moveObject.Name) end)
                local durationKey=charName and moveName and (tostring(charName).."|"..moveName) or nil
                local rawCd,rawSource=move.cd,move.source
                move.cd,move.source=trackCooldown(record.cooldowns,tostring(move.instance),move.cd,move.source,now,durationKey)
                local stateForMove=record.cooldowns[tostring(move.instance)]
                if stateForMove then
                    local learned=durationKey and learnedDurations[durationKey] or nil
                    move.stepTrack=stepCountdown(stateForMove,rawCd,rawSource,now,learned)
                    -- the fast cooldown reader keeps this tracker current
                    -- between these (slow, ~0.6 s) full move scans
                    local tracker=stateForMove.stepTrack
                    if tracker then tracker.durationKey=durationKey end
                    move.liveTrack=tracker
                    record.cooldownPoll=record.cooldownPoll or {}
                    local pollKey=tostring(move.instance)
                    local entry=record.cooldownPoll[pollKey]
                    if not entry then entry={};record.cooldownPoll[pollKey]=entry end
                    entry.move,entry.durationKey,entry.seen=move.moveObject,durationKey,now
                    -- Debug log, on demand: getgenv().ABACooldownDebug=true in
                    -- Matcha records every read for 90 s to
                    -- aba-cooldown-debug.txt (only while a move is cooling down).
                    local G=_G
                    if G.ABACooldownDebug then
                        local dbg=_G.ABACooldownDebugState
                        if not dbg or dbg.flag~=G.ABACooldownDebug then
                            dbg={flag=G.ABACooldownDebug,lines={"time\tplayer\tmove\traw\tsource\tactive\tstep\tshown_left\tlearned"},started=now,nextWrite=now+2}
                            _G.ABACooldownDebugState=dbg
                            print("[Mode ESP] cooldown debug log on for 90 s")
                        end
                        local t=move.stepTrack
                        if now-dbg.started<=90 and ((number(rawCd) and rawCd<20) or (t and t.active)) then
                            local playerName="?"
                            pcall(function() playerName=tostring(player.Name) end)
                            dbg.lines[#dbg.lines+1]=string.format("%.3f\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s",
                                now,playerName,tostring(moveName),tostring(rawCd),tostring(rawSource),
                                tostring(t and t.active),t and t.step and string.format("%.4f",t.step) or "-",
                                t and t.shownEnd and string.format("%.3f",t.shownEnd-now) or "-",tostring(learned))
                        end
                        if now>=dbg.nextWrite and type(writefile)=="function" then
                            dbg.nextWrite=now+2
                            pcall(writefile,"aba-cooldown-debug.txt",table.concat(dbg.lines,"\n"))
                            if now-dbg.started>90 then G.ABACooldownDebug=nil;print("[Mode ESP] cooldown debug log done") end
                        end
                    end
                end
            end
            local history=record and record.cooldowns[tostring(move.instance)]
            local steps=move.stepTrack
            if steps and steps.active then
                -- the card recomputes these every frame from the end time
                if steps.shownEnd and steps.step then
                    move.stepEndsAt,move.stepLength=steps.shownEnd,steps.step
                    move.cooldownEndsAt=steps.shownEnd
                    move.cd=math.max(0,math.min(19.999,20-(steps.shownEnd-now)/steps.step))
                    move.cooldownSeconds=math.max(1,math.ceil(steps.shownEnd-now-.000001))
                    move.cooldownFreshUntil=now+3
                else
                    move.cd=math.min(19.999,number(move.cd) and move.cd or steps.v or 0)
                end
            elseif number(move.cd) and move.cd<20 and history and number(history.endsAt) then
                move.cooldownEndsAt=history.endsAt
                move.cooldownSeconds=cooldownSeconds(history,now)
                move.cooldownFreshUntil=(history.seen or now)+.5
            end
        end
        if record then
            for key in pairs(record.cooldowns) do if not present[key] then record.cooldowns[key]=nil end end
        end
        saveDurations(now or (tick and tick() or os.clock()))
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
        -- step-meter countdown: recompute from the end time on every frame,
        -- so the fill drains smoothly instead of jumping per read
        local live=move.liveTrack
        if live and number(now) then
            if live.active and number(live.shownEnd) and number(live.step) and live.step>0 then
                value=math.max(0,math.min(20,20-(live.shownEnd-now)/live.step))
                if live.shownEnd-now>.05 then value=math.min(value,19.999) end
            elseif live.active and number(live.v) then
                value=math.min(19.999,live.v)
            elseif not live.active and live.endedAt and now-live.endedAt<5 then
                value=20 -- the fast reader saw it become ready
            end
        elseif number(move.stepEndsAt) and number(move.stepLength) and move.stepLength>0 and number(now) then
            value=math.max(0,math.min(20,20-(move.stepEndsAt-now)/move.stepLength))
            if move.stepEndsAt-now>.05 then value=math.min(value,19.999) end
        end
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
        local live=move.liveTrack
        if live and live.active and number(live.shownEnd) and number(now) then
            seconds=math.max(1,math.ceil(live.shownEnd-now-.000001))
        elseif live and live.active then
            seconds=nil
        elseif seconds and number(move.cooldownEndsAt) then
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
            hide(record);record.character=identity;record.bounds=nil;record.poseMotion=nil;record.lastScale=nil;record.moveTextLayouts=nil;record.boxSide=nil;record.nextRead=0;record.mode=nil;record.lastModeRead=nil;record.lastMode2Read=nil;record.mode2=nil;record.mode2Source=nil;record.showMode2=false;record.mode2Policy=nil;record.previousModeCharge=nil;record.inferredMode=false;record.moves={};record.cooldowns={};record.lastMovesRead=nil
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
            pcall(pollCooldowns)
            scanYield()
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
                local dbg=_G.ABACooldownDebugState
                if dbg and _G.ABACooldownDebug==dbg.flag then
                    local t=tick and tick() or os.clock()
                    if t>=(dbg.nextStatus or 0) then
                        dbg.nextStatus=t+2
                        local tracked=0
                        for _ in pairs(records) do tracked=tracked+1 end
                        local loops=_G.ABAFastLoops or 0
                        local rate=dbg.lastLoopsAt and (loops-(dbg.lastLoops or 0))/math.max(.001,t-dbg.lastLoopsAt) or 0
                        dbg.lastLoops,dbg.lastLoopsAt=loops,t
                        dbg.lines[#dbg.lines+1]=string.format("%.3f\tSTATUS\tplayers=%d tracked=%d movecards=%s fastreads/s=%.1f memory=%s probe=%s",t,#list,tracked,tostring(movesOn.Value),rate,
                            tostring(compatibleMemoryLayout()),tostring(_G.ABALayoutProbeInfo))
                        -- METERS: once per player and character, every value
                        -- object the game keeps on the Player and character (and
                        -- their Stats folders) - shows which characters have a
                        -- second mode meter and what it's called - plus what the
                        -- ESP itself read for both mode bars.
                        dbg.meters=dbg.meters or {}
                        for _,player in ipairs(list) do
                            pcall(function()
                                local character=player.Character
                                local charName=attribute(character,"LastLoadedChar") or attribute(player,"LastLoadedChar")
                                    or componentCooldown(player,"LastLoadedChar",true) or "?"
                                local key=tostring(player.Name).."/"..tostring(charName)
                                local record=records[playerKey(player)]
                                local seenKey=key..tostring(record and record.mode2Source or "")
                                if dbg.meters[seenKey] then return end
                                dbg.meters[seenKey]=true
                                local parts={}
                                local function scan(label,container)
                                    if not container then return end
                                    local ok,kids=pcall(function() return container:GetChildren() end)
                                    if not ok or type(kids)~="table" then return end
                                    local count=0
                                    for _,object in ipairs(kids) do
                                        local cok,class=pcall(function() return object.ClassName end)
                                        if cok and type(class)=="string" and class:find("Value",1,true) and count<40 then
                                            count=count+1
                                            local value
                                            if class=="DoubleConstrainedValue" or class=="IntConstrainedValue" then
                                                local ratio=constrainedCharge(object)
                                                value=ratio and string.format("%.0f%%",ratio*100) or "?"
                                            else
                                                local vok,v=pcall(function() return object.Value end)
                                                value=vok and tostring(v):sub(1,24) or "?"
                                            end
                                            parts[#parts+1]=label..tostring(object.Name).."("..(class:gsub("Value$",""))..")="..value
                                        end
                                    end
                                end
                                scan("P.",player);scan("C.",character)
                                scan("P.Stats.",child(player,"Stats"));scan("P.PlayerData.",child(player,"PlayerData"))
                                scan("P.ReplicatedStats.",child(player,"ReplicatedStats"));scan("C.Stats.",child(character,"Stats"))
                                local esp=record and string.format("mode=%s mode2=%s source=%s shown=%s",
                                    tostring(record.mode and string.format("%.2f",record.mode)),
                                    tostring(record.mode2 and string.format("%.2f",record.mode2)),
                                    tostring(record.mode2Source),tostring(record.showMode2)) or "not tracked"
                                dbg.lines[#dbg.lines+1]=string.format("%.3f\tMETERS\t%s\t%s\t%s",t,key,esp,table.concat(parts," "))
                            end)
                        end
                        pcall(writefile,"aba-cooldown-debug.txt",table.concat(dbg.lines,"\n"))
                        if t-dbg.started>90 then _G.ABACooldownDebug=nil;print("[Mode ESP] cooldown debug log done") end
                    end
                end
                for _,player in ipairs(list) do
                    if stopped or not alive then return end
                    if _G.ABATimingTick then pcall(_G.ABATimingTick) end
                    pcall(pollCooldowns)
                    local identity=playerKey(player)
                    if (identity~=me or selfOn.Value) and not isPlayerWhitelisted(player) then
                        present[identity]=true
                        local record=records[identity]
                        if not record then record={drawings={},nextRead=0,moves={}};records[identity]=record end
                        local now=tick and tick() or os.clock()
                        scanCanYield=coroutine.running();lastScanYield=tick and tick() or os.clock()
                        local success,sample=pcall(preparePlayer,player,record,now)
                        scanCanYield=false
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
        if _G.ABATimingTick then pcall(_G.ABATimingTick) end
        local sidebarOK,sidebarError=pcall(renderSidebar)
        if _G.ABATimingTick then pcall(_G.ABATimingTick) end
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
                if _G.ABATimingTick then pcall(_G.ABATimingTick) end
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
            if _G.ABATimingTick then pcall(_G.ABATimingTick) end
            pcall(pollCooldowns)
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
    task.spawn(function()
        while not stopped and alive do
            pcall(pollCooldowns)
            task.wait(.03)
        end
    end)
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

-- Configs (Settings tab): save every setting under a name, load it later,
-- and optionally load one automatically when the menu starts. Toggles start
-- off on their own; a config is how you bring your setup back.
xpcall(function() -- own function: the main scope is at Luau's 200-local limit
    local folder="hahahahahaha/configs"
    local indexFile,autoFile=folder.."/index.txt",folder.."/autoload.txt"
    local settings=window.SettingsTab
    local function fileOk() return type(writefile)=="function" and type(readfile)=="function" end
    local function readText(path)
        local ok,body=pcall(readfile,path)
        if ok and type(body)=="string" then return body end
    end
    local function cleanName(s)
        s=tostring(s or ""):gsub("[^%w%-_ ]",""):gsub("^%s+",""):gsub("%s+$","")
        return s:sub(1,40)
    end
    local function names()
        local list,seen={},{}
        for line in tostring(readText(indexFile) or ""):gmatch("[^\r\n]+") do
            local n=cleanName(line)
            if n~="" and not seen[n] then seen[n]=true;list[#list+1]=n end
        end
        return list
    end
    local function writeNames(list)
        pcall(makefolder,"hahahahahaha");pcall(makefolder,folder)
        pcall(writefile,indexFile,table.concat(list,"\n"))
    end
    local function encode(v)
        local t=type(v)
        if t=="boolean" or t=="number" then return tostring(v) end
        if t=="string" then
            return '"'..v:gsub('[%c"\\]',function(ch)
                return ({['"']='\\"',["\\"]="\\\\",["\n"]="\\n",["\t"]="\\t",["\r"]="\\r"})[ch] or ""
            end)..'"'
        end
        if t=="table" then
            local parts={}
            if #v>0 or next(v)==nil then
                for _,item in ipairs(v) do parts[#parts+1]=encode(item) end
                return "["..table.concat(parts,",").."]"
            end
            local keys={}
            for k in pairs(v) do keys[#keys+1]=tostring(k) end
            table.sort(keys)
            for _,k in ipairs(keys) do parts[#parts+1]=encode(k)..":"..encode(v[k]) end
            return "{"..table.concat(parts,",").."}"
        end
        return "null"
    end
    local function skipFlag(flag) return tostring(flag):sub(1,17)=="player_whitelist_" end
    local function snapshot()
        local data={}
        for flag,el in pairs(window.Flags or {}) do
            if not skipFlag(flag) then
                local v=el.Value
                if el.Kind=="Keybind" then v={key=v or "None"}
                elseif el.Kind=="Colorpicker" then
                    local ok,c=pcall(function() return {color={v.R,v.G,v.B}} end)
                    v=ok and c or nil
                end
                if v~=nil then data[flag]=v end
            end
        end
        return data
    end
    local function apply(data)
        local toggles={}
        local count=0
        for flag,v in pairs(data) do
            local el=window.Flags and window.Flags[flag]
            if el and not skipFlag(flag) then
                if el.Kind=="Toggle" then toggles[#toggles+1]={el,v==true}
                else
                    if el.Kind=="Keybind" and type(v)=="table" then v=v.key~="None" and v.key or nil
                    elseif el.Kind=="Colorpicker" and type(v)=="table" and type(v.color)=="table" then
                        v=Color3.new(tonumber(v.color[1]) or 0,tonumber(v.color[2]) or 0,tonumber(v.color[3]) or 0)
                    end
                    if pcall(function() el:Set(v) end) then count=count+1 end
                end
            end
        end
        -- settings first, then switch features on with them in place
        for _,pair in ipairs(toggles) do
            if pcall(function() pair[1]:Set(pair[2]) end) then count=count+1 end
        end
        return count
    end
    local function notify(title,text)
        pcall(function() window:Notify({Title=title,Content=text}) end)
    end
    local function loadConfig(name)
        local body=readText(folder.."/"..name..".json")
        if not body then return nil,"not found" end
        local ok,data=pcall(function() return game:GetService("HttpService"):JSONDecode(body) end)
        if not ok or type(data)~="table" then return nil,"file is damaged" end
        return apply(data)
    end
    if settings and fileOk() then
        local list=names()
        local auto=cleanName(readText(autoFile) or "")
        if auto~="" and not table.find(list,auto) then auto="" end
        settings:Section("Configs")
        local nameBox=settings:Textbox({Name="Config name",Placeholder="type a name, then Save"})
        local picker,autoPicker
        local function refresh(select)
            list=names()
            local options=#list>0 and list or {"None"}
            pcall(function() picker:Refresh(options,true);picker:Set(select or options[1]) end)
            local autoOptions={"None"}
            for _,n in ipairs(list) do autoOptions[#autoOptions+1]=n end
            pcall(function()
                local current=autoPicker.Value
                autoPicker:Refresh(autoOptions,true)
                if not table.find(autoOptions,current) then autoPicker:Set("None") end
            end)
        end
        settings:Button({Name="Save config",Callback=function()
            local name=cleanName(nameBox.Value)
            if name=="" then name=cleanName(picker and picker.Value) end
            if name=="" or name=="None" then notify("Config","Type a name for the config first.");return end
            pcall(makefolder,"hahahahahaha");pcall(makefolder,folder)
            local ok=pcall(writefile,folder.."/"..name..".json",encode(snapshot()))
            if not ok then notify("Config","Could not write the file.");return end
            local current=names()
            if not table.find(current,name) then current[#current+1]=name;writeNames(current) end
            refresh(name)
            notify("Config saved",name)
        end})
        picker=settings:Dropdown({Name="Saved configs",Options=#list>0 and list or {"None"},Default=list[1] or "None"})
        settings:Button({Name="Load selected config",Callback=function()
            local name=cleanName(picker.Value)
            if name=="" or name=="None" then notify("Config","No config selected.");return end
            local count,err=loadConfig(name)
            notify("Config",count and ("Loaded "..name.." ("..count.." settings)") or ("Could not load "..name..": "..tostring(err)))
        end})
        settings:Button({Name="Delete selected config",Callback=function()
            local name=cleanName(picker.Value)
            if name=="" or name=="None" then return end
            pcall(function() if delfile then delfile(folder.."/"..name..".json") end end)
            local current=names()
            for i=#current,1,-1 do if current[i]==name then table.remove(current,i) end end
            writeNames(current)
            if cleanName(readText(autoFile) or "")==name then pcall(writefile,autoFile,"") end
            refresh()
            notify("Config deleted",name)
        end})
        local autoOptions={"None"}
        for _,n in ipairs(list) do autoOptions[#autoOptions+1]=n end
        -- The "Load on start" config is your live setup: it loads when the
        -- script starts, and every change you make is saved into it
        -- automatically, so next time you get exactly what you left.
        local autoReady,lastBody=false,nil
        local function activeName()
            local v=cleanName(autoPicker and autoPicker.Value)
            if v=="" or v=="None" then return nil end
            return v
        end
        autoPicker=settings:Dropdown({Name="Load on start (auto-saves)",Options=autoOptions,Default=auto~="" and auto or "None",
            Callback=function(v)
                v=cleanName(v)
                pcall(makefolder,"hahahahahaha");pcall(makefolder,folder)
                pcall(writefile,autoFile,(v=="None") and "" or v)
                if v~="" and v~="None" then
                    -- picking it = use it now (and keep it saved from here on)
                    autoReady=false
                    local count=loadConfig(v)
                    lastBody=encode(snapshot());autoReady=true
                    notify("Config",count and ("Using "..v..": loads on start and saves your changes") or ("Could not load "..v))
                end
            end})
        -- the dropdown's own saved value must not override the file
        pcall(function() autoPicker:Set(auto~="" and auto or "None",true) end)
        local started=false
        local function startup()
            if started or not alive then return end
            started=true
            if auto~="" then
                local count=loadConfig(auto)
                if count then notify("Config","Loaded "..auto.." ("..count.." settings)")
                else notify("Config","Could not load "..auto) end
            end
            lastBody=encode(snapshot())
            autoReady=true
        end
        -- Load it right now: every tab is built by this point. (This used
        -- task.delay, which never fires in Matcha, so the config never
        -- loaded on start.) A spawned retry covers a failed first attempt.
        local ok,err=pcall(startup)
        if not ok then
            started=false
            print("[hahahahahaha] Load on start failed, retrying: "..tostring(err))
            local spawnLater=task and task.spawn
            local waitLater=task and task.wait
            if type(spawnLater)=="function" and type(waitLater)=="function" then
                spawnLater(function() waitLater(1);pcall(startup) end)
            end
        end
        -- auto-save: write the active config whenever a setting changes
        local spawnFn=task and task.spawn
        local waitFn=task and task.wait
        if type(spawnFn)=="function" and type(waitFn)=="function" then
            spawnFn(function()
                while alive do
                    waitFn(1.5)
                    local name=activeName()
                    if autoReady and name then
                        local ok,body=pcall(function() return encode(snapshot()) end)
                        if ok and body~=lastBody then
                            pcall(makefolder,"hahahahahaha");pcall(makefolder,folder)
                            if pcall(writefile,folder.."/"..name..".json",body) then lastBody=body end
                        end
                    end
                end
            end)
        end
    end
end,function(e) print("[hahahahahaha] Configs unavailable: "..tostring(e)) end)


print("[hahahahahaha] Loaded. Open Timings for Nanami, Camera Timings, Kokushibo and Miku, or Head Ride for Head Ride controls. Right Shift shows/hides the menu.")

