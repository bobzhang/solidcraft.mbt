// Ported from SolidCraft's `crates/io/src/safe_zip.rs`, with
// `is_windows_device_name` from its `vfs.rs`: reading an untrusted `.zip` into
// memory, refusing anything that could escape its folder or blow up when
// unpacked.

///|
/// Ceilings for `read`.
#derive(Eq, Debug)
pub(all) struct Limits {
  max_entries : Int32
  max_entry_bytes : Int32
  max_total_bytes : Int32
}

///|
/// One file of the archive, by its `/`-separated relative path.
#derive(Eq, Debug)
pub(all) struct File {
  path : String
  bytes : Bytes
}

///|
/// Whether a file or folder name is one Windows keeps for a device (`NUL`,
/// `com1.txt`, `Con .x`).
pub fn is_windows_device_name(name : StringView) -> Bool {
  let stem = name.before(".").unwrap_or(name).trim_end(chars=" ").to_upper()
  let numbered = (prefix : String) => {
    stem.strip_prefix(prefix) is Some(['0'..<='9' | '¹' | '²' | '³'])
  }
  stem is ("CON" | "PRN" | "AUX" | "NUL" | "CONIN$" | "CONOUT$") ||
  numbered("COM") ||
  numbered("LPT")
}

///|
/// The checked relative path of an entry name: `a/b/c`, never absolute, never
/// `..`, `.` or empty parts, no backslashes, drive letters or control
/// characters. Folder names keep no slash at the end. The error is the reason
/// it is refused.
pub fn checked_path(name : String) -> Result[String, String] {
  let trimmed = match name.strip_suffix("/") {
    Some(rest) => rest
    None => name
  }
  if @utf8.encode(name).length() > 4096 ||
    name.split("/").to_array().length() > 64 {
    return Err("a path that is too long or too deep")
  }
  if name.is_empty() {
    return Err("an empty name")
  }
  if name.has_prefix("/") {
    return Err("an absolute path")
  }
  if name.contains_char('\\') {
    return Err("a backslash in the path")
  }
  if name.any(c => c.is_control()) {
    return Err("a control character in the path")
  }
  for part in trimmed.split("/") {
    if part == ".." {
      return Err("a `..` in the path")
    }
    if part is ("" | ".") {
      return Err("an empty or `.` part in the path")
    }
    if is_windows_device_name(part) {
      return Err("a reserved device name")
    }
    if part.contains_char(':') {
      return Err("a drive letter or stream in the path")
    }
    if part.has_suffix(".") || part.has_suffix(" ") {
      return Err("a trailing dot or space in the path")
    }
  }
  Ok(trimmed.to_owned())
}

///|
/// Letters with a mark, each after its base letter, by the combining mark that
/// spells the two apart.
let marked_letters : Array[(Char, String)] = [
  ('\u{300}', "aàeèiìoòuùеѐиѝ"),
  ('\u{301}', "aácćeéiílĺnńoórŕsśuúyýzźгѓкќ"),
  ('\u{302}', "aâcĉeêgĝhĥiîjĵoôsŝuûwŵyŷ"),
  ('\u{303}', "aãiĩnñoõuũ"),
  ('\u{304}', "aāeēiīoōuū"),
  ('\u{306}', "aăeĕgğiĭoŏuŭийуў"),
  ('\u{307}', "cċeėgġzż"),
  ('\u{308}', "aäeëiïoöuüyÿеёії"),
  ('\u{30A}', "aåuů"),
  ('\u{30B}', "oőuű"),
  ('\u{30C}', "cčdďeělľnňrřsštťzž"),
  ('\u{327}', "cçgģkķlļnņrŗsştţ"),
  ('\u{328}', "aąeęiįuų"),
]

///|
let base_and_mark : Map[Char, (Char, Char)] = {
  let of = Map([])
  for entry in marked_letters {
    let (mark, letters) = entry
    let letters = letters.to_array()
    for i in 0..<(letters.length() / 2) {
      of[letters[2 * i + 1]] = (letters[2 * i], mark)
    }
  }
  of
}

///|
/// The small letter of a Latin, Greek or Cyrillic capital.
fn small(c : Char) -> Char {
  let code = c.to_int()
  let by = match code {
    0x41..<=0x5A => 0x20
    0xD7 | 0x130 | 0x138 | 0x149 | 0x3A2 => 0
    0xC0..<=0xDE | 0x391..<=0x3AB | 0x410..<=0x42F => 0x20
    0x100..<=0x137 | 0x14A..<=0x177 => 1 - code % 2
    0x139..<=0x148 | 0x179..<=0x17E => code % 2
    0x178 => 0xFF - 0x178
    0x400..<=0x40F => 0x50
    _ => 0
  }
  (code + by).to_char().unwrap_or(c)
}

///|
/// A file name as a disk that ignores case and Unicode form compares it: small
/// letters, each apart from its mark. Not all of Unicode: letters of the Latin-1
/// Supplement, Latin Extended-A and basic Cyrillic.
fn name_key(name : StringView) -> String {
  let out = StringBuilder()
  for c in name {
    if c == '\u{130}' {
      // The dotted capital I.
      out.write_string("i\u{307}")
      continue
    }
    let c = small(c)
    match base_and_mark.get(c) {
      Some((base, mark)) => {
        out.write_char(base)
        out.write_char(mark)
      }
      None => out.write_char(c)
    }
  }
  out.to_string()
}

///|
/// The names of one folder. Folders are kept once, rather than a full path for
/// every prefix, which bounds the memory by the names in the archive.
priv struct Name {
  spelling : StringView
  directory : Bool
  mut declared : Bool
  children : Map[String, Name]
}

///|
/// Add a checked path; false when it is there already, in another spelling that
/// some disks take for the same one, or as a file where it is now a folder.
fn add_name(
  names : Map[String, Name],
  path : StringView,
  directory : Bool,
) -> Bool {
  let parts = path.split("/").to_array()
  let mut names = names
  for i, part in parts {
    let last = i == parts.length() - 1
    let is_directory = !last || directory
    let key = name_key(part)
    let node = match names.get(key) {
      Some(node) => node
      None => {
        let node : Name = {
          spelling: part,
          directory: is_directory,
          declared: false,
          children: Map([]),
        }
        names[key] = node
        node
      }
    }
    if node.spelling != part ||
      node.directory != is_directory ||
      (last && node.declared) {
      return false
    }
    if last {
      node.declared = true
    }
    names = node.children
  }
  true
}

///|
/// The entry names of an archive, from its directory only. They are as stored,
/// unchecked: for telling what the archive is, never for unpacking it.
pub fn entry_names(zip : BytesView) -> Array[String] raise ZipError {
  Archive::open(zip).entries.map(e => e.name)
}

///|
/// Every file of `zip`, after the checks above. Folder entries are checked and
/// left out.
pub fn read(zip : BytesView, limits : Limits) -> Array[File] raise ZipError {
  let archive = Archive::open(zip)
  if archive.has_duplicate_names {
    raise UnsafeEntry(entry="", reason="duplicate entry names")
  }
  if archive.entries.length() > limits.max_entries {
    raise TooManyEntries(limits.max_entries)
  }
  // Refuse an advertised bomb before unpacking anything. `Archive::read` holds
  // each entry to the size it declares.
  let most = limits.max_total_bytes.to_uint64()
  let mut advertised = 0UL
  for e in archive.entries {
    if e.size > limits.max_entry_bytes.to_uint64() {
      raise EntryTooLarge(entry=shown(e.name), limit=limits.max_entry_bytes)
    }
    advertised += e.size
    if advertised > most {
      raise TooLarge(limit=limits.max_total_bytes)
    }
  }
  let files = []
  let names = Map([])
  for e in archive.entries {
    let refuse = reason => raise UnsafeEntry(entry=shown(e.name), reason~)
    let path = match checked_path(e.name) {
      Ok(path) => path
      Err(reason) => raise UnsafeEntry(entry=shown(e.name), reason~)
    }
    if e.is_symlink() {
      refuse("a symbolic link")
    }
    // Only regular files and folders: no devices, pipes or sockets.
    if e.unix_mode is Some(mode) &&
      !((mode & 0o170000) is (0 | 0o100000 | 0o040000)) {
      refuse("not a regular file or folder")
    }
    // Compare folders too: `Parts/a` and `parts/b` collide.
    if !add_name(names, path, e.is_directory()) {
      refuse("a duplicate, case-colliding or file/folder path")
    }
    if e.is_directory() && e.size != 0 {
      refuse("a directory with file data")
    }
    let bytes = archive.read(e, limits.max_entry_bytes)
    if !e.is_directory() {
      files.push({ path, bytes, })
    }
  }
  files
}
