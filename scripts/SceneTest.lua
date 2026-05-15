-- SceneTest.lua
-- 测试场景：以游戏内对话框形式预览 DialogueBox 复合 UI
-- 加载 saves/DialogueBox，按样式绘制（白色主框 + FEC65F 名字框）
-- 内矩形仅用于文本定位，不显示边框

local M = {}

---@type any
local vg_     = nil
local fontId_ = -1

---@type table
local comp_   = nil   -- 当前加载的 composite（带 fill/textColor/label）

-- 将 composite 的所有帧归一化坐标转换到屏幕坐标
-- refW/refH = designW/designH（在屏幕上铺满 targetW × targetH 区域的比例）
local function BuildAllFrames(comp, targetW, targetH, screenOX, screenOY)
    local scaleX = targetW / comp.designW
    local scaleY = targetH / comp.designH

    local result = {}
    for fi, frameData in ipairs(comp.frames) do
        local anchors = {}
        for _, a in ipairs(frameData.anchors) do
            local ax = screenOX + a.x * comp.designW * scaleX
            local ay = screenOY + a.y * comp.designH * scaleY
            anchors[#anchors + 1] = {
                x   = ax, y   = ay,
                cpi = {
                    x = screenOX + (a.x + a.cpi.dx) * comp.designW * scaleX,
                    y = screenOY + (a.y + a.cpi.dy) * comp.designH * scaleY,
                },
                cpo = {
                    x = screenOX + (a.x + a.cpo.dx) * comp.designW * scaleX,
                    y = screenOY + (a.y + a.cpo.dy) * comp.designH * scaleY,
                },
            }
        end

        local ir = {
            cx = screenOX + frameData.inner.cx * comp.designW * scaleX,
            cy = screenOY + frameData.inner.cy * comp.designH * scaleY,
            hw = frameData.inner.hw * comp.designW * scaleX,
            hh = frameData.inner.hh * comp.designH * scaleY,
        }

        result[fi] = {
            anchors   = anchors,
            inner     = ir,
            fill      = frameData.fill      or { 255, 255, 255, 230 },
            textColor = frameData.textColor or {  20,  20,  20, 220 },
            label     = frameData.label     or "",
        }
    end
    return result
end

-- 绘制单个贝塞尔帧（路径填充，不描边）
local function DrawFrame(frame)
    local anchors = frame.anchors
    local n = #anchors
    local f = frame.fill

    nvgBeginPath(vg_)
    nvgMoveTo(vg_, anchors[1].x, anchors[1].y)
    for i = 1, n do
        local cur = anchors[i]
        local nxt = anchors[(i % n) + 1]
        nvgBezierTo(vg_, cur.cpo.x, cur.cpo.y, nxt.cpi.x, nxt.cpi.y, nxt.x, nxt.y)
    end
    nvgClosePath(vg_)
    nvgFillColor(vg_, nvgRGBA(f[1], f[2], f[3], f[4]))
    nvgFill(vg_)
end

-- 绘制帧内文本（用 inner rect 作为裁剪区）
local function DrawFrameText(frame)
    local ir = frame.inner
    local tc = frame.textColor
    local label = frame.label
    if not label or label == "" then return end

    local rx = ir.cx - ir.hw
    local ry = ir.cy - ir.hh
    local rw = ir.hw * 2
    local rh = ir.hh * 2

    nvgSave(vg_)
    nvgScissor(vg_, rx, ry, rw, rh)
    nvgFontFaceId(vg_, fontId_)
    nvgFontSize(vg_, math.max(10, rh * 0.52))
    nvgFillColor(vg_, nvgRGBA(tc[1], tc[2], tc[3], tc[4]))
    nvgTextAlign(vg_, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE)
    nvgText(vg_, ir.cx, ir.cy, label)
    nvgRestore(vg_)
end

-- 绘制轻微阴影（先于所有帧绘制）
local function DrawShadow(frames, blur, color)
    -- 取第一帧路径绘制阴影
    if #frames == 0 then return end
    local f1 = frames[1]
    local anchors = f1.anchors
    local n = #anchors

    nvgBeginPath(vg_)
    nvgMoveTo(vg_, anchors[1].x, anchors[1].y)
    for i = 1, n do
        local cur = anchors[i]
        local nxt = anchors[(i % n) + 1]
        nvgBezierTo(vg_, cur.cpo.x, cur.cpo.y, nxt.cpi.x, nxt.cpi.y, nxt.x, nxt.y)
    end
    nvgClosePath(vg_)

    -- 向下偏移 + blur 模拟投影（用半透明填充代替）
    nvgFillColor(vg_, color)
    nvgFill(vg_)
end

function M.Init(vg, fontId, def)
    vg_     = vg
    fontId_ = fontId
    -- 优先加载 DialogueBox（带样式元数据）
    package.loaded["saves.DialogueBox"] = nil
    local ok, dlg = pcall(require, "saves.DialogueBox")
    if ok and dlg and dlg.frames then
        comp_ = dlg
        print("[SceneTest] 加载 DialogueBox 成功，帧数：" .. #comp_.frames)
    elseif def then
        -- 回退到传入的 FrameData（包装成最小 composite）
        if def.frames then
            comp_ = def
        else
            comp_ = {
                name    = "fallback",
                designW = def.designW,
                designH = def.designH,
                frames  = { { inner=def.inner, anchors=def.anchors,
                              fill={255,255,255,230}, textColor={30,30,60,220}, label="" } },
            }
        end
        print("[SceneTest] 回退到 FrameData")
    end
end

function M.Render(W, H)
    -- 深灰蓝背景，模拟游戏场景
    nvgBeginPath(vg_)
    nvgRect(vg_, 0, 0, W, H)
    local bgPaint = nvgLinearGradient(vg_, 0, 0, 0, H,
        nvgRGBA(28, 32, 54, 255), nvgRGBA(18, 20, 38, 255))
    nvgFillPaint(vg_, bgPaint)
    nvgFill(vg_)

    if not comp_ then return end

    -- 对话框区域：占屏幕下方约 35%，水平居中，左右留 5% 边距
    local padX   = W * 0.05
    local boxW   = W - padX * 2
    local boxH   = H * 0.35
    local boxOX  = padX
    local boxOY  = H - boxH - H * 0.04   -- 距底部留 4%

    -- 构建所有帧的屏幕坐标
    local frames = BuildAllFrames(comp_, boxW, boxH, boxOX, boxOY)

    -- 1. 绘制阴影（错位半透明填充）
    nvgTranslate(vg_, 0, 5)
    DrawShadow(frames, 0, nvgRGBA(0, 0, 0, 60))
    nvgTranslate(vg_, 0, -5)

    -- 2. 从后往前绘制各帧填充（名字框在主框之上，先画主框）
    for i = #frames, 1, -1 do
        DrawFrame(frames[i])
    end

    -- 3. 绘制各帧文本（从后往前，确保名字框文本显示在最上层）
    for i = #frames, 1, -1 do
        DrawFrameText(frames[i])
    end

    -- 底部 Hint
    nvgFontFaceId(vg_, fontId_)
    nvgFontSize(vg_, 12)
    nvgFillColor(vg_, nvgRGBA(90, 110, 150, 160))
    nvgTextAlign(vg_, NVG_ALIGN_CENTER + NVG_ALIGN_BOTTOM)
    nvgText(vg_, W * 0.5, H - 6, "[Tab] 切换到编辑器")
end

return M
