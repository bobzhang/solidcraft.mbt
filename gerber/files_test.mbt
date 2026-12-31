// A board's files. Ported from `crates/io/src/gerber_set_tests.rs`.

///|
let layer : String = "%FSLAX46Y46*%\n%MOMM*%\n%ADD10C,0.1*%\nD10*\nX0Y0D02*\nX1000000Y0D01*\nM02*\n"

///|
let holes : String = "M48\nMETRIC\nT1C0.8\n%\nT1\nX1.0Y1.0\nM30\n"

///|
fn set(files : Array[(String, String)]) -> @gerber.BoardFiles raise {
  @gerber.read_files(files.map(f => (f.0, @utf8.encode(f.1))), "board")
}

///|
fn roles(s : @gerber.BoardFiles) -> Array[String] {
  s.files.map(f => "\{f.name}: \{f.role.key()}")
}

///|
test "names give the layers" {
  json_inspect(
    [
      "board-F_Cu.gbr", "board-B_Cu.gbr", "board-F_Mask.gbr", "board-B_Silkscreen.gbr",
      "board-Edge_Cuts.gbr", "board-F_Paste.gbr", "board-In1_Cu.gbr", "Gerber_TopSolderMaskLayer.GTS",
      "Gerber_BoardOutlineLayer.GKO", "Gerber_BottomSilkscreenLayer.GBO", "board.GTL",
      "board.GM1", "board.cmp", "board.sts", "notes.gbr",
    ].map(name => roles(set([(name, layer)]))[0]),
    content=[
      "board-F_Cu.gbr: top_copper", "board-B_Cu.gbr: bottom_copper", "board-F_Mask.gbr: top_mask",
      "board-B_Silkscreen.gbr: bottom_silk", "board-Edge_Cuts.gbr: outline", "board-F_Paste.gbr: other",
      "board-In1_Cu.gbr: other", "Gerber_TopSolderMaskLayer.GTS: top_mask", "Gerber_BoardOutlineLayer.GKO: outline",
      "Gerber_BottomSilkscreenLayer.GBO: bottom_silk", "board.GTL: top_copper", "board.GM1: outline",
      "board.cmp: top_copper", "board.sts: bottom_mask", "notes.gbr: other",
    ],
  )
  assert_eq(@gerber.file_endings().length(), 26)
}

///|
test "what a file says of itself wins over its name" {
  let s = set([
    ("a-B_Cu.gbr", "%TF.FileFunction,Copper,L1,Top*%\n\{layer}"),
    ("odd.gbr", "G04 #@! TF.FileFunction,Profile,NP*\n\{layer}"),
    ("holes.txt", holes),
    ("readme.txt", "hello"),
    ("x.pdf", "%PDF\u{0}"),
    // A drill file has a Gerber's attributes in its comments.
    ("board-PTH.drl", "M48\n; #@! TF.FileFunction,Plated,1,2,PTH\n\{holes[4:]}"),
    (
      "b.gbr",
      "%TF.FileFunction,Soldermask,Bot*%%TF.FilePolarity,Negative*%\{layer}",
    ),
    (
      "c.gbr", "G04 #@! TF.FileFunction,Legend,Top*%FSLAX46Y46*%%MOMM*%\nD10*\nM02*\n",
    ),
  ])
  json_inspect(roles(s), content=[
    "a-B_Cu.gbr: top_copper", "odd.gbr: outline", "holes.txt: drill", "board-PTH.drl: drill",
    "b.gbr: bottom_mask", "c.gbr: top_silk",
  ])
}

///|
test "the job file names layers and gives the thickness and finish" {
  let s = set([
    (
      "board-job.gbrjob", "{\"GeneralSpecs\": {\"BoardThickness\": 0.8, \"Finish\": \"ENIG\"}, \"FilesAttributes\": [{\"Path\": \"x1.gbr\", \"FileFunction\": \"SolderMask,Bot\"}, {\"Path\": \"x2.gbr\", \"FileFunction\": \"Profile\"}]}",
    ),
    ("x1.gbr", layer),
    ("x2.gbr", layer),
  ])
  json_inspect(roles(s), content=["x1.gbr: bottom_mask", "x2.gbr: outline"])
  assert_eq(
    (s.thickness, s.finish, s.known_finish()),
    (Some(0.8), Some("ENIG"), Some("enig")),
  )
}

///|
test "a layer is one file" {
  let s = set([
    ("a.GTL", layer),
    ("b-F_Cu.gbr", layer),
    ("c.drl", holes),
    ("d.drl", holes),
  ])
  json_inspect(roles(s), content=[
    "a.GTL: top_copper", "b-F_Cu.gbr: other", "c.drl: drill", "d.drl: drill",
  ])
  json_inspect(s.said, content=[
    "a.GTL and b-F_Cu.gbr both look like the top copper layer; a.GTL is used",
  ])
}

///|
test "a zip" {
  let zip = @zip.write([
    ("gerber/board.GKO", @utf8.encode(layer)),
    ("gerber/board.DRL", @utf8.encode(holes)),
    ("__MACOSX/gerber/._board.GKO", @utf8.encode(layer)),
  ])
  let s = @gerber.read_zip(zip, "b.zip")
  assert_eq(s.name, "b")
  json_inspect(roles(s), content=[
    "gerber/board.GKO: outline", "gerber/board.DRL: drill",
  ])
  // Cut off or damaged anywhere it is refused, or what is whole is read.
  for cut in 0..<zip.length() {
    (@gerber.read_zip(zip[:cut], "b.zip") |> ignore) catch {
      Refused(_) => ()
    }
    let damaged = Bytes::makei(zip.length(), i => {
      if i == cut {
        zip[i] ^ b'\x55'
      } else {
        zip[i]
      }
    })
    (@gerber.read_zip(damaged, "b.zip") |> ignore) catch {
      Refused(_) => ()
    }
  }
}

///|
test "a zip with too many files, or no zip" {
  let refusal = (bytes : Bytes) => {
    try @gerber.read_zip(bytes, "b.zip") catch {
      e => e.message()
    } noraise {
      _ => "read"
    }
  }
  assert_true(refusal(b"PK\x03\x04garbage").has_prefix("not a zip that can"))
  assert_true(refusal(b"").has_prefix("not a zip that can"))
  let nothing : BytesView = b""
  let many = @zip.write(Array::makei(257, i => ("\{i}.gbr", nothing)))
  assert_eq(refusal(many), "the zip holds more than 256 files")
}

///|
test "a damaged job file and files that are no text are left out" {
  let s = set([
    (
      "a.gbrjob", "{\"GeneralSpecs\": {\"BoardThickness\": -1, \"Finish\": 7}, \"FilesAttributes\": 3}",
    ),
    ("c.gbrjob", "{"),
    ("b.gbr", "%FS\u{0}"),
  ])
  assert_true(s.files.is_empty() && s.thickness is None && s.finish is None)
}

///|
test "a KiCad board is refused in words" {
  let board = "(kicad_pcb (general (thickness 2)))"
  let said = try set([("amp.kicad_pcb", board)]) catch {
    @gerber.Refused(why) => why
    _ => "?"
  } noraise {
    _ => "read"
  }
  inspect(
    said,
    content=(
      #|`amp.kicad_pcb` is a KiCad board, which can't be read here yet. In KiCad, plot its fabrication files (Gerber and drill files) and insert those.
    ),
  )
  assert_eq(roles(set([("amp.kicad_pcb", board), ("amp.gko", layer)])), [
    "amp.gko: outline",
  ])
}
