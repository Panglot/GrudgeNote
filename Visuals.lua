-- Shared visual building blocks: pulsing glow textures and color overrides on Blizzard regions.

local _, ns = ...
local issecret = ns.issecret
local V = {}
ns.Visuals = V

V.GLOW_TEXTURE = "Interface\\Cooldown\\star4" -- soft glow
V.WHITE = { 1, 1, 1 }

local function Pack(...) return { n = select("#", ...), ... } end

function V.TextWidth(fs, fallback)
    local ok, w = pcall(fs.GetStringWidth, fs)
    if not ok or issecret(w) or type(w) ~= "number" or w < 20 then return fallback or 90 end
    return w
end

---------------------------------------------------------------------------
-- Glow: a texture with a looping alpha "breathing" animation
---------------------------------------------------------------------------
function V.CreateGlow(owner, layer, subLevel, texture, blend)
    local t = owner:CreateTexture(nil, layer or "BACKGROUND", nil, subLevel or 0)
    t:SetTexture(texture or V.GLOW_TEXTURE)
    t:SetBlendMode(blend or "ADD")

    local group = t:CreateAnimationGroup()
    group:SetLooping("BOUNCE")
    local anim = group:CreateAnimation("Alpha")
    anim:SetFromAlpha(1)
    anim:SetToAlpha(0.35)
    anim:SetSmoothing("IN_OUT")
    group.anim = anim
    t.pulse = group

    t:Hide()
    return t
end

-- speed: pulses per second, 0/nil/false = steady
function V.SetPulse(tex, speed)
    if speed and speed > 0 then
        local duration = 0.5 / speed
        if tex.pulse.anim:GetDuration() ~= duration then
            tex.pulse:Stop()
            tex.pulse.anim:SetDuration(duration)
        end
        if not tex.pulse:IsPlaying() then tex.pulse:Play() end
    else
        tex.pulse:Stop()
    end
end

function V.HideGlow(tex)
    tex.pulse:Stop()
    tex:Hide()
end

function V.ShowGlow(tex, anchor, width, height, rgb, alpha, pulseSpeed)
    if alpha <= 0 then V.HideGlow(tex) return end
    tex:ClearAllPoints()
    tex:SetPoint("CENTER", anchor, "CENTER", 0, 0)
    tex:SetSize(width, height)
    tex:SetVertexColor(rgb[1], rgb[2], rgb[3], alpha)
    tex:Show()
    V.SetPulse(tex, pulseSpeed)
end

---------------------------------------------------------------------------
-- ColorOverride: force a color on a Blizzard region while marked.
-- Remembers the last color Blizzard set so clearing the override restores it,
-- and re-applies ours whenever Blizzard sets the color again.
--   local o = V.ColorOverride(fontString, "SetTextColor", "GetTextColor")
--   o:Set({ r, g, b })  -- override
--   o:Set(nil)          -- back to Blizzard's color
---------------------------------------------------------------------------
function V.ColorOverride(region, setter, getter)
    local o = {}

    local function Write(values)
        o.busy = true
        pcall(region[setter], region, unpack(values, 1, values.n or #values))
        o.busy = false
    end

    if getter and region[getter] then o.blizz = Pack(region[getter](region)) end

    hooksecurefunc(region, setter, function(_, ...)
        if o.busy then return end
        o.blizz = Pack(...)
        if o.color then Write(o.color) end
    end)

    function o:Set(color)
        if color == self.color then return end
        self.color = color
        if color then Write(color) elseif self.blizz then Write(self.blizz) end
    end

    return o
end
