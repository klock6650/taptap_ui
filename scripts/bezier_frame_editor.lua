-- ============================================================================
-- 贝塞尔 UI 框架编辑器
-- 12个顶点 + 每顶点左右2个切线控制点 + 内矩形（中心/宽/高拖拽）
-- 操作：拖拽任意点调整形状
-- [S] 输出 FrameDef 数据到日志  [R] 重置为初始圆形
-- ============================================================================

require "LuaScripts/Utilities/Sample"

---@type userdata
local vg       = nil
local fontId   = -1
local time_    = 0.0
local W_, H_   = 800, 600
local needInit = true

-- ============================================================================
-- 常量
-- ============================================================================

local NUM_ANCHORS = 12
local R_ANCHOR    = 9    -- 顶点点击半径
local R_CTRL      = 6    -- 控制点点击半径
local R_RECT      = 8    -- 矩形控制点点击半径

-- ============================================================================
-- 数据结构
-- anchors_[i] = { x, y,
--                 cpi = {x, y},   -- incoming 切线控制点（曲线进入该顶点前）
--                 cpo = {x, y} }  -- outgoing 切线控制点（曲线离开该顶点后）
-- rect_ = { cx, cy, hw, hh }  中心 + 半宽 + 半高
-- ============================================================================

---@type table[]
local anchors_ = {}
local rect_    = { cx = 0, cy = 0, hw = 120, hh = 80 }

-- ============================================================================
-- 拖拽状态
-- item = { type = "anchor"|"cpi"|"cpo"|"rect_c"|"rect_r"|"rect_b", idx = i }
-- ============================================================================

local drag_  = { active = false, item = nil, prevX = 0, prevY = 0 }
local hover_ = nil  -- 当前悬停的 item

-- 提示消息
local msgTimer_ = 0.0

-- ============================================================================
-- 生命周期
-- ============================================================================

function Start()
    SampleStart()
    vg = nvgCreate(1)
    if vg == nil then print("[ERROR] nvgCreate 失败"); return end
    fontId = nvgCreateFont(vg, "sans", "Fonts/MiSans-Regular.ttf")
    SampleInitMouseMode(MM_FREE)

    SubscribeToEvent(vg,  "NanoVGRender",   "HandleRender")
    SubscribeToEvent("Update",              "HandleUpdate")
    SubscribeToEvent("MouseButtonDown",     "HandleMouseDown")
    SubscribeToEvent("MouseButtonUp",       "HandleMouseUp")
    SubscribeToEvent("MouseMove",           "HandleMouseMove")
    SubscribeToEvent("KeyDown",             "HandleKeyDown")
end

function Stop()
    if vg then nvgDelete(vg) end
end

-- ============================================================================
-- 初始化：12个顶点均匀分布在圆上，切线平滑
-- ============================================================================

function InitPoints()
    local cx = W_ * 0.5
    local cy = H_ * 0.5

    -- 贝塞尔近似圆的最优手柄长度公式：(4/3)*tan(π/(2N))
    local r    = math.min(W_, H_) * 0.36
    local hlen = r * (4 / 3) * math.tan(math.pi / (2 * NUM_ANCHORS))

    anchors_ = {}
    for i = 1, NUM_ANCHORS do
        local angle = (i - 1) / NUM_ANCHORS * math.pi * 2 - math.pi * 0.5
        local ax = cx + r * math.cos(angle)
        local ay = cy + r * math.sin(angle)
        -- 切线方向（垂直于半径方向）
        local tx = -math.sin(angle)
        local ty =  math.cos(angle)
        anchors_[i] = {
            x   = ax,
            y   = ay,
            cpi = { x = ax - tx * hlen, y = ay - ty * hlen },
            cpo = { x = ax + tx * hlen, y = ay + ty * hlen },
        }
    end

    rect_ = { cx = cx, cy = cy, hw = r * 0.45, hh = r * 0.35 }
    print("[OK] 初始化完成：半径=" .. math.floor(r) ..
          "  手柄长度=" .. string.format("%.1f", hlen))
end

-- ============================================================================
-- Update
-- ============================================================================

---@param eventType string
---@param eventData UpdateEventData
function HandleUpdate(eventType, eventData)
    local dt = eventData["TimeStep"]:GetFloat()
    time_ = time_ + dt
    if msgTimer_ > 0 then msgTimer_ = msgTimer_ - dt end

    -- 等第一帧拿到真实分辨率再初始化
    if needInit then
        W_ = graphics:GetWidth()
        H_ = graphics:GetHeight()
        if W_ > 100 then
            InitPoints()
            needInit = false
        end
    end
end

-- ============================================================================
-- 工具函数
-- ============================================================================

local function dist2(ax, ay, bx, by)
    return (ax - bx) ^ 2 + (ay - by) ^ 2
end

-- 矩形控制点：c=中心移动  r=右边调宽  b=下边调高
local function getRectHandles()
    return {
        c = { x = rect_.cx,              y = rect_.cy              },
        r = { x = rect_.cx + rect_.hw,   y = rect_.cy              },
        b = { x = rect_.cx,              y = rect_.cy + rect_.hh   },
    }
end

-- 碰撞检测，优先级：控制点 > 顶点 > 矩形控制点
local function hitTest(mx, my)
    for i, a in ipairs(anchors_) do
        if dist2(mx, my, a.cpi.x, a.cpi.y) < R_CTRL ^ 2 then
            return { type = "cpi", idx = i }
        end
        if dist2(mx, my, a.cpo.x, a.cpo.y) < R_CTRL ^ 2 then
            return { type = "cpo", idx = i }
        end
    end
    for i, a in ipairs(anchors_) do
        if dist2(mx, my, a.x, a.y) < R_ANCHOR ^ 2 then
            return { type = "anchor", idx = i }
        end
    end
    local handles = getRectHandles()
    for k, h in pairs(handles) do
        if dist2(mx, my, h.x, h.y) < R_RECT ^ 2 then
            return { type = "rect_" .. k }
        end
    end
    return nil
end

-- ============================================================================
-- 鼠标事件
-- ============================================================================

---@param eventType string
---@param eventData MouseButtonDownEventData
function HandleMouseDown(eventType, eventData)
    if eventData["Button"]:GetInt() ~= MOUSEB_LEFT then return end
    local mx = eventData["X"]:GetInt()
    local my = eventData["Y"]:GetInt()
    local item = hitTest(mx, my)
    if item then
        drag_ = { active = true, item = item, prevX = mx, prevY = my }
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
    local mx = eventData["X"]:GetInt()
    local my = eventData["Y"]:GetInt()
    hover_ = hitTest(mx, my)

    if not drag_.active then return end

    local dx = mx - drag_.prevX
    local dy = my - drag_.prevY
    drag_.prevX = mx
    drag_.prevY = my

    local t = drag_.item
    if t.type == "anchor" then
        -- 顶点平移，同步移动两个控制点
        local a = anchors_[t.idx]
        a.x     = a.x     + dx;  a.y     = a.y     + dy
        a.cpi.x = a.cpi.x + dx;  a.cpi.y = a.cpi.y + dy
        a.cpo.x = a.cpo.x + dx;  a.cpo.y = a.cpo.y + dy

    elseif t.type == "cpi" then
        local a = anchors_[t.idx]
        a.cpi.x = a.cpi.x + dx;  a.cpi.y = a.cpi.y + dy

    elseif t.type == "cpo" then
        local a = anchors_[t.idx]
        a.cpo.x = a.cpo.x + dx;  a.cpo.y = a.cpo.y + dy

    elseif t.type == "rect_c" then
        rect_.cx = rect_.cx + dx;  rect_.cy = rect_.cy + dy

    elseif t.type == "rect_r" then
        rect_.hw = math.max(20, rect_.hw + dx)

    elseif t.type == "rect_b" then
        rect_.hh = math.max(20, rect_.hh + dy)
    end
end

-- ============================================================================
-- 键盘：S=输出数据  R=重置
-- ============================================================================

---@param eventType string
---@param eventData KeyDownEventData
function HandleKeyDown(eventType, eventData)
    local key = eventData["Key"]:GetInt()
    if key == KEY_S then
        OutputFrameDef()
    elseif key == KEY_R then
        InitPoints()
        msgTimer_ = 2.0
        print("[重置] 已恢复为初始圆形")
    end
end

-- 输出 FrameDef（坐标归一化到 [0,1]，控制点存为相对顶点的偏移量）
function OutputFrameDef()
    local lines = {
        "-- ================================================",
        "-- FrameDef：可直接用于 ScaleFrame() 的 UI 框架定义",
        string.format("-- 设计画布: %d × %d", W_, H_),
        "-- ================================================",
        "local FrameDef = {",
        string.format("    designW = %d,  designH = %d,", W_, H_),
        "    -- 内矩形（归一化坐标，中心 + 半宽高）",
        "    inner = {",
        string.format("        cx = %.5f,  cy = %.5f,", rect_.cx / W_, rect_.cy / H_),
        string.format("        hw = %.5f,  hh = %.5f,", rect_.hw / W_, rect_.hh / H_),
        "    },",
        "    -- 12个顶点（归一化坐标）+ 切线控制点（相对顶点的偏移量）",
        "    -- cpi = incoming 切线，cpo = outgoing 切线",
        "    anchors = {",
    }
    for i, a in ipairs(anchors_) do
        table.insert(lines, string.format(
            "        {x=%7.5f, y=%7.5f, cpi={dx=%8.5f, dy=%8.5f}, cpo={dx=%8.5f, dy=%8.5f}},",
            a.x / W_, a.y / H_,
            (a.cpi.x - a.x) / W_, (a.cpi.y - a.y) / H_,
            (a.cpo.x - a.x) / W_, (a.cpo.y - a.y) / H_))
    end
    table.insert(lines, "    },")
    table.insert(lines, "}")

    print(table.concat(lines, "\n"))
    msgTimer_ = 3.0
    print("\n[S] FrameDef 已输出，共 " .. NUM_ANCHORS .. " 个顶点")
end

-- ============================================================================
-- 渲染
-- ============================================================================

function HandleRender(eventType, eventData)
    if vg == nil or needInit then return end
    W_ = graphics:GetWidth()
    H_ = graphics:GetHeight()

    nvgBeginFrame(vg, W_, H_, 1.0)

    DrawBackground()
    DrawBezierShape()
    DrawInnerRect()
    DrawHandles()
    DrawHUD()

    nvgEndFrame(vg)
end

function DrawBackground()
    nvgBeginPath(vg)
    nvgRect(vg, 0, 0, W_, H_)
    nvgFillColor(vg, nvgRGBA(14, 18, 30, 255))
    nvgFill(vg)
end

-- 封闭贝塞尔路径
function DrawBezierShape()
    if #anchors_ < 2 then return end

    nvgBeginPath(vg)
    nvgMoveTo(vg, anchors_[1].x, anchors_[1].y)
    for i = 1, NUM_ANCHORS do
        local a0 = anchors_[i]
        local a1 = anchors_[i % NUM_ANCHORS + 1]
        nvgBezierTo(vg, a0.cpo.x, a0.cpo.y, a1.cpi.x, a1.cpi.y, a1.x, a1.y)
    end
    nvgClosePath(vg)

    -- 半透明填充（方便判断形状内外）
    nvgFillColor(vg, nvgRGBA(50, 90, 160, 45))
    nvgFill(vg)

    -- 描边
    nvgStrokeColor(vg, nvgRGBA(100, 160, 255, 220))
    nvgStrokeWidth(vg, 2.0)
    nvgStroke(vg)
end

-- 内矩形 + 3个控制点
function DrawInnerRect()
    local x = rect_.cx - rect_.hw
    local y = rect_.cy - rect_.hh
    local w = rect_.hw * 2
    local h = rect_.hh * 2

    -- 矩形轮廓
    nvgBeginPath(vg)
    nvgRect(vg, x, y, w, h)
    nvgStrokeColor(vg, nvgRGBA(60, 210, 150, 160))
    nvgStrokeWidth(vg, 1.5)
    nvgStroke(vg)

    -- 四角标记
    local cs = 7
    nvgStrokeColor(vg, nvgRGBA(60, 210, 150, 220))
    nvgStrokeWidth(vg, 2)
    for _, c in ipairs({ {x, y}, {x+w, y}, {x+w, y+h}, {x, y+h} }) do
        local cx2, cy2 = c[1], c[2]
        local sx = (cx2 == x) and 1 or -1
        local sy = (cy2 == y) and 1 or -1
        nvgBeginPath(vg)
        nvgMoveTo(vg, cx2 + sx * cs, cy2)
        nvgLineTo(vg, cx2,           cy2)
        nvgLineTo(vg, cx2,           cy2 + sy * cs)
        nvgStroke(vg)
    end

    -- 3个控制点
    local handles = getRectHandles()
    for k, hpt in pairs(handles) do
        local isHov = hover_ and hover_.type == "rect_" .. k
        local hr    = isHov and R_RECT + 3 or R_RECT
        nvgBeginPath(vg)
        nvgCircle(vg, hpt.x, hpt.y, hr)
        nvgFillColor(vg, isHov and nvgRGBA(80, 255, 180, 255) or nvgRGBA(50, 200, 130, 200))
        nvgFill(vg)
        nvgStrokeColor(vg, nvgRGBA(220, 255, 230, 160))
        nvgStrokeWidth(vg, 1.5)
        nvgStroke(vg)
    end

    -- 尺寸标注
    if fontId ~= -1 then
        nvgFontFaceId(vg, fontId)
        nvgFontSize(vg, 10)
        nvgFillColor(vg, nvgRGBA(60, 210, 150, 160))
        nvgTextAlign(vg, NVG_ALIGN_LEFT + NVG_ALIGN_MIDDLE)
        local rh = handles.r
        nvgText(vg, rh.x + 12, rh.y, string.format("w = %.0f", w), nil)
        nvgTextAlign(vg, NVG_ALIGN_CENTER + NVG_ALIGN_TOP)
        local bh = handles.b
        nvgText(vg, bh.x, bh.y + 10, string.format("h = %.0f", h), nil)
    end
end

-- 顶点 + 切线手柄
function DrawHandles()
    for i, a in ipairs(anchors_) do
        -- 手柄连线
        nvgStrokeWidth(vg, 1.0)
        nvgStrokeColor(vg, nvgRGBA(80, 90, 130, 110))
        nvgBeginPath(vg); nvgMoveTo(vg, a.x, a.y); nvgLineTo(vg, a.cpi.x, a.cpi.y); nvgStroke(vg)
        nvgBeginPath(vg); nvgMoveTo(vg, a.x, a.y); nvgLineTo(vg, a.cpo.x, a.cpo.y); nvgStroke(vg)

        -- cpi（蓝色菱形）
        local hovCpi = hover_ and hover_.type == "cpi" and hover_.idx == i
        DrawDiamond(a.cpi.x, a.cpi.y, hovCpi and R_CTRL + 3 or R_CTRL,
            nvgRGBA(70, 130, 255, 200), hovCpi)

        -- cpo（橙色菱形）
        local hovCpo = hover_ and hover_.type == "cpo" and hover_.idx == i
        DrawDiamond(a.cpo.x, a.cpo.y, hovCpo and R_CTRL + 3 or R_CTRL,
            nvgRGBA(255, 150, 50, 200), hovCpo)

        -- 顶点（白色圆）
        local hovA = hover_ and hover_.type == "anchor" and hover_.idx == i
        local ra   = hovA and R_ANCHOR + 3 or R_ANCHOR
        nvgBeginPath(vg)
        nvgCircle(vg, a.x, a.y, ra)
        nvgFillColor(vg, hovA and nvgRGBA(255, 255, 255, 255) or nvgRGBA(210, 220, 255, 220))
        nvgFill(vg)
        nvgStrokeColor(vg, nvgRGBA(90, 120, 210, 180))
        nvgStrokeWidth(vg, 1.5)
        nvgStroke(vg)

        -- 编号
        if fontId ~= -1 then
            nvgFontFaceId(vg, fontId)
            nvgFontSize(vg, 9)
            nvgTextAlign(vg, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE)
            nvgFillColor(vg, nvgRGBA(14, 18, 30, 240))
            nvgText(vg, a.x, a.y, tostring(i), nil)
        end
    end
end

function DrawDiamond(x, y, r, color, highlighted)
    nvgBeginPath(vg)
    nvgMoveTo(vg, x,     y - r)
    nvgLineTo(vg, x + r, y    )
    nvgLineTo(vg, x,     y + r)
    nvgLineTo(vg, x - r, y    )
    nvgClosePath(vg)
    nvgFillColor(vg, color)
    nvgFill(vg)
    if highlighted then
        nvgStrokeColor(vg, nvgRGBA(255, 255, 255, 200))
        nvgStrokeWidth(vg, 1.5)
        nvgStroke(vg)
    end
end

function DrawHUD()
    if fontId == -1 then return end
    nvgFontFaceId(vg, fontId)

    -- 标题
    nvgFontSize(vg, 14)
    nvgTextAlign(vg, NVG_ALIGN_CENTER + NVG_ALIGN_TOP)
    nvgFillColor(vg, nvgRGBA(170, 190, 230, 200))
    nvgText(vg, W_ * 0.5, 10, "贝塞尔 UI 框架编辑器", nil)

    -- 图例（左上）
    local lx, ly, lh = 14, 12, 18
    nvgFontSize(vg, 11)
    nvgTextAlign(vg, NVG_ALIGN_LEFT + NVG_ALIGN_MIDDLE)

    nvgBeginPath(vg); nvgCircle(vg, lx + 6, ly + lh * 0 + 6, 5)
    nvgFillColor(vg, nvgRGBA(210, 220, 255, 210)); nvgFill(vg)
    nvgFillColor(vg, nvgRGBA(160, 175, 220, 180))
    nvgText(vg, lx + 16, ly + lh * 0 + 5, "顶点（12）拖动可移位", nil)

    DrawDiamond(lx + 6, ly + lh * 1 + 6, 5, nvgRGBA(70, 130, 255, 200), false)
    nvgFillColor(vg, nvgRGBA(160, 175, 220, 180))
    nvgText(vg, lx + 16, ly + lh * 1 + 5, "入切线控制点（蓝）", nil)

    DrawDiamond(lx + 6, ly + lh * 2 + 6, 5, nvgRGBA(255, 150, 50, 200), false)
    nvgFillColor(vg, nvgRGBA(160, 175, 220, 180))
    nvgText(vg, lx + 16, ly + lh * 2 + 5, "出切线控制点（橙）", nil)

    nvgBeginPath(vg); nvgCircle(vg, lx + 6, ly + lh * 3 + 6, 5)
    nvgFillColor(vg, nvgRGBA(50, 200, 130, 200)); nvgFill(vg)
    nvgFillColor(vg, nvgRGBA(160, 175, 220, 180))
    nvgText(vg, lx + 16, ly + lh * 3 + 5, "内矩形（中心/宽/高）", nil)

    -- 操作提示（右下）
    nvgFontSize(vg, 11)
    nvgTextAlign(vg, NVG_ALIGN_RIGHT + NVG_ALIGN_BOTTOM)
    nvgFillColor(vg, nvgRGBA(130, 150, 200, 160))
    nvgText(vg, W_ - 14, H_ - 26, "[S] 记录输出到日志", nil)
    nvgText(vg, W_ - 14, H_ - 10, "[R] 重置为圆形", nil)

    -- 保存提示消息
    if msgTimer_ > 0 then
        local a = math.floor(math.min(1.0, msgTimer_) * 255)
        nvgFontSize(vg, 14)
        nvgTextAlign(vg, NVG_ALIGN_CENTER + NVG_ALIGN_BOTTOM)
        nvgFillColor(vg, nvgRGBA(80, 220, 160, a))
        nvgText(vg, W_ * 0.5, H_ - 14, "✓ FrameDef 已输出到日志", nil)
    end
end
