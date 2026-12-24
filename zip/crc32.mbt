///|
/// The remainder of each byte by the reversed polynomial 0xEDB88320.
let crc_table : FixedArray[UInt32] = FixedArray::makei(256, i => {
  let mut c = i.reinterpret_as_uint()
  for _ in 0..<8 {
    c = if (c & 1) != 0 { 0xEDB88320U ^ (c >> 1) } else { c >> 1 }
  }
  c
})

///|
/// The CRC-32 that ZIP uses (APPNOTE 4.4.7).
pub fn crc32(data : BytesView) -> UInt32 {
  let mut c = 0xFFFFFFFFU
  for i in 0..<data.length() {
    let at = ((c ^ data[i].to_uint()) & 0xFF).reinterpret_as_int()
    c = crc_table[at] ^ (c >> 8)
  }
  c ^ 0xFFFFFFFFU
}
