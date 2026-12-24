///|
/// Seven steps, by their ids, in folders written as in files.
fn seven(folders : String, more~ : String = "") -> @design.Design raise {
  let features = [1, 2, 3, 4, 5, 6, 7]
    .map(id => {
      let used = if id == 6 { ",\"features\":[3]" } else { "" }
      "{\"id\":\{id},\"name\":\"Step\{id}\",\"type\":\"pattern\"\{used}}"
    })
    .join(",")
  @design.Design::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":100,\"features\":[\{features}],\"timeline_groups\":[\{folders}]\{more}}",
    ),
  )
}

///|
const TWO = "{\"id\":20,\"name\":\"Plate\",\"parent\":null,\"features\":[1,2]},{\"id\":21,\"name\":\"Rest\",\"parent\":null,\"features\":[3,5,4]}"

///|
const NESTED = "{\"id\":20,\"name\":\"All\",\"parent\":null,\"features\":[1]},{\"id\":21,\"name\":\"In\",\"parent\":20,\"features\":[2,3]},{\"id\":22,\"name\":\"Deep\",\"parent\":21,\"features\":[4]}"

///|
/// The order and the folders in one line.
fn line(history : @design.History) -> String {
  let ids = (list : Array[UInt64]) => list.map(id => id.to_string()).join(" ")
  let folders = history.folders.map(f => {
    let parent = if f.parent is Some(p) { " in \{p}" } else { "" }
    "\{f.id} \{f.name}\{parent}: \{ids(f.features)}"
  })
  [ids(history.order), ..folders].join("; ")
}

///|
/// What `change` makes of the design, saved and opened again, or why not.
fn after(
  folders : String,
  change : (@design.History) -> Unit raise @design.DesignError,
) -> String raise {
  let design = seven(folders)
  let history = design.history()
  change(history) catch {
    Invalid(why) => return why
  }
  design.take_history(history)
  line(@design.Design::open(design.save()).history())
}

///|
/// The orders and the refusals are SolidCraft's (0.70.0) for the same designs.
test "features move to a place, before and after others" {
  inspect(
    after("", h => h.reorder(7, Position(0)) |> ignore),
    content="7 1 2 3 4 5 6",
  )
  inspect(
    after("", h => h.reorder(1, Position(99)) |> ignore),
    content="2 3 4 5 6 7 1",
  )
  inspect(
    after("", h => h.reorder(2, After(4)) |> ignore),
    content="1 3 4 2 5 6 7",
  )
  inspect(
    after("", h => h.reorder(6, Before(2)) |> ignore),
    content="1 6 2 3 4 5 7",
  )
  inspect(
    after("", h => h.reorder(6, Before(6)) |> ignore),
    content="`before` names Step6, which this call moves: name a feature that stays in place",
  )
  inspect(
    after("", h => h.reorder(9, Position(1)) |> ignore),
    content="no feature `9`",
  )
  inspect(
    after("", h => h.reorder_many([7, 3], Position(1))),
    content="1 3 7 2 4 5 6",
  )
  inspect(
    after("", h => h.reorder_many([1, 2], Position(7))),
    content="3 4 5 6 7 1 2",
  )
}

///|
test "a folder stays in one piece" {
  inspect(
    after(TWO, h => h.reorder(1, Position(3)) |> ignore),
    content="timeline folder `Rest` must contain one contiguous run of features",
  )
  inspect(
    after(TWO, h => h.reorder(1, Position(1)) |> ignore),
    content="2 1 3 4 5 6 7; 20 Plate: 2 1; 21 Rest: 3 4 5",
  )
  inspect(
    after(TWO, h => h.move_many([6], [], Some(20), Position(1))),
    content="1 6 2 3 4 5 7; 20 Plate: 1 6 2; 21 Rest: 3 4 5",
  )
  inspect(
    after(TWO, h => h.move_many([], [21], None, Position(0))),
    content="3 4 5 1 2 6 7; 20 Plate: 1 2; 21 Rest: 3 4 5",
  )
  inspect(
    after(NESTED, h => h.move_many([], [20], Some(22), Position(0))),
    content="a folder cannot be moved into itself or one of its descendants",
  )
}

///|
test "folders are made, renamed and taken away" {
  inspect(
    after("", h => h.group([2, 3], [], [], name="  My folder ") |> ignore),
    content="1 2 3 4 5 6 7; 100 My folder: 2 3",
  )
  inspect(
    after("", h => h.group([1, 3], [], []) |> ignore),
    content="timeline folder `Folder1` must contain one contiguous run of features",
  )
  inspect(
    after(TWO, h => h.group([6], [], [20, 21], name="Both") |> ignore),
    content="1 2 3 4 5 6 7; 20 Plate in 100: 1 2; 21 Rest in 100: 3 4 5; 100 Both: 6",
  )
  // Inside the folder that has them all already.
  inspect(
    after(TWO, h => h.group([4, 5], [], []) |> ignore),
    content="1 2 3 4 5 6 7; 20 Plate: 1 2; 21 Rest: 3; 100 Folder3 in 21: 4 5",
  )
  inspect(
    after(TWO, h => h.group([4], [], [], place=Top) |> ignore),
    content="grouping these features would split timeline folder `Rest`: it would keep features on both sides of them. Make the new folder inside `Rest` instead (`parent`: 21)",
  )
  inspect(
    after(TWO, h => h.group([1], [], [], name="x".repeat(129)) |> ignore),
    content="`name` must be 1…128 characters",
  )
  inspect(
    after(NESTED, h => h.ungroup([21])),
    content="1 2 3 4 5 6 7; 20 All: 1 2 3; 22 Deep in 20: 4",
  )
  inspect(after(TWO, h => h.ungroup([20, 21])), content="1 2 3 4 5 6 7")
  inspect(after(TWO, h => h.ungroup([99])), content="no timeline folder 99")
  inspect(
    after(TWO, h => h.rename_folder(20, " New ")),
    content="1 2 3 4 5 6 7; 20 New: 1 2; 21 Rest: 3 5 4",
  )
  inspect(
    after(TWO, h => h.rename_folder(20, "  ")),
    content="`name` must be 1…128 characters",
  )
}

///|
test "features that leave a folder from its middle go right after it" {
  inspect(
    after(TWO, h => h.move_to_folder([4], [], [], None) |> ignore),
    content="1 2 3 5 4 6 7; 20 Plate: 1 2; 21 Rest: 3 5",
  )
  inspect(
    after(TWO, h => h.move_to_folder([3], [], [], Some(20)) |> ignore),
    content="1 2 3 4 5 6 7; 20 Plate: 1 2 3; 21 Rest: 4 5",
  )
  inspect(
    after(TWO, h => h.move_to_folder([6], [], [], Some(20)) |> ignore),
    content="timeline folder `Plate` must contain one contiguous run of features",
  )
  let design = seven(TWO, more=",\"marker\":4")
  let history = design.history()
  let why = try {
    history.move_to_folder([4], [], [], None) |> ignore
    ""
  } catch {
    Invalid(why) => why
  }
  inspect(
    why,
    content="moving `Step4` out of timeline folder `Rest` would put it after the history marker, which rolls it back: move the history marker past the folder first",
  )
}

///|
test "what comes before what it uses is told" {
  let design = seven("")
  let history = design.history()
  history.reorder(3, Position(6)) |> ignore
  debug_inspect(
    design.ahead_of_used(history),
    content=(
      #|[(6, ["Step3"])]
    ),
  )
}

///|
test "the columns of a folder that is taken away go" {
  let design = seven(
    TWO,
    more=",\"configs\":{\"active\":\"A\",\"columns\":[{\"suppress_folder\":20},{\"suppress\":3}],\"rows\":[{\"name\":\"A\",\"cells\":[\"1\",\"0\"]}]}",
  )
  let history = design.history()
  history.ungroup([20])
  design.take_history(history)
  guard @json.parse(@utf8.decode(design.save()))
    is Object({ "configs": configs, .. }) else {
    fail("no configurations")
  }
  json_inspect(configs, content={
    "active": "A",
    "columns": [{ "suppress": 3 }],
    "rows": [{ "name": "A", "cells": ["0"] }],
  })
}
