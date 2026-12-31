// The 3D view: WebGL 2, no library. The shading (key light and fill that follow the viewer),
// the ambient occlusion with its blur, the projected ground shadow, the outlines and the grid
// steps follow crates/viewport-gpu/shaders/viewport.wgsl, src/view/ground_shadow.rs and
// crates/viewport/src/grid.rs of SolidCraft; the drawing code around them is this demo's own.
import { Camera, V, VIEWS, between, frame, matInv, matMul, setFrame, sideOf } from "./camera.js";

const HEAD = `#version 300 es
precision highp float; precision highp int; precision highp usampler2D; precision highp sampler2D;
`;
// Four texels a body: colour and opacity (0: not shown), flags (picked, an open sheet, without its
// edges; opacity 0: turned off, clicked through), where the colours of its faces
// begin (opacity 0: none has its own), nothing. Then a texel a face; opacity 0: as the body.
const BODY = `
uniform sampler2D bodies;
vec4 bodyColor(uint b){ return texelFetch(bodies, ivec2(int(b & 511u) * 4, int(b >> 9u)), 0); }
vec4 bodyFlags(uint b){ return texelFetch(bodies, ivec2(int(b & 511u) * 4 + 1, int(b >> 9u)), 0); }
vec4 faceColor(uint b, uint f){
  vec4 own = bodyColor(b), at = texelFetch(bodies, ivec2(int(b & 511u) * 4 + 2, int(b >> 9u)), 0);
  if (own.a <= 0.0 || at.a <= 0.0) return own;
  uvec3 k = uvec3(at.rgb * 255.0 + 0.5); uint i = (k.r | k.g << 8u | k.b << 16u) + f;
  vec4 c = texelFetch(bodies, ivec2(int(i & 2047u), int(i >> 11u)), 0);
  return c.a > 0.0 ? c : own;
}
`;
const CUT = `
uniform vec4 cut[6]; uniform int cuts; // the section: what is past any of these planes is left out
bool gone(vec3 p){ for (int k = 0; k < cuts; k++) if (dot(cut[k].xyz, p) > cut[k].w) return true; return false; }
`;
const FACE_VS = HEAD + BODY + `
layout(location=0) in vec3 p; layout(location=1) in vec3 n; layout(location=2) in uvec2 id;
layout(location=3) in vec4 r0; layout(location=4) in vec4 r1; layout(location=5) in vec4 r2; layout(location=6) in uint whose; layout(location=7) in float k;
uniform mat4 vp; uniform int pass; // 0: opaque, 1: see-through, 2: turned off, 3 and 4: as 0 and 1 without those
out float bend; // the greatest curvature there, below 0 where it isn't known
out vec3 wn; out vec3 wp; flat out uvec2 vid; flat out vec4 color; flat out vec4 flags;
void main(){
  uint b = id.x + whose; vec4 q = vec4(p, 1.0);
  bool own = id.x != 0xffffffffu; // else it is of no body, as a weld
  color = own ? faceColor(b, id.y) : vec4(1.0); flags = own ? bodyFlags(b) : vec4(0.0); vid = uvec2(b, id.y); bend = k;
  wn = vec3(dot(r0.xyz, n), dot(r1.xyz, n), dot(r2.xyz, n)); wp = vec3(dot(r0, q), dot(r1, q), dot(r2, q));
  bool glass = color.a < 0.996, off = own && flags.a < 0.5, wrong = pass == 2 ? !off : (glass != (pass == 1 || pass == 4) || (pass > 2 && off));
  gl_Position = (color.a <= 0.0 || wrong) ? vec4(2.0,2.0,2.0,1.0) : vp * vec4(wp,1.0);
}`;
const PRE_FS = HEAD + CUT + `
in vec3 wn; in vec3 wp; flat in uvec2 vid; flat in vec4 color; flat in vec4 flags;
layout(location=0) out vec4 normal; layout(location=1) out uvec2 id;
void main(){
  if (gone(wp)) discard;
  // The inside of a closed body, seen first past the section, says that the section cuts it there.
  bool inside = cuts > 0 && !gl_FrontFacing && flags.g < 0.5;
  normal = vec4(normalize(wn)*0.5+0.5, inside ? 0.7 : 1.0); id = vid + 1u;
}`;
// The cut faces: where the inside of a body is seen, the point of the section before it. The colour
// and the stripes follow `cap_color` of viewport.wgsl.
const CAP_FS = HEAD + BODY + `
uniform sampler2D normal; uniform usampler2D ids; uniform sampler2D depth; uniform vec4 plane[6]; uniform int cuts; uniform bool stripes; uniform vec4 ink; uniform float dot_; out vec4 o;
// Where the line of sight comes to what every plane keeps; -2 when nothing hides its beginning.
float zAt(vec2 c){
  vec2 q = c / vec2(textureSize(depth, 0)) * 2.0 - 1.0; float z = -2.0;
  for (int k = 0; k < cuts; k++) {
    vec4 p = plane[k]; float a = p.x * q.x + p.y * q.y + p.w;
    if (a - p.z > 0.0 && p.z < 0.0) z = max(z, -a / p.z);
  }
  return z;
}
uint capAt(ivec2 c){
  if (any(lessThan(c, ivec2(0))) || any(greaterThanEqual(c, textureSize(depth, 0)))) return 0u;
  float a = texelFetch(normal, c, 0).a; if (a < 0.5 || a > 0.85) return 0u;
  if (zAt(vec2(c) + 0.5) < -1.0) return 0u; // seen from the side that is kept
  return texelFetch(ids, c, 0).r;
}
void main(){
  ivec2 c = ivec2(gl_FragCoord.xy); uint b = capAt(c); if (b == 0u) discard;
  float z = zAt(gl_FragCoord.xy); if (z < -1.0 || z > 1.0) discard;
  gl_FragDepth = z * 0.5 + 0.5;
  uint hatch = (b - 1u) % 6u;
  vec3 tint = hatch < 2u ? vec3(0.86, 0.55, 0.30) : hatch < 4u ? vec3(0.80, 0.68, 0.32) : vec3(0.78, 0.42, 0.40);
  vec2 s = vec2(1.0, (hatch & 1u) == 1u ? -1.0 : 1.0) / (12.0 * dot_);
  vec3 base = mix(bodyFlags(b - 1u).r > 0.5 ? vec3(0.431, 0.667, 0.922) : bodyColor(b - 1u).rgb, tint, 0.35);
  if (stripes && fract(dot(gl_FragCoord.xy, s)) < 0.16) base *= 0.72;
  int w = int(max(1.0, floor(dot_ + 0.5)));
  if (ink.a > 0.5 && (capAt(c + ivec2(w,0)) != b || capAt(c - ivec2(w,0)) != b || capAt(c + ivec2(0,w)) != b || capAt(c - ivec2(0,w)) != b)) base = ink.rgb;
  o = vec4(base, 1.0);
}`;
const FACE_FS = HEAD + CUT + `
in vec3 wn; in vec3 wp; flat in uvec2 vid; flat in vec4 color; flat in vec4 flags;
uniform vec3 back; uniform sampler2D ao; uniform bool hasAo; uniform bool glass; uniform bool outlines;
uniform uvec2 hover; uniform uvec2 picked; uniform vec3 pickedColor; uniform vec3 bodyPicked;
// What the surfaces are looked at for, as in viewport.wgsl: 1 draft, 2 zebra, 3 environment, 4 curvature, 5 access, 6 overhang.
in float bend; uniform int look; uniform vec3 pull; uniform float limit; uniform sampler2D heights; uniform vec4 acrossU; uniform vec4 acrossV; uniform vec3 seen;
out vec4 o;
// Leans outwards by more than the limit, and doesn't lie on the plate; seen.z: the plate below the origin.
bool hangs(){
  vec3 out_ = normalize(wn); float a = radians(limit);
  return -dot(out_, pull) * cos(a) - length(cross(out_, pull)) * sin(a) > 2e-6 && dot(wp, pull) - seen.z > max(1e-3, 2e-6 * length(wp));
}
vec3 shades(vec3 v, vec3 n, float k){
  float lit = 0.55 + 0.45 * max(dot(n, v), 0.0);
  if (look == 1) {
    float a = degrees(asin(clamp(dot(normalize(wn), pull), -1.0, 1.0)));
    return (a >= limit ? vec3(0.20, 0.75, 0.30) : a <= -limit ? vec3(0.85, 0.22, 0.20) : vec3(0.95, 0.80, 0.15)) * lit;
  }
  vec3 r = reflect(-v, n);
  if (look == 2) {
    vec3 side = cross(v, pull); if (length(side) < 1e-3) side = vec3(1.0, 0.0, 0.0);
    float x = dot(r, normalize(side));
    return vec3(fract(x * limit * 0.5) < 0.5 || abs(x) < 1e-4 ? 0.95 : 0.08);
  }
  if (look == 3) {
    vec3 c = mix(vec3(0.32, 0.34, 0.38), vec3(0.80, 0.86, 0.95), smoothstep(-0.05, 0.6, r.z)) + 0.6 * exp(-abs(r.z) * 40.0);
    float side = atan(r.y, r.x);
    c += 0.9 * smoothstep(0.92, 0.98, cos(side * 2.0)) * smoothstep(0.1, 0.3, r.z) * (1.0 - smoothstep(0.6, 0.8, r.z));
    if (r.z < -0.02) c = mix(vec3(0.55, 0.56, 0.60), vec3(0.20, 0.20, 0.22), clamp(-r.z * 1.6, 0.0, 1.0)) + 0.35 * smoothstep(0.95, 0.99, cos(side * 3.0));
    return min(c, vec3(1.0));
  }
  if (look == 4) {
    float t = clamp((bend >= 0.0 ? bend : k) * limit, 0.0, 1.0);
    vec3 mid = vec3(0.53, 0.51, 0.425);
    return (t < 0.5 ? mix(vec3(0.08, 0.12, 0.45), mid, t * 2.0) : mix(mid, vec3(0.98, 0.90, 0.40), t * 2.0 - 1.0)) * lit;
  }
  if (look == 6) return vec3(0.85, 0.22, 0.20) * lit;
  float cn = dot(normalize(wn), pull), top = -1e30; // seen: pixels to a mm, pixels to a side, the origin's own height
  ivec2 at = ivec2(floor(vec2(dot(wp, acrossU.xyz) + acrossU.w, dot(wp, acrossV.xyz) + acrossV.w) * seen.x));
  if (at.x >= 0 && at.y >= 0 && at.x < int(seen.y) && at.y < int(seen.y)) top = texelFetch(heights, at, 0).r;
  float slack = 1.5 / seen.x * (1.0 + sqrt(max(1.0 - cn * cn, 0.0)) / max(cn, 0.05));
  return (cn > 0.02 && dot(wp, pull) + seen.z >= top - slack ? vec3(0.20, 0.75, 0.30) : vec3(0.85, 0.22, 0.20)) * lit;
}
void main(){
  vec3 v = normalize(back), n = normalize(wn);
  float ndv = dot(n, v), fw = fwidth(ndv);
  float turns = length(vec2(length(dFdx(n)), length(dFdy(n)))) / max(length(vec2(length(dFdx(wp)), length(dFdy(wp)))), 1e-12);
  if (gone(wp)) discard;
  if (ndv < 0.0) n = -n;
  float visibility = hasAo && !glass ? texelFetch(ao, ivec2(gl_FragCoord.xy), 0).r : 1.0;
  vec3 base = color.rgb;
  if (flags.r > 0.5) base = bodyPicked;
  if (vid == picked) base = pickedColor;
  if (vid == hover) base = min(base + 0.157, vec3(1.0));
  else if (vid.x == hover.x) base = min(base + 0.05, vec3(1.0));
  vec3 key = normalize(v * 0.8 + vec3(-0.3, 0.2, 0.6));
  float diff = max(dot(n, key), 0.0), fill = max(dot(n, v), 0.0);
  float spec = pow(max(dot(n, normalize(key + v)), 0.0), 40.0) * 0.25;
  float k = 0.42 + 0.38 * diff + 0.25 * fill - (0.42 + 0.25 * fill) * (1.0 - visibility);
  vec3 c = min(base * k + spec, vec3(1.0));
  if (look > 0 && (look != 6 || hangs())) c = vid == picked ? mix(shades(v, n, turns), pickedColor, 0.5) : shades(v, n, turns);
  if (outlines && fw > 1e-6) c = mix(c, vec3(0.07, 0.08, 0.10), 1.0 - smoothstep(fw * 0.8, fw * 2.0, abs(ndv)));
  o = vec4(c, glass ? color.a : 1.0);
}`;
const TINT_FS = HEAD + CUT + `
in vec3 wn; in vec3 wp; uniform vec3 back; uniform vec3 ink; out vec4 o;
void main(){ if (gone(wp)) discard; o = vec4(ink * (0.55 + 0.45 * abs(dot(normalize(wn), normalize(back)))), 1.0); }`;
const EDGE_VS = HEAD + BODY + `
layout(location=0) in vec3 a; layout(location=1) in vec3 b; layout(location=2) in uint id;
uniform mat4 vp; uniform vec2 px; uniform float width; uniform float lift; uniform vec4 turn[3]; uniform uint whose;
vec4 at(vec3 p){ vec4 q = vec4(p, 1.0); return vp * vec4(dot(turn[0], q), dot(turn[1], q), dot(turn[2], q), 1.0); }
out float across; out vec3 wp; flat out vec4 color;
vec3 inWorld(vec3 p){ vec4 q = vec4(p, 1.0); return vec3(dot(turn[0], q), dot(turn[1], q), dot(turn[2], q)); }
void main(){
  color = id == 0xffffffffu ? vec4(1.0) : bodyColor(id + whose); // that one is of no body
  if (id != 0xffffffffu && bodyFlags(id + whose).b > 0.5) color.a = 0.0;
  vec4 A = at(a), B = at(b);
  if (color.a <= 0.0 || A.w <= 0.0 || B.w <= 0.0) { gl_Position = vec4(2.0,2.0,2.0,1.0); across = 0.0; wp = vec3(0.0); return; }
  vec2 d = (B.xy / B.w - A.xy / A.w) / px;
  float l = length(d); d = l > 1e-6 ? d / l : vec2(1.0, 0.0);
  float end = (gl_VertexID & 1) == 0 ? 0.0 : 1.0, side = gl_VertexID < 2 ? -1.0 : 1.0;
  float h = width * 0.5 + 0.75;
  vec4 P = end < 0.5 ? A : B;
  P.xy += (vec2(-d.y, d.x) * side * h + d * (end * 2.0 - 1.0) * width * 0.35) * px * P.w;
  P.z -= lift * P.w;
  across = side * h; wp = inWorld(end < 0.5 ? a : b); gl_Position = P;
}`;
const EDGE_FS = HEAD + CUT + `
in float across; in vec3 wp; flat in vec4 color; uniform vec4 ink; uniform float width; out vec4 o;
void main(){ if (gone(wp)) discard; float a = clamp(width * 0.5 + 0.5 - abs(across), 0.0, 1.0); o = vec4(ink.rgb, ink.a * a * (color.a < 0.996 ? 0.5 : 1.0)); }`;
const FULL_VS = HEAD + `out vec2 uv; void main(){ vec2 p = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2)); uv = p; gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0); }`;
const AO_FS = HEAD + `
in vec2 uv; uniform sampler2D depth; uniform sampler2D normal; uniform mat4 vp; uniform mat4 inv; uniform vec3 back;
uniform float radius; uniform int count; out vec4 o;
float turnOf(vec2 pos){
  uint x = uint(pos.x) & 3u, y = uint(pos.y) & 3u;
  uint v = (((x ^ y) & 1u) << 3u) | ((y & 1u) << 2u) | (((x ^ y) >> 1u) << 1u) | (y >> 1u);
  return (float(v) + 0.5) / 16.0;
}
void main(){
  ivec2 c = ivec2(gl_FragCoord.xy); vec4 nn = texelFetch(normal, c, 0);
  if (nn.a < 0.85) { o = vec4(1.0); return; }
  float z = texelFetch(depth, c, 0).r;
  vec2 size = vec2(textureSize(depth, 0));
  vec4 h = inv * vec4(gl_FragCoord.xy / size * 2.0 - 1.0, z * 2.0 - 1.0, 1.0);
  vec3 wp = h.xyz / h.w, n = normalize(nn.xyz * 2.0 - 1.0);
  if (dot(n, back) < 0.0) n = -n;
  vec3 axis = abs(n.z) > 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, 1.0);
  vec3 tg = normalize(cross(axis, n)), bt = cross(n, tg);
  float turn = turnOf(gl_FragCoord.xy) * 6.28318531;
  vec3 t = tg * cos(turn) + bt * sin(turn), b = cross(n, t);
  float blocked = 0.0;
  for (int j = 0; j < count; j++) {
    float f = (float(j) + 0.5) / float(count), angle = float(j) * 2.39996323;
    vec3 dir = t * (cos(angle) * sqrt(f)) + b * (sin(angle) * sqrt(f)) + n * sqrt(1.0 - f);
    float reach = radius * (0.2 + 0.8 * fract(float(j) * 0.61803399 + 0.5));
    vec3 s = wp + n * (radius * 0.025) + dir * reach;
    vec4 q = vp * vec4(s, 1.0), near = vp * vec4(s + back * radius, 1.0);
    if (q.w <= 0.0 || near.w <= 0.0) continue;
    vec3 ndc = q.xyz / q.w * 0.5 + 0.5;
    if (any(lessThan(ndc, vec3(0.0))) || any(greaterThanEqual(ndc, vec3(1.0)))) continue;
    float d = texelFetch(depth, ivec2(ndc.xy * size), 0).r;
    float zn = near.z / near.w * 0.5 + 0.5;
    float delta = (ndc.z - d) / max(ndc.z - zn, 1e-7);
    if (d < 1.0 && delta > 0.005 && delta < 1.0) blocked += smoothstep(0.005, 0.15, delta) * (1.0 - smoothstep(0.5, 1.0, delta));
  }
  o = vec4(1.0 - 0.85 * blocked / float(count));
}`;
const AO_BLUR_FS = HEAD + `
in vec2 uv; uniform sampler2D depth; uniform sampler2D raw; out vec4 o;
float at(ivec2 p){ return texelFetch(depth, clamp(p, ivec2(0), textureSize(depth, 0) - 1), 0).r; }
void main(){
  ivec2 c = ivec2(gl_FragCoord.xy); float d = at(c);
  if (d >= 1.0) { o = vec4(1.0); return; }
  float l = d - at(c + ivec2(-1,0)), r = at(c + ivec2(1,0)) - d, a = d - at(c + ivec2(0,-1)), b = at(c + ivec2(0,1)) - d;
  float dx = abs(l) < abs(r) ? l : r, dy = abs(a) < abs(b) ? a : b;
  float tol = 1.5 * (abs(dx) + abs(dy)) + 1e-6, sum = 0.0, w = 0.0;
  for (int y = -2; y < 2; y++) for (int x = -2; x < 2; x++) {
    ivec2 p = c + ivec2(x, y); float s = at(p);
    if (s < 1.0 && abs(s - (d + dx * float(x) + dy * float(y))) <= tol) { sum += texelFetch(raw, clamp(p, ivec2(0), textureSize(raw, 0) - 1), 0).r; w += 1.0; }
  }
  o = vec4(sum / max(w, 1.0));
}`;
const MASK_VS = HEAD + BODY + `
layout(location=0) in vec3 p; layout(location=2) in uvec2 id; uniform vec4 frame; out float a;
layout(location=3) in vec4 r0; layout(location=4) in vec4 r1; layout(location=5) in vec4 r2; layout(location=6) in uint whose; out vec3 wp;
void main(){ vec4 q = vec4(p, 1.0); wp = vec3(dot(r0, q), dot(r1, q), dot(r2, q)); a = bodyColor(id.x + whose).a; gl_Position = a <= 0.0 ? vec4(2.0,2.0,2.0,1.0) : vec4((vec2(dot(r0, q), dot(r1, q)) - frame.xy) * frame.zw * 2.0 - 1.0, 0.0, 1.0); }`;
const MASK_FS = HEAD + CUT + `in float a; in vec3 wp; out vec4 o; void main(){ if (gone(wp)) discard; o = vec4(a); }`;
const BLUR_FS = HEAD + `
in vec2 uv; uniform sampler2D src; uniform vec2 dir; out vec4 o;
const float off[8] = float[8](1.48500450,3.46505705,5.44522076,7.42555748,9.40612690,11.38698582,13.36818758,15.34978145);
const float wgt[8] = float[8](0.15200668,0.12470146,0.08731414,0.05217913,0.02661346,0.01158481,0.00430376,0.00136448);
void main(){ float a = 0.07986417 * texture(src, uv).r;
  for (int k = 0; k < 8; k++) a += wgt[k] * (texture(src, uv + dir * off[k]).r + texture(src, uv - dir * off[k]).r);
  o = vec4(a); }`;
const QUAD_VS = HEAD + `
uniform mat4 vp; uniform vec4 rect; uniform float z; out vec2 uv; out vec2 at;
void main(){ vec2 c = vec2(float(gl_VertexID & 1), float(gl_VertexID >> 1)); uv = c; at = rect.xy + c * rect.zw; gl_Position = vp * vec4(at, z, 1.0); }`;
const SHADOW_FS = HEAD + `in vec2 uv; uniform sampler2D src; uniform float dark; out vec4 o; void main(){ o = vec4(0.0,0.0,0.0, texture(src, uv).r * dark); }`;
/** Scanned points, and the lines and triangles between them. `at` is the place seen from `back`, to shade the triangles by. */
const CLOUD_VS = `#version 300 es
layout(location = 0) in vec3 p; layout(location = 1) in vec3 color; uniform mat4 vp; uniform vec3 shift; uniform float size; out vec3 ink; out vec3 at;
void main() { at = p + shift; ink = color; gl_Position = vp * vec4(at, 1.0); gl_PointSize = size; }`;
const CLOUD_FS = `#version 300 es
precision highp float; in vec3 ink; in vec3 at; uniform vec3 back; uniform int faces; out vec4 o;
void main() { float k = 1.0; if (faces == 1) { vec3 n = cross(dFdx(at), dFdy(at)); k = 0.55 + 0.45 * abs(dot(n / max(length(n), 1e-20), back)); } o = vec4(ink * k, 1.0); }`;
/** A picture on a plane: its corners as bottom left, bottom right, top left, top right, and the way its file has it turned (EXIF, 1 to 8). */
const PICTURE_VS = HEAD + `
uniform mat4 vp; uniform vec3 c[4]; uniform float lift; uniform int turned; out vec2 uv;
void main(){
  vec2 q = vec2(float(gl_VertexID & 1), 1.0 - float(gl_VertexID >> 1));
  if (turned == 2) uv = vec2(1.0 - q.x, q.y); else if (turned == 3) uv = 1.0 - q; else if (turned == 4) uv = vec2(q.x, 1.0 - q.y);
  else if (turned == 5) uv = q.yx; else if (turned == 6) uv = vec2(q.y, 1.0 - q.x); else if (turned == 7) uv = 1.0 - q.yx; else if (turned == 8) uv = vec2(1.0 - q.y, q.x); else uv = q;
  gl_Position = vp * vec4(c[gl_VertexID], 1.0); gl_Position.z -= lift * gl_Position.w;
}`;
const PICTURE_FS = HEAD + `in vec2 uv; uniform sampler2D src; uniform float opacity; out vec4 o; void main(){ vec4 t = texture(src, uv); o = vec4(t.rgb, t.a * opacity); }`;
const GRID_FS = HEAD + `
in vec2 at; uniform vec2 origin; uniform vec2 step_; uniform vec3 minor; uniform vec3 major; uniform float fade; uniform vec2 mid; uniform float reach;
uniform vec3 axisX; uniform vec3 axisY; out vec4 o;
float line(vec2 p, float s){ vec2 g = p / s, w = max(fwidth(g), vec2(1e-9)); vec2 d = clamp(1.0 - abs(fract(g - 0.5) - 0.5) / w, 0.0, 1.0) * (1.0 - smoothstep(vec2(0.12), vec2(0.45), w)); return max(d.x, d.y); }
void main(){
  vec2 p = at + origin; float edge = 1.0 - smoothstep(0.55, 1.0, length(at - mid) / reach);
  float a = line(p, step_.x) * fade, b = line(p, step_.y);
  vec3 c = mix(minor, major, b); float k = max(a, b);
  vec2 w = fwidth(p);
  if (abs(p.y) < w.y) { c = axisX; k = 0.55; } else if (abs(p.x) < w.x) { c = axisY; k = 0.55; }
  o = vec4(c, k * edge);
}`;

export const THEMES = {
  dark: { top: [46, 52, 64], bottom: [46, 52, 64], minor: [59, 65, 76], major: [73, 79, 90], edge: [16, 16, 18], shadow: 150 },
  light: { top: [240, 243, 247], bottom: [203, 210, 221], minor: [196, 202, 212], major: [170, 178, 190], edge: [40, 44, 52], shadow: 80 },
};
const rgb = c => c.map(x => x / 255);
/** The box around two, either of which may be null. */
const around = (a, b) => (a && b ? { min: a.min.map((x, k) => Math.min(x, b.min[k])), max: a.max.map((x, k) => Math.max(x, b.max[k])) } : a || b);
const EDGE_WIDTH = 1.3, AO_STILL = 32, AO_MOVING = 8, SHADOW = 256;
// Milliseconds a picture waits for its turn, over the last ones, from which turning several views together is too slow.
const LATE = 120;
const NONE = 0xffffffff;
const STAY = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0];
/** From how many places on the copies of a body are drawn from one mesh on the graphics card. */
const MANY = 8;

/** A point, or with w = 0 a direction, of a mesh where its body is. */
export function placed(m, p, w = 1) {
  const t = m.turn;
  return t ? [0, 4, 8].map(r => t[r] * p[0] + t[r + 1] * p[1] + t[r + 2] * p[2] + t[r + 3] * w) : p;
}
/** The same body in another place: the arrays are shared. */
export function another(m, turn) {
  const c = { ...m, turn }, P = m.positions;
  if ([0, 5, 10].every(k => Math.abs(turn[k] - 1) < 1e-12)) {
    c.min = m.min.map((x, k) => x + turn[k * 4 + 3]); c.max = m.max.map((x, k) => x + turn[k * 4 + 3]);
    return c;
  }
  c.min = [Infinity, Infinity, Infinity]; c.max = [-Infinity, -Infinity, -Infinity];
  for (let k = 0; k < P.length; k += 3) for (let a = 0; a < 3; a++) {
    const x = turn[a * 4] * P[k] + turn[a * 4 + 1] * P[k + 1] + turn[a * 4 + 2] * P[k + 2] + turn[a * 4 + 3];
    if (x < c.min[a]) c.min[a] = x; if (x > c.max[a]) c.max[a] = x;
  }
  return c;
}

export class View {
  constructor(canvas) {
    this.canvas = canvas;
    const gl = (this.gl = canvas.getContext("webgl2", { antialias: true, alpha: false, powerPreference: "high-performance", preserveDrawingBuffer: false }));
    if (!gl) throw new Error("This browser has no WebGL 2, which the 3D view needs.");
    this.cam = new Camera();
    this.theme = "dark";
    this.style = { edges: true, faces: true, grid: true, shadow: true, ao: true };
    this.meshes = new Map(); // body index -> mesh
    this.looks = []; // body index -> {color, opacity, shown}
    this.origin = [0, 0, 0];
    this.box = null;
    this.hover = [NONE, NONE];
    this.picked = [NONE, NONE];
    this.cuts = []; // {normal, at, stripes}: what is past any of the planes is left out
    this.shading = null; // what the surfaces are looked at for, see setShading
    this.lines = []; this.tints = []; this.beads = []; this.wires = []; this.still = []; // see draw
    this.pictures = []; // see setPictures
    this.clouds = []; // see setClouds
    this.onCamera = () => {};
    this.programs = {};
    this.dirty = { scene: true, looks: true, shadow: true, frame: true };
    this.still = false;
    this.bodyTex = gl.createTexture();
    this.lastFaces = new WeakMap(); // the faces of a mesh -> their highest number
    this.empty = gl.createVertexArray();
    this.lost = false;
    canvas.addEventListener("webglcontextlost", e => { e.preventDefault(); this.lost = true; });
    canvas.addEventListener("webglcontextrestored", () => location.reload());
    this.#setup();
    new ResizeObserver(() => this.redraw()).observe(canvas);
  }

  #program(name, vs, fs) {
    const gl = this.gl, p = gl.createProgram();
    for (const [type, src] of [[gl.VERTEX_SHADER, vs], [gl.FRAGMENT_SHADER, fs]]) {
      const s = gl.createShader(type);
      gl.shaderSource(s, src);
      gl.compileShader(s);
      if (!gl.getShaderParameter(s, gl.COMPILE_STATUS) && !gl.isContextLost()) throw new Error(`${name}: ${gl.getShaderInfoLog(s)}`);
      gl.attachShader(p, s);
    }
    gl.linkProgram(p);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS) && !gl.isContextLost()) throw new Error(`${name}: ${gl.getProgramInfoLog(p)}`);
    const at = {};
    for (let i = 0; i < gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS); i++) {
      const u = gl.getActiveUniform(p, i);
      at[u.name] = gl.getUniformLocation(p, u.name);
    }
    this.programs[name] = { p, at };
  }

  #setup() {
    this.#program("pre", FACE_VS, PRE_FS);
    this.#program("face", FACE_VS, FACE_FS);
    this.#program("tint", FACE_VS, TINT_FS);
    this.#program("edge", EDGE_VS, EDGE_FS);
    this.#program("cap", FULL_VS, CAP_FS);
    this.#program("ao", FULL_VS, AO_FS);
    this.#program("aoBlur", FULL_VS, AO_BLUR_FS);
    this.#program("mask", MASK_VS, MASK_FS);
    this.#program("blur", FULL_VS, BLUR_FS);
    this.#program("shadow", QUAD_VS, SHADOW_FS);
    this.#program("grid", QUAD_VS, GRID_FS);
    this.#program("picture", PICTURE_VS, PICTURE_FS);
    this.#program("cloud", CLOUD_VS, CLOUD_FS);
    const gl = this.gl;
    this.shadowTex = [0, 1].map(() => this.#texture(gl.R8, SHADOW, SHADOW, gl.LINEAR));
    this.shadowFb = this.shadowTex.map(t => this.#framebuffer([t]));
  }

  #texture(format, w, h, filter) {
    const gl = this.gl, t = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, t);
    gl.texStorage2D(gl.TEXTURE_2D, 1, format, w, h);
    for (const k of [gl.TEXTURE_MIN_FILTER, gl.TEXTURE_MAG_FILTER]) gl.texParameteri(gl.TEXTURE_2D, k, filter);
    for (const k of [gl.TEXTURE_WRAP_S, gl.TEXTURE_WRAP_T]) gl.texParameteri(gl.TEXTURE_2D, k, gl.CLAMP_TO_EDGE);
    return t;
  }
  #framebuffer(colors, depth) {
    const gl = this.gl, f = gl.createFramebuffer();
    gl.bindFramebuffer(gl.FRAMEBUFFER, f);
    colors.forEach((t, i) => gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0 + i, gl.TEXTURE_2D, t, 0));
    if (depth) gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.TEXTURE_2D, depth, 0);
    gl.drawBuffers(colors.map((_, i) => gl.COLOR_ATTACHMENT0 + i));
    return f;
  }
  #targets(w, h) {
    if (this.size && this.size[0] === w && this.size[1] === h) return;
    const gl = this.gl;
    if (this.maps) {
      for (const t of Object.values(this.maps.tex)) gl.deleteTexture(t);
      for (const f of Object.values(this.maps.fb)) gl.deleteFramebuffer(f);
    }
    const n = gl.NEAREST;
    const tex = {
      normal: this.#texture(gl.RGBA8, w, h, n), id: this.#texture(gl.RG32UI, w, h, n),
      depth: this.#texture(gl.DEPTH_COMPONENT24, w, h, n), raw: this.#texture(gl.R8, w, h, n), ao: this.#texture(gl.R8, w, h, n),
    };
    this.maps = { tex, fb: { pre: this.#framebuffer([tex.normal, tex.id], tex.depth), raw: this.#framebuffer([tex.raw]), ao: this.#framebuffer([tex.ao]) } };
    this.size = [w, h];
  }

  /** Replace the scene: `meshes` maps a body's index to its mesh, `looks` gives colour and visibility. */
  setScene(meshes, looks) {
    this.meshes = meshes;
    this.looks = looks;
    this.base = null;
    this.#changed();
  }
  /** Show other bodies for a while, as a tool would make them; picking stays on the scene's own. */
  setTrial(meshes, looks) {
    this.base ||= { meshes: this.meshes, looks: this.looks };
    if (meshes) { this.meshes = meshes; this.looks = looks; this.hover = this.picked = [NONE, NONE]; } else { this.meshes = this.base.meshes; this.looks = this.base.looks; this.base = null; }
    this.#changed();
  }
  #changed() {
    if (this.shading) this.shading.plate = null;
    this.dirty.scene = this.dirty.looks = this.dirty.shadow = true;
    if (this.marks?.length) this.mark(this.marks);
    if (this.drawn || this.beads.length || this.still.length || this.wires.length) this.draw(this.drawn || {});
    this.redraw();
  }
  setLooks(looks) {
    if (this.base) { this.base.looks = looks; return; }
    this.looks = looks;
    if (this.shading) this.shading.plate = null;
    this.dirty.looks = this.dirty.shadow = true;
    this.redraw();
  }

  /** How far down what is shown goes along `dir`. */
  lowest(dir) {
    let low = Infinity;
    for (const [i, m] of this.meshes) {
      if (!this.looks[i]?.shown) continue;
      const P = m.positions, t = m.turn, d = t ? [0, 1, 2].map(k => t[k] * dir[0] + t[k + 4] * dir[1] + t[k + 8] * dir[2]) : dir, off = t ? t[3] * dir[0] + t[7] * dir[1] + t[11] * dir[2] : 0;
      for (let k = 0; k < P.length; k += 3) { const h = P[k] * d[0] + P[k + 1] * d[1] + P[k + 2] * d[2] + off; if (h < low) low = h; }
    }
    return low;
  }
  /** All there is to see: the bodies shown with the point clouds; the pictures where there is neither. */
  extent() { return around(this.bounds(), this.clouded) || this.pictured; }
  /** The box round what is shown (all bodies when nothing is), or round the bodies given. */
  bounds(only) {
    const box = { min: [Infinity, Infinity, Infinity], max: [-Infinity, -Infinity, -Infinity] };
    for (const [i, m] of this.meshes) {
      if (only ? !only.has(i) : !this.looks[i]?.shown) continue;
      for (let k = 0; k < 3; k++) {
        box.min[k] = Math.min(box.min[k], m.min[k]);
        box.max[k] = Math.max(box.max[k], m.max[k]);
      }
    }
    return box.min[0] <= box.max[0] ? box : null;
  }

  #upload() {
    const gl = this.gl;
    let nv = 0, ni = 0, ne = 0;
    // Bodies in many places apart from the rest, which goes into one buffer.
    const shapes = new Map(), single = [];
    for (const [i, m] of this.meshes) { const l = shapes.get(m.positions); if (l) l.push([i, m]); else shapes.set(m.positions, [[i, m]]); }
    for (const [k, l] of shapes) if (l.length < MANY) { single.push(...l); shapes.delete(k); }
    single.sort((a, b) => a[0] - b[0]);
    for (const [, m] of single) { nv += m.positions.length / 3; ni += m.triangles.length; ne += m.edges.length / 6; }
    const all = this.bounds(new Set(this.meshes.keys()));
    this.origin = all ? V.mul(V.add(all.min, all.max), 0.5) : [0, 0, 0];
    const buf = new ArrayBuffer(nv * 28), f = new Float32Array(buf), s = new Int16Array(buf), u = new Uint32Array(buf);
    const idx = new Uint32Array(ni), eb = new ArrayBuffer(ne * 28), ef = new Float32Array(eb), eu = new Uint32Array(eb);
    const [ox, oy, oz] = this.origin;
    let v = 0, t = 0, e = 0;
    for (const [i, m] of single) {
      const { faces: F, triangles: T } = m, first = v;
      const [P, N, E] = m.turn ? [this.#moved(m, m.positions), this.#moved(m, m.normals, 0), this.#moved(m, m.edges)] : [m.positions, m.normals, m.edges];
      for (let k = 0, q = 0; k < P.length; k += 3, q++, v++) {
        const a = v * 7;
        f[a] = P[k] - ox; f[a + 1] = P[k + 1] - oy; f[a + 2] = P[k + 2] - oz;
        s[a * 2 + 6] = N[k] * 32767; s[a * 2 + 7] = N[k + 1] * 32767; s[a * 2 + 8] = N[k + 2] * 32767;
        u[a + 5] = i; u[a + 6] = F[q];
      }
      for (let k = 0; k < T.length; k++) idx[t++] = first + T[k];
      for (let k = 0; k < E.length; k += 6, e += 7) {
        ef[e] = E[k] - ox; ef[e + 1] = E[k + 1] - oy; ef[e + 2] = E[k + 2] - oz;
        ef[e + 3] = E[k + 3] - ox; ef[e + 4] = E[k + 4] - oy; ef[e + 5] = E[k + 5] - oz;
        eu[e + 6] = i;
      }
    }
    if (this.buffers) {
      for (const b of this.buffers.list) gl.deleteBuffer(b);
      for (const p of this.buffers.parts) if (p.bend) gl.deleteBuffer(p.bend);
      for (const v of this.buffers.arrays) gl.deleteVertexArray(v);
    }
    const make = (target, data) => { const b = gl.createBuffer(); gl.bindBuffer(target, b); gl.bufferData(target, data, gl.STATIC_DRAW); return b; };
    const list = [], arrays = [];
    const faceBuffer = (buf, idx) => {
      const faces = gl.createVertexArray();
      gl.bindVertexArray(faces);
      list.push(make(gl.ARRAY_BUFFER, buf));
      gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 3, gl.FLOAT, false, 28, 0);
      gl.enableVertexAttribArray(1); gl.vertexAttribPointer(1, 3, gl.SHORT, true, 28, 12);
      gl.enableVertexAttribArray(2); gl.vertexAttribIPointer(2, 2, gl.UNSIGNED_INT, 28, 20);
      list.push(make(gl.ELEMENT_ARRAY_BUFFER, idx));
      arrays.push(faces);
      return faces;
    };
    const lineBuffer = data => { const [lines, b] = this.#lineBuffer(data); list.push(b); arrays.push(lines); return lines; };
    // Where nothing else is said, a body is where its mesh is.
    for (let r = 0; r < 3; r++) gl.vertexAttrib4f(3 + r, ...STAY.slice(r * 4, r * 4 + 4));
    gl.vertexAttribI4ui(6, 0, 0, 0, 0);
    const many = [], parts = [{ faces: faceBuffer(buf, idx), lines: lineBuffer(eb), ni, ne, places: null, of: single }];
    this.counts = { triangles: ni / 3, vertices: nv, segments: ne };
    for (const l of shapes.values()) {
      const m = l[0][1], c = V.mul(V.add(m.min, m.max), 0.5), base = m.turn ? null : c;
      // Round its own middle, so that single precision is enough for the mesh.
      const mid = base || (() => { const lo = [Infinity, Infinity, Infinity], hi = [-Infinity, -Infinity, -Infinity]; m.positions.forEach((x, k) => { lo[k % 3] = Math.min(lo[k % 3], x); hi[k % 3] = Math.max(hi[k % 3], x); }); return V.mul(V.add(lo, hi), 0.5); })();
      const places = l.map(([i, m]) => {
        const t = [...(m.turn || STAY)], at = placed(m, mid);
        for (let k = 0; k < 3; k++) t[k * 4 + 3] = at[k] - this.origin[k];
        return { body: i, turn: new Float32Array(t) };
      });
      const level = m => {
        const n = m.positions.length / 3, vb = new ArrayBuffer(n * 28), vf = new Float32Array(vb), vs = new Int16Array(vb), vu = new Uint32Array(vb);
        for (let q = 0; q < n; q++) {
          for (let k = 0; k < 3; k++) { vf[q * 7 + k] = m.positions[q * 3 + k] - mid[k]; vs[q * 14 + 6 + k] = m.normals[q * 3 + k] * 32767; }
          vu[q * 7 + 6] = m.faces[q];
        }
        const ne = m.edges.length / 6, lf = new Float32Array(ne * 7);
        for (let q = 0; q < ne; q++) for (let k = 0; k < 6; k++) lf[q * 7 + k] = m.edges[q * 6 + k] - mid[k % 3];
        const faces = faceBuffer(vb, m.triangles), where = gl.createBuffer();
        list.push(where);
        gl.bindBuffer(gl.ARRAY_BUFFER, where);
        gl.bufferData(gl.ARRAY_BUFFER, places.length * 52, gl.DYNAMIC_DRAW);
        for (let r = 0; r < 3; r++) { gl.enableVertexAttribArray(3 + r); gl.vertexAttribPointer(3 + r, 4, gl.FLOAT, false, 52, r * 16); gl.vertexAttribDivisor(3 + r, 1); }
        gl.enableVertexAttribArray(6); gl.vertexAttribIPointer(6, 1, gl.UNSIGNED_INT, 52, 48); gl.vertexAttribDivisor(6, 1);
        gl.bindVertexArray(null);
        return { faces, lines: lineBuffer(lf.buffer), ni: m.triangles.length, ne, where, places: [], of: [[l[0][0], m]] };
      };
      const size = m.positions.reduce((r, _, k, P) => (k % 3 ? r : Math.max(r, Math.hypot(P[k] - mid[0], P[k + 1] - mid[1], P[k + 2] - mid[2]))), 0);
      const fine = level(m), rough = m.rough ? level(m.rough) : fine;
      parts.push(fine, ...(m.rough ? [rough] : []));
      many.push({ places, size, fine, rough });
      this.counts.triangles += (m.triangles.length / 3) * places.length;
      this.counts.vertices += (m.positions.length / 3) * places.length;
      this.counts.segments += (m.edges.length / 6) * places.length;
    }
    gl.bindVertexArray(null);
    this.buffers = { parts, many, list, arrays };
    gl.vertexAttrib1f(7, -1);
    this.dirty.scene = false;
    if (this.shading?.bends) this.#bend();
  }

  #moved(m, from, w = 1) {
    const t = m.turn, to = new Float32Array(from.length);
    for (let k = 0; k < from.length; k += 3) for (let a = 0; a < 3; a++) to[k + a] = t[a * 4] * from[k] + t[a * 4 + 1] * from[k + 1] + t[a * 4 + 2] * from[k + 2] + t[a * 4 + 3] * w;
    return to;
  }
  /** Sort the copies of each body: near ones get the full mesh, far ones the rough one, and those out of the picture none. Without a camera all are far. */
  #sort(vp, scale, aspect, h) {
    const gl = this.gl;
    const flat = vp && !vp[3] && !vp[7] && !vp[11]; // a parallel view
    for (const { places, size, fine, rough } of this.buffers.many) {
      fine.places = []; rough.places = [];
      for (const p of places) {
        if (!this.looks[p.body]?.shown) continue;
        if (!vp) { rough.places.push(p); continue; }
        const x = p.turn[3], y = p.turn[7], z = p.turn[11], w = vp[3] * x + vp[7] * y + vp[11] * z + vp[15];
        const reach = flat ? w : w + size;
        if (reach <= 0) continue;
        const r = size * scale * 1.5;
        if (Math.abs(vp[0] * x + vp[4] * y + vp[8] * z + vp[12]) > reach + r / aspect || Math.abs(vp[1] * x + vp[5] * y + vp[9] * z + vp[13]) > reach + r) continue;
        const px = flat || w > size ? (size * scale * h) / w : Infinity;
        if (px > 100) fine.places.push(p); else rough.places.push(p);
        p.px = px;
      }
      // However near they are, the graphics card has a limit: the nearest first.
      const most = Math.max(1, Math.floor(6e6 / fine.ni));
      if (rough !== fine && fine.places.length > most) { fine.places.sort((a, b) => b.px - a.px); rough.places.push(...fine.places.splice(most)); }
      for (const l of new Set([fine, rough])) {
        const f = new Float32Array(l.places.length * 13), u = new Uint32Array(f.buffer);
        l.places.forEach((p, k) => { f.set(p.turn, k * 13); u[k * 13 + 12] = p.body; });
        gl.bindBuffer(gl.ARRAY_BUFFER, l.where);
        gl.bufferSubData(gl.ARRAY_BUFFER, 0, f);
      }
    }
  }
  /** Every triangle there is, with the program in use. */
  #drawFaces() {
    const gl = this.gl;
    for (const p of this.buffers.parts) {
      if (!p.ni) continue;
      gl.bindVertexArray(p.faces);
      if (p.places) p.places.length && gl.drawElementsInstanced(gl.TRIANGLES, p.ni, gl.UNSIGNED_INT, 0, p.places.length);
      else gl.drawElements(gl.TRIANGLES, p.ni, gl.UNSIGNED_INT, 0);
    }
  }

  /** The highest number of a face of a body's mesh. */
  #lastFace(i) {
    const faces = this.meshes.get(i).faces;
    if (!this.lastFaces.has(faces)) this.lastFaces.set(faces, faces.reduce((a, b) => Math.max(a, b), 0));
    return this.lastFaces.get(faces);
  }
  #uploadLooks() {
    const gl = this.gl, begin = []; // of the colours of a body's faces
    let texels = Math.max(1, this.looks.length) * 4;
    this.looks.forEach((l, i) => { if (l.shown && l.faces?.length) { begin[i] = texels; texels += Math.max(this.meshes.has(i) ? this.#lastFace(i) : 0, ...l.faces.map(f => f[0])) + 1; } });
    const rows = Math.ceil(texels / 2048), d = new Uint8Array(2048 * rows * 4);
    this.looks.forEach((l, i) => {
      const a = i * 16;
      d[a] = l.color[0]; d[a + 1] = l.color[1]; d[a + 2] = l.color[2];
      d[a + 3] = l.shown ? Math.max(1, Math.round(l.opacity * 255)) : 0;
      d[a + 4] = l.picked ? 255 : 0; d[a + 5] = l.sheet ? 255 : 0; d[a + 6] = l.edgeless ? 255 : 0; d[a + 7] = l.off ? 0 : 255;
      if (begin[i] == null) return;
      d.set([begin[i] & 255, (begin[i] >> 8) & 255, begin[i] >> 16, 255], a + 8);
      for (const [f, color, opacity] of l.faces) d.set([...color, Math.max(1, Math.round(opacity * 255))], (begin[i] + f) * 4);
    });
    gl.bindTexture(gl.TEXTURE_2D, this.bodyTex);
    gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, 2048, rows, 0, gl.RGBA, gl.UNSIGNED_BYTE, d);
    for (const k of [gl.TEXTURE_MIN_FILTER, gl.TEXTURE_MAG_FILTER]) gl.texParameteri(gl.TEXTURE_2D, k, gl.NEAREST);
    this.offs = this.looks.some(l => l.shown && l.off);
    this.glass = this.looks.some(l => l.shown && (l.opacity < 0.996 || l.faces?.some(f => f[2] < 0.996)));
    this.box = this.bounds();
  }

  /** Leave out what is past a plane, `normal · p = at`, or past any of up to six, and show the cut; null: show all. */
  setCut(cut) {
    this.cuts = [cut || []].flat().slice(0, 6);
    this.dirty.shadow = true;
    this.redraw(true);
  }
  /** Whether the section leaves a point out. */
  #gone(p, by = 0) { return this.cuts.some(c => V.dot(c.normal, p) > c.at + by); }
  /** The planes for the shaders, a hair further out so that a face lying in one stays. */
  #planes() {
    const b = this.box, hair = b ? 1e-6 * V.len(V.sub(b.max, b.min)) : 0;
    return this.cuts.map(({ normal: n, at }) => [...n, at - V.dot(n, this.origin) + hair]);
  }
  #cut(at, planes = this.#planes()) {
    if (planes.length) this.gl.uniform4fv(at["cut[0]"], planes.flat());
    this.gl.uniform1i(at.cuts, planes.length);
  }

  /** Colour the surfaces by what they are looked at for; null: as they are. `kind` is
   *  "draft" (`pull`, `limit` in degrees), "zebra" (`limit` stripes along `pull`), "environment",
   *  "curvature" (`limit` the radius that is sharpest, `bends`: a body to a number for each vertex)
   *  "overhang" (built along `pull`, `limit` in degrees from upright, on a plate at the lowest point shown) or "access" (`pull`, and `map` as the engine's height_map gives it). */
  setShading(to) {
    this.shading = to;
    if (to?.map) {
      const gl = this.gl, m = to.map, n = m[12];
      if (this.heights) gl.deleteTexture(this.heights);
      this.heights = this.#texture(gl.R32F, n, n, gl.NEAREST);
      gl.pixelStorei(gl.UNPACK_ALIGNMENT, 4);
      gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, n, n, gl.RED, gl.FLOAT, m.subarray(13, 13 + n * n));
    }
    if (to?.bends) this.#bend();
    this.redraw();
  }
  /** Give the vertices on the card the curvatures there. */
  #bend() {
    const gl = this.gl;
    if (this.dirty.scene) { this.#upload(); this.dirty.scene = false; }
    for (const p of this.buffers.parts) {
      const out = new Float32Array(p.of.reduce((n, [, m]) => n + m.positions.length / 3, 0)).fill(-1);
      let at = 0;
      for (const [i, m] of p.of) { const n = m.positions.length / 3, k = this.shading.bends.get(i); if (k?.length === n) out.set(k, at); at += n; }
      gl.bindVertexArray(p.faces);
      if (p.bend) gl.deleteBuffer(p.bend);
      p.bend = gl.createBuffer();
      gl.bindBuffer(gl.ARRAY_BUFFER, p.bend);
      gl.bufferData(gl.ARRAY_BUFFER, out, gl.STATIC_DRAW);
      gl.enableVertexAttribArray(7); gl.vertexAttribPointer(7, 1, gl.FLOAT, false, 0, 0);
    }
    gl.bindVertexArray(null);
  }
  /** The numbers of what the surfaces are looked at for, for the program in use. */
  #shade(at) {
    const gl = this.gl, s = this.shading, o = this.origin;
    gl.uniform1i(at.look, s ? ["draft", "zebra", "environment", "curvature", "access", "overhang"].indexOf(s.kind) + 1 : 0);
    if (!s) return;
    gl.uniform3f(at.pull, ...(s.pull || [0, 0, 1]));
    gl.uniform1f(at.limit, s.limit || 0);
    if (s.kind === "overhang") gl.uniform3f(at.seen, 0, 0, (s.plate ??= this.lowest(s.pull)) - V.dot(s.pull, o));
    if (s.map) {
      const m = s.map, u = [...m.subarray(3, 6)], v = [...m.subarray(7, 10)];
      gl.uniform3f(at.pull, ...m.subarray(0, 3));
      gl.uniform4f(at.acrossU, ...u, m[6] + V.dot(u, o));
      gl.uniform4f(at.acrossV, ...v, m[10] + V.dot(v, o));
      gl.uniform3f(at.seen, m[11], m[12], V.dot([...m.subarray(0, 3)], o));
    }
  }

  /** Ask for a new picture; many calls in one frame draw once. */
  redraw(moving = false) {
    if (moving) {
      this.moving = true;
      clearTimeout(this.settle);
      this.settle = setTimeout(() => { this.moving = false; this.redraw(); }, 160);
    }
    if (this.queued) return;
    this.queuedAt = performance.now();
    this.queued = requestAnimationFrame(now => { this.queued = 0; this.waited = performance.now() - this.queuedAt; this.#frame(now); });
  }

  /** Draw now, not at the next frame. */
  now() { cancelAnimationFrame(this.queued); this.queued = 0; this.#frame(performance.now()); }
  /** How wide and high a picture may be. */
  most() { const gl = this.gl; return Math.min(gl.getParameter(gl.MAX_RENDERBUFFER_SIZE), ...gl.getParameter(gl.MAX_VIEWPORT_DIMS)); }
  /** The scene from the camera `cam` as RGBA pixels, rows from top to bottom; null when nothing can be drawn.
      `dpr`: how many pixels a line one wide takes; `clean`: without what is selected. */
  picture(width, height, cam, { dpr = 1, clean = false } = {}) {
    if (this.lost) return null;
    const { cam: was, anim, moving, hover, picked, marked } = this, gl = this.gl, up = new Uint8Array(width * height * 4), px = new Uint8Array(up.length), row = width * 4;
    this.setHover(null);
    Object.assign(this, { cam, anim: null, moving: false, exact: { width, height, dpr } }, clean && { picked: [NONE, NONE], marked: null });
    try {
      this.#frame(performance.now());
      if (gl.drawingBufferWidth !== width || gl.drawingBufferHeight !== height) return null;
      gl.bindFramebuffer(gl.FRAMEBUFFER, null);
      gl.readPixels(0, 0, width, height, gl.RGBA, gl.UNSIGNED_BYTE, up);
    } finally { Object.assign(this, { cam: was, anim, moving, exact: null, picked, marked }); this.setHover(hover); this.redraw(); }
    for (let y = 0; y < height; y++) px.set(up.subarray(y * row, (y + 1) * row), (height - 1 - y) * row);
    return px;
  }

  #use(name, tex = {}) {
    const gl = this.gl, { p, at } = this.programs[name];
    gl.useProgram(p);
    let i = 0;
    for (const [k, t] of Object.entries(tex)) {
      gl.activeTexture(gl.TEXTURE0 + i);
      gl.bindTexture(gl.TEXTURE_2D, t);
      gl.uniform1i(at[k], i++);
    }
    return at;
  }

  #shadowMap() {
    const gl = this.gl, b = this.box, size = V.sub(b.max, b.min), extent = Math.max(size[0], size[1], 1e-6) * 1.2;
    const c = V.sub(V.mul(V.add(b.min, b.max), 0.5), this.origin), lo = [c[0] - extent / 2, c[1] - extent / 2];
    this.shadowRect = [lo[0], lo[1], extent, extent];
    gl.viewport(0, 0, SHADOW, SHADOW);
    gl.disable(gl.DEPTH_TEST); gl.disable(gl.BLEND);
    gl.bindFramebuffer(gl.FRAMEBUFFER, this.shadowFb[0]);
    gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT);
    let at = this.#use("mask", { bodies: this.bodyTex });
    gl.uniform4f(at.frame, lo[0], lo[1], 1 / extent, 1 / extent);
    this.#cut(at);
    this.#sort();
    this.#drawFaces();
    gl.bindVertexArray(this.empty);
    for (const [from, to, dir] of [[0, 1, [1 / SHADOW, 0]], [1, 0, [0, 1 / SHADOW]]]) {
      gl.bindFramebuffer(gl.FRAMEBUFFER, this.shadowFb[to]);
      at = this.#use("blur", { src: this.shadowTex[from] });
      gl.uniform2f(at.dir, ...dir);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    }
  }

  #frame(now) {
    if (this.lost) return;
    if (this.anim && !this.exact) {
      const t = Math.min((now - this.anim.start) / this.anim.time, 1);
      this.cam = between(this.anim.from, this.anim.to, t);
      if (t >= 1) { this.cam = this.anim.to; this.anim = null; }
      this.redraw(true);
    }
    if (this.others?.length && !this.exact) this.#others();
    const gl = this.gl, css = this.exact || this.canvas.getBoundingClientRect(), dpr = this.exact ? this.exact.dpr : Math.min(devicePixelRatio || 1, this.coarse ? 1 : 2);
    const w = Math.max(1, Math.round(this.exact ? css.width : css.width * dpr)), h = Math.max(1, Math.round(this.exact ? css.height : css.height * dpr));
    if (this.canvas.width !== w || this.canvas.height !== h) { this.canvas.width = w; this.canvas.height = h; }
    this.#targets(w, h);
    if (this.dirty.scene) { this.#upload(); this.dirty.scene = false; }
    if (this.dirty.looks) { this.#uploadLooks(); this.dirty.looks = false; }
    const b = this.buffers, box = this.box, theme = THEMES[this.theme];
    if (this.dirty.shadow && box) { this.#shadowMap(); this.dirty.shadow = false; }

    const diag = box ? V.len(V.sub(box.max, box.min)) : 100;
    const [near, far] = this.cam.clipBounds(around(around(box, this.pictured), this.clouded)), aspect = w / h;
    const vp = matMul(this.cam.proj(aspect, near, far), this.cam.view(this.origin)), inv = matInv(vp);
    const VP = new Float32Array(vp), back = this.cam.back();
    this.vp = vp;
    this.#sort(vp, this.cam.proj(aspect, near, far)[5], aspect, h);

    // Normals, ids and depth, without smoothing: picking and occlusion read them.
    gl.bindFramebuffer(gl.FRAMEBUFFER, this.maps.fb.pre);
    gl.viewport(0, 0, w, h);
    gl.enable(gl.DEPTH_TEST); gl.depthMask(true); gl.depthFunc(gl.LEQUAL); gl.disable(gl.BLEND);
    gl.clearBufferfv(gl.COLOR, 0, [0, 0, 0, 0]);
    gl.clearBufferuiv(gl.COLOR, 1, [0, 0, 0, 0]);
    gl.clearBufferfv(gl.DEPTH, 0, [1]);
    const cut = this.#planes();
    let at = this.#use("pre", { bodies: this.bodyTex });
    gl.uniformMatrix4fv(at.vp, false, VP);
    this.#cut(at, cut);
    // What is turned off is there for a click only where nothing else is.
    for (const pass of [...(this.offs ? [2, 3] : [0]), ...(this.glass ? [this.offs ? 4 : 1] : [])]) { gl.uniform1i(at.pass, pass); this.#drawFaces(); if (pass === 2) gl.clearBufferfv(gl.DEPTH, 0, [1]); }

    const ao = this.style.ao && this.style.faces && box && inv;
    if (ao) {
      gl.disable(gl.DEPTH_TEST);
      gl.bindVertexArray(this.empty);
      gl.bindFramebuffer(gl.FRAMEBUFFER, this.maps.fb.raw);
      at = this.#use("ao", { depth: this.maps.tex.depth, normal: this.maps.tex.normal });
      gl.uniformMatrix4fv(at.vp, false, VP);
      gl.uniformMatrix4fv(at.inv, false, new Float32Array(inv));
      gl.uniform3f(at.back, ...back);
      gl.uniform1f(at.radius, Math.min(Math.max(diag * 0.04, 1e-4), 1e6));
      gl.uniform1i(at.count, this.moving ? AO_MOVING : AO_STILL);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
      gl.bindFramebuffer(gl.FRAMEBUFFER, this.maps.fb.ao);
      this.#use("aoBlur", { depth: this.maps.tex.depth, raw: this.maps.tex.raw });
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    }

    // The picture.
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    gl.viewport(0, 0, w, h);
    gl.clearColor(...rgb(theme.top), 1);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.enable(gl.DEPTH_TEST);
    gl.blendFuncSeparate(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA, gl.ZERO, gl.ONE);
    if (this.style.faces) {
      gl.enable(gl.POLYGON_OFFSET_FILL);
      gl.polygonOffset(1, 2);
      at = this.#use("face", { bodies: this.bodyTex, ao: this.maps.tex.ao, heights: this.heights || this.maps.tex.ao });
      this.#shade(at);
      gl.uniformMatrix4fv(at.vp, false, VP);
      gl.uniform3f(at.back, ...back);
      gl.uniform1i(at.hasAo, ao ? 1 : 0);
      gl.uniform1i(at.outlines, this.style.edges ? 1 : 0);
      this.#cut(at, cut);
      gl.uniform2ui(at.hover, ...this.hover);
      gl.uniform2ui(at.picked, ...this.picked);
      gl.uniform3f(at.pickedColor, ...rgb([76, 127, 203]));
      gl.uniform3f(at.bodyPicked, ...rgb([110, 170, 235]));
      gl.uniform1i(at.pass, 0); gl.uniform1i(at.glass, 0);
      this.#drawFaces();
      gl.polygonOffset(0.5, 1);
      this.#drawTints(VP, back, cut);
      gl.disable(gl.POLYGON_OFFSET_FILL);
      if (cut.length && inv) {
        // The planes as the screen sees them: `plane · (x, y, z, 1)` has the sign it has in space.
        const seen = cut.flatMap(cut => {
          const p = [0, 1, 2, 3].map(c => cut[0] * inv[c * 4] + cut[1] * inv[c * 4 + 1] + cut[2] * inv[c * 4 + 2] - cut[3] * inv[c * 4 + 3]);
          const most = Math.max(...p.map(Math.abs)) || 1;
          return p.map(v => v / most);
        });
        at = this.#use("cap", { bodies: this.bodyTex, normal: this.maps.tex.normal, ids: this.maps.tex.id, depth: this.maps.tex.depth });
        gl.uniform4fv(at["plane[0]"], seen);
        gl.uniform1i(at.cuts, cut.length);
        gl.uniform1i(at.stripes, this.cuts[0].stripes === false ? 0 : 1);
        gl.uniform4f(at.ink, ...rgb(theme.edge), this.style.edges ? 1 : 0);
        gl.uniform1f(at.dot_, dpr);
        gl.bindVertexArray(this.empty);
        gl.depthFunc(gl.ALWAYS);
        gl.drawArrays(gl.TRIANGLES, 0, 3);
        gl.depthFunc(gl.LEQUAL);
      }
    }
    this.#drawClouds(VP, back, dpr);
    gl.enable(gl.BLEND);
    gl.depthMask(false);
    const ground = (box ? Math.min(box.min[2], 0) : 0) - 1e-3 * (1 + diag);
    if (this.style.grid) {
      // A face in the grid's plane covers it: the grid is pushed back further than the faces are.
      gl.enable(gl.POLYGON_OFFSET_FILL);
      gl.polygonOffset(2, 8);
      this.#grid(VP, theme, h / dpr);
      gl.disable(gl.POLYGON_OFFSET_FILL);
    }
    if (this.style.shadow && this.style.faces && box && this.cam.back()[2] > 0) {
      at = this.#use("shadow", { src: this.shadowTex[0] });
      gl.uniformMatrix4fv(at.vp, false, VP);
      gl.uniform4f(at.rect, ...this.shadowRect);
      gl.uniform1f(at.z, ground - this.origin[2]);
      gl.uniform1f(at.dark, (theme.shadow / 255) * 0.8);
      gl.bindVertexArray(this.empty);
      gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    }
    // In front of the faces by a little, as the lines are not quite where the triangles are.
    const lift = (diag * 1.5e-3 * 2) / (far - near) * (this.cam.fov > 0 ? (near * far) / Math.max(this.cam.distance, near) ** 2 : 1);
    this.#drawPictures(VP, lift / 2);
    if (this.style.edges) this.#lines(b.parts, VP, w, h, EDGE_WIDTH * dpr, [...rgb(this.style.faces ? theme.edge : this.theme === "dark" ? [200, 206, 216] : theme.edge), 1], cut);
    for (const l of this.lines) {
      if (l.through) gl.disable(gl.DEPTH_TEST);
      this.#lines([l], VP, w, h, l.width * dpr, [...rgb(l.color), 1], l.over ? [] : cut, lift);
      if (l.through) gl.enable(gl.DEPTH_TEST);
    }
    if (this.marked) {
      gl.disable(gl.DEPTH_TEST);
      this.#lines([{ lines: this.marked.vao, ne: this.marked.n }], VP, w, h, 3.2 * dpr, [...rgb([0, 127, 255]), 1]);
      gl.enable(gl.DEPTH_TEST);
    }
    if (this.glass && this.style.faces) {
      at = this.#use("face", { bodies: this.bodyTex, ao: this.maps.tex.ao, heights: this.heights || this.maps.tex.ao });
      this.#shade(at);
      gl.uniform1i(at.pass, 1); gl.uniform1i(at.glass, 1);
      this.#cut(at, cut);
      this.#drawFaces();
    }
    gl.depthMask(true);
    gl.bindVertexArray(null);
    if (this.exact) return;
    this.onCamera(this.cam);
    this.onFrame?.();
  }
  /** The scene again in the other views, `{ canvas, cam }`: when the picture rests, or as they turn with this one. */
  #others() {
    this.onTurn?.(this.cam);
    if (!this.moving) this.settled?.();
    if (this.moving && (this.behind || !this.together?.())) return;
    // Turning together goes on while the pictures keep up: a picture that waits long has others before it.
    if (this.moving) { this.late = (this.late || 0) * 0.75 + (this.waited || 0) * 0.25; if (this.late > LATE) { this.late = 0; this.behind = true; this.onBehind?.(); return; } }
    const { cam } = this, dpr = Math.min(devicePixelRatio || 1, this.coarse ? 1 : 2);
    for (const o of this.others) {
      const r = o.canvas.getBoundingClientRect(), width = Math.round(r.width * dpr), height = Math.round(r.height * dpr);
      if (!width || !height) continue;
      Object.assign(this, { cam: o.cam, exact: { width, height, dpr } });
      try { this.#frame(performance.now()); } finally { Object.assign(this, { cam, exact: null }); }
      if (o.canvas.width !== width || o.canvas.height !== height) Object.assign(o.canvas, { width, height });
      o.canvas.getContext("2d").drawImage(this.canvas, 0, 0);
    }
  }

  #lineBuffer(data) {
    const gl = this.gl, vao = gl.createVertexArray(), b = gl.createBuffer();
    gl.bindVertexArray(vao);
    gl.bindBuffer(gl.ARRAY_BUFFER, b);
    gl.bufferData(gl.ARRAY_BUFFER, data, gl.STATIC_DRAW);
    gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 3, gl.FLOAT, false, 28, 0); gl.vertexAttribDivisor(0, 1);
    gl.enableVertexAttribArray(1); gl.vertexAttribPointer(1, 3, gl.FLOAT, false, 28, 12); gl.vertexAttribDivisor(1, 1);
    gl.enableVertexAttribArray(2); gl.vertexAttribIPointer(2, 1, gl.UNSIGNED_INT, 28, 24); gl.vertexAttribDivisor(2, 1);
    gl.bindVertexArray(null);
    return [vao, b];
  }
  /** Draw edges in the selection colour, over everything: pairs of a body and an edge of it. */
  mark(edges) {
    const gl = this.gl, out = [], own = this.base?.meshes || this.meshes;
    this.marks = edges;
    if (this.marked) { gl.deleteVertexArray(this.marked.vao); gl.deleteBuffer(this.marked.b); this.marked = null; }
    for (const [body, edge] of edges) {
      const m = own.get(body);
      if (m) m.edgeOf.forEach((e, k) => { if (e === edge) out.push([body, [...placed(m, m.edges.subarray(k * 6, k * 6 + 3)), ...placed(m, m.edges.subarray(k * 6 + 3, k * 6 + 6))]]); });
    }
    if (out.length) {
      if (this.dirty.scene) { this.#upload(); this.dirty.scene = false; }
      const f = new Float32Array(out.length * 7), u = new Uint32Array(f.buffer);
      out.forEach(([body, p], i) => { for (let k = 0; k < 6; k++) f[i * 7 + k] = p[k] - this.origin[k % 3]; u[i * 7 + 6] = body; });
      const [vao, b] = this.#lineBuffer(f);
      this.marked = { vao, b, n: out.length };
    }
    this.redraw();
  }
  /** Draw lines and coloured faces beside the design, until the next call. `lines`: { body, points: [[x, y, z], …],
   *  color: [r, g, b] up to 255, width, over } where `over` draws through the section, and one without a body is there whatever is hidden; `tints`: { body, faces: Set, color },
   *  or { body, places: [[x, y, z], …], color }, three for each triangle. */
  draw({ lines = [], tints = [] } = {}) {
    const gl = this.gl;
    this.drawn = lines.length || tints.length ? { lines, tints } : null;
    for (const l of this.lines) { gl.deleteVertexArray(l.lines); gl.deleteBuffer(l.b); }
    for (const l of this.tints) { gl.deleteVertexArray(l.vao); gl.deleteBuffer(l.b); }
    this.lines = []; this.tints = [];
    if ((this.drawn || this.beads.length || this.still.length || this.wires.length) && this.dirty.scene) { this.#upload(); this.dirty.scene = false; }
    const o = this.origin, own = this.base?.meshes || this.meshes;
    for (const same of Map.groupBy([...(this.still || []), ...this.wires, ...lines], l => [l.color, l.width, !!l.over, !!l.through].join()).values()) {
      const n = same.reduce((n, l) => n + Math.max(0, l.points.length - 1), 0), f = new Float32Array(n * 7), u = new Uint32Array(f.buffer);
      let at = 0;
      for (const { body = 0xffffffff, points: P } of same) for (let k = 1; k < P.length; k++, at += 7) {
        for (let a = 0; a < 3; a++) { f[at + a] = P[k - 1][a] - o[a]; f[at + 3 + a] = P[k][a] - o[a]; }
        u[at + 6] = body;
      }
      if (!n) continue;
      const [vao, b] = this.#lineBuffer(f), { color = [0, 127, 255], width = 2, over = false, through = false } = same[0];
      this.lines.push({ lines: vao, b, ne: n, color, width, over, through });
    }
    for (const { body = 0xffffffff, faces, places, color } of [...tints, ...this.beads]) {
      const m = own.get(body), corners = [];
      if (!m && !places) continue;
      if (places) places.forEach((q, i) => corners.push(i)); else for (const v of m.triangles) if (faces.has(m.faces[v])) corners.push(v);
      const buf = new ArrayBuffer(corners.length * 28), f = new Float32Array(buf), s = new Int16Array(buf), u = new Uint32Array(buf);
      if (places) corners.forEach(i => {
        const t = i - (i % 3), w = V.unit(V.cross(V.sub(places[t + 1], places[t]), V.sub(places[t + 2], places[t])));
        for (let a = 0; a < 3; a++) { f[i * 7 + a] = places[i][a] - o[a]; s[i * 14 + 6 + a] = (w[a] || 0) * 32767; }
        u[i * 7 + 5] = body;
      }); else corners.forEach((v, i) => {
        const p = placed(m, [...m.positions.subarray(v * 3, v * 3 + 3)]), w = placed(m, [...m.normals.subarray(v * 3, v * 3 + 3)], 0);
        for (let a = 0; a < 3; a++) { f[i * 7 + a] = p[a] - o[a]; s[i * 14 + 6 + a] = w[a] * 32767; }
        u[i * 7 + 5] = body; u[i * 7 + 6] = m.faces[v];
      });
      const vao = gl.createVertexArray(), b = gl.createBuffer();
      gl.bindVertexArray(vao);
      gl.bindBuffer(gl.ARRAY_BUFFER, b);
      gl.bufferData(gl.ARRAY_BUFFER, buf, gl.STATIC_DRAW);
      gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 3, gl.FLOAT, false, 28, 0);
      gl.enableVertexAttribArray(1); gl.vertexAttribPointer(1, 3, gl.SHORT, true, 28, 12);
      gl.enableVertexAttribArray(2); gl.vertexAttribIPointer(2, 2, gl.UNSIGNED_INT, 28, 20);
      gl.bindVertexArray(null);
      this.tints.push({ vao, b, n: corners.length, color });
    }
    this.redraw();
  }
  /** Welds, drawn until the next call whatever else `draw` shows: [{ places, color }], the corners of triangles. */
  /** Lines drawn until the next call whatever else `draw` shows, as its `lines`. */
  setStill(list) { this.still = list; this.draw(this.drawn || {}); }
  /** The same for the cable routes. */
  setWires(list) { this.wires = list; this.draw(this.drawn || {}); }
  setBeads(list) { this.beads = list; this.draw(this.drawn || {}); }
  #drawTints(VP, back, cut) {
    if (!this.tints.length) return;
    const gl = this.gl, at = this.#use("tint", { bodies: this.bodyTex });
    gl.uniformMatrix4fv(at.vp, false, VP);
    gl.uniform3f(at.back, ...back);
    this.#cut(at, cut);
    for (const t of this.tints) {
      gl.uniform3f(at.ink, ...rgb(t.color));
      gl.bindVertexArray(t.vao);
      for (const pass of this.glass ? [0, 1] : [0]) { gl.uniform1i(at.pass, pass); gl.drawArrays(gl.TRIANGLES, 0, t.n); }
    }
  }
  /** Pictures on planes: { image, quads, opacity, turned }, `quads` with the corners in the world, bottom left, bottom right, top right, top left. */
  setPictures(list) {
    const gl = this.gl, had = new Map(this.pictures.map(p => [p.image, p.tex]));
    this.pictures = list.map(p => ({ ...p, tex: had.get(p.image) || this.#pictureTexture(p.image) }));
    for (const [image, tex] of had) if (!list.some(p => p.image === image)) gl.deleteTexture(tex);
    const all = list.flatMap(p => p.quads.flat());
    this.pictured = all.length ? { min: [0, 1, 2].map(k => Math.min(...all.map(v => v[k]))), max: [0, 1, 2].map(k => Math.max(...all.map(v => v[k]))) } : null;
    this.redraw();
  }
  /** Point clouds: { drawn, size, min, max, through }, `through` where bodies don't hide it. `drawn` keeps its buffers as long as it is the same: { origin, and dots, lines,
   *  triangles as { positions, colors } }, positions from `origin`, colours up to 255; `size` in pixels of the page. */
  setClouds(list) {
    const gl = this.gl, had = new Map(this.clouds.map(c => [c.drawn, c.parts]));
    const part = ({ positions, colors }, mode) => {
      const vao = gl.createVertexArray(), buffers = [positions, colors].map((data, i) => {
        const b = gl.createBuffer();
        gl.bindVertexArray(vao); gl.bindBuffer(gl.ARRAY_BUFFER, b); gl.bufferData(gl.ARRAY_BUFFER, data, gl.STATIC_DRAW);
        gl.enableVertexAttribArray(i); gl.vertexAttribPointer(i, 3, i ? gl.UNSIGNED_BYTE : gl.FLOAT, !!i, 0, 0);
        return b;
      });
      gl.bindVertexArray(null);
      return { vao, buffers, mode, n: positions.length / 3 };
    };
    this.clouds = list.map(c => ({ ...c, parts: had.get(c.drawn) || [[c.drawn.dots, gl.POINTS], [c.drawn.lines, gl.LINES], [c.drawn.triangles, gl.TRIANGLES]].filter(([d]) => d.positions.length).map(p => part(...p)) }));
    for (const [drawn, parts] of had) if (!list.some(c => c.drawn === drawn)) for (const p of parts) { gl.deleteVertexArray(p.vao); p.buffers.forEach(b => gl.deleteBuffer(b)); }
    this.clouded = list.reduce((all, c) => around(all, c), null);
    this.redraw();
  }
  #drawClouds(VP, back, dpr) {
    if (!this.clouds.length) return;
    const gl = this.gl, at = this.#use("cloud");
    gl.uniformMatrix4fv(at.vp, false, VP);
    gl.uniform3f(at.back, ...back);
    for (const c of this.clouds) {
      gl.uniform3f(at.shift, ...V.sub(c.drawn.origin, this.origin));
      // What a body hides, first and smaller.
      for (const hidden of c.through ? [1, 0] : [0]) {
        gl.uniform1f(at.size, Math.max(1, c.size * dpr * (hidden ? 0.5 : 1)));
        if (hidden) { gl.disable(gl.DEPTH_TEST); gl.depthMask(false); }
        for (const p of c.parts) { gl.uniform1i(at.faces, p.mode === gl.TRIANGLES ? 1 : 0); gl.bindVertexArray(p.vao); gl.drawArrays(p.mode, 0, p.n); }
        gl.enable(gl.DEPTH_TEST); gl.depthMask(true);
      }
    }
  }
  #pictureTexture(image) {
    const gl = this.gl, t = gl.createTexture(), finer = gl.getExtension("EXT_texture_filter_anisotropic");
    gl.bindTexture(gl.TEXTURE_2D, t);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, image);
    gl.generateMipmap(gl.TEXTURE_2D);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
    for (const k of [gl.TEXTURE_WRAP_S, gl.TEXTURE_WRAP_T]) gl.texParameteri(gl.TEXTURE_2D, k, gl.CLAMP_TO_EDGE);
    if (finer) gl.texParameterf(gl.TEXTURE_2D, finer.TEXTURE_MAX_ANISOTROPY_EXT, Math.min(8, gl.getParameter(finer.MAX_TEXTURE_MAX_ANISOTROPY_EXT)));
    return t;
  }
  /** The pictures from the farthest to the nearest, each in front of a face in its plane by a little. */
  #drawPictures(VP, lift) {
    const gl = this.gl, o = this.origin, back = this.cam.back();
    const all = this.pictures.flatMap(p => p.quads.map(q => ({ p, q, at: V.dot(back, V.add(q[0], q[2])) }))).sort((a, b) => a.at - b.at);
    if (!all.length) return;
    gl.bindVertexArray(this.empty);
    for (const { p, q } of all) {
      const at = this.#use("picture", { src: p.tex });
      gl.uniformMatrix4fv(at.vp, false, VP);
      gl.uniform3fv(at["c[0]"], [q[0], q[1], q[3], q[2]].flatMap(v => V.sub(v, o)));
      gl.uniform1f(at.lift, lift); gl.uniform1f(at.opacity, p.opacity); gl.uniform1i(at.turned, p.turned || 1);
      gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    }
  }
  /** The edge within a few pixels of a point of the page, of the body there: {body, edge}, or null.
   *  With `seen`, none that runs behind the face there. */
  pickEdge(x, y, reach = 9, seen = false) {
    const r = this.canvas.getBoundingClientRect();
    let under = this.pick(x, y);
    for (let k = 0; !under && k < 8; k++) under = this.pick(x + Math.cos((k * Math.PI) / 4) * reach * 0.6, y + Math.sin((k * Math.PI) / 4) * reach * 0.6);
    const m = under && (this.base?.meshes || this.meshes).get(under.body);
    if (!m) return null;
    const vp = this.vp, o = this.origin, sx = x - r.left, sy = y - r.top;
    const at = (E, i) => {
      const q = placed(m, [E[i], E[i + 1], E[i + 2]]), p = V.sub(q, o), c = k => vp[k] * p[0] + vp[k + 4] * p[1] + vp[k + 8] * p[2] + vp[k + 12], w = c(3);
      return [(c(0) / w * 0.5 + 0.5) * r.width, (0.5 - c(1) / w * 0.5) * r.height, c(2) / w];
    };
    const near = [], back = this.cam.back(), face = seen && this.hit(x, y, under.body);
    const least = face ? V.dot(face, back) - (reach * 2.5 * 2 * this.cam.halfHeight()) / r.height : -Infinity;
    const deep = (i, t) => { const p = k => V.dot(placed(m, [...m.edges.subarray(i + k, i + k + 3)]), back); return p(0) + (p(3) - p(0)) * t; };
    for (let k = 0; k < m.edgeOf.length; k++) {
      if (this.cuts.length) { const E = m.edges, past = i => this.#gone(placed(m, [E[i], E[i + 1], E[i + 2]]), 1e-6); if (past(k * 6) && past(k * 6 + 3)) continue; }
      const a = at(m.edges, k * 6), b = at(m.edges, k * 6 + 3), dx = b[0] - a[0], dy = b[1] - a[1], l = dx * dx + dy * dy;
      const t = l > 0 ? Math.min(Math.max(((sx - a[0]) * dx + (sy - a[1]) * dy) / l, 0), 1) : 0;
      const d = Math.hypot(a[0] + dx * t - sx, a[1] + dy * t - sy);
      if (d <= reach && (!face || deep(k * 6, t) >= least)) near.push([d, a[2] + (b[2] - a[2]) * t, m.edgeOf[k]]);
    }
    if (!near.length) return null;
    // Of the edges in reach the nearest to the eye, and of those the nearest to the pointer.
    const front = Math.min(...near.map(n => n[1])), span = this.box ? (0.01 * 2) / 8 : 0;
    near.sort((a, b) => a[0] + (a[1] - front > span ? 100 : 0) - b[0] - (b[1] - front > span ? 100 : 0));
    return { body: under.body, edge: near[0][2] };
  }

  #lines(parts, VP, w, h, width, ink, cut = [], lift = 0) {
    const gl = this.gl, at = this.#use("edge", { bodies: this.bodyTex });
    gl.uniformMatrix4fv(at.vp, false, VP);
    gl.uniform2f(at.px, 2 / w, 2 / h);
    gl.uniform1f(at.width, width);
    gl.uniform1f(at.lift, lift || (this.cam.fov > 0 ? 0 : 1e-6));
    gl.uniform4f(at.ink, ...ink);
    this.#cut(at, cut);
    for (const p of parts) {
      if (!p.ne) continue;
      gl.bindVertexArray(p.lines);
      for (const { body, turn, px } of p.places || [{ body: 0, turn: STAY }]) {
        if (px < 40) continue; // its edges would cover it
        if (p.places) gl.uniform4f(at.ink, ink[0], ink[1], ink[2], ink[3] * Math.min(1, (px - 40) / 80));
        gl.uniform4fv(at["turn[0]"], turn);
        gl.uniform1ui(at.whose, body);
        gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, p.ne);
      }
    }
  }

  #grid(VP, theme, h) {
    const gl = this.gl, hh = this.cam.halfHeight(), unit = this.unit || 1, level = Math.floor(Math.log10(Math.max(hh / unit / 10, 1e-9)) + 1e-12);
    const minor = 10 ** level * unit, major = minor * 10, px = minor / ((2 * hh) / Math.max(h, 1));
    const f = Math.min(Math.max((px - 2) / 2, 0), 1), slant = Math.max(Math.abs(this.cam.back()[2]), 0.25);
    const reach = Math.ceil((hh * 3) / slant / major) * major, [r, u] = this.cam.basis();
    // The middle of the grid is where the view's axis meets the ground, kept near the target.
    const b = this.cam.back(), t = this.cam.target, k = Math.abs(b[2]) > 0.05 ? -t[2] / b[2] : 0;
    const lim = reach * 0.5, kk = Math.min(Math.max(k, -lim), lim), mid = [t[0] + b[0] * kk - this.origin[0], t[1] + b[1] * kk - this.origin[1]];
    const at = this.#use("grid");
    gl.uniformMatrix4fv(at.vp, false, VP);
    gl.uniform4f(at.rect, mid[0] - reach, mid[1] - reach, reach * 2, reach * 2);
    gl.uniform1f(at.z, -this.origin[2]);
    const wrap = x => x - Math.round(x / (major * 1000)) * major * 1000;
    gl.uniform2f(at.origin, wrap(this.origin[0]), wrap(this.origin[1]));
    gl.uniform2f(at.step_, minor, major);
    gl.uniform3f(at.minor, ...rgb(theme.minor));
    gl.uniform3f(at.major, ...rgb(theme.major));
    gl.uniform3f(at.axisX, ...rgb([220, 60, 60]));
    gl.uniform3f(at.axisY, ...rgb([60, 170, 60]));
    gl.uniform1f(at.fade, f * f * (3 - 2 * f));
    gl.uniform2f(at.mid, ...mid);
    gl.uniform1f(at.reach, reach);
    gl.bindVertexArray(this.empty);
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
  }

  /** What is under a point of the page: {body, face, point}, or null. */
  pick(x, y) {
    if (!this.maps || this.lost) return null;
    if (this.base) return this.#pickRay(x, y);
    const gl = this.gl, r = this.canvas.getBoundingClientRect(), [w, h] = this.size;
    const px = Math.floor(((x - r.left) / r.width) * w), py = Math.floor((1 - (y - r.top) / r.height) * h);
    if (px < 0 || py < 0 || px >= w || py >= h) return null;
    gl.bindFramebuffer(gl.FRAMEBUFFER, this.maps.fb.pre);
    gl.readBuffer(gl.COLOR_ATTACHMENT1);
    const id = new Uint32Array(4), way = new Uint8Array(4);
    gl.readPixels(px, py, 1, 1, gl.RGBA_INTEGER, gl.UNSIGNED_INT, id);
    gl.readBuffer(gl.COLOR_ATTACHMENT0);
    if (this.cuts.length) gl.readPixels(px, py, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, way);
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    // On the cut there is a body but no face of it.
    return id[0] ? { body: id[0] - 1, face: way[3] > 127 && way[3] < 217 ? null : id[1] - 1 } : null;
  }
  /** As pick, from the triangles of the scene's own bodies while others are drawn. */
  #pickRay(x, y) {
    const r = this.canvas.getBoundingClientRect(), [o, d] = this.cam.ray(x - r.left, y - r.top, r.width, r.height);
    let best = null;
    for (const [i, m] of this.base.meshes) {
      if (!this.base.looks[i]?.shown) continue;
      let from = -Infinity, to = Infinity;
      for (let k = 0; k < 3; k++) { const a = (m.min[k] - o[k]) / d[k], b = (m.max[k] - o[k]) / d[k]; if (a === a && b === b) { from = Math.max(from, Math.min(a, b)); to = Math.min(to, Math.max(a, b)); } }
      if (from > to + 1e-6 || (best && from > best.t)) continue;
      const h = this.#ray(m, o, d);
      if (h && (!best || h.t < best.t)) best = { t: h.t, body: i, face: h.cut ? null : m.faces[h.vertex] };
    }
    return best && { body: best.body, face: best.face };
  }
  /** Which way a flat face looks, outwards; null for one that isn't flat. */
  flat(body, face) {
    const m = (this.base?.meshes || this.meshes).get(body), at = m ? m.faces.indexOf(face) : -1;
    if (at < 0) return null;
    const n = [...m.normals.subarray(at * 3, at * 3 + 3)];
    for (let k = at; k < m.faces.length; k++) if (m.faces[k] === face && V.dot(n, [...m.normals.subarray(k * 3, k * 3 + 3)]) < 1 - 1e-6) return null;
    return V.unit(placed(m, n, 0));
  }
  /** Where the ray through a point of the page meets a body, from its triangles. */
  hit(x, y, body) {
    const m = (this.base?.meshes || this.meshes).get(body);
    if (!m) return null;
    const r = this.canvas.getBoundingClientRect(), [o, d] = this.cam.ray(x - r.left, y - r.top, r.width, r.height), h = this.#ray(m, o, d);
    return h ? V.add(o, V.mul(d, h.t)) : null;
  }
  /** Where the ray through a point of the page meets a mesh that is no body of the design: { point, face }, or null. */
  through(x, y, m) {
    const r = this.canvas.getBoundingClientRect(), [o, d] = this.cam.ray(x - r.left, y - r.top, r.width, r.height), h = this.#ray(m, o, d);
    return h && { point: V.add(o, V.mul(d, h.t)), face: m.faces[h.vertex], t: h.t };
  }
  #ray(m, o, d) {
    // The stretch of the ray the section keeps.
    let lo = -Infinity, hi = Infinity;
    for (const c of this.cuts) {
      const k = V.dot(c.normal, d), s = c.at - V.dot(c.normal, o);
      if (Math.abs(k) < 1e-12) { if (s < 0) return null; } else if (k < 0) lo = Math.max(lo, s / k); else hi = Math.min(hi, s / k);
    }
    if (lo > hi) return null;
    if (m.turn) { // the ray, seen from where the mesh is
      const t = m.turn, back = p => [0, 1, 2].map(c => t[c] * p[0] + t[c + 4] * p[1] + t[c + 8] * p[2]);
      o = back(V.sub(o, [t[3], t[7], t[11]])); d = back(d);
    }
    const P = m.positions, T = m.triangles, at = i => [P[i * 3], P[i * 3 + 1], P[i * 3 + 2]];
    let best = Infinity, vertex = 0, inside = false;
    for (let k = 0; k < T.length; k += 3) {
      const a = at(T[k]), e1 = V.sub(at(T[k + 1]), a), e2 = V.sub(at(T[k + 2]), a), p = V.cross(d, e2), det = V.dot(e1, p);
      if (Math.abs(det) < 1e-14) continue;
      const s = V.sub(o, a), u = V.dot(s, p) / det;
      if (u < -1e-9 || u > 1 + 1e-9) continue;
      const q = V.cross(s, e1), v = V.dot(d, q) / det;
      if (v < -1e-9 || u + v > 1 + 1e-9) continue;
      const t = V.dot(e2, q) / det;
      if (t < best && t >= lo - 1e-9 && t <= hi + 1e-9) { best = t; vertex = T[k]; inside = det < 0; }
    }
    if (!Number.isFinite(best)) return null;
    return inside && lo > 0 && !m.sheet ? { t: lo, vertex, cut: true } : { t: best, vertex };
  }

  setHover(p) {
    if (this.base) return;
    const next = p ? [p.body, p.face] : [NONE, NONE];
    if (next[0] === this.hover[0] && next[1] === this.hover[1]) return;
    this.hover = next;
    this.redraw();
  }
  setPicked(body, face) {
    if (this.base) return;
    this.picked = body == null ? [NONE, NONE] : [body, face ?? NONE];
    this.redraw();
  }
  moveTo(cam, time = 450) {
    if (matchMedia("(prefers-reduced-motion: reduce)").matches) { this.anim = null; this.cam = cam; return this.redraw(true); }
    this.anim = { from: this.cam.copy(), to: cam, start: performance.now(), time };
    this.redraw(true);
  }
  aspect() { const r = this.canvas.getBoundingClientRect(); return r.width / Math.max(r.height, 1); }
  fit(only, time) {
    const c = this.framed((this.anim?.to || this.cam).copy(), only ? this.bounds(only) : this.extent()); // where it is turning to
    if (c) time === 0 ? ((this.anim = null), (this.cam = c), this.redraw()) : this.moveTo(c, time);
  }
  /** `c` moved to show the box in the part of the canvas that no panel covers. */
  framed(c, box) {
    if (!box) return null;
    const all = this.canvas.getBoundingClientRect(), { left = 0, right = 0, bottom = 0 } = this.covered?.() || {};
    const w = all.width - left - right, h = all.height - bottom;
    if (w < 120 || h < 120) { c.fit(box, this.aspect()); return c; }
    c.fit(box, w / h);
    c.distance *= all.height / h;
    const [r, u] = c.basis(), k = (2 * c.halfHeight()) / all.height;
    c.target = V.add(c.target, V.add(V.mul(r, ((right - left) / 2) * k), V.mul(u, (-bottom / 2) * k)));
    return c;
  }
  /** Look straight along `normal` at `at`; upwards or downwards with the screen turned as it is. */
  square(normal, at) {
    const c = (this.anim?.to || this.cam).copy().aim(normal);
    if (at) c.target = [...at];
    this.moveTo(c);
  }
  look(name) {
    const c = (this.anim?.to || this.cam).copy();
    c.setView(name);
    this.moveTo((name === "home" && this.framed(c, this.extent())) || c);
  }
}
export { V, VIEWS, frame, setFrame, sideOf };
