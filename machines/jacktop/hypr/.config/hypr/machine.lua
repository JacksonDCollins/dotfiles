require("machine.monitors")

local ac = io.open("/sys/class/power_supply/ACAD/online", "r")
local on_battery = ac and ac:read("*l") == "0"
if ac then
	ac:close()
end
if on_battery then
	hl.monitor({ output = "eDP-1", mode = "1920x1080@60", position = "auto", scale = 1 })
	hl.config({
		animations = { enabled = false },
		decoration = { blur = { enabled = false }, shadow = { enabled = false } },
		render = { direct_scanout = 1 },
	})
end
