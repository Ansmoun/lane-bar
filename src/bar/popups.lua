-- bar/popups.lua: ventanas flotantes de la barra.
--
-- Popups para los widgets de telemetria que antes eran solo display:
--   - Slider de volumen (con boton de mute)
--   - Slider de brillo
--   - Info de bateria
--
-- Patron tomado de menutree (LaneTK): ventana hija override-redirect
-- anclada a la barra + grab_pointer. Un click fuera, Escape, o cerrar
-- la barra, cierra el popup.
--
-- Uso desde lane-bar.lua:
--   popups.init(srv)           -- una vez, tras crear el Server
--   popups.set_window(bar_win) -- tras cada rebuild de la ventana
--
-- Uso desde los widgets:
--   popups.open_slider { title = "Volumen", T = T, ax = <root x>,
--       get = fn, set = fn, mute = { get = fn, set = fn } }
--   popups.open_battery { T = T, ax = <root x>, sample = fn }

local xcb    = require("lib.xcb")
local Window = require("lib.window")
local cairo  = require("lib.cairo")
local pango  = require("lib.pango")
local log    = require("lib.log")

local M = {}

local srv_ref
local bar_win
local active

function M.init(srv) srv_ref = srv end

function M.bar_window() return bar_win end

function M.set_window(win)
    if active and win ~= bar_win then M.close() end
    bar_win = win
end

local function close()
    if not active then return end
    local a = active
    active = nil
    local conn = a.win.conn
    pcall(xcb.ungrab_pointer, conn)
    if not a.win.destroyed then
        pcall(a.win.close, a.win, "popup cerrado")
    end
end
M.close = close

-- Coordenadas de anclaje: los widgets viven en la ventana de la barra
-- y conocen su posicion local (getRect); M.ancla convierte eso a
-- coordenadas de root usando la ventana actual de la barra.
-- getRect() devuelve { x0, y0, x1, y1 }.
function M.ancla(widget)
    if not bar_win then return nil end
    local ok, x0, y0, x1 = pcall(widget.getRect, widget)
    if not ok or not x0 then return nil end
    return bar_win.x + (x0 + x1) / 2, bar_win.y + y0
end

-- Posicion del popup: centrado en ax, y fuera de la barra (encima si
-- la barra esta en la mitad baja de la pantalla, debajo si arriba).
local function posicionar(ax, w, h)
    local x = math.floor(ax - w / 2)
    local y
    if bar_win then
        if bar_win.y > 300 then
            y = math.floor(bar_win.y - h - 10)
        else
            y = math.floor(bar_win.y + bar_win.height + 10)
        end
        if x < bar_win.x then x = bar_win.x end
        if x + w > bar_win.x + bar_win.width then
            x = bar_win.x + bar_win.width - w
        end
    else
        y = 100
    end
    return x, y
end

local function fondo(cr, w, h, T)
    local bg  = T.bg_card_rgb or T.bg_rgb or { 0.12, 0.12, 0.12 }
    local sep = T.separator_rgb or { 0.3, 0.3, 0.3 }
    cairo.set_rgb(cr, bg[1], bg[2], bg[3])
    cairo.rounded_rect(cr, 0.5, 0.5, w - 1, h - 1, 10)
    cairo.fill(cr)
    cairo.set_rgb(cr, sep[1], sep[2], sep[3])
    cairo.set_line_width(cr, 1)
    cairo.rounded_rect(cr, 0.5, 0.5, w - 1, h - 1, 10)
    cairo.stroke(cr)
end

-- Popup PILAR vertical: sale de la barra justo encima del icono
-- (referencias: OSD de volumen de GNOME/KDE, waybar pulse popup).
-- Track vertical: abajo = 0%, arriba = 100%. El ancho es fijo y
-- pequeno (~56 px); la altura crece si hay boton de mute.
local P_W = 56

function M.open_slider(opts)
    close()
    if not srv_ref then
        log.warn("popups", "sin srv; no se puede abrir")
        return
    end
    local T   = opts.T
    local pct = tonumber(opts.get()) or 0
    local muted = opts.mute and opts.mute.get() or false
    local dragging = false

    local h = opts.mute and 236 or 190
    local w = P_W
    local x, y = posicionar(opts.ax, w, h)

    -- Geometria del track vertical (coords locales).
    local TR_MX   = (w - 6) / 2
    local TR_TOP  = 34
    local TR_BOT  = h - (opts.mute and 44 or 18)
    local TR_H    = TR_BOT - TR_TOP
    local MUTE = opts.mute and { x = 8, y = h - 36, w = w - 16, h = 24 } or nil

    local ac  = T.accent_rgb or { 0.3, 0.6, 1.0 }
    local fg  = T.fg_rgb or { 0.9, 0.9, 0.9 }
    local mu  = T.muted_rgb or { 0.6, 0.6, 0.6 }
    local ug  = T.urgent_rgb or { 0.8, 0.2, 0.2 }
    local sep = T.separator_rgb or { 0.3, 0.3, 0.3 }

    local function apply(my)
        local p = 1 - (my - TR_TOP) / TR_H
        pct = math.max(0, math.min(1, p))
        opts.set(pct)
    end

    local win
    win = Window.new(srv_ref, {
        kind = "child",
        parent_window = bar_win,
        title = "lane-popup",
        width = w, height = h,
        x = x, y = y,
        disable_q_close = true,
        on_draw = function(cr, cw, ch)
            fondo(cr, cw, ch, T)
            -- Porcentaje arriba.
            local label = tostring(math.floor(pct * 100 + 0.5)) .. "%"
            local lw = pango.measure(label, "DejaVu Sans Bold 10")
            pango.draw_text(cr, (cw - lw) / 2, 12, label,
                "DejaVu Sans Bold 10",
                { r = mu[1], g = mu[2], b = mu[3] })
            -- Track vertical.
            cairo.set_rgb(cr, sep[1], sep[2], sep[3])
            cairo.rounded_rect(cr, TR_MX, TR_TOP, 6, TR_H, 3)
            cairo.fill(cr)
            local fill_h = math.max(6, TR_H * pct)
            local col = muted and ug or ac
            cairo.set_rgb(cr, col[1], col[2], col[3])
            cairo.rounded_rect(cr, TR_MX, TR_BOT - fill_h, 6, fill_h, 3)
            cairo.fill(cr)
            local hy = math.max(TR_TOP, math.min(TR_BOT, TR_BOT - fill_h))
            cairo.set_rgb(cr, 1, 1, 1)
            cairo.arc(cr, TR_MX + 3, hy, 8, 0, math.pi * 2)
            cairo.fill(cr)
            -- Boton de mute (volumen).
            if MUTE then
                cairo.set_rgb(cr, col[1], col[2], col[3])
                cairo.rounded_rect(cr, MUTE.x, MUTE.y, MUTE.w, MUTE.h, 6)
                cairo.fill(cr)
                local ml = muted and "Mute" or "Sonido"
                local mlw = pango.measure(ml, "DejaVu Sans 9")
                pango.draw_text(cr, (cw - mlw) / 2, MUTE.y + 7, ml,
                    "DejaVu Sans 9", { r = 1, g = 1, b = 1 })
            end
        end,
        on_mouse = function(mx, my, btn)
            if btn ~= 1 then return end
            if mx < 0 or my < 0 or mx > w or my > h then
                close()
                return
            end
            if MUTE and my >= MUTE.y then
                muted = not muted
                opts.mute.set(muted)
            else
                dragging = true
                apply(my)
            end
        end,
        on_mouse_move = function(_, my)
            if dragging then apply(my) end
        end,
        on_mouse_release = function() dragging = false end,
        on_key = function(key)
            if key.name and key.name:lower() == "escape" then close() end
        end,
    })

    active = { win = win, kind = "slider" }
    if win.conn then
        pcall(xcb.grab_pointer, win.conn, win.id)
        pcall(win.set_input_focus, win)
    end
end

-- Popup de bateria (solo lectura). opts: { T, ax, sample = fn }
local BW, BH = 200, 108

function M.open_battery(opts)
    close()
    if not srv_ref then return end
    local T = opts.T
    local s = opts.sample()
    local x, y = posicionar(opts.ax, BW, BH)

    local fg  = T.fg_rgb or { 0.9, 0.9, 0.9 }
    local mu  = T.muted_rgb or { 0.6, 0.6, 0.6 }
    local ac  = T.accent_rgb or { 0.3, 0.6, 1.0 }
    local ug  = T.urgent_rgb or { 0.8, 0.2, 0.2 }
    local sep = T.separator_rgb or { 0.3, 0.3, 0.3 }

    local pct = s and (s.capacity or 0) or 0
    local charging = s and (s.status == "Charging" or s.status == "Full")
    local col = pct <= 15 and ug or ac

    local win
    win = Window.new(srv_ref, {
        kind = "child",
        parent_window = bar_win,
        title = "lane-popup",
        width = BW, height = BH,
        x = x, y = y,
        disable_q_close = true,
        on_draw = function(cr, cw, ch)
            fondo(cr, cw, ch, T)
            pango.draw_text(cr, 14, 14, "Batería", "DejaVu Sans Bold 11",
                { r = fg[1], g = fg[2], b = fg[3] })
            pango.draw_text(cr, 14, 40, pct .. "%", "DejaVu Sans Bold 26",
                { r = col[1], g = col[2], b = col[3] })
            local bx, by, bw2, bh2 = 120, 46, 56, 24
            cairo.set_rgb(cr, mu[1], mu[2], mu[3])
            cairo.rectangle(cr, bx + bw2, by + 7, 4, 10)
            cairo.fill(cr)
            cairo.set_line_width(cr, 1.5)
            cairo.rectangle(cr, bx, by, bw2, bh2)
            cairo.stroke(cr)
            local fw = (bw2 - 4) * math.min(1, pct / 100)
            cairo.set_rgb(cr, col[1], col[2], col[3])
            cairo.rectangle(cr, bx + 2, by + 2, fw, bh2 - 4)
            cairo.fill(cr)
            pango.draw_text(cr, 14, 78,
                charging and "Cargando" or (s and s.status or "Sin datos"),
                "DejaVu Sans 10", { r = mu[1], g = mu[2], b = mu[3] })
        end,
        on_mouse = function(mx, my, btn)
            if btn == 1 and (mx < 0 or my < 0 or mx > BW or my > BH) then
                close()
            end
        end,
        on_key = function(key)
            if key.name and key.name:lower() == "escape" then close() end
        end,
    })

    active = { win = win, kind = "battery" }
    if win.conn then
        pcall(xcb.grab_pointer, win.conn, win.id)
        pcall(win.set_input_focus, win)
    end
end

return M
