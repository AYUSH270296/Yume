-- Yume's look: start and loading screens, the rakugo theatre, the menus and messages.
-- Pictures are only drawn while a screen is showing; during playback nothing here runs.
local mp = require "mp"
local input = require "mp.input"
local utils = require "mp.utils"

local art_dir = mp.get_opt("yume-art")
local theme_mode = mp.get_opt("yume-theme") or "auto" -- auto, yume or rakugo
local cheeky = mp.get_opt("yume-cheeky") ~= "no"
local guests = mp.get_opt("yume-guests") ~= "no"
local refresh, end_show -- defined further down
local level = "balanced" -- light, balanced or max, sent by the app
local strain = 0         -- what was taken away because the picture stuttered: 1 the room, 2 the glow too
local function send(...) mp.commandv("script-message", "yume", ...) end
math.randomseed(os.time() + math.floor((mp.get_time() * 1000) % 100000))
for _ = 1, 20 do math.random() end -- the first few numbers are predictable

---------- which kind of show is it? ----------
local JIDAI = { "jidaigeki", "jidai geki", "samurai", "chanbara", "chambara", "zatoichi", "ronin", "shogun", "shinsengumi", "rakugo",
    "daimyo", "bushido", "yojimbo", "sanjuro", "harakiri", "hara kiri", "kagemusha", "lady snowblood", "lone wolf and cub", "rurouni kenshin",
    "shinobi", "mito komon", "onihei", "taiga drama", "hissatsu", "sword of doom", "13 assassins", "時代劇", "侍", "落語", "浪人", "将軍", "座頭市",
    "新選組", "新撰組", "忍者", "剣客", "水戸黄門", "鬼平", "大河ドラマ", "必殺", "用心棒", "寄席" }
local NAUGHTY = { "city hunter", "cityhunter", "シティーハンター", "porn", "porno", "xxx", "nsfw", "adult", "adults", "erotic", "erotica",
    "hentai", "ecchi", "playboy", "pinku eiga", "アダルト", "ピンク映画" }
-- Everyday shows: who says hello, and with which note. Checked in this order.
local KINDS = {
    { 5, 3, { "horror", "ghost", "haunted", "zombie", "nightmare", "conjuring", "ホラー", "怪談" } },
    { 1, 1, { "sport", "sports", "football", "soccer", "cricket", "ipl", "nba", "nfl", "nhl", "tennis", "f1", "formula 1", "ufc", "wwe", "espn",
        "sumo", "baseball", "olympics", "world cup", "スポーツ", "相撲", "野球", "サッカー" } },
    { 2, 0, { "news", "cnn", "bbc news", "al jazeera", "ndtv", "aaj tak", "business", "ニュース" } },
    { 3, 2, { "kids", "cartoon", "cartoons", "cartoon network", "disney", "nickelodeon", "pogo", "children", "peppa pig", "doraemon", "キッズ" } },
    { 4, 5, { "music", "concert", "live tour", "mtv", "karaoke", "music video", "音楽", "コンサート" } },
    { 6, 2, { "anime", "oishinbo", "美味しんぼ", "crunchyroll", "subsplease", "アニメ" } },
}
local function matches(text, words)
    local plain = " " .. text:lower():gsub("[%c%s%p]+", " ") .. " "
    for _, w in ipairs(words) do
        local latin = w:find("^[%w ]+$")
        if plain:find(latin and (" " .. w .. " ") or w, 1, true) then return true end
    end
    return false
end

---------- pictures ----------
local S = 3 -- the app enlarges the pixel art this many times
local SW, SH = 320, 180
local PANEL = { file = "panels", x = 164, y = 104, w = 136, h = 70 }
local CAST = { file = "cast", x = 61, y = 76, w = 72, h = 80 }
local BUBBLE = { file = "bubbles", x = 130, y = 48, w = 170, h = 46 }
local CAMEO = { file = "cameo", w = 220, h = 104 }
local NOTE = { file = "notes", w = 118, h = 34 }
local ROW0, ROWH = 5, 15
local actions = { "open", "link", "channels", "subs" }
local LINE = { begin = 0, ["end"] = 1, leave = 2, menu = 3 }

local idle, loading, hold, menu_open, booting = false, false, false, false, true
local show, show_t, show_len, after_show = nil, 0, 0, nil
local rakugo, actor, tick, talk_t, sel = theme_mode == "rakugo", math.random(0, 5), 0, 0, 1
local waiting = false -- a short wait in the middle of a video keeps the picture on screen
local message, box, group = false, nil, ""
local guest, guest_t, guest_due = nil, 0, nil -- visitor in the corner: { who = "cheeky" | "hostess" | "cast", ... }
local greeted = ""
local drawn = {}
local scene = mp.get_opt("yume-scene") or "scene" -- or a picture the viewer chose
local backdrop = mp.create_osd_overlay("ass-events")

local function remove(id)
    if drawn[id] then drawn[id] = nil; mp.commandv("overlay-remove", id) end
end
local function place(id, file, index, w, h, x, y, dw, dh, s)
    s = s or S -- how much larger the prepared picture is than its nominal size
    x, y, dw, dh = math.floor(x + 0.5), math.floor(y + 0.5), math.floor(dw + 0.5), math.floor(dh + 0.5)
    local key = table.concat({ file, index, x, y, dw, dh }, ",")
    if dw < 1 or dh < 1 or drawn[id] == key then return end
    drawn[id] = key
    mp.commandv("overlay-add", id, x, y, utils.join_path(art_dir, file .. ".bgra"), index * h * s * w * s * 4, "bgra",
        w * s, h * s, w * s * 4, dw, dh)
end
local function put(id, file, index, x, y, w, h, k, squeeze)
    place(id, file, index, w, h, math.floor(x), math.floor(y), w * k * (squeeze or 1), h * k)
end

local function screen()
    if menu_open or not art_dir then return nil end
    if show then return "show" end
    if loading or (hold and not waiting) or (idle and booting) then return "loading" end
    if idle then return "menu" end
end

-- How far the theatre curtain is open, from 0 to 1.
local OPENING, CLOSING = 14, 12 -- tenths of a second
local function curtain(mode)
    local function ease(v) v = math.max(0, math.min(1, v)); return v * v * (3 - 2 * v) end
    if mode == "loading" then return 0 end
    if show == "end" or show == "leave" then return ease((show_len - 2 - show_t) / CLOSING) end
    return ease((talk_t - 3) / OPENING)
end

local function draw()
    local mode = screen()
    local w, h = mp.get_osd_size()
    if not w or w < 16 or h < 16 then return end
    if mode then
        -- Pictures cover text, so make room at the top while a message is showing.
        local space = (message and not show) and h * 0.09 or 0
        local k = math.min(w / SW, (h - space) / SH)
        local x, y = math.floor((w - SW * k) / 2), math.floor(space + (h - space - SH * k) / 2)
        backdrop.res_x, backdrop.res_y, backdrop.z = w, h, -10
        backdrop.data = ("{\\an7\\pos(0,0)\\bord0\\shad0\\c&H1C0C10&\\p1}m 0 0 l %d 0 %d %d 0 %d"):format(w, w, h, h)
        backdrop:update()
        box = { x = x, y = y, k = k }
        local function part(id, p, index) put(id, p.file, index, x + p.x * k, y + p.y * k, p.w, p.h, k) end
        if rakugo then
            remove(4); remove(10)
            put(1, "stage", 0, x, y, SW, SH, k)
            local open = curtain(mode)
            local t = (show == "end" or show == "leave") and talk_t or talk_t - 3 - OPENING * 0.7 -- speak once the curtain is open
            local talking = t > 0 and t < 14
            part(2, CAST, actor * 2 + ((talking and tick % 4 < 2) and 1 or 0))
            local line = show and LINE[show] or (mode == "menu" and LINE.menu) or LINE.begin
            if t > 0 and open > 0.6 then part(3, BUBBLE, line * 5 + math.min(4, math.floor(t / 2))) else remove(3) end
            -- The two halves gather into folds at the sides.
            local width = 160 - 136 * open
            put(7, "curtain", 0, x, y + 19 * k, 160, 133, k, width / 160)
            put(8, "curtain", 0, x + (SW - width) * k, y + 19 * k, 160, 133, k, width / 160)
        else
            local u = k / 5 -- this scene is painted at 1600 x 900
            local function patch(id, file, index, px, py, pw, ph, scale) place(id, file, index, pw, ph, x + px * u, y + py * u, pw * u * scale, ph * u * scale, 1) end
            patch(1, scene, 0, 0, 0, 1600, 900, 1)
            if tick % 47 < 2 and scene == "scene" then patch(2, "blink", 0, 333, 351, 245, 88, 1) else remove(2) end
            patch(3, "bursts", math.floor(tick / 2) % 16, 860, 0, 180, 180, 1)
            patch(4, "bursts", (math.floor(tick / 2) + 6) % 16, 1424, 6, 180, 180, 0.95)
            patch(10, "bursts", (math.floor(tick / 2) + 11) % 16, 1180, 8, 180, 180, 0.7)
            remove(7); remove(8)
        end
        -- The loading box sits in front of the closed curtain.
        local state = mode == "loading" and math.floor(tick / 4) % 8 or mode == "menu" and 8 + sel
        if not state then remove(9)
        elseif rakugo then part(9, PANEL, state)
        else place(9, "menu", state, 680, 350, x + PANEL.x * k, y + PANEL.y * k, PANEL.w * k, PANEL.h * k, 1) end
    else
        backdrop:remove()
        for _, id in ipairs({ 1, 2, 3, 4, 7, 8, 9, 10 }) do remove(id) end
    end
    if guest and not mode and not menu_open then
        local t, slide = guest_t, math.min(1, guest_t / 5)
        local k = h * (guest.who == "cheeky" and 0.42 or 0.30) / CAMEO.h
        local function at(id, p, index, x, y) put(id, p.file, index, w * 0.02 + (x - (1 - slide) * 90) * k, h * 0.82 + (y - CAMEO.h) * k, p.w, p.h, k) end
        local left = guest.time - t
        if left <= 5 then -- vanish in a puff of smoke
            at(5, CAMEO, left > 2 and 4 or 5, 0, 0); remove(6)
        elseif guest.who == "cheeky" then
            at(5, CAMEO, t < 10 and 0 or t < 28 and 1 or 2 + math.floor(t / 2) % 2, 0, 0)
        elseif guest.who == "hostess" then
            at(5, CAMEO, 6 + guest.line * 2 + (t > 18 and 1 or 0), 0, 0)
        else
            at(5, CAST, guest.actor * 2 + ((t < 16 and t % 4 < 2) and 1 or 0), 6, 24)
            at(6, NOTE, guest.line, 80, 20)
        end
    else
        remove(5); remove(6)
    end
end

---------- around the picture ----------
-- 4:3 programmes play on a TV in front of a kotatsu; other shapes get a soft glow instead of black bars.
local frame_mode = mp.get_opt("yume-frame") or "auto"
-- The room is a small program for the graphics card (room.glsl), so controls and menus stay in front.
local room, room_shape = false, 0
local look = { -- subtitles sit inside the television
    { "keepaspect", "no" }, { "sub-pos", "69" }, { "sub-scale", "0.74" }, { "sub-margin-x", "330" }, { "sub-ass-override", "force" },
}
-- Some videos have subtitles in the picture itself. Yume's can move to the top, so that both can be read.
local at_top = mp.get_opt("yume-top") == "yes"
local function place_subs()
    mp.set_property("sub-align-y", at_top and "top" or "bottom")
    mp.set_property("sub-margin-y", at_top and (room and "95" or "34") or "40")
end
mp.register_script_message("place", function(v)
    at_top = v == "yes"
    place_subs()
    -- mpv moves a line that is already there only when its position changes, too
    mp.set_property_number("sub-pos", mp.get_property_number("sub-pos", 100) + (at_top and -1 or 1))
end)
place_subs()
local usual = {}
local function update_room()
    local w, h = mp.get_osd_size()
    local vw, vh = mp.get_property_number("dwidth", 0), mp.get_property_number("dheight", 0)
    local shape = vh > 0 and vw / vh or 0
    local window = (w and h and h > 0) and w / h or 0
    local picture_subs = ({ hdmv_pgs_subtitle = true, dvd_subtitle = true, dvb_subtitle = true })[mp.get_property("current-tracks/sub/codec", "")]
    local want = art_dir ~= nil and shape > 1.15 and shape < 1.5 and window > 1.45 and window < 2.1 and h >= 360 and not idle
        and (frame_mode == "auto" or frame_mode == "room") and mp.get_property_number("panscan", 0) == 0
        and mp.get_property("current-vo") == "gpu-next" and not picture_subs and strain == 0
    if want ~= room then
        room = want
        for _, p in ipairs(look) do
            if want then usual[p[1]] = mp.get_property(p[1]) end
            mp.set_property(p[1], want and p[2] or usual[p[1]])
        end
        place_subs()
        mp.commandv("change-list", "glsl-shaders", want and "append" or "remove", utils.join_path(art_dir, "room.glsl"))
    end
    if room and math.abs(shape - room_shape) > 0.001 then
        room_shape = shape
        mp.commandv("change-list", "glsl-shader-opts", "append", ("room/shape=%.4f"):format(shape))
    end
end
-- The glow around other shapes is dimmed, so the eye stays on the picture.
local shade = mp.create_osd_overlay("ass-events")
local shaded = ""
local function update_shade()
    local d = mp.get_property_native("osd-dimensions") or {}
    local data = ""
    if frame_mode ~= "black" and not room and not idle and not screen() and (d.w or 0) > 0 then
        local l, r, t, b = d.ml or 0, d.mr or 0, d.mt or 0, d.mb or 0
        local parts = {}
        local function bar(x0, y0, x1, y1)
            if x1 - x0 > 2 and y1 - y0 > 2 then
                parts[#parts + 1] = ("{\\an7\\pos(0,0)\\bord0\\shad0\\c&H160B10&\\1a&H50&\\p1}m %d %d l %d %d %d %d %d %d"):format(x0, y0, x1, y0, x1, y1, x0, y1)
            end
        end
        bar(0, 0, l, d.h); bar(d.w - r, 0, d.w, d.h); bar(l, 0, d.w - r, t); bar(l, d.h - b, d.w - r, d.h)
        data = table.concat(parts, "\n")
        shade.res_x, shade.res_y, shade.z = d.w, d.h, -20
    end
    if data == shaded then return end
    shaded, shade.data = data, data
    if data == "" then shade:remove() else shade:update() end
end
---------- fitting the drawing to the computer ----------
local function set_frame(mode)
    frame_mode = mode
    local plain = mode == "black" or strain >= 2
    mp.set_property("border-background", plain and "color" or "blur")
end
mp.register_script_message("power", function(l)
    if l == level then return end
    level = l
    mp.command("apply-profile " .. (l == "light" and "yume-light" or l == "max" and "yume-max" or "yume-balanced"))
    set_frame(frame_mode)
    refresh()
end)
-- If the picture keeps stuttering badly, take away decoration, one step at a time. The graphics card
-- also makes the subtitles, so short bursts of dropped frames are normal and do not count.
local late, bad = 0, 0
mp.add_periodic_timer(5, function()
    local now = mp.get_property_number("frame-drop-count", 0)
    local lost = now - late
    late = now
    if screen() or mp.get_property_bool("pause") or lost < 0 or strain >= 2 then bad = 0 return end
    local fps = mp.get_property_number("container-fps", 24)
    bad = lost > fps * 5 * 0.3 and bad + 1 or 0 -- a third of the pictures missing
    if bad >= 8 then
        bad = 0
        strain = room and 1 or 2
        set_frame(frame_mode)
        refresh()
        mp.commandv("script-message-to", mp.get_script_name(), "toast", strain == 1 and "The room was put away, because the video was stuttering."
            or "The glow was put away, because the video was stuttering.")
    end
end)
mp.register_event("start-file", function() strain, late, bad = 0, 0, 0; set_frame(frame_mode) end)

local function check_room()
    update_room()
    update_shade()
end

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
    if not now or screen() or now == seen_last then return end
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

---------- pausing for a screen or for subtitles ----------
local we_paused, resume_after = false, false
local function update_pause()
    local want = not idle and (hold or show == "begin" or show == "leave")
    if want and not we_paused then
        resume_after = not mp.get_property_bool("pause")
        we_paused = true
        mp.set_property_bool("pause", true)
    elseif not want and we_paused then
        we_paused = false
        if resume_after then mp.set_property_bool("pause", false) end
    end
end

---------- time ----------
local timer
timer = mp.add_periodic_timer(0.1, function()
    tick, talk_t = tick + 1, talk_t + 1
    if show then
        show_t = show_t + 1
        if show_t >= show_len and not (show == "begin" and hold) then end_show() return end
    end
    if guest and not screen() and not menu_open then
        guest_t = guest_t + 1
        if guest_t >= guest.time then guest = nil; refresh() return end
    end
    draw()
end, true)

local function start_show(name, seconds, after)
    if show ~= name then talk_t = 0 end
    show, show_t, show_len, after_show = name, 0, seconds * 10, after
    refresh()
end
end_show = function()
    if not show then return end
    local fn = after_show
    show, after_show = nil, nil
    if fn then fn() end
    refresh()
end

---------- keys while a screen is showing ----------
local function row_at_mouse()
    if not box then return end
    local mx, my = mp.get_mouse_pos()
    local px, py = (mx - box.x) / box.k - PANEL.x, (my - box.y) / box.k - PANEL.y
    local i = math.floor((py - ROW0) / ROWH) + 1
    if px >= 0 and px <= PANEL.w and i >= 1 and i <= #actions then return i end
end
local function skip()
    if show then end_show() return true end
    if booting then booting = false; talk_t = 0; refresh() return true end
end
local function move(d) return function() if not skip() then sel = (sel - 1 + d) % #actions + 1; draw() end end end
local keys = {
    MBTN_LEFT = function()
        if skip() then return end
        local i = idle and row_at_mouse()
        if i then sel = i; send(actions[i]) end
    end,
    ENTER = function() if not skip() and idle then send(actions[sel]) end end,
    SPACE = function() skip() end, ESC = function() skip() end,
    UP = move(-1), DOWN = move(1),
}
local bound, osc_hidden = false, false

refresh = function()
    update_pause()
    local mode = screen()
    if mode or guest then timer:resume() else timer:stop() end
    local bind = mode ~= nil and (idle or show ~= nil)
    if bind ~= bound then
        bound = bind
        for k, fn in pairs(keys) do
            if bind then mp.add_forced_key_binding(k, "yume-" .. k, fn) else mp.remove_key_binding("yume-" .. k) end
        end
    end
    local want_hidden = idle or loading or (hold and not waiting) or show ~= nil
    if want_hidden ~= osc_hidden then
        osc_hidden = want_hidden
        mp.commandv("script-message", "osc-visibility", want_hidden and "never" or "auto", "no-osd")
    end
    draw()
    check_room()
end

---------- what is playing ----------
local function pick_theme(name)
    rakugo = theme_mode == "rakugo" or (theme_mode == "auto" and name ~= nil and matches(name, JIDAI))
end
local function stop_guest()
    if guest_due then guest_due:kill(); guest_due = nil end
    guest = nil
end
local function invite(who, delay)
    stop_guest()
    guest_due = mp.add_timeout(delay, function() guest_due = nil; guest, guest_t = who, 0; refresh() end)
end
local function greet(all)
    for _, k in ipairs(KINDS) do
        if matches(all, k[3]) then
            local key = group .. k[1]
            if group ~= "" and greeted == key then return end -- no repeats while zapping through channels
            greeted = key
            return invite({ who = "cast", actor = k[2], line = k[1] - 1, time = 36 }, 1)
        end
    end
    if group ~= "" and greeted == group then return end
    greeted = group
    invite({ who = "hostess", line = mp.get_property_number("duration", 0) > 4200 and 1 or 0, time = 38 }, 1)
end

mp.observe_property("idle-active", "bool", function(_, v)
    idle = v == true
    if idle then pick_theme(nil); hold = false; talk_t = 0 end
    refresh()
end)
mp.observe_property("osd-dimensions", "native", function() draw(); check_room() end)
for _, p in ipairs({ "dwidth", "dheight", "panscan", "current-vo", "current-tracks/sub/codec" }) do mp.observe_property(p, "native", check_room) end
mp.register_script_message("scene", function(name) scene = name; draw() end)
mp.register_script_message("frame", function(mode) set_frame(mode); check_room() end)
set_frame(frame_mode)
mp.observe_property("mouse-pos", "native", function()
    local i = idle and not menu_open and not show and row_at_mouse()
    if i and i ~= sel then sel = i; draw() end
end)
mp.add_timeout(4, function() if booting then skip() end end)

local load_timer = mp.add_timeout(0.3, function() loading = true; refresh() end, true)
local function names()
    local path = mp.get_property("path", "")
    if not path:find("://") then path = path:match("[^/\\]*[/\\]?[^/\\]*$") end -- file and folder name
    return table.concat({ path, mp.get_property("force-media-title", ""), group }, " ")
end
mp.register_event("start-file", function()
    booting, show, after_show, hold, waiting = false, nil, nil, false, false
    update_pause()
    stop_guest()
    actor, talk_t = (actor + math.random(1, 5)) % 6, 0
    pick_theme(names())
    load_timer:kill(); load_timer:resume()
end)
mp.register_event("file-loaded", function()
    load_timer:kill(); loading = false
    local all = names() .. " " .. mp.get_property("media-title", "")
    pick_theme(all)
    if rakugo then
        start_show("begin", 4.8) -- the pause also gives the subtitles a head start
    end
    if cheeky and (matches(all, NAUGHTY) or all:find("18+", 1, true)) then
        invite({ who = "cheeky", time = 53 }, rakugo and 9 or 5)
    elseif guests and not rakugo then
        greet(all)
    end
    refresh()
end)
mp.register_event("end-file", function()
    load_timer:kill(); loading, hold, waiting = false, false, false
    show, after_show = nil, nil
    stop_guest()
    refresh()
end)
mp.observe_property("eof-reached", "bool", function(_, eof)
    if not eof then
        if show == "end" then show, after_show = nil, nil; refresh() end
        return
    end
    local function next_one()
        if mp.get_property_number("playlist-pos-1", 1) < mp.get_property_number("playlist-count", 1) then mp.command("playlist-next") end
    end
    if rakugo then start_show("end", 6.5, next_one) return end
    if guests and mp.get_property_number("playlist-pos-1", 1) >= mp.get_property_number("playlist-count", 1) then
        invite({ who = "hostess", line = 2, time = 40 }, 0)
    end
    next_one()
end)

local function leave(what)
    local eof = mp.get_property_bool("eof-reached")
    local function go()
        if eof then -- finished videos should start from the beginning next time
            mp.set_property("save-position-on-quit", "no")
            mp.command("delete-watch-later-config")
        end
        mp.command(what == "close" and "stop" or "quit")
    end
    if show == "leave" or idle or eof or loading or not rakugo then go() return end
    stop_guest()
    menu_open = false
    start_show("leave", 3.4, go)
end
mp.register_script_message("yume", function(cmd, arg)
    if cmd == "quit" or cmd == "close" then leave(cmd) end
end)
mp.register_script_message("group", function(g) group = g or "" end)
mp.register_script_message("hold", function(v)
    hold, waiting = v ~= "no", v == "wait"
    if not hold then waiting = false end
    refresh()
end)
mp.observe_property("pause", "bool", function(_, paused)
    if paused == false and we_paused then -- the viewer pressed play: do as they say
        we_paused = false
        if hold then hold, waiting = false, false; send("nowait") end
        if show == "begin" then show, after_show = nil, nil end
        refresh()
    end
end)
mp.register_script_message("config", function(theme, naughty, hello)
    theme_mode, cheeky, guests = theme, naughty ~= "no", hello ~= "no"
    if not cheeky or not guests then stop_guest() end
    pick_theme(not idle and names() .. " " .. mp.get_property("media-title", "") or nil)
    talk_t = 0
    refresh()
end)

---------- menus ----------
local generation = 0
local function opened()
    generation = generation + 1
    menu_open, booting = true, false
    refresh()
    local mine = generation
    return function()
        if mine == generation then menu_open = false; talk_t = 0; refresh() end
    end
end
mp.register_script_message("show-menu-file", function(path)
    local f = io.open(path, "r")
    if not f then return end
    local m = utils.parse_json(f:read("*a"))
    f:close()
    if not m then return end
    input.select({
        prompt = m.title, items = m.items, default_item = m.default,
        submit = function(i) send("pick", m.id, tostring(i)) end,
        closed = opened(),
    })
end)
mp.register_script_message("ask-link", function(default)
    input.get({
        prompt = "Paste a link, then press Enter:", default_text = default or "",
        submit = function(t) send("link-entered", t) end,
        closed = opened(),
    })
end)

---------- to the next channel or video ----------
-- Round buttons at both sides of the picture, which come and go with the controls.
local sides = { { id = "prev", d = -1, name = "" }, { id = "next", d = 1, name = "" } }
local side_art = mp.create_osd_overlay("ass-events")
local side_on, side_drawn = false, ""
local function update_sides()
    local w, h = mp.get_osd_size()
    local usable = side_on and not screen() and not menu_open and (w or 0) > 0 and h > 200
    local mx, my = mp.get_mouse_pos()
    local r, out = usable and math.max(h * 0.045, 20) or 0, {}
    for _, s in ipairs(sides) do
        local x, y = s.d < 0 and r * 1.7 or (w or 0) - r * 1.7, (h or 0) / 2
        local on = usable and s.name ~= ""
        s.over = on and (mx - x) ^ 2 + (my - y) ^ 2 < (r * 1.25) ^ 2
        if on then
            mp.set_mouse_area(x - r * 1.2, y - r * 1.2, x + r * 1.2, y + r * 1.2, "yume-" .. s.id)
            mp.enable_key_bindings("yume-" .. s.id)
            local k, a, t = r * 0.5523, s.over and "&H10&" or "&H60&", r * 0.38
            out[#out + 1] = ("{\\an7\\pos(%d,%d)\\bord%.1f\\shad0\\1c%s\\3c&HB8E2FF&\\1a%s\\3a&H60&\\p1}m %d 0 b %d %d %d %d 0 %d b %d %d %d %d %d 0 b %d %d %d %d 0 %d b %d %d %d %d %d 0"):format(
                x, y, math.max(r * 0.035, 1), s.over and "&H3F32C8&" or "&H22101A&", a,
                -r, -r, -k, -k, -r, -r, k, -r, r, -k, r, r, k, k, r, r, -k, r, -r, k, -r)
            -- an arrow, as two strokes
            out[#out + 1] = ("{\\an7\\pos(%d,%d)\\bord0\\shad0\\1c&HE6F4FF&\\p1}m %d 0 l %d %d %d %d %d 0 %d %d %d %d"):format(x + s.d * r * 0.06, y,
                s.d * t * 0.8, -s.d * t * 0.25, -t * 1.05, -s.d * t * 0.62, -t * 0.7, s.d * t * 0.1, -s.d * t * 0.62, t * 0.7, -s.d * t * 0.25, t * 1.05)
            if s.over then
                out[#out + 1] = ("{\\an%d\\pos(%d,%d)\\q2\\fs%d\\bord%.1f\\shad0\\1c&HE6F4FF&\\3c&H180A12&}%s"):format(s.d < 0 and 4 or 6, x - s.d * r * 1.5, y,
                    r * 0.72, r * 0.07, s.name:gsub("[\\{}]", "/"):gsub("\n", " "))
            end
        else
            mp.disable_key_bindings("yume-" .. s.id)
        end
    end
    local data = table.concat(out, "\n")
    if data == side_drawn then return end
    side_drawn, side_art.data, side_art.z = data, data, 5
    side_art.res_x, side_art.res_y = w or 0, h or 0
    if data == "" then side_art:remove() else side_art:update() end
end
local side_timer
side_timer = mp.add_timeout(1.4, function()
    if sides[1].over or sides[2].over then side_timer:resume() return end
    side_on = false
    update_sides()
end, true)
for _, s in ipairs(sides) do
    local press = function() send(s.id) end
    mp.set_key_bindings({ { "mbtn_left", press }, { "mbtn_left_dbl", "ignore" } }, "yume-" .. s.id, "force")
end
mp.observe_property("mouse-pos", "native", function(_, p)
    if not p or not p.hover then
        if side_on then side_on = false; update_sides() end
        return
    end
    side_on = true
    side_timer:kill(); side_timer:resume()
    update_sides()
end)
mp.register_script_message("sides", function(prev, next_name) sides[1].name, sides[2].name = prev or "", next_name or ""; update_sides() end)
mp.observe_property("osd-dimensions", "native", update_sides)

---------- messages ----------
local note = mp.create_osd_overlay("ass-events")
local note_text, toast_text, toast_timer = "", "", nil
local fetch_text = "" -- the download of the speech model, shown on the start screen
local function show_message()
    local text = toast_text ~= "" and toast_text or note_text ~= "" and note_text or idle and fetch_text or ""
    message = text ~= ""
    if message then
        note.res_x, note.res_y = 1280, 720
        note.data = "{\\an7\\pos(20,14)\\fs26\\bord1.5\\shad0}" .. text:gsub("[\\{}]", "/"):gsub("\n", "\\N")
        note:update()
    else
        note:remove()
    end
    draw()
end
mp.register_script_message("note", function(t) note_text = t; show_message() end)
mp.register_script_message("toast", function(t)
    toast_text = t
    if toast_timer then toast_timer:kill() end
    toast_timer = mp.add_timeout(4, function() toast_text = ""; show_message() end)
    show_message()
end)
mp.register_script_message("fetch", function(t) fetch_text = t; show_message() end)
mp.register_script_message("fetching", function(t) if not idle then mp.commandv("script-message-to", mp.get_script_name(), "toast", t) end end)
mp.observe_property("idle-active", "bool", function() show_message() end)
