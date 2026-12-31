// A board's files as one: a zip, or files picked together. Which layer each is comes from what it
// says about itself, then from the job file (`.gbrjob`), then from its name. Ported from
// `crates/io/src/gerber_set.rs`.

///|
/// The most files of a zip, and the most bytes of all of them together.
const MAX_FILES : Int32 = 256

///|
const MAX_ALL_BYTES : Int32 = 134_217_728

///|
/// What a file of a board is.
#derive(Eq, @debug.Debug)
pub(all) enum Role {
  Outline
  Drill
  TopCopper
  BottomCopper
  TopMask
  BottomMask
  TopSilk
  BottomSilk
  /// A file that isn't used: solder paste, copper inside the board, drawings.
  Other
}

///|
/// The name of a role in SolidCraft's commands.
pub fn Role::key(self : Role) -> String {
  match self {
    Outline => "outline"
    Drill => "drill"
    TopCopper => "top_copper"
    BottomCopper => "bottom_copper"
    TopMask => "top_mask"
    BottomMask => "bottom_mask"
    TopSilk => "top_silk"
    BottomSilk => "bottom_silk"
    Other => "other"
  }
}

///|
/// A Gerber or drill file.
pub struct BoardFile {
  /// Its name, with its folders in a zip.
  name : String
  mut role : Role
  text : String
}

///|
/// The files of a board.
pub struct BoardFiles {
  /// The zip's name without its ending, or what the caller gives.
  name : String
  files : Array[BoardFile]
  /// What the job file says of the board's thickness in mm, and of its finish.
  mut thickness : Double?
  mut finish : String?
  said : Array[String]
}

///|
/// The endings that a board's files have.
let endings : Array[String] = [
  "zip", "gbr", "ger", "pho", "art", "gtl", "gbl", "gts", "gbs", "gto", "gbo", "gko",
  "gm1", "gml", "cmp", "sol", "stc", "sts", "plc", "pls", "dim", "drl", "xln", "exc",
  "txt", "gbrjob",
]

///|
/// The endings to pick a board's files by.
pub fn file_endings() -> Array[String] {
  endings.copy()
}

///|
/// The first file of a role.
pub fn BoardFiles::with_role(self : BoardFiles, role : Role) -> BoardFile? {
  self.files.iter().find_first(f => f.role == role)
}

///|
/// The name alone, in small letters.
fn base_of(name : String) -> String {
  let mut start = 0
  for i in 0..<name.length() {
    if name[i] is ('/' | '\\') {
      start = i + 1
    }
  }
  name[start:].to_owned().to_lower()
}

///|
fn ending_of(name : String) -> String {
  let base = base_of(name)
  match base.rev_find(".") {
    Some(at) => base[at + 1:].to_owned()
    None => ""
  }
}

///|
/// The files of a zip. Those that are too large are left out and named.
pub fn read_zip(bytes : BytesView, name : String) -> BoardFiles raise Refused {
  let zip = @zip.Archive::open(bytes) catch {
    e => refuse("not a zip that can be read: \{e}")
  }
  if zip.entries.length() > MAX_FILES {
    refuse("the zip holds more than \{MAX_FILES} files")
  }
  let files = []
  let large = []
  let mut total = 0
  for entry in zip.entries {
    // Zips made on a Mac have a second file with each file's settings.
    if entry.is_directory() ||
      entry.is_symlink() ||
      entry.name.has_prefix("__MACOSX/") ||
      base_of(entry.name).has_prefix("._") {
      continue
    }
    let data = zip.read(entry, MAX_BYTES) catch {
      EntryTooLarge(..) => {
        if endings.contains(ending_of(entry.name)) {
          large.push(entry.name)
        }
        continue
      }
      e => refuse("`\{clip(entry.name, 100)}` can't be read from the zip: \{e}")
    }
    if data.length() > MAX_ALL_BYTES - total {
      refuse("the zip's files are too large")
    }
    total += data.length()
    files.push((entry.name, data))
  }
  let stem = match name.rev_find(".") {
    Some(at) if at > 0 => name[:at].to_owned()
    _ => name
  }
  let board = sorted_out(files, stem)
  if !large.is_empty() {
    board.said.push(left_out(large))
  }
  board
}

///|
/// Files that were picked together, by their names.
pub fn read_files(
  files : Array[(String, Bytes)],
  name : String,
) -> BoardFiles raise Refused {
  let kept = []
  let large = []
  let mut total = 0
  for file in files {
    if file.1.length() > MAX_BYTES {
      if endings.contains(ending_of(file.0)) {
        large.push(file.0)
      }
      continue
    }
    if !(ending_of(file.0) == "gbrjob" ||
      is_kicad(file.0) ||
      kind_of(file.1) is Some(_)) {
      continue
    }
    if kept.length() >= MAX_FILES {
      refuse("a board has \{MAX_FILES} files at most")
    }
    if file.1.length() > MAX_ALL_BYTES - total {
      refuse("the board's files are too large together")
    }
    total += file.1.length()
    kept.push(file)
  }
  let board = sorted_out(kept, name)
  if !large.is_empty() {
    board.said.push(left_out(large))
  }
  board
}

///|
fn left_out(files : Array[String]) -> String {
  let shown = files.iter().take(3).map(f => clip(f, 100)).to_array().join(", ")
  "\{files.length()} board file(s) larger than \{MAX_BYTES / 1048576} MB were left out: \{shown}\{if files.length() > 3 { ", ..." } else { "" }}"
}

///|
/// Whether a file is a board of KiCad, which isn't a set of files to make it from.
pub fn is_kicad(name : String) -> Bool {
  ending_of(name) is ("kicad_pcb" | "kicad_pro")
}

///|
/// What each file is.
fn sorted_out(
  files : Array[(String, Bytes)],
  name : String,
) -> BoardFiles raise Refused {
  let board : BoardFiles = {
    name,
    files: [],
    thickness: None,
    finish: None,
    said: [],
  }
  let given : Map[String, Role] = Map([])
  let mut jobs = 0
  for file in files {
    if ending_of(file.0) == "gbrjob" {
      let job = @json.parse(@utf8.decode_lossy(file.1)) catch { _ => continue }
      jobs += 1
      board.job(job, given, first=jobs == 1)
    }
  }
  for file in files {
    if ending_of(file.0) == "gbrjob" {
      continue
    }
    guard kind_of(file.1) is Some(kind) else { continue }
    let base = base_of(file.0)
    let role = match kind {
      Excellon => Role::Drill
      Gerber(Some(role)) => role
      Gerber(None) => given.get(base).unwrap_or_else(() => role_of(base))
    }
    board.files.push({ name: file.0, role, text: @utf8.decode_lossy(file.1), })
  }
  if board.files.is_empty() &&
    files.iter().find_first(f => is_kicad(f.0)) is Some(file) {
    refuse(
      "`\{clip(file.0, 100)}` is a KiCad board, which can't be read here yet. In KiCad, plot its fabrication files (Gerber and drill files) and insert those.",
    )
  }
  // A layer is one file.
  for
    role in [
      Role::Outline,
      TopCopper,
      BottomCopper,
      TopMask,
      BottomMask,
      TopSilk,
      BottomSilk,
    ] {
    let mut first : String? = None
    for file in board.files {
      if file.role != role {
        continue
      }
      match first {
        None => first = Some(file.name)
        Some(first) => {
          board.said.push(
            "\{first} and \{file.name} both look like the \{role.key().replace(old="_", new=" ")} layer; \{first} is used",
          )
          file.role = Other
        }
      }
    }
  }
  board
}

///|
/// The thickness and finish of a job file, and the layers of the files it names.
fn BoardFiles::job(
  self : BoardFiles,
  job : Json,
  given : Map[String, Role],
  first~ : Bool,
) -> Unit {
  if first && job is { "GeneralSpecs": Object(specs), .. } {
    if specs.get("BoardThickness") is Some(Number(t, ..)) &&
      t.is_finite() &&
      t > 0.0 &&
      t <= 20.0 {
      self.thickness = Some(t)
    }
    if specs.get("Finish") is Some(String(finish)) {
      self.finish = Some(finish.iter().take(64).collect() |> String::from_array)
    }
  }
  if job is { "FilesAttributes": Array(files), .. } {
    for file in files.iter().take(MAX_FILES) {
      if file is { "Path": String(path), "FileFunction": String(function), .. } {
        let base = base_of(path)
        if !given.contains(base) {
          given[base] = function_role(function)
        }
      }
    }
  }
}

///|
/// What a job file's finish is among those a board is drawn with: `enig` for gold, `hasl` for tin.
pub fn BoardFiles::known_finish(self : BoardFiles) -> String? {
  guard self.finish is Some(finish) else { return None }
  let finish = finish.to_lower()
  if finish.contains("enig") || finish.contains("gold") {
    Some("enig")
  } else if finish.contains("hal") || finish.contains("hasl") {
    Some("hasl")
  } else {
    None
  }
}

///|
priv enum Kind {
  Excellon
  /// The layer it says it is.
  Gerber(Role?)
}

///|
/// What a file is by its first characters. None: neither a Gerber nor a drill file.
fn kind_of(bytes : Bytes) -> Kind? {
  if bytes.iter().any(b => b == 0) {
    return None
  }
  let most = 32768
  let head = @utf8.decode_lossy(
    if bytes.length() > most {
      bytes[:most]
    } else {
      bytes[:]
    },
  )
  let head : String = head.iter().take(8192).collect() |> String::from_array
  let lines = head
    .split("\n")
    .map(l => if l.has_suffix("\r") { l[:l.length() - 1] } else { l })
    .to_array()
  // First, as drill files can have a Gerber's attributes in their comments.
  if lines.any(l => l.trim() == "M48") {
    return Some(Excellon)
  }
  for line in lines {
    if halves(line.to_owned(), "TF.FileFunction,") is Some((_, function)) {
      let function = match halves(function, "*") {
        Some((function, _)) => function
        None => function
      }
      return Some(Gerber(Some(function_role(function.trim().to_owned()))))
    }
  }
  if head.contains("%FS") || head.contains("%MO") || head.contains("%ADD") {
    Some(Gerber(None))
  } else {
    None
  }
}

///|
/// The role of `Copper,L1,Top` or `Profile,NP`.
fn function_role(function : String) -> Role {
  let parts = function.split(",").map(p => p.trim().to_owned()).to_array()
  match parts {
    ["Profile", ..] => Outline
    ["Copper", _, "Top", ..] => TopCopper
    ["Copper", _, "Bot", ..] => BottomCopper
    ["Soldermask" | "SolderMask", "Top", ..] => TopMask
    ["Soldermask" | "SolderMask", "Bot", ..] => BottomMask
    ["Legend", "Top", ..] => TopSilk
    ["Legend", "Bot", ..] => BottomSilk
    _ => Other
  }
}

///|
/// The words in file names that say a layer, those that say none first.
let name_words : Array[(Role, Array[String])] = [
  (
    Other,
    [
      "paste", "inner", "in1cu", "in2cu", "fab", "courtyard", "drawing", "comment",
      "assembly",
    ],
  ),
  (Outline, ["edgecuts", "boardoutline", "outline", "profile"]),
  (TopMask, ["fmask", "topsoldermask", "topmask", "soldermasktop", "masktop"]),
  (
    BottomMask,
    [
      "bmask", "bottomsoldermask", "bottommask", "soldermaskbottom", "maskbottom",
    ],
  ),
  (
    TopSilk,
    ["fsilk", "topsilk", "silktop", "topoverlay", "legendtop", "toplegend"],
  ),
  (
    BottomSilk,
    [
      "bsilk", "bottomsilk", "silkbottom", "bottomoverlay", "legendbottom", "bottomlegend",
    ],
  ),
  (TopCopper, ["fcu", "toplayer", "topcopper", "coppertop"]),
  (BottomCopper, ["bcu", "bottomlayer", "bottomcopper", "copperbottom"]),
]

///|
/// The role that a file's name gives.
fn role_of(base : String) -> Role {
  match ending_of(base) {
    "gtl" | "cmp" => return TopCopper
    "gbl" | "sol" => return BottomCopper
    "gts" | "stc" => return TopMask
    "gbs" | "sts" => return BottomMask
    "gto" | "plc" => return TopSilk
    "gbo" | "pls" => return BottomSilk
    "gko" | "gm1" | "gml" | "dim" => return Outline
    _ => ()
  }
  let plain = base
    .iter()
    .filter(c => c.is_ascii_alphabetic() || c.is_ascii_digit())
    .collect()
    |> String::from_array
  for one in name_words {
    if one.1.any(w => plain.contains(w)) {
      return one.0
    }
  }
  Other
}
