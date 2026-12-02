-- luau · NAVerPicker.luau · Roblox executor · no external compile
-- Nameless Admin — Version Picker (reworked). Theme: glassmorphism, purple accent.

-- =============================================================================
-- Remote module loader (shared cache across getgenv()/_G/shared)
-- =============================================================================
local function remoteModule(url, chunkName, cacheKey, required)
	local shared    = rawget(_G, "shared")
	local globalEnv = (getgenv and getgenv()) or _G
	local hosts = {}
	if type(shared)    == "table" then table.insert(hosts, shared)    end
	if type(globalEnv) == "table" then table.insert(hosts, globalEnv) end

	for _, host in hosts do
		local cached = rawget(host, cacheKey)
		if type(cached) == "table" then return cached end
	end

	local loader = loadstring or load
	if type(loader) ~= "function" then
		if required then error(chunkName .. " loader unavailable") end
		return nil
	end

	local okSource, source = pcall(function() return game:HttpGet(url) end)
	if not okSource or type(source) ~= "string" or source == "" then
		if required then error("fetch failed: " .. url) end
		return nil
	end

	local chunk = loader(source, "@" .. chunkName)
	if type(chunk) ~= "function" then
		if required then error(chunkName .. " failed to compile") end
		return nil
	end

	local okResult, result = pcall(chunk)
	if not okResult or type(result) ~= "table" then
		if required then error(chunkName .. " failed to load") end
		return nil
	end

	for _, host in hosts do
		pcall(function() rawset(host, cacheKey, result) end)
	end
	return result
end

local Resolver = remoteModule(
	"https://ltseverydayyou.gitlab.io/ServiceResolver.luau",
	"ServiceResolver.luau", "__lt_service_resolver", true
)
local Protector = remoteModule(
	"https://ltseverydayyou.gitlab.io/UIprotector.luau",
	"UIprotector.luau", "__lt_ui_protector", false
)

-- =============================================================================
-- Services (lazy, cloneref'd)
-- =============================================================================
local cloneRef = (type(cloneref) == "function") and cloneref or function(x) return x end

local SRV = setmetatable({}, {
	__index = function(self, name)
		local ok, service = pcall(function() return Resolver.cs(name, cloneRef) end)
		if ok and service then
			rawset(self, name, service)
			return service
		end
	end,
})

local HttpService = SRV.HttpService
local Players     = SRV.Players
local UIS         = SRV.UserInputService
local TS          = SRV.TweenService
local Lighting    = SRV.Lighting
local WS          = SRV.Workspace
local CoreGui     = SRV.CoreGui
local lp          = Players and Players.LocalPlayer

-- =============================================================================
-- Connection bookkeeping
-- =============================================================================
local Conns = {}
local function track(scope, conn)
	if not conn then return end
	Conns[scope] = Conns[scope] or {}
	table.insert(Conns[scope], conn)
	return conn
end
local function dropScope(scope)
	local bucket = Conns[scope]
	if not bucket then return end
	for _, c in bucket do pcall(function() c:Disconnect() end) end
	Conns[scope] = nil
end

-- =============================================================================
-- GUI shield (uses UIprotector when available; falls back to anti-tamper)
-- =============================================================================
local function grabHui()
	if Protector and type(Protector.huiGrabber) == "function" then
		local ok, ui = pcall(Protector.huiGrabber)
		if ok and typeof(ui) == "Instance" then return ui end
	end
	if type(gethui) == "function" then
		local ok, ui = pcall(gethui)
		if ok and typeof(ui) == "Instance" then return ui end
	end
	return nil
end

local function protectGui(gui)
	if Protector and type(Protector.protectUI) == "function" then
		local ok, result = pcall(Protector.protectUI, gui)
		if ok and result then return result end
	end

	local INV = "\0"
	local MAX = 2147483647
	local target = grabHui()
		or CoreGui
		or (lp and lp:FindFirstChildWhichIsA("PlayerGui"))
	if not target then return gui end

	pcall(function() gui.Archivable = false end)
	gui.Name   = INV
	gui.Parent = target
	if gui:IsA("ScreenGui") then
		gui.ZIndexBehavior = Enum.ZIndexBehavior.Global
		gui.DisplayOrder   = MAX
		gui.ResetOnSpawn   = false
		gui.IgnoreGuiInset = true
	end
	gui.AncestryChanged:Connect(function()
		if gui.Parent ~= target then
			pcall(function() gui.Parent = target end)
		end
	end)
	return gui
end

-- =============================================================================
-- Dragger
-- =============================================================================
local function makeDraggable(root, handle)
	handle = handle or root
	local scope = "drag_" .. tostring(root:GetDebugId())
	dropScope(scope)

	local parent = root:FindFirstAncestorWhichIsA("ScreenGui") or root.Parent
	if not parent then return end
	local anchor = root.AnchorPoint
	local dragging, startInput, startPos, lastInput

	local function clampXY(x, y)
		local p = parent.AbsoluteSize
		local s = root.AbsoluteSize
		if p.X <= 0 or p.Y <= 0 then return x, y end
		local minX = anchor.X * s.X
		local maxX = p.X - (1 - anchor.X) * s.X
		local minY = anchor.Y * s.Y
		local maxY = p.Y - (1 - anchor.Y) * s.Y
		if maxX < minX then maxX = minX end
		if maxY < minY then maxY = minY end
		return math.clamp(x, minX, maxX), math.clamp(y, minY, maxY)
	end

	local function apply(input)
		if not (dragging and startInput and startPos) then return end
		local p = parent.AbsoluteSize
		if p.X <= 0 or p.Y <= 0 then return end
		local sx = startPos.X.Scale * p.X + startPos.X.Offset
		local sy = startPos.Y.Scale * p.Y + startPos.Y.Offset
		local nx, ny = clampXY(
			sx + (input.Position.X - startInput.X),
			sy + (input.Position.Y - startInput.Y)
		)
		root.Position = UDim2.new(nx / p.X, 0, ny / p.Y, 0)
	end

	local function recenter()
		local p = parent.AbsoluteSize
		if p.X <= 0 or p.Y <= 0 then return end
		local pos = root.Position
		local nx, ny = clampXY(
			pos.X.Scale * p.X + pos.X.Offset,
			pos.Y.Scale * p.Y + pos.Y.Offset
		)
		root.Position = UDim2.new(nx / p.X, 0, ny / p.Y, 0)
	end

	track(scope, handle.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging   = true
			startInput = input.Position
			startPos   = root.Position
			track(scope, input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					dragging = false
				end
			end))
		end
	end))
	track(scope, handle.InputChanged:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch then
			lastInput = input
		end
	end))
	track(scope, UIS.InputChanged:Connect(function(input)
		if dragging and input == lastInput then apply(input) end
	end))
	track(scope, parent:GetPropertyChangedSignal("AbsoluteSize"):Connect(recenter))
	if root.GetPropertyChangedSignal then
		track(scope, root:GetPropertyChangedSignal("AbsoluteSize"):Connect(recenter))
	end
	recenter()
	pcall(function() root.Active = true end)
	pcall(function() handle.Active = true end)
end

-- =============================================================================
-- Theme — glassmorphism, purple accent
-- =============================================================================
local Theme = {
	backdrop     = Color3.fromRGB(  0,   0,   0),
	void         = Color3.fromRGB( 10,   7,  22),
	glass        = Color3.fromRGB( 28,  20,  52),
	glassHigh    = Color3.fromRGB( 44,  32,  78),
	glassHover   = Color3.fromRGB( 62,  44, 108),
	glassActive  = Color3.fromRGB( 82,  58, 142),

	accent       = Color3.fromRGB(167, 139, 250),
	accentDeep   = Color3.fromRGB(139,  92, 246),
	accentBright = Color3.fromRGB(196, 170, 255),
	accentDark   = Color3.fromRGB(109,  64, 213),

	white        = Color3.fromRGB(246, 242, 255),
	text         = Color3.fromRGB(226, 220, 248),
	muted        = Color3.fromRGB(170, 158, 198),
	dim          = Color3.fromRGB(128, 118, 162),

	stroke       = Color3.fromRGB(120, 100, 180),
	strokeBright = Color3.fromRGB(190, 160, 250),
	danger       = Color3.fromRGB(220,  70, 110),
	sheen        = Color3.fromRGB(255, 255, 255),
}

-- =============================================================================
-- App state
-- =============================================================================
local App = {
	Repo   = "ltseverydayyou/Nameless-Admin",
	Branch = "main",
	Channels = {
		main = {
			key = "main", name = "Nameless Admin", label = "Stable",
			path = "Source.lua",
			headRaw = "https://ltseverydayyou.gitlab.io/Nameless-Admin/Source.lua",
		},
		test = {
			key = "test", name = "NA Testing", label = "Development",
			path = "NA testing.lua",
			headRaw = "https://ltseverydayyou.gitlab.io/Nameless-Admin/NA%20testing.lua",
		},
	},
	Options = {
		blur = true, reduceMotion = false, confirmLoad = false,
		autoClose = true, cacheCommits = true, showPath = true,
		copyRaw = true, commitCount = 60, highlightLatest = true,
		compactRows = false, showDate = true,
	},
	State = {
		cache = {}, cards = {}, channelButtons = {},
		currentChannel = nil, currentCommits = nil,
		requestId = 0, toastId = 0, loadingId = 0, searchSerial = 0,
		minimized = false, settingsOpen = false, closed = false,
	},
	UI = {}, Connections = {}, Theme = Theme,
}

local Env = (getgenv and getgenv()) or _G
if type(Env) == "table" and type(Env.__NA_VERSION_PICKER_CLOSE) == "function" then
	pcall(Env.__NA_VERSION_PICKER_CLOSE)
end

-- =============================================================================
-- Core helpers
-- =============================================================================
function App:connect(signal, cb)
	local conn = signal:Connect(cb)
	table.insert(self.Connections, conn)
	return conn
end

function App:disconnectAll()
	for _, c in self.Connections do pcall(function() c:Disconnect() end) end
	table.clear(self.Connections)
end

function App:duration(d)
	return self.Options.reduceMotion and math.min(d, 0.06) or d
end

function App:tween(inst, dur, props, style, dir)
	if not inst or not inst.Parent or not TS then return nil end
	local t = TS:Create(inst, TweenInfo.new(
		self:duration(dur),
		style or Enum.EasingStyle.Quart,
		dir   or Enum.EasingDirection.Out
	), props)
	t:Play()
	return t
end

-- =============================================================================
-- UI primitives
-- =============================================================================
function App:corner(parent, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = parent
	return c
end

function App:stroke(parent, t, color, thickness)
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color        = color or Theme.stroke
	s.Transparency = t or 0
	s.Thickness    = thickness or 1
	s.Parent       = parent
	return s
end

function App:padding(parent, l, r, top, bottom)
	local p = Instance.new("UIPadding")
	p.PaddingLeft   = UDim.new(0, l or 0)
	p.PaddingRight  = UDim.new(0, r or 0)
	p.PaddingTop    = UDim.new(0, top or 0)
	p.PaddingBottom = UDim.new(0, bottom or 0)
	p.Parent        = parent
	return p
end

-- Frosted-glass top-light sheen.
function App:sheen(parent, topT, botT, rotation)
	local g = Instance.new("UIGradient")
	g.Rotation = rotation or 90
	g.Color    = ColorSequence.new(Theme.sheen)
	g.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, topT or 0.78),
		NumberSequenceKeypoint.new(0.5, 0.92),
		NumberSequenceKeypoint.new(1.0, botT or 1.0),
	})
	g.Parent = parent
	return g
end

-- Ambient purple glow on a surface.
function App:accentGlow(parent, intensity, rotation)
	local g = Instance.new("UIGradient")
	g.Rotation = rotation or 135
	g.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Theme.accentBright),
		ColorSequenceKeypoint.new(0.5, Theme.accent),
		ColorSequenceKeypoint.new(1.0, Theme.accentDark),
	})
	g.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, intensity and (1 - intensity) or 0.65),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	g.Parent = parent
	return g
end

function App:text(parent, value, size, weight, color)
	local font = Enum.Font.Gotham
	if     weight == "bold"   then font = Enum.Font.GothamBold
	elseif weight == "medium" then font = Enum.Font.GothamMedium
	elseif weight == "semi"   then font = Enum.Font.GothamSemibold
	end
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.BorderSizePixel = 0
	l.Font            = font
	l.Text            = value or ""
	l.TextColor3      = color or Theme.text
	l.TextSize        = size  or 13
	l.TextXAlignment  = Enum.TextXAlignment.Left
	l.TextYAlignment  = Enum.TextYAlignment.Center
	l.Parent          = parent
	return l
end

function App:button(parent, label, radius)
	local b = Instance.new("TextButton")
	b.AutoButtonColor        = false
	b.BackgroundColor3       = Theme.glass
	b.BackgroundTransparency = 0.12
	b.BorderSizePixel        = 0
	b.ClipsDescendants       = true
	b.Font                   = Enum.Font.GothamSemibold
	b.Text                   = label or ""
	b.TextColor3             = Theme.text
	b.TextSize               = 12
	b.Parent                 = parent
	self:corner(b, radius or 10)
	local stroke = self:stroke(b, 0.55, Theme.stroke)
	local scale  = Instance.new("UIScale")
	scale.Scale  = 1
	scale.Parent = b
	self:sheen(b, 0.78, 1.0, 90)
	return b, stroke, scale
end

function App:bindButtonMotion(button, stroke, scale, baseColor, hoverColor, bind)
	baseColor  = baseColor  or Theme.glass
	hoverColor = hoverColor or Theme.glassHover
	bind = bind or function(sig, cb) return self:connect(sig, cb) end
	bind(button.MouseEnter, function()
		self:tween(button, 0.14, { BackgroundColor3 = hoverColor })
		if stroke then self:tween(stroke, 0.14, { Transparency = 0.2, Color = Theme.strokeBright }) end
		if scale  then self:tween(scale,  0.14, { Scale = 1.035 }) end
	end)
	bind(button.MouseLeave, function()
		self:tween(button, 0.14, { BackgroundColor3 = baseColor })
		if stroke then self:tween(stroke, 0.14, { Transparency = 0.55, Color = Theme.stroke }) end
		if scale  then self:tween(scale,  0.14, { Scale = 1 }) end
	end)
	bind(button.MouseButton1Down, function()
		if scale then self:tween(scale, 0.08, { Scale = 0.965 }, Enum.EasingStyle.Quad) end
	end)
	bind(button.MouseButton1Up, function()
		if scale then self:tween(scale, 0.12, { Scale = 1.035 }, Enum.EasingStyle.Back) end
	end)
end

function App:pulse(button)
	if not button or not button.Parent then return end
	local ring = Instance.new("Frame")
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.BackgroundColor3       = Theme.accentBright
	ring.BackgroundTransparency = 0.78
	ring.BorderSizePixel        = 0
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size     = UDim2.fromOffset(0, 0)
	ring.ZIndex   = button.ZIndex + 1
	ring.Parent   = button
	self:corner(ring, 999)
	local t = self:tween(ring, 0.32, {
		Size = UDim2.new(1.6, 0, 2.8, 0),
		BackgroundTransparency = 1,
	}, Enum.EasingStyle.Quad)
	if t then
		t.Completed:Connect(function() pcall(function() ring:Destroy() end) end)
	else
		ring:Destroy()
	end
end

-- =============================================================================
-- Formatting / clipboard / GitHub
-- =============================================================================
function App:shortSha(sha)
	if type(sha) ~= "string" or sha == "" then return "LATEST" end
	return string.sub(sha, 1, 7)
end

function App:cleanMessage(msg)
	local v = tostring(msg or "No commit message")
	v = v:gsub("\r", " "):gsub("\n", " "):gsub("%s+", " ")
	if #v > 118 then v = string.sub(v, 1, 115) .. "..." end
	return v
end

function App:formatDate(value)
	if type(value) ~= "string" or value == "" or value == "N/A" then
		return "Date unavailable"
	end
	local ok, formatted = pcall(function()
		local dt = DateTime.fromIsoDate(value)
		return dt:FormatUniversalTime("MMM D, YYYY  •  HH:mm", "en-us") .. " UTC"
	end)
	if ok and type(formatted) == "string" then return formatted end
	return value
end

function App:rawUrl(channel, sha)
	if not sha then return channel.headRaw end
	return "https://raw.githubusercontent.com/"
		.. self.Repo .. "/" .. sha .. "/"
		.. (channel.path:gsub(" ", "%%20"))
end

function App:copy(value)
	if type(setclipboard) ~= "function" then return false end
	return (pcall(setclipboard, value))
end

function App:fetchCommits(channel, count)
	local ok, result = pcall(function()
		local url = "https://api.github.com/repos/" .. self.Repo
			.. "/commits?path=" .. HttpService:UrlEncode(channel.path)
			.. "&sha="          .. self.Branch
			.. "&per_page="     .. tostring(count)
		return HttpService:JSONDecode(game:HttpGet(url))
	end)
	if not ok or type(result) ~= "table" then
		return nil, "Unable to reach GitHub"
	end
	if #result == 0 then return nil, "No commits were returned" end
	local commits = {}
	for _, item in result do
		local commit = item.commit or {}
		local author = commit.author or {}
		table.insert(commits, {
			sha  = item.sha,
			date = author.date or "N/A",
			msg  = commit.message or "No commit message",
		})
	end
	return commits
end

-- =============================================================================
-- Scale / blur / status / toast
-- =============================================================================
function App:updateScale()
	local camera = WS and WS.CurrentCamera
	local rs     = self.UI.RootScale
	if not camera or not rs then return end
	local vp    = camera.ViewportSize
	local scale = math.min((vp.X - 24) / 700, (vp.Y - 24) / 480, 1)
	rs.Scale    = math.clamp(scale, 0.68, 1)
end

function App:updateBlur()
	local blur = self.UI.Blur
	if not blur then return end
	local target = (self.Options.blur and not self.State.closed) and 14 or 0
	self:tween(blur, 0.22, { Size = target })
end

function App:setStatus(text, busy)
	if self.UI.StatusText then self.UI.StatusText.Text = text or "" end
	if self.UI.StatusDot then
		self:tween(self.UI.StatusDot, 0.16, {
			BackgroundColor3       = busy and Theme.accent or Theme.accentBright,
			BackgroundTransparency = busy and 0 or 0.28,
			Size = busy and UDim2.fromOffset(8, 8) or UDim2.fromOffset(6, 6),
		})
	end
	if self.UI.RefreshButton then
		self.UI.RefreshButton.Active = not busy
		self.UI.RefreshButton.TextTransparency = busy and 0.55 or 0
	end
end

function App:toast(message, kind)
	local toast, text = self.UI.Toast, self.UI.ToastText
	if not toast or not text then return end
	self.State.toastId += 1
	local id = self.State.toastId
	text.Text       = tostring(message or "")
	text.TextColor3 = kind == "muted" and Theme.muted or Theme.text
	toast.Visible   = true
	toast.GroupTransparency = 1
	toast.Position  = UDim2.new(0.5, 0, 1, -8)
	self:tween(toast, 0.18, {
		GroupTransparency = 0,
		Position = UDim2.new(0.5, 0, 1, -22),
	}, Enum.EasingStyle.Quart)
	task.delay(1.65, function()
		if self.State.closed or id ~= self.State.toastId or not toast.Parent then return end
		local t = self:tween(toast, 0.18, {
			GroupTransparency = 1,
			Position = UDim2.new(0.5, 0, 1, -8),
		})
		if t then t.Completed:Wait() end
		if id == self.State.toastId and toast.Parent then toast.Visible = false end
	end)
end

-- =============================================================================
-- Cards
-- =============================================================================
function App:clearCards()
	for _, card in self.State.cards do
		if card.connections then
			for _, c in card.connections do pcall(function() c:Disconnect() end) end
		end
		if card.group then pcall(function() card.group:Destroy() end) end
	end
	table.clear(self.State.cards)
	if self.UI.EmptyState then self.UI.EmptyState.Visible = false end
end

function App:cardHeight() return self.Options.compactRows and 68 or 90 end

function App:updateCanvas()
	if self.UI.CardLayout and self.UI.CommitList then
		self.UI.CommitList.CanvasSize = UDim2.fromOffset(
			0, self.UI.CardLayout.AbsoluteContentSize.Y + 20
		)
	end
end

function App:createCommitCard(channel, commit, index)
	local conns = {}
	local function bind(sig, cb)
		local c = sig:Connect(cb)
		table.insert(conns, c)
		return c
	end
	local highlight = index == 1 and self.Options.highlightLatest
	local baseColor = highlight and Theme.glassHigh or Theme.glass

	local group = Instance.new("CanvasGroup")
	group.BackgroundColor3       = baseColor
	group.BackgroundTransparency = highlight and 0.08 or 0.14
	group.BorderSizePixel        = 0
	group.ClipsDescendants       = true
	group.GroupTransparency      = 1
	group.Position = UDim2.new(0, 14, 0, 0)
	group.Size     = UDim2.new(1, 0, 0, self:cardHeight())
	group.Parent   = self.UI.CommitList
	self:corner(group, 14)
	self:sheen(group, 0.82, 1.0, 90)

	local stroke = self:stroke(group,
		highlight and 0.25 or 0.55,
		highlight and Theme.accent or Theme.stroke)

	local marker = Instance.new("Frame")
	marker.BackgroundColor3       = highlight and Theme.accentBright or Theme.accent
	marker.BackgroundTransparency = highlight and 0.0 or 0.68
	marker.BorderSizePixel = 0
	marker.Position = UDim2.new(0, 0, 0, 13)
	marker.Size     = UDim2.new(0, 3, 1, -26)
	marker.Parent   = group
	self:corner(marker, 3)

	local badge = self:text(group,
		highlight and "LATEST" or string.format("#%02d", index),
		10, "bold",
		highlight and Theme.accentBright or Theme.muted)
	badge.Position = UDim2.new(0, 16, 0, 10)
	badge.Size     = UDim2.fromOffset(64, 18)

	local shaLabel = self:text(group, self:shortSha(commit.sha), 12, "bold", Theme.white)
	shaLabel.Position = UDim2.new(0, 78, 0, 10)
	shaLabel.Size     = UDim2.fromOffset(94, 18)

	local dateLabel = self:text(group, self:formatDate(commit.date), 10, nil, Theme.dim)
	dateLabel.TextXAlignment = Enum.TextXAlignment.Right
	dateLabel.Position = UDim2.new(1, -290, 0, 10)
	dateLabel.Size     = UDim2.fromOffset(170, 18)
	dateLabel.Visible  = self.Options.showDate and not self.Options.compactRows

	local message = self:cleanMessage(commit.msg)
	local msgLabel = self:text(group, message, 12, "medium", Theme.text)
	msgLabel.Position       = UDim2.new(0, 16, 0, self.Options.compactRows and 31 or 36)
	msgLabel.Size           = UDim2.new(1, -248, 0, self.Options.compactRows and 22 or 38)
	msgLabel.TextWrapped    = not self.Options.compactRows
	msgLabel.TextTruncate   = Enum.TextTruncate.AtEnd
	msgLabel.TextYAlignment = Enum.TextYAlignment.Top

	local copyBtn, copyStroke, copyScale = self:button(group, "COPY", 9)
	copyBtn.Position = UDim2.new(1, -210, 0.5, -16)
	copyBtn.Size     = UDim2.fromOffset(78, 32)
	copyBtn.ZIndex   = 3
	self:bindButtonMotion(copyBtn, copyStroke, copyScale, nil, nil, bind)

	local loadBtn, loadStroke, loadScale = self:button(group, "LOAD", 9)
	loadBtn.BackgroundColor3       = Theme.accentDeep
	loadBtn.BackgroundTransparency = 0
	loadBtn.TextColor3             = Theme.white
	loadBtn.Position = UDim2.new(1, -122, 0.5, -16)
	loadBtn.Size     = UDim2.fromOffset(108, 32)
	loadBtn.ZIndex   = 3
	loadStroke.Color        = Theme.accent
	loadStroke.Transparency = 0.2
	self:bindButtonMotion(loadBtn, loadStroke, loadScale,
		Theme.accentDeep, Theme.accent, bind)

	bind(copyBtn.MouseButton1Click, function()
		self:pulse(copyBtn)
		local copied = self:copy(self:rawUrl(channel, commit.sha))
		self:toast(copied and "Raw URL copied" or "Clipboard API unavailable",
			copied and nil or "muted")
	end)

	local confirmSerial = 0
	bind(loadBtn.MouseButton1Click, function()
		self:pulse(loadBtn)
		if self.Options.confirmLoad and loadBtn.Text ~= "CONFIRM" then
			confirmSerial += 1
			local s = confirmSerial
			loadBtn.Text = "CONFIRM"
			self:tween(loadBtn, 0.12, {
				BackgroundColor3 = Theme.accentDark, TextColor3 = Theme.white,
			})
			task.delay(1.4, function()
				if s == confirmSerial and loadBtn.Parent then
					loadBtn.Text = "LOAD"
					self:tween(loadBtn, 0.12, {
						BackgroundColor3 = Theme.accentDeep, TextColor3 = Theme.white,
					})
				end
			end)
			return
		end
		confirmSerial += 1
		loadBtn.Text   = "LOADING"
		loadBtn.Active = false
		self:loadCommit(channel, commit, loadBtn)
	end)

	bind(group.MouseEnter, function()
		self:tween(group,  0.15, { BackgroundColor3 = Theme.glassHover })
		self:tween(stroke, 0.15, { Transparency = 0.15, Color = Theme.strokeBright })
		self:tween(marker, 0.15, { BackgroundTransparency = 0.08 })
	end)
	bind(group.MouseLeave, function()
		self:tween(group, 0.15, {
			BackgroundColor3 = highlight and Theme.glassHigh or Theme.glass,
		})
		self:tween(stroke, 0.15, {
			Transparency = highlight and 0.25 or 0.55,
			Color        = highlight and Theme.accent or Theme.stroke,
		})
		self:tween(marker, 0.15, {
			BackgroundTransparency = highlight and 0.0 or 0.68,
		})
	end)

	local card = {
		group = group, connections = conns,
		sha  = tostring(commit.sha or ""),
		message = message,
		date = tostring(commit.date or ""),
		commit = commit,
	}
	table.insert(self.State.cards, card)

	local delay = self.Options.reduceMotion and 0 or math.min((index - 1) * 0.018, 0.24)
	task.delay(delay, function()
		if self.State.closed or not group.Parent then return end
		self:tween(group, 0.24, {
			GroupTransparency = 0,
			Position = UDim2.new(0, 0, 0, 0),
		}, Enum.EasingStyle.Quart)
	end)
	return card
end

function App:buildCards(channel, commits)
	self:clearCards()
	self.State.currentCommits = commits
	for i, commit in commits do self:createCommitCard(channel, commit, i) end
	self:updateCanvas()
	self:filterCards()
end

function App:filterCards()
	local q = string.lower(self.UI.SearchBox.Text or "")
	local visible = 0
	for _, card in self.State.cards do
		local show = q == ""
		if not show then
			show = card.sha:lower():find(q, 1, true) ~= nil
				or card.message:lower():find(q, 1, true) ~= nil
				or card.date:lower():find(q, 1, true) ~= nil
		end
		card.group.Visible = show
		if show then visible += 1 end
	end
	self.UI.EmptyState.Visible = #self.State.cards > 0 and visible == 0
	self.UI.ResultCount.Text   = (#self.State.cards > 0)
		and (tostring(visible) .. " / " .. tostring(#self.State.cards))
		or  "0"
	self:updateCanvas()
end

-- =============================================================================
-- Loading animation / loader
-- =============================================================================
function App:stopLoadingAnimation()
	self.State.loadingId += 1
	if self.UI.LoadingLayer then self.UI.LoadingLayer.Visible = false end
end

function App:startLoadingAnimation()
	self.State.loadingId += 1
	local id    = self.State.loadingId
	local layer = self.UI.LoadingLayer
	if not layer then return end
	layer.Visible = true
	for _, child in layer:GetChildren() do
		if child:IsA("CanvasGroup") then child.GroupTransparency = 0.1 end
	end
	task.spawn(function()
		local phase = false
		while not self.State.closed and id == self.State.loadingId and layer.Visible do
			phase = not phase
			for _, child in layer:GetChildren() do
				if child:IsA("CanvasGroup") then
					self:tween(child, 0.55, {
						GroupTransparency = phase and 0.46 or 0.12,
					}, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
				end
			end
			task.wait(0.58)
		end
	end)
end

function App:loadCommit(channel, commit, button)
	local raw = self:rawUrl(channel, commit.sha)
	if self.Options.copyRaw then self:copy(raw) end
	local wasEnabled = self.UI.Gui.Enabled
	if self.Options.autoClose then self.UI.Gui.Enabled = false end

	local ok, err = pcall(function()
		local source = game:HttpGet(raw)
		local loader = loadstring or load
		if type(loader) ~= "function" then error("loadstring unavailable") end
		local chunk = loader(source, "@" .. self:shortSha(commit.sha))
		if type(chunk) ~= "function" then error("downloaded source failed to compile") end
		chunk()
	end)

	if not ok then
		self.UI.Gui.Enabled = wasEnabled
		if button and button.Parent then
			button.Text   = "RETRY"
			button.Active = true
			self:tween(button, 0.12, {
				BackgroundColor3 = Theme.accentDeep, TextColor3 = Theme.white,
			})
		end
		pcall(function()
			if type(rconsoleerr) == "function" then
				rconsoleerr("NA Version Picker load failed: " .. tostring(err))
			end
		end)
		self:toast("Load failed", "muted")
		return
	end

	if not self.Options.autoClose then
		if button and button.Parent then
			button.Text = "LOADED"
			task.delay(1, function()
				if button.Parent then button.Text = "LOAD"; button.Active = true end
			end)
		end
		self:toast("Version loaded")
	else
		self:close(true)
	end
end

-- =============================================================================
-- Channel actions
-- =============================================================================
function App:updateChannelButtons()
	for _, item in self.State.channelButtons do
		local sel = self.State.currentChannel
			and item.channel.key == self.State.currentChannel.key
		self:tween(item.button, 0.16, {
			BackgroundColor3       = sel and Theme.glassActive or Theme.glass,
			BackgroundTransparency = sel and 0.0 or 0.16,
		})
		self:tween(item.stroke, 0.16, {
			Transparency = sel and 0.15 or 0.65,
			Color        = sel and Theme.accent or Theme.stroke,
		})
		self:tween(item.indicator, 0.18, {
			Size                   = sel and UDim2.new(0, 3, 0, 32) or UDim2.new(0, 3, 0, 8),
			BackgroundColor3       = sel and Theme.accentBright or Theme.accent,
			BackgroundTransparency = sel and 0 or 0.65,
		})
		item.path.Text       = self.Options.showPath and item.channel.path or item.channel.label
		item.name.TextColor3 = sel and Theme.white or Theme.text
	end
end

function App:openChannel(channel, forceRefresh)
	if not channel then return end
	self.State.currentChannel = channel
	self.State.requestId += 1
	local id = self.State.requestId
	self:updateChannelButtons()
	self.UI.SearchBox.Text    = ""
	self.UI.ChannelTitle.Text = channel.name
	self.UI.ChannelPath.Text  = self.Options.showPath
		and channel.path or (channel.label .. " channel")
	self.UI.CommitList.Visible = false
	self.UI.EmptyState.Visible = false
	self:startLoadingAnimation()
	self:setStatus("Fetching commits", true)

	local count    = math.clamp(tonumber(self.Options.commitCount) or 60, 10, 100)
	local cacheKey = channel.key .. ":" .. tostring(count)
	local cached   = self.Options.cacheCommits and not forceRefresh and self.State.cache[cacheKey]
	if cached then
		self:stopLoadingAnimation()
		self.UI.CommitList.Visible = true
		self:buildCards(channel, cached)
		self:setStatus("Cached  •  " .. tostring(#cached) .. " commits", false)
		return
	end

	task.spawn(function()
		local commits, err = self:fetchCommits(channel, count)
		if self.State.closed or id ~= self.State.requestId then return end
		self:stopLoadingAnimation()
		self.UI.CommitList.Visible = true
		if not commits then
			commits = { {
				sha = nil, date = "N/A",
				msg = "Load the latest version from the " .. self.Branch .. " branch",
			} }
			self:buildCards(channel, commits)
			self:setStatus(err or "Fetch failed", false)
			self:toast("GitHub fetch failed; latest is still available", "muted")
			return
		end
		self.State.cache[cacheKey] = commits
		self:buildCards(channel, commits)
		self:setStatus(tostring(#commits) .. " commits", false)
	end)
end

function App:refreshCurrent()
	if not self.State.currentChannel then return end
	self:openChannel(self.State.currentChannel, true)
end

function App:rebuildCurrent()
	if self.State.currentChannel and self.State.currentCommits then
		self:buildCards(self.State.currentChannel, self.State.currentCommits)
	end
	self:updateChannelButtons()
	self:updateBlur()
end

-- =============================================================================
-- Settings / minimize / close
-- =============================================================================
function App:setSettingsOpen(open)
	if self.State.settingsOpen == open or self.State.closed then return end
	self.State.settingsOpen = open
	local overlay = self.UI.SettingsOverlay
	local drawer  = self.UI.SettingsDrawer
	if open then
		overlay.Visible = true
		overlay.BackgroundTransparency = 1
		drawer.Position = UDim2.new(1, 20, 0, 0)
		self:tween(overlay, 0.18, { BackgroundTransparency = 0.36 })
		self:tween(drawer,  0.24, { Position = UDim2.new(1, -374, 0, 0) }, Enum.EasingStyle.Quart)
	else
		self:tween(overlay, 0.18, { BackgroundTransparency = 1 })
		local t = self:tween(drawer, 0.22, { Position = UDim2.new(1, 20, 0, 0) }, Enum.EasingStyle.Quart)
		if t then
			t.Completed:Connect(function()
				if not self.State.settingsOpen and overlay.Parent then overlay.Visible = false end
			end)
		else
			overlay.Visible = false
		end
	end
end

function App:setMinimized(min)
	if self.State.minimized == min or self.State.closed then return end
	self.State.minimized = min
	local root = self.UI.Root
	local body = self.UI.Body
	local mb   = self.UI.MinimizeButton
	if min then
		mb.Text = "+"
		self:setSettingsOpen(false)
		local t = self:tween(root, 0.22, { Size = UDim2.fromOffset(700, 66) }, Enum.EasingStyle.Quart)
		if t then
			t.Completed:Connect(function()
				if self.State.minimized and body.Parent then body.Visible = false end
			end)
		else
			body.Visible = false
		end
	else
		mb.Text = "—"
		body.Visible = true
		self:tween(root, 0.28, { Size = UDim2.fromOffset(700, 480) }, Enum.EasingStyle.Back)
	end
end

function App:close(instant)
	if self.State.closed then return end
	self.State.closed = true
	self.State.requestId += 1
	self.State.loadingId += 1
	if type(Env) == "table" then Env.__NA_VERSION_PICKER_CLOSE = nil end

	local function destroy()
		pcall(function()
			if self.UI.Root then dropScope("drag_" .. self.UI.Root:GetDebugId()) end
		end)
		dropScope("camera_viewport")
		self:disconnectAll()
		pcall(function() if self.UI.Blur then self.UI.Blur:Destroy() end end)
		pcall(function() if self.UI.Gui  then self.UI.Gui:Destroy()  end end)
	end

	if instant then destroy() return end
	self:tween(self.UI.Blur,      0.18, { Size = 0 })
	self:tween(self.UI.Backdrop,  0.18, { BackgroundTransparency = 1 })
	self:tween(self.UI.RootScale, 0.18, { Scale = self.UI.RootScale.Scale * 0.95 })
	local t = self:tween(self.UI.Root, 0.18, {
		GroupTransparency = 1,
		Position = UDim2.new(0.5, 0, 0.5, 10),
	}, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	if t then t.Completed:Connect(destroy) else destroy() end
end

-- =============================================================================
-- Settings rows
-- =============================================================================
function App:createToggle(parent, title, desc, getter, setter, onChanged)
	local row = Instance.new("Frame")
	row.BackgroundColor3       = Theme.glass
	row.BackgroundTransparency = 0.18
	row.BorderSizePixel = 0
	row.Size   = UDim2.new(1, 0, 0, 58)
	row.ZIndex = 103
	row.Parent = parent
	self:corner(row, 13)
	self:stroke(row, 0.55, Theme.stroke)
	self:sheen(row, 0.84, 1.0, 90)

	local titleLabel = self:text(row, title, 12, "medium", Theme.text)
	titleLabel.Position = UDim2.new(0, 12, 0, 8)
	titleLabel.Size     = UDim2.new(1, -82, 0, 18)
	titleLabel.ZIndex   = 104

	local descLabel = self:text(row, desc, 10, nil, Theme.dim)
	descLabel.Position     = UDim2.new(0, 12, 0, 28)
	descLabel.Size         = UDim2.new(1, -82, 0, 18)
	descLabel.TextTruncate = Enum.TextTruncate.AtEnd
	descLabel.ZIndex       = 104

	local switch = Instance.new("TextButton")
	switch.AutoButtonColor  = false
	switch.BackgroundColor3 = Theme.void
	switch.BorderSizePixel  = 0
	switch.ClipsDescendants = true
	switch.Position = UDim2.new(1, -58, 0.5, -15)
	switch.Size     = UDim2.fromOffset(46, 30)
	switch.Text     = ""
	switch.ZIndex   = 104
	switch.Parent   = row
	self:corner(switch, 15)
	local switchStroke = self:stroke(switch, 0.45, Theme.stroke)

	local knob = Instance.new("Frame")
	knob.BackgroundColor3 = Theme.white
	knob.BorderSizePixel  = 0
	knob.Size   = UDim2.fromOffset(18, 18)
	knob.ZIndex = 105
	knob.Parent = switch
	self:corner(knob, 9)

	local function apply(animated)
		local on    = getter() and true or false
		local pos   = on and UDim2.new(1, -24, 0.5, -9) or UDim2.new(0, 6, 0.5, -9)
		local bg    = on and Theme.accentDeep or Theme.void
		local knobC = on and Theme.white or Theme.text
		if animated then
			self:tween(knob,   0.16, { Position = pos, BackgroundColor3 = knobC }, Enum.EasingStyle.Back)
			self:tween(switch, 0.16, { BackgroundColor3 = bg })
			self:tween(switchStroke, 0.16, {
				Transparency = on and 0.1 or 0.45,
				Color        = on and Theme.accent or Theme.stroke,
			})
		else
			knob.Position             = pos
			knob.BackgroundColor3     = knobC
			switch.BackgroundColor3   = bg
			switchStroke.Transparency = on and 0.1 or 0.45
			switchStroke.Color        = on and Theme.accent or Theme.stroke
		end
	end
	apply(false)
	self:connect(switch.MouseButton1Click, function()
		self:pulse(switch)
		setter(not getter())
		apply(true)
		if onChanged then onChanged() end
	end)
	return apply
end

function App:createStepper(parent, title, desc, getter, setter)
	local row = Instance.new("Frame")
	row.BackgroundColor3       = Theme.glass
	row.BackgroundTransparency = 0.18
	row.BorderSizePixel = 0
	row.Size   = UDim2.new(1, 0, 0, 64)
	row.ZIndex = 103
	row.Parent = parent
	self:corner(row, 13)
	self:stroke(row, 0.55, Theme.stroke)
	self:sheen(row, 0.84, 1.0, 90)

	local titleLabel = self:text(row, title, 12, "medium", Theme.text)
	titleLabel.Position = UDim2.new(0, 12, 0, 8)
	titleLabel.Size     = UDim2.new(1, -154, 0, 18)
	titleLabel.ZIndex   = 104

	local descLabel = self:text(row, desc, 10, nil, Theme.dim)
	descLabel.Position = UDim2.new(0, 12, 0, 31)
	descLabel.Size     = UDim2.new(1, -154, 0, 18)
	descLabel.ZIndex   = 104

	local control = Instance.new("Frame")
	control.BackgroundTransparency = 1
	control.Position = UDim2.new(1, -142, 0.5, -17)
	control.Size     = UDim2.fromOffset(130, 34)
	control.ZIndex   = 104
	control.Parent   = row

	local minus, minusStroke, minusScale = self:button(control, "−", 9)
	minus.Position = UDim2.fromOffset(0, 0)
	minus.Size     = UDim2.fromOffset(34, 34)
	minus.TextSize = 16
	minus.ZIndex   = 105
	self:bindButtonMotion(minus, minusStroke, minusScale)

	local valueLabel = self:text(control, tostring(getter()), 12, "bold", Theme.accentBright)
	valueLabel.TextXAlignment = Enum.TextXAlignment.Center
	valueLabel.Position = UDim2.fromOffset(38, 0)
	valueLabel.Size     = UDim2.fromOffset(54, 34)
	valueLabel.ZIndex   = 105

	local plus, plusStroke, plusScale = self:button(control, "+", 9)
	plus.Position = UDim2.fromOffset(96, 0)
	plus.Size     = UDim2.fromOffset(34, 34)
	plus.TextSize = 15
	plus.ZIndex   = 105
	self:bindButtonMotion(plus, plusStroke, plusScale)

	local function change(delta)
		setter(math.clamp(getter() + delta, 10, 100))
		valueLabel.Text  = tostring(getter())
		self.State.cache = {}
		self:refreshCurrent()
	end
	self:connect(minus.MouseButton1Click, function() self:pulse(minus); change(-10) end)
	self:connect(plus.MouseButton1Click,  function() self:pulse(plus);  change( 10) end)
end

-- =============================================================================
-- Channel buttons / skeleton loader
-- =============================================================================
function App:createChannelButton(channel, order)
	local btn = Instance.new("TextButton")
	btn.AutoButtonColor        = false
	btn.BackgroundColor3       = Theme.glass
	btn.BackgroundTransparency = 0.16
	btn.BorderSizePixel  = 0
	btn.ClipsDescendants = true
	btn.LayoutOrder      = order
	btn.Size = UDim2.new(1, 0, 0, 60)
	btn.Text = ""
	btn.Parent = self.UI.ChannelList
	self:corner(btn, 13)
	local stroke = self:stroke(btn, 0.65, Theme.stroke)
	self:sheen(btn, 0.82, 1.0, 90)
	local scale  = Instance.new("UIScale")
	scale.Scale  = 1
	scale.Parent = btn

	local indicator = Instance.new("Frame")
	indicator.AnchorPoint = Vector2.new(0, 0.5)
	indicator.BackgroundColor3       = Theme.accent
	indicator.BackgroundTransparency = 0.65
	indicator.BorderSizePixel = 0
	indicator.Position = UDim2.new(0, 0, 0.5, 0)
	indicator.Size     = UDim2.new(0, 3, 0, 8)
	indicator.Parent   = btn
	self:corner(indicator, 3)

	local name = self:text(btn, channel.name, 12, "bold", Theme.text)
	name.Position = UDim2.new(0, 14, 0, 9)
	name.Size     = UDim2.new(1, -28, 0, 20)

	local path = self:text(btn,
		self.Options.showPath and channel.path or channel.label,
		10, nil, Theme.muted)
	path.Position     = UDim2.new(0, 14, 0, 31)
	path.Size         = UDim2.new(1, -28, 0, 17)
	path.TextTruncate = Enum.TextTruncate.AtEnd

	self:connect(btn.MouseEnter, function()
		if not self.State.currentChannel
			or self.State.currentChannel.key ~= channel.key then
			self:tween(btn, 0.14, { BackgroundColor3 = Theme.glassHover })
		end
		self:tween(scale, 0.14, { Scale = 1.018 })
	end)
	self:connect(btn.MouseLeave, function()
		local sel = self.State.currentChannel
			and self.State.currentChannel.key == channel.key
		self:tween(btn, 0.14, {
			BackgroundColor3 = sel and Theme.glassActive or Theme.glass,
		})
		self:tween(scale, 0.14, { Scale = 1 })
	end)
	self:connect(btn.MouseButton1Click, function()
		self:pulse(btn)
		self:openChannel(channel, false)
	end)

	table.insert(self.State.channelButtons, {
		button = btn, stroke = stroke, indicator = indicator,
		name = name, path = path, channel = channel,
	})
end

function App:createLoadingCards(parent)
	for i = 1, 5 do
		local card = Instance.new("CanvasGroup")
		card.BackgroundColor3       = Theme.glass
		card.BackgroundTransparency = 0.2
		card.BorderSizePixel  = 0
		card.GroupTransparency = 0.12
		card.LayoutOrder = i
		card.Size = UDim2.new(1, 0, 0, 72)
		card.Parent = parent
		self:corner(card, 14)
		self:stroke(card, 0.55, Theme.stroke)
		self:sheen(card, 0.84, 1.0, 90)

		local shortBar = Instance.new("Frame")
		shortBar.BackgroundColor3       = Theme.accent
		shortBar.BackgroundTransparency = 0.6
		shortBar.BorderSizePixel = 0
		shortBar.Position = UDim2.fromOffset(14, 15)
		shortBar.Size     = UDim2.fromOffset(102, 10)
		shortBar.Parent   = card
		self:corner(shortBar, 5)

		local longBar = Instance.new("Frame")
		longBar.BackgroundColor3       = Theme.stroke
		longBar.BackgroundTransparency = 0.45
		longBar.BorderSizePixel = 0
		longBar.Position = UDim2.fromOffset(14, 39)
		longBar.Size     = UDim2.new(1, -150 - (i % 3) * 36, 0, 9)
		longBar.Parent   = card
		self:corner(longBar, 5)

		local actionBar = Instance.new("Frame")
		actionBar.BackgroundColor3       = Theme.accentDeep
		actionBar.BackgroundTransparency = 0.45
		actionBar.BorderSizePixel = 0
		actionBar.Position = UDim2.new(1, -108, 0.5, -14)
		actionBar.Size     = UDim2.fromOffset(94, 28)
		actionBar.Parent   = card
		self:corner(actionBar, 9)
	end
end

function App:bindCameraViewport()
	dropScope("camera_viewport")
	if not (WS and WS.CurrentCamera) then return end
	track("camera_viewport",
		WS.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			self:updateScale()
		end)
	)
end

-- =============================================================================
-- Build the UI
-- =============================================================================
function App:createUI()
	-- Lighting blur
	if Lighting then
		local existing = Lighting:FindFirstChild("NA_VersionPicker_Blur")
		if existing then pcall(function() existing:Destroy() end) end
		local blur = Instance.new("BlurEffect")
		blur.Name   = "NA_VersionPicker_Blur"
		blur.Size   = 0
		blur.Parent = Lighting
		self.UI.Blur = blur
	end

	-- ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name           = "NA_VersionPicker"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn   = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Global
	self.UI.Gui = gui
	pcall(function() protectGui(gui) end)

	-- Backdrop
	local backdrop = Instance.new("Frame")
	backdrop.BackgroundColor3       = Theme.backdrop
	backdrop.BackgroundTransparency = 1
	backdrop.BorderSizePixel        = 0
	backdrop.Size   = UDim2.fromScale(1, 1)
	backdrop.Parent = gui
	self.UI.Backdrop = backdrop

	-- Root
	local root = Instance.new("CanvasGroup")
	root.AnchorPoint            = Vector2.new(0.5, 0.5)
	root.BackgroundColor3       = Theme.void
	root.BackgroundTransparency = 0.04
	root.BorderSizePixel        = 0
	root.ClipsDescendants       = true
	root.GroupTransparency      = 1
	root.Position = UDim2.new(0.5, 0, 0.5, 12)
	root.Size     = UDim2.fromOffset(700, 480)
	root.Parent   = gui
	self:corner(root, 22)
	self:stroke(root, 0.1, Theme.accent, 1)

	local ambient = Instance.new("UIGradient")
	ambient.Rotation = 90
	ambient.Color    = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0,  Theme.accentDeep),
		ColorSequenceKeypoint.new(0.35, Theme.void),
		ColorSequenceKeypoint.new(1.0,  Theme.void),
	})
	ambient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.55),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	ambient.Parent = root
	self.UI.Root = root

	local rootScale = Instance.new("UIScale")
	rootScale.Scale  = 0.94
	rootScale.Parent = root
	self.UI.RootScale = rootScale

	-- Topbar
	local topbar = Instance.new("Frame")
	topbar.BackgroundColor3       = Theme.glass
	topbar.BackgroundTransparency = 0.08
	topbar.BorderSizePixel        = 0
	topbar.Size   = UDim2.new(1, 0, 0, 66)
	topbar.Parent = root
	self:sheen(topbar, 0.76, 1.0, 90)

	local topDivider = Instance.new("Frame")
	topDivider.BackgroundColor3       = Theme.accent
	topDivider.BackgroundTransparency = 0.72
	topDivider.BorderSizePixel        = 0
	topDivider.Position = UDim2.new(0, 0, 1, -1)
	topDivider.Size     = UDim2.new(1, 0, 0, 1)
	topDivider.Parent   = topbar

	local logo = Instance.new("Frame")
	logo.BackgroundColor3 = Theme.accentDeep
	logo.BorderSizePixel  = 0
	logo.Position = UDim2.fromOffset(14, 13)
	logo.Size     = UDim2.fromOffset(40, 40)
	logo.Parent   = topbar
	self:corner(logo, 12)
	self:stroke(logo, 0.25, Theme.accentBright)
	self:accentGlow(logo, 0.55, 135)

	local logoText = self:text(logo, "NA", 13, "bold", Theme.white)
	logoText.TextXAlignment = Enum.TextXAlignment.Center
	logoText.Size   = UDim2.fromScale(1, 1)
	logoText.ZIndex = 2

	local title = self:text(topbar, "Version Picker", 15, "bold", Theme.white)
	title.Position = UDim2.fromOffset(66, 11)
	title.Size     = UDim2.fromOffset(230, 22)

	local subtitle = self:text(topbar, "Nameless Admin release archive", 10, nil, Theme.muted)
	subtitle.Position = UDim2.fromOffset(66, 33)
	subtitle.Size     = UDim2.fromOffset(260, 18)

	-- Status pill
	local statusPill = Instance.new("Frame")
	statusPill.BackgroundColor3       = Theme.glassHigh
	statusPill.BackgroundTransparency = 0.18
	statusPill.BorderSizePixel        = 0
	statusPill.Position = UDim2.new(1, -362, 0.5, -15)
	statusPill.Size     = UDim2.fromOffset(188, 30)
	statusPill.Parent   = topbar
	self:corner(statusPill, 15)
	self:stroke(statusPill, 0.55, Theme.stroke)
	self:sheen(statusPill, 0.82, 1.0, 90)

	local statusDot = Instance.new("Frame")
	statusDot.AnchorPoint              = Vector2.new(0.5, 0.5)
	statusDot.BackgroundColor3         = Theme.accentBright
	statusDot.BackgroundTransparency   = 0.28
	statusDot.BorderSizePixel          = 0
	statusDot.Position = UDim2.new(0, 15, 0.5, 0)
	statusDot.Size     = UDim2.fromOffset(6, 6)
	statusDot.Parent   = statusPill
	self:corner(statusDot, 4)
	self.UI.StatusDot = statusDot

	local statusText = self:text(statusPill, "Ready", 10, "medium", Theme.muted)
	statusText.Position     = UDim2.fromOffset(27, 0)
	statusText.Size         = UDim2.new(1, -36, 1, 0)
	statusText.TextTruncate = Enum.TextTruncate.AtEnd
	self.UI.StatusText = statusText

	local settingsBtn, settingsStroke, settingsScale = self:button(topbar, "SETTINGS", 10)
	settingsBtn.Position = UDim2.new(1, -164, 0.5, -15)
	settingsBtn.Size     = UDim2.fromOffset(82, 30)
	self:bindButtonMotion(settingsBtn, settingsStroke, settingsScale)
	self.UI.SettingsButton = settingsBtn

	local minimizeBtn, minStroke, minScale = self:button(topbar, "—", 10)
	minimizeBtn.Position = UDim2.new(1, -74, 0.5, -15)
	minimizeBtn.Size     = UDim2.fromOffset(30, 30)
	minimizeBtn.TextSize = 15
	self:bindButtonMotion(minimizeBtn, minStroke, minScale)
	self.UI.MinimizeButton = minimizeBtn

	local closeBtn, closeStroke, closeScale = self:button(topbar, "×", 10)
	closeBtn.Position = UDim2.new(1, -38, 0.5, -15)
	closeBtn.Size     = UDim2.fromOffset(30, 30)
	closeBtn.TextSize = 17
	self:bindButtonMotion(closeBtn, closeStroke, closeScale, nil, Theme.danger)
	self.UI.CloseButton = closeBtn

	-- Body
	local body = Instance.new("Frame")
	body.BackgroundTransparency = 1
	body.Position = UDim2.new(0, 0, 0, 66)
	body.Size     = UDim2.new(1, 0, 1, -66)
	body.Parent   = root
	self.UI.Body = body

	-- Sidebar
	local sidebar = Instance.new("Frame")
	sidebar.BackgroundColor3       = Theme.glass
	sidebar.BackgroundTransparency = 0.12
	sidebar.BorderSizePixel        = 0
	sidebar.Size   = UDim2.new(0, 190, 1, 0)
	sidebar.Parent = body
	self:sheen(sidebar, 0.80, 1.0, 90)

	local sideDivider = Instance.new("Frame")
	sideDivider.BackgroundColor3       = Theme.accent
	sideDivider.BackgroundTransparency = 0.72
	sideDivider.BorderSizePixel        = 0
	sideDivider.Position = UDim2.new(1, -1, 0, 0)
	sideDivider.Size     = UDim2.new(0, 1, 1, 0)
	sideDivider.Parent   = sidebar

	local channelsHeader = self:text(sidebar, "CHANNELS", 9, "bold", Theme.accent)
	channelsHeader.Position = UDim2.fromOffset(14, 15)
	channelsHeader.Size     = UDim2.new(1, -28, 0, 18)

	local channelList = Instance.new("Frame")
	channelList.BackgroundTransparency = 1
	channelList.Position = UDim2.fromOffset(12, 42)
	channelList.Size     = UDim2.new(1, -24, 0, 138)
	channelList.Parent   = sidebar
	self.UI.ChannelList = channelList

	local channelLayout = Instance.new("UIListLayout")
	channelLayout.Padding   = UDim.new(0, 8)
	channelLayout.SortOrder = Enum.SortOrder.LayoutOrder
	channelLayout.Parent    = channelList

	local sideInfo = Instance.new("Frame")
	sideInfo.BackgroundColor3       = Theme.glassHigh
	sideInfo.BackgroundTransparency = 0.18
	sideInfo.BorderSizePixel = 0
	sideInfo.Position = UDim2.new(0, 12, 1, -96)
	sideInfo.Size     = UDim2.new(1, -24, 0, 82)
	sideInfo.Parent   = sidebar
	self:corner(sideInfo, 13)
	self:stroke(sideInfo, 0.55, Theme.stroke)
	self:sheen(sideInfo, 0.82, 1.0, 90)

	local infoTitle = self:text(sideInfo, "Archive access", 11, "bold", Theme.accentBright)
	infoTitle.Position = UDim2.fromOffset(12, 8)
	infoTitle.Size     = UDim2.new(1, -24, 0, 18)

	local infoText = self:text(sideInfo,
		"Search, copy, and load any published commit.", 10, nil, Theme.muted)
	infoText.Position       = UDim2.fromOffset(12, 29)
	infoText.Size           = UDim2.new(1, -24, 0, 40)
	infoText.TextWrapped    = true
	infoText.TextYAlignment = Enum.TextYAlignment.Top

	-- Content
	local content = Instance.new("Frame")
	content.BackgroundColor3       = Theme.void
	content.BackgroundTransparency = 0.08
	content.BorderSizePixel        = 0
	content.Position = UDim2.fromOffset(190, 0)
	content.Size     = UDim2.new(1, -190, 1, 0)
	content.Parent   = body

	local contentHeader = Instance.new("Frame")
	contentHeader.BackgroundTransparency = 1
	contentHeader.Position = UDim2.fromOffset(16, 12)
	contentHeader.Size     = UDim2.new(1, -32, 0, 54)
	contentHeader.Parent   = content

	local channelTitle = self:text(contentHeader, "No channel selected", 16, "bold", Theme.white)
	channelTitle.Size = UDim2.new(1, -100, 0, 24)
	self.UI.ChannelTitle = channelTitle

	local channelPath = self:text(contentHeader, "", 10, nil, Theme.muted)
	channelPath.Position = UDim2.fromOffset(0, 27)
	channelPath.Size     = UDim2.new(1, -100, 0, 18)
	self.UI.ChannelPath = channelPath

	local refreshBtn, refStroke, refScale = self:button(contentHeader, "REFRESH", 10)
	refreshBtn.Position = UDim2.new(1, -88, 0, 5)
	refreshBtn.Size     = UDim2.fromOffset(88, 34)
	self:bindButtonMotion(refreshBtn, refStroke, refScale)
	self.UI.RefreshButton = refreshBtn

	-- Search
	local searchShell = Instance.new("Frame")
	searchShell.BackgroundColor3       = Theme.glass
	searchShell.BackgroundTransparency = 0.18
	searchShell.BorderSizePixel        = 0
	searchShell.Position = UDim2.fromOffset(16, 73)
	searchShell.Size     = UDim2.new(1, -32, 0, 40)
	searchShell.Parent   = content
	self:corner(searchShell, 12)
	local searchStroke = self:stroke(searchShell, 0.55, Theme.stroke)
	self:sheen(searchShell, 0.80, 1.0, 90)

	local searchGlyph = self:text(searchShell, "⌕", 17, nil, Theme.accent)
	searchGlyph.TextXAlignment = Enum.TextXAlignment.Center
	searchGlyph.Position = UDim2.fromOffset(8, 0)
	searchGlyph.Size     = UDim2.fromOffset(30, 40)

	local searchBox = Instance.new("TextBox")
	searchBox.BackgroundTransparency = 1
	searchBox.BorderSizePixel = 0
	searchBox.ClearTextOnFocus = false
	searchBox.Font             = Enum.Font.Gotham
	searchBox.PlaceholderColor3 = Theme.dim
	searchBox.PlaceholderText   = "Search SHA, commit message, or date"
	searchBox.Position = UDim2.fromOffset(40, 0)
	searchBox.Size     = UDim2.new(1, -96, 1, 0)
	searchBox.Text     = ""
	searchBox.TextColor3    = Theme.text
	searchBox.TextSize      = 11
	searchBox.TextXAlignment = Enum.TextXAlignment.Left
	searchBox.Parent   = searchShell
	self.UI.SearchBox = searchBox

	local resultCount = self:text(searchShell, "0", 10, "bold", Theme.dim)
	resultCount.TextXAlignment = Enum.TextXAlignment.Right
	resultCount.Position = UDim2.new(1, -50, 0, 0)
	resultCount.Size     = UDim2.fromOffset(38, 40)
	self.UI.ResultCount = resultCount

	-- List viewport
	local listViewport = Instance.new("Frame")
	listViewport.BackgroundTransparency = 1
	listViewport.ClipsDescendants = true
	listViewport.Position = UDim2.fromOffset(16, 121)
	listViewport.Size     = UDim2.new(1, -32, 1, -135)
	listViewport.Parent   = content
	self.UI.ListViewport = listViewport

	local commitList = Instance.new("ScrollingFrame")
	commitList.BackgroundTransparency = 1
	commitList.BorderSizePixel = 0
	commitList.CanvasSize = UDim2.fromOffset(0, 0)
	commitList.ScrollBarImageColor3       = Theme.accent
	commitList.ScrollBarImageTransparency = 0.7
	commitList.ScrollBarThickness = 2
	commitList.Size = UDim2.fromScale(1, 1)
	commitList.TopImage = ""
	commitList.MidImage = ""
	commitList.BottomImage = ""
	commitList.Parent = listViewport
	self:padding(commitList, 0, 4, 0, 10)
	self.UI.CommitList = commitList

	local cardLayout = Instance.new("UIListLayout")
	cardLayout.Padding   = UDim.new(0, 8)
	cardLayout.SortOrder = Enum.SortOrder.LayoutOrder
	cardLayout.Parent    = commitList
	self.UI.CardLayout = cardLayout

	local loadingLayer = Instance.new("Frame")
	loadingLayer.BackgroundTransparency = 1
	loadingLayer.Size    = UDim2.fromScale(1, 1)
	loadingLayer.Visible = false
	loadingLayer.Parent  = listViewport
	self.UI.LoadingLayer = loadingLayer
	self:padding(loadingLayer, 0, 4, 0, 10)

	local loadingLayout = Instance.new("UIListLayout")
	loadingLayout.Padding   = UDim.new(0, 8)
	loadingLayout.SortOrder = Enum.SortOrder.LayoutOrder
	loadingLayout.Parent    = loadingLayer
	self:createLoadingCards(loadingLayer)

	local emptyState = Instance.new("Frame")
	emptyState.BackgroundTransparency = 1
	emptyState.AnchorPoint = Vector2.new(0.5, 0.5)
	emptyState.Position    = UDim2.fromScale(0.5, 0.46)
	emptyState.Size        = UDim2.fromOffset(260, 100)
	emptyState.Visible     = false
	emptyState.Parent      = listViewport
	self.UI.EmptyState = emptyState

	local emptyIcon = self:text(emptyState, "⌕", 25, nil, Theme.accent)
	emptyIcon.TextXAlignment = Enum.TextXAlignment.Center
	emptyIcon.Size = UDim2.new(1, 0, 0, 36)

	local emptyTitle = self:text(emptyState, "No matching commits", 12, "bold", Theme.text)
	emptyTitle.TextXAlignment = Enum.TextXAlignment.Center
	emptyTitle.Position = UDim2.fromOffset(0, 38)
	emptyTitle.Size     = UDim2.new(1, 0, 0, 20)

	local emptyDesc = self:text(emptyState,
		"Try a different SHA, message, or date.", 10, nil, Theme.muted)
	emptyDesc.TextXAlignment = Enum.TextXAlignment.Center
	emptyDesc.Position = UDim2.fromOffset(0, 61)
	emptyDesc.Size     = UDim2.new(1, 0, 0, 18)

	-- Toast
	local toast = Instance.new("CanvasGroup")
	toast.AnchorPoint              = Vector2.new(0.5, 1)
	toast.BackgroundColor3         = Theme.glassActive
	toast.BackgroundTransparency   = 0.08
	toast.BorderSizePixel          = 0
	toast.GroupTransparency        = 1
	toast.Position = UDim2.new(0.5, 0, 1, -8)
	toast.Size     = UDim2.fromOffset(300, 36)
	toast.Visible  = false
	toast.ZIndex   = 90
	toast.Parent   = root
	self:corner(toast, 12)
	self:stroke(toast, 0.25, Theme.accentBright)
	self:sheen(toast, 0.78, 1.0, 90)
	local toastText = self:text(toast, "", 11, "medium", Theme.text)
	toastText.TextXAlignment = Enum.TextXAlignment.Center
	toastText.Size   = UDim2.fromScale(1, 1)
	toastText.ZIndex = 91
	self.UI.Toast     = toast
	self.UI.ToastText = toastText

	-- Settings overlay + drawer
	local overlay = Instance.new("Frame")
	overlay.BackgroundColor3       = Theme.backdrop
	overlay.BackgroundTransparency = 1
	overlay.BorderSizePixel        = 0
	overlay.Size    = UDim2.fromScale(1, 1)
	overlay.Visible = false
	overlay.ZIndex  = 100
	overlay.Parent  = root
	self.UI.SettingsOverlay = overlay

	local drawer = Instance.new("Frame")
	drawer.BackgroundColor3       = Theme.glass
	drawer.BackgroundTransparency = 0.05
	drawer.BorderSizePixel        = 0
	drawer.Position = UDim2.new(1, 20, 0, 0)
	drawer.Size     = UDim2.fromOffset(374, 480)
	drawer.ZIndex   = 101
	drawer.Parent   = root
	self:stroke(drawer, 0.25, Theme.accent)
	self:sheen(drawer, 0.76, 1.0, 90)
	self.UI.SettingsDrawer = drawer

	local drawerHeader = Instance.new("Frame")
	drawerHeader.BackgroundTransparency = 1
	drawerHeader.Size   = UDim2.new(1, 0, 0, 62)
	drawerHeader.ZIndex = 102
	drawerHeader.Parent = drawer

	local settingsTitle = self:text(drawerHeader, "Settings", 16, "bold", Theme.white)
	settingsTitle.Position = UDim2.fromOffset(16, 10)
	settingsTitle.Size     = UDim2.new(1, -70, 0, 22)
	settingsTitle.ZIndex   = 103

	local settingsSubtitle = self:text(drawerHeader,
		"Picker behavior and presentation", 10, nil, Theme.muted)
	settingsSubtitle.Position = UDim2.fromOffset(16, 32)
	settingsSubtitle.Size     = UDim2.new(1, -70, 0, 18)
	settingsSubtitle.ZIndex   = 103

	local drawerClose, drawerCloseStroke, drawerCloseScale = self:button(drawerHeader, "×", 10)
	drawerClose.Position = UDim2.new(1, -46, 0, 14)
	drawerClose.Size     = UDim2.fromOffset(32, 32)
	drawerClose.TextSize = 17
	drawerClose.ZIndex   = 103
	self:bindButtonMotion(drawerClose, drawerCloseStroke, drawerCloseScale)

	local settingsList = Instance.new("ScrollingFrame")
	settingsList.BackgroundTransparency = 1
	settingsList.BorderSizePixel = 0
	settingsList.Position = UDim2.new(0, 0, 0, 62)
	settingsList.Size     = UDim2.new(1, 0, 1, -62)
	settingsList.ScrollBarImageColor3       = Theme.accent
	settingsList.ScrollBarImageTransparency = 0.78
	settingsList.ScrollBarThickness         = 2
	settingsList.TopImage = ""
	settingsList.MidImage = ""
	settingsList.BottomImage = ""
	settingsList.ZIndex = 102
	settingsList.Parent = drawer
	self:padding(settingsList, 14, 14, 8, 16)

	local settingsLayout = Instance.new("UIListLayout")
	settingsLayout.Padding   = UDim.new(0, 8)
	settingsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	settingsLayout.Parent    = settingsList

	self:createToggle(settingsList, "Blur background", "Softens the game behind the picker",
		function() return self.Options.blur end,
		function(v) self.Options.blur = v end,
		function() self:updateBlur() end)
	self:createToggle(settingsList, "Reduce motion", "Uses shorter, simpler transitions",
		function() return self.Options.reduceMotion end,
		function(v) self.Options.reduceMotion = v end)
	self:createToggle(settingsList, "Confirm before loading", "Requires a second click on LOAD",
		function() return self.Options.confirmLoad end,
		function(v) self.Options.confirmLoad = v end)
	self:createToggle(settingsList, "Close after loading", "Closes the picker after a successful load",
		function() return self.Options.autoClose end,
		function(v) self.Options.autoClose = v end)
	self:createToggle(settingsList, "Cache commit lists", "Reuses fetched data when switching channels",
		function() return self.Options.cacheCommits end,
		function(v) self.Options.cacheCommits = v end)
	self:createToggle(settingsList, "Show file paths", "Shows the source file under each channel",
		function() return self.Options.showPath end,
		function(v) self.Options.showPath = v end,
		function()
			self:updateChannelButtons()
			if self.State.currentChannel then
				self.UI.ChannelPath.Text = self.Options.showPath
					and self.State.currentChannel.path
					or (self.State.currentChannel.label .. " channel")
			end
		end)
	self:createToggle(settingsList, "Copy raw URL on load", "Copies the selected source URL automatically",
		function() return self.Options.copyRaw end,
		function(v) self.Options.copyRaw = v end)
	self:createToggle(settingsList, "Highlight newest commit", "Adds stronger contrast to the first result",
		function() return self.Options.highlightLatest end,
		function(v) self.Options.highlightLatest = v end,
		function() self:rebuildCurrent() end)
	self:createToggle(settingsList, "Compact commit cards", "Reduces card height and hides date text",
		function() return self.Options.compactRows end,
		function(v) self.Options.compactRows = v end,
		function() self:rebuildCurrent() end)
	self:createToggle(settingsList, "Show commit dates", "Displays the UTC author timestamp",
		function() return self.Options.showDate end,
		function(v) self.Options.showDate = v end,
		function() self:rebuildCurrent() end)
	self:createStepper(settingsList, "Commit count", "Number requested from GitHub",
		function() return self.Options.commitCount end,
		function(v) self.Options.commitCount = v end)

	local clearCacheBtn, clearStroke, clearScale = self:button(settingsList, "CLEAR COMMIT CACHE", 12)
	clearCacheBtn.BackgroundColor3 = Theme.glassHigh
	clearCacheBtn.Size   = UDim2.new(1, 0, 0, 42)
	clearCacheBtn.TextColor3 = Theme.text
	clearCacheBtn.ZIndex = 103
	self:bindButtonMotion(clearCacheBtn, clearStroke, clearScale)
	self:connect(clearCacheBtn.MouseButton1Click, function()
		self:pulse(clearCacheBtn)
		self.State.cache = {}
		self:toast("Commit cache cleared")
	end)

	-- Wiring
	self:connect(settingsLayout:GetPropertyChangedSignal("AbsoluteContentSize"), function()
		settingsList.CanvasSize = UDim2.fromOffset(0, settingsLayout.AbsoluteContentSize.Y + 24)
	end)
	self:connect(cardLayout:GetPropertyChangedSignal("AbsoluteContentSize"), function()
		self:updateCanvas()
	end)
	self:connect(searchBox.Focused, function()
		self:tween(searchStroke, 0.15, { Transparency = 0.15, Color = Theme.accentBright })
	end)
	self:connect(searchBox.FocusLost, function()
		self:tween(searchStroke, 0.15, { Transparency = 0.55, Color = Theme.stroke })
	end)
	self:connect(searchBox:GetPropertyChangedSignal("Text"), function()
		self.State.searchSerial += 1
		local id = self.State.searchSerial
		task.delay(0.08, function()
			if id == self.State.searchSerial and not self.State.closed then
				self:filterCards()
			end
		end)
	end)
	self:connect(refreshBtn.MouseButton1Click, function()
		self:pulse(refreshBtn); self:refreshCurrent()
	end)
	self:connect(settingsBtn.MouseButton1Click, function()
		self:pulse(settingsBtn); self:setSettingsOpen(true)
	end)
	self:connect(drawerClose.MouseButton1Click, function()
		self:pulse(drawerClose); self:setSettingsOpen(false)
	end)
	self:connect(overlay.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			self:setSettingsOpen(false)
		end
	end)
	self:connect(minimizeBtn.MouseButton1Click, function()
		self:pulse(minimizeBtn); self:setMinimized(not self.State.minimized)
	end)
	self:connect(closeBtn.MouseButton1Click, function()
		self:pulse(closeBtn); self:close(false)
	end)
	self:connect(backdrop.InputBegan, function(input)
		if self.State.settingsOpen
			and (input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch) then
			self:setSettingsOpen(false)
		end
	end)

	self:createChannelButton(self.Channels.main, 1)
	self:createChannelButton(self.Channels.test, 2)

	makeDraggable(root, topbar)
	self:updateScale()
	self:bindCameraViewport()
	if WS then
		self:connect(WS:GetPropertyChangedSignal("CurrentCamera"), function()
			self:updateScale()
			self:bindCameraViewport()
		end)
	end
end

-- =============================================================================
-- Entry point
-- =============================================================================
function App:start()
	self:createUI()
	if type(Env) == "table" then
		Env.__NA_VERSION_PICKER_CLOSE = function() self:close(true) end
	end
	self:updateBlur()
	local targetScale = self.UI.RootScale.Scale
	self.UI.RootScale.Scale = targetScale * 0.94
	self:tween(self.UI.Backdrop,  0.24, { BackgroundTransparency = 0.38 })
	self:tween(self.UI.RootScale, 0.34, { Scale = targetScale }, Enum.EasingStyle.Back)
	self:tween(self.UI.Root, 0.26, {
		GroupTransparency = 0,
		Position = UDim2.new(0.5, 0, 0.5, 0),
	}, Enum.EasingStyle.Quart)
	self:openChannel(self.Channels.main, false)
	task.delay(0.45, function()
		if not self.State.closed then self:toast("Version archive ready") end
	end)
end

App:start()