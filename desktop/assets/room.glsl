// The view from the kotatsu: draws the picture onto an old television in a rendered room.
// The room's own light, the falling snow and the steam are added here, and the glow of the
// screen is coloured by what is playing.
//!PARAM shape
//!DESC width divided by height of the picture
//!TYPE DYNAMIC float
//!MINIMUM 0.5
//!MAXIMUM 4.0
1.3333

//!PARAM PTS
//!DESC time in the video, which moves the snow and the steam
//!TYPE DYNAMIC float
0.0

//!PARAM crt
//!DESC strength of the tube look
//!TYPE DYNAMIC float
//!MINIMUM 0.0
//!MAXIMUM 1.0
1.0

//!HOOK OUTPUT
//!BIND HOOKED
//!BIND ROOM
//!BIND GLOW
//!DESC Yume kotatsu room

#define moment mod(PTS, 3600.0)
const vec4 TV = vec4(0.232, 0.055, 0.712, 0.695); // left, top, right, bottom of the glass

vec3 lin(vec3 c) { return pow(max(c, vec3(0.0)), vec3(2.2)); }
vec3 enc(vec3 c) { return pow(max(c, vec3(0.0)), vec3(1.0 / 2.2)); }
float hash(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 45758.5453); }

// The picture fills the 4:3 glass; whatever is a little wider or taller is cut evenly.
vec3 picture(vec2 uv) {
    float k = shape / (4.0 / 3.0);
    uv = (uv - 0.5) * vec2(min(1.0, 1.0 / k), min(1.0, k)) + 0.5;
    return lin(HOOKED_tex(clamp(uv, 0.001, 0.999)).rgb);
}

float flakes(vec2 p, float scale, float speed, float seed) {
    p = p * scale + vec2(0.0, -moment * speed);
    p.x += 0.35 * sin(moment * 0.5 + p.y * 0.7 + seed);
    vec2 cell = floor(p), f = fract(p) - 0.5;
    float h = hash(cell + seed);
    if (h < 0.55) return 0.0;
    vec2 o = vec2(hash(cell + seed + 3.1), hash(cell + seed + 7.7)) * 0.7 - 0.35;
    float r = 0.05 + 0.07 * hash(cell + seed + 1.3);
    return smoothstep(r, r * 0.3, length(f - o));
}

vec4 hook() {
    vec2 pos = HOOKED_pos;
    vec4 base = texture(ROOM, pos);
    vec3 color = lin(base.rgb);

    // average colours of the picture: overall, and left / middle / right for the table
    vec3 all = vec3(0.0), side[3];
    for (int x = 0; x < 3; x++) {
        side[x] = vec3(0.0);
        for (int i = 0; i < 2; i++)
            for (int j = 0; j < 4; j++)
                side[x] += picture(vec2((float(x) + 0.3 + 0.4 * float(i)) / 3.0, 0.2 + 0.2 * float(j)));
        side[x] /= 8.0;
        all += side[x] / 3.0;
    }

    vec2 uv = (pos - TV.xy) / (TV.zw - TV.xy);
    vec2 c = uv * 2.0 - 1.0;
    vec2 q = abs(c) * vec2(4.0 / 3.0, 1.0) - vec2(4.0 / 3.0, 1.0) + 0.10; // rounded corners
    float edge = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 0.10;
    float glass = 1.0 - smoothstep(-0.012, 0.0, edge);

    if (abs(c.x) > 1.0 || abs(c.y) > 1.0 || glass < 1.0) { // the room, lit by the screen
        vec3 tint = all;
        if (pos.y > 0.70) {
            float u = clamp(uv.x, 0.0, 1.0) * 2.0;
            tint = mix(all, u < 1.0 ? mix(side[0], side[1], u) : mix(side[1], side[2], u - 1.0), 0.7);
        }
        vec3 light = min(lin(texture(GLOW, pos).rgb), vec3(0.42)); // no glaring rim around the glass
        color += light * mix(tint, vec3(dot(tint, vec3(0.3, 0.6, 0.1))), 0.25) * 0.8;
    }
    if (glass > 0.0) {
        vec2 bent = c * (1.0 - crt * 0.022 * (2.0 - dot(c, c))); // the bulge of the tube
        vec3 p = picture(clamp(bent * 0.5 + 0.5, 0.0, 1.0));
        float lines = 1.0 - crt * 0.10 * (0.5 + 0.5 * cos(uv.y * 240.0 * 6.28318)) * smoothstep(560.0, 690.0, HOOKED_size.y * 0.64);
        float shade = 1.0 - crt * 0.34 * pow(clamp(length(c * vec2(0.72, 0.78)), 0.0, 1.2), 4.0);
        float inside = 1.0 - smoothstep(-0.03, -0.004, edge);
        color = mix(color, p * lines * shade * 1.04 * inside + lin(base.rgb) * 0.55, glass);
    }

    if (base.a > 0.01) { // snow behind the window panes
        vec2 w = pos * vec2(16.0 / 9.0, 1.0);
        float s = flakes(w, 26.0, 1.3, 1.0) * 0.9 + flakes(w, 38.0, 1.5, 5.0) * 0.6 + flakes(w, 56.0, 1.7, 9.0) * 0.4;
        color = mix(color, vec3(0.86, 0.90, 1.0), clamp(s, 0.0, 0.95) * base.a);
    }

    vec2 t = (pos - vec2(0.8155, 0.722)) * vec2(16.0 / 9.0, 1.0); // steam from the tea
    float up = -t.y / 0.17;
    if (up > 0.0 && up < 1.0 && abs(t.x) < 0.08) {
        float e = 0.0;
        for (int k = 0; k < 3; k++) {
            float f = float(k);
            float x = (f - 1.0) * 0.006 + up * 0.013 * sin(6.0 * up - 0.9 * moment + f * 2.0) + up * 0.006 * sin(12.0 * up - 1.4 * moment + f);
            e += exp(-pow((t.x - x) / (0.0028 + 0.012 * up), 2.0)) * (0.6 + 0.4 * sin(9.0 * up - 1.1 * moment + f * 1.7));
        }
        color += vec3(0.9, 0.86, 0.8) * e * smoothstep(0.0, 0.1, up) * pow(1.0 - up, 1.5) * 0.055;
    }
    return vec4(enc(color), 1.0);
}
