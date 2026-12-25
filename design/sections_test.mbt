///|
fn cut(id : UInt64, z : Double) -> @design.SectionPlane {
  {
    id,
    origin: @values.vec3(0.0, 0.0, z),
    normal: @values.vec3(0.0, 0.0, 1.0),
    hidden: false,
    slice: None,
  }
}

///|
test "sections are kept, renamed and deleted by name" {
  let design = @design.Design::open(
    b"{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":2,\"params\":[],\"features\":[]}",
  )
  let names = () => design.saved_sections().map(s => s.name)
  assert_eq(names(), [])
  let half : @design.SavedSection = {
    name: " Half ",
    planes: [cut(1, 5.0)],
    hatch: true,
  }
  design.save_section(half)
  let slab = { ..cut(2, 7.5), hidden: true, slice: Some(2.0), }
  design.save_section({
    name: "Both",
    planes: [cut(1, 5.0), slab],
    hatch: false,
  })
  assert_eq(names(), ["Half", "Both"])
  // One of the same name is replaced where it stands.
  design.save_section({ ..half, planes: [cut(1, 6.0)], })
  assert_eq(names(), ["Half", "Both"])
  // It is written into the file and read back.
  let again = @design.Design::open(design.save())
  let sections = again.saved_sections()
  assert_eq(sections[0], { name: "Half", planes: [cut(1, 6.0)], hatch: true, })
  assert_eq(sections[1].planes[1], slab)
  design.rename_section("Both", "Slab")
  assert_eq(names(), ["Half", "Slab"])
  design.delete_section("Half")
  assert_eq(names(), ["Slab"])
  let told = (run : () -> Unit raise) => {
    try run() catch {
      e => e.to_string()
    } noraise {
      _ => "-"
    }
  }
  design.save_section(half)
  debug_inspect(
    [
      told(() => design.save_section({ ..half, name: "", })),
      told(() => design.save_section({ ..half, planes: [], })),
      told(() => design.save_section({ ..half, planes: [cut(7, 0.0)], })),
      told(() => {
        design.save_section({ ..half, planes: [cut(1, 0.0), cut(1, 1.0)], })
      }),
      told(() => design.rename_section("Half", "Slab")),
      told(() => design.rename_section("x", "y")),
      told(() => design.delete_section("x")),
    ],
    content=(
      #|[
      #|  "a name must be 1…128 characters",
      #|  "there is no section to save: make one first",
      #|  "the saved section \"Half\" holds a plane that can't be shown",
      #|  "the saved section \"Half\" holds a plane that can't be shown",
      #|  "another saved section is called \"Slab\"",
      #|  "no saved section \"x\"",
      #|  "no saved section \"x\"",
      #|]
    ),
  )
}
