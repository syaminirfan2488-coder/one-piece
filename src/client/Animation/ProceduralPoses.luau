--[[
	ProceduralPoses
	Fallback animation used whenever AnimationConfig has no asset ID for a key.
	Each pose is a list of keyframes that rotate R15 Motor6D joints relative to
	their rest pose. Joints not listed in a keyframe ease back to rest.

	Duration may be a number (seconds) or "windup", which is replaced by the
	attack's configured windup so the pose always lines up with the hitbox.
	A final keyframe with Hold = true keeps the pose until stopped (Block).

	Angle conventions (R15, C0 space):
	  Shoulder X+  raises the arm forward     Shoulder Z+  swings it outward (right arm)
	  Waist Y+     twists the torso left      Waist X-     bends forward
]]

local rad = math.rad
local A = CFrame.Angles

local ProceduralPoses = {}

ProceduralPoses.ReturnTime = 0.16

ProceduralPoses.Joints = {
	Root = "LowerTorso",
	Waist = "UpperTorso",
	Neck = "Head",
	RightShoulder = "RightUpperArm",
	LeftShoulder = "LeftUpperArm",
	RightElbow = "RightLowerArm",
	LeftElbow = "LeftLowerArm",
	RightHip = "RightUpperLeg",
	LeftHip = "LeftUpperLeg",
}

local quad = Enum.EasingStyle.Quad
local quart = Enum.EasingStyle.Quart
local back = Enum.EasingStyle.Back

-- stylua: ignore start
ProceduralPoses.Poses = {
	-- Horizontal slash right -> left
	M1_1 = {
		{ Duration = "windup", Style = quad, Joints = {
			Waist = A(0, rad(-32), 0), RightShoulder = A(rad(80), 0, rad(65)), RightElbow = A(rad(25), 0, 0),
			LeftShoulder = A(rad(20), 0, rad(-20)),
		} },
		{ Duration = 0.07, Style = quart, Joints = {
			Waist = A(0, rad(38), 0), RightShoulder = A(rad(85), 0, rad(-35)), LeftShoulder = A(rad(-10), 0, rad(-25)),
		} },
		{ Duration = 0.1, Style = quad, Joints = {
			Waist = A(0, rad(30), 0), RightShoulder = A(rad(70), 0, rad(-30)),
		} },
	},
	-- Backhand left -> right
	M1_2 = {
		{ Duration = "windup", Style = quad, Joints = {
			Waist = A(0, rad(32), 0), RightShoulder = A(rad(85), 0, rad(-40)), RightElbow = A(rad(40), 0, 0),
		} },
		{ Duration = 0.07, Style = quart, Joints = {
			Waist = A(0, rad(-36), 0), RightShoulder = A(rad(80), 0, rad(70)),
		} },
		{ Duration = 0.1, Style = quad, Joints = {
			Waist = A(0, rad(-28), 0), RightShoulder = A(rad(70), 0, rad(60)),
		} },
	},
	-- Rising overhead chop
	M1_3 = {
		{ Duration = "windup", Style = quad, Joints = {
			Waist = A(rad(12), 0, 0), RightShoulder = A(rad(170), 0, rad(10)), RightElbow = A(rad(30), 0, 0),
			LeftShoulder = A(rad(40), 0, rad(-15)),
		} },
		{ Duration = 0.07, Style = quart, Joints = {
			Waist = A(rad(-18), 0, 0), RightShoulder = A(rad(45), 0, 0), Neck = A(rad(-10), 0, 0),
		} },
		{ Duration = 0.1, Style = quad, Joints = {
			Waist = A(rad(-12), 0, 0), RightShoulder = A(rad(40), 0, rad(5)),
		} },
	},
	-- Spinning finisher (three keyframes so the lerp travels a full turn)
	Finisher = {
		{ Duration = "windup", Style = quad, Joints = {
			Root = A(0, rad(50), 0), RightShoulder = A(rad(90), 0, rad(85)), LeftShoulder = A(rad(20), 0, rad(-60)),
		} },
		{ Duration = 0.06, Style = Enum.EasingStyle.Linear, Joints = {
			Root = A(0, rad(-80), 0), RightShoulder = A(rad(90), 0, rad(85)), LeftShoulder = A(0, 0, rad(-70)),
		} },
		{ Duration = 0.06, Style = Enum.EasingStyle.Linear, Joints = {
			Root = A(0, rad(-200), 0), RightShoulder = A(rad(90), 0, rad(80)), LeftShoulder = A(0, 0, rad(-70)),
		} },
		{ Duration = 0.08, Style = quart, Joints = {
			Root = A(0, rad(-330), 0), RightShoulder = A(rad(80), 0, rad(30)), Waist = A(rad(-10), 0, 0),
		} },
		{ Duration = 0.14, Style = quad, Joints = {
			Waist = A(rad(-10), 0, 0), RightShoulder = A(rad(60), 0, rad(20)),
		} },
	},
	-- Big two-handed overhead
	Heavy = {
		{ Duration = "windup", Style = back, Joints = {
			Waist = A(rad(18), rad(-15), 0), RightShoulder = A(rad(195), 0, rad(15)), LeftShoulder = A(rad(170), 0, rad(-25)),
			RightElbow = A(rad(35), 0, 0), RightHip = A(0, 0, rad(-10)), LeftHip = A(rad(15), 0, 0),
		} },
		{ Duration = 0.08, Style = quart, Joints = {
			Waist = A(rad(-30), 0, 0), RightShoulder = A(rad(30), 0, 0), LeftShoulder = A(rad(40), 0, rad(10)),
			Neck = A(rad(-15), 0, 0), RightHip = A(rad(-20), 0, 0), LeftHip = A(rad(25), 0, 0),
		} },
		{ Duration = 0.2, Style = quad, Joints = {
			Waist = A(rad(-25), 0, 0), RightShoulder = A(rad(25), 0, 0), LeftShoulder = A(rad(35), 0, rad(10)),
		} },
	},
	-- Low-to-high uppercut slash
	Launcher = {
		{ Duration = "windup", Style = quad, Joints = {
			Waist = A(rad(-20), rad(-10), 0), RightShoulder = A(rad(-10), 0, rad(30)), RightHip = A(rad(20), 0, 0),
		} },
		{ Duration = 0.08, Style = quart, Joints = {
			Waist = A(rad(18), rad(10), 0), RightShoulder = A(rad(175), 0, rad(5)), Neck = A(rad(15), 0, 0),
		} },
		{ Duration = 0.12, Style = quad, Joints = {
			Waist = A(rad(12), 0, 0), RightShoulder = A(rad(160), 0, 0),
		} },
	},
	-- Downward air strike
	AirSlam = {
		{ Duration = "windup", Style = quad, Joints = {
			Waist = A(rad(15), 0, 0), RightShoulder = A(rad(185), 0, 0), LeftShoulder = A(rad(150), 0, 0),
		} },
		{ Duration = 0.08, Style = quart, Joints = {
			Waist = A(rad(-35), 0, 0), RightShoulder = A(rad(10), 0, 0), LeftShoulder = A(rad(20), 0, 0),
			RightHip = A(rad(-30), 0, 0), LeftHip = A(rad(40), 0, 0),
		} },
		{ Duration = 0.16, Style = quad, Joints = { Waist = A(rad(-25), 0, 0), RightShoulder = A(rad(20), 0, 0) } },
	},
	-- Forward thrust
	DashStrike = {
		{ Duration = "windup", Style = quad, Joints = {
			Waist = A(0, rad(-35), 0), RightShoulder = A(rad(70), 0, rad(40)), RightElbow = A(rad(80), 0, 0),
		} },
		{ Duration = 0.06, Style = quart, Joints = {
			Waist = A(rad(-10), rad(25), 0), RightShoulder = A(rad(92), 0, rad(-5)), RightElbow = A(0, 0, 0),
			LeftShoulder = A(rad(-30), 0, rad(-20)), RightHip = A(rad(30), 0, 0), LeftHip = A(rad(-25), 0, 0),
		} },
		{ Duration = 0.16, Style = quad, Joints = { Waist = A(0, rad(20), 0), RightShoulder = A(rad(85), 0, 0) } },
	},
	-- Fast riposte after a perfect block
	Counter = {
		{ Duration = "windup", Style = quad, Joints = {
			Waist = A(0, rad(40), 0), RightShoulder = A(rad(90), 0, rad(-50)),
		} },
		{ Duration = 0.06, Style = quart, Joints = {
			Waist = A(rad(-10), rad(-45), 0), RightShoulder = A(rad(95), 0, rad(80)),
		} },
		{ Duration = 0.16, Style = quad, Joints = { Waist = A(0, rad(-35), 0), RightShoulder = A(rad(80), 0, rad(70)) } },
	},

	Block = {
		{ Duration = 0.08, Style = quad, Hold = true, Joints = {
			Waist = A(rad(-6), rad(-15), 0), RightShoulder = A(rad(95), 0, rad(-55)), RightElbow = A(rad(45), 0, 0),
			LeftShoulder = A(rad(80), 0, rad(35)), LeftElbow = A(rad(60), 0, 0),
		} },
	},
	BlockImpact = {
		{ Duration = 0.04, Style = quad, Joints = {
			Waist = A(rad(10), rad(-15), 0), RightShoulder = A(rad(100), 0, rad(-60)), LeftShoulder = A(rad(85), 0, rad(35)),
		} },
	},
	Dodge = {
		{ Duration = 0.06, Style = quad, Joints = {
			Root = A(rad(-22), 0, 0), Waist = A(rad(-15), 0, 0), RightHip = A(rad(35), 0, 0), LeftHip = A(rad(-20), 0, 0),
			RightShoulder = A(rad(-25), 0, rad(15)), LeftShoulder = A(rad(-25), 0, rad(-15)),
		} },
		{ Duration = 0.14, Style = quad, Joints = { Root = A(rad(-12), 0, 0), Waist = A(rad(-8), 0, 0) } },
	},
	HitReact = {
		{ Duration = 0.04, Style = quad, Joints = {
			Waist = A(rad(18), rad(8), 0), Neck = A(rad(20), 0, 0), RightShoulder = A(rad(25), 0, rad(20)),
			LeftShoulder = A(rad(25), 0, rad(-20)),
		} },
		{ Duration = 0.12, Style = quad, Joints = { Waist = A(rad(10), 0, 0), Neck = A(rad(10), 0, 0) } },
	},
	HitReactBack = {
		{ Duration = 0.04, Style = quad, Joints = {
			Waist = A(rad(-20), rad(-6), 0), Neck = A(rad(-15), 0, 0), RightShoulder = A(rad(-20), 0, rad(15)),
			LeftShoulder = A(rad(-20), 0, rad(-15)),
		} },
		{ Duration = 0.12, Style = quad, Joints = { Waist = A(rad(-10), 0, 0) } },
	},
	Stagger = {
		{ Duration = 0.08, Style = quad, Joints = {
			Waist = A(rad(25), rad(-10), 0), Neck = A(rad(25), 0, 0), RightShoulder = A(rad(-30), 0, rad(40)),
			LeftShoulder = A(rad(-30), 0, rad(-40)),
		} },
		{ Duration = 0.5, Style = quad, Joints = { Waist = A(rad(18), 0, 0), Neck = A(rad(15), 0, 0) } },
	},
	-- Defeated enemy: knees buckle, torso folds, arms hang (held until despawn)
	Death = {
		{ Duration = 0.12, Style = quad, Joints = {
			Waist = A(rad(30), 0, 0), Neck = A(rad(30), 0, 0), RightShoulder = A(rad(-25), 0, rad(25)),
			LeftShoulder = A(rad(-25), 0, rad(-25)),
		} },
		{ Duration = 0.5, Style = quad, Hold = true, Joints = {
			Waist = A(rad(-40), 0, rad(8)), Neck = A(rad(-30), 0, 0), RightShoulder = A(rad(-10), 0, rad(10)),
			LeftShoulder = A(rad(-10), 0, rad(-10)), RightHip = A(rad(60), 0, 0), LeftHip = A(rad(70), 0, 0),
		} },
	},
	-- Boss intro / phase change: arms spread, chest out, head thrown back
	Roar = {
		{ Duration = 0.35, Style = quad, Joints = {
			Waist = A(rad(15), 0, 0), Neck = A(rad(20), 0, 0), RightShoulder = A(rad(-20), 0, rad(15)),
			LeftShoulder = A(rad(-20), 0, rad(-15)),
		} },
		{ Duration = 0.18, Style = back, Joints = {
			Waist = A(rad(-18), 0, 0), Neck = A(rad(-25), 0, 0), RightShoulder = A(rad(40), 0, rad(70)),
			LeftShoulder = A(rad(40), 0, rad(-70)), RightHip = A(rad(10), 0, 0), LeftHip = A(rad(-10), 0, 0),
		} },
		{ Duration = 1.0, Style = quad, Joints = {
			Waist = A(rad(-15), 0, 0), Neck = A(rad(-22), 0, 0), RightShoulder = A(rad(35), 0, rad(65)),
			LeftShoulder = A(rad(35), 0, rad(-65)),
		} },
	},
	Land = {
		{ Duration = 0.05, Style = quad, Joints = {
			Root = A(rad(-12), 0, 0), RightHip = A(rad(35), 0, 0), LeftHip = A(rad(35), 0, 0),
		} },
	},
}
-- stylua: ignore end

return ProceduralPoses
