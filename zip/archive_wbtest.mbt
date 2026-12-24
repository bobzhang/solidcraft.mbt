///|
fn zip_error(f : () -> Unit raise ZipError) -> String {
  try {
    f()
    ""
  } catch {
    e => e.to_string()
  }
}

///|
/// The names and bytes of every entry.
fn contents(zip : BytesView) -> Array[(String, Bytes)] raise ZipError {
  let archive = Archive::open(zip)
  archive.entries.map(e => (e.name, archive.read(e, 1000)))
}

///|
/// `bytes` with `with_` in place of what is at `at`.
fn patched(bytes : Bytes, at : Int32, with_ : Bytes) -> Bytes {
  bytes[:at].to_owned() + with_ + bytes[at + with_.length():].to_owned()
}

///|
/// Where `what` is in `bytes` for the last time.
fn last(bytes : Bytes, what : Bytes) -> Int32 {
  bytes.rev_find(what).unwrap_or(-1)
}

///|
test "archives Python wrote are read" {
  assert_eq(contents(zip_plain), [
    ("a/", b""),
    ("a/text.txt", text),
    ("a/café.txt", b"stored"),
  ])
  let archive = Archive::open(zip_plain)
  let e = archive.entries[1]
  assert_eq(e.compression, Deflated)
  assert_eq(e.size, text.length().to_uint64())
  assert_eq(e.crc32, crc32(text))
  assert_eq(e.unix_mode, Some(0o100644))
  assert_true(archive.entries[0].is_directory() && !e.is_directory())
  assert_true(!archive.has_duplicate_names)
  assert_eq(contents(zip_streamed), [("one.txt", text), ("two.txt", b"two")])
  for wide in [zip_wide_entry, zip_wide_streamed] {
    assert_eq(contents(wide), [("big.txt", text)])
  }
  assert_eq(contents(zip_wide), [("w", b"wide")])
  assert_eq(entry_names(zip_streamed), ["one.txt", "two.txt"])
  // Filled up with zeros, as `bsdtar` does to a pipe.
  for zip in [zip_streamed, zip_wide] {
    assert_eq(contents(zip + Bytes::make(3000, b'\x00')), contents(zip))
  }
}

///|
test "an entry past the limit is not unpacked" {
  let archive = Archive::open(zip_plain)
  assert_eq(
    zip_error(() => archive.read(archive.entries[1], 257) |> ignore),
    "`a/text.txt` unpacks to more than 257 bytes",
  )
}

///|
test "headers that lie are errors" {
  let refuse = (zip : Bytes, why : String) => {
    assert_eq(
      zip_error(() => contents(zip) |> ignore),
      "the file is not a readable .zip (\{why})",
    )
  }
  let zip = zip_streamed
  let end = last(zip, b"PK\x05\x06")
  let second = last(zip, b"PK\x01\x02")
  let first = zip.find(b"PK\x01\x02").unwrap_or(-1)
  let local_two = 0x6E
  assert_true(zip[local_two:].has_prefix(b"PK\x03\x04"))
  refuse(b"", "no end of central directory record")
  refuse(zip + b"!", "no end of central directory record")
  refuse(b"!" + zip, "the central directory is not where the archive says")
  // The end record: another disk, fewer entries here than in all, one too many,
  // a directory too long and one elsewhere.
  refuse(patched(zip, end + 4, b"\x01"), "an archive in several files")
  refuse(patched(zip, end + 8, b"\x01"), "an archive in several files")
  refuse(
    patched(zip, end + 8, b"\x03\x00\x03"),
    "the archive does not have the number of entries it says",
  )
  refuse(
    patched(zip, end + 12, b"\xff\xff"),
    "the central directory is not where the archive says",
  )
  refuse(
    patched(zip, end + 16, b"\x00"),
    "the central directory is not where the archive says",
  )
  // A name that runs past the directory; no record where one should be.
  refuse(patched(zip, second + 28, b"\x08"), "the central directory is damaged")
  refuse(
    patched(zip, second, b"PK\x01\x03"),
    "the central directory is damaged",
  )
  // Two entries with one local header, or one inside another's data.
  refuse(patched(zip, second + 42, b"\x00"), "`two.txt` overlaps another entry")
  refuse(patched(zip, second + 42, b"\x20"), "`two.txt` overlaps another entry")
  refuse(
    patched(zip, second + 42, b"\xff\xff"),
    "`two.txt` is outside the archive's data",
  )
  refuse(
    patched(zip, second + 20, b"\xff"),
    "`two.txt` is outside the archive's data",
  )
  refuse(
    patched(zip, first + 20, b"\xf0"),
    "`one.txt` is outside the archive's data",
  )
  refuse(patched(zip, first + 20, b"\x50"), "`two.txt` overlaps another entry")
  refuse(
    patched(zip, local_two, b"PK\x03\x05"),
    "`two.txt` has no local header",
  )
  // What the two headers say of an entry: its name, method and size.
  let disagree = "the local header disagrees with the directory"
  refuse(patched(zip, local_two + 30, b"T"), "two.txt: \{disagree}")
  refuse(patched(zip, local_two + 8, b"\x08"), "two.txt: \{disagree}")
  refuse(patched(zip, local_two + 22, b"\x04"), "two.txt: \{disagree}")
  refuse(patched(zip, local_two + 6, b"\x09"), "two.txt: \{disagree}")
  refuse(patched(zip, second + 8, b"\x09"), "two.txt: the entry is encrypted")
  refuse(
    patched(zip, second + 10, b"\x0c"),
    "two.txt: compression method 12 is not read",
  )
  // The size, less and more than the data; the checksum; the data.
  let wrong_size = "the entry size disagrees with its data"
  refuse(patched(zip, first + 24, b"\x01"), "one.txt: \{wrong_size}")
  refuse(patched(zip, first + 24, b"\x03"), "one.txt: \{wrong_size}")
  refuse(patched(zip, second + 24, b"\x02"), "two.txt: \{wrong_size}")
  refuse(patched(zip, first + 16, b"\x00"), "one.txt: the checksum is wrong")
  refuse(patched(zip, local_two + 37, b"T"), "two.txt: the checksum is wrong")
  // A name that is not the UTF-8 its flag says.
  let accent = last(zip_plain, b"\xc3\xa9")
  refuse(
    patched(zip_plain, accent, b"\xc3!"),
    "an entry's name is not UTF-8, which it says it is",
  )
  // ZIP64: a locator that points outside, a record cut short, and two end
  // records that disagree.
  let locator = last(zip_wide, b"PK\x06\x07")
  refuse(patched(zip_wide, locator + 8, b"\xff"), "the ZIP64 locator is wrong")
  refuse(
    patched(zip_wide, locator + 8, b"\x10"),
    "the ZIP64 end of central directory record is wrong",
  )
  refuse(
    patched(zip_wide, last(zip_wide, b"PK\x05\x06") + 10, b"\x02\x00"),
    "the two end of central directory records disagree",
  )
}

///|
test "names without the flag are in code page 437" {
  let flag = last(zip_plain, b"PK\x01\x02") + 8
  let plain = patched(zip_plain, flag, b"\x00\x00")
  assert_eq(entry_names(plain)[2], "a/caf├⌐.txt")
  assert_eq(decode_name(b"\x80\xe1\xff", false), "Çß\u{A0}")
}

///|
test "of entries with one name the last counts" {
  let zip = write([("a", b"one"), ("b", b"two"), ("c", b"three")])
  let zip = Bytes::from_array(
    zip.to_array().map(b => if b == b'c' { b'a' } else { b }),
  )
  let archive = Archive::open(zip)
  assert_true(archive.has_duplicate_names)
  assert_eq(contents(zip), [("a", b"three"), ("b", b"two")])
}

///|
test "what is written comes back, and the same every time" {
  let long = Bytes::makei(100_000, i => (i * i / 97 % 251).to_byte())
  let files : Array[(String, BytesView)] = [
    ("folder/", b""),
    ("folder/empty", b""),
    ("folder/text", text),
    ("ünïcode", b"x"),
    ("long", long),
  ]
  let zip = write(files)
  assert_true(zip == write(files))
  let archive = Archive::open(zip)
  assert_eq(archive.entries.length(), files.length())
  for i, e in archive.entries {
    assert_eq(e.name, files[i].0)
    assert_true(archive.read(e, 100_000)[:] == files[i].1)
  }
  assert_true(
    archive.entries.map(e => e.compression)
    is [Stored, Stored, Deflated, Stored, Deflated],
  )
  assert_eq(contents(write([])), [])
  assert_eq(
    zip_error(() => write([("a", b""), ("a", b"")]) |> ignore),
    "the .zip has an unsafe entry `a`: duplicate entry names",
  )
  let crowd = Array::makei(65536, i => (i.to_string(), b""[:]))
  assert_eq(
    zip_error(() => write(crowd) |> ignore),
    "the .zip has more than 65535 entries",
  )
}

///|
test "mutated archives give an error or their entries" {
  let mut state = 7U
  let next = (n : Int32) => {
    state = state * 1103515245U + 12345U
    ((state >> 8) % n.reinterpret_as_uint()).reinterpret_as_int()
  }
  let limits : Limits = {
    max_entries: 10,
    max_entry_bytes: 1000,
    max_total_bytes: 2000,
  }
  let mut read_some = 0
  for good in [zip_plain, zip_streamed, zip_wide_streamed, zip_wide] {
    for n in 0..<good.length() {
      assert_true(zip_error(() => contents(good[:n]) |> ignore) != "")
    }
    for _ in 0..<3000 {
      let bad = good.to_array()
      for _ in 0..<=next(2) {
        bad[next(bad.length())] = match next(3) {
          0 => b'\x00'
          1 => b'\xff'
          _ => next(256).to_byte()
        }
      }
      let bad = Bytes::from_array(bad)
      if zip_error(() => contents(bad) |> ignore) == "" {
        read_some += 1
      }
      zip_error(() => read(bad, limits) |> ignore) |> ignore
    }
  }
  assert_true(read_some > 100)
}

///|
test "an archive with some of its files replaced" {
  let zip = write([("a.txt", skewed), ("b", b"stored"), ("c", b"")])
  let archive = Archive::open(zip)
  guard! archive.entries is [a, b, c]
  let again = archive.rewrite([Same(a), Same(b), Same(c)], 1000)
  assert_eq(again, zip)
  let other = archive.rewrite([Same(c), New("b", b"new"), Same(a)], 1000)
  assert_eq(contents(other), [("c", b""), ("b", b"new"), ("a.txt", skewed)])
  let packed = (zip : Bytes, archive : Archive, entry : Entry) => {
    archive.read(entry, 1000) |> ignore
    zip[entry.data:entry.data + entry.compressed_size.to_int()].to_owned()
  }
  let read = Archive::open(other)
  assert_eq(packed(other, read, read.entries[2]), packed(zip, archive, a))
  inspect(
    zip_error(() => {
      archive.rewrite([Same(a), New("a.txt", b"")], 1000) |> ignore
    }),
    content="the .zip has an unsafe entry `a.txt`: duplicate entry names",
  )
  inspect(
    zip_error(() => archive.rewrite([Same(b)], 5) |> ignore),
    content="`b` unpacks to more than 5 bytes",
  )
  // A damaged file is not taken over.
  let at = last(zip, b"stored")
  let bad = Archive::open(patched(zip, at, b"st0red"))
  assert_true(
    zip_error(() => bad.rewrite([Same(bad.entries[1])], 1000) |> ignore) != "",
  )
}
