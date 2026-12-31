///|
fn told(f : () -> @threads.Thread raise @threads.Unread) -> String {
  let t = f() catch {
    Refused(why) => return why
    NotCovered(why) => return "not covered: \{why}"
  }
  "\{t.designation} \{t.series.name()} \{t.major} \{t.pitch} \{t.starts} \{t.left_hand} \{t.class.unwrap_or("-")}"
}

///|
test "designations" {
  let out = []
  for
    text in [
      "M8", "m8 x 1", "M8x1.25", "M10x0.9", "M16xPh3P1.5", "M8x1-6g-LH", "M8-5g",
      "M8-6g6g", "M5.5", "M8x0", "1/4-20 UNC", "1-1/8-7 unc-2a", "2-4-1/2 UNC", "#10-24 UNC",
      "1/4-20 UNF", "3/4-12 UN", "Tr20x4", "bolt", "", "M16xPh4P1.5",
    ] {
    out.push("\{text}: " + told(() => @threads.read(text)))
  }
  inspect(
    out.join("\n"),
    content=(
      #|M8: M8 ISO metric coarse (M) 8 1.25 1 false -
      #|m8 x 1: M8x1 ISO metric fine (M) 8 1 1 false -
      #|M8x1.25: M8 ISO metric coarse (M) 8 1.25 1 false -
      #|M10x0.9: M10x0.9 ISO metric fine (M) 10 0.9 1 false -
      #|M16xPh3P1.5: M16x1.5 ISO metric fine (M) 16 1.5 2 false -
      #|M8x1-6g-LH: M8x1 ISO metric fine (M) 8 1 1 true 6g
      #|M8-5g: `5g` is not an ISO 965-1 tolerance class: a shaft takes e, f, g or h, such as 6g, 4h or 5g6g (pitch diameter grade 3 to 9, then major diameter grade 4, 6 or 8); a hole takes G or H, such as 6H or 5H6H (grades 4 to 8); a class the same for both diameters is written once (6g, not 6g6g)
      #|M8-6g6g: `6g6g` is not an ISO 965-1 tolerance class: a shaft takes e, f, g or h, such as 6g, 4h or 5g6g (pitch diameter grade 3 to 9, then major diameter grade 4, 6 or 8); a hole takes G or H, such as 6H or 5H6H (grades 4 to 8); a class the same for both diameters is written once (6g, not 6g6g)
      #|M5.5: unknown metric thread `M5.5`: no series of the thread catalogue reads it (such as M8, M8x1, 1/4-20 UNC, Tr20x4, G 1/2 or 1/2-14 NPT)
      #|M8x0: unknown metric thread `M8x0`: no series of the thread catalogue reads it (such as M8, M8x1, 1/4-20 UNC, Tr20x4, G 1/2 or 1/2-14 NPT)
      #|1/4-20 UNC: 1/4-20 UNC UNC 6.35 1.27 1 false -
      #|1-1/8-7 unc-2a: 1 1/8-7 UNC UNC 28.575 3.628571428571428 1 false 2A
      #|2-4-1/2 UNC: 2-4 1/2 UNC UNC 50.8 5.644444444444444 1 false -
      #|#10-24 UNC: #10-24 UNC UNC 4.826 1.0583333333333331 1 false -
      #|1/4-20 UNF: `1/4-20 UNF` names no UNF size: its size and pitch are `1/4-20 UNC`
      #|3/4-12 UN: 3/4-12 UN UN constant pitch 19.049999999999997 2.1166666666666663 1 false -
      #|Tr20x4: not covered: the thread `Tr20x4`
      #|bolt: not covered: the thread `bolt`
      #|: a thread needs a designation
      #|M16xPh4P1.5: `M16xPh4P1.5`: the lead is not 1 to 8 times the pitch
    ),
  )
}

///|
test "sizes that fit" {
  let shaft = (series, d) => {
    told(() => @threads.fit(series, d, internal=false, by_drill=false).unwrap())
  }
  let hole = (series, d, by_drill) => {
    told(() => @threads.fit(series, d, internal=true, by_drill~).unwrap())
  }
  inspect(
    shaft(Coarse, 10.0),
    content=(
      #|M10 ISO metric coarse (M) 10 1.5 1 false -
    ),
  )
  inspect(
    shaft(Coarse, 9.0),
    content=(
      #|M9 ISO metric coarse (M) 9 1.25 1 false -
    ),
  )
  inspect(
    shaft(Coarse, 100.0),
    content=(
      #|M100x6 ISO metric fine (M) 100 6 1 false -
    ),
  )
  inspect(
    shaft(Unc, 6.35),
    content=(
      #|1/4-20 UNC UNC 6.35 1.27 1 false -
    ),
  )
  inspect(
    hole(Coarse, 6.8, false),
    content=(
      #|M8 ISO metric coarse (M) 8 1.25 1 false -
    ),
  )
  inspect(
    hole(Coarse, 12.0, false),
    content=(
      #|M12 ISO metric coarse (M) 12 1.75 1 false -
    ),
  )
  inspect(
    hole(Coarse, 12.0, true),
    content=(
      #|M14 ISO metric coarse (M) 14 2 1 false -
    ),
  )
  inspect(
    hole(Fine, 9.0, false),
    content=(
      #|M9x1 ISO metric fine (M) 9 1 1 false -
    ),
  )
}

///|
/// The limits of M8 that ISO 965-2 prints, by the middle of each, and the class it lacks.
test "classes" {
  let m8 = @threads.read("M8")
  let shaft = m8.modelled_groove(internal=false, Some("6g"))
  inspect(
    2.0 * shaft.crest_r,
    content=(
      #|7.866
    ),
  )
  let hole = m8.modelled_groove(internal=true, Some("6H"))
  inspect(
    2.0 * hole.crest_r,
    content=(
      #|6.7795000000000005
    ),
  )
  let refused = try {
    m8.check_class("6H", internal=false)
    ""
  } catch {
    Refused(why) | NotCovered(why) => why
  }
  inspect(
    refused,
    content=(
      #|`M8` on a shaft takes class 3h4h, 4g, 4h, 5g4g, 5g6g, 5h4h, 5h6h, 6e, 6f, 6g, 6h, 7e6e, 7g6g, 7h6h, 8e, 8g, 9e8e or 9g8g, not 6H; ISO 965-1 class 6H is for an internal thread; this shaft needs e, f, g or h, such as 6g or 5g6g (uppercase for a hole, lowercase for a shaft)
    ),
  )
}

///|
/// A modelled thread takes only the classes listed for its side (`class_named`); others of
/// ISO 965-1 are for a thread that is only noted.
test "a class that isn't listed is not modelled" {
  let m12 = @threads.read("M12")
  m12.check_class("4g6g", internal=false)
  let why = (class : String, internal : Bool) => {
    try {
      m12.modelled_groove(internal~, Some(class)) |> ignore
      "made"
    } catch {
      Refused(why) => why
      NotCovered(why) => "not covered: \{why}"
    }
  }
  assert_eq(why("4g6g", false), "`M12` has no class 4g6g")
  assert_eq(why("5g6g", false), "made")
  assert_eq(why("5H6H", true), "`M12` has no class 5H6H")
  assert_eq(why("5H", true), "made")
}
