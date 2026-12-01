--!nonstrict

local TweenService = game:GetService("TweenService")

local Theme = {}

Theme.Colors = {
	Panel = Color3.fromRGB(13, 17, 24),
	Surface = Color3.fromRGB(20, 26, 36),
	Raised = Color3.fromRGB(29, 37, 51),
	Hover = Color3.fromRGB(42, 53, 71),
	Stroke = Color3.fromRGB(52, 66, 88),
	Accent = Color3.fromRGB(96, 198, 255),
	AccentSoft = Color3.fromRGB(30, 78, 110),
	Text = Color3.fromRGB(229, 236, 246),
	Muted = Color3.fromRGB(134, 148, 168),
	Danger = Color3.fromRGB(255, 120, 120),
	Success = Color3.fromRGB(112, 226, 158),
}

Theme.Font = Enum.Font.GothamMedium
Theme.FontBold = Enum.Font.GothamBold

Theme.Tween = {
	Fast = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	Slow = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
}

local function apply(instance, props)
	for key, value in props do
		if value ~= nil then
			instance[key] = value
		end
	end
end

function Theme.create(class, props)
	local instance = Instance.new(class)

	if instance:IsA("GuiObject") then
		instance.BorderSizePixel = 0
	end

	apply(instance, props)

	return instance
end

function Theme.corner(parent, radius)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius or 8)
	corner.Parent = parent

	return corner
end

function Theme.stroke(parent, color, thickness, transparency)
	local stroke = Instance.new("UIStroke")
	stroke.Color = color or Theme.Colors.Stroke
	stroke.Thickness = thickness or 1
	stroke.Transparency = transparency or 0
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = parent

	return stroke
end

function Theme.label(props)
	return Theme.create(props.class or "TextLabel", {
		Text = props.text or "",
		TextColor3 = props.color or Theme.Colors.Text,
		TextSize = props.textSize or 13,
		Font = props.font or Theme.Font,
		TextXAlignment = props.align or Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextWrapped = props.wrapped == true,
		TextTruncate = props.truncate or Enum.TextTruncate.None,
		BackgroundTransparency = 1,
		Size = props.size or UDim2.new(1, 0, 0, 18),
		Position = props.position,
		AnchorPoint = props.anchor,
		LayoutOrder = props.layoutOrder or 0,
		Parent = props.parent,
	})
end

function Theme.button(props)
	local base = props.color or Theme.Colors.Raised
	local strokeColor = props.strokeColor or Theme.Colors.Stroke

	local button = Theme.create("TextButton", {
		Text = props.text or "",
		TextColor3 = props.textColor or Theme.Colors.Text,
		TextSize = props.textSize or 13,
		Font = props.font or Theme.Font,
		BackgroundColor3 = base,
		BackgroundTransparency = props.transparency or 0,
		AutoButtonColor = false,
		Size = props.size or UDim2.fromOffset(100, 32),
		Position = props.position,
		AnchorPoint = props.anchor,
		LayoutOrder = props.layoutOrder or 0,
		Parent = props.parent,
	})

	button:SetAttribute("BaseColor", base)
	Theme.corner(button, props.radius or 8)

	local stroke = Theme.stroke(button, strokeColor, 1, 0.15)

	local scale = Instance.new("UIScale")
	scale.Parent = button

	button.MouseEnter:Connect(function()
		TweenService:Create(button, Theme.Tween.Fast, { BackgroundColor3 = Theme.Colors.Hover }):Play()
		TweenService:Create(stroke, Theme.Tween.Fast, { Color = Theme.Colors.Accent }):Play()
	end)

	button.MouseLeave:Connect(function()
		local currentBase = button:GetAttribute("BaseColor") or base
		TweenService:Create(button, Theme.Tween.Fast, { BackgroundColor3 = currentBase }):Play()
		TweenService:Create(stroke, Theme.Tween.Fast, { Color = strokeColor }):Play()
		TweenService:Create(scale, Theme.Tween.Fast, { Scale = 1 }):Play()
	end)

	button.MouseButton1Down:Connect(function()
		TweenService:Create(scale, Theme.Tween.Fast, { Scale = 0.97 }):Play()
	end)

	button.MouseButton1Up:Connect(function()
		TweenService:Create(scale, Theme.Tween.Fast, { Scale = 1 }):Play()
	end)

	return button
end

function Theme.setBase(button, color)
	button:SetAttribute("BaseColor", color)
	button.BackgroundColor3 = color
end

function Theme.textbox(props)
	local box = Theme.create("TextBox", {
		Text = "",
		PlaceholderText = props.placeholder or "",
		PlaceholderColor3 = Theme.Colors.Muted,
		TextColor3 = Theme.Colors.Text,
		TextSize = props.textSize or 13,
		Font = props.font or Theme.Font,
		TextXAlignment = Enum.TextXAlignment.Left,
		ClearTextOnFocus = false,
		BackgroundColor3 = Theme.Colors.Surface,
		Size = props.size or UDim2.new(1, 0, 0, 34),
		LayoutOrder = props.layoutOrder or 0,
		Parent = props.parent,
	})

	Theme.corner(box, 8)

	local stroke = Theme.stroke(box, Theme.Colors.Stroke, 1, 0.2)

	box.Focused:Connect(function()
		TweenService:Create(stroke, Theme.Tween.Fast, { Color = Theme.Colors.Accent }):Play()
	end)

	box.FocusLost:Connect(function()
		TweenService:Create(stroke, Theme.Tween.Fast, { Color = Theme.Colors.Stroke }):Play()
	end)

	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 10)
	padding.PaddingRight = UDim.new(0, 10)
	padding.Parent = box

	return box
end

return Theme
