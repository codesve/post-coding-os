-- Lark Meetings window helper
-- Triggered through hammerspoon://move-lark-windows

local M = {}

function M.init()
	hs.urlevent.bind("move-lark-windows", function()
		local screens = hs.screen.allScreens()
		if #screens < 2 then
			hs.alert.show("未检测到外接屏幕", 1)
			return
		end

		local app = hs.application.find("Lark Meetings")
		if not app then
			hs.alert.show("Lark 会议未运行", 1)
			return
		end

		-- Move every floating window to the next display
		for _, win in ipairs(app:allWindows()) do
			local f = win:frame()
			local sf = win:screen():frame()
			local isMainWindow = (f.w > sf.w * 0.8) or (f.h > sf.h * 0.8)

			if not isMainWindow then
				local target = win:screen():next()
				if target and target ~= win:screen() then
					win:moveToScreen(target, true, true, 0)
				end
			end
		end
	end)
end

return M
