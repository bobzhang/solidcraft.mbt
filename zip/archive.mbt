// Written from PKWARE's APPNOTE.TXT, in place of the Rust `zip` crate. The error
// type is `Error` of SolidCraft's `crates/io/src/safe_zip.rs`.

///|
/// Why an archive was refused. It shows as its message.
#derive(Eq, Debug)
pub(all) suberror ZipError {
  NotAZip(String)
  UnsafeEntry(entry~ : String, reason~ : String)
  TooManyEntries(Int32)
  EntryTooLarge(entry~ : String, limit~ : Int32)
  TooLarge(limit~ : Int32)
}

///|
pub impl Show for ZipError with fn output(self, logger) {
  logger.write_string(
    match self {
      NotAZip(why) => "the file is not a readable .zip (\{why})"
      UnsafeEntry(entry~, reason~) =>
        "the .zip has an unsafe entry `\{entry}`: \{reason}"
      TooManyEntries(n) => "the .zip has more than \{n} entries"
      EntryTooLarge(entry~, limit~) =>
        "`\{entry}` unpacks to more than \{limit} bytes"
      TooLarge(limit~) => "the .zip unpacks to more than \{limit} bytes"
    },
  )
}

///|
pub extend ZipError with Show::{to_string}

///|
/// How an entry's bytes are kept.
#derive(Eq, Debug)
pub(all) enum Method {
  Stored
  Deflated
  /// Any other method (4.4.5), which is not read.
  Other(Int32)
}

///|
/// One entry, as the central directory describes it.
#derive(Debug)
pub struct Entry {
  /// The name as stored: not checked for where it leads.
  name : String
  raw_name : BytesView
  compression : Method
  /// Its size in the archive and unpacked, as declared: `read` checks both.
  compressed_size : UInt64
  size : UInt64
  crc32 : UInt32
  encrypted : Bool
  /// The type and permission bits of a Unix file, where the writer kept them.
  unix_mode : Int32?
  /// Where its local header is, and its data once that has been read.
  header : UInt64
  mut data : Int32
}

///|
/// A folder: its name ends with a slash.
pub fn Entry::is_directory(self : Entry) -> Bool {
  self.name.has_suffix("/")
}

///|
/// A symbolic link.
pub fn Entry::is_symlink(self : Entry) -> Bool {
  self.unix_mode is Some(mode) && (mode & 0o170000) == 0o120000
}

///|
/// An archive in memory whose directory has been read and checked.
pub struct Archive {
  priv bytes : BytesView
  /// In the order of the directory. Of entries with one name the last counts, in
  /// the place of the first.
  entries : Array[Entry]
  has_duplicate_names : Bool
}

///|
fn[T] not_a_zip(why : String) -> T raise ZipError {
  raise NotAZip(why)
}

///|
/// The number in the `size` bytes (up to 8) at `at`, the lowest first. The
/// caller has checked that they are there.
fn number(bytes : BytesView, at : Int32, size : Int32) -> UInt64 {
  let mut v = 0UL
  for i in 0..<size {
    v = v | (bytes[at + i].to_uint64() << (8 * i))
  }
  v
}

///|
fn u16(bytes : BytesView, at : Int32) -> Int32 {
  bytes[at].to_int() | (bytes[at + 1].to_int() << 8)
}

///|
/// Where the central directory is and how many entries it has.
priv struct Directory {
  start : Int32
  end : Int32
  entries : UInt64
}

///|
/// The size of the record that ends the central directory, its comment left out.
const END_RECORD : Int32 = 22

///|
/// Find the end record (4.3.16): the last one whose comment ends with the file,
/// zeros after it aside, with which some writers fill up their last block.
fn find_directory(bytes : BytesView) -> Directory raise ZipError {
  let n = bytes.length()
  let mut filled = n
  while filled > 0 && bytes[filled - 1] == 0 {
    filled -= 1
  }
  let least = filled - END_RECORD - 0xFFFF
  let first = if least > 0 { least } else { 0 }
  let mut at = if filled - 1 < n - END_RECORD {
    filled - 1
  } else {
    n - END_RECORD
  }
  while at >= first {
    if bytes.clamped_view(start=at) is [.. b"PK\x05\x06", ..] {
      let end = at + END_RECORD + u16(bytes, at + 20)
      if end >= filled && end <= n {
        break
      }
    }
    at -= 1
  }
  if at < first {
    not_a_zip("no end of central directory record")
  }
  let mut disk = number(bytes, at + 4, 2)
  let mut first_disk = number(bytes, at + 6, 2)
  let mut here = number(bytes, at + 8, 2)
  let mut entries = number(bytes, at + 10, 2)
  let mut size = number(bytes, at + 12, 4)
  let mut offset = number(bytes, at + 16, 4)
  let mut end = at
  // A ZIP64 record (4.3.14) before it, by way of its locator (4.3.15), has the
  // numbers that do not fit here.
  if at >= 20 && bytes.clamped_view(start=at - 20) is [.. b"PK\x06\x07", ..] {
    let record = number(bytes, at - 12, 8)
    let room = at - 20 - 56
    if room < 0 ||
      record > room.to_uint64() ||
      number(bytes, at - 16, 4) != 0 ||
      number(bytes, at - 4, 4) > 1 {
      not_a_zip("the ZIP64 locator is wrong")
    }
    let record = record.to_int()
    if !(bytes.clamped_view(start=record) is [.. b"PK\x06\x06", ..]) ||
      number(bytes, record + 4, 8) != (at - 20 - record - 12).to_uint64() {
      not_a_zip("the ZIP64 end of central directory record is wrong")
    }
    let wide = (narrow : UInt64, size : Int32, from : Int32, length : Int32) => {
      let v = number(bytes, record + from, length)
      let full = (1UL << (8 * size)) - 1
      if narrow != full && narrow != v {
        not_a_zip("the two end of central directory records disagree")
      }
      v
    }
    disk = wide(disk, 2, 16, 4)
    first_disk = wide(first_disk, 2, 20, 4)
    here = wide(here, 2, 24, 8)
    entries = wide(entries, 2, 32, 8)
    size = wide(size, 4, 40, 8)
    offset = wide(offset, 4, 48, 8)
    end = record
  }
  if disk != 0 || first_disk != 0 || here != entries {
    not_a_zip("an archive in several files")
  }
  if size > end.to_uint64() || offset != end.to_uint64() - size {
    not_a_zip("the central directory is not where the archive says")
  }
  { start: offset.to_int(), end, entries, }
}

///|
/// The sizes and offset of a header that has all ones for them, from its ZIP64
/// extra field (4.5.3), in this order: size, compressed size, offset.
fn widened(
  extra : BytesView,
  narrow : Array[UInt64],
) -> Array[UInt64] raise ZipError {
  let all_ones = 0xFFFF_FFFFUL
  if !narrow.contains(all_ones) {
    return narrow
  }
  let mut at = 0
  while at + 4 <= extra.length() {
    let size = u16(extra, at + 2)
    let end = at + 4 + size
    if end > extra.length() {
      break
    }
    if u16(extra, at) == 1 {
      let mut from = at + 4
      return narrow.map(v => {
        if v != all_ones {
          return v
        }
        if from + 8 > end {
          not_a_zip("a ZIP64 extra field is too short")
        }
        from += 8
        number(extra, from - 8, 8)
      })
    }
    at = end
  }
  // Four gigabytes less one, as it says.
  narrow
}

///|
/// Read the central directory (4.3.12).
fn read_directory(bytes : BytesView) -> Array[Entry] raise ZipError {
  let directory = find_directory(bytes)
  let entries = []
  let mut at = directory.start
  while at < directory.end {
    let left = directory.end - at
    if left < 46 || !(bytes.clamped_view(start=at) is [.. b"PK\x01\x02", ..]) {
      not_a_zip("the central directory is damaged")
    }
    let made_by = u16(bytes, at + 4) >> 8
    let flags = u16(bytes, at + 8)
    let name_size = u16(bytes, at + 28)
    let extra_size = u16(bytes, at + 30)
    let next = 46 + name_size + extra_size + u16(bytes, at + 32)
    if next > left {
      not_a_zip("the central directory is damaged")
    }
    let extra_at = at + 46 + name_size
    let raw_name = bytes.clamped_view(start=at + 46, end=extra_at)
    let extra = bytes.clamped_view(start=extra_at, end=extra_at + extra_size)
    guard widened(extra, [
        number(bytes, at + 24, 4),
        number(bytes, at + 20, 4),
        number(bytes, at + 42, 4),
      ])
      is [size, compressed_size, header] else {
      not_a_zip("the central directory is damaged")
    }
    let attributes = number(bytes, at + 38, 4)
    entries.push({
      name: decode_name(raw_name, (flags & 0x800) != 0),
      raw_name,
      compression: match u16(bytes, at + 10) {
        0 => Stored
        8 => Deflated
        m => Other(m)
      },
      compressed_size,
      size,
      crc32: number(bytes, at + 16, 4).to_uint(),
      // Encrypted, strongly encrypted, or with a masked local header.
      encrypted: (flags & 0x2041) != 0,
      // Unix and macOS.
      unix_mode: if made_by is (3 | 19) && attributes != 0 {
        Some((attributes >> 16).to_int())
      } else {
        None
      },
      header,
      data: 0,
    })
    at += next
  }
  if entries.length().to_uint64() != directory.entries {
    not_a_zip("the archive does not have the number of entries it says")
  }
  // Every entry's data comes before the directory and none shares a byte with
  // another: archives that expand far more than deflate can count one piece of
  // data for many entries.
  let order = entries.copy()
  order.sort_by((a, b) => a.header.compare(b.header))
  let mut free = 0
  for e in order {
    let room = directory.start - 30
    if room < 0 || e.header > room.to_uint64() {
      not_a_zip("`\{shown(e.name)}` is outside the archive's data")
    }
    let header = e.header.to_int()
    if header < free {
      not_a_zip("`\{shown(e.name)}` overlaps another entry")
    }
    if !(bytes.clamped_view(start=header) is [.. b"PK\x03\x04", ..]) {
      not_a_zip("`\{shown(e.name)}` has no local header")
    }
    let data = header + 30 + u16(bytes, header + 26) + u16(bytes, header + 28)
    if data > directory.start ||
      e.compressed_size > (directory.start - data).to_uint64() {
      not_a_zip("`\{shown(e.name)}` is outside the archive's data")
    }
    e.data = data
    free = data + e.compressed_size.to_int()
  }
  entries
}

///|
/// Read the directory of the archive `bytes`, unpacking nothing. Refused, among
/// others: entries that share data, data outside the archive, a directory other
/// than where and as long as the end record says, archives in several files, and
/// anything before the archive or, but for zeros, after it.
pub fn Archive::open(bytes : BytesView) -> Archive raise ZipError {
  let entries = []
  let places = Map([])
  let mut has_duplicate_names = false
  for e in read_directory(bytes) {
    match places.get(e.name) {
      Some(i) => {
        entries[i] = e
        has_duplicate_names = true
      }
      None => {
        places[e.name] = entries.length()
        entries.push(e)
      }
    }
  }
  { bytes, entries, has_duplicate_names, }
}

///|
fn[T] Entry::bad(self : Entry, why : String) -> T raise ZipError {
  raise NotAZip("\{shown(self.name)}: \{why}")
}

///|
/// The bytes of `entry`, one of this archive's; `EntryTooLarge` if it says it
/// has more than `limit`. Its local header must agree with the directory, and
/// the data must have the size and the checksum they give. The memory used grows
/// with what comes out, not with what is declared.
pub fn Archive::read(
  self : Archive,
  entry : Entry,
  limit : Int32,
) -> Bytes raise ZipError {
  let bytes = self.bytes
  if limit < 0 || entry.size > limit.to_uint64() {
    raise EntryTooLarge(entry=shown(entry.name), limit~)
  }
  if entry.encrypted {
    entry.bad("the entry is encrypted")
  }
  let header = entry.header.to_int()
  let flags = u16(bytes, header + 6)
  let name_end = header + 30 + u16(bytes, header + 26)
  let method_id = match entry.compression {
    Stored => 0
    Deflated => 8
    Other(m) => entry.bad("compression method \{m} is not read")
  }
  if bytes.clamped_view(start=header + 30, end=name_end) != entry.raw_name ||
    u16(bytes, header + 8) != method_id ||
    (flags & 0x2041) != 0 {
    entry.bad("the local header disagrees with the directory")
  }
  // With bit 3 the sizes and the checksum come after the data, and here are
  // zero or right.
  let later = (flags & 8) != 0
  let extra = bytes.clamped_view(start=name_end, end=entry.data)
  guard widened(extra, [
      number(bytes, header + 22, 4),
      number(bytes, header + 18, 4),
    ])
    is [size, compressed_size] else {
    entry.bad("the local header disagrees with the directory")
  }
  let crc = number(bytes, header + 14, 4).to_uint()
  let agrees = (here : UInt64, there : UInt64) => {
    here == there || (later && here == 0)
  }
  if !agrees(size, entry.size) ||
    !agrees(compressed_size, entry.compressed_size) ||
    !agrees(crc.to_uint64(), entry.crc32.to_uint64()) {
    entry.bad("the local header disagrees with the directory")
  }
  let data = bytes.clamped_view(
    start=entry.data,
    end=entry.data + entry.compressed_size.to_int(),
  )
  let size = entry.size.to_int()
  let out = if method_id == 0 {
    data.to_owned()
  } else {
    inflate_sized(data, size) catch {
      OverLimit(_) => entry.bad("the entry size disagrees with its data")
      Corrupt(_) as e => entry.bad(e.to_string())
    }
  }
  if out.length() != size {
    entry.bad("the entry size disagrees with its data")
  }
  if crc32(out) != entry.crc32 {
    entry.bad("the checksum is wrong")
  }
  out
}

///|
/// A name for a message: no control characters, not too long.
fn shown(name : String) -> String {
  let out = StringBuilder()
  let mut n = 0
  for c in name {
    if n < 200 && !c.is_control() {
      out.write_char(c)
      n += 1
    }
  }
  out.to_string()
}

///|
/// The upper half of code page 437, which names are in unless a flag says UTF-8
/// (appendix D).
let code_page_437 : String =
  #|ÇüéâäàåçêëèïîìÄÅÉæÆôöòûùÿÖÜ¢£¥₧ƒáíóúñÑªº¿⌐¬½¼¡«»░▒▓│┤╡╢╖╕╣║╗╝╜╛┐└┴┬├─┼╞╟╚╔╩╦╠═╬╧╨╤╥╙╘╒╓╫╪┘┌█▄▌▐▀αßΓπΣσµτΦΘΩδ∞φε∩≡±≥≤⌠⌡÷≈°∙·√ⁿ²■

///|
fn decode_name(raw : BytesView, is_utf8 : Bool) -> String raise ZipError {
  if is_utf8 {
    return @utf8.decode(raw) catch {
      _ => not_a_zip("an entry's name is not UTF-8, which it says it is")
    }
  }
  let out = StringBuilder()
  for b in raw {
    let c = if b < b'\x80' {
      b.to_char()
    } else {
      // The last of the page is a no-break space.
      code_page_437.get_char(b.to_int() - 0x80).unwrap_or('\u{A0}')
    }
    out.write_char(c)
  }
  out.to_string()
}
