-- Finds black bars that are part of the video and takes them off.
local mp = require "mp"
local utils = require "mp.utils"

---------- black bars inside the video ----------
-- Many old programmes are uploaded as a 4:3 picture inside a widescreen video. Yume looks at a few
-- frames, takes the bars off when it is sure, and remembers the result for next time.
local trim = mp.get_opt("yume-trim") ~= "no"
local shapes_file = mp.command_native({ "expand-path", "~~/shapes.json" })
local shapes = {}
do
    local f = io.open(shapes_file, "r")
    if f then shapes = utils.parse_json(f:read("*a")) or {}; f:close() end
end
-- A television channel shows one programme after another, so its shape is never remembered.
local function channel() return mp.get_property_bool("demuxer-via-network", false) and not mp.get_property("path", ""):find("youtu") end
local function remember_shape(value)
    if channel() then return end
    local n = 0
    for _ in pairs(shapes) do n = n + 1 end
    if n > 300 then shapes = {} end
    shapes[mp.get_property("path", "")] = value
    local f = io.open(shapes_file, "w")
    if f then f:write((utils.format_json(shapes))); f:close() end
end

-- Width of the black border on each side of one frame, or nil when the frame is too dark to tell.
local function borders()
    local shot = mp.command_native({ "screenshot-raw", "video" })
    if not shot or not shot.data or shot.stride <= 0 or shot.format ~= "bgr0" then return end
    local data, w, h, stride, byte = shot.data, shot.w, shot.h, shot.stride, string.byte
    local bright = 0
    for i = 1, 24 do
        for j = 1, 24 do
            local p = math.floor(h * i / 25) * stride + math.floor(w * j / 25) * 4 + 1
            local _, g = byte(data, p, p + 2)
            if g and g > 70 then bright = bright + 1 end
        end
    end
    if bright < 60 then return end
    local function black(x, y)
        local b, g, r = byte(data, y * stride + x * 4 + 1, y * stride + x * 4 + 3)
        return r and r < 30 and g < 30 and b < 30
    end
    local function column(x) for i = 1, 60 do if not black(x, math.floor(h * i / 61)) then return false end end return true end
    local function line(y) for i = 1, 60 do if not black(math.floor(w * i / 61), y) then return false end end return true end
    local l, r, t, b = 0, 0, 0, 0
    while l < w * 0.4 and column(l) do l = l + 2 end
    while r < w * 0.4 and column(w - 1 - r) do r = r + 2 end
    while t < h * 0.4 and line(t) do t = t + 2 end
    while b < h * 0.4 and line(h - 1 - b) do b = b + 2 end
    return { l = l, r = r, t = t, b = b, w = w, h = h }
end

local seen, seen_n, seen_first, seen_last, tries
local trim_timer
local function look()
    local now = mp.get_property_number("time-pos")
    if not now or now == seen_last then return end
    tries = tries + 1
    local s = borders()
    if tries > 150 then trim_timer:stop() end
    if not s then return end
    seen_last = now
    if not seen then seen, seen_n, seen_first = s, 0, now end
    for _, k in ipairs({ "l", "r", "t", "b" }) do seen[k] = math.min(seen[k], s[k]) end -- never cut anything that was ever visible
    seen_n = seen_n + 1
    local w, h = seen.w, seen.h
    local function side(a, b, size) return (a + b) > size * 0.04 and math.abs(a - b) < size * 0.02 end
    local across, down = side(seen.l, seen.r, w), side(seen.t, seen.b, h)
    if not across and not down then trim_timer:stop(); remember_shape("none"); return end
    local edge = math.floor(w * 0.003 + 0.5) -- the border itself is usually a little blurred
    local x0, x1 = across and seen.l + edge or 0, across and seen.r + edge or 0
    local y0, y1 = down and seen.t + edge or 0, down and seen.b + edge or 0
    local cw, ch = w - x0 - x1, h - y0 - y1
    local usual = false
    for _, a in ipairs({ 4 / 3, 1.37, 1.5, 1.66, 1.78, 1.85, 2, 2.2, 2.35, 2.39 }) do usual = usual or math.abs(cw / ch / a - 1) < 0.02 end
    local moved = math.abs(now - seen_first)
    if (usual and seen_n >= 4 and moved > 1.5) or (seen_n >= 14 and moved > 15) then
        trim_timer:stop()
        local crop = ("%dx%d+%d+%d"):format(cw, ch, x0, y0)
        mp.set_property("file-local-options/video-crop", crop)
        remember_shape(crop)
    end
end
trim_timer = mp.add_periodic_timer(0.5, look, true)
local function start_trim()
    seen, seen_n, seen_last, tries = nil, 0, nil, 0
    trim_timer:stop()
    if not trim or mp.get_property_native("current-tracks/video/image") then return end
    local known = not channel() and shapes[mp.get_property("path", "")]
    if known == "none" then return end
    if known then mp.set_property("file-local-options/video-crop", known) return end
    trim_timer:resume()
end
mp.register_event("file-loaded", start_trim)
mp.register_event("end-file", function() trim_timer:stop() end)
-- The borders of one whole frame of a channel, as the engine finds them now and then.
mp.register_script_message("borders", function(...)
    local l, r, t, b, w, h = unpack({ ... })
    l, r, t, b, w, h = tonumber(l), tonumber(r), tonumber(t), tonumber(b), tonumber(w), tonumber(h)
    if not h or not trim or trim_timer:is_enabled() then return end
    local cw, ch, x0, y0 = mp.get_property("video-crop", ""):match("^(%d+)x(%d+)%+(%d+)%+(%d+)$")
    if cw then
        cw, ch, x0, y0 = tonumber(cw), tonumber(ch), tonumber(x0), tonumber(y0)
        local x, y = w * 0.02, h * 0.02
        if l < x0 - x or r < w - cw - x0 - x or t < y0 - y or b < h - ch - y0 - y then -- another programme, and part of it is cut off
            mp.set_property("file-local-options/video-crop", "")
            mp.add_timeout(1, start_trim)
        end
    elseif l + r > w * 0.04 or t + b > h * 0.04 then
        start_trim()
    end
end)
mp.register_script_message("trim", function(v)
    trim = v == "yes"
    shapes[mp.get_property("path", "")] = nil
    if trim then start_trim() else trim_timer:stop(); mp.set_property("file-local-options/video-crop", "") end
end)
