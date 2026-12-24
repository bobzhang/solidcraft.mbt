///|
/// The largest archive written: ZIP64 is not, and arrays end here anyway.
const MAX_ARCHIVE : Int32 = 2147483647

///|
/// The most entries of an archive without ZIP64.
const MAX_WRITTEN : Int32 = 65535

///|
/// A `.zip` of `files` (path, bytes), in order, each deflated where that makes
/// it smaller. A path ending in `/` is a folder. The archive is the same every
/// time: all entries have the date 1980-01-01.
///
/// Refused: two files of one name, a name over 65,535 bytes, more than 65,535
/// files, and more bytes than an archive in memory can have.
pub fn write(files : ArrayView[(String, BytesView)]) -> Bytes raise ZipError {
  let writer = Writer::new(files.length())
  for file in files {
    let (path, bytes) = file
    writer.add_new(path, bytes)
  }
  writer.finish()
}

///|
/// A file of an archive that is written from another one.
pub(all) enum Part {
  /// As the other archive has it, its bytes not compressed again.
  Same(Entry)
  /// New, or in place of one: its path and its bytes.
  New(String, BytesView)
}

///|
/// An archive of files of this one and new ones, in this order, as `write` writes
/// it. Every file taken over is unpacked and checked first, as `read` checks it
/// with `limit`, so a damaged one is refused and not passed on.
pub fn Archive::rewrite(
  self : Archive,
  parts : ArrayView[Part],
  limit : Int32,
) -> Bytes raise ZipError {
  let writer = Writer::new(parts.length())
  for part in parts {
    match part {
      Same(entry) => {
        self.read(entry, limit) |> ignore
        let data = self.bytes.clamped_view(
          start=entry.data,
          end=entry.data + entry.compressed_size.to_int(),
        )
        writer.add(entry.name, data.length(), () => {
          method_id: if entry.compression is Stored {
            0
          } else {
            8
          },
          crc: entry.crc32,
          size: entry.size.to_int(),
          data,
        })
      }
      New(path, bytes) => writer.add_new(path, bytes)
    }
  }
  writer.finish()
}

///|
/// A file as an archive keeps it.
priv struct Packed {
  method_id : Int32
  crc : UInt32
  size : Int32
  data : BytesView
}

///|
/// An archive being written.
priv struct Writer {
  out : @buffer.Buffer
  directory : @buffer.Buffer
  seen : Map[String, Unit]
  mut most : Int64
}

///|
fn Writer::new(files : Int32) -> Writer raise ZipError {
  if files > MAX_WRITTEN {
    raise TooManyEntries(MAX_WRITTEN)
  }
  {
    out: @buffer.Buffer(),
    directory: @buffer.Buffer(),
    seen: Map([]),
    most: END_RECORD.to_int64(),
  }
}

///|
fn Writer::add_new(
  self : Writer,
  path : String,
  bytes : BytesView,
) -> Unit raise ZipError {
  let size = bytes.length()
  self.add(path, size, () => {
    let packed = deflate(bytes)
    let crc = crc32(bytes)
    if packed.length() < size {
      { method_id: 8, crc, size, data: packed[:], }
    } else {
      { method_id: 0, crc, size, data: bytes, }
    }
  })
}

///|
/// Add a file whose data has about `room` bytes, at most.
fn Writer::add(
  self : Writer,
  path : String,
  room : Int32,
  pack : () -> Packed,
) -> Unit raise ZipError {
  let name = @utf8.encode(path)
  if name.length() > 0xFFFF {
    raise UnsafeEntry(entry=shown(path), reason="a path that is too long")
  }
  if self.seen.contains(path) {
    raise UnsafeEntry(entry=shown(path), reason="duplicate entry names")
  }
  self.seen[path] = ()
  // More than the headers and a deflate stream of bytes that don't shrink.
  self.most += 1024L +
    2L * name.length().to_int64() +
    room.to_int64() +
    (room / 1024).to_int64()
  if self.most > MAX_ARCHIVE.to_int64() {
    raise TooLarge(limit=MAX_ARCHIVE)
  }
  let { method_id, crc, size, data, } = pack()
  let (out, directory) = (self.out, self.directory)
  let at = out.length()
  // What both headers have: from the version needed to the extra field's size.
  let common = (to : @buffer.Buffer) => {
    write_u16(to, 20)
    // The name is UTF-8, said only where it matters.
    write_u16(to, if path.any(c => c > '\u{7F}') { 0x800 } else { 0 })
    write_u16(to, method_id)
    write_u16(to, 0)
    write_u16(to, (1 << 5) | 1)
    to.write_uint_le(crc)
    to.write_int_le(data.length())
    to.write_int_le(size)
    write_u16(to, name.length())
    write_u16(to, 0)
  }
  out.write_bytesview(b"PK\x03\x04")
  common(out)
  out.write_bytesview(name)
  out.write_bytesview(data)
  directory.write_bytesview(b"PK\x01\x02")
  // Made on Unix, by version 2.0 of the format.
  write_u16(directory, (3 << 8) | 20)
  common(directory)
  // No comment, on the first disk, no internal attributes.
  write_u16(directory, 0)
  write_u16(directory, 0)
  write_u16(directory, 0)
  let mode = if path.has_suffix("/") {
    (0o040755U << 16) | 0x10
  } else {
    0o100644U << 16
  }
  directory.write_uint_le(mode)
  directory.write_int_le(at)
  directory.write_bytesview(name)
}

///|
fn Writer::finish(self : Writer) -> Bytes {
  let (out, directory) = (self.out, self.directory)
  let files = self.seen.length()
  let at = out.length()
  out.write_bytesview(directory.to_bytes())
  out.write_bytesview(b"PK\x05\x06")
  write_u16(out, 0)
  write_u16(out, 0)
  write_u16(out, files)
  write_u16(out, files)
  out.write_int_le(directory.length())
  out.write_int_le(at)
  write_u16(out, 0)
  out.to_bytes()
}

///|
fn write_u16(out : @buffer.Buffer, v : Int32) -> Unit {
  out.write_byte(v.to_byte())
  out.write_byte((v >> 8).to_byte())
}
