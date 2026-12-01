let shaderSource = """
#include <metal_stdlib>
using namespace metal;

struct FSOut {
    float4 position [[position]];
    float2 uv;
};

vertex FSOut fullscreenVertex(uint vid [[vertex_id]]) {
    const float2 pos[3] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
    FSOut o;
    o.position = float4(pos[vid], 0, 1);
    o.uv = pos[vid] * 0.5 + 0.5;
    o.uv.y = 1.0 - o.uv.y;
    return o;
}

struct SpriteInstance {
    float4 posSize;
    float4 uv;
    float4 color;
    float4 extra;
};

struct SpriteOut {
    float4 position [[position]];
    float2 uv;
    float4 color;
};

vertex SpriteOut spriteVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                              const device SpriteInstance* inst [[buffer(0)]],
                              constant float4& xform [[buffer(1)]]) {
    const float2 corners[4] = { float2(-0.5, -0.5), float2(0.5, -0.5), float2(-0.5, 0.5), float2(0.5, 0.5) };
    SpriteInstance s = inst[iid];
    float2 local = corners[vid] * s.posSize.zw;
    float rot = s.extra.x;
    if (rot != 0.0) {
        float c = cos(rot), si = sin(rot);
        local = float2(local.x * c - local.y * si, local.x * si + local.y * c);
    }
    float2 world = s.posSize.xy + local;
    SpriteOut o;
    o.position = float4((world - xform.xy) * xform.zw, 0, 1);
    float2 uvs[4] = { s.uv.xw, s.uv.zw, s.uv.xy, s.uv.zy };
    o.uv = uvs[vid];
    o.color = s.color;
    return o;
}

fragment float4 spriteFragment(SpriteOut in [[stage_in]], texture2d<float> atlas [[texture(0)]], sampler s [[sampler(0)]]) {
    return atlas.sample(s, in.uv) * in.color;
}

// ---------------------------------------------------------------- open-air sunlit BBC sky backdrop & Lights-Out

struct TerrainU {
    float4 cam;       // cx, cy, viewW, viewH
    float4 params;    // time, lightLevel (0.02..1.0), flipY, theme
    float4 level;     // worldW, worldH, stage, hitFlash
    float4 arenaUV;   // minU, minV, maxU, maxV
    float4 rockA;     // distant parallax silhouette
    float4 rockB;     // mid parallax silhouette
    float4 trim;
    float4 skyTop;
    float4 skyBottom;
    float4 glowCol;
    float4 lightPos[8];
    float4 lightCol[8];
};

float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float noise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i), b = hash21(i + float2(1, 0)), c = hash21(i + float2(0, 1)), d = hash21(i + float2(1, 1));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(float2 p) {
    float v = 0.0, amp = 0.5;
    for (int i = 0; i < 4; i++) {
        v += amp * noise(p);
        p *= 2.07;
        amp *= 0.5;
    }
    return v;
}

fragment float4 terrainFragment(FSOut in [[stage_in]],
                                constant TerrainU& u [[buffer(0)]],
                                texture2d<float> sdf [[texture(0)]],
                                sampler s [[sampler(0)]]) {
    float2 ndc = float2(in.uv.x * 2.0 - 1.0, 1.0 - in.uv.y * 2.0);
    float2 wuv = u.cam.xy + ndc * (u.cam.zw * 0.5);
    float flipY = u.params.z;
    if (flipY > 0.5) {
        wuv.y = u.cam.y - ndc.y * (u.cam.w * 0.5);
    }

    float t = u.params.x;
    float lightLevel = clamp(u.params.y, 0.015, 1.0);
    float worldW = max(1.0, u.level.x);
    float worldH = max(1.0, u.level.y);

    // Command cabinet surround outside central 640x560 arena
    bool outsideArena = in.uv.x < u.arenaUV.x || in.uv.x > u.arenaUV.z || in.uv.y < u.arenaUV.y || in.uv.y > u.arenaUV.w;
    if (outsideArena || wuv.x < 0.0 || wuv.x > worldW || wuv.y < 0.0 || wuv.y > worldH) {
        float2 guv = float2(in.uv.x * u.cam.z / 32.0, in.uv.y * u.cam.w / 32.0);
        float2 cell = abs(fract(guv) - 0.5);
        float grid = 1.0 - smoothstep(0.47, 0.50, max(cell.x, cell.y));
        float3 cab = float3(0.014, 0.018, 0.028) + u.trim.rgb * (0.045 * (1.0 - grid));
        return float4(cab, 1.0);
    }

    float vy = clamp(wuv.y / worldH, 0.0, 1.0);
    float theme = u.params.w;
    int mode = int(u.level.w + 0.5);

    // Authentic 1984 BBC Micro Mode 1 flat backgrounds: L1 Cyan, L2 Green, L3 Red, Black on Lights Out
    if (mode == 2) {
        if (lightLevel < 0.25) {
            return float4(0.0, 0.0, 0.0, 1.0);
        }
        float3 bbcSky = theme < 0.5 ? float3(0.0, 1.0, 1.0)
                     : (theme < 1.5 ? float3(0.0, 1.0, 0.0) : float3(1.0, 0.0, 0.0));
        return float4(bbcSky, 1.0);
    }

    // 1. Vibrant open-air sky gradient keyed to the 3 BBC Micro themes
    float3 col = mix(u.skyBottom.rgb, u.skyTop.rgb, smoothstep(0.04, 0.94, vy));

    // Soft atmospheric sun glow & gentle angled daylight shafts
    float2 sunPos = float2(u.cam.x * 0.45 + 520.0, worldH * 0.84);
    float sunDist = length((wuv - sunPos) * float2(0.7, 1.0));
    float sunGlow = exp(-sunDist * 0.0032) * 0.26;
    col += mix(float3(1.0, 0.98, 0.84), u.trim.rgb, 0.12) * sunGlow;

    // 2. Layered painterly drifting clouds (subtly tinted so yellow/magenta sprites pop cleanly!)
    float cloudFar = fbm(float2(wuv.x * 0.0026 + t * 0.010, wuv.y * 0.0065));
    float cloudNear = fbm(float2(wuv.x * 0.0052 + t * 0.022 + 9.3, wuv.y * 0.011));
    float cloudMask = (smoothstep(0.54, 0.78, cloudFar) * 0.16 + smoothstep(0.58, 0.82, cloudNear) * 0.14)
                    * smoothstep(0.28, 0.76, vy);
    float3 cloudTint = theme > 1.5 ? float3(1.0, 0.86, 0.74) : float3(1.0, 1.0, 1.0);
    col = mix(col, cloudTint, cloudMask);

    // 3. Two-tier artistic parallax silhouettes per level along the lower horizon
    if (theme < 0.5) {
        // Level 1: Prehistoric volcanic peaks & rolling mesas
        float farX = wuv.x * 0.40;
        float midX = wuv.x * 0.68;
        float volcano = 108.0 + 46.0 * exp(-pow(fract(farX / 640.0) - 0.5, 2.0) * 18.0) + 18.0 * sin(farX * 0.012);
        if (wuv.y < volcano) {
            col = mix(col, u.rockA.rgb, 0.34);
        }
        float nearH = 56.0 + 24.0 * sin(midX * 0.009 + 1.2) + 14.0 * cos(midX * 0.023);
        if (wuv.y < nearH) {
            col = mix(col, u.rockB.rgb, 0.46);
        }
    } else if (theme < 1.5) {
        // Level 2: Misty rainforest canopy mountains & layered jungle treeline
        float farX = wuv.x * 0.42;
        float midX = wuv.x * 0.72;
        float farHill = 96.0 + 36.0 * sin(farX * 0.0065) + 16.0 * abs(sin(farX * 0.032));
        if (wuv.y < farHill) {
            col = mix(col, u.rockA.rgb, 0.38);
        }
        float crowns = 62.0 + 18.0 * sin(midX * 0.018) + 16.0 * pow(abs(sin(midX * 0.055)), 0.6);
        if (wuv.y < crowns) {
            col = mix(col, u.rockB.rgb, 0.52);
        }
    } else {
        // Level 3: Stepped retro skyline towers & crimson twilight glow
        float farX = wuv.x * 0.45;
        float midX = wuv.x * 0.75;
        float b1 = floor(farX / 54.0);
        float towerFar = 74.0 + 68.0 * step(0.32, hash21(float2(b1, 7.0))) * hash21(float2(b1, 13.0));
        if (wuv.y < towerFar) {
            col = mix(col, u.rockA.rgb, 0.40);
        }
        float b2 = floor(midX / 40.0);
        float towerNear = 46.0 + 54.0 * step(0.38, hash21(float2(b2, 19.0))) * (0.4 + 0.6 * hash21(float2(b2, 23.0)));
        if (wuv.y < towerNear) {
            col = mix(col, u.rockB.rgb, 0.56);
            // Tiny subtle warm window dots in darker city silhouettes
            float wx = fract(midX / 10.0), wy = fract(wuv.y / 12.0);
            float winOn = step(0.72, hash21(float2(floor(midX / 10.0), floor(wuv.y / 12.0))));
            if (wx > 0.35 && wx < 0.65 && wy > 0.35 && wy < 0.70 && winOn > 0.5 && wuv.y < towerNear - 6.0) {
                col = mix(col, float3(1.0, 0.85, 0.38), 0.25);
            }
        }
    }

    // Apply Lights-Out ambient darkness factor smoothly (1.0 daylight -> 0.015 pitch black!)
    col *= lightLevel;

    // 3. Dynamic point lights (subtle warm accent in daylight, dramatic lantern illumination in Lights-Out!)
    float3 dynLight = float3(0.0);
    for (int i = 0; i < 8; i++) {
        float4 lp = u.lightPos[i];
        if (lp.z <= 0.0) continue;
        float dist = length(wuv - lp.xy);
        float att = clamp(1.0 - dist / lp.z, 0.0, 1.0);
        dynLight += u.lightCol[i].rgb * (att * att * lp.w);
    }
    col += dynLight * (0.06 + 0.94 * (1.0 - lightLevel));

    col += sdf.sample(s, float2(0.5)).rgb * 0.0;
    return float4(col, 1.0);
}

// ---------------------------------------------------------------- bloom

fragment float4 bloomPrefilter(FSOut in [[stage_in]], texture2d<float> src [[texture(0)]],
                               sampler s [[sampler(0)]], constant float4& p [[buffer(0)]]) {
    float3 c = src.sample(s, in.uv).rgb;
    float b = max(c.r, max(c.g, c.b));
    float k = max(0.0, b - p.x) / max(b, 1e-4);
    return float4(c * k, 1.0);
}

fragment float4 bloomDown(FSOut in [[stage_in]], texture2d<float> src [[texture(0)]],
                          sampler s [[sampler(0)]], constant float4& p [[buffer(0)]]) {
    float2 t = p.zw;
    float3 a = src.sample(s, in.uv + t * float2(-1, -1)).rgb;
    float3 b = src.sample(s, in.uv + t * float2(1, -1)).rgb;
    float3 c = src.sample(s, in.uv + t * float2(-1, 1)).rgb;
    float3 d = src.sample(s, in.uv + t * float2(1, 1)).rgb;
    float3 e = src.sample(s, in.uv).rgb;
    return float4((a + b + c + d) * 0.125 + e * 0.5, 1.0);
}

fragment float4 bloomUp(FSOut in [[stage_in]], texture2d<float> src [[texture(0)]],
                        sampler s [[sampler(0)]], constant float4& p [[buffer(0)]]) {
    float2 t = p.zw * p.x;
    float3 c = src.sample(s, in.uv).rgb * 4.0;
    c += (src.sample(s, in.uv + t * float2(-1, 0)).rgb + src.sample(s, in.uv + t * float2(1, 0)).rgb
        + src.sample(s, in.uv + t * float2(0, -1)).rgb + src.sample(s, in.uv + t * float2(0, 1)).rgb) * 2.0;
    c += src.sample(s, in.uv + t * float2(-1, -1)).rgb + src.sample(s, in.uv + t * float2(1, -1)).rgb
       + src.sample(s, in.uv + t * float2(-1, 1)).rgb + src.sample(s, in.uv + t * float2(1, 1)).rgb;
    return float4(c / 16.0 * p.y, 1.0);
}

// ---------------------------------------------------------------- composite

struct CompU {
    float4 a;
    float4 res;
    float4 flash;
    float4 arenaUV;
    float4 twist;
};

float3 aces(float3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

fragment float4 compositeFragment(FSOut in [[stage_in]],
                                  texture2d<float> scene [[texture(0)]],
                                  texture2d<float> bloom [[texture(1)]],
                                  sampler s [[sampler(0)]],
                                  constant CompU& u [[buffer(0)]]) {
    int mode = int(u.a.x + 0.5);
    float2 uv = in.uv;
    float2 res = u.res.xy;
    float t = u.a.z;

    if (mode == 1) {
        float2 cc = uv * 2.0 - 1.0;
        cc *= 1.0 + dot(cc, cc) * float2(0.035, 0.05);
        uv = cc * 0.5 + 0.5;
        if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) { return float4(0, 0, 0, 1); }
    }

    float2 suv = uv;
    if (mode == 2) {
        float2 grid = float2(512.0, 320.0);
        suv = (floor(uv * grid) + 0.5) / grid;
    }

    float3 col;
    if (mode == 0) {
        float2 dir = (uv - 0.5);
        float ca = 0.0004 * dot(dir, dir) * 4.0;
        col.r = scene.sample(s, uv - dir * ca).r;
        col.g = scene.sample(s, uv).g;
        col.b = scene.sample(s, uv + dir * ca).b;
    } else {
        col = scene.sample(s, suv).rgb;
    }
    float3 bl = bloom.sample(s, suv).rgb;
    col += bl * u.a.y;
    col += u.flash.rgb;

    bool inArena = suv.x >= u.arenaUV.x && suv.x <= u.arenaUV.z && suv.y >= u.arenaUV.y && suv.y <= u.arenaUV.w;
    if (inArena) {
        col *= u.twist.z;
        if (u.twist.y > 0.0) {
            float luma = dot(col, float3(0.299, 0.587, 0.114));
            col = mix(col, float3(luma * 0.94, luma * 1.0, luma * 0.90), u.twist.y);
        }
    }

    if (mode == 2) {
        // Pure authentic BBC Micro Mode 1 display inside arena (zero ACES/bloom/dithering), crisp HUD outside!
        col = scene.sample(s, uv).rgb;
        if (inArena) {
            col *= u.twist.z;
            if (u.twist.y > 0.0) {
                float luma = dot(col, float3(0.299, 0.587, 0.114));
                col = mix(col, float3(luma, luma, luma), u.twist.y);
            }
            col *= u.a.w;
            return float4(clamp(col, 0.0, 1.0), 1.0);
        }
        col = aces(col * 1.05) * u.a.w;
        return float4(col, 1.0);
    }

    col = aces(col * 1.05);
    float2 v = uv - 0.5;
    col *= 1.0 - dot(v, v) * (mode == 1 ? 0.85 : 0.45);

    if (mode == 1) {
        float line = sin(uv.y * res.y * 3.14159 / 3.0) * 0.5 + 0.5;
        col *= 0.76 + 0.24 * line;
        int m = int(floor(in.position.x)) % 3;
        float3 mask = m == 0 ? float3(1.0, 0.84, 0.84) : (m == 1 ? float3(0.84, 1.0, 0.84) : float3(0.84, 0.84, 1.0));
        col *= mask * 1.10;
    } else {
        float gr = hash21(in.position.xy + fract(t) * 91.0) - 0.5;
        col += gr * 0.014;
    }
    col *= u.a.w;
    return float4(col, 1.0);
}
"""
