-- main.lua
-- 入口：创建 NanoVG 上下文，管理场景切换
-- Tab 键在测试场景和编辑器之间切换

local SceneTest   = require "SceneTest"
local SceneEditor = require "SceneEditor"
local FrameData   = require "FrameData"

---@type any
local vg_      = nil
local fontId_  = -1
local active_  = "test"     -- "test" | "editor"（默认测试场景，预览对话框效果）

function Start()
    vg_     = nvgCreate(1)
    fontId_ = nvgCreateFont(vg_, "sans", "Fonts/MiSans-Regular.ttf")

    SceneTest.Init(vg_, fontId_, FrameData)
    SceneEditor.Init(vg_, fontId_, FrameData)

    SubscribeToEvent("NanoVGRender",   "HandleNanoVGRender")
    SubscribeToEvent("MouseButtonDown","HandleMouseDown")
    SubscribeToEvent("MouseButtonUp",  "HandleMouseUp")
    SubscribeToEvent("MouseMove",      "HandleMouseMove")
    SubscribeToEvent("KeyDown",        "HandleKeyDown")

    print("[main] 启动完成  Tab=切换场景")
end

function HandleNanoVGRender(eventType, eventData)
    local W = graphics:GetWidth()
    local H = graphics:GetHeight()
    local dpr = graphics:GetDPR()

    nvgBeginFrame(vg_, W, H, dpr)

    if active_ == "test" then
        SceneTest.Render(W, H)
    else
        SceneEditor.Render(W, H)
    end

    nvgEndFrame(vg_)
end

function HandleMouseDown(eventType, eventData)
    if active_ ~= "editor" then return end
    local mx = eventData["X"]:GetInt()
    local my = eventData["Y"]:GetInt()
    local bt = eventData["Button"]:GetInt()
    SceneEditor.OnMouseDown(mx, my, bt)
end

function HandleMouseUp(eventType, eventData)
    if active_ ~= "editor" then return end
    local mx = eventData["X"]:GetInt()
    local my = eventData["Y"]:GetInt()
    local bt = eventData["Button"]:GetInt()
    SceneEditor.OnMouseUp(mx, my, bt)
end

function HandleMouseMove(eventType, eventData)
    if active_ ~= "editor" then return end
    local mx = eventData["X"]:GetInt()
    local my = eventData["Y"]:GetInt()
    local dx = eventData["DX"]:GetInt()
    local dy = eventData["DY"]:GetInt()
    SceneEditor.OnMouseMove(mx, my, dx, dy)
end

function HandleKeyDown(eventType, eventData)
    local key = eventData["Key"]:GetInt()

    if key == KEY_TAB then
        active_ = (active_ == "test") and "editor" or "test"
        print("[main] 切换到：" .. active_)
        return
    end

    if active_ == "editor" then
        SceneEditor.OnKeyDown(key)
    end
end
