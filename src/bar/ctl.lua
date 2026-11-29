-- bar/ctl.lua: control deslizable INLINE para la barra.
--
-- Reemplaza a los "termometros" (icono + % plano) de volumen y brillo
-- por un widget real:
--
--   colapsado:   [icono] 60%
--   expandido:   [icono] [----o==========] 60%
--
-- Interaccion:
--   click izquierdo  -> expande / contrae (animado, como el tasklist)
--   click en el track (expandido) -> fija el valor y arrastra
--   rueda            -> +-5% sin expandir
--   click derecho    -> popup con slider grande (opcional, volumen)
--   auto-colapsa tras 3 s sin interaccion
--
-- Contract con el engine (igual que los widgets viejos):
--   { widget = <Area>, color = hex, set_fg = fn, start = fn, stop = fn }

local Area  = require("lib.area")
local cairo = require("lib.cairo")
local pango = require("lib.pango")
local anim  = require("lib.anim")
local log   = require("lib.log")

local M = {}

local ICON_SIZE = 18
local PAD       = 6
local GAP       = 5
local TRACK_W   = 110
local TRACK_H   = 6
local TEXT_GAP  = 6
local EXPAND_MS = 160
local AUTO_MS   = 3000

function M.new(opts)
    local T       = opts.T
    local srv     = opts.srv
    local get     = opts.get
    local set     = opts.set
    local fmt     = opts.fmt or function(p)
        return string.format("%d%%", math.floor(p * 100 + 0.5))
    end
    local is_muted = opts.is_muted
    local open_popup = opts.open_popup

    local hex = opts.color_hex or (T.accent or "#83a598")
    local rgb = opts.color_rgb or { 0.5, 0.7, 1.0 }

    local Ctl = setmetatable({}, { __index = Area })
    Ctl.__index = Ctl

    local self = setmetatable(Area.new {}, Ctl)
    self._hover_visual = true
    self.theme = T
    self.pct = nil
    self.muted = false
    self.expand_t = 0
    self.expanded = false
    self.dragging = false
    self.hover = false
    self.rgb = rgb
    self.icon_surf = require("lib.icons").surface(
        opts.icon or "vol", ICON_SIZE)

    self.min_h, self.max_h = ICON_SIZE + 6, ICON_SIZE + 6

    -- Sincronizar el flag de hover con el que maneja window.lua
    -- (Area.set_hover), para que LeaveNotify limpie el fondo.
    function Ctl:set_hover(v)
        self.hover = v and true or false
        Area.set_hover(self, v)
    end

    -- Ancho del texto de porcentaje (cacheado por valor redondeado).
    local text_w_cache = {}
    local function text_w()
        local label = self.muted and "mute" or fmt(self.pct or 0)
        local k = label
        if not text_w_cache[k] then
            text_w_cache[k] = select(1, pango.measure(label, "DejaVu Sans 10"))
        end
        return text_w_cache[k]
    end

    local function collapsed_w()
        return PAD + ICON_SIZE + GAP + text_w() + PAD
    end

    local function expanded_w()
        return PAD + ICON_SIZE + GAP + TRACK_W + TEXT_GAP + text_w() + PAD
    end

    function Ctl:current_w()
        local a, b = collapsed_w(), expanded_w()
        return a + (b - a) * (self.expand_t or 0)
    end

    function Ctl:askMinMax(minw, minh, maxw, maxh)
        local w = self:current_w()
        return minw + w, minh + self.min_h, maxw + w, maxh + self.max_h
    end

    -- Geometria del track en coords LOCALES (relativas a self.x0/y0).
    function Ctl:track_geo()
        local h = self:getHeight()
        local tx = PAD + ICON_SIZE + GAP
        return tx, (h - TRACK_H) / 2, TRACK_W, TRACK_H
    end

    function Ctl:set_value(p, from_drag)
        p = math.max(0, math.min(1, p))
        self.pct = p
        set(p)
        self:damage()
        if not from_drag then self:arm_auto() end
    end

    function Ctl:refresh()
        local v = get()
        if v then self.pct = v end
        if is_muted then self.muted = is_muted() end
        self:damage()
    end

    -- Expande/contrae con tween; al terminar, pide re-layout de la
    -- barra (el ancho reservado cambia).
    function Ctl:set_expanded(v)
        if self.expanded == v then return end
        self.expanded = v
        local target = v and 1 or 0
        local from = self.expand_t or 0
        if self._tw then self._tw:cancel(); self._tw = nil end
        if not anim.is_ready() then
            self.expand_t = target
            self:invalidate_layout()
            return
        end
        self._tw = anim.tween_custom(self, function(eased)
            self.expand_t = from + (target - from) * eased
            self:damage()
        end, EXPAND_MS, anim.EASE.out_cubic, function()
            self.expand_t = target
            self._tw = nil
            self:invalidate_layout()
        end)
    end

    local auto_timer
    function Ctl:arm_auto()
        if auto_timer then auto_timer:cancel(); auto_timer = nil end
        if self.expanded then
            auto_timer = srv:add_timeout(AUTO_MS, function()
                auto_timer = nil
                self:set_expanded(false)
            end)
        end
    end

    function Ctl:draw(cr)
        local T2  = self.theme
        local sep = T2.separator_rgb or { 0.3, 0.3, 0.3 }
        local fg  = T2.fg_rgb or { 0.9, 0.9, 0.9 }
        local ac  = self.rgb
        local h   = self:getHeight()
        local w   = self:getWidth()

        if self.hover then
            cairo.set_rgba(cr, sep[1], sep[2], sep[3], 0.25)
            cairo.rounded_rect(cr, 0.5, 1.5, w - 1, h - 3, 4)
            cairo.fill(cr)
        end

        -- Icono (el surface se dibuja tal cual, como en el tasklist).
        local iy = (h - ICON_SIZE) / 2
        if self.icon_surf then
            cairo.draw_surface(cr, self.icon_surf, PAD, iy, ICON_SIZE, ICON_SIZE)
        end

        -- Track + fill + handle, con clip al ancho animado.
        local t = self.expand_t or 0
        if t > 0.01 then
            local tx, ty, tw, th = self:track_geo()
            local tw_vis = tw * t
            cairo.save(cr)
            cairo.rectangle(cr, tx, 0, tw_vis + 8, h)
            cairo.clip(cr)
            cairo.set_rgb(cr, sep[1], sep[2], sep[3])
            cairo.rounded_rect(cr, tx, ty, tw, th, th / 2)
            cairo.fill(cr)
            if self.pct then
                local fw = math.max(th, tw * self.pct)
                cairo.set_rgb(cr, ac[1], ac[2], ac[3])
                cairo.rounded_rect(cr, tx, ty, fw, th, th / 2)
                cairo.fill(cr)
                local hx = math.max(tx, math.min(tx + tw, tx + fw))
                cairo.set_rgb(cr, 1, 1, 1)
                cairo.arc(cr, hx, ty + th / 2, 5, 0, math.pi * 2)
                cairo.fill(cr)
            end
            cairo.restore(cr)
        end

        -- Porcentaje (siempre visible).
        local label = self.muted and "mute" or fmt(self.pct or 0)
        local tx2 = PAD + ICON_SIZE + GAP + (TRACK_W + TEXT_GAP) * t
        pango.draw_text(cr, tx2, (h - 13) / 2, label, "DejaVu Sans 10",
            { r = fg[1], g = fg[2], b = fg[3] })
    end

    function Ctl:on_mouse_move(mx, my)
        if self.dragging then
            local tx, _, tw = self:track_geo()
            self:set_value((mx - tx) / tw, true)
            return
        end
        if not self.hover then
            self.hover = true
            self:damage()
        end
    end

    function Ctl:on_mouse_press(mx, my, btn)
        if btn == 3 and open_popup then
            open_popup(self)
            return
        end
        if btn ~= 1 then return end
        if not self.expanded then
            self:set_expanded(true)
            self:arm_auto()
            return
        end
        local tx, _, tw = self:track_geo()
        if mx >= tx - 6 and mx <= tx + tw + 6 then
            self.dragging = true
            self:set_value((mx - tx) / tw, true)
        else
            self:set_expanded(false)
        end
    end

    function Ctl:on_mouse_release()
        if self.dragging then
            self.dragging = false
            self:arm_auto()
        end
    end

    function Ctl:on_wheel(_, dir)
        local cur = self.pct
        if not cur then return end
        self:set_expanded(false)
        self:set_value(cur + ((dir == 4) and 0.05 or -0.05))
    end

    -- Contract del engine.
    local timer
    return {
        widget = self,
        color = hex,
        set_fg = function(h2)
            local r, g, b = require("lib.helpers.graphics").hex_to_rgba(h2)
            self.rgb = { r, g, b }
            self:damage()
        end,
        start = function()
            self:refresh()
            if opts.tick_ms then
                timer = srv:add_timer(opts.tick_ms, function()
                    if not self.dragging then self:refresh() end
                end)
            end
        end,
        stop = function()
            if timer then timer:cancel(); timer = nil end
            if auto_timer then auto_timer:cancel(); auto_timer = nil end
            if self._tw then self._tw:cancel(); self._tw = nil end
        end,
    }
end

return M
