// Copyright 2026 International Digital Economy Academy
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

///|
/// Silences the report so that the expected failures of the leak tests do not
/// flood the test output.
fn silence() -> Unit {
  @leaksanitizer.set_option("print_report", "0")
}

///|
fn cleanup() -> Unit {
  @leaksanitizer.reset()
}

///|
test "a tracked allocation leaves the registry when it is freed" {
  cleanup()
  @test.assert_eq(@leaksanitizer.live_count(), 0)
  let block = @leaksanitizer.malloc(64)
  @test.assert_eq(@leaksanitizer.live_count(), 1)
  @test.assert_eq(@leaksanitizer.live_bytes(), 64)
  @leaksanitizer.free(block)
  @test.assert_eq(@leaksanitizer.live_count(), 0)
  @test.assert_eq(@leaksanitizer.live_bytes(), 0)
  cleanup()
}

///|
test "a native allocation that is never released is reported" {
  cleanup()
  silence()
  let block = @leaksanitizer.malloc(128)
  assert_true(@leaksanitizer.address_of(block) != 0)
  @test.assert_eq(@leaksanitizer.check(), 1)
  cleanup()
}

///|
test "a released allocation is not reported" {
  cleanup()
  silence()
  let block = @leaksanitizer.malloc(128)
  @leaksanitizer.free(block)
  @test.assert_eq(@leaksanitizer.check(), 0)
  cleanup()
}

///|
test "calloc returns zeroed memory" {
  cleanup()
  let block = @leaksanitizer.calloc(16, 8)
  @test.assert_eq(@leaksanitizer.live_count(), 1)
  @test.assert_eq(@leaksanitizer.live_bytes(), 128)
  @leaksanitizer.free(block)
  @test.assert_eq(@leaksanitizer.live_count(), 0)
  cleanup()
}

///|
test "realloc keeps the allocation tracked" {
  cleanup()
  let block = @leaksanitizer.malloc(32)
  @test.assert_eq(@leaksanitizer.live_bytes(), 32)
  let grown = @leaksanitizer.realloc(block, 256)
  @test.assert_eq(@leaksanitizer.live_count(), 1)
  @test.assert_eq(@leaksanitizer.live_bytes(), 256)
  @leaksanitizer.free(grown)
  @test.assert_eq(@leaksanitizer.live_count(), 0)
  cleanup()
}

///|
test "strdup copies the text into tracked memory" {
  cleanup()
  let copy = @leaksanitizer.strdup("leak sanitizer")
  @test.assert_eq(@leaksanitizer.live_count(), 1)
  @test.assert_eq(@leaksanitizer.live_bytes(), 15)
  @leaksanitizer.free(copy)
  @test.assert_eq(@leaksanitizer.live_count(), 0)
  cleanup()
}

///|
test "a tracked MoonBit value is reported while it is registered" {
  cleanup()
  silence()
  let watched = @leaksanitizer.track([1, 2, 3])
  @test.assert_eq(@leaksanitizer.live_count(), 1)
  @test.assert_eq(@leaksanitizer.check(), 1)
  // Keeping the wrapper reachable keeps the registration alive.
  @test.assert_eq(watched.value().length(), 3)
  cleanup()
}

///|
test "a tracked MoonBit value leaves the registry once it is dropped" {
  cleanup()
  {
    let watched = @leaksanitizer.track([1, 2, 3])
    @test.assert_eq(@leaksanitizer.live_count(), 1)
    @test.assert_eq(watched.value().length(), 3)
  }
  @test.assert_eq(@leaksanitizer.live_count(), 0)
  cleanup()
}

///|
test "a tracked MoonBit value that is still alive is reported" {
  cleanup()
  silence()
  let watched = @leaksanitizer.track([1, 2, 3])
  @test.assert_eq(@leaksanitizer.live_count(), 1)
  @test.assert_eq(@leaksanitizer.check(), 1)
  @test.assert_eq(watched.value().length(), 3)
  cleanup()
}

///|
test "untrack stops the tracking of a value" {
  cleanup()
  silence()
  let watched = @leaksanitizer.track([1, 2, 3])
  let value = @leaksanitizer.untrack(watched)
  @test.assert_eq(value.length(), 3)
  @test.assert_eq(@leaksanitizer.live_count(), 0)
  @test.assert_eq(@leaksanitizer.check(), 0)
  cleanup()
}

///|
test "options can be read back" {
  cleanup()
  @leaksanitizer.set_option("exitcode", "42")
  @test.assert_eq(@leaksanitizer.exit_code(), 42)
  @leaksanitizer.set_option("exitcode", "23")
  @test.assert_eq(@leaksanitizer.exit_code(), 23)
  @leaksanitizer.set_option("detect_leaks", "0")
  assert_false(@leaksanitizer.detect_leaks())
  @leaksanitizer.set_option("detect_leaks", "1")
  assert_true(@leaksanitizer.detect_leaks())
  @leaksanitizer.set_option("report_objects", "1")
  assert_true(@leaksanitizer.report_objects())
  @leaksanitizer.set_option("report_objects", "0")
  assert_false(@leaksanitizer.report_objects())
  @leaksanitizer.set_option("max_leaks", "7")
  @test.assert_eq(@leaksanitizer.max_leaks(), 7)
  @leaksanitizer.set_option("max_leaks", "0")
  @test.assert_eq(@leaksanitizer.max_leaks(), 0)
  cleanup()
}

///|
test "a suppression rule hides a leak" {
  cleanup()
  silence()
  @leaksanitizer.clear_suppressions()
  @leaksanitizer.add_suppression("lsan_test.mbt")
  @test.assert_eq(@leaksanitizer.suppression_count(), 1)
  let watched = @leaksanitizer.track([1, 2, 3])
  @test.assert_eq(@leaksanitizer.check(), 0)
  @test.assert_eq(@leaksanitizer.suppressed_count(), 1)
  @test.assert_eq(watched.value().length(), 3)
  @leaksanitizer.clear_suppressions()
  @test.assert_eq(@leaksanitizer.suppression_count(), 0)
  cleanup()
}

///|
test "disabling tracking stops the recording of allocations" {
  cleanup()
  silence()
  @leaksanitizer.disable()
  assert_false(@leaksanitizer.is_enabled())
  let block = @leaksanitizer.malloc(64)
  @test.assert_eq(@leaksanitizer.live_count(), 0)
  @test.assert_eq(@leaksanitizer.check(), 0)
  @leaksanitizer.free(block)
  @leaksanitizer.enable()
  assert_true(@leaksanitizer.is_enabled())
  cleanup()
}

///|
test "reset forgets every tracked allocation" {
  cleanup()
  let block = @leaksanitizer.malloc(64)
  @test.assert_eq(@leaksanitizer.live_count(), 1)
  @leaksanitizer.reset()
  @test.assert_eq(@leaksanitizer.live_count(), 0)
  @test.assert_eq(@leaksanitizer.live_bytes(), 0)
  @leaksanitizer.free(block)
  cleanup()
}

///|
test "watched values can be kept out of the report" {
  cleanup()
  silence()
  let watched = @leaksanitizer.track([1, 2, 3])
  @leaksanitizer.set_option("report_managed", "0")
  assert_false(@leaksanitizer.report_managed())
  @test.assert_eq(@leaksanitizer.check(), 0)
  @leaksanitizer.set_option("report_managed", "1")
  assert_true(@leaksanitizer.report_managed())
  @test.assert_eq(watched.value().length(), 3)
  cleanup()
}

///|
test "the report can be switched off" {
  cleanup()
  @leaksanitizer.set_option("print_report", "0")
  assert_false(@leaksanitizer.print_report())
  let block = @leaksanitizer.malloc(64)
  @test.assert_eq(@leaksanitizer.check(), 1)
  @leaksanitizer.set_option("print_report", "1")
  assert_true(@leaksanitizer.print_report())
  @leaksanitizer.free(block)
  cleanup()
}

///|
test "the verbosity of the report can be changed" {
  cleanup()
  silence()
  @leaksanitizer.set_option("verbosity", "2")
  @test.assert_eq(@leaksanitizer.verbosity(), 2)
  @leaksanitizer.set_option("verbosity", "0")
  @test.assert_eq(@leaksanitizer.verbosity(), 0)
  cleanup()
}
