// Ported from the tests of `crates/doc/src/params_import_order.rs`.

///|
fn refs(text : String) -> Array[String] {
  text
  .split(" ")
  .filter(word => !word.is_empty() && word.iter().all(starts_name))
  .map(word => word.to_owned())
  .to_array()
}

///|
test "forward dependencies apply first" {
  debug_inspect(
    order([("a", "b", false), ("b", "1", false)], refs),
    content="Some([1, 0])",
  )
}

///|
test "an overwritten expression does not create a cycle" {
  let rows = [("a", "b", false), ("b", "a", false), ("a", "1", false)]
  debug_inspect(order(rows, refs), content="Some([0, 2, 1])")
}

///|
test "an earlier duplicate never overwrites the final value" {
  let rows = [("a", "c", false), ("a", "5", false), ("c", "7", false)]
  guard! order(rows, refs) is Some(sorted)
  let mut final_a = ""
  for index in sorted {
    if rows[index].0 == "a" {
      final_a = rows[index].1
    }
  }
  assert_eq(final_a, "5")
}

///|
test "text is literal even when it names itself or a number" {
  let mut scanned = false
  let ordered = order([("label", "label", true), ("n", "label", true)], _ => {
    scanned = true
    []
  })
  debug_inspect(ordered, content="Some([0, 1])")
  assert_false(scanned)
}

///|
test "final numeric cycles are rejected" {
  assert_true(order([("a", "b", false), ("b", "a", false)], refs) is None)
  assert_true(order([("a", "a", false)], refs) is None)
}

///|
test "all duplicate rows remain in original order" {
  debug_inspect(
    order([("a", "1", false), ("a", "2", false), ("a", "3", false)], refs),
    content="Some([0, 1, 2])",
  )
}

///|
/// In any list, each row comes once, after the earlier rows of its name and after
/// the last row of every name its own last definition reads; a list without an order
/// has a circle.
test "random lists come in an order that works, or have a circle" {
  let mut seed = 0x9e3779b97f4a7c15UL
  let pick = (n : Int32) => {
    seed = seed ^ (seed << 13)
    seed = seed ^ (seed >> 7)
    seed = seed ^ (seed << 17)
    (seed % n.to_uint64()).to_int()
  }
  let names = ["a", "b", "c", "d", "e", "f", "g"]
  let mut circles = 0
  for _ in 0..<3000 {
    let rows = Array::makei(pick(9), _ => {
      let reads = Array::makei(pick(3), _ => names[pick(7)])
      (names[pick(7)], reads.join(" "), pick(4) == 0)
    })
    let needs = (i : Int32, j : Int32) => {
      let later = rows[i + 1:].any(r => r.0 == rows[i].0)
      let last = !rows[j + 1:].any(r => r.0 == rows[j].0)
      (j < i && rows[j].0 == rows[i].0) ||
      (!later && !rows[i].2 && last && refs(rows[i].1).contains(rows[j].0))
    }
    let n = rows.length()
    match order(rows, refs) {
      Some(ordered) => {
        assert_eq(ordered.length(), n)
        let place = Array::make(n, -1)
        for at, row in ordered {
          assert_eq(place[row], -1)
          place[row] = at
        }
        for i in 0..<n {
          for j in 0..<n {
            assert_true(!needs(i, j) || place[j] < place[i])
          }
        }
      }
      None => {
        circles += 1
        // Taking rows that need nothing left until none is left to take.
        let left = Array::makei(n, i => i)
        while left.search_by(i => !left.any(j => needs(i, j))) is Some(at) {
          left.remove(at) |> ignore
        }
        assert_true(left.length() > 0)
      }
    }
  }
  assert_true(circles > 100)
}
