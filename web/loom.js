// The loom. Sheets of paper seen from slightly above, and one thread per candidate rule stitched down through all of them.
// The app says where every thread should pass; this file only makes it physical.

const SHEET_V = `#version 300 es
precision highp float;
layout(location=0) in vec4 box; layout(location=1) in vec4 look; // x0 x1 y depth | alpha lift slot gap
uniform mat4 M; uniform float scroll; out vec2 p; out vec2 size; out vec4 k; flat out int face;
void main(){ int c = gl_VertexID % 6; vec2 q = vec2(c==1||c==2||c==4 ? 1.:0., c==2||c==4||c==5 ? 1.:0.); face = gl_VertexID / 6;
  float x = mix(box.x, box.y, q.x), depth = box.w; size = vec2(box.y-box.x, depth); k = look; vec3 w;
  if(face==0){ w = vec3(x, box.z - scroll, -q.y*depth); p = vec2(x-box.x, q.y*depth); }
  else { w = vec3(x, box.z - scroll + q.y*1.6, 0.); p = vec2(x-box.x, q.y); }
  gl_Position = M * vec4(w,1.); }`
const SHEET_F = `#version 300 es
precision highp float; in vec2 p; in vec2 size; in vec4 k; flat in int face; uniform sampler2D ink; uniform float open; uniform vec3 paper, shade; out vec4 o;
void main(){ float r = 10.;
  if(face==1){ float a = smoothstep(0., r, min(p.x, size.x-p.x)); o = vec4(mix(shade*.62, vec3(1.), .25), 1.)*a*k.x; if(o.a<.02) discard; return; }
  vec2 d = abs(p - size*.5) - size*.5 + r; float e = length(max(d,0.)) + min(max(d.x,d.y),0.) - r, aa = fwidth(e);
  float a = 1. - smoothstep(-aa, aa, e); if(a<.02) discard;
  float under = smoothstep(0., 1., p.y / max(k.w, 40.));                    // the sheet above shades the back of this one
  vec3 c = mix(paper, shade, under*mix(.95,.18,open)); c = mix(c, vec3(1.), .35*smoothstep(26.,0.,p.y)*(1.-open));
  if(open>.01 && k.z>=0.){ vec2 s = vec2(mod(k.z,4.), floor(k.z/4.)); vec2 u = vec2(p.x/size.x, 1.-p.y/size.y); if(size.x>560.) u.x = (p.x)/560.; if(u.x<1.) c = mix(c, vec3(.07,.145,.12), texture(ink, (s+u)/vec2(4.,5.)).a*open*.86); }
  o = vec4(c,1.)*a*k.x; }`
const THREAD_V = `#version 300 es
precision highp float; precision highp int;
uniform sampler2D nodes, coats; uniform mat4 M; uniform vec2 view; uniform float scroll, time, wide, shadow, fuzz; uniform int links, steps;
out vec3 dye; out float side, alpha, lit, along;
vec3 at(vec4 a, vec4 b, float t, float th, float rho){ float s = t*t*(3.-2.*t), y = mix(a.y,b.y,t), r = mix(a.w,b.w,s);
  float turn = th + y*.045; return vec3(mix(a.x,b.x,s) + cos(turn)*r*rho, y, mix(a.z,b.z,s) + sin(turn)*r*rho*.9); }
vec2 px(vec4 c){ return c.xy/c.w*view*.5; }
void main(){ int id = gl_InstanceID, thread = id / links * (shadow > 0. ? 8 : 1), link = id % links, v = gl_VertexID; float t = float(v/2)/float(steps), sd = float(v%2)*2.-1.;
  vec4 a = texelFetch(nodes, ivec2(link,thread),0), b = texelFetch(nodes, ivec2(link+1,thread),0), c = texelFetch(coats, ivec2(0,thread),0), e = texelFetch(coats, ivec2(1,thread),0);
  if(int(e.x)==link || c.a<.004){ gl_Position = vec4(2.,2.,2.,1.); return; }
  a.y -= scroll; b.y -= scroll; float th = e.y, rho = e.z;
  vec3 w = at(a,b,t,th,rho), n = at(a,b,min(t+.02,1.),th,rho), l = at(a,b,max(t-.02,0.),th,rho);
  if(shadow>0.){ vec3 off = vec3(9.,13.,-14.)*shadow; w += off; n += off; l += off; }
  vec4 p = M*vec4(w,1.); vec2 d = px(M*vec4(n,1.)) - px(M*vec4(l,1.)); d = length(d)>1e-4 ? normalize(d) : vec2(0.,1.); vec2 nrm = vec2(-d.y,d.x);
  float thick = (shadow>0. ? 7. : wide*e.w); p.xy += nrm*sd*thick/view*p.w; gl_Position = p;
  dye = c.rgb; alpha = c.a; side = sd; float turn = th + w.y*.045; lit = .5 + .5*sin(turn)*step(.6, mix(a.w,b.w,t)*rho); along = (w.y+scroll)*.9 + th*20.; }`
const THREAD_F = `#version 300 es
precision highp float; in vec3 dye; in float side, alpha, lit, along; uniform float shadow; out vec4 o;
void main(){ float x = abs(side);
  if(shadow>0.){ float a = (1.-x*x)*.0085*alpha; o = vec4(vec3(.06,.13,.11)*a, a); return; }
  float a = 1.-smoothstep(.55,1.,x), ply = .5+.5*sin(along*1.7+side*2.2);
  vec3 c = dye*(.60+.50*lit); c *= .94+.08*ply; c += vec3(1.,.97,.9)*.17*smoothstep(.55,0.,abs(side+.28))*lit;
  a *= alpha; o = vec4(min(c,1.)*a, a); }`

const NODES = 72
export class Loom {
  constructor(canvas) {
    this.canvas = canvas; const gl = this.gl = canvas.getContext('webgl2', { alpha: true, antialias: true, premultipliedAlpha: true, powerPreference: 'high-performance' }); this.ok = !!gl
    this.max = 0; this.links = 1; this.count = 0; this.sheets = []; this.cam = { lift: 0, turn: 0, dolly: 0, eye: -0.12 }; this.scroll = 0; this.falling = []; this.calm = false; this.wide = 1.35; this.energy = 1; this.grabbed = null; this.sway = 0
    if (!gl) return
    this.sheetP = this.program(SHEET_V, SHEET_F); this.threadP = this.program(THREAD_V, THREAD_F)
    this.box = gl.createBuffer(); this.vao = gl.createVertexArray(); gl.bindVertexArray(this.vao); gl.bindBuffer(gl.ARRAY_BUFFER, this.box)
    for (const i of [0, 1]) { gl.enableVertexAttribArray(i); gl.vertexAttribPointer(i, 4, gl.FLOAT, false, 32, i * 16); gl.vertexAttribDivisor(i, 1) }
    this.none = gl.createVertexArray(); this.nodesT = this.texture(); this.coatsT = this.texture(); this.inkT = gl.createTexture()
    canvas.addEventListener('webglcontextlost', e => { e.preventDefault(); this.lost = true }); canvas.addEventListener('webglcontextrestored', () => location.reload())
  }
  program(v, f) {
    const gl = this.gl, p = gl.createProgram(); for (const [t, s] of [[gl.VERTEX_SHADER, v], [gl.FRAGMENT_SHADER, f]]) { const x = gl.createShader(t); gl.shaderSource(x, s); gl.compileShader(x); if (!gl.getShaderParameter(x, gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(x)); gl.attachShader(p, x) }
    gl.linkProgram(p); if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw Error(gl.getProgramInfoLog(p)); const u = {}; for (let i = 0; i < gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS); i++) { const n = gl.getActiveUniform(p, i).name; u[n] = gl.getUniformLocation(p, n) } return { p, u }
  }
  texture() { const gl = this.gl, t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t); for (const k of [gl.TEXTURE_MIN_FILTER, gl.TEXTURE_MAG_FILTER]) gl.texParameteri(gl.TEXTURE_2D, k, gl.NEAREST); return t }

  /** Room for `n` threads, plus as many again that have been cut and are still falling. */
  allocate(n) {
    if (n === this.max) return
    this.max = n; const all = n * 2, gl = this.gl; this.pos = new Float32Array(all * NODES * 4); this.vel = new Float32Array(all * NODES * 4); this.goal = new Float32Array(n * NODES * 4); this.coat = new Float32Array(all * 8); this.want = new Float32Array(n * 4); this.fall = new Float32Array(all); this.stiff = new Float32Array(n); this.keys = []; this.count = 0
    for (let i = 0; i < all; i++) { const j = i % n, g = (j * 0.61803398875) % 1; this.coat[i * 8 + 4] = -1; this.coat[i * 8 + 5] = g * Math.PI * 2; this.coat[i * 8 + 6] = Math.sqrt(((j * 0.7548776662) % 1)); this.coat[i * 8 + 7] = 0.85 + 0.3 * ((j * 0.5698402910) % 1); if (i < n) this.stiff[i] = 150 + 130 * ((j * 0.3819660113) % 1) }
    gl.bindTexture(gl.TEXTURE_2D, this.nodesT); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA32F, NODES, all, 0, gl.RGBA, gl.FLOAT, null)
    gl.bindTexture(gl.TEXTURE_2D, this.coatsT); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA32F, 2, all, 0, gl.RGBA, gl.FLOAT, null)
  }
  /** `keys` name the stops from top to bottom. A stop that stays keeps its motion; a new one grows out of its neighbour above. */
  stops(keys) {
    if (keys.length > NODES) keys = keys.slice(0, NODES)
    if (keys.join() === this.keys.join()) return
    const old = new Map(this.keys.map((k, i) => [k, i])), src = keys.map(k => old.get(k) ?? -1); let last = 0; for (let i = 0; i < src.length; i++) { if (src[i] < 0) src[i] = ~last; else last = src[i] }
    if (this.keys.length) for (const b of [this.pos, this.vel]) { const row = new Float32Array(NODES * 4); for (let t = 0; t < this.max * 2; t++) { const o = t * NODES * 4; for (let i = 0; i < src.length; i++) { const s = src[i] < 0 ? ~src[i] : src[i]; row.set(b.subarray(o + s * 4, o + s * 4 + 4), i * 4) } b.set(row.subarray(0, src.length * 4), o) } }
    this.keys = keys; this.links = Math.max(1, keys.length - 1); for (let t = this.max; t < this.max * 2; t++) this.coat[t * 8 + 3] = 0
  }
  aim(t, i, x, y, z, r) { const o = (t * NODES + i) * 4, g = this.goal; g[o] = x; g[o + 1] = y; g[o + 2] = z; g[o + 3] = r }
  dye(t, c, a) { const o = t * 4; this.want[o] = c[0]; this.want[o + 1] = c[1]; this.want[o + 2] = c[2]; this.want[o + 3] = a }
  settle() { // straight to the goal
    for (let t = 0; t < this.max; t++) { const o = t * NODES * 4; this.pos.set(this.goal.subarray(o, o + this.keys.length * 4), o); this.vel.fill(0, o, o + NODES * 4); this.coat.set(this.want.subarray(t * 4, t * 4 + 4), t * 8) } this.energy = 1 }
  /** This rule was just ruled out at stop `at`: leave a copy to fall while the thread itself is given to another rule. */
  cut(t, at) {
    if (this.calm) return
    const d = t + this.max, o = t * NODES * 4, q = d * NODES * 4; this.pos.copyWithin(q, o, o + NODES * 4); this.vel.fill(0, q, q + NODES * 4); this.coat.set(this.coat.subarray(t * 8, t * 8 + 4), d * 8); this.coat[d * 8 + 4] = Math.max(0, at - 1); this.fall[d] = 0.0001; this.energy = 1
    for (let i = 0; i < this.keys.length; i++) { const v = q + i * 4, near = Math.exp(-Math.abs(i - at) * 0.7); this.vel[v] = (Math.random() - 0.35) * 420 * near; this.vel[v + 1] = i < at ? -260 * near : -60 * near; this.vel[v + 2] = 160 * near * Math.random() }
  }
  /** Something brushed past. */
  strum(y, x0, x1, push) {
    if (this.calm || !this.keys.length) return
    const w = y + this.scroll; for (let t = 0; t < this.count; t++) { const o = t * NODES * 4; let i = 0; while (i < this.links - 1 && this.pos[o + i * 4 + 5] < w) i++; const a = o + i * 4, h = this.pos[a + 5] - this.pos[a + 1] || 1, f = Math.min(1, Math.max(0, (w - this.pos[a + 1]) / h)), x = this.pos[a] + (this.pos[a + 4] - this.pos[a]) * f
      if (x > Math.min(x0, x1) - 7 && x < Math.max(x0, x1) + 7) { this.vel[a] += push * (1 - f); this.vel[a + 4] += push * f; this.energy = 1 } }
  }
  /** The thread nearest a point on the screen, or -1. */
  nearest(x, y, reach = 9) {
    const w = y + this.scroll; let best = -1, d = reach
    for (let t = 0; t < this.count; t++) { const o = t * NODES * 4; let i = 0; while (i < this.links - 1 && this.pos[o + i * 4 + 5] < w) i++; const a = o + i * 4, h = this.pos[a + 5] - this.pos[a + 1] || 1, f = Math.min(1, Math.max(0, (w - this.pos[a + 1]) / h)), s = f * f * (3 - 2 * f), r = this.pos[a + 3] + (this.pos[a + 7] - this.pos[a + 3]) * s, X = this.pos[a] + (this.pos[a + 4] - this.pos[a]) * s + Math.cos(this.coat[t * 8 + 5] + (w - this.scroll) * 0.045) * r * this.coat[t * 8 + 6], e = Math.abs(X - x); if (e < d) { d = e; best = t } }
    return best
  }
  ink(pages) { // the documents' own words, for when the sheets are seen from above
    const c = document.createElement('canvas'); c.width = 2048; c.height = 1280; const g = c.getContext('2d'); g.fillStyle = '#000'
    pages.slice(0, 20).forEach((lines, i) => { const x = (i % 4) * 512 + 34, y = Math.floor(i / 4) * 256; lines.slice(0, 5).forEach((l, n) => { g.font = `${n ? 500 : 700} ${n ? 21 : 34}px "Schibsted Grotesk", sans-serif`; g.fillText(l, x, y + (n ? 78 + n * 31 : 62), 440) }) })
    const gl = this.gl; gl.bindTexture(gl.TEXTURE_2D, this.inkT); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, c); gl.generateMipmap(gl.TEXTURE_2D); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR); this.inked = true
  }
  resize() { const d = Math.min(2, devicePixelRatio || 1), w = this.canvas.clientWidth, h = this.canvas.clientHeight; if (this.w !== w || this.h !== h || this.d !== d) { this.w = w; this.h = h; this.d = d; this.canvas.width = w * d; this.canvas.height = h * d; this.energy = 1 } }
  get D() { return 1500 }
  get eyeY() { return this.cam.eye * this.h }
  /** Where a thread must be, `z` behind the page's front, to be seen at this place on the screen. Page coordinates in and out. */
  behind(x, y, z) { const s = (this.D - z) / this.D, cx = this.w / 2, e = this.eyeY + this.scroll; return [cx + (x - cx) * s, e + (y - e) * s] }
  matrix() {
    const { lift, turn, dolly } = this.cam, a = -lift, ca = Math.cos(a), sa = Math.sin(a), cb = Math.cos(turn), sb = Math.sin(turn), W = this.w, H = this.h, cx = W / 2, px = W / 2, py = H * 0.52, eye = this.eyeY, D = this.D, n = 200, f = 9000, A = (f + n) / (f - n), B = 2 * f * n / (f - n)
    // rows act on (x, y, z, 1); y is already relative to the scroll
    const X = [cb, 0, sb, -px * cb], Z1 = [-sb, 0, cb, px * sb], Y1 = [0, 1, 0, -py], Y = Y1.map((v, i) => v * ca - Z1[i] * sa), Z = Y1.map((v, i) => v * sa + Z1[i] * ca), w = Z.map((v, i) => (i === 3 ? D + dolly : 0) - v)
    const Xs = X.map((v, i) => v + (i === 3 ? px - cx : 0)), Ys = Y.map((v, i) => v + (i === 3 ? py - eye : 0)), r0 = w.map((v, i) => 2 / W * (cx * v + Xs[i] * D) - v), r1 = w.map((v, i) => v - 2 / H * (eye * v + Ys[i] * D)), r2 = w.map((v, i) => A * v - (i === 3 ? B : 0)), m = new Float32Array(16)
    ;[r0, r1, r2, w].forEach((r, i) => r.forEach((v, j) => { m[j * 4 + i] = v })); return m
  }
  /** One tick of physics. Returns how much is still moving. */
  step(dt) {
    const n = this.count, K = this.keys.length, p = this.pos, v = this.vel, g = this.goal; let e = 0; if (!n || !K) return 0
    if (this.calm) { this.settle(); return 0 }
    const h = Math.min(dt, 1 / 30) / 2, ease = 1 - Math.exp(-dt * 9)
    for (let sub = 0; sub < 2; sub++) for (let t = 0; t < n; t++) {
      const o = t * NODES * 4, k = this.stiff[t], c = 2 * Math.sqrt(k) * 0.62, link = k * 0.22
      for (let i = 0; i < K; i++) { const q = o + i * 4; for (let j = 0; j < 4; j++) { const a = q + j; let f = k * (g[a] - p[a]) - c * v[a]
        if (j === 0 && i > 0 && i < K - 1) f += link * ((p[a - 4] - g[a - 4]) + (p[a + 4] - g[a + 4]) - 2 * (p[a] - g[a])) // a tug on one stop is felt at the next
        v[a] += f * h; p[a] += v[a] * h; if (j < 3) e += Math.abs(v[a]) } }
    }
    for (let t = 0; t < n; t++) for (let j = 0; j < 4; j++) { const a = t * 8 + j, d = this.want[t * 4 + j] - this.coat[a]; this.coat[a] += d * ease; e += Math.abs(d) * 20 }
    let falling = false
    for (let t = this.max; t < this.max * 2; t++) if (this.fall[t]) {
      this.fall[t] += dt; const o = t * NODES * 4, age = this.fall[t]; if (age > 0.9) { this.fall[t] = 0; this.coat[t * 8 + 3] = 0; continue }
      falling = true; this.coat[t * 8 + 3] *= Math.exp(-dt * 3.2)
      for (let i = 0; i < K; i++) { const q = o + i * 4; if (i >= this.coat[t * 8 + 4]) v[q + 1] += 1900 * dt; for (let j = 0; j < 3; j++) p[q + j] += v[q + j] * dt; v[q] *= 0.97; p[q + 3] += dt * 14 }
    }
    return falling ? 1e6 : e / (n * K)
  }
  draw() {
    const gl = this.gl; if (!this.ok || this.lost) return; const M = this.matrix(); gl.viewport(0, 0, this.canvas.width, this.canvas.height); gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT); gl.enable(gl.DEPTH_TEST); gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA); gl.depthMask(true)
    const s = this.sheets; if (s.length && this.sheetA !== 0) {
      const data = new Float32Array(s.length * 8); s.forEach((x, i) => data.set([x.x0, x.x1, x.y, x.depth, x.alpha, 0, x.slot, x.gap], i * 8))
      gl.useProgram(this.sheetP.p); const u = this.sheetP.u; gl.uniformMatrix4fv(u.M, false, M); gl.uniform1f(u.scroll, this.scroll); gl.uniform1f(u.open, this.inked ? Math.min(1, Math.max(0, (this.cam.lift - 0.08) * 4)) : 0); gl.uniform3f(u.paper, 0.985, 0.99, 0.975); gl.uniform3f(u.shade, 0.735, 0.805, 0.775); gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, this.inkT); gl.uniform1i(u.ink, 0)
      gl.bindVertexArray(this.vao); gl.bindBuffer(gl.ARRAY_BUFFER, this.box); gl.bufferData(gl.ARRAY_BUFFER, data, gl.DYNAMIC_DRAW); gl.drawArraysInstanced(gl.TRIANGLES, 0, 12, s.length)
    }
    if (!this.count || this.keys.length < 2) return
    gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, this.nodesT); gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, NODES, this.max * 2, gl.RGBA, gl.FLOAT, this.pos); gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D, this.coatsT); gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, 2, this.max * 2, gl.RGBA, gl.FLOAT, this.coat)
    const u = this.threadP.u, steps = 14; gl.useProgram(this.threadP.p); gl.bindVertexArray(this.none); gl.depthMask(false); gl.uniformMatrix4fv(u.M, false, M); gl.uniform1i(u.nodes, 0); gl.uniform1i(u.coats, 1); gl.uniform2f(u.view, this.w, this.h); gl.uniform1f(u.scroll, this.scroll); gl.uniform1i(u.links, this.links); gl.uniform1i(u.steps, steps); gl.uniform1f(u.wide, this.wide)
    const busy = this.fall.some(x => x), total = (busy ? this.max * 2 : this.count) * this.links
    gl.uniform1f(u.shadow, 1); gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, (steps + 1) * 2, Math.ceil(this.count / 8) * this.links)
    gl.uniform1f(u.shadow, 0); gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, (steps + 1) * 2, total)
  }
}
