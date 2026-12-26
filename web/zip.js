// A plain, uncompressed zip. Small enough to read in one sitting.
const T = Uint32Array.from({ length: 256 }, (_, n) => { for (let k = 0; k < 8; k++) n = n & 1 ? 0xedb88320 ^ (n >>> 1) : n >>> 1; return n >>> 0 })
const crc = d => { let c = 0xffffffff; for (const b of d) c = T[(c ^ b) & 255] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0 }
export function zip(files) {
  const out = [], dir = [], now = new Date(), date = ((now.getFullYear() - 1980) << 9) | ((now.getMonth() + 1) << 5) | now.getDate(), time = (now.getHours() << 11) | (now.getMinutes() << 5) | (now.getSeconds() >> 1); let at = 0
  const head = (sig, n, f) => { const b = new Uint8Array(n), v = new DataView(b.buffer); v.setUint32(0, sig, true); f(v); return b }
  for (const { name, data } of files) {
    const nm = new TextEncoder().encode(name), sum = crc(data), common = (v, o) => { v.setUint16(o, 20, true); v.setUint16(o + 2, 0x0800, true); v.setUint16(o + 6, time, true); v.setUint16(o + 8, date, true); v.setUint32(o + 10, sum, true); v.setUint32(o + 14, data.length, true); v.setUint32(o + 18, data.length, true); v.setUint16(o + 22, nm.length, true) }, start = at
    out.push(head(0x04034b50, 30, v => common(v, 4)), nm, data); at += 30 + nm.length + data.length
    dir.push(head(0x02014b50, 46, v => { v.setUint16(4, 20, true); common(v, 6); v.setUint32(42, start, true) }), nm)
  }
  const size = dir.reduce((s, b) => s + b.length, 0); return new Blob([...out, ...dir, head(0x06054b50, 22, v => { v.setUint16(8, files.length, true); v.setUint16(10, files.length, true); v.setUint32(12, size, true); v.setUint32(16, at, true) })], { type: 'application/zip' })
}
