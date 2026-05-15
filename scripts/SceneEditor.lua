-- SceneEditor.lua
-- 多曲线贝塞尔帧编辑器
-- [S] 保存会话到 saves/_session.lua（下次启动自动恢复）
-- [N] / "＋"按钮 新建曲线   [Del] 删除当前帧   [R] 重载会话

local M = {}

---@type any
local vg_     = nil
local fontId_ = -1
---@type table
local def_    = nil   -- 备用：FrameData（仅在无会话时使用）

local W_ = 0
local H_ = 0
local needInit_ = true

local frames_    = {}
local activeIdx_ = 1
local drag_      = nil  -- { fi, type, idx, offX, offY }

local HANDLE_R = 6
local CTRL_R   = 4

local PALETTES = {
    { path={100,180,255}, anchor={80,210,255},  ctrl={255,190,80},  rect={255,110,110} },
    { path={100,255,170}, anchor={80,255,180},  ctrl={255,100,200}, rect={100,210,255} },
    { path={255,170,80},  anchor={255,190,100}, ctrl={80,200,255},  rect={80,255,160}  },
    { path={200,100,255}, anchor={210,120,255}, ctrl={255,210,80},  rect={255,80,180}  },
}
local function P(fi, key, alpha)
    local c = PALETTES[((fi-1) % #PALETTES)+1][key]
    return nvgRGBA(c[1], c[2], c[3], alpha or 255)
end

-- ───────────────────────────────────────────────
-- 新建默认帧（圆形）
-- ───────────────────────────────────────────────
local function NewFrame(cx, cy)
    local r    = math.min(W_, H_) * 0.16
    local n    = 12
    local hlen = r * (4/3) * math.tan(math.pi / (2*n))
    local anchors = {}
    for i = 1, n do
        local ang = (i-1)*2*math.pi/n - math.pi/2
        local ax, ay = cx + r*math.cos(ang), cy + r*math.sin(ang)
        local ta = ang + math.pi/2
        local tx, ty = math.cos(ta), math.sin(ta)
        anchors[i] = {
            x=ax, y=ay,
            cpi={x=ax-tx*hlen, y=ay-ty*hlen},
            cpo={x=ax+tx*hlen, y=ay+ty*hlen},
        }
    end
    return { anchors=anchors, rect={cx=cx, cy=cy, hw=r*0.48, hh=r*0.20} }
end

-- ───────────────────────────────────────────────
-- 从归一化数据（session 或 FrameData）转换到屏幕坐标
-- 保留样式字段 fill / textColor / label（若存在）
-- ───────────────────────────────────────────────
local function NormToScreen(normData)
    local refW  = normData.designW
    local refH  = normData.designH
    local scale = math.min(W_ * 0.88 / refW, H_ * 0.88 / refH)
    local ox    = (W_ - refW * scale) * 0.5
    local oy    = (H_ - refH * scale) * 0.5

    local result = {}
    for _, fd in ipairs(normData.frames) do
        local anchors = {}
        for _, a in ipairs(fd.anchors) do
            local ax = ox + a.x * refW * scale
            local ay = oy + a.y * refH * scale
            anchors[#anchors+1] = {
                x=ax, y=ay,
                cpi={x=ax+a.cpi.dx*refW*scale, y=ay+a.cpi.dy*refH*scale},
                cpo={x=ax+a.cpo.dx*refW*scale, y=ay+a.cpo.dy*refH*scale},
            }
        end
        result[#result+1] = {
            anchors   = anchors,
            rect      = {
                cx = ox + fd.inner.cx * refW * scale,
                cy = oy + fd.inner.cy * refH * scale,
                hw = fd.inner.hw * refW * scale,
                hh = fd.inner.hh * refH * scale,
            },
            -- 保留样式字段（命名存档专有，session 中可能没有）
            fill      = fd.fill,
            textColor = fd.textColor,
            label     = fd.label,
        }
    end
    return result
end

-- ───────────────────────────────────────────────
-- 从 FrameData（单帧格式）包装成 session 格式
-- ───────────────────────────────────────────────
local function WrapDef(def)
    return {
        designW = def.designW,
        designH = def.designH,
        frames  = { { inner=def.inner, anchors=def.anchors } },
    }
end

-- ───────────────────────────────────────────────
-- 初始化：优先加载 _session（几何），样式从 DialogueBox 补充
-- ───────────────────────────────────────────────
local function InitEditor()
    -- 加载几何（session）
    package.loaded["saves._session"] = nil
    local ok, session = pcall(require, "saves._session")
    if ok and session and session.frames then
        frames_ = NormToScreen(session)
        print(string.format("[editor] 恢复会话 (%d 帧)", #frames_))
    else
        frames_ = NormToScreen(WrapDef(def_))
        print("[editor] 加载默认 FrameData")
    end

    -- 补充样式（若 _session 无样式，从 DialogueBox 读取）
    package.loaded["saves.DialogueBox"] = nil
    local styleOk, dlg = pcall(require, "saves.DialogueBox")
    if styleOk and dlg and dlg.frames then
        for i, frame in ipairs(frames_) do
            if not frame.fill and dlg.frames[i] then
                frame.fill      = dlg.frames[i].fill
                frame.textColor = dlg.frames[i].textColor
                frame.label     = dlg.frames[i].label
            end
        end
    end

    activeIdx_ = 1
    drag_      = nil
end

-- ───────────────────────────────────────────────
-- 保存会话到 saves/_session.lua
-- ───────────────────────────────────────────────
local function SaveSession()
    local lines = { "return {" }
    lines[#lines+1] = string.format("  designW=%d, designH=%d,", W_, H_)
    lines[#lines+1] = "  frames={"
    for _, frame in ipairs(frames_) do
        local r = frame.rect
        lines[#lines+1] = "    {"
        lines[#lines+1] = string.format(
            "      inner={cx=%.7f,cy=%.7f,hw=%.7f,hh=%.7f},",
            r.cx/W_, r.cy/H_, r.hw/W_, r.hh/H_)
        lines[#lines+1] = "      anchors={"
        for _, a in ipairs(frame.anchors) do
            lines[#lines+1] = string.format(
                "        {x=%.7f,y=%.7f,cpi={dx=%.7f,dy=%.7f},cpo={dx=%.7f,dy=%.7f}},",
                a.x/W_, a.y/H_,
                (a.cpi.x-a.x)/W_, (a.cpi.y-a.y)/H_,
                (a.cpo.x-a.x)/W_, (a.cpo.y-a.y)/H_)
        end
        lines[#lines+1] = "      },"
        lines[#lines+1] = "    },"
    end
    lines[#lines+1] = "  },"
    lines[#lines+1] = "}"
    local content = table.concat(lines, "\n")

    local file = File("/workspace/scripts/saves/_session.lua", FILE_WRITE)
    if file then
        file:WriteString(content)
        file:Close()
        print("[editor] 会话已保存 ✓  (saves/_session.lua)")
    else
        print("[editor] 写入会话失败，仅输出到日志")
    end
    -- 同时输出完整可读日志
    local logLines = { "=== CompositeFrameDef ===" }
    logLines[#logLines+1] = string.format("designW = %d,  designH = %d", W_, H_)
    logLines[#logLines+1] = string.format("frames  = %d", #frames_)
    for fi, frame in ipairs(frames_) do
        local r = frame.rect
        logLines[#logLines+1] = string.format("-- [Frame %d]", fi)
        logLines[#logLines+1] = string.format(
            "inner = {cx=%.5f, cy=%.5f, hw=%.5f, hh=%.5f}",
            r.cx/W_, r.cy/H_, r.hw/W_, r.hh/H_)
        logLines[#logLines+1] = "anchors = {"
        for _, a in ipairs(frame.anchors) do
            logLines[#logLines+1] = string.format(
                "  {x=%.5f,y=%.5f, cpi={dx=%8.5f,dy=%8.5f}, cpo={dx=%8.5f,dy=%8.5f}},",
                a.x/W_, a.y/H_,
                (a.cpi.x-a.x)/W_, (a.cpi.y-a.y)/H_,
                (a.cpo.x-a.x)/W_, (a.cpo.y-a.y)/H_)
        end
        logLines[#logLines+1] = "}"
    end
    logLines[#logLines+1] = "=== END ==="
    print(table.concat(logLines, "\n"))
end

-- ───────────────────────────────────────────────
-- 导出命名存档（[E] 键）
-- 在日志中打印完整的 saves/XXX.lua 代码块，可直接复制粘贴
-- ───────────────────────────────────────────────
local DEFAULT_FILLS = {
    { fill={100,180,255,230}, textColor={20,40,80,220},   label="Frame 1" },
    { fill={100,255,170,230}, textColor={20,70,40,220},   label="Frame 2" },
    { fill={255,170,80, 230}, textColor={80,40,10,220},   label="Frame 3" },
    { fill={200,100,255,230}, textColor={50,10,80,220},   label="Frame 4" },
}
local function ExportNamedSave(name)
    name = name or "MyUI"
    local lines = {}
    local function L(s) lines[#lines+1] = s end

    L("-- saves/" .. name .. ".lua")
    L("-- 由 BezierFrame 编辑器导出")
    L("-- 目标项目用法：")
    L("--   local BezierFrame = require \"BezierFrame\"")
    L("--   local comp = require \"saves." .. name .. "\"")
    L("--   BezierFrame.SetFont(vg, fontId)    -- Start() 中调用一次")
    L("--   BezierFrame.Draw(vg, comp, x, y, w, h)  -- Render 中调用")
    L("return {")
    L(string.format("    name    = %q,", name))
    L(string.format("    designW = %d,", W_))
    L(string.format("    designH = %d,", H_))
    L("    frames  = {")

    for fi, frame in ipairs(frames_) do
        local r  = frame.rect
        local df = DEFAULT_FILLS[((fi-1) % #DEFAULT_FILLS) + 1]
        local fl = frame.fill      or df.fill
        local tc = frame.textColor or df.textColor
        local lb = frame.label     or df.label

        L("        {")
        L(string.format("            fill      = { %d, %d, %d, %d },",
            fl[1], fl[2], fl[3], fl[4]))
        L(string.format("            textColor = { %d, %d, %d, %d },",
            tc[1], tc[2], tc[3], tc[4]))
        L(string.format("            label     = %q,", lb))
        L(string.format(
            "            inner   = { cx=%.7f, cy=%.7f, hw=%.7f, hh=%.7f },",
            r.cx/W_, r.cy/H_, r.hw/W_, r.hh/H_))
        L("            anchors = {")
        for _, a in ipairs(frame.anchors) do
            L(string.format(
                "                { x=%.7f, y=%.7f,"
                .. " cpi={dx=%.7f,dy=%.7f}, cpo={dx=%.7f,dy=%.7f} },",
                a.x/W_, a.y/H_,
                (a.cpi.x-a.x)/W_, (a.cpi.y-a.y)/H_,
                (a.cpo.x-a.x)/W_, (a.cpo.y-a.y)/H_))
        end
        L("            },")
        L("        },")
    end

    L("    },")
    L("}")

    local content = table.concat(lines, "\n")
    local sep = string.rep("─", 56)
    print("\n┌" .. sep)
    print("│  EXPORT: saves/" .. name .. ".lua")
    print("│  复制下方代码块到目标项目的 scripts/saves/" .. name .. ".lua")
    print("├" .. sep)
    print(content)
    print("└" .. sep .. "\n")
end

-- ───────────────────────────────────────────────
-- 绘制单个帧
-- ───────────────────────────────────────────────
local function DrawOneFrame(fi, frame, isActive)
    local anchors = frame.anchors
    local rect    = frame.rect
    local n       = #anchors
    local fade    = isActive and 1.0 or 0.28

    if isActive then
        for _, a in ipairs(anchors) do
            nvgBeginPath(vg_)
            nvgMoveTo(vg_, a.cpi.x, a.cpi.y)
            nvgLineTo(vg_, a.x,     a.y    )
            nvgLineTo(vg_, a.cpo.x, a.cpo.y)
            nvgStrokeColor(vg_, P(fi, "path", 85))
            nvgStrokeWidth(vg_, 1)
            nvgStroke(vg_)
        end
    end

    nvgBeginPath(vg_)
    nvgMoveTo(vg_, anchors[1].x, anchors[1].y)
    for i = 1, n do
        local cur = anchors[i]
        local nxt = anchors[(i % n)+1]
        nvgBezierTo(vg_, cur.cpo.x, cur.cpo.y, nxt.cpi.x, nxt.cpi.y, nxt.x, nxt.y)
    end
    nvgClosePath(vg_)
    nvgFillColor(vg_, P(fi, "path", isActive and 28 or 10))
    nvgFill(vg_)
    nvgStrokeColor(vg_, P(fi, "path", math.floor(fade*215)))
    nvgStrokeWidth(vg_, isActive and 1.8 or 1.0)
    nvgStroke(vg_)

    nvgBeginPath(vg_)
    nvgRect(vg_, rect.cx-rect.hw, rect.cy-rect.hh, rect.hw*2, rect.hh*2)
    nvgStrokeColor(vg_, P(fi, "rect", math.floor(fade*170)))
    nvgStrokeWidth(vg_, 1.2)
    nvgStroke(vg_)

    -- 帧编号标签
    local topY, topX = anchors[1].y, anchors[1].x
    for _, a in ipairs(anchors) do
        if a.y < topY then topY=a.y; topX=a.x end
    end
    nvgFontFaceId(vg_, fontId_)
    nvgFontSize(vg_, 11)
    nvgFillColor(vg_, P(fi, "path", math.floor(fade*165)))
    nvgTextAlign(vg_, NVG_ALIGN_CENTER + NVG_ALIGN_BOTTOM)
    nvgText(vg_, topX, topY-5, string.format("F%d", fi))

    if not isActive then return end

    for _, a in ipairs(anchors) do
        for _, cp in ipairs({a.cpi, a.cpo}) do
            nvgBeginPath(vg_)
            nvgCircle(vg_, cp.x, cp.y, CTRL_R)
            nvgFillColor(vg_, P(fi, "ctrl", 210))
            nvgFill(vg_)
        end
    end
    for _, a in ipairs(anchors) do
        nvgBeginPath(vg_)
        nvgCircle(vg_, a.x, a.y, HANDLE_R)
        nvgFillColor(vg_, P(fi, "anchor", 235))
        nvgFill(vg_)
        nvgStrokeColor(vg_, nvgRGBA(15, 20, 35, 150))
        nvgStrokeWidth(vg_, 1)
        nvgStroke(vg_)
    end
    local rhl = {
        {x=rect.cx,           y=rect.cy,           col=P(fi,"rect",235)},
        {x=rect.cx+rect.hw,   y=rect.cy,           col=P(fi,"ctrl",220)},
        {x=rect.cx,           y=rect.cy+rect.hh,   col=P(fi,"ctrl",220)},
    }
    for _, h in ipairs(rhl) do
        nvgBeginPath(vg_)
        nvgCircle(vg_, h.x, h.y, HANDLE_R)
        nvgFillColor(vg_, h.col)
        nvgFill(vg_)
        nvgStrokeColor(vg_, nvgRGBA(15, 20, 35, 150))
        nvgStrokeWidth(vg_, 1)
        nvgStroke(vg_)
    end
end

-- ───────────────────────────────────────────────
-- 顶部 Tab 栏
-- ───────────────────────────────────────────────
local TAB_W=64; local TAB_H=26; local TAB_X0=10; local TAB_Y0=10

local function DrawTabs()
    for i = 1, #frames_ do
        local tx    = TAB_X0 + (i-1)*(TAB_W+4)
        local isAct = (i == activeIdx_)
        local c     = PALETTES[((i-1)%#PALETTES)+1].path

        nvgBeginPath(vg_)
        nvgRoundedRect(vg_, tx, TAB_Y0, TAB_W, TAB_H, 5)
        nvgFillColor(vg_, nvgRGBA(c[1],c[2],c[3], isAct and 50 or 0))
        nvgFill(vg_)
        nvgStrokeColor(vg_, nvgRGBA(c[1],c[2],c[3], isAct and 185 or 55))
        nvgStrokeWidth(vg_, 1)
        nvgStroke(vg_)
        if isAct then
            nvgBeginPath(vg_)
            nvgMoveTo(vg_, tx+5,      TAB_Y0+TAB_H)
            nvgLineTo(vg_, tx+TAB_W-5,TAB_Y0+TAB_H)
            nvgStrokeColor(vg_, nvgRGBA(c[1],c[2],c[3], 225))
            nvgStrokeWidth(vg_, 2)
            nvgStroke(vg_)
        end
        nvgFontFaceId(vg_, fontId_)
        nvgFontSize(vg_, 12)
        nvgFillColor(vg_, nvgRGBA(c[1],c[2],c[3], isAct and 240 or 105))
        nvgTextAlign(vg_, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE)
        nvgText(vg_, tx+TAB_W*0.5, TAB_Y0+TAB_H*0.5, string.format("Frame %d", i))
    end

    local px = TAB_X0 + #frames_*(TAB_W+4)
    nvgBeginPath(vg_)
    nvgRoundedRect(vg_, px, TAB_Y0, TAB_H, TAB_H, 5)
    nvgFillColor(vg_, nvgRGBA(30, 40, 65, 220))
    nvgFill(vg_)
    nvgStrokeColor(vg_, nvgRGBA(100, 150, 220, 130))
    nvgStrokeWidth(vg_, 1)
    nvgStroke(vg_)
    nvgFontFaceId(vg_, fontId_)
    nvgFontSize(vg_, 18)
    nvgFillColor(vg_, nvgRGBA(120, 180, 255, 210))
    nvgTextAlign(vg_, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE)
    nvgText(vg_, px+TAB_H*0.5, TAB_Y0+TAB_H*0.5, "+")
end

local function DrawHUD()
    nvgBeginPath(vg_)
    nvgRect(vg_, 0, H_-28, W_, 28)
    nvgFillColor(vg_, nvgRGBA(10,14,22,190))
    nvgFill(vg_)
    nvgFontFaceId(vg_, fontId_)
    nvgFontSize(vg_, 12)
    nvgFillColor(vg_, nvgRGBA(95, 125, 170, 185))
    nvgTextAlign(vg_, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE)
    nvgText(vg_, W_*0.5, H_-14,
        "[N] 新建    [Del] 删除    [S] 保存    [E] 导出代码    [R] 重载    [Tab] 测试场景")
end

-- ───────────────────────────────────────────────
-- 命中检测
-- ───────────────────────────────────────────────
local function HitFrame(fi, mx, my)
    local f=frames_[fi]; local anchors=f.anchors; local rect=f.rect
    for i, a in ipairs(anchors) do
        local dx,dy = mx-a.cpi.x, my-a.cpi.y
        if dx*dx+dy*dy<=(CTRL_R+4)^2 then return {fi=fi,type="cpi",idx=i,offX=dx,offY=dy} end
        dx,dy = mx-a.cpo.x, my-a.cpo.y
        if dx*dx+dy*dy<=(CTRL_R+4)^2 then return {fi=fi,type="cpo",idx=i,offX=dx,offY=dy} end
    end
    for i, a in ipairs(anchors) do
        local dx,dy = mx-a.x, my-a.y
        if dx*dx+dy*dy<=(HANDLE_R+4)^2 then return {fi=fi,type="anchor",idx=i,offX=dx,offY=dy} end
    end
    local rhl = {
        {type="rect_c", x=rect.cx,          y=rect.cy          },
        {type="rect_r", x=rect.cx+rect.hw,  y=rect.cy          },
        {type="rect_b", x=rect.cx,          y=rect.cy+rect.hh  },
    }
    for _, rh in ipairs(rhl) do
        local dx,dy = mx-rh.x, my-rh.y
        if dx*dx+dy*dy<=(HANDLE_R+4)^2 then return {fi=fi,type=rh.type,offX=dx,offY=dy} end
    end
    return nil
end

local function HitTest(mx, my)
    local hit = HitFrame(activeIdx_, mx, my)
    if hit then return hit end
    for fi=1,#frames_ do
        if fi ~= activeIdx_ then
            hit = HitFrame(fi, mx, my)
            if hit then return hit end
        end
    end
    return nil
end

local function HitTab(mx, my)
    if my<TAB_Y0 or my>TAB_Y0+TAB_H then return nil end
    for i=1,#frames_ do
        local tx = TAB_X0+(i-1)*(TAB_W+4)
        if mx>=tx and mx<=tx+TAB_W then return i end
    end
    return nil
end

local function HitAddBtn(mx, my)
    local px = TAB_X0+#frames_*(TAB_W+4)
    return mx>=px and mx<=px+TAB_H and my>=TAB_Y0 and my<=TAB_Y0+TAB_H
end

local function AddNewFrame()
    local off = (#frames_)*28
    local cx = W_*0.5 + off%(W_*0.3) - W_*0.15
    local cy = H_*0.5 + math.floor(off/(W_*0.3))*30 - 15
    frames_[#frames_+1] = NewFrame(cx, cy)
    activeIdx_ = #frames_
end

-- ───────────────────────────────────────────────
-- 公开接口
-- ───────────────────────────────────────────────
function M.Init(vg, fontId, def)
    vg_=vg; fontId_=fontId; def_=def; needInit_=true
end

function M.Render(W, H)
    W_=W; H_=H
    if needInit_ then InitEditor(); needInit_=false end

    nvgBeginPath(vg_)
    nvgRect(vg_, 0, 0, W, H)
    nvgFillColor(vg_, nvgRGBA(12, 15, 26, 255))
    nvgFill(vg_)

    for fi=1,#frames_ do
        if fi ~= activeIdx_ then DrawOneFrame(fi, frames_[fi], false) end
    end
    DrawOneFrame(activeIdx_, frames_[activeIdx_], true)
    DrawTabs()
    DrawHUD()
end

function M.OnMouseDown(mx, my, button)
    if button ~= MOUSEB_LEFT then return end
    if HitAddBtn(mx, my) then AddNewFrame(); return end
    local ti = HitTab(mx, my)
    if ti then activeIdx_=ti; return end
    drag_ = HitTest(mx, my)
    if drag_ then activeIdx_=drag_.fi end
end

function M.OnMouseUp(mx, my, button)
    if button ~= MOUSEB_LEFT then return end
    drag_ = nil
end

function M.OnMouseMove(mx, my, dx, dy)
    if not drag_ then return end
    local frame = frames_[drag_.fi]; if not frame then return end
    local tx, ty = mx-drag_.offX, my-drag_.offY
    local t = drag_.type
    if t=="anchor" then
        local a=frame.anchors[drag_.idx]
        local mx2,my2 = tx-a.x, ty-a.y
        a.x=tx; a.y=ty; a.cpi.x=a.cpi.x+mx2; a.cpi.y=a.cpi.y+my2
        a.cpo.x=a.cpo.x+mx2; a.cpo.y=a.cpo.y+my2
    elseif t=="cpi" then
        local a=frame.anchors[drag_.idx]; a.cpi.x=tx; a.cpi.y=ty
    elseif t=="cpo" then
        local a=frame.anchors[drag_.idx]; a.cpo.x=tx; a.cpo.y=ty
    elseif t=="rect_c" then frame.rect.cx=tx; frame.rect.cy=ty
    elseif t=="rect_r" then frame.rect.hw=math.max(10,tx-frame.rect.cx)
    elseif t=="rect_b" then frame.rect.hh=math.max(6, ty-frame.rect.cy)
    end
end

function M.OnKeyDown(key)
    if key==KEY_S then
        SaveSession()
    elseif key==KEY_E then
        -- 导出当前 composite 为命名存档代码块（日志可复制）
        ExportNamedSave("DialogueBox")
    elseif key==KEY_R then
        needInit_=true
    elseif key==KEY_N then
        AddNewFrame()
    elseif key==KEY_DELETE or key==KEY_BACKSPACE then
        if #frames_>1 then table.remove(frames_, activeIdx_); activeIdx_=math.min(activeIdx_,#frames_) end
    end
end

return M
