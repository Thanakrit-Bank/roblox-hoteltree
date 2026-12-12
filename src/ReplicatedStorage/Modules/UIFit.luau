--!strict
-- UIFit: fits a fixed-size desktop panel to the current viewport (phone/tablet/desktop).
-- Default: one UIScale = min(1, (vp.X-16)/deskW, (vp.Y-GUI_INSET-16)/deskH).
-- opts.mobileFull: keep scale 1 and shrink the panel height to the usable height instead.
-- Viewport only (no TouchEnabled). Re-applies on ViewportSize change; call the returned function to stop.

local UIFit = {}

UIFit.GUI_INSET = 58
local MARGIN = 16

export type FitOpts = { mobileFull: boolean? }
export type FitResult = { scale: number, width: number, height: number }

function UIFit.compute(vp: Vector2, deskW: number, deskH: number, opts: FitOpts?): FitResult
	local usableW = vp.X - MARGIN
	local usableH = vp.Y - UIFit.GUI_INSET - MARGIN
	if opts and opts.mobileFull then
		return {
			scale = 1,
			width = math.max(0, math.min(deskW, usableW)),
			height = math.max(0, math.min(deskH, usableH)),
		}
	end
	local scale = math.max(0.01, math.min(1, usableW / deskW, usableH / deskH))
	return { scale = scale, width = deskW, height = deskH }
end

function UIFit.fit(panel: GuiObject, deskW: number, deskH: number, opts: FitOpts?): () -> ()
	local uiScale = panel:FindFirstChildOfClass("UIScale")
	if not uiScale then
		local s = Instance.new("UIScale")
		s.Parent = panel
		uiScale = s
	end
	local scaleObj = uiScale :: UIScale

	local vpConn: RBXScriptConnection? = nil

	local function apply()
		local cam = workspace.CurrentCamera
		if not cam then return end
		local r = UIFit.compute(cam.ViewportSize, deskW, deskH, opts)
		scaleObj.Scale = r.scale
		panel.Size = UDim2.fromOffset(r.width, r.height)
	end

	local function bindCamera()
		if vpConn then vpConn:Disconnect() end
		vpConn = nil
		local cam = workspace.CurrentCamera
		if cam then
			vpConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(apply)
		end
		apply()
	end

	local camConn = workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera)
	bindCamera()

	return function()
		camConn:Disconnect()
		if vpConn then vpConn:Disconnect() end
		vpConn = nil
	end
end

return UIFit
