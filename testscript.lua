local RunService = game:GetService("RunService")
local workspace = game:GetService("Workspace")

local TARGET_NAME = "g00byo2" -- إذا تريد تغيّر الاسم غيّره هنا
local KILL_DELAY = 0.8
local HIDE_DELAY = 2.0
local VICTIM_DEBOUNCE = 4 -- منع تكرار الفعل لنفس الضحية خلال هذا الوقت (ثواني)

local localPlayer = Players.LocalPlayer
local targetPlayer = Players:FindFirstChild(TARGET_NAME)

if not targetPlayer then
	warn("[ClientKillHide] لم أجد اللاعب "..TARGET_NAME.." في هذا الجلسة.")
	return
end

-- جدول حفظ الاتصالات حتى نقدر نفكها عند الحاجة
local touchConnections = {}
local victimDebounce = {} -- userId -> true until debounce expires

local function getPlayerFromDescendant(desc)
	if not desc or not desc.Parent then return nil end
	local model = desc:FindFirstAncestorOfClass("Model")
	if not model then return nil end
	return Players:GetPlayerFromCharacter(model)
end

-- تنفيذ "قتل" محلي للضحية (تأثير محلي فقط)
local function localKillPlayer(victim)
	if not victim or not victim.Parent then return end
	local char = victim.Character
	if not char then return end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum then
		pcall(function()
			hum.Health = 0
			hum:ChangeState(Enum.HumanoidStateType.Dead)
		end)
	else
		-- لو ما فيه Humanoid حاول تقطيع المفاصل محليًا
		pcall(function()
			for _, part in ipairs(char:GetChildren()) do
				if part:IsA("BasePart") then
					pcall(function() part:BreakJoints() end)
				end
			end
		end)
	end
end

-- إخفاء أجزاء الضحية محليًا (بعد HIDE_DELAY)
local function hidePlayerPartsLocally(victim)
	if not victim or not victim.Parent then return end
	local char = victim.Character
	if not char then return end

	-- اجعل أجزاء الجسم شفافة وغير متصادمة، وأخفِ الديكالات والاكسسوارات والأدوات محليًا
	pcall(function()
		for _, obj in ipairs(char:GetDescendants()) do
			if obj:IsA("BasePart") then
				pcall(function()
					obj.Transparency = 1
					obj.CanCollide = false
				end)
			elseif obj:IsA("Decal") or obj:IsA("Texture") then
				pcall(function() obj.Transparency = 1 end)
			elseif obj:IsA("Accessory") then
				pcall(function()
					local h = obj:FindFirstChild("Handle")
					if h and h:IsA("BasePart") then
						h.Transparency = 1
						h.CanCollide = false
					end
				end)
			elseif obj:IsA("Clothing") then
				-- ننزع الملابس محليًا (حتى لا تظهر)
				pcall(function() obj.Parent = nil end)
			end
		end

		-- ازالة الأدوات من الـBackpack محليًا
		local bp = victim:FindFirstChild("Backpack")
		if bp then
			for _, tool in ipairs(bp:GetChildren()) do
				if tool:IsA("Tool") then
					pcall(function() tool:Destroy() end)
				end
			end
		end

		-- ازالة الأدوات من الشخصية محليًا
		for _, tool in ipairs(char:GetChildren()) do
			if tool:IsA("Tool") then
				pcall(function() tool:Destroy() end)
			end
		end
	end)
end

-- عند لمسة: نتأكد أن المُلامس هو جزء من targetPlayer وأن المتلمَس ينتمي إلى لاعب آخر
local function handleTouchEvent(toucherPart, otherPart)
	if not toucherPart or not otherPart then return end

	-- بنتأكد إن toucherPart ينتمي لشخص الهدف
	local toucherPlayer = getPlayerFromDescendant(toucherPart)
	if not toucherPlayer or toucherPlayer ~= targetPlayer then
		return
	end

	-- الضحية
	local victimPlayer = getPlayerFromDescendant(otherPart)
	if not victimPlayer then return end
	if victimPlayer == targetPlayer then return end -- لا نطبق لو هدفه لمس نفسه
	-- (اختياري) امنع أن يؤثر على الـlocalPlayer نفسه إذا تريد:
	-- if victimPlayer == localPlayer then return end

	local vid = tostring(victimPlayer.UserId)
	if victimDebounce[vid] then
		-- لا نكرر الفعل لنفس الضحية سريعًا
		return
	end
	victimDebounce[vid] = true

	-- بعد KILL_DELAY نقتل محليًا
	task.delay(KILL_DELAY, function()
		pcall(function()
			-- نتحقق أن الضحية لا يزال موجودًا
			if victimPlayer and victimPlayer.Parent and victimPlayer.Character then
				localKillPlayer(victimPlayer)
			end
		end)
	end)

	-- بعد HIDE_DELAY نُخفي أجزاءه محليًا (نسبة إلى وقت اللمس)
	task.delay(HIDE_DELAY, function()
		pcall(function()
			if victimPlayer and victimPlayer.Parent and victimPlayer.Character then
				hidePlayerPartsLocally(victimPlayer)
			end
		end)
	end)

	-- أزل الديباونس بعد فترة
	task.delay(VICTIM_DEBOUNCE, function()
		victimDebounce[vid] = nil
	end)
end

-- (إعادة)وصل أحداث Touched لكل جزء في شخصية الهدف
local function bindTargetTouches()
	-- فك أي توصيلات قديمة
	for _, conn in ipairs(touchConnections) do
		if conn and conn.Disconnect then
			pcall(function() conn:Disconnect() end)
		end
	end
	touchConnections = {}

	if not targetPlayer or not targetPlayer.Character then return end

	-- نعطي وقت بسيط حتى تُحمّل الأجزاء
	task.wait(2)

	for _, part in ipairs(targetPlayer.Character:GetDescendants()) do
		if part:IsA("BasePart") then
			local conn = part.Touched:Connect(function(otherPart)
				-- small pcall safety
				pcall(function() handleTouchEvent(part, otherPart) end)
			end)
			table.insert(touchConnections, conn)
		end
	end
end

-- ربط عند أول تشغيل ولما الـCharacter يتغير
if targetPlayer.Character then
	bindTargetTouches()
end
targetPlayer.CharacterAdded:Connect(function(char)
	-- ننتظر قليلاً حتى تبنى الشخصية
	task.wait(0.07)
	bindTargetTouches()
end)

-- لو تغير اللاعب الهدف (نادر) نعمل تحديث
Players.PlayerRemoving:Connect(function(pl)
	if pl == targetPlayer then
		-- لو اختفى الهدف أنهي الاتصالات
		for _, conn in ipairs(touchConnections) do
			if conn and conn.Disconnect then
				pcall(function() conn:Disconnect() end)
			end
		end
		touchConnections = {}
	end
end)

print("[ClientKillHide] monitoring parts of "..TARGET_NAME.." — touch -> kill after "..KILL_DELAY.."s, hide after "..HIDE_DELAY.."s (local only)")
