// What Frak! looks like: its own Metal shaders (Shaders.swift), translated. BBCGameKit/Web/page/render.js has the rest.
export const bloom = { threshold: 1.30, knee: 0.35, gain: 0.68 };
export const room = 0.5;              // seconds: the Mac game's sound is in a small room
export const numbers = 26;            // this game's TerrainUniforms

export const prefilter = `
uniform sampler2D src;
uniform vec4 p;
void main() {
  vec3 c = drawn(src, uv).rgb;
  float b = max(c.r, max(c.g, c.b));
  colour = vec4(c * max(0.0, b - p.x) / max(b, 1e-4), 1.0);
}`;

export const backdrop = `
#undef rockA
#undef rockB
#undef lightPos
#undef lightCol
#define arena u[3]
#define rockA u[4]
#define rockB u[5]
#define trim u[6]
#define lightPos(i) u[10 + (i)]
#define lightCol(i) u[18 + (i)]
float clouds(vec2 p) {
  float v = 0.0, a = 0.5;
  for (int i = 0; i < 4; i++) { v += a * vnoise(p); p *= 2.07; a *= 0.5; }
  return v;
}
void main() {
  vec2 ndc = vec2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0), w = cam.xy + ndc * cam.zw * 0.5;
  if (params.z > 0.5) w.y = cam.y - ndc.y * cam.w * 0.5;              // an upside-down stage
  float t = params.x, light = clamp(params.y, 0.015, 1.0), theme = params.w;
  vec2 world = max(vec2(1.0), level.xy);
  colour = vec4(0.0, 0.0, 0.0, 1.0);
  // Black in the score bands, and past the ends of the stage.
  if (uv.x < arena.x || uv.x > arena.z || uv.y < arena.y || uv.y > arena.w || w.x < 0.0 || w.x > world.x || w.y < 0.0 || w.y > world.y) return;

  // The BBC Micro picture: plain cyan, green or red, and black with the light out.
  if (int(level.w + 0.5) == 2) {
    if (light >= 0.25) colour.rgb = theme < 0.5 ? vec3(0.0, 1.0, 1.0) : theme < 1.5 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
    return;
  }

  // The sky, with a glow around the sun.
  float up = clamp(w.y / world.y, 0.0, 1.0);
  vec3 col = mix(skyBottom.rgb, skyTop.rgb, smoothstep(0.04, 0.94, up));
  float sun = length((w - vec2(cam.x * 0.45 + 520.0, world.y * 0.84)) * vec2(0.7, 1.0));
  col += mix(vec3(1.0, 0.98, 0.84), trim.rgb, 0.12) * exp(-sun * 0.0032) * 0.26;

  // Drifting clouds.
  float far = clouds(vec2(w.x * 0.0026 + t * 0.010, w.y * 0.0065)), near = clouds(vec2(w.x * 0.0052 + t * 0.022 + 9.3, w.y * 0.011));
  float cloud = (smoothstep(0.54, 0.78, far) * 0.16 + smoothstep(0.58, 0.82, near) * 0.14) * smoothstep(0.28, 0.76, up);
  col = mix(col, theme > 1.5 ? vec3(1.0, 0.86, 0.74) : vec3(1.0), cloud);

  // The skyline, in two layers.
  if (theme < 0.5) {                  // volcanoes
    float fx = w.x * 0.40, mx = w.x * 0.68, peak = fract(fx / 640.0) - 0.5;
    if (w.y < 108.0 + 46.0 * exp(-peak * peak * 18.0) + 18.0 * sin(fx * 0.012)) col = mix(col, rockA.rgb, 0.34);
    if (w.y < 56.0 + 24.0 * sin(mx * 0.009 + 1.2) + 14.0 * cos(mx * 0.023)) col = mix(col, rockB.rgb, 0.46);
  } else if (theme < 1.5) {           // jungle
    float fx = w.x * 0.42, mx = w.x * 0.72;
    if (w.y < 96.0 + 36.0 * sin(fx * 0.0065) + 16.0 * abs(sin(fx * 0.032))) col = mix(col, rockA.rgb, 0.38);
    if (w.y < 62.0 + 18.0 * sin(mx * 0.018) + 16.0 * pow(abs(sin(mx * 0.055)), 0.6)) col = mix(col, rockB.rgb, 0.52);
  } else {                            // a city
    float mx = w.x * 0.75, b1 = floor(w.x * 0.45 / 54.0), b2 = floor(mx / 40.0);
    if (w.y < 74.0 + 68.0 * step(0.32, hash21(vec2(b1, 7.0))) * hash21(vec2(b1, 13.0))) col = mix(col, rockA.rgb, 0.40);
    float tower = 46.0 + 54.0 * step(0.38, hash21(vec2(b2, 19.0))) * (0.4 + 0.6 * hash21(vec2(b2, 23.0)));
    if (w.y < tower) {
      col = mix(col, rockB.rgb, 0.56);
      vec2 pane = vec2(mx / 10.0, w.y / 12.0), f = fract(pane);
      if (f.x > 0.35 && f.x < 0.65 && f.y > 0.35 && f.y < 0.70 && hash21(floor(pane)) >= 0.72 && w.y < tower - 6.0)
        col = mix(col, vec3(1.0, 0.85, 0.38), 0.25);
    }
  }
  col *= light;

  // Lamps: faint by day, and all there is to see by when the light is out.
  vec3 lit = vec3(0.0);
  for (int i = 0; i < 8; i++) {
    vec4 lp = lightPos(i);
    if (lp.z <= 0.0) continue;
    float att = clamp(1.0 - length(w - lp.xy) / lp.z, 0.0, 1.0);
    lit += lightCol(i).rgb * att * att * lp.w;
  }
  colour.rgb = col + lit * (0.06 + 0.94 * (1.0 - light));
}`;

export const composite = `void main() {
  bool inside = uv.x >= playField.x && uv.x <= playField.z && uv.y >= playField.y && uv.y <= playField.w;
  vec3 grey = vec3(0.299, 0.587, 0.114);
  if (int(a.x + 0.5) == 2) {          // BBC Micro: the field exactly as drawn
    vec3 col = drawn(scene, uv).rgb;
    if (inside) {
      col *= twist.z;
      col = mix(col, vec3(dot(col, grey)), twist.y);
      colour = vec4(clamp(col, 0.0, 1.0) * a.w, 1.0);
    } else colour = vec4(aces(col * 1.05) * a.w, 1.0);
    return;
  }
  vec2 dir = uv - 0.5;
  float ca = 0.0004 * dot(dir, dir) * 4.0;
  vec3 col = vec3(drawn(scene, uv - dir * ca).r, drawn(scene, uv).g, drawn(scene, uv + dir * ca).b);
  col += drawn(bloom, uv).rgb * a.y;
  if (inside) {                       // the flash, and the twists of the later loops
    col = (col + flash.rgb) * twist.z;
    col = mix(col, dot(col, grey) * vec3(0.94, 1.0, 0.90), twist.y);
  }
  col = aces(col * 1.05);
  col *= 1.0 - dot(dir, dir) * 0.45;
  col += (hash21(gl_FragCoord.xy + fract(a.z) * 91.0) - 0.5) * 0.014;
  colour = vec4(col * a.w, 1.0);
}`;
