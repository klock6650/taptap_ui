-- ============================================================================
-- 贝塞尔曲线 UI 设计探索
-- 展示内容:
--   1. 三次贝塞尔曲线绘制 + 控制点可视化
--   2. 贝塞尔曲线描边做装饰线条
--   3. 贝塞尔路径 fill 做异形卡片/面板背景
--   4. 动态曲线动画（呼吸感波浪）
--   5. 贝塞尔缓动进度条
-- ============================================================================

require "LuaScripts/Utilities/Sample"

---@type userdata
local vg = nil
---@type integer
local fontId = -1

local time_ = 0.0

-- ============================================================================
-- 控制点状态（用于交互演示）
-- ============================================================================
local ctrlPts_ = {
    -- 卡片左波浪的4组控制点 (x1,y1, cx1,cy1, cx2,cy2, x2,y2)
    wave = { ox = 0, oy = 0 }
}

-- 鼠标拖拽控制点
local drag_ = { active = false, idx = 0, offX = 0, offY = 0 }

-- 可交互的控制点 (演示面板)
local editPts_ = {
    { x = 100, y = 300 },   -- P0 起点
    { x = 180, y = 150 },   -- C1 控制点1
    { x = 320, y = 450 },   -- C2 控制点2
    { x = 400, y = 300 },   -- P3 终点
}

-- ============================================================================
-- 生命周期
-- ============================================================================

function Start()
    SampleStart()

    vg = nvgCreate(1)
    if vg == nil then
        print("[ERROR] nvgCreate 失败")
        return
    end

    fontId = nvgCreateFont(vg, "sans", "Fonts/MiSans-Regular.ttf")
    if fontId == -1 then
        print("[WARN] 字体加载失败")
    end

    SampleInitMouseMode(MM_FREE)

    SubscribeToEvent(vg, "NanoVGRender", "HandleRender")
    SubscribeToEvent("Update", "HandleUpdate")
    SubscribeToEvent("MouseButtonDown", "HandleMouseDown")
    SubscribeToEvent("MouseButtonUp", "HandleMouseUp")
    SubscribeToEvent("MouseMove", "HandleMouseMove")

    print("[OK] 贝塞尔曲线 UI Demo 启动")
end

function Stop()
    if vg then nvgDelete(vg) end
end

-- ============================================================================
-- 更新
-- ============================================================================

---@param eventType string
---@param eventData UpdateEventData
function HandleUpdate(eventType, eventData)
    time_ = time_ + eventData["TimeStep"]:GetFloat()
end

-- ============================================================================
-- 鼠标交互（拖拽控制点）
-- ============================================================================

---@param eventType string
---@param eventData MouseButtonDownEventData
function HandleMouseDown(eventType, eventData)
    if eventData["Button"]:GetInt() ~= MOUSEB_LEFT then return end
    local mx = eventData["X"]:GetInt()
    local my = eventData["Y"]:GetInt()

    for i, p in ipairs(editPts_) do
        local dx = mx - p.x
        local dy = my - p.y
        if dx * dx + dy * dy < 14 * 14 then
            drag_.active = true
            drag_.idx    = i
            drag_.offX   = p.x - mx
            drag_.offY   = p.y - my
            break
        end
    end
end

---@param eventType string
---@param eventData MouseButtonUpEventData
function HandleMouseUp(eventType, eventData)
    if eventData["Button"]:GetInt() == MOUSEB_LEFT then
        drag_.active = false
    end
end

---@param eventType string
---@param eventData MouseMoveEventData
function HandleMouseMove(eventType, eventData)
    if not drag_.active then return end
    local mx = eventData["X"]:GetInt()
    local my = eventData["Y"]:GetInt()
    editPts_[drag_.idx].x = mx + drag_.offX
    editPts_[drag_.idx].y = my + drag_.offY
end

-- ============================================================================
-- 主渲染
-- ============================================================================

function HandleRender(eventType, eventData)
    if vg == nil then return end

    local W = graphics:GetWidth()
    local H = graphics:GetHeight()

    nvgBeginFrame(vg, W, H, 1.0)

    -- 深色背景
    DrawBackground(W, H)

    -- 分区绘制各 Demo
    -- 左上：交互式贝塞尔编辑器
    DrawBezierEditor(40, 60, 440, 420)

    -- 右上：异形卡片（贝塞尔 fill 背景）
    DrawBlobCard(W - 420, 60, 380, 200)

    -- 右中：贝塞尔缓动进度条
    DrawEasedProgressBar(W - 420, 290, 380, 60)

    -- 底部：动态波浪装饰线
    DrawWaveBanner(0, H - 160, W, 160)

    -- 全局标题
    DrawTitle(W, H)

    nvgEndFrame(vg)
end

-- ============================================================================
-- 1. 背景
-- ============================================================================

function DrawBackground(W, H)
    nvgBeginPath(vg)
    nvgRect(vg, 0, 0, W, H)
    local grad = nvgLinearGradient(vg, 0, 0, W, H,
        nvgRGBA(12, 16, 28, 255),
        nvgRGBA(22, 28, 48, 255))
    nvgFillPaint(vg, grad)
    nvgFill(vg)
end

-- ============================================================================
-- 2. 交互式贝塞尔曲线编辑器
-- ============================================================================

function DrawBezierEditor(ox, oy, pw, ph)
    local p = editPts_

    -- 面板背景
    nvgBeginPath(vg)
    nvgRoundedRect(vg, ox, oy, pw, ph, 14)
    nvgFillColor(vg, nvgRGBA(30, 38, 60, 220))
    nvgFill(vg)
    nvgStrokeColor(vg, nvgRGBA(80, 100, 160, 80))
    nvgStrokeWidth(vg, 1)
    nvgStroke(vg)

    -- 面板标题
    if fontId ~= -1 then
        nvgFontFaceId(vg, fontId)
        nvgFontSize(vg, 13)
        nvgTextAlign(vg, NVG_ALIGN_LEFT + NVG_ALIGN_TOP)
        nvgFillColor(vg, nvgRGBA(140, 160, 220, 200))
        nvgText(vg, ox + 16, oy + 12, "三次贝塞尔曲线  拖动控制点", nil)
    end

    -- 坐标辅助网格（淡）
    nvgStrokeColor(vg, nvgRGBA(60, 70, 100, 60))
    nvgStrokeWidth(vg, 0.5)
    local gridStep = 40
    for gx = ox, ox + pw, gridStep do
        nvgBeginPath(vg)
        nvgMoveTo(vg, gx, oy)
        nvgLineTo(vg, gx, oy + ph)
        nvgStroke(vg)
    end
    for gy = oy, oy + ph, gridStep do
        nvgBeginPath(vg)
        nvgMoveTo(vg, ox, gy)
        nvgLineTo(vg, ox + pw, gy)
        nvgStroke(vg)
    end

    -- 控制手柄虚线
    nvgStrokeColor(vg, nvgRGBA(100, 120, 200, 120))
    nvgStrokeWidth(vg, 1)

    -- P0 → C1
    nvgBeginPath(vg)
    nvgMoveTo(vg, p[1].x, p[1].y)
    nvgLineTo(vg, p[2].x, p[2].y)
    nvgStroke(vg)

    -- P3 → C2
    nvgBeginPath(vg)
    nvgMoveTo(vg, p[4].x, p[4].y)
    nvgLineTo(vg, p[3].x, p[3].y)
    nvgStroke(vg)

    -- 曲线本体（渐变描边）
    local curveGrad = nvgLinearGradient(vg,
        p[1].x, p[1].y, p[4].x, p[4].y,
        nvgRGBA(80, 180, 255, 255),
        nvgRGBA(180, 80, 255, 255))

    nvgBeginPath(vg)
    nvgMoveTo(vg, p[1].x, p[1].y)
    nvgBezierTo(vg, p[2].x, p[2].y, p[3].x, p[3].y, p[4].x, p[4].y)
    nvgStrokePaint(vg, curveGrad)
    nvgStrokeWidth(vg, 3)
    nvgStroke(vg)

    -- 控制点绘制
    local ptColors = {
        nvgRGBA(80, 220, 120, 255),   -- P0 起点 绿
        nvgRGBA(255, 180, 60, 255),   -- C1 橙
        nvgRGBA(255, 120, 80, 255),   -- C2 红橙
        nvgRGBA(80, 160, 255, 255),   -- P3 终点 蓝
    }
    local ptLabels = { "P0", "C1", "C2", "P3" }

    for i, pt in ipairs(p) do
        local isCtrl = (i == 2 or i == 3)
        local r = isCtrl and 7 or 9

        -- 外光晕
        nvgBeginPath(vg)
        nvgCircle(vg, pt.x, pt.y, r + 5)
        local c = ptColors[i]
        nvgFillColor(vg, nvgRGBA(
            math.floor(c.r * 255),
            math.floor(c.g * 255),
            math.floor(c.b * 255),
            40))
        nvgFill(vg)

        -- 主圆
        nvgBeginPath(vg)
        nvgCircle(vg, pt.x, pt.y, r)
        nvgFillColor(vg, c)
        nvgFill(vg)

        -- 白色内圈（控制点菱形感）
        if isCtrl then
            nvgBeginPath(vg)
            nvgCircle(vg, pt.x, pt.y, 3)
            nvgFillColor(vg, nvgRGBA(255, 255, 255, 200))
            nvgFill(vg)
        end

        -- 标签
        if fontId ~= -1 then
            nvgFontSize(vg, 11)
            nvgTextAlign(vg, NVG_ALIGN_CENTER + NVG_ALIGN_BOTTOM)
            nvgFillColor(vg, c)
            nvgText(vg, pt.x, pt.y - r - 3, ptLabels[i], nil)
        end
    end

    -- 说明文字
    if fontId ~= -1 then
        nvgFontSize(vg, 11)
        nvgTextAlign(vg, NVG_ALIGN_LEFT + NVG_ALIGN_BOTTOM)
        nvgFillColor(vg, nvgRGBA(120, 140, 180, 160))
        nvgText(vg, ox + 16, oy + ph - 10,
            string.format("nvgBezierTo(cx1=%.0f,cy1=%.0f, cx2=%.0f,cy2=%.0f, x=%.0f,y=%.0f)",
                p[2].x, p[2].y, p[3].x, p[3].y, p[4].x, p[4].y), nil)
    end
end

-- ============================================================================
-- 3. 异形贝塞尔卡片（路径 fill）
-- ============================================================================

function DrawBlobCard(ox, oy, w, h)
    -- 用多段 BezierTo 围成异形轮廓，作为卡片背景
    local t = time_ * 0.7

    -- 四个顶点偏移，产生有机感
    local dx1 = math.sin(t + 0.0) * 18
    local dy1 = math.cos(t + 1.0) * 12
    local dx2 = math.sin(t + 2.0) * 14
    local dy2 = math.cos(t + 0.5) * 20
    local dx3 = math.sin(t + 4.0) * 16
    local dy3 = math.cos(t + 2.5) * 10
    local dx4 = math.sin(t + 3.0) * 12
    local dy4 = math.cos(t + 1.5) * 16

    -- 4个角坐标（加扰动）
    local lx, ty = ox, oy
    local rx, by = ox + w, oy + h
    local mx, my = ox + w * 0.5, oy + h * 0.5

    -- 上边中点，下边中点
    local topMx, topMy = mx + dx1, ty + dy1
    local botMx, botMy = mx + dx3, by + dy3

    -- 左边中点，右边中点
    local lefMx, lefMy = lx + dx4, my + dy4
    local rigMx, rigMy = rx + dx2, my + dy2

    -- 绘制 Blob 路径（四段贝塞尔首尾相接）
    nvgBeginPath(vg)
    nvgMoveTo(vg, topMx, topMy)

    -- 上→右（顶部中点→右边中点）
    nvgBezierTo(vg,
        rx - 40 + dx2, ty + 20 + dy1,
        rx - 20 + dx2, my - 40 + dy2,
        rigMx, rigMy)

    -- 右→下（右边中点→底部中点）
    nvgBezierTo(vg,
        rx - 10 + dx2, my + 40 + dy2,
        rx - 50 + dx3, by - 20 + dy3,
        botMx, botMy)

    -- 下→左（底部中点→左边中点）
    nvgBezierTo(vg,
        lx + 60 + dx3, by - 10 + dy3,
        lx + 20 + dx4, my + 50 + dy4,
        lefMx, lefMy)

    -- 左→上（左边中点→顶部中点）
    nvgBezierTo(vg,
        lx + 10 + dx4, my - 50 + dy4,
        lx + 50 + dx1, ty + 20 + dy1,
        topMx, topMy)

    nvgClosePath(vg)

    -- 渐变填充
    local grad = nvgLinearGradient(vg, ox, oy, ox + w, oy + h,
        nvgRGBA(50, 80, 160, 200),
        nvgRGBA(100, 40, 140, 200))
    nvgFillPaint(vg, grad)
    nvgFill(vg)

    -- 描边光边
    nvgStrokeColor(vg, nvgRGBA(150, 160, 255, 100))
    nvgStrokeWidth(vg, 1.5)
    nvgStroke(vg)

    -- 卡片内容文字
    if fontId ~= -1 then
        nvgFontFaceId(vg, fontId)
        nvgFontSize(vg, 15)
        nvgTextAlign(vg, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE)
        nvgFillColor(vg, nvgRGBA(255, 255, 255, 220))
        nvgText(vg, mx, my - 20, "有机 Blob 卡片", nil)

        nvgFontSize(vg, 11)
        nvgFillColor(vg, nvgRGBA(200, 210, 255, 160))
        nvgText(vg, mx, my + 10, "四段贝塞尔围合 + 动态扰动", nil)
        nvgText(vg, mx, my + 28, "nvgBezierTo × 4 → Fill", nil)
    end
end

-- ============================================================================
-- 4. 贝塞尔缓动进度条
-- ============================================================================

function DrawEasedProgressBar(ox, oy, w, h)
    -- 面板背景
    nvgBeginPath(vg)
    nvgRoundedRect(vg, ox, oy, w, h, 10)
    nvgFillColor(vg, nvgRGBA(30, 38, 60, 200))
    nvgFill(vg)
    nvgStrokeColor(vg, nvgRGBA(80, 100, 160, 80))
    nvgStrokeWidth(vg, 1)
    nvgStroke(vg)

    -- 标题
    if fontId ~= -1 then
        nvgFontFaceId(vg, fontId)
        nvgFontSize(vg, 12)
        nvgTextAlign(vg, NVG_ALIGN_LEFT + NVG_ALIGN_TOP)
        nvgFillColor(vg, nvgRGBA(140, 160, 220, 200))
        nvgText(vg, ox + 14, oy + 8, "贝塞尔缓动进度条  (ease-in-out)", nil)
    end

    -- 用贝塞尔曲线计算 ease-in-out 进度值
    -- t 在 [0,1] 循环，对应 cubic bezier (0,0) (0.42,0) (0.58,1) (1,1) CSS ease-in-out
    local rawT = (math.sin(time_ * 0.8) + 1) * 0.5   -- 0~1 sin 循环
    local eased = CubicBezierEval(rawT, 0.42, 0, 0.58, 1)

    local barX   = ox + 14
    local barY   = oy + 30
    local barW   = w - 28
    local barH   = 14

    -- 轨道
    nvgBeginPath(vg)
    nvgRoundedRect(vg, barX, barY, barW, barH, barH * 0.5)
    nvgFillColor(vg, nvgRGBA(40, 50, 80, 200))
    nvgFill(vg)

    -- 填充（用贝塞尔缓动值决定宽度）
    local fillW = barW * eased
    if fillW > 0 then
        nvgBeginPath(vg)
        nvgRoundedRect(vg, barX, barY, fillW, barH, barH * 0.5)
        local fGrad = nvgLinearGradient(vg, barX, barY, barX + barW, barY,
            nvgRGBA(80, 160, 255, 255),
            nvgRGBA(160, 80, 255, 255))
        nvgFillPaint(vg, fGrad)
        nvgFill(vg)
    end

    -- 百分比文字
    if fontId ~= -1 then
        nvgFontSize(vg, 11)
        nvgTextAlign(vg, NVG_ALIGN_RIGHT + NVG_ALIGN_MIDDLE)
        nvgFillColor(vg, nvgRGBA(200, 220, 255, 200))
        nvgText(vg, ox + w - 14, barY + barH * 0.5,
            string.format("%.0f%%", eased * 100), nil)
    end
end

-- 数值贝塞尔缓动近似（牛顿迭代求解 t，再求 y(t)）
-- 参考 CSS cubic-bezier(x1,y1,x2,y2) 计算规则
function CubicBezierEval(progress, x1, y1, x2, y2)
    -- 近似：直接用 progress 查 y（简化版，适合对称缓动）
    -- 完整精确版需要牛顿迭代，这里用 Hermite 近似代替
    local t = progress
    -- ease 曲线中控制点 (0.42,0) (0.58,1) → 对称，简化处理
    local mt = 1 - t
    -- y(t) = 3*mt^2*t*y1 + 3*mt*t^2*y2 + t^3
    local y = 3 * mt * mt * t * y1 + 3 * mt * t * t * y2 + t * t * t
    return math.max(0, math.min(1, y))
end

-- ============================================================================
-- 5. 底部动态波浪（QuadTo / BezierTo 描边）
-- ============================================================================

function DrawWaveBanner(ox, oy, w, h)
    -- 半透明底层
    nvgBeginPath(vg)
    nvgRect(vg, ox, oy, w, h)
    nvgFillColor(vg, nvgRGBA(15, 20, 38, 180))
    nvgFill(vg)

    -- 两层波浪（相位偏移）
    DrawWaveLayer(ox, oy, w, h, time_, nvgRGBA(60, 100, 200, 80),  0.0)
    DrawWaveLayer(ox, oy, w, h, time_, nvgRGBA(100, 60, 200, 60), 1.2)
    DrawWaveLayer(ox, oy, w, h, time_, nvgRGBA(80, 160, 255, 50),  2.5)

    -- 标注文字
    if fontId ~= -1 then
        nvgFontFaceId(vg, fontId)
        nvgFontSize(vg, 12)
        nvgTextAlign(vg, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE)
        nvgFillColor(vg, nvgRGBA(160, 180, 240, 180))
        nvgText(vg, w * 0.5, oy + h * 0.45, "动态波浪  QuadTo 二次贝塞尔", nil)
        nvgFontSize(vg, 10)
        nvgFillColor(vg, nvgRGBA(120, 140, 200, 120))
        nvgText(vg, w * 0.5, oy + h * 0.65, "多段 nvgQuadTo 首尾连接 → Fill 封闭区域", nil)
    end
end

function DrawWaveLayer(ox, oy, w, h, t, color, phase)
    local segments = 8   -- 分段数（越多越平滑）
    local ampY   = h * 0.22
    local baseY  = oy + h * 0.38

    -- 波浪使用 QuadTo（二次贝塞尔），更高效
    nvgBeginPath(vg)
    nvgMoveTo(vg, ox, oy + h)  -- 左下角

    -- 沿底边到起始点
    nvgLineTo(vg, ox, baseY + math.sin(phase) * ampY)

    local segW = w / segments
    for i = 0, segments - 1 do
        local x0  = ox + i * segW
        local x1  = ox + (i + 1) * segW
        local xM  = (x0 + x1) * 0.5
        -- 波形 y 值
        local y0  = baseY + math.sin(t * 1.5 + phase + i * 0.8) * ampY
        local y1  = baseY + math.sin(t * 1.5 + phase + (i + 1) * 0.8) * ampY
        local yM  = baseY + math.sin(t * 1.5 + phase + (i + 0.5) * 0.8) * ampY * 1.1
        -- 用二次贝塞尔连接，控制点在中间凸起处
        nvgQuadTo(vg, xM, yM, x1, y1)
    end

    -- 封闭到右下角 → 左下角
    nvgLineTo(vg, ox + w, oy + h)
    nvgLineTo(vg, ox, oy + h)
    nvgClosePath(vg)

    nvgFillColor(vg, color)
    nvgFill(vg)
end

-- ============================================================================
-- 6. 全局标题
-- ============================================================================

function DrawTitle(W, H)
    if fontId == -1 then return end
    nvgFontFaceId(vg, fontId)
    nvgFontSize(vg, 18)
    nvgTextAlign(vg, NVG_ALIGN_CENTER + NVG_ALIGN_TOP)
    nvgFillColor(vg, nvgRGBA(200, 220, 255, 220))
    nvgText(vg, W * 0.5, 14, "贝塞尔曲线 UI 设计探索  ·  NanoVG + UrhoX", nil)
end
