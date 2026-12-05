--[[
	InputConfig
	Default bindings. Mobile buttons are built by UIController and call the
	same action names, so every platform drives identical logic.
]]

local InputConfig = {
	M1 = { Keys = { Enum.UserInputType.MouseButton1 }, Gamepad = { Enum.KeyCode.ButtonR2 } },
	Heavy = { Keys = { Enum.KeyCode.R }, Gamepad = { Enum.KeyCode.ButtonY } },
	Block = { Keys = { Enum.KeyCode.F }, Gamepad = { Enum.KeyCode.ButtonL2 } },
	Dodge = { Keys = { Enum.KeyCode.Q }, Gamepad = { Enum.KeyCode.ButtonB } },
	Sprint = { Keys = { Enum.KeyCode.LeftShift }, Gamepad = { Enum.KeyCode.ButtonL3 } },
	Walk = { Keys = { Enum.KeyCode.LeftControl }, Gamepad = {} },
	LockOn = {
		Keys = { Enum.KeyCode.T, Enum.UserInputType.MouseButton3 },
		Gamepad = { Enum.KeyCode.ButtonR3 },
	},
	Skill1 = { Keys = { Enum.KeyCode.Z }, Gamepad = { Enum.KeyCode.DPadLeft } },
	Skill2 = { Keys = { Enum.KeyCode.X }, Gamepad = { Enum.KeyCode.DPadUp } },
	Skill3 = { Keys = { Enum.KeyCode.C }, Gamepad = { Enum.KeyCode.DPadRight } },
	Skill4 = { Keys = { Enum.KeyCode.V }, Gamepad = { Enum.KeyCode.DPadDown } },
}

return InputConfig
