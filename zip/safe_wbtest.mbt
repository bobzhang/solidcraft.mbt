// The original's tests, `crates/io/src/safe_zip.rs`.

///|
let limits : Limits = {
  max_entries: 16,
  max_entry_bytes: 1 << 20,
  max_total_bytes: 2 << 20,
}

///|
/// An archive of one file, with these type and permission bits.
fn with_mode(
  name : String,
  mode : Int32,
  bytes : Bytes,
) -> Bytes raise ZipError {
  let zip = write([(name, bytes)])
  let central = last(zip, b"PK\x01\x02")
  patched(
    zip,
    central + 40,
    Bytes::from_array([mode.to_byte(), (mode >> 8).to_byte()]),
  )
}

///|
/// Whether `name` is refused as unsafe.
fn is_unsafe(zip : BytesView) -> Bool {
  try {
    read(zip, limits) |> ignore
    false
  } catch {
    e => e is UnsafeEntry(..)
  }
}

///|
test "reads plain files and skips folders" {
  let files = read(
    write([("a/", b""), ("a/plugin.json", b"{}"), ("a/x.wasm", b"\x00asm")]),
    limits,
  )
  assert_eq(files, [
    { path: "a/plugin.json", bytes: b"{}", },
    { path: "a/x.wasm", bytes: b"\x00asm", },
  ])
}

///|
test "refuses paths that leave the folder" {
  for
    name in [
      "../evil", "a/../../evil", "/etc/passwd", "C:/evil", "a\\..\\evil", "a//b",
      "./a", "a/file:stream", "a/side. ", "NUL.txt", "COM1",
    ] {
    assert_true(is_unsafe(write([(name, b"x")])))
  }
  assert_eq(checked_path("a/../b"), Err("a `..` in the path"))
  assert_eq(checked_path(""), Err("an empty name"))
  assert_eq(checked_path("/"), Err("an absolute path"))
  assert_eq(checked_path("a\u{0}b"), Err("a control character in the path"))
  assert_eq(checked_path("a/b/"), Ok("a/b"))
  assert_eq(checked_path("a/".repeat(63) + "b"), Ok("a/".repeat(63) + "b"))
  for name in ["a/".repeat(64) + "b", "é".repeat(2049)] {
    assert_eq(checked_path(name), Err("a path that is too long or too deep"))
  }
}

///|
/// Windows keeps a device's name for the device whatever else the name holds;
/// names that only look like a device stay ordinary files.
test "refuses every name Windows keeps for a device" {
  for
    name in [
      "CONIN$", "CONOUT$", "COM¹", "COM²", "LPT³", "CON .x", "Com1 .x",
    ] {
    assert_true(is_unsafe(write([(name, b"x")])))
  }
  for
    name in ["CONSOLE", "COM10", "COM", "LPT", "Bracket-CON", "_CON", "v2.NUL"] {
    assert_eq(read(write([(name, b"x")]), limits)[0].path, name)
  }
}

///|
test "refuses links and devices" {
  let link = with_mode("link", 0o120777, b"/etc/passwd")
  assert_eq(
    zip_error(() => read(link, limits) |> ignore),
    "the .zip has an unsafe entry `link`: a symbolic link",
  )
  let device = with_mode("dev", 0o020644, b"")
  assert_eq(
    zip_error(() => read(device, limits) |> ignore),
    "the .zip has an unsafe entry `dev`: not a regular file or folder",
  )
}

///|
test "refuses case collisions and file/folder conflicts" {
  for
    names in [
      ("part.dxf", "PART.dxf"),
      ("a", "a/part.dxf"),
      ("A/x", "a/y"),
      ("\u{e9}.dxf", "e\u{301}.dxf"),
      ("d/\u{c9}.dxf", "d/e\u{301}.dxf"),
      // Not of the original.
      ("Ż", "z\u{307}"),
      ("Йод", "и\u{306}од"),
      ("Ÿ", "ÿ"),
      ("ΔΣ", "δσ"),
    ] {
    assert_true(is_unsafe(write([(names.0, b"one"), (names.1, b"two")])))
  }
  // Names that differ.
  let files = [
    ("é", b"1"[:]),
    ("è", b"2"),
    ("e", b"3"),
    ("ø", b"4"),
    ("x/e", b"5"),
  ]
  assert_eq(read(write(files), limits).length(), 5)
  let zip = write([("a.txt", b"one"), ("b.txt", b"two")])
  let zip = patched(zip, zip.find(b"b.txt").unwrap_or(0), b"a.txt")
  let zip = patched(zip, last(zip, b"b.txt"), b"a.txt")
  // Duplicate names.
  assert_true(is_unsafe(zip))
}

///|
test "counts inflated bytes against the caps" {
  let bomb = write([("zeros", Bytes::make((1 << 20) + 1, b'\x00'))])
  assert_true(bomb.length() < 64 << 10)
  assert_eq(
    zip_error(() => read(bomb, limits) |> ignore),
    "`zeros` unpacks to more than 1048576 bytes",
  )
  let half = Bytes::make(900 << 10, b'\x00')
  let many = write([("a", half), ("b", half), ("c", half)])
  assert_eq(
    zip_error(() => read(many, limits) |> ignore),
    "the .zip unpacks to more than 2097152 bytes",
  )
  let crowded = write(Array::makei(17, i => ("f\{i}", b""[:])))
  assert_eq(
    zip_error(() => read(crowded, limits) |> ignore),
    "the .zip has more than 16 entries",
  )
  assert_true(
    zip_error(() => read(b"not a zip", limits) |> ignore).has_prefix(
      "the file is not a readable .zip",
    ),
  )
  assert_true(is_unsafe(write([("folder/", b"hidden data")])))
  let folder = write([("folder/", b"")])
  let corrupt = patched(
    folder,
    last(folder, b"PK\x01\x02") + 16,
    b"\x01\x00\x00\x00",
  )
  assert_true(
    zip_error(() => read(corrupt, limits) |> ignore).has_prefix(
      "the file is not a readable .zip",
    ),
  )
  // A header that says less than the data holds stops there.
  let lying = patched(bomb, last(bomb, b"PK\x01\x02") + 24, b"\x10\x00\x00\x00")
  let lying = patched(lying, 22, b"\x10\x00\x00\x00")
  assert_eq(
    zip_error(() => read(lying, limits) |> ignore),
    "the file is not a readable .zip (zeros: the entry size disagrees with its data)",
  )
}
