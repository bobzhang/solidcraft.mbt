// An animation as it is made: its colours looked at first, then its frames written.

///|
/// The files an animation can be.
#derive(Eq, Debug)
pub(all) enum Format {
  Gif
  Apng
}

///|
/// Makes an animation from its frames, in RGBA pixels, rows from top to bottom. A GIF has all its
/// frames share one palette, so those that `counted` names are given to `count` first; then every
/// frame is given to `push`, in order.
struct Film {
  width : Int32
  height : Int32
  delays : Array[Int32]
  picked : Array[Bool]
  stride : Int32
  counts : Counts
  mut done : Int32
  mut out : Out?
}

///|
priv enum Out {
  Gif(Gif)
  Apng(Apng)
}

///|
/// `delays` has how long each frame shows, in hundredths of a second. `None` without a frame, or
/// for a size the format can't have.
pub fn Film::new(
  format : Format,
  width : Int32,
  height : Int32,
  delays : Array[Int32],
) -> Film? {
  guard width >= 1 && height >= 1 && !delays.is_empty() else { return None }
  let frames = delays.length()
  let film : Film = {
    width,
    height,
    delays,
    picked: [],
    stride: 1,
    counts: Counts::new(),
    done: 0,
    out: None,
  }
  match format {
    Gif => {
      guard width <= 65535 && height <= 65535 else { return None }
      let (picked, stride) = sampled(
        frames,
        width.to_int64() * height.to_int64(),
      )
      Some({ ..film, picked, stride, })
    }
    Apng => {
      guard Apng::new(width, height, frames) is Some(out) else { return None }
      Some({ ..film, out: Some(Apng(out)), })
    }
  }
}

///|
/// The numbers of the frames to give to `count`; none for an APNG.
pub fn Film::counted(self : Film) -> Array[Int32] {
  let out = []
  for k, picked in self.picked {
    if picked {
      out.push(k)
    }
  }
  out
}

///|
fn Film::fits(self : Film, frame : BytesView) -> Bool {
  frame.length().to_int64() ==
  self.width.to_int64() * self.height.to_int64() * 4
}

///|
/// Looks at a frame's colours. False for a frame of another size, or once one is written.
pub fn Film::count(self : Film, frame : BytesView) -> Bool {
  guard self.fits(frame) && self.out is None else { return false }
  self.counts.add(frame, stride=self.stride)
  true
}

///|
/// Writes the next frame. False for a frame of another size, or one too many.
pub fn Film::push(self : Film, frame : BytesView) -> Bool {
  guard self.fits(frame) && self.done < self.delays.length() else {
    return false
  }
  if self.out is None {
    guard Gif::new(self.width, self.height, self.counts.palette()) is Some(out) else {
      return false
    }
    self.out = Some(Gif(out))
  }
  let delay = self.delays[self.done]
  let written = match self.out {
    Some(Gif(out)) => out.push(frame, delay)
    Some(Apng(out)) => out.push(frame, delay)
    None => false
  }
  if written {
    self.done += 1
  }
  written
}

///|
/// The file, or `None` when frames are missing.
pub fn Film::finish(self : Film) -> Bytes? {
  guard self.done == self.delays.length() else { return None }
  match self.out {
    Some(Gif(out)) => out.finish()
    Some(Apng(out)) => out.finish()
    None => None
  }
}
