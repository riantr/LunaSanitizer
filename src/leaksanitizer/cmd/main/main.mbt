///|
fn main {
  // A native allocation that is never released: the leak detector reports it
  // when the process exits.
  let leaked = @leaksanitizer.malloc(64)
  println("leaked block at: " + @leaksanitizer.address_of(leaked).to_string())

  // A native allocation that is released in time: the detector stays quiet.
  let temporary = @leaksanitizer.malloc(32)
  @leaksanitizer.free(temporary)

  // A watched MoonBit value that is dropped before the exit: no leak.
  {
    let watched = @leaksanitizer.track([1, 2, 3])
    println(
      "watched value has " + watched.value().length().to_string() + " items",
    )
  }

  println("live allocations: " + @leaksanitizer.live_count().to_string())
}
